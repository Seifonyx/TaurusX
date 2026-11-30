// What LockScreenStar.x calls outside itself: settings, the star's views (canvas and lyrics, kept in a default so
// switching posts NSUserDefaultsDidChangeNotification as the real one does), the player observer and the log.
#import <UIKit/UIKit.h>
#import "Core/SGFlagForce.h"
#import "Shared/Player/PlayerState.h"

NSUInteger HarnessTargetsSet;
id<SGPlayerStateObserver> HarnessObserver;

BOOL SGHidden(NSString *key) { return [NSUserDefaults.standardUserDefaults boolForKey:key]; }
void SGRegisterFlagForcer(BOOL beatsOverride, SGFlagForcer atLaunch, SGFlagForcer locked) {}
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) { HarnessObserver = observer; }

void SGLogMessage(NSString *message) {
    if ([message containsString:@"target set"]) HarnessTargetsSet++;
    NSLog(@"[harness] tweak: %@", message);
}

NSArray<NSString *> *SGLockScreenAvailableStarViews(void) { return @[@"canvas", @"lyrics"]; }
NSString *SGLockScreenCurrentStarView(void) {
    return [NSUserDefaults.standardUserDefaults stringForKey:@"harness.view"] ?: @"canvas";
}
void SGLockScreenStarEnsureView(void) {}
void SGLockScreenStarAdvanceView(void) {
    NSString *next = [SGLockScreenCurrentStarView() isEqualToString:@"lyrics"] ? @"canvas" : @"lyrics";
    [NSUserDefaults.standardUserDefaults setObject:next forKey:@"harness.view"];
}
