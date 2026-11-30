// The restart after an update (App/About/Relaunch.m). Outside LiveContainer there is nothing that can open the app
// again, so it must answer NO and do nothing. Then a stand-in for LiveContainer's LCSharedUtils is put in the
// runtime, as LiveContainer's own process has it, and the link it is handed is read the way LiveContainer reads it
// (LCSharedUtils.m, launchToGuestAppWithURL:): host livecontainer-launch, bundle-name this app's folder,
// container-folder-name this app's data folder. That start skips the signing LiveContainer's list does, so the new
// libraries are signed first with its signer (a stand-in ZSigner here): 3 copies of the files that exist are signed,
// with its certificate and password and the host's bundle identifier, and put in place of them, none left over; 4 with no certificate it answers no,
// and the way back is LiveContainer's list (bundle-name ui). The log ends with "relaunch checks: n of 4 right -- PASS".
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Relaunch.h"

static NSURL *sg_handed;

static BOOL standInLaunch(id self, SEL _cmd, NSURL *url) {
    sg_handed = url;
    return YES;
}

static NSArray *sg_signed;
static NSString *sg_signedID, *sg_signedPass;
static NSData *sg_signedCert;

static id standInSign(id self, SEL _cmd, NSArray *paths, NSString *bundleID, NSData *cert, NSString *pass,
                      void (^done)(BOOL, NSError *)) {
    sg_signed = paths;
    sg_signedID = bundleID;
    sg_signedCert = cert;
    sg_signedPass = pass;
    // As ZSign does: the signature written into the file it is handed.
    for (NSString *path in paths) [@"signed" writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:nil];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{ done(YES, nil); });
    return nil;
}

static id standInPassword(id self, SEL _cmd) { return @"secret"; }
static id standInGroup(id self, SEL _cmd) { return @"group.harness.livecontainer"; }

static NSString *query(NSURL *url, NSString *name) {
    for (NSURLQueryItem *item in [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].queryItems)
        if ([item.name isEqualToString:name]) return item.value;
    return nil;
}

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation HarnessDelegate {
    NSUInteger _checks, _failures;
    BOOL _answered, _signedOK, _signedOnMain;
    NSString *_signedWhy, *_tweak, *_fixes;
}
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
    _checks = checks;
    _failures = failures;

    // 3: the new libraries signed with LiveContainer's signer and certificate.
    Class signer = objc_allocateClassPair(NSObject.class, "ZSigner", 0);
    class_addMethod(object_getClass(signer), NSSelectorFromString(@"signMachOPathArr:bundleId:cert:pass:completionHandler:"),
                    (IMP)standInSign, "@@:@@@@@");
    objc_registerClassPair(signer);
    class_addMethod(object_getClass(utils), NSSelectorFromString(@"certificatePassword"), (IMP)standInPassword, "@@:");
    class_addMethod(object_getClass(utils), NSSelectorFromString(@"appGroupID"), (IMP)standInGroup, "@@:");
    NSUserDefaults *group = [[NSUserDefaults alloc] initWithSuiteName:@"group.harness.livecontainer"];
    [group setObject:[@"certificate" dataUsingEncoding:NSUTF8StringEncoding] forKey:@"LCCertificateData"];
    NSString *dir = NSTemporaryDirectory();
    _tweak = [dir stringByAppendingPathComponent:@"TaurusX.dylib"];
    _fixes = [dir stringByAppendingPathComponent:@"TaurusFixes.dylib"];
    [@"x" writeToFile:_tweak atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [@"x" writeToFile:_fixes atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSString *missing = [dir stringByAppendingPathComponent:@"Gone.dylib"];
    [NSFileManager.defaultManager removeItemAtPath:missing error:nil];
    SGSignForLiveContainer(@[_tweak, _fixes, missing], ^(BOOL ok, NSString *why) {
        self->_signedOK = ok;
        self->_signedWhy = why;
        self->_signedOnMain = NSThread.isMainThread;
        self->_answered = YES;
    });
    [self performSelector:@selector(afterSigning) withObject:nil afterDelay:1.0];
    return YES;
}

- (void)afterSigning {
    NSUInteger checks = _checks, failures = _failures;
    NSMutableArray<NSString *> *wrong = [NSMutableArray array];
    if (!_answered) [wrong addObject:@"no answer"];
    if (!_signedOK) [wrong addObject:[NSString stringWithFormat:@"not signed: %@", _signedWhy]];
    if (_answered && !_signedOnMain) [wrong addObject:@"answered off the main thread"];
    NSArray *copies = @[[_tweak stringByAppendingString:@".signing"], [_fixes stringByAppendingString:@".signing"]];
    if (![sg_signed isEqualToArray:copies]) [wrong addObject:[NSString stringWithFormat:@"signed %@, want copies", sg_signed]];
    for (NSString *path in @[_tweak, _fixes]) {
        NSString *now = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
        if (![now isEqualToString:@"signed"]) [wrong addObject:[NSString stringWithFormat:@"%@ not replaced by its signed copy", path.lastPathComponent]];
    }
    for (NSString *copy in copies)
        if ([NSFileManager.defaultManager fileExistsAtPath:copy]) [wrong addObject:[NSString stringWithFormat:@"%@ left over", copy.lastPathComponent]];
    if (![sg_signedID isEqualToString:NSBundle.mainBundle.bundleIdentifier]) [wrong addObject:[NSString stringWithFormat:@"bundle id %@", sg_signedID]];
    if (![sg_signedPass isEqualToString:@"secret"] || sg_signedCert.length != 11) [wrong addObject:@"certificate or password not LiveContainer's"];
    checks++;
    if (wrong.count) failures++;
    NSLog(@"[harness] check 3 signed before the restart: %lu files, bundle %@ -- %@", (unsigned long)sg_signed.count, sg_signedID,
          wrong.count ? [wrong componentsJoinedByString:@"; "] : @"ok");
    _checks = checks;
    _failures = failures;

    // 4: no certificate: not signed, and the way back is LiveContainer's list.
    [[[NSUserDefaults alloc] initWithSuiteName:@"group.harness.livecontainer"] removeObjectForKey:@"LCCertificateData"];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:@"LCCertificateData"];
    sg_signed = nil;
    _answered = NO;
    SGSignForLiveContainer(@[_tweak], ^(BOOL ok, NSString *why) {
        self->_signedOK = ok;
        self->_signedWhy = why;
        self->_answered = YES;
    });
    [self performSelector:@selector(withoutCertificate) withObject:nil afterDelay:0.5];
}

- (void)withoutCertificate {
    NSUInteger checks = _checks, failures = _failures;
    sg_handed = nil;
    BOOL listed = SGRelaunchToList();
    NSMutableArray<NSString *> *wrong = [NSMutableArray array];
    if (!_answered) [wrong addObject:@"no answer"];
    if (_signedOK) [wrong addObject:@"said signed"];
    if (sg_signed) [wrong addObject:@"signer called without a certificate"];
    if ([NSFileManager.defaultManager fileExistsAtPath:[_tweak stringByAppendingString:@".signing"]]) [wrong addObject:@"copy left over"];
    if (!listed || ![query(sg_handed, @"bundle-name") isEqualToString:@"ui"]) [wrong addObject:[NSString stringWithFormat:@"list link %@", sg_handed]];
    checks++;
    if (wrong.count) failures++;
    NSLog(@"[harness] check 4 no certificate: %@, back to %@ -- %@", _signedWhy, sg_handed.absoluteString,
          wrong.count ? [wrong componentsJoinedByString:@"; "] : @"ok");
    NSLog(@"[harness] relaunch checks: %lu of %lu right -- %@", (unsigned long)(checks - failures), (unsigned long)checks, failures ? @"FAIL" : @"PASS");
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
