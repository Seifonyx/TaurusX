// The restart after an update (App/About/Relaunch.m). Outside LiveContainer there is nothing that can open the app
// again, so it must answer NO and do nothing. Then a stand-in for LiveContainer's LCSharedUtils is put in the
// runtime, as LiveContainer's own process has it, and the link it is handed is read the way LiveContainer reads it
// (LCSharedUtils.m, launchToGuestAppWithURL:): host livecontainer-launch, bundle-name this app's folder,
// container-folder-name this app's data folder. The log ends with "relaunch checks: n of 2 right -- PASS".
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Relaunch.h"

static NSURL *sg_handed;

static BOOL standInLaunch(id self, SEL _cmd, NSURL *url) {
    sg_handed = url;
    return YES;
}

static NSString *query(NSURL *url, NSString *name) {
    for (NSURLQueryItem *item in [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].queryItems)
        if ([item.name isEqualToString:name]) return item.value;
    return nil;
}

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation HarnessDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    NSUInteger checks = 0, failures = 0;

    // 1: no LiveContainer.
    BOOL can = SGCanRelaunch(), did = SGRelaunch();
    checks++;
    if (can || did) failures++;
    NSLog(@"[harness] check 1 outside LiveContainer: can %d, relaunched %d -- %@", can, did, can || did ? @"WRONG" : @"ok");

    // 2: LiveContainer's LCSharedUtils in the process.
    Class utils = objc_allocateClassPair(NSObject.class, "LCSharedUtils", 0);
    class_addMethod(object_getClass(utils), @selector(launchToGuestAppWithURL:), (IMP)standInLaunch, "c@:@");
    objc_registerClassPair(utils);
    can = SGCanRelaunch();
    did = SGRelaunch();
    NSString *bundle = NSBundle.mainBundle.bundlePath.lastPathComponent, *container = @(getenv("HOME")).lastPathComponent;
    NSMutableArray<NSString *> *wrong = [NSMutableArray array];
    if (!can) [wrong addObject:@"cannot relaunch"];
    if (!did) [wrong addObject:@"did not hand LiveContainer the link"];
    if (![sg_handed.host isEqualToString:@"livecontainer-launch"]) [wrong addObject:[NSString stringWithFormat:@"host %@", sg_handed.host]];
    if (![query(sg_handed, @"bundle-name") isEqualToString:bundle]) [wrong addObject:[NSString stringWithFormat:@"bundle-name %@, want %@", query(sg_handed, @"bundle-name"), bundle]];
    if (![query(sg_handed, @"container-folder-name") isEqualToString:container]) [wrong addObject:[NSString stringWithFormat:@"container %@, want %@", query(sg_handed, @"container-folder-name"), container]];
    checks++;
    if (wrong.count) failures++;
    NSLog(@"[harness] check 2 in LiveContainer: %@ -- %@", sg_handed.absoluteString, wrong.count ? [wrong componentsJoinedByString:@"; "] : @"ok");
    NSLog(@"[harness] relaunch checks: %lu of %lu right -- %@", (unsigned long)(checks - failures), (unsigned long)checks, failures ? @"FAIL" : @"PASS");
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
