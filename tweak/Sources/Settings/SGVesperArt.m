#import "SGVesperArt.h"
#import <QuartzCore/QuartzCore.h>
#import "SGVesperArtData.h"

static const NSUInteger kStamps = sizeof(kSGVesperMarkStamps) / sizeof(kSGVesperMarkStamps[0]);

CGFloat SGVesperMarkAspect(void) {
    return (kSGVesperMarkInk[2] - kSGVesperMarkInk[0]) / (kSGVesperMarkInk[3] - kSGVesperMarkInk[1]);
}

CGPathRef SGVesperMarkCreatePath(CGRect box, double progress) {
    CGMutablePathRef path = CGPathCreateMutable();
    if (CGRectIsEmpty(box) || progress <= 0) return path;
    CGFloat inkWidth = kSGVesperMarkInk[2] - kSGVesperMarkInk[0], inkHeight = kSGVesperMarkInk[3] - kSGVesperMarkInk[1];
    CGFloat scale = MIN(box.size.width / inkWidth, box.size.height / inkHeight);
    CGFloat originX = CGRectGetMidX(box) - (kSGVesperMarkInk[0] + inkWidth / 2) * scale;
    CGFloat originY = CGRectGetMidY(box) - (kSGVesperMarkInk[1] + inkHeight / 2) * scale;
    NSUInteger count = (NSUInteger)llround(MIN(progress, 1) * kStamps);
    // Every stamp a circle wound the same way: filled, they make one shape.
    for (NSUInteger i = 0; i < count; i++) {
        CGFloat r = kSGVesperMarkStamps[i][2] * scale;
        CGPathAddEllipseInRect(path, NULL, CGRectMake(originX + kSGVesperMarkStamps[i][0] * scale - r,
                                                      originY + kSGVesperMarkStamps[i][1] * scale - r, 2 * r, 2 * r));
    }
    return path;
}

UIImage *SGVesperMarkImage(CGFloat height, UIColor *colour) {
    CGSize size = CGSizeMake(ceil(height * SGVesperMarkAspect()), height);
    UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGPathRef path = SGVesperMarkCreatePath(CGRectMake(0, 0, size.width, size.height), 1);
        CGContextAddPath(context.CGContext, path);
        CGContextSetFillColorWithColor(context.CGContext, (colour ?: UIColor.blackColor).CGColor);
        CGContextFillPath(context.CGContext);
        CGPathRelease(path);
    }];
    return colour ? image : [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

#pragma mark - The mark as a view

static const CFTimeInterval kDrawFor = 1.1, kHoldFor = 0.35;

@implementation SGVesperMarkView {
    CADisplayLink *_link;
    CFTimeInterval _began;
}

+ (Class)layerClass {
    return CAShapeLayer.class;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _progress = 1;
    self.userInteractionEnabled = NO;
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = @"Vesper";
    [self tintColorDidChange];
    return self;
}

- (CAShapeLayer *)shape {
    return (CAShapeLayer *)self.layer;
}

- (void)tintColorDidChange {
    [super tintColorDidChange];
    self.shape.fillColor = self.tintColor.CGColor;
}

- (void)setProgress:(double)progress {
    _progress = MAX(0, MIN(progress, 1));
    [self redraw];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [self redraw];
}

- (void)redraw {
    CGPathRef path = SGVesperMarkCreatePath(self.bounds, _progress);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.shape.path = path;
    [CATransaction commit];
    CGPathRelease(path);
}

- (void)setDrawing:(BOOL)drawing {
    if (_drawing == drawing) return;
    _drawing = drawing;
    [self updateLink];
    if (!drawing) self.progress = 1;
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self updateLink];
}

// Runs only while drawing and on screen. No frame rate is asked for: a capped link would hold the screen's
// refresh down with it.
- (void)updateLink {
    BOOL want = _drawing && self.window;
    if (want && !_link) {
        _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
        [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
        _began = CACurrentMediaTime();
    } else if (!want && _link) {
        [_link invalidate];
        _link = nil;
    }
}

- (void)tick:(CADisplayLink *)link {
    CFTimeInterval at = fmod(CACurrentMediaTime() - _began, kDrawFor + kHoldFor);
    double t = MIN(at / kDrawFor, 1);
    self.progress = 1 - pow(1 - t, 2.2);   // quick at first, slowing into the end, as a hand would
}

- (void)removeFromSuperview {
    [_link invalidate];
    _link = nil;
    [super removeFromSuperview];
}

@end

#pragma mark - The pixel world

typedef struct { int width, height; const char *const *rows; } SGArtData;

static SGArtData artData(SGVesperArt art) {
    switch (art) {
        case SGVesperArtUpdate: return (SGArtData){kSGVesperArtUpdateSize[0], kSGVesperArtUpdateSize[1], kSGVesperArtUpdate};
        case SGVesperArtUnplugged: return (SGArtData){kSGVesperArtUnpluggedSize[0], kSGVesperArtUnpluggedSize[1], kSGVesperArtUnplugged};
        case SGVesperArtListening:
        default: return (SGArtData){kSGVesperArtListeningSize[0], kSGVesperArtListeningSize[1], kSGVesperArtListening};
    }
}

static UIColor *paletteColour(char letter) {
    uint32_t rgb;
    switch (letter) {
        case 'W': rgb = 0xECEEF2; break;
        case 'L': rgb = 0xB0B6C0; break;
        case 'M': rgb = 0x787E8A; break;
        case 'D': rgb = 0x464B56; break;
        case 'S': rgb = 0x2C3038; break;
        case 'N': rgb = 0x223462; break;
        case 'B': rgb = 0x4F72DB; break;
        default: return nil;
    }
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0 green:((rgb >> 8) & 0xFF) / 255.0 blue:(rgb & 0xFF) / 255.0 alpha:1];
}

CGSize SGVesperArtPixels(SGVesperArt art) {
    SGArtData data = artData(art);
    return CGSizeMake(data.width, data.height);
}

UIColor *SGVesperArtColourAt(SGVesperArt art, NSInteger x, NSInteger y) {
    SGArtData data = artData(art);
    if (x < 0 || y < 0 || x >= data.width || y >= data.height) return UIColor.clearColor;
    return paletteColour(data.rows[y][x]) ?: UIColor.clearColor;
}

UIImage *SGVesperArtImage(SGVesperArt art, CGFloat pixel) {
    SGArtData data = artData(art);
    CGFloat screen = UIScreen.mainScreen.scale ?: 2;
    CGFloat device = MAX(1, round(pixel * screen));   // each art pixel this many screen pixels
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = screen;
    format.opaque = NO;
    CGSize size = CGSizeMake(data.width * device / screen, data.height * device / screen);
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef cg = context.CGContext;
        CGContextSetShouldAntialias(cg, NO);
        CGFloat side = device / screen;
        for (int y = 0; y < data.height; y++) {
            const char *row = data.rows[y];
            for (int x = 0; x < data.width && row[x]; x++) {
                UIColor *colour = paletteColour(row[x]);
                if (!colour) continue;
                CGContextSetFillColorWithColor(cg, colour.CGColor);
                CGContextFillRect(cg, CGRectMake(x * side, y * side, side, side));
            }
        }
    }];
}

#pragma mark - Placing it

void SGVesperPlaceMarkBeforeTitle(UIView *mark, UILabel *title, CGRect line) {
    UIFont *font = title.font;
    CGFloat markHeight = round(font.capHeight * 1.25), markWidth = round(markHeight * SGVesperMarkAspect());
    // A one-line label sets its text's line in the middle of its height; the capitals' middle is half their height
    // under the ascender's top.
    CGFloat capMiddle = CGRectGetMinY(line) + (line.size.height - font.lineHeight) / 2 + font.ascender - font.capHeight / 2;
    mark.frame = CGRectMake(CGRectGetMinX(line), round(capMiddle - markHeight / 2), markWidth, markHeight);
    CGFloat titleX = CGRectGetMaxX(mark.frame) + round(markHeight * 0.3);
    title.frame = CGRectMake(titleX, CGRectGetMinY(line), MAX(0, CGRectGetMaxX(line) - titleX), line.size.height);
}

UIView *SGVesperArtHeader(SGVesperArt art, CGFloat width) {
    UIImageView *image = [[UIImageView alloc] initWithImage:SGVesperArtImage(art, 3)];
    image.layer.magnificationFilter = kCAFilterNearest;
    image.accessibilityIdentifier = @"vesper.art";
    CGSize size = image.image.size;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, size.height + 36)];
    image.frame = CGRectMake(round((width - size.width) / 2), 28, size.width, size.height);
    image.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [header addSubview:image];
    return header;
}
