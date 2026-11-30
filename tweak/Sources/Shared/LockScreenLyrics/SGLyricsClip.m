// SGLyricsClip.h says what this draws. The words are laid out once per clip and only the backdrop moves,
// so an animated clip costs a scaled image draw and an encode a frame.
#import <Accelerate/Accelerate.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreImage/CoreImage.h>
#import <CoreText/CoreText.h>
#import <ImageIO/ImageIO.h>
#include <TargetConditionals.h>
#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
#endif
#import "SGLyricsClip.h"

// iOS refuses the video encoder to an app in the background, which a locked phone is: a writer started then failed
// with AVFoundation's -11847 ("interrupted"), often only after a minute and more of waiting on it, and the lock
// screen lyrics stood still behind it. So no writer is started in the background, and no write waits on the
// encoder past kEncoderPatience; SGLyricsClipWriteStill makes the clip there instead, without an encoder.
static volatile BOOL sg_inBackground;
static const double kEncoderPatience = 12;

#if TARGET_OS_IPHONE
__attribute__((constructor)) static void watchBackground(void) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil
                    usingBlock:^(NSNotification *note) { sg_inBackground = YES; }];
    [center addObserverForName:UIApplicationWillEnterForegroundNotification object:nil queue:nil
                    usingBlock:^(NSNotification *note) { sg_inBackground = NO; }];
    [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil
                    usingBlock:^(NSNotification *note) { sg_inBackground = NO; }];
}
#endif

BOOL SGLyricsClipEncoderAvailable(void) {
    return !sg_inBackground;
}

// Waits for the encoder to take more, kEncoderPatience at most.
static void awaitReady(AVAssetWriter *writer, AVAssetWriterInput *input) {
    CFAbsoluteTime giveUp = CFAbsoluteTimeGetCurrent() + kEncoderPatience;
    while (!input.readyForMoreMediaData && writer.status == AVAssetWriterStatusWriting && CFAbsoluteTimeGetCurrent() < giveUp) {
        [NSThread sleepForTimeInterval:0.002];
    }
}

// Finishes the write, kEncoderPatience at most; a write the encoder never finishes is cancelled.
static BOOL finishWithin(AVAssetWriter *writer) {
    dispatch_semaphore_t written = dispatch_semaphore_create(0);
    [writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(written); }];
    if (dispatch_semaphore_wait(written, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kEncoderPatience * NSEC_PER_SEC)))) {
        [writer cancelWriting];
        return NO;
    }
    return writer.status == AVAssetWriterStatusCompleted;
}

// The lock screen fills the screen with a 3:4 clip, so a phone's taller screen cuts its sides off: the
// words keep to this middle share of the width. The center of the words sits this far down, clear of
// the clock above and the controls below.
// ponytail: guessed from the screen's shape, not measured on a lock screen; tune both on a device.
static const CGFloat kColumn = 0.56;
static const CGFloat kCentreY = 0.5;
// The words' size as a share of the width, made smaller down to kSmallest of it while they run taller
// than kTallest of the height.
static const CGFloat kFont = 0.05;
static const CGFloat kSmallest = 0.6;
static const CGFloat kTallest = 0.4;
static const CGFloat kNextAlpha = 0.4;
// A still is one frame held this long; an animated clip breathes once over kLoopSeconds, which is all it
// plays before the lock screen loops it.
static const int32_t kStillSeconds = 2;
static const int32_t kLoopSeconds = 4;
static const int32_t kFPS = 15;   // the breath is slow; at 24 a line took about 4 s to write on the CPU
static const CGFloat kBreath = 0.06;   // how much bigger the cover grows at the top of a breath
static const CGFloat kMotionDim = 0.25, kBandDim = 0.6, kBandReach = 0.3, kSoftWidth = 0.06;
static const CGFloat kShadowAlpha = 0.9, kShadowBlur = 0.15, kMotionNextAlpha = 0.55;
static const double kMotionFPS = 30;

CGSize SGLyricsClipSize(CGFloat pixels) {
    CGFloat width = MAX(floor(pixels / 16) * 16, 16);
    return CGSizeMake(width, round(width * 4 / 3 / 16) * 16);
}

static CGContextRef newContext(CGSize size, void *data, size_t bytesPerRow) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(data, (size_t)size.width, (size_t)size.height, 8, bytesPerRow, space,
                                                 kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    return context;
}

// The width the cover is blurred at, before it is drawn at the clip's size.
static const CGFloat kBackdropWidth = 128;

CGImageRef SGLyricsClipBackdrop(CGImageRef cover, CGSize size) {
    CGContextRef context = newContext(size, NULL, 0);
    CGRect bounds = {CGPointZero, size};
    CGContextSetRGBFillColor(context, 0.11, 0.11, 0.12, 1);
    CGContextFillRect(context, bounds);
    if (cover) {
        static CIContext *renderer;
        static dispatch_once_t once;
        // On the CPU: the lock screen asks while Spotify is in the background, where GPU work gets it killed.
        dispatch_once(&once, ^{ renderer = [CIContext contextWithOptions:@{kCIContextUseSoftwareRenderer: @YES}]; });
        // Blurred small and drawn large: a blur this wide looks the same either way, and on the CPU at full size it
        // took 12 to 20 s for a song's first line.
        CGSize small = CGSizeMake(kBackdropWidth, round(kBackdropWidth * size.height / size.width));
        // Filled the way the lock screen fills the screen, the square cover's sides overflowing.
        CIImage *image = [CIImage imageWithCGImage:cover];
        CGFloat scale = MAX(small.width / image.extent.size.width, small.height / image.extent.size.height);
        image = [image imageByApplyingTransform:CGAffineTransformMakeScale(scale, scale)];
        image = [image imageByApplyingTransform:CGAffineTransformMakeTranslation((small.width - image.extent.size.width) / 2,
                                                                                 (small.height - image.extent.size.height) / 2)];
        // Clamped first, so the blur does not pull the dark in from past the edges.
        image = [[image imageByClampingToExtent] imageByApplyingGaussianBlurWithSigma:small.width * 0.05];
        CGImageRef blurred = [renderer createCGImage:image fromRect:(CGRect){CGPointZero, small}];
        CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
        if (blurred) CGContextDrawImage(context, bounds, blurred);
        CGImageRelease(blurred);
        // Darkened, so white words read over a light cover.
        CGContextSetRGBFillColor(context, 0, 0, 0, 0.45);
        CGContextFillRect(context, bounds);
    }
    CGImageRef backdrop = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return backdrop;
}

static NSAttributedString *wordsAt(NSString *previous, NSString *line, NSString *next, CGFloat fontSize, CGFloat dimAlpha) {
    CTFontRef font = CTFontCreateUIFontForLanguage(kCTFontUIFontEmphasizedSystem, fontSize, NULL);
    CGFloat spacing = fontSize * 0.6;
    CTParagraphStyleSetting settings[] = {
        {kCTParagraphStyleSpecifierParagraphSpacingBefore, sizeof(spacing), &spacing},
    };
    CTParagraphStyleRef paragraph = CTParagraphStyleCreate(settings, 1);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat white[] = {1, 1, 1, 1}, dim[] = {1, 1, 1, dimAlpha};
    CGColorRef lit = CGColorCreate(space, white), unlit = CGColorCreate(space, dim);
    NSMutableAttributedString *words = [NSMutableAttributedString new];
    NSDictionary *base = @{(id)kCTFontAttributeName: (__bridge id)font, (id)kCTParagraphStyleAttributeName: (__bridge id)paragraph};
    NSString *texts[] = {previous, line, next};
    for (int i = 0; i < 3; i++) {
        if (!texts[i].length) continue;
        NSMutableDictionary *attributes = [base mutableCopy];
        attributes[(id)kCTForegroundColorAttributeName] = (__bridge id)(i == 1 ? lit : unlit);
        NSString *text = words.length ? [@"\n" stringByAppendingString:texts[i]] : texts[i];
        [words appendAttributedString:[[NSAttributedString alloc] initWithString:text attributes:attributes]];
    }
    CFRelease(font);
    CFRelease(paragraph);
    CGColorRelease(lit);
    CGColorRelease(unlit);
    CGColorSpaceRelease(space);
    return words;
}

// The words alone on a clear image. Over moving artwork, only their box is returned and `drawn` gets its place.
static CGImageRef newWords(NSString *previous, NSString *line, NSString *next, CGSize size, CGRect *drawn) CF_RETURNS_RETAINED {
    if (!previous.length && !line.length && !next.length) return NULL;
    CGFloat width = round(size.width * kColumn);
    CGFloat fontSize = size.width * kFont;
    CTFramesetterRef setter = NULL;
    CGSize fits = CGSizeZero;
    // A long line is set smaller until the two lines fit; past the smallest size it runs taller.
    for (CGFloat scale = 1; scale >= kSmallest - 0.01; scale -= 0.1) {
        if (setter) CFRelease(setter);
        setter = CTFramesetterCreateWithAttributedString((__bridge CFAttributedStringRef)
            wordsAt(previous, line, next, fontSize * scale, drawn ? kMotionNextAlpha : kNextAlpha));
        fits = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRangeMake(0, 0), NULL, CGSizeMake(width, CGFLOAT_MAX), NULL);
        if (fits.height <= size.height * kTallest) break;
    }
    CGFloat height = ceil(fits.height) + 1;
    // Core Graphics counts up from the bottom.
    CGRect box = CGRectMake(round((size.width - width) / 2), round(size.height * (1 - kCentreY) - height / 2), width, height);
    CGPathRef path = CGPathCreateWithRect(box, NULL);
    CTFrameRef frame = CTFramesetterCreateFrame(setter, CFRangeMake(0, 0), path, NULL);
    CGContextRef context = newContext(size, NULL, 0);
    if (drawn) {
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGFloat shade[] = {0, 0, 0, kShadowAlpha};
        CGColorRef color = CGColorCreate(space, shade);
        CGContextSetShadowWithColor(context, CGSizeZero, fontSize * kShadowBlur, color);
        CGColorRelease(color);
        CGColorSpaceRelease(space);
    }
    CTFrameDraw(frame, context);
    CGImageRef words = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    if (drawn) {
        *drawn = CGRectIntersection(CGRectIntegral(CGRectInset(box, -fontSize, -fontSize)), (CGRect){CGPointZero, size});
        CGImageRef cut = CGImageCreateWithImageInRect(words, CGRectMake(drawn->origin.x, size.height - CGRectGetMaxY(*drawn),
                                                                        drawn->size.width, drawn->size.height));
        CGImageRelease(words);
        words = cut;
    }
    CFRelease(frame);
    CGPathRelease(path);
    CFRelease(setter);
    return words;
}

CGImageRef SGLyricsClipFrame(CGImageRef backdrop, NSString *line, NSString *next, CGSize size) {
    return SGLyricsClipFrameIn(backdrop, NULL, line, next, size, SGLyricsClipStill, SGLyricsClipWords);
}

#pragma mark - the looks that keep the art in sight

NSArray<NSString *> *SGLyricsClipCompositionNames(void) {
    return @[@"Full screen", @"Poster", @"Vinyl", @"Messages", @"Polaroid", @"Stickers", @"Duotone"];
}

static CTFontRef lineFont(CGFloat size) CF_RETURNS_RETAINED {
    return CTFontCreateUIFontForLanguage(kCTFontUIFontEmphasizedSystem, size, NULL);
}

typedef struct {
    CGSize size;
    CGFloat activeFontSize;
    CGFloat neighbourFontSize;
    CGRect prevBox;
    CGRect lineBox;
    CGRect nextBox;
    CGImageRef neighboursImage;
} KaraokePlan;

static CGFloat suggestTextHeight(NSString *text, CGFloat fontSize, CGFloat width) {
    if (!text.length) return 0;
    CTFontRef font = lineFont(fontSize);
    NSDictionary *attrs = @{(id)kCTFontAttributeName: (__bridge id)font};
    NSAttributedString *attr = [[NSAttributedString alloc] initWithString:text attributes:attrs];
    CTFramesetterRef setter = CTFramesetterCreateWithAttributedString((__bridge CFAttributedStringRef)attr);
    CGSize fits = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRangeMake(0, 0), NULL,
                                                               CGSizeMake(width, CGFLOAT_MAX), NULL);
    CFRelease(setter);
    CFRelease(font);
    return ceil(fits.height) + 2;
}

static void drawPlainBlock(CGContextRef context, NSString *text, CGFloat fontSize, CGFloat alpha, CGRect box) {
    if (!text.length || CGRectIsEmpty(box)) return;
    CTFontRef font = lineFont(fontSize);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat rgba[] = {1, 1, 1, alpha};
    CGColorRef color = CGColorCreate(space, rgba);
    NSAttributedString *attr = [[NSAttributedString alloc] initWithString:text attributes:@{
        (id)kCTFontAttributeName: (__bridge id)font,
        (id)kCTForegroundColorAttributeName: (__bridge id)color,
    }];
    CTFramesetterRef setter = CTFramesetterCreateWithAttributedString((__bridge CFAttributedStringRef)attr);
    CGPathRef path = CGPathCreateWithRect(box, NULL);
    CTFrameRef frame = CTFramesetterCreateFrame(setter, CFRangeMake(0, 0), path, NULL);
    CTFrameDraw(frame, context);
    CFRelease(frame);
    CGPathRelease(path);
    CFRelease(setter);
    CGColorRelease(color);
    CGColorSpaceRelease(space);
    CFRelease(font);
}

// The words look's own measures, taken from a screen recording of the lock screen on an iPhone (iOS 26): the 3:4 clip
// is shown at the screen's full width, not cut at the sides, its middle at about 0.4 of the screen's height; the clock
// ends at 0.14 and the player's controls start at 0.63. At kColumn and kFont the words came out about 16 pt in the
// middle half of the screen. Now the line is set like Apple Music's lyrics: large and bold, across most of the width,
// left-aligned, with the lines beside it smaller and dimmed.
const CGFloat SGLyricsKaraokeColumn = 0.86;
const CGFloat SGLyricsKaraokeFont = 0.082;
static const CGFloat kKaraokeTallest = 0.6;
static const CGFloat kKaraokeSmallest = 0.62;

static KaraokePlan makeKaraokePlan(NSString *previous, NSString *line, NSString *next, CGSize size) {
    KaraokePlan plan = {0};
    plan.size = size;
    CGFloat width = round(size.width * SGLyricsKaraokeColumn);
    CGFloat x = round((size.width - width) / 2);
    CGFloat baseFont = size.width * SGLyricsKaraokeFont;
    CGFloat prevH = 0, lineH = 0, nextH = 0, gap = 0, totalH = 0;
    for (CGFloat scale = 1.0; scale >= kKaraokeSmallest - 0.01; scale -= 0.06) {
        plan.activeFontSize = baseFont * scale;
        plan.neighbourFontSize = plan.activeFontSize * 0.78;
        gap = round(plan.activeFontSize * 0.5);
        prevH = suggestTextHeight(previous, plan.neighbourFontSize, width);
        lineH = suggestTextHeight(line, plan.activeFontSize, width);
        nextH = suggestTextHeight(next, plan.neighbourFontSize, width);
        totalH = (prevH > 0 ? prevH + gap : 0) + lineH + (nextH > 0 ? (lineH > 0 || prevH > 0 ? gap : 0) + nextH : 0);
        if (totalH <= size.height * kKaraokeTallest) break;
    }
    // Still too tall at the smallest size: the line already sung goes first, so the one being sung keeps its size.
    if (totalH > size.height * kKaraokeTallest && prevH > 0) {
        totalH -= prevH + gap;
        prevH = 0;
        previous = nil;
    }
    CGFloat centreY = size.height * (1 - kCentreY);
    CGFloat topY = round(centreY + totalH / 2);
    CGFloat cursorY = topY;
    if (prevH > 0) {
        cursorY -= prevH;
        plan.prevBox = CGRectMake(x, cursorY, width, prevH);
        cursorY -= gap;
    }
    if (lineH > 0) {
        cursorY -= lineH;
        plan.lineBox = CGRectMake(x, cursorY, width, lineH);
        cursorY -= gap;
    }
    if (nextH > 0) {
        cursorY -= nextH;
        plan.nextBox = CGRectMake(x, cursorY, width, nextH);
    }
    if (prevH > 0 || nextH > 0) {
        CGContextRef ctx = newContext(size, NULL, 0);
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGFloat shade[] = {0, 0, 0, kShadowAlpha * 0.7};
        CGColorRef shadowColor = CGColorCreate(space, shade);
        CGContextSetShadowWithColor(ctx, CGSizeZero, plan.neighbourFontSize * kShadowBlur, shadowColor);
        CGColorRelease(shadowColor);
        CGColorSpaceRelease(space);
        if (prevH > 0) drawPlainBlock(ctx, previous, plan.neighbourFontSize, 0.30, plan.prevBox);
        if (nextH > 0) drawPlainBlock(ctx, next, plan.neighbourFontSize, lineH > 0 ? 0.36 : 0.44, plan.nextBox);
        CGContextSetShadowWithColor(ctx, CGSizeZero, 0, NULL);
        uint8_t *base = CGBitmapContextGetData(ctx);
        size_t bpr = CGBitmapContextGetBytesPerRow(ctx);
        uint32_t kernel = ((uint32_t)MAX(3, lround(plan.neighbourFontSize * 0.12))) | 1;
        if (base && kernel >= 3) {
            size_t w = (size_t)size.width, h = (size_t)size.height;
            uint8_t *scratch = malloc(h * bpr);
            if (scratch) {
                vImage_Buffer src = {base, h, w, bpr};
                vImage_Buffer dst = {scratch, h, w, bpr};
                if (vImageTentConvolve_ARGB8888(&src, &dst, NULL, 0, 0, kernel, kernel, NULL, kvImageEdgeExtend) == kvImageNoError) {
                    memcpy(base, scratch, h * bpr);
                }
                free(scratch);
            }
        }
        plan.neighboursImage = CGBitmapContextCreateImage(ctx);
        CGContextRelease(ctx);
    }
    return plan;
}

static void freeKaraokePlan(KaraokePlan plan) {
    CGImageRelease(plan.neighboursImage);
}

static NSUInteger buildAutoWords(NSString *line, double sungDuration, SGLyricsClipWord **outWords) {
    *outWords = NULL;
    if (!line.length) return 0;
    NSMutableArray<NSValue *> *ranges = [NSMutableArray array];
    [line enumerateSubstringsInRange:NSMakeRange(0, line.length)
                             options:NSStringEnumerationByWords | NSStringEnumerationSubstringNotRequired
                          usingBlock:^(NSString *sub, NSRange wordRange, NSRange enclosingRange, BOOL *stop) {
        [ranges addObject:[NSValue valueWithRange:enclosingRange.length ? enclosingRange : wordRange]];
    }];
    if (!ranges.count) {
        [ranges addObject:[NSValue valueWithRange:NSMakeRange(0, line.length)]];
    }
    NSUInteger count = ranges.count;
    SGLyricsClipWord *words = calloc(count, sizeof(SGLyricsClipWord));
    double dur = MAX(sungDuration, 0.8);
    double step = dur / (double)count;
    for (NSUInteger i = 0; i < count; i++) {
        NSRange r = [ranges[i] rangeValue];
        words[i].location = r.location;
        words[i].length = r.length;
        words[i].start = (double)i * step;
        words[i].end = (double)(i + 1) * step;
    }
    *outWords = words;
    return count;
}

static void drawKaraokeActiveLine(CGContextRef context, KaraokePlan plan, NSString *line,
                                  const SGLyricsClipWord *words, NSUInteger wordCount,
                                  double elapsed, BOOL sweepEnabled, CGFloat yOffset) {
    if (!line.length || CGRectIsEmpty(plan.lineBox)) return;
    CTFontRef font = lineFont(plan.activeFontSize);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat unlitRGBA[] = {1, 1, 1, sweepEnabled ? 0.36 : 1.0};
    CGColorRef unlitColor = CGColorCreate(space, unlitRGBA);
    NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:line attributes:@{
        (id)kCTFontAttributeName: (__bridge id)font,
        (id)kCTForegroundColorAttributeName: (__bridge id)unlitColor,
    }];
    CGColorRelease(unlitColor);
    if (sweepEnabled && words && wordCount > 0) {
        CGFloat litRGBA[] = {1, 1, 1, 1.0};
        CGColorRef litColor = CGColorCreate(space, litRGBA);
        NSUInteger lineLen = line.length;
        for (NSUInteger i = 0; i < wordCount; i++) {
            SGLyricsClipWord w = words[i];
            if (w.location >= lineLen || w.length == 0) continue;
            NSUInteger len = MIN(w.length, lineLen - w.location);
            if (elapsed <= w.start) continue;
            if (elapsed >= w.end) {
                [attr addAttribute:(id)kCTForegroundColorAttributeName value:(__bridge id)litColor
                             range:NSMakeRange(w.location, len)];
                continue;
            }
            double u = (elapsed - w.start) / MAX(0.06, w.end - w.start);
            for (NSUInteger c = 0; c < len; c++) {
                double cu = MIN(MAX(u * (double)len - (double)c, 0.0), 1.0);
                double s = cu * cu * (3.0 - 2.0 * cu);
                CGFloat a = (CGFloat)(0.36 + 0.64 * s);
                CGFloat charRGBA[] = {1, 1, 1, a};
                CGColorRef charColor = CGColorCreate(space, charRGBA);
                [attr addAttribute:(id)kCTForegroundColorAttributeName value:(__bridge id)charColor
                             range:NSMakeRange(w.location + c, 1)];
                CGColorRelease(charColor);
            }
        }
        CGColorRelease(litColor);
    }
    CGContextSaveGState(context);
    CGFloat shade[] = {0, 0, 0, kShadowAlpha};
    CGColorRef shadowColor = CGColorCreate(space, shade);
    CGContextSetShadowWithColor(context, CGSizeZero, plan.activeFontSize * kShadowBlur, shadowColor);
    CGColorRelease(shadowColor);
    CTFramesetterRef setter = CTFramesetterCreateWithAttributedString((__bridge CFAttributedStringRef)attr);
    CGRect box = CGRectOffset(plan.lineBox, 0, yOffset);
    CGPathRef path = CGPathCreateWithRect(box, NULL);
    CTFrameRef frame = CTFramesetterCreateFrame(setter, CFRangeMake(0, 0), path, NULL);
    CTFrameDraw(frame, context);
    CFRelease(frame);
    CGPathRelease(path);
    CFRelease(setter);
    CGContextRestoreGState(context);
    CGColorSpaceRelease(space);
    CFRelease(font);
}

static void drawKaraokeFrameInContext(CGContextRef context, CGImageRef backdrop, KaraokePlan plan,
                                      NSString *line, const SGLyricsClipWord *words, NSUInteger wordCount,
                                      double elapsed, double breathPhase, BOOL sweepEnabled, CGFloat yOffset) {
    CGFloat grow = kBreath * (1 - cos(2 * M_PI * breathPhase)) / 2;
    CGRect bounds = {CGPointZero, plan.size};
    if (backdrop) {
        CGContextDrawImage(context, CGRectInset(bounds, -plan.size.width * grow / 2, -plan.size.height * grow / 2), backdrop);
    }
    if (plan.neighboursImage) {
        CGContextDrawImage(context, CGRectOffset(bounds, 0, yOffset), plan.neighboursImage);
    }
    drawKaraokeActiveLine(context, plan, line, words, wordCount, elapsed, sweepEnabled, yOffset);
}

// How tall the line draws, wrapped at `width`.
static CGSize lineSize(NSString *text, CGFloat fontSize, CGFloat width) {
    if (!text.length) return CGSizeZero;
    CTFontRef font = lineFont(fontSize);
    CTTextAlignment align = kCTTextAlignmentCenter;
    CTParagraphStyleSetting settings[] = {
        {kCTParagraphStyleSpecifierAlignment, sizeof(CTTextAlignment), &align},
    };
    CTParagraphStyleRef paragraph = CTParagraphStyleCreate(settings, 1);
    NSDictionary *attributes = @{
        (id)kCTFontAttributeName: (__bridge id)font,
        (id)kCTParagraphStyleAttributeName: (__bridge id)paragraph,
    };
    CTFramesetterRef setter = CTFramesetterCreateWithAttributedString((__bridge CFAttributedStringRef)
        [[NSAttributedString alloc] initWithString:text attributes:attributes]);
    CGSize fits = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRangeMake(0, 0), NULL, CGSizeMake(width, CGFLOAT_MAX), NULL);
    CFRelease(setter);
    CFRelease(paragraph);
    CFRelease(font);
    return CGSizeMake(ceil(fits.width), ceil(fits.height) + 2);
}

static void setWordsShadow(CGContextRef context, CGFloat fontSize) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat shade[] = {0, 0, 0, kShadowAlpha};
    CGColorRef color = CGColorCreate(space, shade);
    CGContextSetShadowWithColor(context, CGSizeZero, fontSize * kShadowBlur, color);
    CGColorRelease(color);
    CGColorSpaceRelease(space);
}

// A wrapped line of the song, drawn into `box` at `alpha`, aligned `align`, in `rgb`.
static void drawTextIn(CGContextRef context, NSString *text, CGFloat fontSize, CGFloat alpha, CGRect box,
                       CTTextAlignment align, const CGFloat *rgb) {
    if (!text.length) return;
    CTFontRef font = lineFont(fontSize);
    CTParagraphStyleSetting settings[] = {
        {kCTParagraphStyleSpecifierAlignment, sizeof(CTTextAlignment), &align},
    };
    CTParagraphStyleRef paragraph = CTParagraphStyleCreate(settings, 1);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat rgba[] = {rgb[0], rgb[1], rgb[2], alpha};
    CGColorRef color = CGColorCreate(space, rgba);
    NSAttributedString *attributed = [[NSAttributedString alloc] initWithString:text attributes:@{
        (id)kCTFontAttributeName: (__bridge id)font,
        (id)kCTForegroundColorAttributeName: (__bridge id)color,
        (id)kCTParagraphStyleAttributeName: (__bridge id)paragraph,
    }];
    CTFramesetterRef setter = CTFramesetterCreateWithAttributedString((__bridge CFAttributedStringRef)attributed);
    CGPathRef path = CGPathCreateWithRect(box, NULL);
    CTFrameRef frame = CTFramesetterCreateFrame(setter, CFRangeMake(0, 0), path, NULL);
    CTFrameDraw(frame, context);
    CFRelease(frame);
    CGPathRelease(path);
    CFRelease(setter);
    CFRelease(font);
    CFRelease(paragraph);
    CGColorRelease(color);
    CGColorSpaceRelease(space);
}

// The cover clipped round, with a hairline to lift it off the backdrop.
static void drawRoundedCover(CGContextRef context, CGImageRef cover, CGRect box, CGFloat radius) {
    CGPathRef path = CGPathCreateWithRoundedRect(box, radius, radius, NULL);
    CGContextSaveGState(context);
    CGContextAddPath(context, path);
    CGContextClip(context);
    CGContextDrawImage(context, box, cover);
    CGContextRestoreGState(context);
    CGContextSaveGState(context);
    CGContextAddPath(context, path);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat rim[] = {1, 1, 1, 0.16};
    CGColorRef rimColor = CGColorCreate(space, rim);
    CGContextSetStrokeColorWithColor(context, rimColor);
    CGContextSetLineWidth(context, MAX(box.size.width * 0.006, 1));
    CGContextStrokePath(context);
    CGColorRelease(rimColor);
    CGColorSpaceRelease(space);
    CGContextRestoreGState(context);
    CGPathRelease(path);
}

static void strokeCircle(CGContextRef context, CGPoint centre, CGFloat radius, CGFloat width, CGFloat alpha) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat ink[] = {0, 0, 0, alpha};
    CGColorRef color = CGColorCreate(space, ink);
    CGContextSetStrokeColorWithColor(context, color);
    CGContextSetLineWidth(context, width);
    CGContextStrokeEllipseInRect(context, CGRectMake(centre.x - radius, centre.y - radius, radius * 2, radius * 2));
    CGColorRelease(color);
    CGColorSpaceRelease(space);
}

// Poster: the cover, sharp and rounded, over the backdrop, and the line under it.
static void drawPoster(CGContextRef context, CGImageRef cover, NSString *line, CGSize size) {
    CGFloat side = size.width * 0.52;
    CGFloat top = size.height * 0.20;
    BOOL art = cover && CGImageGetWidth(cover) > 1;
    if (art) drawRoundedCover(context, cover, CGRectMake(round((size.width - side) / 2), round(size.height - top - side), side, side), side * 0.09);
    CGFloat fontSize = size.width * 0.055;
    setWordsShadow(context, fontSize);
    CGSize drawn = lineSize(line, fontSize, size.width * 0.8);
    CGFloat fromTop = art ? top + side + size.height * 0.05 : top;
    static const CGFloat white[] = {1, 1, 1};
    drawTextIn(context, line, fontSize, 1, CGRectMake(0, round(size.height - fromTop - drawn.height), size.width, drawn.height), kCTTextAlignmentCenter, white);
    CGContextSetShadowWithColor(context, CGSizeZero, 0, NULL);
}

// Vinyl: the cover as a record on a turntable, grooves and spindle over it, the line under.
static void drawVinylText(CGContextRef context, NSString *line, CGSize size) {
    if (!line.length) return;
    CGFloat fontSize = size.width * 0.05;
    static const CGFloat white[] = {1, 1, 1};
    // The system crops a 3:4 asset to a tall screen and overlays controls below it.
    // Measure and draw at the same safe width, shrinking long lines before they reach the record.
    CGFloat width = floor(size.width * 0.50);
    CGFloat maxHeight = floor(size.height * 0.17);
    CGSize drawn = lineSize(line, fontSize, width);
    while ((drawn.height > maxHeight || drawn.width > width) && fontSize > 1) {
        fontSize *= 0.94;
        drawn = lineSize(line, fontSize, width);
    }
    setWordsShadow(context, fontSize);
    drawTextIn(context, line, fontSize, 1,
               CGRectMake(round((size.width - width) / 2), round(size.height * 0.335 - drawn.height / 2),
                          width, drawn.height), kCTTextAlignmentCenter, white);
    CGContextSetShadowWithColor(context, CGSizeZero, 0, NULL);
}

static CGImageRef newVinylBaseImage(CGImageRef backdrop, NSString *line, CGSize size) CF_RETURNS_RETAINED {
    CGContextRef context = newContext(size, NULL, 0);
    if (backdrop) CGContextDrawImage(context, (CGRect){CGPointZero, size}, backdrop);
    CGFloat radius = size.width * 0.26;
    CGPoint centre = CGPointMake(size.width / 2, size.height * 0.63);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat ink[] = {0, 0, 0, 0.55};
    CGColorRef vinyl = CGColorCreate(space, ink);
    CGContextSetFillColorWithColor(context, vinyl);
    CGContextFillEllipseInRect(context, CGRectMake(centre.x - radius, centre.y - radius, radius * 2, radius * 2));
    CGColorRelease(vinyl);
    CGColorSpaceRelease(space);
    drawVinylText(context, line, size);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}

static CGImageRef newVinylDiscImage(CGImageRef cover, CGSize size) CF_RETURNS_RETAINED {
    CGFloat radius = size.width * 0.26;
    CGFloat side = ceil(radius * 2) + 4;
    CGSize discSize = CGSizeMake(side, side);
    CGPoint centre = CGPointMake(side / 2, side / 2);
    CGContextRef context = newContext(discSize, NULL, 0);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    if (cover && CGImageGetWidth(cover) > 1) {
        CGPathRef record = CGPathCreateWithEllipseInRect(CGRectMake(centre.x - radius, centre.y - radius, radius * 2, radius * 2), NULL);
        CGContextSaveGState(context);
        CGContextAddPath(context, record);
        CGContextClip(context);
        CGContextDrawImage(context, CGRectMake(centre.x - radius, centre.y - radius, radius * 2, radius * 2), cover);
        CGContextRestoreGState(context);
        CGPathRelease(record);
    }
    for (int groove = 1; groove <= 4; groove++) {
        strokeCircle(context, centre, radius * (0.3 + 0.14 * groove), MAX(radius * 0.008, 1), 0.22);
    }
    strokeCircle(context, centre, radius * 0.985, MAX(radius * 0.03, 2), 0.45);
    // The spindle: a dark hole with a light ring.
    CGFloat holeR = radius * 0.05;
    CGFloat hole[] = {0.08, 0.08, 0.09, 1};
    CGColorRef holeColor = CGColorCreate(space, hole);
    CGContextSetFillColorWithColor(context, holeColor);
    CGContextFillEllipseInRect(context, CGRectMake(centre.x - holeR, centre.y - holeR, holeR * 2, holeR * 2));
    CGColorRelease(holeColor);
    CGFloat ring[] = {1, 1, 1, 0.3};
    CGColorRef ringColor = CGColorCreate(space, ring);
    CGContextSetStrokeColorWithColor(context, ringColor);
    CGContextSetLineWidth(context, MAX(holeR * 0.5, 1));
    CGContextStrokeEllipseInRect(context, CGRectMake(centre.x - holeR * 1.6, centre.y - holeR * 1.6, holeR * 3.2, holeR * 3.2));
    CGColorRelease(ringColor);
    CGColorSpaceRelease(space);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}

static void drawVinylCached(CGContextRef context, CGImageRef baseImage, CGImageRef discImage, CGSize size, double phase, BOOL spin) {
    if (baseImage) CGContextDrawImage(context, (CGRect){CGPointZero, size}, baseImage);
    if (!discImage) return;
    CGPoint centre = CGPointMake(size.width / 2, size.height * 0.63);
    CGFloat side = CGImageGetWidth(discImage);
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, centre.x, centre.y);
    CGContextRotateCTM(context, spin ? phase * 2 * M_PI : 0);
    CGContextTranslateCTM(context, -centre.x, -centre.y);
    CGContextDrawImage(context, CGRectMake(centre.x - side / 2, centre.y - side / 2, side, side), discImage);
    CGContextRestoreGState(context);
}

static void drawVinyl(CGContextRef context, CGImageRef backdrop, CGImageRef cover, NSString *line, CGSize size, double phase, BOOL spin) {
    CGImageRef baseImage = newVinylBaseImage(backdrop, line, size);
    CGImageRef discImage = newVinylDiscImage(cover, size);
    drawVinylCached(context, baseImage, discImage, size, phase, spin);
    CGImageRelease(discImage);
    CGImageRelease(baseImage);
}

// Messages: the line in a chat bubble beside a round avatar of the cover.
static void drawMessages(CGContextRef context, CGImageRef cover, NSString *line, CGSize size) {
    CGFloat pad = size.width * 0.035;
    CGFloat fontSize = size.width * 0.042;
    CGFloat textWidth = size.width * 0.62 - pad * 2;
    CGSize drawn = lineSize(line, fontSize, textWidth);
    CGFloat bubbleHeight = MAX(drawn.height + pad * 2, fontSize * 2.2);
    CGFloat avatarSide = size.width * 0.15;
    CGFloat bottom = size.height * 0.26;   // the feet of both, clear of the controls
    CGPoint avatarCentre = CGPointMake(size.width * 0.155, bottom + avatarSide / 2);
    if (cover && CGImageGetWidth(cover) > 1) {
        drawRoundedCover(context, cover, CGRectMake(avatarCentre.x - avatarSide / 2, avatarCentre.y - avatarSide / 2, avatarSide, avatarSide), avatarSide / 2);
    }
    CGRect bubble = CGRectMake(avatarCentre.x + avatarSide / 2 + pad, bottom, textWidth + pad * 2, bubbleHeight);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat blue[] = {14 / 255.0, 122 / 255.0, 254 / 255.0, 1};
    CGColorRef bubbleColor = CGColorCreate(space, blue);
    CGContextSetFillColorWithColor(context, bubbleColor);
    CGFloat radius = MIN(bubbleHeight / 2, size.width * 0.06);
    CGPathRef path = CGPathCreateWithRoundedRect(bubble, radius, radius, NULL);
    CGContextAddPath(context, path);
    CGContextFillPath(context);
    // The tail, a small wedge off the bubble's lower left.
    CGMutablePathRef tail = CGPathCreateMutable();
    CGPathMoveToPoint(tail, NULL, bubble.origin.x + radius * 0.2, bubble.origin.y + radius * 0.4);
    CGPathAddLineToPoint(tail, NULL, bubble.origin.x - radius * 0.55, bubble.origin.y + radius * 0.1);
    CGPathAddLineToPoint(tail, NULL, bubble.origin.x + radius * 0.2, bubble.origin.y + radius * 1.6);
    CGPathCloseSubpath(tail);
    CGContextAddPath(context, tail);
    CGContextFillPath(context);
    CGPathRelease(tail);
    CGPathRelease(path);
    CGColorRelease(bubbleColor);
    CGColorSpaceRelease(space);
    CGFloat white[] = {1, 1, 1};
    drawTextIn(context, line, fontSize, 1, CGRectMake(CGRectGetMinX(bubble) + pad, bubble.origin.y + pad, textWidth, drawn.height), kCTTextAlignmentLeft, white);
}

// A five-point star in `box`, tip up.
static CGPathRef newStar(CGRect box) {
    CGMutablePathRef path = CGPathCreateMutable();
    CGPoint centre = CGPointMake(CGRectGetMidX(box), CGRectGetMidY(box));
    CGFloat radius = MIN(box.size.width, box.size.height) / 2;
    for (int i = 0; i < 10; i++) {
        double angle = M_PI / 2 + i * M_PI / 5;
        CGFloat reach = i % 2 ? radius * 0.45 : radius;
        CGPoint point = CGPointMake(centre.x + reach * cos(angle), centre.y + reach * sin(angle));
        if (i) CGPathAddLineToPoint(path, NULL, point.x, point.y);
        else CGPathMoveToPoint(path, NULL, point.x, point.y);
    }
    CGPathCloseSubpath(path);
    return path;
}

// Polaroid: the cover as a tilted instant print, the line written on the wide chin.
static void drawPolaroid(CGContextRef context, CGImageRef cover, NSString *line, CGSize size) {
    CGFloat side = size.width * 0.52, pad = side * 0.09;
    BOOL art = cover && CGImageGetWidth(cover) > 1;
    // The chin sits under the photo and grows to hold the caption; the font shrinks first.
    CGFloat fontSize = size.width * 0.034;
    CGSize caption = lineSize(line, fontSize, side);
    while (caption.height > side * 0.26 && fontSize > size.width * 0.024) {
        fontSize *= 0.85;
        caption = lineSize(line, fontSize, side);
    }
    CGFloat chin = MAX(side * 0.16, caption.height + pad * 1.2);
    CGSize frameSize = CGSizeMake(side + pad * 2, chin + side + pad);
    // The photo, where the eye looks, sits a little above the middle.
    CGFloat photoCentre = size.height * 0.58;
    CGRect frame = CGRectMake(round((size.width - frameSize.width) / 2), round(photoCentre - side / 2 - chin),
                              frameSize.width, frameSize.height);
    CGContextSaveGState(context);
    // The print hangs a hair off square.
    CGContextTranslateCTM(context, frame.origin.x + frameSize.width / 2, frame.origin.y + frameSize.height / 2);
    CGContextRotateCTM(context, -3 * M_PI / 180);
    CGContextTranslateCTM(context, -frame.origin.x - frameSize.width / 2, -frame.origin.y - frameSize.height / 2);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat shade[] = {0, 0, 0, 0.4};
    CGColorRef shadow = CGColorCreate(space, shade);
    CGContextSetShadowWithColor(context, CGSizeZero, size.width * 0.05, shadow);
    CGColorRelease(shadow);
    CGFloat paper[] = {0.97, 0.97, 0.96, 1};
    CGColorRef paperColor = CGColorCreate(space, paper);
    CGContextSetFillColorWithColor(context, paperColor);
    CGContextFillRect(context, frame);
    CGColorRelease(paperColor);
    CGContextSetShadowWithColor(context, CGSizeZero, 0, NULL);
    CGRect photo = CGRectMake(frame.origin.x + pad, frame.origin.y + chin, side, side);
    if (art) {
        CGPathRef window = CGPathCreateWithRoundedRect(photo, side * 0.02, side * 0.02, NULL);
        CGContextSaveGState(context);
        CGContextAddPath(context, window);
        CGContextClip(context);
        CGContextDrawImage(context, photo, cover);
        CGContextRestoreGState(context);
        CGPathRelease(window);
    } else {
        CGFloat mat[] = {0.85, 0.84, 0.82, 1};
        CGColorRef matColor = CGColorCreate(space, mat);
        CGContextSetFillColorWithColor(context, matColor);
        CGContextFillRect(context, photo);
        CGColorRelease(matColor);
    }
    CGFloat ink[] = {0.18, 0.17, 0.16, 1};
    drawTextIn(context, line, fontSize, 1, CGRectMake(frame.origin.x + pad, frame.origin.y + pad * 0.5, side,
                                                      caption.height), kCTTextAlignmentCenter, ink);
    CGColorSpaceRelease(space);
    CGContextRestoreGState(context);
}

// Stickers: the cover cut out as a die-cut sticker with a star beside it, the line on a label sticker.
static void drawStickers(CGContextRef context, CGImageRef cover, NSString *line, CGSize size) {
    CGFloat fontSize = size.width * 0.038;
    CGFloat textWidth = size.width * 0.62;
    CGSize caption = lineSize(line, fontSize, textWidth);
    CGRect label = CGRectMake(round(size.width * 0.15), round(size.height * 0.38 - caption.height - size.width * 0.06),
                              round(size.width * 0.70), round(caption.height + size.width * 0.06));
    CGFloat coverSide = size.width * 0.40;
    CGFloat border = MAX(size.width * 0.006, 1);
    BOOL art = cover && CGImageGetWidth(cover) > 1;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat shade[] = {0, 0, 0, 0.35};
    CGColorRef shadowColor = CGColorCreate(space, shade);
    CGFloat paper[] = {1, 1, 1, 1};
    CGColorRef paperColor = CGColorCreate(space, paper);
    CGFloat gray[] = {0.2, 0.2, 0.22, 0.5};
    CGColorRef outlineColor = CGColorCreate(space, gray);
    CGFloat radius = MIN(label.size.height / 2, size.width * 0.07);
    // The label with the line on it, stood a touch off square.
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, CGRectGetMidX(label), CGRectGetMidY(label));
    CGContextRotateCTM(context, 2 * M_PI / 180);
    CGContextTranslateCTM(context, -CGRectGetMidX(label), -CGRectGetMidY(label));
    CGContextSetShadowWithColor(context, CGSizeZero, size.width * 0.03, shadowColor);
    CGPathRef sheet = CGPathCreateWithRoundedRect(label, radius, radius, NULL);
    CGContextAddPath(context, sheet);
    CGContextSetFillColorWithColor(context, paperColor);
    CGContextFillPath(context);
    CGContextSetShadowWithColor(context, CGSizeZero, 0, NULL);
    CGContextAddPath(context, sheet);
    CGContextSetStrokeColorWithColor(context, outlineColor);
    CGContextSetLineWidth(context, border);
    CGContextStrokePath(context);
    CGPathRelease(sheet);
    CGFloat ink[] = {0.15, 0.14, 0.13, 1};
    drawTextIn(context, line, fontSize, 1, CGRectMake(CGRectGetMinX(label) + size.width * 0.04,
                                                      CGRectGetMinY(label) + size.width * 0.03, textWidth, caption.height),
               kCTTextAlignmentCenter, ink);
    CGContextRestoreGState(context);
    // The cover sticker, tilted the other way.
    CGPoint coverCentre = CGPointMake(size.width * 0.40, size.height * 0.60);
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, coverCentre.x, coverCentre.y);
    CGContextRotateCTM(context, -6 * M_PI / 180);
    CGContextTranslateCTM(context, -coverCentre.x, -coverCentre.y);
    CGRect cut = CGRectMake(coverCentre.x - coverSide / 2, coverCentre.y - coverSide / 2, coverSide, coverSide);
    CGContextSetShadowWithColor(context, CGSizeZero, size.width * 0.03, shadowColor);
    CGPathRef die = CGPathCreateWithRoundedRect(cut, coverSide * 0.16, coverSide * 0.16, NULL);
    CGContextAddPath(context, die);
    CGContextSetFillColorWithColor(context, paperColor);
    CGContextFillPath(context);
    CGContextSetShadowWithColor(context, CGSizeZero, 0, NULL);
    CGContextAddPath(context, die);
    CGContextSetStrokeColorWithColor(context, outlineColor);
    CGContextSetLineWidth(context, border);
    CGContextStrokePath(context);
    CGPathRef print = CGPathCreateWithRoundedRect(CGRectInset(cut, coverSide * 0.08, coverSide * 0.08),
                                                  coverSide * 0.12, coverSide * 0.12, NULL);
    if (art) {
        CGContextSaveGState(context);
        CGContextAddPath(context, print);
        CGContextClip(context);
        CGContextDrawImage(context, cut, cover);
        CGContextRestoreGState(context);
    } else {
        CGFloat mat[] = {0.85, 0.84, 0.82, 1};
        CGColorRef matColor = CGColorCreate(space, mat);
        CGContextSetFillColorWithColor(context, matColor);
        CGContextAddPath(context, print);
        CGContextFillPath(context);
        CGColorRelease(matColor);
    }
    CGPathRelease(print);
    CGPathRelease(die);
    CGContextRestoreGState(context);
    // A small star sticker pasted beside the cover's corner.
    CGPoint starCentre = CGPointMake(size.width * 0.80, size.height * 0.76);
    CGFloat starSide = size.width * 0.14;
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, starCentre.x, starCentre.y);
    CGContextRotateCTM(context, -12 * M_PI / 180);
    CGContextTranslateCTM(context, -starCentre.x, -starCentre.y);
    CGContextSetShadowWithColor(context, CGSizeZero, size.width * 0.02, shadowColor);
    CGContextSetFillColorWithColor(context, paperColor);
    CGPathRef backing = newStar(CGRectMake(starCentre.x - starSide * 0.65, starCentre.y - starSide * 0.65,
                                           starSide * 1.3, starSide * 1.3));
    CGContextAddPath(context, backing);
    CGContextFillPath(context);
    CGContextSetShadowWithColor(context, CGSizeZero, 0, NULL);
    CGContextAddPath(context, backing);
    CGContextSetStrokeColorWithColor(context, outlineColor);
    CGContextSetLineWidth(context, border);
    CGContextStrokePath(context);
    CGPathRelease(backing);
    CGFloat amber[] = {0.99, 0.78, 0.12, 1};
    CGColorRef amberColor = CGColorCreate(space, amber);
    CGContextSetFillColorWithColor(context, amberColor);
    CGPathRef star = newStar(CGRectMake(starCentre.x - starSide / 2, starCentre.y - starSide / 2, starSide, starSide));
    CGContextAddPath(context, star);
    CGContextFillPath(context);
    CGPathRelease(star);
    CGColorRelease(amberColor);
    CGContextRestoreGState(context);
    CGColorRelease(shadowColor);
    CGColorRelease(paperColor);
    CGColorRelease(outlineColor);
    CGColorSpaceRelease(space);
}

// Duotone: the tinted cover across the whole screen, the line on it. Two blend fills make the ramp, so no
// filter runs: the light tone holds the highlights, the cover's gray carries the detail and the dark tone
// lifts the shadows.
static void drawDuotone(CGContextRef context, CGImageRef cover, NSString *line, CGSize size) {
    CGRect bounds = (CGRect){CGPointZero, size};
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat dark[] = {0.10, 0.09, 0.24};
    CGFloat light[] = {0.95, 0.75, 0.55};
    if (cover && CGImageGetWidth(cover) > 1) {
        CGFloat scale = MAX(size.width / CGImageGetWidth(cover), size.height / CGImageGetHeight(cover));
        CGRect fill = CGRectMake((size.width - CGImageGetWidth(cover) * scale) / 2,
                                 (size.height - CGImageGetHeight(cover) * scale) / 2,
                                 CGImageGetWidth(cover) * scale, CGImageGetHeight(cover) * scale);
        CGContextSaveGState(context);
        CGContextClipToRect(context, bounds);
        CGContextSetRGBFillColor(context, light[0], light[1], light[2], 1);
        CGContextFillRect(context, bounds);
        CGContextSetBlendMode(context, kCGBlendModeMultiply);
        CGContextDrawImage(context, fill, cover);
        CGContextSetBlendMode(context, kCGBlendModePlusLighter);
        CGContextSetRGBFillColor(context, dark[0], dark[1], dark[2], 1);
        CGContextFillRect(context, bounds);
        CGContextRestoreGState(context);
    } else {
        CGGradientRef gradient = CGGradientCreateWithColorComponents(space,
            (CGFloat[]){dark[0], dark[1], dark[2], 1, light[0], light[1], light[2], 1}, (CGFloat[]){0, 1}, 2);
        CGContextDrawLinearGradient(context, gradient, CGPointZero, CGPointMake(0, size.height), 0);
        CGGradientRelease(gradient);
    }
    // Eased off a little, so the white line reads over the light tone.
    CGContextSetRGBFillColor(context, 0, 0, 0, 0.32);
    CGContextFillRect(context, bounds);
    CGFloat fontSize = size.width * 0.05;
    static const CGFloat white[] = {1, 1, 1};
    setWordsShadow(context, fontSize);
    CGSize drawn = lineSize(line, fontSize, size.width * 0.8);
    drawTextIn(context, line, fontSize, 1, CGRectMake(0, round(size.height * (1 - kCentreY) - drawn.height / 2),
                                                      size.width, drawn.height), kCTTextAlignmentCenter, white);
    CGContextSetShadowWithColor(context, CGSizeZero, 0, NULL);
    CGColorSpaceRelease(space);
}

// One frame of a composition: the backdrop, then the words and the art over it. Vinyl spins only when
// the clip animates; the others are one frame either way.
static void drawComposition(CGContextRef context, CGImageRef backdrop, CGImageRef cover, NSString *line, CGSize size,
                            double phase, SGLyricsClipComposition composition, BOOL animated) {
    if (composition == SGLyricsClipVinyl) {
        drawVinyl(context, backdrop, cover, line, size, phase, animated);
        return;
    }
    CGContextDrawImage(context, (CGRect){CGPointZero, size}, backdrop);
    switch (composition) {
        case SGLyricsClipPoster:
            drawPoster(context, cover, line, size);
            break;
        case SGLyricsClipMessages:
            drawMessages(context, cover, line, size);
            break;
        case SGLyricsClipPolaroid:
            drawPolaroid(context, cover, line, size);
            break;
        case SGLyricsClipStickers:
            drawStickers(context, cover, line, size);
            break;
        case SGLyricsClipDuotone:
            drawDuotone(context, cover, line, size);
            break;
        default:
            break;
    }
}

CGImageRef SGLyricsClipFrameIn(CGImageRef backdrop, CGImageRef cover, NSString *line, NSString *next, CGSize size,
                               SGLyricsClipStyle style, SGLyricsClipComposition composition) {
    return SGLyricsClipFrameInAtTime(backdrop, cover, line, next, size, style, composition, 0);
}

CGImageRef SGLyricsClipKaraokeFrame(CGImageRef backdrop, CGImageRef cover, CGSize size,
                                    SGLyricsClipStyle style, SGLyricsClipComposition composition,
                                    SGLyricsClipKaraokeSpec spec) {
    if (composition != SGLyricsClipWords) {
        return SGLyricsClipFrameInAtTime(backdrop, cover, spec.line, spec.next, size, style, composition, spec.songTime);
    }
    KaraokePlan plan = makeKaraokePlan(spec.previous, spec.line, spec.next, size);
    SGLyricsClipWord *autoWords = NULL;
    const SGLyricsClipWord *words = spec.words;
    NSUInteger wordCount = spec.wordCount;
    double clipDur = spec.clipDuration > 0 ? spec.clipDuration : (double)kLoopSeconds;
    double sungDur = spec.sungDuration > 0 ? spec.sungDuration : MIN(MAX(clipDur * 0.72, 1.2), 3.6);
    BOOL sweepEnabled = (style == SGLyricsClipAnimated || spec.elapsedInLine > 0.001 || spec.wordCount > 0);
    if (sweepEnabled && !words && spec.line.length > 0) {
        wordCount = buildAutoWords(spec.line, sungDur, &autoWords);
        words = autoWords;
    }
    CGContextRef context = newContext(size, NULL, 0);
    double breathPhase = isfinite(spec.songTime) ? spec.songTime / (double)kLoopSeconds : 0.0;
    double elapsed = MAX(0.0, spec.elapsedInLine);
    // When rendering the preview image for an animated clip at the start of a line, hold a slight
    // initial lead (0.12 s) so the first word is already beginning its sweep and matches early playback.
    if (style == SGLyricsClipAnimated && elapsed == 0.0 && wordCount > 0) {
        elapsed = MIN(0.12, words[0].end * 0.5);
    }
    drawKaraokeFrameInContext(context, backdrop, plan, spec.line, words, wordCount, elapsed, breathPhase, sweepEnabled, 0);
    CGImageRef frame = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    free(autoWords);
    freeKaraokePlan(plan);
    return frame;
}

BOOL SGLyricsClipWriteKaraoke(NSURL *file, CGImageRef backdrop, CGImageRef cover, CGSize size,
                              SGLyricsClipStyle style, SGLyricsClipComposition composition,
                              SGLyricsClipKaraokeSpec spec) {
    if (composition != SGLyricsClipWords) {
        return SGLyricsClipWriteInAtTime(file, backdrop, cover, spec.line, spec.next, size, style, composition, spec.songTime);
    }
    NSURL *partial = [file URLByAppendingPathExtension:@"partial"];
    [NSFileManager.defaultManager removeItemAtURL:partial error:nil];
    AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:partial fileType:AVFileTypeMPEG4 error:nil];
    if (!writer) return NO;
    double clipDur = style == SGLyricsClipAnimated
        ? MIN(MAX(spec.clipDuration > 0 ? spec.clipDuration : (double)kLoopSeconds, 2.0), 6.0)
        : (double)kStillSeconds;
    int32_t frames = style == SGLyricsClipAnimated ? MAX((int32_t)lround(clipDur * kFPS), kFPS * 2) : 1;
    CMTime length = style == SGLyricsClipAnimated ? CMTimeMake(frames, kFPS) : CMTimeMake(kStillSeconds, 1);
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:@{
        AVVideoCodecKey: AVVideoCodecTypeH264,
        AVVideoWidthKey: @(size.width),
        AVVideoHeightKey: @(size.height),
        AVVideoCompressionPropertiesKey: @{AVVideoAverageBitRateKey: @(2000000), AVVideoMaxKeyFrameIntervalKey: @(kFPS)},
    }];
    AVAssetWriterInputPixelBufferAdaptor *adaptor = [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:input
        sourcePixelBufferAttributes:@{
            (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
            (id)kCVPixelBufferWidthKey: @(size.width),
            (id)kCVPixelBufferHeightKey: @(size.height),
        }];
    if (![writer canAddInput:input]) return NO;
    [writer addInput:input];
    if (sg_inBackground || ![writer startWriting]) return NO;
    [writer startSessionAtSourceTime:kCMTimeZero];

    KaraokePlan plan = makeKaraokePlan(spec.previous, spec.line, spec.next, size);
    SGLyricsClipWord *autoWords = NULL;
    const SGLyricsClipWord *words = spec.words;
    NSUInteger wordCount = spec.wordCount;
    double sungDur = spec.sungDuration > 0 ? spec.sungDuration : MIN(MAX(clipDur * 0.72, 1.2), 3.6);
    BOOL sweepEnabled = (style == SGLyricsClipAnimated || spec.elapsedInLine > 0.001 || spec.wordCount > 0);
    if (sweepEnabled && !words && spec.line.length > 0) {
        wordCount = buildAutoWords(spec.line, sungDur, &autoWords);
        words = autoWords;
    }
    double baseSongTime = isfinite(spec.songTime) ? spec.songTime : 0.0;
    BOOL ok = YES;
    for (int32_t i = 0; i < frames && ok; i++) {
        awaitReady(writer, input);
        CVPixelBufferRef buffer = NULL;
        ok = writer.status == AVAssetWriterStatusWriting && adaptor.pixelBufferPool
            && CVPixelBufferPoolCreatePixelBuffer(NULL, adaptor.pixelBufferPool, &buffer) == kCVReturnSuccess;
        if (!ok) break;
        CVPixelBufferLockBaseAddress(buffer, 0);
        CGContextRef context = newContext(size, CVPixelBufferGetBaseAddress(buffer), CVPixelBufferGetBytesPerRow(buffer));
        double frameTime = style == SGLyricsClipAnimated ? (double)i / (double)kFPS : 0.0;
        double elapsed = MAX(0.0, spec.elapsedInLine) + frameTime;
        double breathPhase = (baseSongTime + frameTime) / (double)kLoopSeconds;
        CGFloat yOffset = 0;
        if (style == SGLyricsClipAnimated && spec.scrollIn && frameTime < 0.28) {
            double u = frameTime / 0.28;
            double ease = 1.0 - (1.0 - u) * (1.0 - u) * (1.0 - u);
            yOffset = -plan.activeFontSize * 0.42 * (CGFloat)(1.0 - ease);
        }
        drawKaraokeFrameInContext(context, backdrop, plan, spec.line, words, wordCount, elapsed, breathPhase, sweepEnabled, yOffset);
        CGContextRelease(context);
        CVPixelBufferUnlockBaseAddress(buffer, 0);
        ok = [adaptor appendPixelBuffer:buffer withPresentationTime:CMTimeMake(i, kFPS)];
        CVPixelBufferRelease(buffer);
    }
    free(autoWords);
    freeKaraokePlan(plan);
    if (!ok) {
        [writer cancelWriting];
        return NO;
    }
    [input markAsFinished];
    [writer endSessionAtSourceTime:length];
    if (!finishWithin(writer)) return NO;
    [NSFileManager.defaultManager removeItemAtURL:file error:nil];
    return [NSFileManager.defaultManager moveItemAtURL:partial toURL:file error:nil];
}

CGImageRef SGLyricsClipFrameInAtTime(CGImageRef backdrop, CGImageRef cover, NSString *line, NSString *next, CGSize size,
                                    SGLyricsClipStyle style, SGLyricsClipComposition composition, double from) {
    if (composition == SGLyricsClipWords) {
        SGLyricsClipKaraokeSpec spec = {
            .previous = nil, .line = line, .next = next,
            .words = NULL, .wordCount = 0,
            .elapsedInLine = 0, .sungDuration = 0, .clipDuration = kLoopSeconds,
            .songTime = isfinite(from) ? from : 0, .scrollIn = NO,
        };
        return SGLyricsClipKaraokeFrame(backdrop, cover, size, style, composition, spec);
    }
    CGContextRef context = newContext(size, NULL, 0);
    drawComposition(context, backdrop, cover, line, size, isfinite(from) ? from / kLoopSeconds : 0,
                    composition, style == SGLyricsClipAnimated);
    CGImageRef frame = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return frame;
}

BOOL SGLyricsClipWriteIn(NSURL *file, CGImageRef backdrop, CGImageRef cover, NSString *line, NSString *next, CGSize size,
                         SGLyricsClipStyle style, SGLyricsClipComposition composition) {
    return SGLyricsClipWriteInAtTime(file, backdrop, cover, line, next, size, style, composition, 0);
}

BOOL SGLyricsClipWriteInAtTime(NSURL *file, CGImageRef backdrop, CGImageRef cover, NSString *line, NSString *next, CGSize size,
                              SGLyricsClipStyle style, SGLyricsClipComposition composition, double from) {
    if (composition == SGLyricsClipWords) {
        SGLyricsClipKaraokeSpec spec = {
            .previous = nil, .line = line, .next = next,
            .words = NULL, .wordCount = 0,
            .elapsedInLine = 0, .sungDuration = 0, .clipDuration = kLoopSeconds,
            .songTime = isfinite(from) ? from : 0,
            .scrollIn = (style == SGLyricsClipAnimated),
        };
        return SGLyricsClipWriteKaraoke(file, backdrop, cover, size, style, composition, spec);
    }
    // Written beside the file and moved over it once whole, so a clip cut off halfway is never found.
    NSURL *partial = [file URLByAppendingPathExtension:@"partial"];
    [NSFileManager.defaultManager removeItemAtURL:partial error:nil];
    AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:partial fileType:AVFileTypeMPEG4 error:nil];
    if (!writer) return NO;
    BOOL spinning = style == SGLyricsClipAnimated && composition == SGLyricsClipVinyl;
    int32_t frames = spinning ? kLoopSeconds * kFPS : 1;
    CMTime length = CMTimeMake(spinning ? kLoopSeconds : kStillSeconds, 1);
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:@{
        AVVideoCodecKey: AVVideoCodecTypeH264,
        AVVideoWidthKey: @(size.width),
        AVVideoHeightKey: @(size.height),
        AVVideoCompressionPropertiesKey: @{AVVideoAverageBitRateKey: @(2000000), AVVideoMaxKeyFrameIntervalKey: @(kFPS)},
    }];
    AVAssetWriterInputPixelBufferAdaptor *adaptor = [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:input
        sourcePixelBufferAttributes:@{
            (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
            (id)kCVPixelBufferWidthKey: @(size.width),
            (id)kCVPixelBufferHeightKey: @(size.height),
        }];
    if (![writer canAddInput:input]) return NO;
    [writer addInput:input];
    if (sg_inBackground || ![writer startWriting]) return NO;
    [writer startSessionAtSourceTime:kCMTimeZero];
    CGImageRef vinylBase = composition == SGLyricsClipVinyl ? newVinylBaseImage(backdrop, line, size) : NULL;
    CGImageRef vinylDisc = composition == SGLyricsClipVinyl ? newVinylDiscImage(cover, size) : NULL;
    BOOL ok = YES;
    for (int32_t i = 0; i < frames && ok; i++) {
        awaitReady(writer, input);
        CVPixelBufferRef buffer = NULL;
        ok = writer.status == AVAssetWriterStatusWriting && adaptor.pixelBufferPool
            && CVPixelBufferPoolCreatePixelBuffer(NULL, adaptor.pixelBufferPool, &buffer) == kCVReturnSuccess;
        if (!ok) break;
        CVPixelBufferLockBaseAddress(buffer, 0);
        CGContextRef context = newContext(size, CVPixelBufferGetBaseAddress(buffer), CVPixelBufferGetBytesPerRow(buffer));
        double phase = (isfinite(from) ? from / kLoopSeconds : 0) + (double)i / frames;
        if (composition == SGLyricsClipVinyl) {
            drawVinylCached(context, vinylBase, vinylDisc, size, phase, style == SGLyricsClipAnimated);
        } else {
            drawComposition(context, backdrop, cover, line, size, phase, composition, style == SGLyricsClipAnimated);
        }
        CGContextRelease(context);
        CVPixelBufferUnlockBaseAddress(buffer, 0);
        ok = [adaptor appendPixelBuffer:buffer withPresentationTime:CMTimeMake(i, kFPS)];
        CVPixelBufferRelease(buffer);
    }
    CGImageRelease(vinylDisc);
    CGImageRelease(vinylBase);
    if (!ok) {
        [writer cancelWriting];
        return NO;
    }
    [input markAsFinished];
    [writer endSessionAtSourceTime:length];
    if (!finishWithin(writer)) return NO;
    [NSFileManager.defaultManager removeItemAtURL:file error:nil];
    return [NSFileManager.defaultManager moveItemAtURL:partial toURL:file error:nil];
}

NSString *SGLyricsClipLook(NSURL *motion, SGLyricsClipStyle style, SGLyricsClipComposition composition) {
    if (!motion) return [NSString stringWithFormat:@"%ld-%ld", (long)composition, (long)style];
    NSString *name = motion.lastPathComponent.stringByDeletingPathExtension;
    return [NSString stringWithFormat:@"m%@s%ld-%ld", name.length > 16 ? [name substringToIndex:16] : name, (long)style, (long)composition];
}

BOOL SGLyricsClipWrite(NSURL *file, CGImageRef backdrop, NSString *line, NSString *next, CGSize size, SGLyricsClipStyle style) {
    SGLyricsClipKaraokeSpec spec = {
        .previous = nil, .line = line, .next = next,
        .words = NULL, .wordCount = 0,
        .elapsedInLine = 0, .sungDuration = 0, .clipDuration = kLoopSeconds,
        .songTime = 0, .scrollIn = (style == SGLyricsClipAnimated),
    };
    return SGLyricsClipWriteKaraoke(file, backdrop, NULL, size, style, SGLyricsClipWords, spec);
}

typedef struct {
    CGSize stored, cut;
    double length;
} Motion;

static AVAssetTrack *motionTrack(AVURLAsset *asset, Motion *motion) {
    __block AVAssetTrack *track = nil;
    dispatch_semaphore_t loaded = dispatch_semaphore_create(0);
    [asset loadTracksWithMediaType:AVMediaTypeVideo completionHandler:^(NSArray<AVAssetTrack *> *tracks, NSError *error) {
        track = tracks.firstObject;
        dispatch_semaphore_signal(loaded);
    }];
    dispatch_semaphore_wait(loaded, DISPATCH_TIME_FOREVER);
    if (!track || !CGAffineTransformIsIdentity(track.preferredTransform)) return nil;
    CGSize stored = CGSizeMake(round(track.naturalSize.width), round(track.naturalSize.height));
    double length = CMTimeGetSeconds(track.timeRange.duration);
    if (stored.width < 16 || stored.height < 16 || !(length > 0)) return nil;
    CGSize cut = stored.width / stored.height > 0.75 ? CGSizeMake(stored.height * 0.75, stored.height)
                                                     : CGSizeMake(stored.width, stored.width / 0.75);
    *motion = (Motion){stored, CGSizeMake(floor(cut.width / 2) * 2, floor(cut.height / 2) * 2), length};
    return track;
}

static CGRect cutIn(Motion motion) {
    return CGRectMake(round((motion.stored.width - motion.cut.width) / 2), round((motion.stored.height - motion.cut.height) / 2),
                      motion.cut.width, motion.cut.height);
}

typedef struct {
    CGImageRef words;
    CGRect drawn;
    uint16_t *keep;
    CGRect soft;
    uint8_t *blurred;
    uint16_t *feather;
} Over;

static CGFloat dimAt(size_t y, size_t height) {
    CGFloat reach = height * kBandReach, t = (y - (height * kCentreY - reach)) / (2 * reach);
    if (t <= 0 || t >= 1) return kMotionDim;
    CGFloat edge = MIN(MIN(t, 1 - t) / 0.3, 1);
    return kMotionDim + (kBandDim - kMotionDim) * edge;
}

static Over makeOver(Motion motion, NSString *previous, NSString *line, NSString *next) {
    Over over = {0};
    over.words = newWords(previous, line, next, motion.cut, &over.drawn);
    size_t rows = (size_t)motion.cut.height;
    over.keep = malloc(rows * sizeof(uint16_t));
    for (size_t y = 0; y < rows; y++) over.keep[y] = (uint16_t)round(256 * (1 - dimAt(y, rows)));
    if (!over.words) return over;
    CGRect cut = cutIn(motion);
    over.soft = CGRectMake(cut.origin.x, cut.origin.y + over.drawn.origin.y, cut.size.width, over.drawn.size.height);
    size_t width = (size_t)over.soft.size.width, height = (size_t)over.soft.size.height;
    size_t fade = MAX(MIN((size_t)(motion.cut.width * kFont), height / 2), 1);
    over.blurred = malloc(width * height * 4);
    over.feather = malloc(height * sizeof(uint16_t));
    for (size_t y = 0; y < height; y++) over.feather[y] = (uint16_t)(256 * MIN(1.0, MIN(y, height - 1 - y) / (double)fade));
    return over;
}

static void freeOver(Over over) {
    CGImageRelease(over.words);
    free(over.keep);
    free(over.blurred);
    free(over.feather);
}

static BOOL drawOver(CVPixelBufferRef buffer, Motion motion, Over over) {
    CVPixelBufferLockBaseAddress(buffer, 0);
    uint8_t *base = CVPixelBufferGetBaseAddress(buffer);
    size_t bytesPerRow = CVPixelBufferGetBytesPerRow(buffer);
    CGRect cut = cutIn(motion);
    size_t frameWidth = CVPixelBufferGetWidth(buffer), frameHeight = CVPixelBufferGetHeight(buffer);
    CGRect frame = CGRectMake(0, 0, frameWidth, frameHeight);
    if (!base || CVPixelBufferIsPlanar(buffer) || CVPixelBufferGetPixelFormatType(buffer) != kCVPixelFormatType_32BGRA
        || frameWidth != (size_t)motion.stored.width || frameHeight != (size_t)motion.stored.height || bytesPerRow < frameWidth * 4
        || !CGRectContainsRect(frame, cut) || (over.blurred && !CGRectContainsRect(frame, over.soft))) {
        CVPixelBufferUnlockBaseAddress(buffer, 0);
        return NO;
    }
    if (over.blurred) {
        size_t top = (size_t)(motion.stored.height - CGRectGetMaxY(over.soft)), height = (size_t)over.soft.size.height;
        size_t width = (size_t)over.soft.size.width, rowBytes = width * 4;
        uint8_t *rows = base + top * bytesPerRow + (size_t)over.soft.origin.x * 4;
        vImage_Buffer from = {rows, height, width, bytesPerRow}, to = {over.blurred, height, width, rowBytes};
        uint32_t kernel = (uint32_t)(width * kSoftWidth) | 1;
        if (vImageTentConvolve_ARGB8888(&from, &to, NULL, 0, 0, kernel, kernel, NULL, kvImageEdgeExtend) == kvImageNoError) {
            for (size_t y = 0; y < height; y++) {
                uint8_t *sharp = rows + y * bytesPerRow;
                const uint8_t *soft = over.blurred + y * rowBytes;
                uint16_t share = over.feather[y];
                if (share == 256) memcpy(sharp, soft, rowBytes);
                else if (share) for (size_t i = 0; i < rowBytes; i++) sharp[i] += (uint8_t)(((soft[i] - sharp[i]) * share) >> 8);
            }
        }
    }
    size_t top = (size_t)cut.origin.y, width = (size_t)cut.size.width;
    for (size_t y = 0; y < (size_t)cut.size.height; y++) {
        uint32_t *pixel = (uint32_t *)(base + (top + y) * bytesPerRow) + (size_t)cut.origin.x, keep = over.keep[y];
        for (size_t x = 0; x < width; x++) {
            uint32_t v = pixel[x];
            pixel[x] = (((v & 0x00FF00FFu) * keep >> 8) & 0x00FF00FFu)
                     | (((v & 0x0000FF00u) * keep >> 8) & 0x0000FF00u) | (v & 0xFF000000u);
        }
    }
    if (over.words) {
        CGContextRef context = newContext(motion.stored, base, bytesPerRow);
        CGContextDrawImage(context, CGRectOffset(over.drawn, cut.origin.x, cut.origin.y), over.words);
        CGContextRelease(context);
    }
    CVPixelBufferUnlockBaseAddress(buffer, 0);
    return YES;
}

static BOOL eachFrame(AVURLAsset *asset, AVAssetTrack *track, Motion motion, double from, double seconds,
                      BOOL (^each)(CMSampleBufferRef sample)) {
    int32_t scale = 600;
    double at = fmod(MAX(from, 0), motion.length), done = 0, due = 0;
    while (seconds - done > 0.01) {
        double take = MIN(motion.length - at, seconds - done);
        AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:nil];
        AVAssetReaderTrackOutput *output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:track outputSettings:@{
            (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
        }];
        output.alwaysCopiesSampleData = YES;
        if (!reader || ![reader canAddOutput:output]) return NO;
        [reader addOutput:output];
        reader.timeRange = CMTimeRangeMake(CMTimeMakeWithSeconds(at, scale), CMTimeMakeWithSeconds(take, scale));
        if (![reader startReading]) return NO;
        CMSampleBufferRef sample;
        while ((sample = [output copyNextSampleBuffer])) {
            CMTime time = CMTimeMakeWithSeconds(done + MAX(CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample)) - at, 0), scale);
            CMSampleBufferRef timed = NULL;
            CMSampleTimingInfo timing = {kCMTimeInvalid, time, kCMTimeInvalid};
            BOOL keep = CMTimeGetSeconds(time) >= due - 0.002 && CMTimeGetSeconds(time) < done + take
                && CMSampleBufferGetImageBuffer(sample)
                && CMSampleBufferCreateCopyWithNewTiming(NULL, sample, 1, &timing, &timed) == noErr;
            CFRelease(sample);
            if (!keep) continue;
            due = due + 1.0 / kMotionFPS < CMTimeGetSeconds(time)
                ? CMTimeGetSeconds(time) + 0.5 / kMotionFPS : due + 1.0 / kMotionFPS;
            BOOL more = each(timed);
            CFRelease(timed);
            if (!more) {
                [reader cancelReading];
                return YES;
            }
        }
        if (reader.status != AVAssetReaderStatusCompleted) return NO;
        done += take;
        at = 0;
    }
    return YES;
}

CGImageRef SGLyricsClipMotionFrame(NSURL *motionFile, NSString *previous, NSString *line, NSString *next, double from) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:motionFile options:nil];
    Motion motion;
    AVAssetTrack *track = motionTrack(asset, &motion);
    if (!track) return NULL;
    Over over = makeOver(motion, previous, line, next);
    __block CGImageRef frame = NULL;
    eachFrame(asset, track, motion, from, motion.length, ^BOOL(CMSampleBufferRef sample) {
        CVPixelBufferRef buffer = CMSampleBufferGetImageBuffer(sample);
        if (!drawOver(buffer, motion, over)) return NO;
        CVPixelBufferLockBaseAddress(buffer, kCVPixelBufferLock_ReadOnly);
        CGContextRef context = newContext(motion.stored, CVPixelBufferGetBaseAddress(buffer), CVPixelBufferGetBytesPerRow(buffer));
        CGImageRef whole = CGBitmapContextCreateImage(context);
        CGContextRelease(context);
        CVPixelBufferUnlockBaseAddress(buffer, kCVPixelBufferLock_ReadOnly);
        frame = CGImageCreateWithImageInRect(whole, cutIn(motion));
        CGImageRelease(whole);
        return NO;
    });
    freeOver(over);
    return frame;
}

BOOL SGLyricsClipWriteOverMotion(NSURL *file, NSURL *motionFile, NSString *previous, NSString *line, NSString *next,
                                 double from, double seconds) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:motionFile options:nil];
    Motion motion;
    AVAssetTrack *track = motionTrack(asset, &motion);
    if (!track) return NO;
    seconds = MIN(seconds, motion.length);
    NSURL *partial = [file URLByAppendingPathExtension:@"partial"];
    [NSFileManager.defaultManager removeItemAtURL:partial error:nil];
    AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:partial fileType:AVFileTypeMPEG4 error:nil];
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:@{
        AVVideoCodecKey: AVVideoCodecTypeH264,
        AVVideoWidthKey: @(motion.cut.width),
        AVVideoHeightKey: @(motion.cut.height),
        AVVideoScalingModeKey: AVVideoScalingModeResizeAspectFill,
        AVVideoCompressionPropertiesKey: @{AVVideoAverageBitRateKey: @(motion.cut.width * motion.cut.height * 3)},
    }];
    if (!writer || ![writer canAddInput:input]) return NO;
    [writer addInput:input];
    if (sg_inBackground || ![writer startWriting]) return NO;
    [writer startSessionAtSourceTime:kCMTimeZero];
    Over over = makeOver(motion, previous, line, next);
    __block BOOL ok = YES, any = NO;
    BOOL read = eachFrame(asset, track, motion, from, seconds, ^BOOL(CMSampleBufferRef sample) {
        if (!drawOver(CMSampleBufferGetImageBuffer(sample), motion, over)) {
            ok = NO;
            return NO;
        }
        awaitReady(writer, input);
        ok = writer.status == AVAssetWriterStatusWriting && [input appendSampleBuffer:sample];
        any = YES;
        return ok;
    });
    freeOver(over);
    if (!read || !ok || !any) {
        [writer cancelWriting];
        return NO;
    }
    [input markAsFinished];
    [writer endSessionAtSourceTime:CMTimeMakeWithSeconds(seconds, 600)];
    if (!finishWithin(writer)) return NO;
    [NSFileManager.defaultManager removeItemAtURL:file error:nil];
    return [NSFileManager.defaultManager moveItemAtURL:partial toURL:file error:nil];
}

// A clip without the encoder: the frame as JPEG, its bytes stored as they are, held for `seconds` in a QuickTime
// movie. For the background, where iOS refuses the encoder; it takes a few milliseconds.
BOOL SGLyricsClipWriteStill(NSURL *file, CGImageRef frame, double seconds) {
    if (!file || !frame) return NO;
    NSMutableData *jpeg = [NSMutableData data];
    CGImageDestinationRef destination = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)jpeg, CFSTR("public.jpeg"), 1, NULL);
    if (!destination) return NO;
    CGImageDestinationAddImage(destination, frame,
                               (__bridge CFDictionaryRef)@{(__bridge id)kCGImageDestinationLossyCompressionQuality: @0.85});
    BOOL encoded = CGImageDestinationFinalize(destination);
    CFRelease(destination);
    if (!encoded) return NO;
    CMVideoFormatDescriptionRef format = NULL;
    if (CMVideoFormatDescriptionCreate(NULL, kCMVideoCodecType_JPEG, (int32_t)CGImageGetWidth(frame),
                                       (int32_t)CGImageGetHeight(frame), NULL, &format) != noErr) return NO;
    NSURL *partial = [file URLByAppendingPathExtension:@"partial"];
    [NSFileManager.defaultManager removeItemAtURL:partial error:nil];
    AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:partial fileType:AVFileTypeQuickTimeMovie error:nil];
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:nil
                                                                 sourceFormatHint:format];
    input.expectsMediaDataInRealTime = NO;
    if (!writer || ![writer canAddInput:input]) {
        CFRelease(format);
        return NO;
    }
    [writer addInput:input];
    if (![writer startWriting]) {
        CFRelease(format);
        return NO;
    }
    [writer startSessionAtSourceTime:kCMTimeZero];
    int32_t held = (int32_t)MAX(2, MIN(ceil(seconds), 8));
    BOOL ok = YES;
    for (int32_t i = 0; i < held && ok; i++) {
        CMBlockBufferRef block = NULL;
        ok = CMBlockBufferCreateWithMemoryBlock(NULL, NULL, jpeg.length, NULL, NULL, 0, jpeg.length,
                                                kCMBlockBufferAssureMemoryNowFlag, &block) == noErr;
        if (!ok) break;
        CMBlockBufferReplaceDataBytes(jpeg.bytes, block, 0, jpeg.length);
        CMSampleTimingInfo timing = {CMTimeMake(1, 1), CMTimeMake(i, 1), kCMTimeInvalid};
        size_t size = jpeg.length;
        CMSampleBufferRef sample = NULL;
        ok = CMSampleBufferCreateReady(NULL, block, format, 1, 1, &timing, 1, &size, &sample) == noErr;
        CFRelease(block);
        if (!ok) break;
        awaitReady(writer, input);
        ok = [input appendSampleBuffer:sample];
        CFRelease(sample);
    }
    CFRelease(format);
    if (!ok) {
        [writer cancelWriting];
        return NO;
    }
    [input markAsFinished];
    [writer endSessionAtSourceTime:CMTimeMake(held, 1)];
    if (!finishWithin(writer)) return NO;
    [NSFileManager.defaultManager removeItemAtURL:file error:nil];
    return [NSFileManager.defaultManager moveItemAtURL:partial toURL:file error:nil];
}

// The sweep without the encoder, lit the way Apple Music lights a line, and a little further:
//  - the line waits at a third of white; each word fills from the left with a soft edge, at its own syllable timing;
//  - a word rises a touch as it is sung and stays up, so the sung part of the line sits a hair above the rest;
//  - a held note (a word sung for most of a second or more) swells slightly and glows while it is held, then settles;
//  - the blurred cover behind holds still, so only the line's own band changes from frame to frame and only that band
//    is drawn again; a frame that shows nothing new (between words, after the line) is not drawn or stored at all.
// Drawn kSweepFPS times a second while the line is sung, and on until a held note has settled; each drawing is
// stored as a JPEG frame (SGLyricsClipWriteStill stores its one the same way), the last held to the clip's end. The
// line is laid out once into three images (dim, lit, glow); each frame places every word's slice of them, moved and
// scaled as that word is. Only the words look (SGLyricsClipWords) sweeps; NO for the others and for a line with
// nothing to sweep, which take a still instead.
// 30 a second, as smooth as the lock screen plays it; only frames that differ from the last are drawn and stored.
static const double kSweepFPS = 30, kSweepSlowestFPS = 8;
// The share of the line's sung length a clip may take to write before its frames are spaced out.
static const double kSweepBudget = 0.35;
static const CGFloat kSweepQuality = 0.92;   // text edges smear below this
static const CGFloat kSweepDim = 0.34;       // the line not yet sung
static const CGFloat kSweepFeather = 0.55;   // the fill's soft edge, as a share of the font size
static const CGFloat kSweepLift = 0.07;      // how far a sung word rises, as a share of the font size
static const CGFloat kSweepGlow = 0.09;      // the lit words' faint glow, as a share of the font size
static const double kHeldNote = 0.9;         // seconds: a word held this long glows and swells
static const double kHeldSettle = 0.6;       // seconds a held note takes to settle after it ends
static const CGFloat kHeldGlow = 0.55, kHeldGlowBlur = 0.32, kHeldSwell = 0.05;
static const CGFloat kBreathe = 0.035;   // how much larger than the screen the still cover is drawn, as a share

static NSData *jpegOf(CGImageRef image, CGFloat quality) {
    NSMutableData *jpeg = [NSMutableData data];
    CGImageDestinationRef destination = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)jpeg, CFSTR("public.jpeg"), 1, NULL);
    if (!destination) return nil;
    CGImageDestinationAddImage(destination, image,
                               (__bridge CFDictionaryRef)@{(__bridge id)kCGImageDestinationLossyCompressionQuality: @(quality)});
    BOOL done = CGImageDestinationFinalize(destination);
    CFRelease(destination);
    return done ? jpeg : nil;
}

static BOOL appendJPEG(AVAssetWriter *writer, AVAssetWriterInput *input, CMVideoFormatDescriptionRef format,
                       NSData *jpeg, CMTime at, CMTime duration) {
    CMBlockBufferRef block = NULL;
    if (CMBlockBufferCreateWithMemoryBlock(NULL, NULL, jpeg.length, NULL, NULL, 0, jpeg.length,
                                           kCMBlockBufferAssureMemoryNowFlag, &block) != noErr) return NO;
    CMBlockBufferReplaceDataBytes(jpeg.bytes, block, 0, jpeg.length);
    CMSampleTimingInfo timing = {duration, at, kCMTimeInvalid};
    size_t size = jpeg.length;
    CMSampleBufferRef sample = NULL;
    OSStatus made = CMSampleBufferCreateReady(NULL, block, format, 1, 1, &timing, 1, &size, &sample);
    CFRelease(block);
    if (made != noErr) return NO;
    awaitReady(writer, input);
    BOOL appended = [input appendSampleBuffer:sample];
    CFRelease(sample);
    return appended;
}

// The line laid out in `box` in white at `alpha`; the caller releases it.
static CTFrameRef sweepFrame(NSString *line, CGFloat fontSize, CGFloat alpha, CGRect box) CF_RETURNS_RETAINED {
    CTFontRef font = lineFont(fontSize);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat rgba[] = {1, 1, 1, alpha};
    CGColorRef color = CGColorCreate(space, rgba);
    NSAttributedString *attr = [[NSAttributedString alloc] initWithString:line attributes:@{
        (id)kCTFontAttributeName: (__bridge id)font,
        (id)kCTForegroundColorAttributeName: (__bridge id)color,
    }];
    CGColorRelease(color);
    CGColorSpaceRelease(space);
    CFRelease(font);
    CTFramesetterRef setter = CTFramesetterCreateWithAttributedString((__bridge CFAttributedStringRef)attr);
    CGPathRef path = CGPathCreateWithRect(box, NULL);
    CTFrameRef frame = CTFramesetterCreateFrame(setter, CFRangeMake(0, 0), path, NULL);
    CGPathRelease(path);
    CFRelease(setter);
    return frame;
}

// `frame` alone on a clear image of `size`, with a shadow (`gray`, `alpha`, `blur`); `haloOnly` keeps just the
// shadow, the text itself drawn off the image and its shadow thrown back on.
static CGImageRef newSweepLayer(CTFrameRef frame, CGSize size, CGFloat gray, CGFloat alpha, CGFloat blur, BOOL haloOnly) CF_RETURNS_RETAINED {
    CGContextRef context = newContext(size, NULL, 0);
    if (!context) return NULL;
    CGContextClearRect(context, (CGRect){CGPointZero, size});
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat shade[] = {gray, gray, gray, alpha};
    CGColorRef shadow = CGColorCreate(space, shade);
    CGFloat away = haloOnly ? size.width * 2 : 0;
    CGContextSetShadowWithColor(context, CGSizeMake(-away, 0), blur, shadow);
    CGColorRelease(shadow);
    CGColorSpaceRelease(space);
    CGContextTranslateCTM(context, away, 0);
    CTFrameDraw(frame, context);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}

// A held note's halo alone: the line laid out as ever, only `range` given colour, its glow kept and cut out around
// it (in `place`), so no other word's light comes with it.
static CGImageRef newHeldHalo(NSString *line, CGFloat fontSize, CGRect box, NSRange range, CGRect around, CGSize size,
                              CGRect *place) CF_RETURNS_RETAINED {
    CTFontRef font = lineFont(fontSize);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat clear[] = {1, 1, 1, 0}, white[] = {1, 1, 1, 1};
    CGColorRef none = CGColorCreate(space, clear), lit = CGColorCreate(space, white);
    NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:line attributes:@{
        (id)kCTFontAttributeName: (__bridge id)font,
        (id)kCTForegroundColorAttributeName: (__bridge id)none,
    }];
    [attr addAttribute:(id)kCTForegroundColorAttributeName value:(__bridge id)lit range:range];
    CGColorRelease(none);
    CGColorRelease(lit);
    CGColorSpaceRelease(space);
    CFRelease(font);
    CTFramesetterRef setter = CTFramesetterCreateWithAttributedString((__bridge CFAttributedStringRef)attr);
    CGPathRef path = CGPathCreateWithRect(box, NULL);
    CTFrameRef frame = CTFramesetterCreateFrame(setter, CFRangeMake(0, 0), path, NULL);
    CGPathRelease(path);
    CFRelease(setter);
    CGImageRef halo = newSweepLayer(frame, size, 1, 1, fontSize * kHeldGlowBlur, YES);
    CFRelease(frame);
    if (!halo) return NULL;
    CGRect cut = CGRectIntegral(CGRectIntersection(CGRectInset(around, -fontSize * 1.2, -fontSize * 1.2), (CGRect){CGPointZero, size}));
    *place = cut;
    CGImageRef piece = CGImageCreateWithImageInRect(halo, CGRectMake(cut.origin.x, size.height - CGRectGetMaxY(cut), cut.size.width, cut.size.height));
    CGImageRelease(halo);
    return piece;
}

static double smooth(double u) {
    u = MIN(MAX(u, 0.0), 1.0);
    return u * u * (3.0 - 2.0 * u);
}

// One word's part of one row: the characters it draws (the word, and the spaces and marks up to the next one).
typedef struct {
    CFIndex from, to;
    double start, end;          // its word's timing, seconds into the line
    NSUInteger wordFrom, wordTo;
    CTLineRef line;
    CGFloat left;               // where the row's text starts
    CGRect slice;               // its place: the row's band, from its first character to its last
    int halo;                   // its held note's halo, drawn with the piece the word starts in; -1 for none
} SweepPiece;

enum { kSweepMostHalos = 4 };

static CGFloat xAt(SweepPiece p, double index) {
    CFIndex whole = (CFIndex)floor(index);
    double fraction = index - (double)whole;
    CGFloat x0 = CTLineGetOffsetForStringIndex(p.line, whole, NULL);
    CGFloat x1 = CTLineGetOffsetForStringIndex(p.line, MIN(whole + 1, p.to), NULL);
    return p.left + x0 + (x1 - x0) * (CGFloat)fraction;
}

static int byLocation(const void *a, const void *b) {
    NSUInteger x = ((const SGLyricsClipWord *)a)->location, y = ((const SGLyricsClipWord *)b)->location;
    return x < y ? -1 : x > y;
}

// A grey ramp, white to black left to right, for the fill's soft edge as one masked draw.
static CGImageRef newRampMask(void) CF_RETURNS_RETAINED {
    enum { kRamp = 64 };
    CGColorSpaceRef grey = CGColorSpaceCreateDeviceGray();
    CGContextRef context = CGBitmapContextCreate(NULL, kRamp, 1, 8, kRamp, grey, (CGBitmapInfo)kCGImageAlphaNone);
    CGColorSpaceRelease(grey);
    if (!context) return NULL;
    uint8_t *ramp = CGBitmapContextGetData(context);
    for (int i = 0; i < kRamp; i++) ramp[i] = (uint8_t)lround(255 * smooth(1 - (i + 0.5) / kRamp));
    CGImageRef mask = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return mask;
}

// What one frame shows, coarsely: where each piece's fill has reached (in pixels), how far it has risen and how much
// its held note glows. Two frames with the same print look the same, so the second is not drawn or stored.
static uint64_t printStep(uint64_t print, int64_t value) {
    return (print ^ (uint64_t)value) * 1099511628211ULL;
}

SGLyricsClipSweepStats SGLyricsClipLastSweep;
double SGLyricsClipSweepSlowdown = 1;

BOOL SGLyricsClipWriteSweep(NSURL *file, CGImageRef backdrop, CGSize size, SGLyricsClipStyle style,
                            SGLyricsClipComposition composition, SGLyricsClipKaraokeSpec spec) {
    CFAbsoluteTime began = CFAbsoluteTimeGetCurrent();
    SGLyricsClipLastSweep = (SGLyricsClipSweepStats){0};
    if (!file || composition != SGLyricsClipWords || !spec.line.length) return NO;
    BOOL sweepEnabled = style == SGLyricsClipAnimated || spec.elapsedInLine > 0.001 || spec.wordCount > 0;
    if (!sweepEnabled) return NO;
    double clipDur = MIN(MAX(spec.clipDuration > 0 ? spec.clipDuration : (double)kLoopSeconds, 2.0), 8.0);
    double sungDur = spec.sungDuration > 0 ? spec.sungDuration : MIN(MAX(clipDur * 0.72, 1.2), 3.6);
    KaraokePlan plan = makeKaraokePlan(spec.previous, spec.line, spec.next, size);
    if (CGRectIsEmpty(plan.lineBox)) {
        freeKaraokePlan(plan);
        return NO;
    }
    NSUInteger length = spec.line.length;
    SGLyricsClipWord *words = NULL;
    NSUInteger wordCount = 0;
    if (spec.words && spec.wordCount) {
        words = malloc(spec.wordCount * sizeof(SGLyricsClipWord));
        for (NSUInteger i = 0; i < spec.wordCount; i++) {
            SGLyricsClipWord w = spec.words[i];
            if (w.location >= length || !w.length) continue;
            w.length = MIN(w.length, length - w.location);
            words[wordCount++] = w;
        }
        qsort(words, wordCount, sizeof(SGLyricsClipWord), byLocation);
    }
    if (!wordCount) {
        free(words);
        wordCount = buildAutoWords(spec.line, sungDur, &words);
    }
    CGFloat fontSize = plan.activeFontSize;
    CGRect bounds = {CGPointZero, size};
    CTFrameRef layout = sweepFrame(spec.line, fontSize, 1, plan.lineBox);
    CTFrameRef dimLayout = sweepFrame(spec.line, fontSize, kSweepDim, plan.lineBox);
    CGImageRef dimImage = newSweepLayer(dimLayout, size, 0, kShadowAlpha * 0.8, fontSize * kShadowBlur, NO);
    CGImageRef litImage = newSweepLayer(layout, size, 1, 0.4, fontSize * kSweepGlow, NO);
    CGImageRef ramp = newRampMask();

    // The rows, each a band across the box from its line's top to its bottom, reaching halfway to the rows beside
    // it and no further (or the row being sung lit the tops of the next row's letters); the outer edges get room for
    // the glow and the lift. Rows run down the box, so row i - 1 sits above row i.
    CFArrayRef lines = CTFrameGetLines(layout);
    CFIndex rowCount = CFArrayGetCount(lines);
    CGPoint *origins = calloc(MAX(rowCount, 1), sizeof(CGPoint));
    CGRect *bands = calloc(MAX(rowCount, 1), sizeof(CGRect));
    CTFrameGetLineOrigins(layout, CFRangeMake(0, 0), origins);
    CGFloat pad = fontSize * 0.45;
    for (CFIndex i = 0; i < rowCount; i++) {
        CGFloat ascent = 0, descent = 0;
        CTLineGetTypographicBounds(CFArrayGetValueAtIndex(lines, i), &ascent, &descent, NULL);
        CGFloat y = plan.lineBox.origin.y + origins[i].y;
        bands[i] = CGRectMake(0, y - descent, size.width, ascent + descent);
    }
    CGRect *tight = calloc(MAX(rowCount, 1), sizeof(CGRect));
    memcpy(tight, bands, MAX(rowCount, 1) * sizeof(CGRect));
    for (CFIndex i = 0; i < rowCount; i++) {
        CGFloat bottom = CGRectGetMinY(tight[i]), top = CGRectGetMaxY(tight[i]);
        CGFloat below = i + 1 < rowCount ? (bottom + CGRectGetMaxY(tight[i + 1])) / 2 : bottom - pad;
        CGFloat above = i > 0 ? (top + CGRectGetMinY(tight[i - 1])) / 2 : top + pad;
        bands[i] = CGRectMake(0, MIN(below, bottom), size.width, MAX(above, top) - MIN(below, bottom));
    }
    free(tight);
    // Everything a frame can change: the rows, and room around them for the rise, the swell and the halos.
    CGRect changing = CGRectNull;
    for (CFIndex i = 0; i < rowCount; i++) changing = CGRectUnion(changing, bands[i]);
    changing = CGRectIntegral(CGRectIntersection(CGRectInset(changing, 0, -fontSize * 1.4), bounds));

    // The pieces: each word takes the characters from its own start (the line's, for the first) to the next word's.
    SweepPiece *pieces = calloc(MAX(wordCount * MAX(rowCount, 1), 1), sizeof(SweepPiece));
    NSUInteger pieceCount = 0;
    for (NSUInteger w = 0; w < wordCount; w++) {
        CFIndex from = w == 0 ? 0 : (CFIndex)words[w].location;
        CFIndex to = w + 1 < wordCount ? (CFIndex)words[w + 1].location : (CFIndex)length;
        for (CFIndex r = 0; r < rowCount; r++) {
            CTLineRef line = CFArrayGetValueAtIndex(lines, r);
            CFRange range = CTLineGetStringRange(line);
            CFIndex a = MAX(from, range.location), b = MIN(to, range.location + range.length);
            if (a >= b) continue;
            SweepPiece p = {
                .from = a, .to = b, .start = words[w].start, .end = words[w].end,
                .wordFrom = words[w].location, .wordTo = words[w].location + words[w].length,
                .line = line, .left = plan.lineBox.origin.x + origins[r].x, .halo = -1,
            };
            // A row's first and last pieces reach out to the box's edges, for letters that overhang.
            CGFloat x0 = a == range.location ? 0 : xAt(p, (double)a);
            CGFloat x1 = b == range.location + range.length ? size.width : xAt(p, (double)b);
            p.slice = CGRectMake(x0, bands[r].origin.y, x1 - x0, bands[r].size.height);
            pieces[pieceCount++] = p;
        }
    }
    free(bands);
    // The held notes' halos, the first few of them.
    CGImageRef halos[kSweepMostHalos] = {NULL};
    CGRect haloPlaces[kSweepMostHalos];
    int haloCount = 0;
    for (NSUInteger k = 0; k < pieceCount && haloCount < kSweepMostHalos; k++) {
        SweepPiece *p = &pieces[k];
        if (p->end - p->start < kHeldNote || (CFIndex)p->wordFrom < p->from || (CFIndex)p->wordFrom >= p->to) continue;
        CFIndex to = MIN((CFIndex)p->wordTo, p->to);
        CGRect word = CGRectMake(xAt(*p, (double)p->wordFrom), p->slice.origin.y, xAt(*p, (double)to) - xAt(*p, (double)p->wordFrom), p->slice.size.height);
        halos[haloCount] = newHeldHalo(spec.line, fontSize, plan.lineBox, NSMakeRange(p->wordFrom, (NSUInteger)(to - (CFIndex)p->wordFrom)),
                                       word, size, &haloPlaces[haloCount]);
        if (halos[haloCount]) p->halo = haloCount++;
    }

    double start = MAX(0.0, spec.elapsedInLine);
    double lastEnd = sungDur;
    BOOL anyHeld = NO;
    for (NSUInteger i = 0; i < wordCount; i++) {
        lastEnd = MAX(lastEnd, words[i].end);
        if (words[i].end - words[i].start >= kHeldNote) anyHeld = YES;
    }
    // On while the line is sung and a held note settles; after that the last drawing holds.
    double sweep = MIN(MAX(lastEnd + (anyHeld ? kHeldSettle : 0.15) - start, 0.0) + 1.0 / kSweepFPS, clipDur);

    // What does not move is drawn once: the cover, still (it used to drift, which changed every pixel of every frame
    // and so had every frame drawn and stored whole), and the lines beside this one.
    CGContextRef paint = newContext(size, NULL, 0);
    CGImageRef still = NULL;
    if (paint) {
        CGContextSetRGBFillColor(paint, 0.11, 0.11, 0.12, 1);
        CGContextFillRect(paint, bounds);
        if (backdrop) {
            CGFloat grow = 1 + kBreathe * 0.75;
            CGSize drawn = CGSizeMake(size.width * grow, size.height * grow);
            CGContextDrawImage(paint, CGRectMake((size.width - drawn.width) / 2, (size.height - drawn.height) / 2,
                                                 drawn.width, drawn.height), backdrop);
        }
        if (plan.neighboursImage) CGContextDrawImage(paint, bounds, plan.neighboursImage);
        still = CGBitmapContextCreateImage(paint);
    }
    // Each frame draws only within `changing`, so the layers are cut to it once: a draw of a whole-frame image, even
    // clipped to a sliver, cost more than the sliver.
    CGRect cut = CGRectMake(changing.origin.x, size.height - CGRectGetMaxY(changing), changing.size.width, changing.size.height);
    CGImageRef stillBand = still ? CGImageCreateWithImageInRect(still, cut) : NULL;
    CGImageRef dimBand = dimImage ? CGImageCreateWithImageInRect(dimImage, cut) : NULL;
    CGImageRef litBand = litImage ? CGImageCreateWithImageInRect(litImage, cut) : NULL;
    double drawSeconds = 0, encodeSeconds = 0, frameSeconds = 0;

    NSURL *partial = [file URLByAppendingPathExtension:@"partial"];
    [NSFileManager.defaultManager removeItemAtURL:partial error:nil];
    AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:partial fileType:AVFileTypeQuickTimeMovie error:nil];
    CMVideoFormatDescriptionRef format = NULL;
    AVAssetWriterInput *input = nil;
    BOOL ok = writer && paint && stillBand && dimBand && litBand && layout && dimLayout && ramp
        && CMVideoFormatDescriptionCreate(NULL, kCMVideoCodecType_JPEG, (int32_t)size.width, (int32_t)size.height, NULL, &format) == noErr;
    if (ok) {
        input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:nil sourceFormatHint:format];
        input.expectsMediaDataInRealTime = NO;
        ok = [writer canAddInput:input];
        if (ok) [writer addInput:input];
        ok = ok && [writer startWriting];
        if (ok) [writer startSessionAtSourceTime:kCMTimeZero];
    }
    const int32_t timescale = 600;
    int32_t end = (int32_t)lround(clipDur * timescale);
    CGFloat feather = fontSize * kSweepFeather;
    if (paint) CGContextSetInterpolationQuality(paint, kCGInterpolationMedium);
    // Frames go at kSweepFPS while the phone keeps up: a line must be written well before it is sung, so past a budget
    // of half the line's own length the frames are spaced out as far as kSweepSlowestFPS.
    double budget = MAX(sweep, 0.5) * kSweepBudget;
    NSData *held = nil;          // the last drawing, stored once the next one differs from it
    int32_t heldAt = 0;
    uint64_t lastPrint = 0;
    int32_t when = 0;
    NSUInteger drawnFrames = 0, keptFrames = 0;
    while (ok && when < end && (double)when / timescale < sweep) {
        @autoreleasepool {
            double t = start + (double)when / timescale;
            uint64_t print = 1469598103934665603ULL;
            for (NSUInteger k = 0; k < pieceCount; k++) {
                SweepPiece p = pieces[k];
                double duration = MAX(p.end - p.start, 0.06);
                double u = (t - p.start) / duration;
                double reach = u <= 0 ? (double)p.from : u >= 1 ? (double)p.to : (double)p.wordFrom + (double)(p.wordTo - p.wordFrom) * u;
                reach = MIN(MAX(reach, (double)p.from), (double)p.to);
                double lift = smooth((t - p.start) / MIN(MAX(duration, 0.25), 0.8));
                double glow = duration >= kHeldNote && t > p.start
                    ? (t <= p.end ? smooth(u * 1.4) : MAX(0.0, 1.0 - smooth((t - p.end) / kHeldSettle))) : 0;
                print = printStep(print, lround(xAt(p, reach)));
                print = printStep(print, lround(lift * fontSize * kSweepLift * 4));
                print = printStep(print, lround(glow * 100));
            }
            if (drawnFrames && print == lastPrint) {
                when += (int32_t)lround(timescale / kSweepFPS);
                continue;
            }
            lastPrint = print;

            // Only the rows' band is drawn again: the still under it, then every piece of the line over that.
            CGContextSaveGState(paint);
            CGContextClipToRect(paint, changing);
            CFAbsoluteTime drawFrom = CFAbsoluteTimeGetCurrent();
            CGContextDrawImage(paint, changing, stillBand);
            for (NSUInteger k = 0; k < pieceCount; k++) {
                SweepPiece p = pieces[k];
                double duration = MAX(p.end - p.start, 0.06);
                double u = (t - p.start) / duration;
                // Where the fill has reached in this piece: none before the word, through its letters as it is sung,
                // and over what follows it once it is done.
                double reach = u <= 0 ? (double)p.from
                    : u >= 1 ? (double)p.to
                    : (double)p.wordFrom + (double)(p.wordTo - p.wordFrom) * u;
                reach = MIN(MAX(reach, (double)p.from), (double)p.to);
                CGFloat lift = fontSize * kSweepLift * (CGFloat)smooth((t - p.start) / MIN(MAX(duration, 0.25), 0.8));
                double glow = 0;
                if (duration >= kHeldNote && t > p.start) {
                    glow = t <= p.end ? smooth(u * 1.4) : MAX(0.0, 1.0 - smooth((t - p.end) / kHeldSettle));
                }
                CGFloat swell = 1 + kHeldSwell * (CGFloat)glow;

                CGContextSaveGState(paint);
                CGContextTranslateCTM(paint, 0, lift);
                if (swell > 1.0005) {
                    CGFloat cx = xAt(p, (double)p.wordFrom) / 2 + xAt(p, (double)MIN((CFIndex)p.wordTo, p.to)) / 2;
                    CGFloat cy = CGRectGetMidY(p.slice);
                    CGContextTranslateCTM(paint, cx, cy);
                    CGContextScaleCTM(paint, swell, swell);
                    CGContextTranslateCTM(paint, -cx, -cy);
                }
                if (glow > 0.01 && p.halo >= 0) {
                    // The held note's own halo, under its letters: only light, so it needs no clip.
                    CGContextSaveGState(paint);
                    CGContextSetAlpha(paint, kHeldGlow * (CGFloat)glow);
                    CGContextDrawImage(paint, haloPlaces[p.halo], halos[p.halo]);
                    CGContextRestoreGState(paint);
                }
                CGContextClipToRect(paint, p.slice);
                // Always under: its dark shadow keeps the white readable over a light cover.
                CGContextDrawImage(paint, changing, dimBand);
                if (reach >= (double)p.to) {
                    CGContextDrawImage(paint, changing, litBand);
                } else if (reach > (double)p.from) {
                    CGFloat edge = xAt(p, reach);
                    CGFloat solid = edge - feather / 2;
                    CGFloat minX = CGRectGetMinX(p.slice), maxX = CGRectGetMaxX(p.slice);
                    if (solid > minX) {
                        CGContextSaveGState(paint);
                        CGContextClipToRect(paint, CGRectMake(minX, p.slice.origin.y, solid - minX, p.slice.size.height));
                        CGContextDrawImage(paint, changing, litBand);
                        CGContextRestoreGState(paint);
                    }
                    // The soft edge: one draw through a ramp, light fading out over `feather`.
                    if (solid + feather > minX && solid < maxX) {
                        CGContextSaveGState(paint);
                        CGContextClipToMask(paint, CGRectMake(solid, p.slice.origin.y, feather, p.slice.size.height), ramp);
                        CGContextDrawImage(paint, changing, litBand);
                        CGContextRestoreGState(paint);
                    }
                }
                CGContextRestoreGState(paint);
            }
            CGContextRestoreGState(paint);

            // The frame read straight from the context's memory, not copied out of it first; done with before the next draw.
            CFAbsoluteTime encodeFrom = CFAbsoluteTimeGetCurrent();
            drawSeconds += encodeFrom - drawFrom;
            size_t bytesPerRow = CGBitmapContextGetBytesPerRow(paint), rows = CGBitmapContextGetHeight(paint);
            CGDataProviderRef bytes = CGDataProviderCreateWithData(NULL, CGBitmapContextGetData(paint), bytesPerRow * rows, NULL);
            CGImageRef drawn = CGImageCreate(CGBitmapContextGetWidth(paint), rows, 8, 32, bytesPerRow,
                                             CGBitmapContextGetColorSpace(paint), CGBitmapContextGetBitmapInfo(paint), bytes,
                                             NULL, false, kCGRenderingIntentDefault);
            CGDataProviderRelease(bytes);
            NSData *jpeg = drawn ? jpegOf(drawn, kSweepQuality) : nil;
            CGImageRelease(drawn);
            encodeSeconds += CFAbsoluteTimeGetCurrent() - encodeFrom;
            if (SGLyricsClipSweepSlowdown > 1) {
                // Held busy rather than asleep: a sleep this short overshoots by tens of milliseconds on a loaded machine.
                CFAbsoluteTime until = CFAbsoluteTimeGetCurrent() + (CFAbsoluteTimeGetCurrent() - drawFrom) * (SGLyricsClipSweepSlowdown - 1);
                while (CFAbsoluteTimeGetCurrent() < until) {}
            }
            frameSeconds += CFAbsoluteTimeGetCurrent() - drawFrom;
            drawnFrames++;
            ok = jpeg != nil;
            if (ok && held) {
                ok = appendJPEG(writer, input, format, held, CMTimeMake(heldAt, timescale), CMTimeMake(when - heldAt, timescale));
                keptFrames++;
            }
            held = jpeg;
            heldAt = when;
            // The next frame: 1/kSweepFPS on, or as far on as keeps the whole line within the budget at what a frame
            // has cost so far (the budget over that cost is how many frames it buys, spread over the sweep).
            double perFrame = frameSeconds / (double)drawnFrames;
            double gap = MIN(MAX(perFrame * sweep / budget, 1.0 / kSweepFPS), 1.0 / kSweepSlowestFPS);
            when += MAX((int32_t)lround(gap * timescale), (int32_t)lround(timescale / kSweepFPS));
        }
    }
    // The last drawing holds to the end of the clip.
    if (ok && held) {
        ok = appendJPEG(writer, input, format, held, CMTimeMake(heldAt, timescale), CMTimeMake(MAX(end - heldAt, 1), timescale));
        keptFrames++;
    }
    if (paint) CGContextRelease(paint);
    CGImageRelease(still);
    CGImageRelease(stillBand);
    CGImageRelease(dimBand);
    CGImageRelease(litBand);
    CGImageRelease(dimImage);
    CGImageRelease(litImage);
    CGImageRelease(ramp);
    for (int h = 0; h < haloCount; h++) CGImageRelease(halos[h]);
    free(pieces);
    free(origins);
    if (layout) CFRelease(layout);
    if (dimLayout) CFRelease(dimLayout);
    if (format) CFRelease(format);
    free(words);
    freeKaraokePlan(plan);
    if (!ok) {
        if (writer.status == AVAssetWriterStatusWriting) [writer cancelWriting];
        return NO;
    }
    [input markAsFinished];
    [writer endSessionAtSourceTime:CMTimeMake(MAX(end, heldAt + 1), timescale)];
    if (!finishWithin(writer)) return NO;
    [NSFileManager.defaultManager removeItemAtURL:file error:nil];
    BOOL moved = [NSFileManager.defaultManager moveItemAtURL:partial toURL:file error:nil];
    SGLyricsClipLastSweep = (SGLyricsClipSweepStats){
        .seconds = CFAbsoluteTimeGetCurrent() - began, .drawn = drawnFrames, .stored = keptFrames, .fontSize = fontSize,
        .column = plan.lineBox.size.width / size.width, .drawSeconds = drawSeconds, .encodeSeconds = encodeSeconds,
    };
    return moved;
}
