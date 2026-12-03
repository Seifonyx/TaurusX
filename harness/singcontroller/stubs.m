// What Vesper's Sing controller calls beyond Taurus's controller test: the log, the switches, the head motion that
// Sing's spatial voice follows (none here), and the model's change key.
#import <Foundation/Foundation.h>
#import <CoreMotion/CoreMotion.h>

void SGLogMessage(NSString *message) { printf("[harness] tweak: %s\n", message.UTF8String); }
BOOL SGFlag(NSString *key, BOOL fallback) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:key];
    return value ? [value boolValue] : fallback;
}
void SGSetEnabled(NSString *key, BOOL on) { [NSUserDefaults.standardUserDefaults setBool:on forKey:key]; }
BOOL SGHeadGesturesAvailable(void) { return NO; }
void SGHeadMotionAskPermission(void) {}
void SGHeadMotionListen(NSString *name, void (^handler)(CMDeviceMotion *motion)) {}
NSString *const SGSingModelDidChangeChoiceKey = @"choiceChanged";

// The source as Vesper's Sing reads it: the test's own original samples, all sounding.
#import "Shared/Audio/SGAudioPipeline.h"
OSStatus SGAudioPipelinePullOriginalAvailable(UInt32 frames, AudioBufferList *data, const AudioTimeStamp *time, UInt32 *sounding) {
    OSStatus status = SGAudioPipelinePullOriginal(frames, data, time);
    if (sounding) *sounding = frames;
    return status;
}

// Sing's timeline has a reverb for the voice; none here (Taurus's own stub).
#include "../sing/reverb_stub.c"
