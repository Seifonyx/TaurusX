// The test card and banner (App/TestRunner/TestRunner.m) over a stand-in song list, one scenario per look, each ending
// in the look it checks so its screenshot shows it (kept on the harness-shots branch: "keep the screenshot"). A run
// "bar-tap-many" is put in Documents/spoti.pw as the computer puts one. Scenarios (HARNESS_SCENARIO):
//   ready    the card is at the top: the run's name, "36 steps", Start, a handle, no close button; nothing starts
//   hidden   the handle tapped: the card shrinks to a pill at the right edge, clear of the screen's top middle; the
//            pill tapped brings the card back; hidden again; nothing starts meanwhile
//   running  Start tapped: the card goes, the run is taken, the banner shows its name, "n/36 · s" and a filling ring
//   ended    a short run started: the banner shows "Test finished in" with a check
//   asking   a run starting with an ask of a long instruction: the banner shows every word of it, wrapped over lines
//            inside the banner, which grows to hold them and stays on the screen (on one line it was cut in the middle)
// Each logs "teststrip checks: n of m right -- PASS".
#import <UIKit/UIKit.h>
#import "TestRunner.h"

extern NSString *const SGKeyUpdateTestBuilds;

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, copy) NSString *scenario;
@end

static NSUInteger checks, failures;

static void check(BOOL right, NSString *what) {
    checks++;
    if (!right) failures++;
    NSLog(@"[harness] check %lu %@ -- %@", (unsigned long)checks, what, right ? @"ok" : @"WRONG");
}

static NSArray<UIWindow *> *allWindows(void) {
    NSMutableArray *all = [NSMutableArray array];
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes)
        if ([scene isKindOfClass:UIWindowScene.class]) [all addObjectsFromArray:((UIWindowScene *)scene).windows];
    return all;
}

static UIWindow *strip(void) {
    for (UIWindow *window in allWindows())
        if ([NSStringFromClass(window.class) isEqualToString:@"SGTestPromptStrip"]) return window;
    return nil;
}

// The banner: the shown window, not the card's or the app's, that holds the runner's glass.
static UIWindow *banner(UIWindow *app) {
    for (UIWindow *window in allWindows()) {
        if (window == app || window == strip() || window.hidden) continue;
        for (UIView *sub in window.subviews)
            if ([NSStringFromClass(sub.class) isEqualToString:@"SGRunnerGlass"]) return window;
    }
    return nil;
}

static void eachView(UIView *view, void (^fn)(UIView *)) {
    fn(view);
    for (UIView *sub in view.subviews) eachView(sub, fn);
}

static UIButton *button(UIView *in, NSString *label) {
    __block UIButton *found = nil;
    if (in) eachView(in, ^(UIView *view) {
        if (!found && [view isKindOfClass:UIButton.class] && [view.accessibilityLabel isEqualToString:label]) found = (UIButton *)view;
    });
    return found;
}

static NSArray<NSString *> *texts(UIView *in) {
    NSMutableArray *all = [NSMutableArray array];
    if (in) eachView(in, ^(UIView *view) {
        if ([view isKindOfClass:UILabel.class] && ((UILabel *)view).text.length) [all addObject:((UILabel *)view).text];
    });
    return all;
}

static BOOL hasCloseButton(UIView *in) {
    __block BOOL found = NO;
    if (in) eachView(in, ^(UIView *view) {
        if (![view isKindOfClass:UIButton.class]) return;
        UIButton *b = (UIButton *)view;
        UIImage *image = b.currentImage ?: b.configuration.image;
        if ([b.accessibilityLabel isEqualToString:@"Not now"] || [b.accessibilityLabel isEqualToString:@"Close"] ||
            [image.description containsString:@"xmark"]) found = YES;
    });
    return found;
}

static NSString *const kLongAsk = @"Lock the phone. When the screen goes dark, wait 10 s, wake it and watch the lyrics for 10 s. "
                                    @"Then unlock, open Settings and scroll down to Audio Lab";

static NSString *runFile(void) {
    return [SGTestRunFolder() stringByAppendingPathComponent:@"test-run.json"];
}

@implementation HarnessDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.scenario = NSProcessInfo.processInfo.environment[@"HARNESS_SCENARIO"] ?: @"ready";
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    [self paintList:self.window.rootViewController.view];
    [self.window makeKeyAndVisible];

    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults removeObjectForKey:@"spotifyglass.testrunner.startWithoutAsking"];
    [defaults setBool:YES forKey:SGKeyUpdateTestBuilds];
    NSMutableArray *steps = [NSMutableArray array];
    BOOL shortRun = [self.scenario isEqualToString:@"ended"] || [self.scenario isEqualToString:@"asking"];
    if ([self.scenario isEqualToString:@"asking"])
        [steps addObject:@{@"do": @"ask", @"text": kLongAsk, @"until": @{@"text": @"Never shown"}, @"s": @30}];
    while (steps.count < (shortRun ? 3 : 36)) [steps addObject:@{@"do": @"wait", @"s": shortRun ? @0.2 : @0.9}];
    [NSFileManager.defaultManager createDirectoryAtPath:SGTestRunFolder() withIntermediateDirectories:YES attributes:nil error:nil];
    [[NSJSONSerialization dataWithJSONObject:@{@"id": @"bar-tap-many", @"steps": steps} options:0 error:nil] writeToFile:runFile() atomically:YES];
    [self performSelector:@selector(cardShown) withObject:nil afterDelay:3];
    return YES;
}

// A dark list like the app's, for the screenshots to show the card over something.
- (void)paintList:(UIView *)root {
    root.backgroundColor = [UIColor colorWithWhite:0.07 alpha:1];
    CGFloat width = UIScreen.mainScreen.bounds.size.width;
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(20, 150, width - 40, 40)];
    title.text = @"Liked Songs";
    title.font = [UIFont systemFontOfSize:30 weight:UIFontWeightBold];
    title.textColor = UIColor.whiteColor;
    [root addSubview:title];
    NSArray *songs = @[@[@"Death Metal", @"Lowtide"], @[@"Deep End", @"Halcyon Days"], @[@"Paper Planes", @"Northbound"],
                       @[@"Glasshouse", @"Mira Vale"], @[@"Night Drive", @"The Outskirts"], @[@"Static Bloom", @"Ferns"],
                       @[@"Undertow", @"Coastline"], @[@"Afterglow", @"Juno Park"], @[@"Slow Burn", @"Ember & Ash"]];
    for (NSUInteger i = 0; i < songs.count; i++) {
        CGFloat y = 210 + i * 64;
        UIView *art = [[UIView alloc] initWithFrame:CGRectMake(20, y, 48, 48)];
        art.backgroundColor = [UIColor colorWithHue:i / 9.0 saturation:0.45 brightness:0.55 alpha:1];
        art.layer.cornerRadius = 4;
        [root addSubview:art];
        UILabel *name = [[UILabel alloc] initWithFrame:CGRectMake(80, y + 4, width - 100, 20)];
        name.text = songs[i][0];
        name.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
        name.textColor = UIColor.whiteColor;
        [root addSubview:name];
        UILabel *artist = [[UILabel alloc] initWithFrame:CGRectMake(80, y + 26, width - 100, 18)];
        artist.text = songs[i][1];
        artist.font = [UIFont systemFontOfSize:13.5];
        artist.textColor = [UIColor colorWithWhite:1 alpha:0.6];
        [root addSubview:artist];
    }
}

- (void)finish {
    NSLog(@"[harness] keep the screenshot");
    NSLog(@"[harness] teststrip checks: %lu of %lu right -- %@", (unsigned long)(checks - failures), (unsigned long)checks,
          failures ? @"FAIL" : @"PASS");
}

- (BOOL)collapsedNow {
    UIWindow *card = strip();
    CGFloat width = card.windowScene.coordinateSpace.bounds.size.width;
    return card && !card.hidden && card.frame.size.width < 70 && CGRectGetMaxX(card.frame) >= width - 14 &&
        !CGRectContainsPoint(card.frame, CGPointMake(width / 2, card.frame.origin.y + 20));
}

- (void)cardShown {
    UIWindow *card = strip();
    check(card && !card.hidden && card.frame.size.width >= 300 && card.frame.origin.y < 120 && fabs(card.frame.size.height - 82) < 1,
          [NSString stringWithFormat:@"a card at the top: %@", card ? NSStringFromCGRect(card.frame) : @"none"]);
    NSArray *shown = texts(card);
    // The ended scenario's run is a short one, of 3 steps.
    BOOL shortRun = [self.scenario isEqualToString:@"ended"] || [self.scenario isEqualToString:@"asking"];
    NSString *steps = shortRun ? @"3 steps" : @"36 steps";
    BOOL named = [shown containsObject:@"bar-tap-many"], about = NO;
    for (NSString *text in shown) if ([text containsString:steps]) about = YES;
    check(named && about && button(card, @"Start test") && button(card, @"Hide test") && !hasCloseButton(card),
          [NSString stringWithFormat:@"its name %d, \"%@\" %d, Start %d, handle %d, a close button %d (0): %@", named, steps, about,
           button(card, @"Start test") != nil, button(card, @"Hide test") != nil, hasCloseButton(card),
           [shown componentsJoinedByString:@" | "]]);

    if ([self.scenario isEqualToString:@"ready"]) {
        check([NSFileManager.defaultManager fileExistsAtPath:runFile()], @"nothing started: the run is still there");
        [self finish];
    } else if ([self.scenario isEqualToString:@"hidden"]) {
        [button(card, @"Hide test") sendActionsForControlEvents:UIControlEventTouchUpInside];
        [self performSelector:@selector(hidden1) withObject:nil afterDelay:1];
    } else {
        [button(card, @"Start test") sendActionsForControlEvents:UIControlEventTouchUpInside];
        [self performSelector:@selector(started) withObject:nil afterDelay:[self.scenario isEqualToString:@"ended"] ? 1.6 : 3.2];
    }
}

- (void)hidden1 {
    check(self.collapsedNow, [NSString stringWithFormat:@"handle tapped: a pill at the right edge, clear of the top middle: %@",
                              NSStringFromCGRect(strip().frame)]);
    [button(strip(), @"Show test") sendActionsForControlEvents:UIControlEventTouchUpInside];
    [self performSelector:@selector(shownAgain) withObject:nil afterDelay:1];
}

- (void)shownAgain {
    UIWindow *card = strip();
    check(card.frame.size.width >= 300 && fabs(card.frame.size.height - 82) < 1,
          [NSString stringWithFormat:@"pill tapped: the card back: %@", NSStringFromCGRect(card.frame)]);
    [button(card, @"Hide test") sendActionsForControlEvents:UIControlEventTouchUpInside];
    [self performSelector:@selector(hidden2) withObject:nil afterDelay:1];
}

- (void)hidden2 {
    BOOL waiting = [NSFileManager.defaultManager fileExistsAtPath:runFile()];
    check(self.collapsedNow && waiting, [NSString stringWithFormat:@"hidden again: a pill %d, the run still waiting %d", self.collapsedNow, waiting]);
    [self finish];
}

- (void)started {
    UIWindow *card = strip(), *bar = banner(self.window);
    BOOL taken = ![NSFileManager.defaultManager fileExistsAtPath:runFile()];
    check((!card || card.hidden) && taken && bar,
          [NSString stringWithFormat:@"Start tapped: the card gone %d, the run taken %d, a banner %@", !card || card.hidden, taken,
           bar ? NSStringFromCGRect(bar.frame) : @"none"]);
    NSArray *shown = texts(bar);
    if ([self.scenario isEqualToString:@"running"]) {
        BOOL count = NO;
        for (NSString *text in shown)
            if ([text rangeOfString:@"^[0-9]+/36 · [0-9]+ s$" options:NSRegularExpressionSearch].location != NSNotFound) count = YES;
        // The ring is the shape that is partly drawn; the faint track under it is always whole.
        __block CGFloat fill = 0;
        if (bar) eachView(bar, ^(UIView *view) {
            for (CALayer *layer in view.layer.sublayers) {
                if (![layer isKindOfClass:CAShapeLayer.class] || layer.hidden) continue;
                CGFloat end = ((CAShapeLayer *)layer).strokeEnd;
                if (end < 1) fill = MAX(fill, end);
            }
        });
        check([shown containsObject:@"bar-tap-many"] && count && fill > 0.02 && fill < 1,
              [NSString stringWithFormat:@"running: %@, the ring %.2f full", [shown componentsJoinedByString:@" | "], fill]);
    } else if ([self.scenario isEqualToString:@"asking"]) {
        __block UILabel *ask = nil;
        __block UIView *glass = nil;
        if (bar) eachView(bar, ^(UIView *view) {
            if ([view isKindOfClass:UILabel.class] && [((UILabel *)view).text isEqualToString:kLongAsk]) ask = (UILabel *)view;
            if ([NSStringFromClass(view.class) isEqualToString:@"SGRunnerGlass"]) glass = view;
        });
        // Every word: the text drawn whole in the label's frame, the label inside the banner, the banner on the screen.
        CGSize need = ask ? [ask sizeThatFits:CGSizeMake(ask.bounds.size.width, CGFLOAT_MAX)] : CGSizeZero;
        CGRect inGlass = ask && glass ? [ask convertRect:ask.bounds toView:glass] : CGRectNull;
        CGRect inBar = glass ? [glass convertRect:glass.bounds toView:bar] : CGRectNull;
        CGRect onScreen = CGRectOffset(inBar, bar.frame.origin.x, bar.frame.origin.y);
        CGRect screen = bar.windowScene.coordinateSpace.bounds;
        BOOL whole = ask && ask.numberOfLines == 0 && need.height <= ask.bounds.size.height + 0.5 && ask.bounds.size.width > 150;
        BOOL inside = glass && CGRectContainsRect(CGRectInset(glass.bounds, 8, 6), inGlass);
        BOOL lines = ask && ask.bounds.size.height > ask.font.lineHeight * 2.5;
        BOOL shownWhole = glass && CGRectContainsRect(screen, onScreen) && CGRectContainsRect(bar.bounds, inBar);
        check(whole && inside && lines && shownWhole,
              [NSString stringWithFormat:@"asking: the instruction %@, needs %.0f pt of %.0f, in %@ of the banner %@ on the screen at %@",
               ask ? @"shown" : @"missing", need.height, ask.bounds.size.height, NSStringFromCGRect(inGlass),
               NSStringFromCGRect(glass.bounds), NSStringFromCGRect(onScreen)]);
    } else {
        BOOL finished = NO;
        for (NSString *text in shown) if ([text hasPrefix:@"Test finished in"]) finished = YES;
        __block BOOL mark = NO;
        if (bar) eachView(bar, ^(UIView *view) {
            if ([view isKindOfClass:UIImageView.class] && ((UIImageView *)view).image && !view.hidden) mark = YES;
        });
        check(finished && mark, [NSString stringWithFormat:@"ended: %@, a mark %d", [shown componentsJoinedByString:@" | "], mark]);
    }
    [self finish];
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
