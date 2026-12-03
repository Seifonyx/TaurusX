// Vesper's look harness: the real Kit tokens and glass (SGRTokens.m, SGRGlass.m), Home's tiles (HomeTiles.m) and the
// player's trace (PlayerTrace.m) on stand-ins of Spotify's views, checked for what shows on screen.
// The log ends with "vesperlook checks: n of 6 right -- PASS".
#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Home/Home.h"
#import "PlayerTrace.h"

extern double HarnessPosition, HarnessDuration;
extern float HarnessLevel;
extern BOOL HarnessPlaying;

static NSUInteger sg_checks, sg_failures;

static void check(NSString *name, BOOL right, NSString *detail) {
    sg_checks++;
    if (!right) sg_failures++;
    NSLog(@"[harness] check %lu %@: %@ -- %@", (unsigned long)sg_checks, name, detail, right ? @"ok" : @"WRONG");
}

static BOOL sameColor(UIColor *a, UIColor *b) {
    CGFloat r1, g1, b1, a1, r2, g2, b2, a2;
    if (![a getRed:&r1 green:&g1 blue:&b1 alpha:&a1] || ![b getRed:&r2 green:&g2 blue:&b2 alpha:&a2]) return NO;
    return fabs(r1 - r2) < 0.01 && fabs(g1 - g2) < 0.01 && fabs(b1 - b2) < 0.01 && fabs(a1 - a2) < 0.01;
}

static UIImage *solid(UIColor *color) {
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(64, 64)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [color setFill];
        [context fillRect:CGRectMake(0, 0, 64, 64)];
    }];
}

// A shortcut tile as Spotify builds one (Shortcut.Card.Home): a fill the tile's size, the cover's square with the
// Encore image view in it, and the name beside it.
static UIView *makeTile(CGRect frame, UIColor *cover, NSString *name) {
    UIView *tile = [[UIView alloc] initWithFrame:frame];
    tile.accessibilityIdentifier = @"Shortcut.Card.Home";
    UIView *fill = [[UIView alloc] initWithFrame:tile.bounds];
    fill.backgroundColor = [UIColor colorWithWhite:0.16 alpha:1];
    [tile addSubview:fill];
    UIView *square = [[UIView alloc] initWithFrame:CGRectMake(0, 0, frame.size.height, frame.size.height)];
    UIView *holder = [[UIView alloc] initWithFrame:square.bounds];
    holder.accessibilityIdentifier = @"Encore.ImageView";
    UIImageView *image = [[UIImageView alloc] initWithFrame:holder.bounds];
    image.image = solid(cover);
    [holder addSubview:image];
    [square addSubview:holder];
    [tile addSubview:square];
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(frame.size.height + 10, 0, frame.size.width - frame.size.height - 16, frame.size.height)];
    label.text = name;
    label.numberOfLines = 2;
    label.textColor = UIColor.whiteColor;
    label.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    [tile addSubview:label];
    return tile;
}

static UIView *surfaceOf(UIView *tile) {
    for (UIView *sub in tile.subviews) {
        if (sub != tile.subviews.firstObject && object_getClass(sub) == UIView.class && CGRectEqualToRect(sub.frame, tile.bounds)) return sub;
    }
    return nil;
}

static SGRTraceView *traceIn(UIView *slider) {
    for (UIView *sub in slider.subviews) if ([sub isKindOfClass:SGRTraceView.class]) return (SGRTraceView *)sub;
    return nil;
}

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation HarnessDelegate {
    UIView *_tileRed, *_tileGreen;
    UISlider *_slider;
    SGRTraceView *_lone;
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = UIColor.blackColor;
    self.window.rootViewController = root;
    [self.window makeKeyAndVisible];
    UIView *page = root.view;

    CAGradientLayer *dusk = [CAGradientLayer layer];
    dusk.frame = CGRectMake(0, 0, page.bounds.size.width, 320);
    dusk.colors = @[(id)SGRDusk().CGColor, (id)[SGRDusk() colorWithAlphaComponent:0].CGColor];
    [page.layer addSublayer:dusk];

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(20, 70, 300, 44)];
    title.text = @"Home";
    title.textColor = UIColor.whiteColor;
    title.font = SGRDisplayFont(UIFontTextStyleLargeTitle, UIFontWeightHeavy, UIContentSizeCategoryLarge);
    [page addSubview:title];

    CGFloat width = (page.bounds.size.width - 40) / 2;
    _tileRed = makeTile(CGRectMake(16, 130, width, 56), [UIColor colorWithRed:0.75 green:0.12 blue:0.1 alpha:1], @"Liked Songs");
    _tileGreen = makeTile(CGRectMake(24 + width, 130, width, 56), [UIColor colorWithRed:0.1 green:0.6 blue:0.2 alpha:1], @"English Songs");
    [page addSubview:_tileRed];
    [page addSubview:_tileGreen];

    UILabel *heading = [[UILabel alloc] initWithFrame:CGRectMake(20, 210, 300, 30)];
    heading.text = @"Jump back in";
    heading.textColor = UIColor.whiteColor;
    heading.font = SGRDisplayFont(UIFontTextStyleTitle2, UIFontWeightBold, UIContentSizeCategoryLarge);
    [page addSubview:heading];

    _slider = [[UISlider alloc] initWithFrame:CGRectMake(24, 520, page.bounds.size.width - 48, 34)];
    [page addSubview:_slider];

    _lone = [[SGRTraceView alloc] initWithFrame:CGRectMake(24, 600, 342, 26)];
    [page addSubview:_lone];

    [self performSelector:@selector(runChecks) withObject:nil afterDelay:0.6];
    return YES;
}

- (void)checkFace {
    UIFont *large = SGRDisplayFont(UIFontTextStyleLargeTitle, UIFontWeightHeavy, UIContentSizeCategoryLarge);
    UIFont *heading = SGRDisplayFont(UIFontTextStyleTitle2, UIFontWeightBold, UIContentSizeCategoryLarge);
    UIFont *system = SGRFont(UIFontTextStyleLargeTitle, UIFontWeightHeavy, UIContentSizeCategoryLarge);
    CGFloat ours = [@"Vesper" sizeWithAttributes:@{NSFontAttributeName: large}].width;
    CGFloat theirs = [@"Vesper" sizeWithAttributes:@{NSFontAttributeName: system}].width;
    BOOL right = SGRDisplayFontAvailable() && [large.fontName isEqualToString:@"SchibstedGrotesk-ExtraBold"]
        && [heading.fontName isEqualToString:@"SchibstedGrotesk-Bold"] && large.pointSize == system.pointSize
        && ours > 10 && fabs(ours - theirs) > 0.5;
    check(@"display face", right, [NSString stringWithFormat:@"title %@ %.0fpt (system %.0fpt), heading %@, \"Vesper\" %.1fpt wide against %.1fpt in SF",
                                   large.fontName, large.pointSize, system.pointSize, heading.fontName, ours, theirs]);
}

- (void)checkTiles {
    SGRHomeStyleTile(_tileRed);
    SGRHomeStyleTile(_tileGreen);
    UIView *red = surfaceOf(_tileRed), *green = surfaceOf(_tileGreen);
    BOOL sheen = NO;
    for (CALayer *layer in red.layer.sublayers) sheen |= [layer isKindOfClass:CAGradientLayer.class];
    BOOL right = red && green && sameColor(red.backgroundColor, SGRGraphite()) && sameColor(green.backgroundColor, SGRGraphite())
        && fabs(red.layer.cornerRadius - 10) < 0.01 && !sheen;
    check(@"home tiles graphite", right, [NSString stringWithFormat:@"red cover's tile %@, green cover's %@, corner %.1f, sheen %d",
                                          red.backgroundColor, green.backgroundColor, red.layer.cornerRadius, sheen]);
}

- (void)checkGlass {
    Class glassClass = NSClassFromString(@"UIGlassEffect");
    UIVisualEffect *effect = SGRGraphiteGlassEffect(NO);
    UIVisualEffectView *pane = [[UIVisualEffectView alloc] initWithEffect:SGGlassEffect()];
    SGRMakeGraphite(pane);
    if (!glassClass) {
        check(@"graphite glass", YES, @"no UIGlassEffect before iOS 26: the blur stays");
        return;
    }
    UIColor *tint = [effect respondsToSelector:@selector(tintColor)] ? [(id)effect tintColor] : nil;
    UIColor *paneTint = [pane.effect respondsToSelector:@selector(tintColor)] ? [(id)pane.effect tintColor] : nil;
    UIColor *want = [SGRGraphite() colorWithAlphaComponent:0.72];
    BOOL right = [effect isKindOfClass:glassClass] && sameColor(tint, want) && [pane.effect isKindOfClass:glassClass] && sameColor(paneTint, want);
    check(@"graphite glass", right, [NSString stringWithFormat:@"effect %@ tint %@, pane tint %@", effect.class, tint, paneTint]);
}

- (void)checkRecorder {
    HarnessPlaying = YES;
    HarnessDuration = 200;
    HarnessLevel = -40;
    HarnessPosition = 20;   // 10%: slice 24
    for (int i = 0; i < 3; i++) SGRTraceRecordNow();
    HarnessLevel = -15;
    HarnessPosition = 120;  // 60%: slice 144
    for (int i = 0; i < 3; i++) SGRTraceRecordNow();
    HarnessPlaying = NO;
    HarnessPosition = 180;  // paused at 90%: slice 216, nothing recorded
    SGRTraceRecordNow();
    NSArray<NSNumber *> *slices = SGRTraceRecorded(@"spotify:track:harness");
    float quiet = slices[24].floatValue, loud = slices[144].floatValue, unheard = slices[12].floatValue, paused = slices[216].floatValue;
    BOOL right = slices.count == SGRTraceBins && quiet > 0.2 && quiet < loud && loud <= 1 && unheard < 0 && paused < 0;
    check(@"recorder", right, [NSString stringWithFormat:@"%lu slices: 10%% %.2f, 60%% %.2f, unheard %.2f, paused %.2f",
                               (unsigned long)slices.count, quiet, loud, unheard, paused]);
}

- (void)checkTraceView {
    float levels[240];
    for (int i = 0; i < 240; i++) levels[i] = i < 20 ? -1 : 0.55f + 0.35f * sinf(i * 0.21f);
    [_lone setLevels:levels count:240];
    _lone.progress = 0.5;
    [_lone layoutIfNeeded];
    NSArray<NSNumber *> *heights = _lone.barHeights;
    CGFloat low = CGFLOAT_MAX, high = 0;
    for (NSNumber *h in heights) { low = MIN(low, h.doubleValue); high = MAX(high, h.doubleValue); }
    NSUInteger bars = (NSUInteger)floor((342 + 4 - 2) / 4);
    CGFloat head = CGRectGetMidX(_lone.playheadFrame);
    BOOL right = _lone.heardBars >= bars / 2 - 2 && _lone.heardBars <= bars / 2 && _lone.comingDots >= bars / 2 - 3
        && heights.firstObject.doubleValue == 3 && high - low >= 12 && fabs(head - 171) <= 2 && _lone.playheadFrame.size.height == 26;
    check(@"trace drawn", right, [NSString stringWithFormat:@"%lu bars heard, %lu dots to come of %lu, heights %.0f to %.0f (first %.0f), playhead at %.1f",
                                  (unsigned long)_lone.heardBars, (unsigned long)_lone.comingDots, (unsigned long)bars, low, high,
                                  heights.firstObject.doubleValue, head]);
}

- (void)checkSlider {
    UISlider *slider = _slider;
    slider.value = 0.3;
    SGRTraceStyleSlider(slider, NO);
    SGRTraceFollowSlider(slider);
    SGRTraceView *trace = traceIn(slider);
    BOOL rest = trace && sameColor(slider.minimumTrackTintColor, UIColor.clearColor) && sameColor(slider.maximumTrackTintColor, UIColor.clearColor)
        && trace.alpha == 1 && fabs(trace.progress - 0.3) < 0.01;
    NSString *restText = [NSString stringWithFormat:@"rest: trace %@ alpha %.0f progress %.2f, track %@", trace ? @"on" : @"MISSING", trace.alpha, trace.progress, slider.minimumTrackTintColor];
    SGRTraceStyleSlider(slider, YES);
    BOOL held = sameColor(slider.minimumTrackTintColor, UIColor.whiteColor) && trace.alpha == 0;
    NSString *heldText = [NSString stringWithFormat:@"held: track %@, trace alpha %.0f", slider.minimumTrackTintColor, trace.alpha];
    SGRTraceStyleSlider(slider, NO);
    BOOL back = trace.alpha == 1 && sameColor(slider.minimumTrackTintColor, UIColor.clearColor);
    check(@"trace on the slider", rest && held && back, [NSString stringWithFormat:@"%@; %@; let go: alpha %.0f", restText, heldText, trace.alpha]);
    // The trace as the player shows it, for the screenshot: what the recorder heard and a song a third through.
    float levels[240];
    for (int i = 0; i < 240; i++) levels[i] = 0.5f + 0.4f * sinf(i * 0.13f) * cosf(i * 0.037f);
    [trace setLevels:levels count:240];
}

- (void)runChecks {
    [self checkFace];
    [self checkTiles];
    [self checkGlass];
    [self checkRecorder];
    [self checkTraceView];
    [self checkSlider];
    NSLog(@"[harness] keep the screenshot");
    NSLog(@"[harness] vesperlook checks: %lu of %lu right -- %@", (unsigned long)(sg_checks - sg_failures), (unsigned long)sg_checks,
          sg_failures ? @"FAIL" : @"PASS");
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
