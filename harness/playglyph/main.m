// The player's play glyph (Redesigned/Player/PlayerControls.x) with two controls units, as Spotify's player can have:
// the one on screen and a second laid out after it (the lyrics' own). Stand-ins under Spotify's class names are made
// before the tweak's hooks go in: the unit, its play button (whose uiButtonTapped asks the player to pause or play,
// and the player says so a moment later), the skip buttons' icon class and the slider. Checks:
//   1 the song starts playing: the glyph on screen turns to pause, not only the second unit's
//   2 a tap on the glyph on screen turns it at the touch, and it stays on play once the player has paused
//   3 played again from elsewhere (the lock screen): both glyphs on pause
// The log ends with "playglyph checks: n of 3 right -- PASS".
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Shared/Player/PlayerState.h"

extern BOOL HarnessPaused;
extern id<SGPlayerStateObserver> HarnessObserver;
SPTPlayerState *SGPlayerState(void);

static Class sg_unit, sg_playButton;

static void tellPlayer(BOOL paused) {
    HarnessPaused = paused;
    [HarnessObserver playerStateDidChange:SGPlayerState()];
}

// What Spotify's button does with a tap: asks the player, whose new state comes back a beat later.
static void standInTapped(id self, SEL _cmd) {
    BOOL paused = !HarnessPaused;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ tellPlayer(paused); });
}

__attribute__((constructor(101))) static void makeStandIns(void) {
    sg_unit = objc_allocateClassPair(UIViewController.class, "_TtC20NowPlaying_ModesImpl28PlaybackControlsElementsUnit", 0);
    objc_registerClassPair(sg_unit);
    Class duration = objc_allocateClassPair(UIViewController.class, "_TtC20NowPlaying_ModesImpl19DurationElementUnit", 0);
    objc_registerClassPair(duration);
    sg_playButton = objc_allocateClassPair(UIView.class, "_TtC28EncoreConsumerMobile_BaseKit14PlayButtonView", 0);
    class_addMethod(sg_playButton, NSSelectorFromString(@"uiButtonTapped"), (IMP)standInTapped, "v@:");
    objc_registerClassPair(sg_playButton);
    Class icon = objc_allocateClassPair(UIView.class, "SPTEncoreIconView", 0);
    objc_registerClassPair(icon);
    Class slider = objc_allocateClassPair(UISlider.class, "_TtCO17NowPlaying_ECMKit11ProgressBar6Slider", 0);
    objc_registerClassPair(slider);
}

static UIView *skipButton(NSString *identifier, CGFloat x) {
    UIView *button = [[UIView alloc] initWithFrame:CGRectMake(x, 0, 56, 56)];
    button.accessibilityIdentifier = identifier;
    UIView *content = [[UIView alloc] initWithFrame:button.bounds];
    [content addSubview:[[NSClassFromString(@"SPTEncoreIconView") alloc] initWithFrame:CGRectMake(14, 14, 28, 28)]];
    [button addSubview:content];
    return button;
}

@interface HarnessUnit : NSObject
@property (nonatomic, strong) UIViewController *unit;
@property (nonatomic, strong) UIView *play;
@end
@implementation HarnessUnit
@end

static HarnessUnit *makeUnit(UIViewController *root, CGFloat y, BOOL hidden) {
    HarnessUnit *made = [HarnessUnit new];
    made.unit = [sg_unit new];
    [root addChildViewController:made.unit];
    made.unit.view.frame = CGRectMake(0, y, root.view.bounds.size.width, 80);
    made.unit.view.hidden = hidden;
    [root.view addSubview:made.unit.view];
    [made.unit didMoveToParentViewController:root];
    UIView *view = made.unit.view;
    [view addSubview:skipButton(@"SPTNowPlayingPreviousTrackButton", 40)];
    [view addSubview:skipButton(@"SPTNowPlayingNextTrackButton", 260)];
    made.play = [[sg_playButton alloc] initWithFrame:CGRectMake(150, 0, 64, 64)];
    made.play.accessibilityIdentifier = @"SPTNowPlayingPlayButton";
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.frame = made.play.bounds;
    [button addSubview:[[UIImageView alloc] initWithFrame:button.bounds]];
    [made.play addSubview:button];
    [view addSubview:made.play];
    [view setNeedsLayout];
    [view layoutIfNeeded];
    return made;
}

// What the glyph draws, read off its picture rather than the name it was given: on iOS 27 the two parted (the name said
// pause, the picture stayed play), and the button looked frozen.
static NSString *symbolOn(UIView *play) {
    for (UIView *button in play.subviews) {
        if (![button isKindOfClass:UIButton.class]) continue;
        for (UIView *sub in button.subviews) {
            if (![sub respondsToSelector:@selector(symbol)] || [sub isMemberOfClass:UIImageView.class]) continue;
            NSString *drawn = ((UIImageView *)sub).image.description;
            for (NSString *name in @[@"pause.fill", @"play.fill"])
                if ([drawn containsString:[NSString stringWithFormat:@"system: %@)", name]]) return name;
            return [NSString stringWithFormat:@"unknown picture (named %@)", [(id)sub symbol]];
        }
    }
    return @"none";
}

static NSString *_atTouch;

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation HarnessDelegate {
    HarnessUnit *_shown, *_second;
    NSUInteger _checks, _failures;
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    [self performSelector:@selector(build) withObject:nil afterDelay:0.3];
    return YES;
}

- (void)build {
    // Opened paused, as after a launch; the second unit lays out after the one on screen.
    tellPlayer(YES);
    _shown = makeUnit(self.window.rootViewController, 500, NO);
    _second = makeUnit(self.window.rootViewController, 700, YES);
    tellPlayer(NO);
    [self performSelector:@selector(afterPlaying) withObject:nil afterDelay:0.3];
}

- (void)afterPlaying {
    NSString *shown = symbolOn(_shown.play), *second = symbolOn(_second.play);
    BOOL right = [shown isEqualToString:@"pause.fill"] && [second isEqualToString:@"pause.fill"];
    _checks++;
    if (!right) _failures++;
    NSLog(@"[harness] check 1 playing: on screen %@, second unit %@ -- %@", shown, second, right ? @"ok" : @"WRONG (the glyph on screen kept play)");
    [_shown.play performSelector:NSSelectorFromString(@"uiButtonTapped")];
    _atTouch = symbolOn(_shown.play);
    [self performSelector:@selector(afterTap) withObject:nil afterDelay:1.8];
}

- (void)afterTap {
    NSString *shown = symbolOn(_shown.play);
    BOOL right = [_atTouch isEqualToString:@"play.fill"] && [shown isEqualToString:@"play.fill"] && HarnessPaused;
    _checks++;
    if (!right) _failures++;
    NSLog(@"[harness] check 2 tapped: %@ at the touch, %@ once paused (player paused %d) -- %@", _atTouch, shown, HarnessPaused,
          right ? @"ok" : @"WRONG");
    tellPlayer(NO);
    [self performSelector:@selector(afterResume) withObject:nil afterDelay:0.3];
}

- (void)afterResume {
    NSString *shown = symbolOn(_shown.play), *second = symbolOn(_second.play);
    BOOL right = [shown isEqualToString:@"pause.fill"] && [second isEqualToString:@"pause.fill"];
    _checks++;
    if (!right) _failures++;
    NSLog(@"[harness] check 3 played from elsewhere: on screen %@, second unit %@ -- %@", shown, second, right ? @"ok" : @"WRONG");
    NSLog(@"[harness] playglyph checks: %lu of %lu right -- %@", (unsigned long)(_checks - _failures), (unsigned long)_checks,
          _failures ? @"FAIL" : @"PASS");
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
