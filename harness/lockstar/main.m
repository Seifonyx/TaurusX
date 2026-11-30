// The lock screen's star (Shared/AnimatedArtwork/LockScreenStar.x) on MediaPlayer's real like command. The
// command's targets are tracked by wrapping addTargetWithHandler:/removeTarget: around whatever is installed, and a
// lock-screen tap is played by calling every handler the command holds, as MediaPlayer does.
//
// Spotify's song change is played as it does it: every target taken off the like command, the command disabled and
// set not active. Checks:
//   1 the star switched on: a handler on the command, enabled; a tap moves the view to the lyrics and fills the star
//   2 a song change with the lyrics on: the star still enabled, still filled
//   3 the first tap straight after a song change (no run-loop turn in between) is heard
// The log ends with "lockstar checks: n of 3 right -- PASS".
#import <MediaPlayer/MediaPlayer.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

extern NSUInteger HarnessTargetsSet;
NSString *SGLockScreenCurrentStarView(void);

static NSMutableArray *sg_targets;   // pairs of target, handler
static id (*origAdd)(id, SEL, id);
static void (*origRemove)(id, SEL, id);

static id spyAdd(MPRemoteCommand *self, SEL _cmd, id handler) {
    id target = origAdd(self, _cmd, handler);
    if (self == MPRemoteCommandCenter.sharedCommandCenter.likeCommand) [sg_targets addObject:@[target, [handler copy]]];
    return target;
}

static void spyRemove(MPRemoteCommand *self, SEL _cmd, id target) {
    if (self == MPRemoteCommandCenter.sharedCommandCenter.likeCommand) {
        NSIndexSet *gone = [sg_targets indexesOfObjectsPassingTest:^BOOL(NSArray *pair, NSUInteger i, BOOL *stop) {
            return !target || pair[0] == target;
        }];
        [sg_targets removeObjectsAtIndexes:gone];
    }
    origRemove(self, _cmd, target);
}

static void spy(void) {
    sg_targets = [NSMutableArray array];
    Method add = class_getInstanceMethod(MPRemoteCommand.class, @selector(addTargetWithHandler:));
    origAdd = (void *)method_setImplementation(add, (IMP)spyAdd);
    Method remove = class_getInstanceMethod(MPRemoteCommand.class, @selector(removeTarget:));
    origRemove = (void *)method_setImplementation(remove, (IMP)spyRemove);
}

// A tap on the lock screen: every handler, as MediaPlayer calls them. YES if one answered success.
static BOOL tap(void) {
    BOOL heard = NO;
    for (NSArray *pair in [sg_targets copy]) {
        MPRemoteCommandHandlerStatus (^handler)(MPRemoteCommandEvent *) = pair[1];
        if (handler(nil) == MPRemoteCommandHandlerStatusSuccess) heard = YES;
    }
    return heard;
}

static void spin(double seconds) {
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static void songChange(void) {
    MPFeedbackCommand *like = MPRemoteCommandCenter.sharedCommandCenter.likeCommand;
    [like removeTarget:nil];
    like.enabled = NO;
    like.active = NO;
}

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation HarnessDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    // From a run-loop timer, not a main-queue block: the tweak's own main-queue work must run while this spins.
    [self performSelector:@selector(run) withObject:nil afterDelay:0.1];
    return YES;
}

- (void)run {
    NSUInteger checks = 0, failures = 0;
    MPFeedbackCommand *like = MPRemoteCommandCenter.sharedCommandCenter.likeCommand;
    spy();
    [NSUserDefaults.standardUserDefaults setObject:@"canvas" forKey:@"harness.view"];
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"spotifyglass.lockscreen.star"];
    spin(0.3);
    extern id HarnessObserver;
    NSLog(@"[harness] star default %d, tweak observer %@", [NSUserDefaults.standardUserDefaults boolForKey:@"spotifyglass.lockscreen.star"],
          HarnessObserver);

    // 1
    NSMutableArray<NSString *> *wrong = [NSMutableArray array];
    if (!sg_targets.count) [wrong addObject:@"no handler on the command"];
    if (!like.enabled) [wrong addObject:@"not enabled"];
    BOOL heard = tap();
    spin(0.3);
    if (!heard) [wrong addObject:@"tap not heard"];
    if (![SGLockScreenCurrentStarView() isEqualToString:@"lyrics"]) [wrong addObject:@"view not moved to the lyrics"];
    if (!like.active) [wrong addObject:@"star not filled with the lyrics on"];
    checks++;
    if (wrong.count) failures++;
    NSLog(@"[harness] check 1 star switched on, tapped: %lu handlers, enabled %d, active %d -- %@", (unsigned long)sg_targets.count,
          like.enabled, like.active, wrong.count ? [wrong componentsJoinedByString:@"; "] : @"ok");

    // 2
    wrong = [NSMutableArray array];
    songChange();
    spin(0.3);
    if (!sg_targets.count) [wrong addObject:@"no handler left on the command"];
    if (!like.enabled) [wrong addObject:@"star disabled"];
    if (!like.active) [wrong addObject:@"star shown off with the lyrics on"];
    checks++;
    if (wrong.count) failures++;
    NSLog(@"[harness] check 2 song change, lyrics on: %lu handlers, enabled %d, active %d -- %@", (unsigned long)sg_targets.count,
          like.enabled, like.active, wrong.count ? [wrong componentsJoinedByString:@"; "] : @"ok");

    // 3
    wrong = [NSMutableArray array];
    songChange();
    heard = tap();
    spin(0.3);
    if (!heard) [wrong addObject:@"first tap after the song change not heard"];
    if (![SGLockScreenCurrentStarView() isEqualToString:@"canvas"]) [wrong addObject:@"view not moved back to the art"];
    if (like.active) [wrong addObject:@"star still filled on the art"];
    if (!like.enabled) [wrong addObject:@"star disabled"];
    checks++;
    if (wrong.count) failures++;
    NSLog(@"[harness] check 3 first tap after a song change: heard %d, view %@, active %d, targets set %lu -- %@", heard,
          SGLockScreenCurrentStarView(), like.active, (unsigned long)HarnessTargetsSet,
          wrong.count ? [wrong componentsJoinedByString:@"; "] : @"ok");

    NSLog(@"[harness] lockstar checks: %lu of %lu right -- %@", (unsigned long)(checks - failures), (unsigned long)checks,
          failures ? @"FAIL" : @"PASS");
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
