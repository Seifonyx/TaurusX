// Vesper's mark and pixel art (Settings/SGVesperArt.m) as people see them, read back from what is drawn.
// Checks: the mark's ink fills its box and is centred; it leans (the left end sits lower than the right); half drawn
// covers about half its ink, from the left; the view draws itself while waiting and stands whole after; the mark
// before a title sits on the middle of the title's capitals (found in the drawn title) with a gap before the name;
// each art pixel is one flat square on screen (no blur); the update art's screen shows lit navy; the empty-page
// header centres the art. The screen is kept ("keep the screenshot"). Logs "vesperart checks: n of m right -- PASS".
#import <UIKit/UIKit.h>
#import "Settings/SGVesperArt.h"

void SGLogMessage(NSString *message) { NSLog(@"[harness] tweak: %@", message); }

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

static NSUInteger checks, failures;

static void check(BOOL right, NSString *what) {
    checks++;
    if (!right) failures++;
    NSLog(@"[harness] check %lu %@ -- %@", (unsigned long)checks, what, right ? @"ok" : @"WRONG");
}

// A view or image as RGBA bytes at the screen's scale, read back the way the screen would show it.
typedef struct { NSInteger width, height; uint8_t *bytes; } Bitmap;

static Bitmap bitmapOf(void (^draw)(CGContextRef), CGSize size, CGFloat scale) {
    Bitmap map = {(NSInteger)ceil(size.width * scale), (NSInteger)ceil(size.height * scale), NULL};
    map.bytes = calloc(map.width * map.height * 4, 1);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(map.bytes, map.width, map.height, 8, map.width * 4, space,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    CGContextTranslateCTM(context, 0, map.height);
    CGContextScaleCTM(context, scale, -scale);
    UIGraphicsPushContext(context);
    draw(context);
    UIGraphicsPopContext();
    CGContextRelease(context);
    return map;
}

static const uint8_t *at(Bitmap map, NSInteger x, NSInteger y) {
    return map.bytes + (y * map.width + x) * 4;
}

// The ink's box and how the ink lies across it: its rows' middle in the left and right fifths.
static void inkOf(Bitmap map, CGRect *box, CGFloat *leftMiddle, CGFloat *rightMiddle, NSUInteger *count) {
    NSInteger minX = map.width, minY = map.height, maxX = -1, maxY = -1;
    double lsum = 0, rsum = 0; NSUInteger ln = 0, rn = 0, n = 0;
    for (NSInteger y = 0; y < map.height; y++) for (NSInteger x = 0; x < map.width; x++) {
        if (at(map, x, y)[3] < 128) continue;
        n++;
        minX = MIN(minX, x); maxX = MAX(maxX, x); minY = MIN(minY, y); maxY = MAX(maxY, y);
    }
    CGFloat fifth = (maxX - minX) / 5.0;
    for (NSInteger y = 0; y < map.height; y++) for (NSInteger x = 0; x < map.width; x++) {
        if (at(map, x, y)[3] < 128) continue;
        if (x < minX + fifth) { lsum += y; ln++; }
        if (x > maxX - fifth) { rsum += y; rn++; }
    }
    *box = n ? CGRectMake(minX, minY, maxX - minX + 1, maxY - minY + 1) : CGRectZero;
    *leftMiddle = ln ? lsum / ln : 0; *rightMiddle = rn ? rsum / rn : 0; *count = n;
}

static Bitmap markBitmap(CGSize size, double progress) {
    return bitmapOf(^(CGContextRef context) {
        CGPathRef path = SGVesperMarkCreatePath(CGRectMake(0, 0, size.width, size.height), progress);
        CGContextAddPath(context, path);
        CGContextSetFillColorWithColor(context, UIColor.whiteColor.CGColor);
        CGContextFillPath(context);
        CGPathRelease(path);
    }, size, 2);
}

@implementation HarnessDelegate {
    SGVesperMarkView *_waiting;
    UIViewController *_root;
}

- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    _root = [UIViewController new];
    _root.view.backgroundColor = UIColor.blackColor;
    self.window.rootViewController = _root;
    [self.window makeKeyAndVisible];
    [self lookAtTheMark];
    [self performSelector:@selector(lookAtWaiting) withObject:nil afterDelay:0.6];
    return YES;
}

- (void)lookAtTheMark {
    // 1-2: the whole mark in a box twice as wide as its height: fitted, centred, and leaning up to the right.
    CGSize size = CGSizeMake(200, 100);
    Bitmap whole = markBitmap(size, 1);
    CGRect box; CGFloat left, right; NSUInteger inked;
    inkOf(whole, &box, &left, &right, &inked);
    CGFloat midX = CGRectGetMidX(box) / 2, midY = CGRectGetMidY(box) / 2, aspect = box.size.width / box.size.height;
    check(fabs(midX - 100) < 2 && fabs(midY - 50) < 2 && box.size.height / 2 > 96 && fabs(aspect - SGVesperMarkAspect()) < 0.08,
          [NSString stringWithFormat:@"the mark fitted: ink %.0fx%.0f pt centred at %.1f,%.1f in 200x100, %.2f wide a point of height (meant %.2f)",
           box.size.width / 2, box.size.height / 2, midX, midY, aspect, SGVesperMarkAspect()]);
    check(left - right > box.size.height * 0.08,
          [NSString stringWithFormat:@"it leans: the left end's ink sits %.1f pt lower than the right end's", (left - right) / 2]);
    // 3: half drawn: about half the ink, all of it on the left.
    Bitmap half = markBitmap(size, 0.5);
    CGRect halfBox; CGFloat hl, hr; NSUInteger halfInk;
    inkOf(half, &halfBox, &hl, &hr, &halfInk);
    double share = (double)halfInk / inked;
    check(share > 0.3 && share < 0.7 && CGRectGetMinX(halfBox) <= CGRectGetMinX(box) + 2 && CGRectGetMaxX(halfBox) < CGRectGetMaxX(box) - 20,
          [NSString stringWithFormat:@"half drawn: %.0f%% of the ink, from x %.0f to %.0f of %.0f to %.0f", share * 100,
           CGRectGetMinX(halfBox) / 2, CGRectGetMaxX(halfBox) / 2, CGRectGetMinX(box) / 2, CGRectGetMaxX(box) / 2]);
    Bitmap none = markBitmap(size, 0);
    CGRect noneBox; CGFloat nl, nr; NSUInteger noneInk;
    inkOf(none, &noneBox, &nl, &nr, &noneInk);
    free(whole.bytes); free(half.bytes); free(none.bytes);

    // On screen: the mark before a title, as Vesper's page has it, the title in the page's size.
    UILabel *title = [UILabel new];
    title.text = @"Vesper";
    title.font = [UIFont systemFontOfSize:34 weight:UIFontWeightHeavy];
    title.textColor = UIColor.whiteColor;
    SGVesperMarkView *mark = [SGVesperMarkView new];
    mark.tintColor = UIColor.whiteColor;
    [_root.view addSubview:mark];
    [_root.view addSubview:title];
    SGVesperPlaceMarkBeforeTitle(mark, title, CGRectMake(20, 80, 350, 41));
    [_root.view layoutIfNeeded];
    // 4: where the capitals are, read from a drawn V in the title's font and place (Vesper's p would reach below them).
    UILabel *caps = [[UILabel alloc] initWithFrame:title.frame];
    caps.font = title.font;
    caps.textColor = UIColor.whiteColor;
    caps.text = @"V";
    Bitmap drawn = bitmapOf(^(CGContextRef context) { [caps.layer renderInContext:context]; }, caps.bounds.size, 2);
    CGRect titleInk; CGFloat tl, tr; NSUInteger titleCount;
    inkOf(drawn, &titleInk, &tl, &tr, &titleCount);
    free(drawn.bytes);
    CGFloat capsMiddle = title.frame.origin.y + CGRectGetMidY(titleInk) / 2, markMiddle = CGRectGetMidY(mark.frame);
    CGFloat gap = CGRectGetMinX(title.frame) + CGRectGetMinX(titleInk) / 2 - CGRectGetMaxX(mark.frame);
    check(noneInk == 0 && fabs(capsMiddle - markMiddle) < 1.5 && gap > 4 && gap < 20 &&
          mark.frame.size.height >= titleInk.size.height / 2 && mark.frame.size.height < titleInk.size.height / 2 * 1.5,
          [NSString stringWithFormat:@"before the title: the mark %.0fx%.0f pt, its middle %.1f, the capitals' %.1f (%.0f pt tall), %.1f pt to the V of Vesper; nothing drawn at 0: %lu",
           mark.frame.size.width, mark.frame.size.height, markMiddle, capsMiddle, titleInk.size.height / 2, gap, (unsigned long)noneInk]);

    // 5-6: the pixel art at 3 points a pixel: every art pixel one flat colour on screen, the update art's screen lit.
    UIImage *art = SGVesperArtImage(SGVesperArtUpdate, 3);
    CGSize pixels = SGVesperArtPixels(SGVesperArtUpdate);
    CGFloat scale = art.scale, side = art.size.width / pixels.width;
    Bitmap artMap = bitmapOf(^(CGContextRef context) { [art drawAtPoint:CGPointZero]; }, art.size, scale);
    NSUInteger mixed = 0, lit = 0, wrong = 0, compared = 0;
    for (NSInteger y = 0; y < pixels.height; y++) for (NSInteger x = 0; x < pixels.width; x++) {
        NSInteger x0 = (NSInteger)round(x * side * scale), y0 = (NSInteger)round(y * side * scale);
        NSInteger x1 = (NSInteger)round((x + 1) * side * scale) - 1, y1 = (NSInteger)round((y + 1) * side * scale) - 1;
        const uint8_t *a = at(artMap, x0, y0), *b = at(artMap, x1, y1), *c = at(artMap, (x0 + x1) / 2, (y0 + y1) / 2);
        if (memcmp(a, b, 4) || memcmp(a, c, 4)) mixed++;
        CGFloat r, g, bl, alpha;
        [SGVesperArtColourAt(SGVesperArtUpdate, x, y) getRed:&r green:&g blue:&bl alpha:&alpha];
        if (alpha > 0) {
            compared++;
            if (abs((int)c[0] - (int)lround(r * 255)) > 3 || abs((int)c[1] - (int)lround(g * 255)) > 3 || abs((int)c[2] - (int)lround(bl * 255)) > 3) wrong++;
        }
        if (c[3] > 200 && c[2] > 200 && c[0] < 100) lit++;
    }
    free(artMap.bytes);
    check(mixed == 0 && wrong == 0 && fabs(side * scale - round(side * scale)) < 0.01,
          [NSString stringWithFormat:@"the art sharp: %.0fx%.0f px of art at %.2f pt each (%.0f screen pixels), %lu blurred, %lu of %lu off their colour",
           pixels.width, pixels.height, side, side * scale, (unsigned long)mixed, (unsigned long)wrong, (unsigned long)compared]);
    check(lit >= 12, [NSString stringWithFormat:@"the update art's screen shows the mark in lit navy: %lu pixels", (unsigned long)lit]);

    // 7: the empty page's header, on screen under the title: the art in its middle.
    UIView *header = SGVesperArtHeader(SGVesperArtListening, _root.view.bounds.size.width);
    header.frame = CGRectOffset(header.frame, 0, 150);
    [_root.view addSubview:header];
    UIView *image = header.subviews.firstObject;
    CGRect onScreen = [image convertRect:image.bounds toView:_root.view];
    check(fabs(CGRectGetMidX(onScreen) - CGRectGetMidX(_root.view.bounds)) <= 1 && CGRectGetMaxY(onScreen) <= CGRectGetMaxY(header.frame) &&
          onScreen.size.width > 150,
          [NSString stringWithFormat:@"the empty page's art: %.0fx%.0f pt, middle at %.1f of %.1f, within its header",
           onScreen.size.width, onScreen.size.height, CGRectGetMidX(onScreen), CGRectGetMidX(_root.view.bounds)]);
}

- (void)lookAtWaiting {
    // 8: waiting: the mark draws itself, then stands whole once it stops.
    _waiting = [[SGVesperMarkView alloc] initWithFrame:CGRectMake(20, 470, 120, 60)];
    _waiting.tintColor = UIColor.whiteColor;
    [_root.view addSubview:_waiting];
    _waiting.drawing = YES;
    NSMutableArray<NSNumber *> *seen = [NSMutableArray array];
    for (int i = 1; i <= 6; i++) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(i * 0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [seen addObject:@(self->_waiting.progress)];
            if (i < 6) return;
            self->_waiting.drawing = NO;
            double after = self->_waiting.progress;
            NSUInteger partial = 0, rising = 0;
            for (NSUInteger k = 0; k < seen.count; k++) {
                if (seen[k].doubleValue > 0.02 && seen[k].doubleValue < 0.98) partial++;
                if (k && seen[k].doubleValue > seen[k - 1].doubleValue) rising++;
            }
            check(partial >= 3 && rising >= 3 && after == 1,
                  [NSString stringWithFormat:@"waiting: drawn %@ every 0.2 s, whole once stopped (%.2f)",
                   [seen componentsJoinedByString:@" "], after]);
            NSLog(@"[harness] keep the screenshot");
            NSLog(@"[harness] vesperart checks: %lu of %lu right -- %@", (unsigned long)(checks - failures),
                  (unsigned long)checks, failures ? @"FAIL" : @"PASS");
        });
    }
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
