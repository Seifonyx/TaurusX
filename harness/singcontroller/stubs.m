// What Vesper's Sing controller calls beyond Taurus's controller test: the log, the switches, the head motion that
// Sing's spatial voice follows (none here), and the model's change key.
#import <Foundation/Foundation.h>
#import <CoreMotion/CoreMotion.h>

void SGLogMessage(NSString *message) { printf("[harness] tweak: %s\n", message.UTF8String); }
BOOL SGFlag(NSString *key, BOOL fallback) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:key];
    return value ? [value boolValue] : fallback;
}
BOOL SGHeadGesturesAvailable(void) { return NO; }
void SGHeadMotionAskPermission(void) {}
void SGHeadMotionListen(NSString *name, void (^handler)(CMDeviceMotion *motion)) {}
NSString *const SGSingModelDidChangeChoiceKey = @"choiceChanged";
