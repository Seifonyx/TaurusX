// The screen written out when asked from outside (Diagnostics/DumpRequest.m), as it is asked over USB: a file named
// dump-request put in Documents/spoti.pw. Checks:
//   1 with no request, nothing is written
//   2 a request is answered within a few seconds by its own timer: screen-dump.txt holds the label and the screen, and
//     the request is gone
// The log ends with "dumprequest checks: n of 2 right -- PASS".
#import <UIKit/UIKit.h>
#import "Diagnostics.h"

void SGLogMessage(NSString *message) { NSLog(@"[harness] tweak: %@", message); }
NSString *SGScreenTree(void) { return @"== window UIWindow level 0\nUIWindow {{0, 0}, {390, 844}}\n"; }

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

static NSUInteger checks, failures;

@implementation HarnessDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    [self performSelector:@selector(first) withObject:nil afterDelay:2.5];
    return YES;
}

- (NSString *)dumpPath {
    return [SGDumpRequestFolder() stringByAppendingPathComponent:@"screen-dump.txt"];
}

- (void)first {
    BOOL nothing = ![NSFileManager.defaultManager fileExistsAtPath:self.dumpPath];
    checks++;
    if (!nothing) failures++;
    NSLog(@"[harness] check 1 no request: dump written %d -- %@", !nothing, nothing ? @"ok" : @"WRONG");
    [@"player, play tapped" writeToFile:[SGDumpRequestFolder() stringByAppendingPathComponent:@"dump-request"] atomically:YES
                                encoding:NSUTF8StringEncoding error:nil];
    [self performSelector:@selector(second) withObject:nil afterDelay:4.5];
}

- (void)second {
    NSString *dump = [NSString stringWithContentsOfFile:self.dumpPath encoding:NSUTF8StringEncoding error:nil];
    BOOL answered = [dump containsString:@"== asked: player, play tapped"] && [dump containsString:@"UIWindow {{0, 0}, {390, 844}}"];
    BOOL gone = ![NSFileManager.defaultManager fileExistsAtPath:[SGDumpRequestFolder() stringByAppendingPathComponent:@"dump-request"]];
    checks++;
    if (!answered || !gone) failures++;
    NSLog(@"[harness] check 2 asked: answered %d, request taken away %d -- %@", answered, gone, answered && gone ? @"ok" : @"WRONG");
    NSLog(@"[harness] dumprequest checks: %lu of %lu right -- %@", (unsigned long)(checks - failures), (unsigned long)checks,
          failures ? @"FAIL" : @"PASS");
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
