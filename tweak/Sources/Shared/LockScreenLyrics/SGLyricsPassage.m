// SGLyricsPassage.h says what this draws and why.
#import <AVFoundation/AVFoundation.h>
#import <CoreImage/CoreImage.h>
#import <CoreText/CoreText.h>
#import <ImageIO/ImageIO.h>
#import "SGLyricsPassage.h"

const double SGLyricsPassageScrollSeconds = 0.34;
// The line being sung sits at a third of the clip: the lock screen shows the 3:4 clip across the screen with its
// middle at about 0.4 of the screen's height, so the clock ends near 0.08 of the clip and the player's controls
// start near 0.87. A third leaves room for the line just sung above and three to come below.
const CGFloat SGLyricsPassageAnchor = 0.34;

// Measures, as shares of the clip's width or height.
static const CGFloat kColumn = 0.86;       // the lines' width
static const CGFloat kFont = 0.068;        // the lines' size: about 27 pt on the lock screen
static const CGFloat kGap = 0.5;           // between lines, as a share of the font size
static const CGFloat kDim = 0.32;          // lines not being sung
static const CGFloat kWaiting = 0.42;      // the line up next, not yet started, at the anchor
static const CGFloat kUnsung = 0.40;       // the words of the line being sung, still to come
static const CGFloat kNewWord = 0.72;      // a word just lit, for its first frame
static const double kWordLight = 0.08;     // seconds a word takes to come to full white
// Lines fade out toward the clock and the controls: over these bands of the clip's height.
static const CGFloat kFadeTopFrom = 0.07, kFadeTopTo = 0.18, kFadeBottomFrom = 0.76, kFadeBottomTo = 0.88;
// A break between lines longer than this (seconds from one line's end to the next's start) moves the focus on to
// the next line kRestAfter seconds after the last one ends, so the screen does not hold a sung line through it.
static const double kLongBreak = 7, kRestAfter = 3;
static const double kScrollSteps = 6;
static const CGFloat kJPEGQuality = 0.88;

SGLyricsPassageWriteStats SGLyricsPassageLastWrite;

@implementation SGLyricsPassageLine
@end

// A line laid out at the passage's size: its height, and each word's places in it (a word wrapped over two rows has
// two), top-down from the line's own box.
@interface SGPassageLayout : NSObject
@property (nonatomic) CGFloat height;
@property (nonatomic) NSUInteger wordCount;
@property (nonatomic, copy) NSArray<NSValue *> *rects;
@property (nonatomic, copy) NSArray<NSNumber *> *rectWords;   // the word each rect belongs to
@property (nonatomic, copy) NSArray<NSNumber *> *wordStarts;  // seconds from the line's start, in word order
@end

@implementation SGPassageLayout
@end

static CGContextRef newContext(size_t width, size_t height) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, space,
                                                 kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    return context;
}

static double easeOut(double u) {
    u = MIN(MAX(u, 0.0), 1.0);
    return 1 - pow(1 - u, 3);
}

static CGFloat smoothStep(CGFloat u) {
    u = MIN(MAX(u, 0), 1);
    return u * u * (3 - 2 * u);
}

static NSAttributedString *styled(NSString *text, CGFloat fontSize) {
    CTFontRef font = CTFontCreateUIFontForLanguage(kCTFontUIFontEmphasizedSystem, fontSize, NULL);
    CTTextAlignment align = kCTTextAlignmentNatural;
    CGFloat lineHeight = 1.08;
    CTParagraphStyleSetting settings[] = {
        {kCTParagraphStyleSpecifierAlignment, sizeof(align), &align},
        {kCTParagraphStyleSpecifierLineHeightMultiple, sizeof(lineHeight), &lineHeight},
    };
    CTParagraphStyleRef paragraph = CTParagraphStyleCreate(settings, 2);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat white[] = {1, 1, 1, 1};
    CGColorRef color = CGColorCreate(space, white);
    NSAttributedString *result = [[NSAttributedString alloc] initWithString:text ?: @"" attributes:@{
        (id)kCTFontAttributeName: (__bridge id)font,
        (id)kCTParagraphStyleAttributeName: (__bridge id)paragraph,
        (id)kCTForegroundColorAttributeName: (__bridge id)color,
    }];
    CGColorRelease(color);
    CGColorSpaceRelease(space);
    CFRelease(paragraph);
    CFRelease(font);
    return result;
}

// The words of a line with no timing of its own: one per word of the text, spread evenly over its singing.
static NSData *evenWords(NSString *text, double seconds) {
    NSMutableData *words = [NSMutableData data];
    NSMutableArray<NSValue *> *ranges = [NSMutableArray array];
    [text enumerateSubstringsInRange:NSMakeRange(0, text.length)
                             options:NSStringEnumerationByWords | NSStringEnumerationSubstringNotRequired
                          usingBlock:^(NSString *sub, NSRange range, NSRange enclosing, BOOL *stop) {
        [ranges addObject:[NSValue valueWithRange:range]];
    }];
    if (!ranges.count && text.length) [ranges addObject:[NSValue valueWithRange:NSMakeRange(0, text.length)]];
    double step = MAX(seconds, 0.8) / MAX(ranges.count, 1);
    for (NSUInteger i = 0; i < ranges.count; i++) {
        NSRange range = ranges[i].rangeValue;
        SGLyricsClipWord word = {range.location, range.length, i * step, (i + 1) * step};
        [words appendBytes:&word length:sizeof(word)];
    }
    return words;
}

@implementation SGLyricsPassage {
    NSArray<SGPassageLayout *> *_layouts;
    NSArray<NSNumber *> *_tops;           // each line's top in the stack, top-down, from the first line's top
    NSArray<NSNumber *> *_changeLines;    // the focus each change moves to, beside focusChanges
    CGFloat _column, _left, _gap, _pad;
    NSCache<NSNumber *, id> *_images;
}

- (instancetype)initWithLines:(NSArray<SGLyricsPassageLine *> *)lines size:(CGSize)size {
    if (!(self = [super init])) return nil;
    _lines = [lines copy];
    _size = size;
    _fontSize = round(size.width * kFont);
    _column = round(size.width * kColumn);
    _left = round((size.width - _column) / 2);
    _gap = round(_fontSize * kGap);
    _pad = round(_fontSize * 0.35);
    _images = [NSCache new];
    _images.countLimit = 14;

    NSMutableArray<SGPassageLayout *> *layouts = [NSMutableArray arrayWithCapacity:lines.count];
    NSMutableArray<NSNumber *> *tops = [NSMutableArray arrayWithCapacity:lines.count];
    CGFloat top = 0;
    for (SGLyricsPassageLine *line in lines) {
        SGPassageLayout *layout = [self layOut:line];
        [layouts addObject:layout];
        [tops addObject:@(top)];
        top += layout.height + _gap;
    }
    _layouts = layouts;
    _tops = tops;

    // The focus's moves: each line's start, and the start of a long break's rest.
    NSMutableArray<NSArray *> *changes = [NSMutableArray array];
    for (NSUInteger i = 0; i < lines.count; i++) {
        [changes addObject:@[@(lines[i].start), @(i)]];
        if (i + 1 < lines.count && lines[i + 1].start - MAX(lines[i].end, lines[i].start) > kLongBreak)
            [changes addObject:@[@(MAX(lines[i].end, lines[i].start) + kRestAfter), @(i + 1)]];
    }
    [changes sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) { return [a[0] compare:b[0]]; }];
    NSMutableArray<NSNumber *> *times = [NSMutableArray array], *targets = [NSMutableArray array];
    for (NSArray *change in changes) {
        [times addObject:change[0]];
        [targets addObject:change[1]];
    }
    _focusChanges = times;
    _changeLines = targets;
    return self;
}

- (SGPassageLayout *)layOut:(SGLyricsPassageLine *)line {
    SGPassageLayout *layout = [SGPassageLayout new];
    NSString *text = line.text ?: @"";
    NSAttributedString *attributed = styled(text, _fontSize);
    CTFramesetterRef setter = CTFramesetterCreateWithAttributedString((__bridge CFAttributedStringRef)attributed);
    CGSize fits = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRangeMake(0, 0), NULL, CGSizeMake(_column, CGFLOAT_MAX), NULL);
    CGFloat height = MAX(ceil(fits.height) + 2, ceil(_fontSize * 1.2));
    layout.height = height;

    NSData *wordData = line.words.length >= sizeof(SGLyricsClipWord) ? line.words : evenWords(text, MAX(line.end - line.start, 0));
    NSUInteger count = wordData.length / sizeof(SGLyricsClipWord);
    const SGLyricsClipWord *words = wordData.bytes;
    NSMutableArray<NSNumber *> *starts = [NSMutableArray arrayWithCapacity:count];
    NSMutableArray<NSValue *> *rects = [NSMutableArray array];
    NSMutableArray<NSNumber *> *owners = [NSMutableArray array];

    CGPathRef path = CGPathCreateWithRect(CGRectMake(0, 0, _column, height), NULL);
    CTFrameRef frame = CTFramesetterCreateFrame(setter, CFRangeMake(0, 0), path, NULL);
    CFArrayRef rows = CTFrameGetLines(frame);
    CFIndex rowCount = CFArrayGetCount(rows);
    CGPoint *origins = calloc(MAX(rowCount, 1), sizeof(CGPoint));
    CTFrameGetLineOrigins(frame, CFRangeMake(0, 0), origins);
    NSUInteger kept = 0;
    for (NSUInteger w = 0; w < count; w++) {
        SGLyricsClipWord word = words[w];
        if (word.location >= text.length || !word.length) continue;
        NSUInteger end = MIN(word.location + word.length, text.length);
        // The word reaches to the next one's start, so the space after it is lit with it.
        NSUInteger reach = end;
        for (NSUInteger v = w + 1; v < count; v++) {
            if (words[v].location > word.location) { reach = MIN(words[v].location, text.length); break; }
        }
        if (w + 1 >= count) reach = text.length;
        for (CFIndex r = 0; r < rowCount; r++) {
            CTLineRef row = CFArrayGetValueAtIndex(rows, r);
            CFRange range = CTLineGetStringRange(row);
            CFIndex a = MAX((CFIndex)word.location, range.location), b = MIN((CFIndex)reach, range.location + range.length);
            if (a >= b) continue;
            CGFloat ascent = 0, descent = 0;
            CTLineGetTypographicBounds(row, &ascent, &descent, NULL);
            CGFloat x0 = CTLineGetOffsetForStringIndex(row, a, NULL), x1 = CTLineGetOffsetForStringIndex(row, b, NULL);
            if (x1 < x0) { CGFloat swap = x0; x0 = x1; x1 = swap; }   // right to left
            CGFloat baseline = origins[r].y;
            // Top-down in the line's box, with room for the letters' overhang.
            CGRect place = CGRectMake(origins[r].x + x0 - _fontSize * 0.08, height - (baseline + ascent) - _fontSize * 0.15,
                                      x1 - x0 + _fontSize * 0.16, ascent + descent + _fontSize * 0.3);
            [rects addObject:[NSValue valueWithBytes:&place objCType:@encode(CGRect)]];   // no UIKit here
            [owners addObject:@(kept)];
        }
        [starts addObject:@(word.start)];
        kept++;
    }
    free(origins);
    CFRelease(frame);
    CGPathRelease(path);
    CFRelease(setter);
    layout.wordCount = kept;
    layout.wordStarts = starts;
    layout.rects = rects;
    layout.rectWords = owners;
    return layout;
}

// The line's words in white on a clear image the column's width and the line's height, `_pad` around, with a soft
// shadow that keeps them readable over a light cover. Drawn once and kept for the next frames; the caller releases it
// (another queue may drop it from the cache while this one draws it).
- (CGImageRef)copyImageOfLine:(NSUInteger)index CF_RETURNS_RETAINED {
    id kept = [_images objectForKey:@(index)];
    if (kept) return CGImageRetain((__bridge CGImageRef)kept);
    SGPassageLayout *layout = _layouts[index];
    size_t width = (size_t)(_column + 2 * _pad), height = (size_t)(layout.height + 2 * _pad);
    CGContextRef context = newContext(width, height);
    if (!context) return NULL;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat shade[] = {0, 0, 0, 0.32};
    CGColorRef shadow = CGColorCreate(space, shade);
    CGContextSetShadowWithColor(context, CGSizeMake(0, -_fontSize * 0.03), _fontSize * 0.14, shadow);
    CGColorRelease(shadow);
    CGColorSpaceRelease(space);
    NSAttributedString *attributed = styled(_lines[index].text, _fontSize);
    CTFramesetterRef setter = CTFramesetterCreateWithAttributedString((__bridge CFAttributedStringRef)attributed);
    CGPathRef path = CGPathCreateWithRect(CGRectMake(_pad, _pad, _column, layout.height), NULL);
    CTFrameRef frame = CTFramesetterCreateFrame(setter, CFRangeMake(0, 0), path, NULL);
    CTFrameDraw(frame, context);
    CFRelease(frame);
    CGPathRelease(path);
    CFRelease(setter);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    if (!image) return NULL;
    [_images setObject:(__bridge id)image forKey:@(index)];
    return image;
}

- (SGLyricsPassageState)stateAt:(double)t {
    SGLyricsPassageState state = {0, 0, 1, YES, 0};
    if (!_lines.count) {
        state.focus = state.from = -1;
        return state;
    }
    NSInteger change = -1;
    for (NSUInteger k = 0; k < _focusChanges.count; k++) {
        if (_focusChanges[k].doubleValue <= t) change = (NSInteger)k;
        else break;
    }
    if (change >= 0) {
        state.focus = _changeLines[change].integerValue;
        state.from = change > 0 ? _changeLines[change - 1].integerValue : 0;
        if (state.from != state.focus)
            state.scroll = easeOut((t - _focusChanges[change].doubleValue) / SGLyricsPassageScrollSeconds);
    }
    SGLyricsPassageLine *line = _lines[state.focus];
    state.waiting = t < line.start;
    if (!state.waiting) {
        for (NSNumber *start in _layouts[state.focus].wordStarts) if (line.start + start.doubleValue <= t) state.lit++;
    }
    return state;
}

- (double)endFrom:(double)from least:(double)least most:(double)most {
    for (NSNumber *change in _focusChanges) {
        double at = change.doubleValue;
        if (at >= from + least) return MIN(at, from + most);
    }
    SGLyricsPassageLine *last = _lines.lastObject;
    double over = last ? MAX(last.end, last.start) + 4 : from + least;
    return MIN(MAX(over, from + least), from + most);
}

- (CGFloat)topOfLine:(NSInteger)index at:(double)t {
    SGLyricsPassageState state = [self stateAt:t];
    if (state.focus < 0 || index < 0 || index >= (NSInteger)_tops.count) return 0;
    CGFloat focusTop = _tops[state.focus].doubleValue, fromTop = _tops[state.from].doubleValue;
    CGFloat stackTop = fromTop + (focusTop - fromTop) * state.scroll;
    return round(_size.height * SGLyricsPassageAnchor + _tops[index].doubleValue - stackTop);
}

- (NSArray<NSNumber *> *)frameTimesFrom:(double)from to:(double)to {
    NSMutableArray<NSNumber *> *times = [NSMutableArray arrayWithObject:@(from)];
    for (NSUInteger k = 0; k < _focusChanges.count; k++) {
        double at = _focusChanges[k].doubleValue;
        if (at + SGLyricsPassageScrollSeconds <= from || at >= to) continue;
        BOOL moves = k == 0 || _changeLines[k].integerValue != _changeLines[k - 1].integerValue;
        if (!moves) {
            if (at > from) [times addObject:@(at)];
            continue;
        }
        for (int step = 0; step <= kScrollSteps; step++) {
            double when = at + SGLyricsPassageScrollSeconds * step / kScrollSteps;
            if (when > from && when < to) [times addObject:@(when)];
        }
    }
    for (NSUInteger i = 0; i < _lines.count; i++) {
        double start = _lines[i].start;
        for (NSNumber *word in _layouts[i].wordStarts) {
            double at = start + word.doubleValue;
            if (at > from && at < to) [times addObject:@(at)];
            if (at + kWordLight > from && at + kWordLight < to) [times addObject:@(at + kWordLight)];
        }
    }
    [times sortUsingSelector:@selector(compare:)];
    NSMutableArray<NSNumber *> *merged = [NSMutableArray arrayWithCapacity:times.count];
    for (NSNumber *time in times) {
        if (merged.count && time.doubleValue - merged.lastObject.doubleValue < 1.0 / 60) continue;
        [merged addObject:time];
    }
    return merged;
}

static CGFloat fadeAt(CGFloat centre, CGFloat height) {
    CGFloat top = smoothStep((centre - height * kFadeTopFrom) / (height * (kFadeTopTo - kFadeTopFrom)));
    CGFloat bottom = smoothStep((height * kFadeBottomTo - centre) / (height * (kFadeBottomTo - kFadeBottomFrom)));
    return MIN(top, bottom);
}

// Draws the lines over what `context` holds. The context is the clip's size, Core Graphics' way up.
- (void)drawAt:(double)t into:(CGContextRef)context {
    SGLyricsPassageState state = [self stateAt:t];
    if (state.focus < 0) return;
    CGFloat height = _size.height;
    NSInteger first = MAX(MIN(state.focus, state.from) - 3, 0);
    NSInteger last = MIN(MAX(state.focus, state.from) + 7, (NSInteger)_lines.count - 1);
    BOOL moving = state.from != state.focus && state.scroll < 1;
    for (NSInteger i = first; i <= last; i++) {
        SGPassageLayout *layout = _layouts[i];
        CGFloat top = [self topOfLine:i at:t];
        if (top > height || top + layout.height < 0) continue;
        CGFloat fade = fadeAt(top + layout.height / 2, height);
        if (fade <= 0.01) continue;
        CGImageRef image = [self copyImageOfLine:(NSUInteger)i];
        if (!image) continue;
        // Placed by its box: the image has _pad around the line's own box.
        CGRect place = CGRectMake(_left - _pad, height - top - layout.height - _pad, _column + 2 * _pad, layout.height + 2 * _pad);
        CGFloat base = kDim;
        if (i == state.focus) {
            CGFloat own = state.waiting ? kWaiting : kUnsung;
            base = moving ? kDim + (own - kDim) * (CGFloat)state.scroll : own;
        } else if (i == state.from && moving) {
            // The line just sung goes back from white as the next one comes up.
            base = 1 - (1 - kDim) * (CGFloat)state.scroll;
        }
        CGContextSaveGState(context);
        CGContextSetAlpha(context, base * fade);
        CGContextDrawImage(context, place, image);
        CGContextRestoreGState(context);
        if (i != state.focus || state.waiting || !state.lit) {
            CGImageRelease(image);
            continue;
        }
        // The words sung so far, white; the one just reached a little less, for a frame.
        SGLyricsPassageLine *line = _lines[i];
        for (int pass = 0; pass < 2; pass++) {
            CGMutablePathRef clip = CGPathCreateMutable();
            BOOL any = NO;
            for (NSUInteger r = 0; r < layout.rects.count; r++) {
                NSUInteger word = layout.rectWords[r].unsignedIntegerValue;
                if (word >= state.lit) continue;
                BOOL fresh = t - (line.start + layout.wordStarts[word].doubleValue) < kWordLight;
                if (fresh != (pass == 1)) continue;
                CGRect box;
                [layout.rects[r] getValue:&box size:sizeof box];
                CGPathAddRect(clip, NULL, CGRectMake(_left + box.origin.x, height - top - CGRectGetMaxY(box), box.size.width, box.size.height));
                any = YES;
            }
            if (any) {
                CGContextSaveGState(context);
                CGContextAddPath(context, clip);
                CGContextClip(context);
                CGContextSetAlpha(context, (pass == 1 ? kNewWord : 1) * fade);
                CGContextDrawImage(context, place, image);
                CGContextRestoreGState(context);
            }
            CGPathRelease(clip);
        }
        CGImageRelease(image);
    }
}

@end

#pragma mark - the backdrop

CGImageRef SGLyricsPassageBackdrop(CGImageRef cover, CGSize size) {
    CGContextRef context = newContext((size_t)size.width, (size_t)size.height);
    if (!context) return NULL;
    CGRect bounds = {CGPointZero, size};
    CGContextSetRGBFillColor(context, 0.055, 0.065, 0.105, 1);
    CGContextFillRect(context, bounds);
    if (cover) {
        static CIContext *renderer;
        static dispatch_once_t once;
        // On the CPU: the lock screen asks while the app is in the background, where GPU work gets it killed.
        dispatch_once(&once, ^{ renderer = [CIContext contextWithOptions:@{kCIContextUseSoftwareRenderer: @YES}]; });
        // Blurred small and drawn large: the blur is wide enough that it looks the same either way.
        CGSize small = CGSizeMake(96, round(96 * size.height / size.width));
        CIImage *image = [CIImage imageWithCGImage:cover];
        CGFloat scale = MAX(small.width / image.extent.size.width, small.height / image.extent.size.height);
        image = [image imageByApplyingTransform:CGAffineTransformMakeScale(scale, scale)];
        image = [image imageByApplyingTransform:CGAffineTransformMakeTranslation((small.width - image.extent.size.width) / 2,
                                                                                 (small.height - image.extent.size.height) / 2)];
        image = [image imageByApplyingFilter:@"CIColorControls" withInputParameters:@{kCIInputSaturationKey: @0.85}];
        image = [[image imageByClampingToExtent] imageByApplyingGaussianBlurWithSigma:small.width * 0.1];
        CGImageRef blurred = [renderer createCGImage:image fromRect:(CGRect){CGPointZero, small}];
        CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
        if (blurred) CGContextDrawImage(context, bounds, blurred);
        CGImageRelease(blurred);
    }
    // The veil: dark navy, deepest under the lines and toward the controls, so white words read over any cover.
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat components[] = {
        0.03, 0.04, 0.08, cover ? 0.50 : 0.0,
        0.03, 0.04, 0.08, cover ? 0.62 : 0.15,
        0.02, 0.03, 0.06, cover ? 0.74 : 0.35,
    };
    CGFloat locations[] = {0, 0.45, 1};
    CGGradientRef veil = CGGradientCreateWithColorComponents(space, components, locations, 3);
    CGColorSpaceRelease(space);
    // Core Graphics counts up from the bottom: the top of the clip is at its height.
    CGContextDrawLinearGradient(context, veil, CGPointMake(0, size.height), CGPointZero, 0);
    CGGradientRelease(veil);
    CGImageRef backdrop = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return backdrop;
}

#pragma mark - frames and the movie

static CGContextRef newFrameContext(SGLyricsPassage *passage) {
    return newContext((size_t)passage.size.width, (size_t)passage.size.height);
}

static void paint(CGContextRef context, SGLyricsPassage *passage, CGImageRef backdrop, double t) {
    CGRect bounds = {CGPointZero, passage.size};
    if (backdrop) {
        CGContextDrawImage(context, bounds, backdrop);
    } else {
        CGContextSetRGBFillColor(context, 0.055, 0.065, 0.105, 1);
        CGContextFillRect(context, bounds);
    }
    [passage drawAt:t into:context];
}

CGImageRef SGLyricsPassageFrame(SGLyricsPassage *passage, CGImageRef backdrop, double t) {
    if (!passage) return NULL;
    CGContextRef context = newFrameContext(passage);
    if (!context) return NULL;
    paint(context, passage, backdrop, t);
    CGImageRef frame = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return frame;
}

static NSData *jpegOf(CGContextRef context) {
    // Read straight from the context's memory, not copied out first; done with before the next draw.
    size_t bytesPerRow = CGBitmapContextGetBytesPerRow(context), rows = CGBitmapContextGetHeight(context);
    CGDataProviderRef bytes = CGDataProviderCreateWithData(NULL, CGBitmapContextGetData(context), bytesPerRow * rows, NULL);
    CGImageRef image = CGImageCreate(CGBitmapContextGetWidth(context), rows, 8, 32, bytesPerRow, CGBitmapContextGetColorSpace(context),
                                     CGBitmapContextGetBitmapInfo(context), bytes, NULL, false, kCGRenderingIntentDefault);
    CGDataProviderRelease(bytes);
    if (!image) return nil;
    NSMutableData *jpeg = [NSMutableData data];
    CGImageDestinationRef destination = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)jpeg, CFSTR("public.jpeg"), 1, NULL);
    BOOL done = NO;
    if (destination) {
        CGImageDestinationAddImage(destination, image,
                                   (__bridge CFDictionaryRef)@{(__bridge id)kCGImageDestinationLossyCompressionQuality: @(kJPEGQuality)});
        done = CGImageDestinationFinalize(destination);
        CFRelease(destination);
    }
    CGImageRelease(image);
    return done ? jpeg : nil;
}

static BOOL append(AVAssetWriter *writer, AVAssetWriterInput *input, CMVideoFormatDescriptionRef format, NSData *jpeg,
                   CMTime at, CMTime duration) {
    CMBlockBufferRef block = NULL;
    if (CMBlockBufferCreateWithMemoryBlock(NULL, NULL, jpeg.length, NULL, NULL, 0, jpeg.length, kCMBlockBufferAssureMemoryNowFlag,
                                           &block) != noErr) return NO;
    CMBlockBufferReplaceDataBytes(jpeg.bytes, block, 0, jpeg.length);
    CMSampleTimingInfo timing = {duration, at, kCMTimeInvalid};
    size_t length = jpeg.length;
    CMSampleBufferRef sample = NULL;
    OSStatus made = CMSampleBufferCreateReady(NULL, block, format, 1, 1, &timing, 1, &length, &sample);
    CFRelease(block);
    if (made != noErr) return NO;
    CFAbsoluteTime giveUp = CFAbsoluteTimeGetCurrent() + 10;
    while (!input.readyForMoreMediaData && writer.status == AVAssetWriterStatusWriting && CFAbsoluteTimeGetCurrent() < giveUp)
        [NSThread sleepForTimeInterval:0.002];
    BOOL appended = [input appendSampleBuffer:sample];
    CFRelease(sample);
    return appended;
}

BOOL SGLyricsPassageWrite(NSURL *file, SGLyricsPassage *passage, CGImageRef backdrop, double from, double to, double tail) {
    CFAbsoluteTime began = CFAbsoluteTimeGetCurrent();
    SGLyricsPassageLastWrite = (SGLyricsPassageWriteStats){0};
    if (!file || !passage || to <= from) return NO;
    double end = to + MAX(tail, 0);
    // The lock screen loops a clip shorter than this; a passage never is.
    end = MAX(end, from + 2);
    NSArray<NSNumber *> *times = [passage frameTimesFrom:from to:end];
    CGSize size = passage.size;
    CMVideoFormatDescriptionRef format = NULL;
    if (CMVideoFormatDescriptionCreate(NULL, kCMVideoCodecType_JPEG, (int32_t)size.width, (int32_t)size.height, NULL, &format) != noErr)
        return NO;
    NSURL *partial = [file URLByAppendingPathExtension:@"partial"];
    [NSFileManager.defaultManager removeItemAtURL:partial error:nil];
    AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:partial fileType:AVFileTypeQuickTimeMovie error:nil];
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:nil
                                                                 sourceFormatHint:format];
    input.expectsMediaDataInRealTime = NO;
    BOOL ok = writer && [writer canAddInput:input];
    if (ok) {
        [writer addInput:input];
        ok = [writer startWriting];
        if (ok) [writer startSessionAtSourceTime:kCMTimeZero];
    }
    CGContextRef context = ok ? newFrameContext(passage) : NULL;
    ok = ok && context;
    const int32_t timescale = 600;
    int32_t clipEnd = (int32_t)lround((end - from) * timescale);
    NSUInteger stored = 0;
    for (NSUInteger k = 0; ok && k < times.count; k++) {
        @autoreleasepool {
            double t = times[k].doubleValue;
            int32_t at = (int32_t)lround((t - from) * timescale);
            int32_t next = k + 1 < times.count ? (int32_t)lround((times[k + 1].doubleValue - from) * timescale) : clipEnd;
            if (next <= at) continue;
            paint(context, passage, backdrop, t);
            NSData *jpeg = jpegOf(context);
            ok = jpeg && append(writer, input, format, jpeg, CMTimeMake(at, timescale), CMTimeMake(next - at, timescale));
            stored++;
        }
    }
    if (context) CGContextRelease(context);
    CFRelease(format);
    if (!ok || !stored) {
        if (writer.status == AVAssetWriterStatusWriting) [writer cancelWriting];
        return NO;
    }
    [input markAsFinished];
    [writer endSessionAtSourceTime:CMTimeMake(clipEnd, timescale)];
    dispatch_semaphore_t written = dispatch_semaphore_create(0);
    [writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(written); }];
    if (dispatch_semaphore_wait(written, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)))) {
        [writer cancelWriting];
        return NO;
    }
    if (writer.status != AVAssetWriterStatusCompleted) return NO;
    [NSFileManager.defaultManager removeItemAtURL:file error:nil];
    if (![NSFileManager.defaultManager moveItemAtURL:partial toURL:file error:nil]) return NO;
    SGLyricsPassageLastWrite = (SGLyricsPassageWriteStats){
        .seconds = CFAbsoluteTimeGetCurrent() - began, .frames = stored, .clipSeconds = end - from,
    };
    return YES;
}
