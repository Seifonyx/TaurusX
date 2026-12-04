// SGLyricsPassage.h says what this draws and why.
#import <AVFoundation/AVFoundation.h>
#import <CoreImage/CoreImage.h>
#import <CoreText/CoreText.h>
#import <ImageIO/ImageIO.h>
#import "SGLyricsPassage.h"

// The look is the Lyrics page's own (Redesigned/Lyrics/SGRKaraokeView.m, its standard "Apple Music" look), in
// points of a 390 pt wide screen turned into shares of the clip: the layers keep this file from reading the page's
// values, so they are copied here, and a change there is made here too.
// The page moves its lines with a 0.7 s spring (damping 0.86), each line below 0.04 s after the one above.
const double SGLyricsPassageScrollSeconds = 0.7;
// The line being sung sits at a third of the clip: the lock screen shows the 3:4 clip across the screen with its
// middle at about 0.4 of the screen's height, so the clock ends near 0.08 of the clip and the player's controls
// start near 0.87. A third leaves room for the line just sung above and three to come below.
const CGFloat SGLyricsPassageAnchor = 0.34;

// Measures, as shares of the clip's width or height.
static const CGFloat kColumn = 342.0 / 390;   // the page's lines: the width less 24 pt each side
static const CGFloat kFont = 30.0 / 390;      // its 30 pt bold
static const CGFloat kWeight = 0.4;           // UIFontWeightBold
static const CGFloat kGap = 24.0 / 30;        // 24 pt between lines, as a share of the font size
static const CGFloat kDim = 0.3;              // its dim words, on every line but what is sung
static const CGFloat kDimScale = 0.97;        // lines not being sung, a little smaller, toward their text's edge
// A word fills white from its start to its end, behind a soft edge 22 pt wide.
static const CGFloat kEdge = 22.0 / 30;
// Lines blur with their distance from the sung one: 1.4 pt a line, 6 pt at most, as shares of the font size.
static const CGFloat kBlurPerLine = 1.4 / 30, kMaxBlur = 6.0 / 30;
enum { kBlurLevels = 5 };                      // 1.4, 2.8, 4.2, 5.6, 6 pt
// The sung words glow: an 8 pt halo at half strength, behind the letters.
static const CGFloat kGlow = 8.0 / 30, kGlowAlpha = 0.5;
// The focus moves to a line this long before it is sung, so it has arrived as the singing starts.
static const double kScrollLead = 0.22, kStagger = 0.04, kDamping = 0.86;
// Frames a second while a line fills and while the lines move. Between them the picture holds and nothing is stored.
static const double kFillRate = 20, kScrollRate = 30;
// Lines fade out toward the clock and the controls: over these bands of the clip's height.
static const CGFloat kFadeTopFrom = 0.07, kFadeTopTo = 0.18, kFadeBottomFrom = 0.76, kFadeBottomTo = 0.88;
// A break between lines longer than this (seconds from one line's end to the next's start) moves the focus on to
// the next line kRestAfter seconds after the last one ends, so the screen does not hold a sung line through it.
static const double kLongBreak = 7, kRestAfter = 3;
static const CGFloat kJPEGQuality = 0.8;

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
@property (nonatomic, copy) NSArray<NSNumber *> *wordEnds;    // when each has filled, the same way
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

// Core Image on the CPU: the lock screen asks while the app is in the background, where GPU work gets it killed.
static CIContext *softwareRenderer(void) {
    static CIContext *renderer;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ renderer = [CIContext contextWithOptions:@{kCIContextUseSoftwareRenderer: @YES}]; });
    return renderer;
}

// The page's spring, as UIKit runs one of this duration and damping: under damped, settled by the duration's end.
static double easeOut(double u) {
    if (u <= 0) return 0;
    if (u >= 1) return 1;
    // Settles to a thousandth by u = 1: e^(-ζω) = 0.001.
    double omega = 6.9 / kDamping, damped = omega * sqrt(1 - kDamping * kDamping);
    double moved = 1 - exp(-kDamping * omega * u) * (cos(damped * u) + kDamping * omega / damped * sin(damped * u));
    return MIN(MAX(moved, 0.0), 1.0);
}

static CGFloat smoothStep(CGFloat u) {
    u = MIN(MAX(u, 0), 1);
    return u * u * (3 - 2 * u);
}

// The system font at the page's weight (bold: the emphasized UI font is only semibold).
static CTFontRef newLyricsFont(CGFloat fontSize) {
    CTFontRef system = CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, fontSize, NULL);
    if (!system) return CTFontCreateUIFontForLanguage(kCTFontUIFontEmphasizedSystem, fontSize, NULL);
    CTFontDescriptorRef plain = CTFontCopyFontDescriptor(system);
    NSDictionary *weight = @{(__bridge id)kCTFontTraitsAttribute: @{(__bridge id)kCTFontWeightTrait: @(kWeight)}};
    CTFontDescriptorRef bold = CTFontDescriptorCreateCopyWithAttributes(plain, (__bridge CFDictionaryRef)weight);
    CTFontRef font = bold ? CTFontCreateWithFontDescriptor(bold, fontSize, NULL) : NULL;
    if (bold) CFRelease(bold);
    CFRelease(plain);
    CFRelease(system);
    return font ?: CTFontCreateUIFontForLanguage(kCTFontUIFontEmphasizedSystem, fontSize, NULL);
}

CGFloat SGLyricsPassageFontWeight(CGFloat fontSize) {
    CTFontRef font = newLyricsFont(fontSize);
    NSDictionary *traits = CFBridgingRelease(CTFontCopyTraits(font));
    CFRelease(font);
    return [traits[(__bridge id)kCTFontWeightTrait] doubleValue];
}

static NSAttributedString *styled(NSString *text, CGFloat fontSize) {
    CTFontRef font = newLyricsFont(fontSize);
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
    NSArray<NSNumber *> *_changeMoves;    // whether it moves the lines, beside focusChanges
    CGFloat _column, _left, _gap, _pad;
    NSCache<NSNumber *, id> *_images, *_glowing, *_blurred;
}

- (instancetype)initWithLines:(NSArray<SGLyricsPassageLine *> *)lines size:(CGSize)size {
    if (!(self = [super init])) return nil;
    _lines = [lines copy];
    _size = size;
    _fontSize = round(size.width * kFont);
    _column = round(size.width * kColumn);
    _left = round((size.width - _column) / 2);
    _gap = round(_fontSize * kGap);
    // Room around a line's box for the widest blur (three of its 6 pt) and the glow.
    _pad = round(_fontSize * 0.6);
    _images = [NSCache new];
    _images.countLimit = 14;
    _glowing = [NSCache new];
    _glowing.countLimit = 4;
    // Each line at each of its blurs; about ten lines show at once, most at one or two.
    _blurred = [NSCache new];
    _blurred.countLimit = 36;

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

    // The focus's moves: to each line a moment before its start (never before halfway from the line before's), and
    // to the line after a long break once its rest begins. A move to the line already in focus (the break's line as
    // it starts) moves nothing, and stays at the line's start.
    NSMutableArray<NSArray *> *changes = [NSMutableArray array];
    for (NSUInteger i = 0; i < lines.count; i++) {
        double at = lines[i].start;
        if (i > 0) at = MAX(at - kScrollLead, (lines[i - 1].start + at) / 2);
        [changes addObject:@[@(at), @(i), @(lines[i].start)]];
        if (i + 1 < lines.count && lines[i + 1].start - MAX(lines[i].end, lines[i].start) > kLongBreak) {
            double rest = MAX(lines[i].end, lines[i].start) + kRestAfter;
            [changes addObject:@[@(rest), @(i + 1), @(rest)]];
        }
    }
    [changes sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) { return [a[0] compare:b[0]]; }];
    NSMutableArray<NSNumber *> *times = [NSMutableArray array], *targets = [NSMutableArray array], *moves = [NSMutableArray array];
    for (NSUInteger k = 0; k < changes.count; k++) {
        BOOL moving = k > 0 && ![changes[k][1] isEqual:changes[k - 1][1]];
        [times addObject:moving ? changes[k][0] : changes[k][2]];
        [targets addObject:changes[k][1]];
        [moves addObject:@(moving)];
    }
    _focusChanges = times;
    _changeLines = targets;
    _changeMoves = moves;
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
    NSMutableArray<NSNumber *> *starts = [NSMutableArray arrayWithCapacity:count], *ends = [NSMutableArray arrayWithCapacity:count];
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
        // Filled by its end, never past the next word's start, and over a little time at least.
        double finish = MAX(word.end, word.start + 0.12);
        for (NSUInteger v = w + 1; v < count; v++) {
            if (words[v].start > word.start) { finish = MIN(finish, words[v].start); break; }
        }
        [ends addObject:@(MAX(finish, word.start + 0.05))];
        kept++;
    }
    free(origins);
    CFRelease(frame);
    CGPathRelease(path);
    CFRelease(setter);
    layout.wordCount = kept;
    layout.wordStarts = starts;
    layout.wordEnds = ends;
    layout.rects = rects;
    layout.rectWords = owners;
    return layout;
}

// The line's words in white on a clear image the column's width and the line's height, `_pad` around: plain, as the
// page draws them over its darkened cover, or glowing, for the words sung. Drawn once and kept for the next frames;
// the caller releases it (another queue may drop it from the cache while this one draws it).
- (CGImageRef)copyImageOfLine:(NSUInteger)index CF_RETURNS_RETAINED {
    return [self copyImageOfLine:index glowing:NO];
}

- (CGImageRef)copyImageOfLine:(NSUInteger)index glowing:(BOOL)glowing CF_RETURNS_RETAINED {
    NSCache *cache = glowing ? _glowing : _images;
    id kept = [cache objectForKey:@(index)];
    if (kept) return CGImageRetain((__bridge CGImageRef)kept);
    SGPassageLayout *layout = _layouts[index];
    size_t width = (size_t)(_column + 2 * _pad), height = (size_t)(layout.height + 2 * _pad);
    CGContextRef context = newContext(width, height);
    if (!context) return NULL;
    if (glowing) {
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGFloat halo[] = {1, 1, 1, kGlowAlpha};
        CGColorRef glow = CGColorCreate(space, halo);
        CGContextSetShadowWithColor(context, CGSizeZero, _fontSize * kGlow, glow);
        CGColorRelease(glow);
        CGColorSpaceRelease(space);
    }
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
    [cache setObject:(__bridge id)image forKey:@(index)];
    return image;
}

// The blur of level `level` (1 to kBlurLevels), as the page's: 1.4 pt a line away, 6 pt at most; in pixels.
- (CGFloat)blurOfLevel:(NSUInteger)level {
    return MIN(level * kBlurPerLine, kMaxBlur) * _fontSize;
}

// The line's image blurred to `level` (1 to kBlurLevels); kept like the sharp one, and released by the caller.
- (CGImageRef)copyImageOfLine:(NSUInteger)index blur:(NSUInteger)level CF_RETURNS_RETAINED {
    if (!level) return [self copyImageOfLine:index];
    NSNumber *key = @(index * 8 + level);
    id kept = [_blurred objectForKey:key];
    if (kept) return CGImageRetain((__bridge CGImageRef)kept);
    CGImageRef sharp = [self copyImageOfLine:index];
    if (!sharp) return NULL;
    CIImage *image = [CIImage imageWithCGImage:sharp];
    CGRect extent = image.extent;
    CIImage *soft = [image imageByApplyingGaussianBlurWithSigma:MAX([self blurOfLevel:level], 0.5)];
    CGImageRef blurred = [softwareRenderer() createCGImage:soft fromRect:extent];
    CGImageRelease(sharp);
    if (!blurred) return NULL;
    [_blurred setObject:(__bridge id)blurred forKey:key];
    return blurred;
}

- (NSInteger)changeAt:(double)t {
    NSInteger change = -1;
    for (NSUInteger k = 0; k < _focusChanges.count; k++) {
        if (_focusChanges[k].doubleValue <= t) change = (NSInteger)k;
        else break;
    }
    return change;
}

- (SGLyricsPassageState)stateAt:(double)t {
    SGLyricsPassageState state = {0, 0, 1, YES, 0, 0};
    if (!_lines.count) {
        state.focus = state.from = -1;
        return state;
    }
    NSInteger change = [self changeAt:t];
    if (change >= 0) {
        state.focus = _changeLines[change].integerValue;
        state.from = change > 0 ? _changeLines[change - 1].integerValue : 0;
        if (state.from != state.focus)
            state.scroll = easeOut((t - _focusChanges[change].doubleValue) / SGLyricsPassageScrollSeconds);
    }
    SGLyricsPassageLine *line = _lines[state.focus];
    state.waiting = t < line.start;
    if (!state.waiting) {
        SGPassageLayout *layout = _layouts[state.focus];
        for (NSNumber *start in layout.wordStarts) if (line.start + start.doubleValue <= t) state.lit++;
        if (state.lit) {
            double start = line.start + layout.wordStarts[state.lit - 1].doubleValue, end = line.start + layout.wordEnds[state.lit - 1].doubleValue;
            state.fill = end > start ? MIN(MAX((t - start) / (end - start), 0.0), 1.0) : 1;
        }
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
    double scroll = state.scroll;
    if (state.from != state.focus && index > state.focus) {
        // The lines below follow the one coming up, each a little later.
        double at = _focusChanges[[self changeAt:t]].doubleValue + MIN(index - state.focus, 4) * kStagger;
        scroll = easeOut((t - at) / SGLyricsPassageScrollSeconds);
    }
    CGFloat focusTop = _tops[state.focus].doubleValue, fromTop = _tops[state.from].doubleValue;
    CGFloat stackTop = fromTop + (focusTop - fromTop) * scroll;
    return round(_size.height * SGLyricsPassageAnchor + _tops[index].doubleValue - stackTop);
}

- (NSArray<NSNumber *> *)frameTimesFrom:(double)from to:(double)to {
    NSMutableArray<NSNumber *> *times = [NSMutableArray arrayWithObject:@(from)];
    void (^add)(double) = ^(double when) {
        if (when > from && when < to) [times addObject:@(when)];
    };
    // A move, its lines' ripple included, at the scroll's rate.
    double travel = SGLyricsPassageScrollSeconds + 4 * kStagger;
    for (NSUInteger k = 0; k < _focusChanges.count; k++) {
        double at = _focusChanges[k].doubleValue;
        if (at + travel <= from || at >= to) continue;
        if (!_changeMoves[k].boolValue) {
            add(at);
            continue;
        }
        for (double when = at; when < at + travel; when += 1.0 / kScrollRate) add(when);
        add(at + travel);
    }
    // Each line's fill, from its first word's start to its last word's end, at the fill's rate.
    for (NSUInteger i = 0; i < _lines.count; i++) {
        double start = _lines[i].start, finish = start;
        for (NSNumber *end in _layouts[i].wordEnds) finish = MAX(finish, start + end.doubleValue);
        if (finish + 0.1 <= from || start >= to) continue;
        for (double when = start; when < finish; when += 1.0 / kFillRate) add(when);
        add(finish);
    }
    [times sortUsingSelector:@selector(compare:)];
    // Two moments closer than this are one frame: the fill's and the scroll's steps fall between each other.
    NSMutableArray<NSNumber *> *merged = [NSMutableArray arrayWithCapacity:times.count];
    for (NSNumber *time in times) {
        if (merged.count && time.doubleValue - merged.lastObject.doubleValue < 1.0 / 40) continue;
        [merged addObject:time];
    }
    return merged;
}

static CGFloat fadeAt(CGFloat centre, CGFloat height) {
    CGFloat top = smoothStep((centre - height * kFadeTopFrom) / (height * (kFadeTopTo - kFadeTopFrom)));
    CGFloat bottom = smoothStep((height * kFadeBottomTo - centre) / (height * (kFadeBottomTo - kFadeBottomFrom)));
    return MIN(top, bottom);
}

static void drawImage(CGContextRef context, CGImageRef image, CGRect place, CGFloat alpha) {
    if (!image || alpha <= 0.004) return;
    CGContextSaveGState(context);
    CGContextSetAlpha(context, alpha);
    CGContextDrawImage(context, place, image);
    CGContextRestoreGState(context);
}

// Draws the lines over what `context` holds. The context is the clip's size, Core Graphics' way up.
- (void)drawAt:(double)t into:(CGContextRef)context {
    SGLyricsPassageState state = [self stateAt:t];
    if (state.focus < 0) return;
    CGFloat height = _size.height;
    NSInteger first = MAX(MIN(state.focus, state.from) - 3, 0);
    NSInteger last = MIN(MAX(state.focus, state.from) + 7, (NSInteger)_lines.count - 1);
    BOOL moving = state.from != state.focus && state.scroll < 1;
    // Where the focus is, in lines: between the line it leaves and the one it goes to while they move. A line's
    // distance from it is what dims, shrinks and blurs it, as on the page, eased with the move.
    double position = state.from + (state.focus - state.from) * state.scroll;
    for (NSInteger i = first; i <= last; i++) {
        SGPassageLayout *layout = _layouts[i];
        CGFloat top = [self topOfLine:i at:t];
        if (top > height || top + layout.height < 0) continue;
        CGFloat fade = fadeAt(top + layout.height / 2, height);
        if (fade <= 0.01) continue;
        CGFloat distance = (CGFloat)fabs(i - position);
        // The focus keeps its size, so its fill lies on its words.
        CGFloat scale = i == state.focus ? 1 : 1 - (1 - kDimScale) * MIN(distance, 1);
        // Placed by its box (the image has _pad around it), smaller toward the text's left edge.
        CGFloat boxHeight = layout.height + 2 * _pad, middle = height - top - layout.height / 2;
        CGRect place = CGRectMake(_left - _pad * scale, middle - boxHeight * scale / 2, (_column + 2 * _pad) * scale, boxHeight * scale);
        // Dim but for what is sung; the line just sung goes from white to dim as the focus leaves it.
        CGFloat base = kDim;
        if (i == state.from && moving) base = kDim + (1 - kDim) * (1 - (CGFloat)state.scroll);
        [self drawLine:(NSUInteger)i blur:MIN(distance * kBlurPerLine, kMaxBlur) * _fontSize place:place alpha:base * fade into:context];
        if (i != state.focus || state.waiting || !state.lit) continue;
        CGImageRef lit = [self copyImageOfLine:(NSUInteger)i glowing:YES];
        if (lit) [self fill:layout image:lit place:place top:top state:state fade:fade into:context];
        CGImageRelease(lit);
    }
}

// A line at a blur of `blur` pixels: the two kept blurs either side of it, crossfaded.
- (void)drawLine:(NSUInteger)index blur:(CGFloat)blur place:(CGRect)place alpha:(CGFloat)alpha into:(CGContextRef)context {
    NSUInteger lower = 0;
    while (lower < kBlurLevels && [self blurOfLevel:lower + 1] <= blur) lower++;
    CGFloat from = lower ? [self blurOfLevel:lower] : 0;
    CGFloat share = 0;
    if (lower < kBlurLevels) {
        CGFloat to = [self blurOfLevel:lower + 1];
        share = to > from ? MIN(MAX((blur - from) / (to - from), 0), 1) : 0;
        // Close enough to one blur that the other would not show.
        if (share < 0.06) share = 0;
        if (share > 0.94) { lower++; share = 0; }
    }
    CGImageRef near = [self copyImageOfLine:index blur:lower];
    drawImage(context, near, place, alpha * (1 - share));
    CGImageRelease(near);
    if (share <= 0) return;
    CGImageRef far = [self copyImageOfLine:index blur:lower + 1];
    drawImage(context, far, place, alpha * share);
    CGImageRelease(far);
}

// The focus line's sung words white over it: the words before the last one started whole, that one as far as it has
// filled, behind a soft edge.
- (void)fill:(SGPassageLayout *)layout image:(CGImageRef)image place:(CGRect)place top:(CGFloat)top
       state:(SGLyricsPassageState)state fade:(CGFloat)fade into:(CGContextRef)context {
    CGFloat height = _size.height, edge = _fontSize * kEdge;
    NSUInteger current = state.lit - 1;
    CGFloat total = 0;
    for (NSUInteger r = 0; r < layout.rects.count; r++) {
        if (layout.rectWords[r].unsignedIntegerValue != current) continue;
        CGRect box;
        [layout.rects[r] getValue:&box size:sizeof box];
        total += box.size.width;
    }
    CGFloat filled = total * (CGFloat)state.fill, used = 0;
    CGMutablePathRef whole = CGPathCreateMutable();
    // The soft edge: bands across it, each a little fainter.
    enum { kBands = 6 };
    CGRect bands[kBands * 2];
    int bandCount = 0;
    for (NSUInteger r = 0; r < layout.rects.count; r++) {
        NSUInteger word = layout.rectWords[r].unsignedIntegerValue;
        if (word > current) continue;
        CGRect box;
        [layout.rects[r] getValue:&box size:sizeof box];
        CGRect onClip = CGRectMake(_left + box.origin.x, height - top - CGRectGetMaxY(box), box.size.width, box.size.height);
        if (word < current) {
            CGPathAddRect(whole, NULL, onClip);
            continue;
        }
        CGFloat here = MIN(MAX(filled - used, 0), box.size.width);
        used += box.size.width;
        if (here >= box.size.width - 0.5) {
            CGPathAddRect(whole, NULL, onClip);
            continue;
        }
        if (here <= 0) continue;
        CGFloat solid = here - edge / 2;
        if (solid > 0) CGPathAddRect(whole, NULL, CGRectMake(onClip.origin.x, onClip.origin.y, solid, onClip.size.height));
        CGFloat from = onClip.origin.x + MAX(solid, 0), to = MIN(onClip.origin.x + here + edge / 2, CGRectGetMaxX(onClip));
        if (to > from && bandCount <= kBands) {
            bands[bandCount++] = CGRectMake(from, onClip.origin.y, to - from, onClip.size.height);
        }
    }
    CGContextSaveGState(context);
    CGContextAddPath(context, whole);
    if (!CGPathIsEmpty(whole)) {
        CGContextClip(context);
        drawImage(context, image, place, fade);
    }
    CGContextRestoreGState(context);
    CGPathRelease(whole);
    for (int b = 0; b < bandCount; b++) {
        CGRect band = bands[b];
        for (int k = 0; k < kBands; k++) {
            CGRect slice = CGRectMake(band.origin.x + band.size.width * k / kBands, band.origin.y, band.size.width / kBands, band.size.height);
            CGContextSaveGState(context);
            CGContextClipToRect(context, slice);
            drawImage(context, image, place, fade * (1 - (k + 0.5) / kBands));
            CGContextRestoreGState(context);
        }
    }
}

@end

#pragma mark - the backdrop

// The page's cover field (Redesigned/Kit/SGRFluid.m at its standard settings), held still: the cover made small,
// blurred, its colour raised and each pixel held dark enough for white words, then four copies far larger than the
// screen, turned, the last three at 0.7, and a shade over the bottom. The page turns its copies slowly; a clip that
// changed every frame would be too big, so these stay at one turn.
static const struct { CGFloat side, x, y, turn; float opacity; } kCopy[] = {
    {2.2, 0.25, 0.20, 0.6, 1},
    {2.0, 0.80, 0.35, -2.1, 0.7},
    {2.4, 0.30, 0.75, 3.9, 0.7},
    {1.8, 0.70, 0.85, -5.0, 0.7},
};
static const CGFloat kFieldSide = 128, kFieldBlur = 10, kFieldSaturation = 1.5, kFieldBrightness = -0.08, kFieldCeiling = 0.07;
static const CGFloat kShadeFrom = 0.45, kShadeAlpha = 0.55;

// The cover blurred small, each pixel's light held under the ceiling (linear), as the page's.
static CGImageRef newField(CGImageRef cover) {
    CIImage *input = [CIImage imageWithCGImage:cover];
    CGFloat scale = kFieldSide / MAX(input.extent.size.width, input.extent.size.height);
    input = [input imageByApplyingTransform:CGAffineTransformMakeScale(scale, scale)];
    CGRect extent = input.extent;
    CIImage *output = [[[input imageByClampingToExtent]
        imageByApplyingFilter:@"CIGaussianBlur" withInputParameters:@{kCIInputRadiusKey: @(kFieldBlur)}]
        imageByApplyingFilter:@"CIColorControls" withInputParameters:@{kCIInputSaturationKey: @(kFieldSaturation),
                                                                        kCIInputBrightnessKey: @(kFieldBrightness)}];
    CGImageRef blurred = [softwareRenderer() createCGImage:[output imageByCroppingToRect:extent] fromRect:extent];
    if (!blurred) return NULL;
    size_t width = CGImageGetWidth(blurred), height = CGImageGetHeight(blurred);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef bitmap = CGBitmapContextCreate(NULL, width, height, 8, width * 4, space,
                                                kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!bitmap) {
        CGImageRelease(blurred);
        return NULL;
    }
    CGContextDrawImage(bitmap, CGRectMake(0, 0, width, height), blurred);
    CGImageRelease(blurred);
    unsigned char *pixels = CGBitmapContextGetData(bitmap);
    for (size_t i = 0; i < width * height; i++) {
        unsigned char *p = pixels + i * 4;
        CGFloat rgb[3];
        for (int c = 0; c < 3; c++) {
            CGFloat v = p[c] / 255.0;
            rgb[c] = v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4);
        }
        CGFloat light = 0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2];
        CGFloat cap = light > kFieldCeiling ? kFieldCeiling / light : 1;
        for (int c = 0; c < 3; c++) {
            CGFloat v = MIN(1, rgb[c] * cap);
            p[c] = (unsigned char)floor(255 * (v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055));
        }
        p[3] = 255;
    }
    CGImageRef field = CGBitmapContextCreateImage(bitmap);
    CGContextRelease(bitmap);
    return field;
}

CGImageRef SGLyricsPassageBackdrop(CGImageRef cover, CGSize size) {
    CGContextRef context = newContext((size_t)size.width, (size_t)size.height);
    if (!context) return NULL;
    CGRect bounds = {CGPointZero, size};
    // Black, as the page is under its field; a missing cover leaves it black with the shade.
    CGContextSetRGBFillColor(context, 0, 0, 0, 1);
    CGContextFillRect(context, bounds);
    CGImageRef field = cover ? newField(cover) : NULL;
    if (field) {
        CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
        CGFloat longer = MAX(size.width, size.height);
        for (size_t k = 0; k < sizeof(kCopy) / sizeof(kCopy[0]); k++) {
            CGFloat side = kCopy[k].side * longer;
            CGContextSaveGState(context);
            // Core Graphics counts up from the bottom.
            CGContextTranslateCTM(context, kCopy[k].x * size.width, size.height - kCopy[k].y * size.height);
            CGContextRotateCTM(context, kCopy[k].turn);
            CGContextSetAlpha(context, kCopy[k].opacity);
            CGContextDrawImage(context, CGRectMake(-side / 2, -side / 2, side, side), field);
            CGContextRestoreGState(context);
        }
        CGImageRelease(field);
    }
    // The shade over the bottom, where the lock screen's controls are.
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGFloat components[] = {0, 0, 0, 0, 0, 0, 0, kShadeAlpha};
    CGFloat locations[] = {0, 1};
    CGGradientRef shade = CGGradientCreateWithColorComponents(space, components, locations, 2);
    CGColorSpaceRelease(space);
    CGContextDrawLinearGradient(context, shade, CGPointMake(0, size.height * (1 - kShadeFrom)), CGPointZero, kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(shade);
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
        CGContextSetRGBFillColor(context, 0, 0, 0, 1);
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
    return SGLyricsPassageWriteUnless(file, passage, backdrop, from, to, tail, nil);
}

BOOL SGLyricsPassageWriteUnless(NSURL *file, SGLyricsPassage *passage, CGImageRef backdrop, double from, double to, double tail,
                                BOOL (^stop)(void)) {
    CFAbsoluteTime began = CFAbsoluteTimeGetCurrent();
    SGLyricsPassageLastWrite = (SGLyricsPassageWriteStats){0};
    if (!file || !passage || to <= from) return NO;
    double end = to + MAX(tail, 0);
    // The lock screen loops a clip shorter than this; a passage never is.
    end = MAX(end, from + 2);
    NSArray<NSNumber *> *times = [passage frameTimesFrom:from to:end];
    CGSize size = passage.size;
    CMVideoFormatDescriptionRef format = NULL;
    if (CMVideoFormatDescriptionCreate(NULL, kCMVideoCodecType_JPEG, (int32_t)size.width, (int32_t)size.height, NULL, &format) != noErr) {
        SGLyricsPassageLastWrite.failed = "no format";
        return NO;
    }
    NSURL *partial = [file URLByAppendingPathExtension:@"partial"];
    [NSFileManager.defaultManager removeItemAtURL:partial error:nil];
    AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:partial fileType:AVFileTypeQuickTimeMovie error:nil];
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:nil
                                                                 sourceFormatHint:format];
    input.expectsMediaDataInRealTime = NO;
    BOOL ok = writer && [writer canAddInput:input];
    const char *failed = ok ? NULL : "no writer";
    if (ok) {
        [writer addInput:input];
        ok = [writer startWriting];
        if (ok) [writer startSessionAtSourceTime:kCMTimeZero];
        else failed = "not started";
    }
    CGContextRef context = ok ? newFrameContext(passage) : NULL;
    if (ok && !context) failed = "no frame to draw in";
    ok = ok && context;
    const int32_t timescale = 600;
    int32_t clipEnd = (int32_t)lround((end - from) * timescale);
    NSUInteger stored = 0;
    double drawnTo = from;
    for (NSUInteger k = 0; ok && k < times.count; k++) {
        if (stop && stop()) {
            failed = "no longer wanted";
            ok = NO;
            break;
        }
        @autoreleasepool {
            double t = times[k].doubleValue;
            drawnTo = t;
#ifdef SG_PASSAGE_FRAME_DELAY_MS
            // The harness (lockwake): a frame as slow as the phone's (about 12 ms on 4 December, where a Mac takes 3).
            usleep(SG_PASSAGE_FRAME_DELAY_MS * 1000);
#endif
            int32_t at = (int32_t)lround((t - from) * timescale);
            int32_t next = k + 1 < times.count ? (int32_t)lround((times[k + 1].doubleValue - from) * timescale) : clipEnd;
            if (next <= at) continue;
            paint(context, passage, backdrop, t);
            NSData *jpeg = jpegOf(context);
            if (!jpeg) failed = "a frame not made a JPEG";
            ok = jpeg && append(writer, input, format, jpeg, CMTimeMake(at, timescale), CMTimeMake(next - at, timescale));
            if (jpeg && !ok) failed = writer.status == AVAssetWriterStatusWriting ? "a frame not taken in time" : "a frame refused";
            stored++;
        }
    }
    if (context) CGContextRelease(context);
    CFRelease(format);
    if (!ok || !stored) {
        // How far it got, so a stopped write still tells how fast drawing is going.
        SGLyricsPassageLastWrite.seconds = CFAbsoluteTimeGetCurrent() - began;
        SGLyricsPassageLastWrite.frames = stored;
        SGLyricsPassageLastWrite.clipSeconds = drawnTo - from;
        SGLyricsPassageLastWrite.failed = failed ?: "no frames";
        if (writer.status == AVAssetWriterStatusWriting) [writer cancelWriting];
        return NO;
    }
    [input markAsFinished];
    [writer endSessionAtSourceTime:CMTimeMake(clipEnd, timescale)];
    dispatch_semaphore_t written = dispatch_semaphore_create(0);
    [writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(written); }];
    if (dispatch_semaphore_wait(written, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)))) {
        SGLyricsPassageLastWrite.failed = "not finished in 10 s";
        [writer cancelWriting];
        return NO;
    }
    if (writer.status != AVAssetWriterStatusCompleted) {
        SGLyricsPassageLastWrite.failed = "not finished";
        return NO;
    }
    [NSFileManager.defaultManager removeItemAtURL:file error:nil];
    if (![NSFileManager.defaultManager moveItemAtURL:partial toURL:file error:nil]) {
        SGLyricsPassageLastWrite.failed = "not moved into place";
        return NO;
    }
    SGLyricsPassageLastWrite = (SGLyricsPassageWriteStats){
        .seconds = CFAbsoluteTimeGetCurrent() - began, .frames = stored, .clipSeconds = end - from,
    };
    return YES;
}
