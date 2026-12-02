// Edits from the Taurus 2 fork (gitlab.com/useriscoolb/taurus-3) checked on stand-ins. The lyrics page is a stand-in under
// Spotify's class name, made before the tweak's hooks go in, inside two views painted the way the player's are. Checks:
//   1 the lyrics page laid out: the views around it are cleared and it has its glass
//   2 the page leaves: the views around it get their colours back and its glass goes, so nothing of it shows on the player
//   3 a line's meanings shown: the sheet has a Close button at its top right
//   4 Close tapped: the sheet goes
// The log ends with "forkedits checks: n of 4 right -- PASS".
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Shared/LyricsMeanings/Meanings.h"
#import "MeaningSheet.h"

extern UIViewController *HarnessTop;

__attribute__((constructor(101))) static void makeStandIns(void) {
    Class page = objc_allocateClassPair(UIView.class, "_TtC32Lyrics_FullscreenElementPageImpl14FullscreenView", 0);
    objc_registerClassPair(page);
}

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

static NSUInteger checks, failures;

static void check(BOOL right, NSString *what) {
    checks++;
    if (!right) failures++;
    NSLog(@"[harness] check %lu %@ -- %@", (unsigned long)checks, what, right ? @"ok" : @"WRONG");
}

static BOOL hasGlass(UIView *view) {
    for (UIView *sub in view.subviews) if ([sub isKindOfClass:UIVisualEffectView.class]) return YES;
    return NO;
}

static BOOL painted(UIView *view, UIColor *color) {
    return view.layer.backgroundColor && CGColorEqualToColor(view.layer.backgroundColor, color.CGColor);
}

@implementation HarnessDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    [self performSelector:@selector(run) withObject:nil afterDelay:1];
    return YES;
}

- (void)run {
    UIView *root = self.window.rootViewController.view;
    UIColor *outerColor = UIColor.redColor, *innerColor = UIColor.blueColor;
    UIView *outer = [[UIView alloc] initWithFrame:root.bounds], *inner = [[UIView alloc] initWithFrame:root.bounds];
    outer.backgroundColor = outerColor;
    inner.backgroundColor = innerColor;
    [root addSubview:outer];
    [outer addSubview:inner];
    UIView *page = [[NSClassFromString(@"_TtC32Lyrics_FullscreenElementPageImpl14FullscreenView") alloc] initWithFrame:root.bounds];
    [inner addSubview:page];
    [page setNeedsLayout];
    [page layoutIfNeeded];
    check(!inner.layer.backgroundColor && !outer.layer.backgroundColor && hasGlass(page),
          [NSString stringWithFormat:@"lyrics page laid out: around it %@ and %@ (none), glass %d", inner.layer.backgroundColor ? @"painted" : @"clear",
           outer.layer.backgroundColor ? @"painted" : @"clear", hasGlass(page)]);

    [page removeFromSuperview];
    check(painted(inner, innerColor) && painted(outer, outerColor) && !hasGlass(page),
          [NSString stringWithFormat:@"lyrics page left: inner %@, outer %@ (their colours), glass %d (0)", painted(inner, innerColor) ? @"blue" : @"not blue",
           painted(outer, outerColor) ? @"red" : @"not red", hasGlass(page)]);
    [outer removeFromSuperview];

    SGLyricsMeaning *meaning = [SGLyricsMeaning new];
    meaning.fragment = @"a line of the song";
    meaning.body = @"What the line is about, as an annotation says it, long enough to take a few lines of the sheet.";
    meaning.author = SGLyricsMeaningByArtist;
    meaning.url = @"https://genius.com/";
    HarnessTop = self.window.rootViewController;
    SGRShowMeanings(@"A line of the song", @[meaning]);
    [self performSelector:@selector(sheetShown) withObject:nil afterDelay:1.5];
}

- (void)sheetShown {
    UIViewController *sheet = self.window.rootViewController.presentedViewController;
    [sheet.view layoutIfNeeded];
    __block UIButton *close = nil;
    NSMutableArray<UIView *> *views = [NSMutableArray arrayWithObject:sheet.view ?: [UIView new]];
    while (views.count && !close) {
        UIView *view = views.firstObject;
        [views removeObjectAtIndex:0];
        if ([view isKindOfClass:UIButton.class] && [view.accessibilityLabel isEqualToString:@"Close"]) close = (UIButton *)view;
        [views addObjectsFromArray:view.subviews];
    }
    CGRect frame = close ? [close convertRect:close.bounds toView:sheet.view] : CGRectNull;
    CGFloat width = sheet.view.bounds.size.width;
    check(close && CGRectGetMaxX(frame) > width - 60 && CGRectGetMinY(frame) < 100 && frame.size.width >= 30,
          [NSString stringWithFormat:@"meaning sheet %@ has Close at %@ in %.0f wide", NSStringFromClass(sheet.class), NSStringFromCGRect(frame), width]);
    [close sendActionsForControlEvents:UIControlEventTouchUpInside];
    [self performSelector:@selector(sheetClosed) withObject:nil afterDelay:1.5];
}

- (void)sheetClosed {
    UIViewController *still = self.window.rootViewController.presentedViewController;
    check(!still, [NSString stringWithFormat:@"Close tapped: presented now %@ (none)", still ? NSStringFromClass(still.class) : @"none"]);
    NSLog(@"[harness] forkedits checks: %lu of %lu right -- %@", (unsigned long)(checks - failures), (unsigned long)checks,
          failures ? @"FAIL" : @"PASS");
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
