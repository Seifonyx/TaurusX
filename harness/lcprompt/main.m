// LiveContainer's prompt to switch to the app already open (App/About/LCPromptGuard.x). A stand-in LCSharedUtils is in
// the runtime before the tweak's constructor, as in LiveContainer's process, and the prompt is put up the way
// LiveContainer does it (TweakLoader/UIKit+GuestHooks.m, LCShowSwitchAppConfirmation): its own window, a bare
// controller, and an alert titled LiveContainer naming the app's bundle folder. Checks:
//   1 the prompt naming this app is not presented, and its window is hidden
//   2 the same prompt naming another app is presented, as LiveContainer meant
//   3 an alert of the app's own is presented
// The log ends with "lcprompt checks: n of 3 right -- PASS".
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

void SGLogMessage(NSString *message) { NSLog(@"[harness] tweak: %@", message); }

__attribute__((constructor(101))) static void standInLiveContainer(void) {
    Class utils = objc_allocateClassPair(NSObject.class, "LCSharedUtils", 0);
    objc_registerClassPair(utils);
}

static UIWindow *promptWindow(UIWindowScene *scene, NSString *bundle, UIAlertController **made) {
    UIWindow *window = [[UIWindow alloc] initWithWindowScene:scene];
    window.rootViewController = [UIViewController new];
    window.windowLevel = UIWindowLevelAlert;
    [window makeKeyAndVisible];
    NSString *message = [NSString stringWithFormat:@"Are you sure you want to switch to %@? Doing so will terminate this app.", bundle];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"LiveContainer" message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [window.rootViewController presentViewController:alert animated:NO completion:nil];
    *made = alert;
    return window;
}

static NSUInteger _checks, _failures;

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation HarnessDelegate {
    UIWindow *_own, *_other;
    UIAlertController *_ownAlert, *_otherAlert, *_appAlert;
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    [self performSelector:@selector(run) withObject:nil afterDelay:0.5];
    return YES;
}

- (void)run {
    UIWindowScene *scene = self.window.windowScene;
    UIAlertController *made = nil;
    _own = promptWindow(scene, NSBundle.mainBundle.bundlePath.lastPathComponent, &made);
    _ownAlert = made;
    [self performSelector:@selector(second) withObject:nil afterDelay:0.8];
}

- (void)second {
    UIAlertController *own = _ownAlert;
    BOOL kept = own.presentingViewController == nil && _own.hidden;
    NSLog(@"[harness] check 1 the prompt to switch to this app: presented %d, its window hidden %d -- %@",
          own.presentingViewController != nil, _own.hidden, kept ? @"ok" : @"WRONG");
    _checks += 1;
    if (!kept) _failures += 1;
    UIAlertController *made = nil;
    _other = promptWindow(self.window.windowScene, @"com.apple.example.app", &made);
    _otherAlert = made;
    [self performSelector:@selector(third) withObject:nil afterDelay:0.8];
}

- (void)third {
    BOOL shown = _otherAlert.presentingViewController != nil;
    NSLog(@"[harness] check 2 the prompt for another app: presented %d -- %@", shown, shown ? @"ok" : @"WRONG");
    _checks += 1;
    if (!shown) _failures += 1;
    [_otherAlert dismissViewControllerAnimated:NO completion:nil];
    _other.hidden = YES;
    _appAlert = [UIAlertController alertControllerWithTitle:@"Not everything loaded" message:@"Sign it now?" preferredStyle:UIAlertControllerStyleAlert];
    [_appAlert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self.window.rootViewController presentViewController:_appAlert animated:NO completion:nil];
    [self performSelector:@selector(fourth) withObject:nil afterDelay:0.8];
}

- (void)fourth {
    BOOL shown = _appAlert.presentingViewController != nil;
    NSLog(@"[harness] check 3 the app's own alert: presented %d -- %@", shown, shown ? @"ok" : @"WRONG");
    _checks += 1;
    if (!shown) _failures += 1;
    NSLog(@"[harness] lcprompt checks: %lu of %lu right -- %@", (unsigned long)(_checks - _failures), (unsigned long)_checks,
          _failures ? @"FAIL" : @"PASS");
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
