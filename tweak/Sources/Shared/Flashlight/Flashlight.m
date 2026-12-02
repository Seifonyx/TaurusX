#import "Shared/Flashlight/Flashlight.h"
#import "Core/SGPrefs.h"
#import "Core/SGLog.h"
#import <AVFoundation/AVFoundation.h>
#include <math.h>

NSNotificationName const SGFlashlightStatusDidChangeNotification = @"spotifyglass.flashlight.statusChanged";

static dispatch_queue_t sg_torchQueue;
static dispatch_source_t sg_pulseTimer;
static BOOL sg_playing;
static BOOL sg_torchLit;
static NSString *sg_status = @"Off";
static NSString *sg_lastReportedStatus;

static dispatch_queue_t torchQueue(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sg_torchQueue = dispatch_queue_create("spotifyglass.flashlight.queue", DISPATCH_QUEUE_SERIAL);
    });
    return sg_torchQueue;
}

BOOL SGFlashlightEnabled(void) {
    return SGFlag(SGKeyFlashlight, NO);
}

NSInteger SGFlashlightMode(void) {
    NSInteger mode = SGInt(SGKeyFlashlightMode, 0);
    return (mode >= 0 && mode <= 2) ? mode : 0;
}

double SGFlashlightIntensity(void) {
    NSInteger raw = SGInt(SGKeyFlashlightIntensity, 60);
    if (raw < 10) raw = 10;
    if (raw > 100) raw = 100;
    return raw / 100.0;
}

NSInteger SGFlashlightRateBPM(void) {
    NSInteger bpm = SGInt(SGKeyFlashlightRate, 120);
    if (bpm < 60) bpm = 60;
    if (bpm > 180) bpm = 180;
    return bpm;
}

BOOL SGFlashlightKeepInBackground(void) {
    return SGFlag(SGKeyFlashlightKeepInBackground, NO);
}

static void updateStatusOnMain(NSString *status) {
    if ([sg_lastReportedStatus isEqualToString:status]) return;
    sg_lastReportedStatus = [status copy];
    SGLog(@"flashlight: %@", status);
    dispatch_async(dispatch_get_main_queue(), ^{
        sg_status = [status copy];
        [NSNotificationCenter.defaultCenter postNotificationName:SGFlashlightStatusDidChangeNotification object:nil];
    });
}

static void setTorchStateOnQueue(BOOL on, float level) {
    AVCaptureDevice *device = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    if (!device || !device.hasTorch || !device.isTorchAvailable) {
        sg_torchLit = NO;
        updateStatusOnMain(@"Torch unavailable on this device");
        return;
    }
    NSError *error = nil;
    if (![device lockForConfiguration:&error]) {
        SGLog(@"flashlight: lock failed: %@", error.localizedDescription);
        return;
    }
    @try {
        if (!on) {
            [device setTorchMode:AVCaptureTorchModeOff];
            sg_torchLit = NO;
        } else {
            float maxLevel = AVCaptureMaxAvailableTorchLevel;
            float clamped = fmaxf(0.05f, fminf(level, maxLevel > 0 ? maxLevel : 1.0f));
            [device setTorchModeOnWithLevel:clamped error:&error];
            if (error) {
                SGLog(@"flashlight: torch level failed: %@", error.localizedDescription);
                [device setTorchMode:AVCaptureTorchModeOff];
                sg_torchLit = NO;
            } else {
                sg_torchLit = YES;
            }
        }
    } @finally {
        [device unlockForConfiguration];
    }
}

static void stopTimerOnQueue(void) {
    if (sg_pulseTimer) {
        dispatch_source_cancel(sg_pulseTimer);
        sg_pulseTimer = nil;
    }
    setTorchStateOnQueue(NO, 0.0f);
}

static void triggerSinglePulseOnQueue(double energyScale) {
    if (!SGFlashlightEnabled() || !sg_playing) {
        stopTimerOnQueue();
        return;
    }
    double baseIntensity = SGFlashlightIntensity();
    double scale = (isfinite(energyScale) && energyScale > 0) ? fmin(1.25, fmax(0.25, energyScale)) : 1.0;
    float level = (float)fmin(1.0, baseIntensity * scale);
    NSInteger mode = SGFlashlightMode();

    setTorchStateOnQueue(YES, level);
    if (mode == 2) {
        return;
    }

    NSTimeInterval offDelay = (mode == 1) ? 0.045 : 0.09;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(offDelay * NSEC_PER_SEC)), torchQueue(), ^{
        if (!SGFlashlightEnabled() || !sg_playing || SGFlashlightMode() == 2) return;
        setTorchStateOnQueue(NO, 0.0f);
    });
}

static void restartTimerOnQueue(void) {
    stopTimerOnQueue();
    if (!SGFlashlightEnabled()) {
        updateStatusOnMain(@"Off");
        return;
    }
    if (!sg_playing) {
        updateStatusOnMain(@"Ready · waiting for playback");
        return;
    }
    NSInteger mode = SGFlashlightMode();
    if (mode == 2) {
        setTorchStateOnQueue(YES, (float)SGFlashlightIntensity());
        updateStatusOnMain(@"Active · soft glow");
        return;
    }
    double bpm = (double)SGFlashlightRateBPM();
    uint64_t intervalNs = (uint64_t)((60.0 / bpm) * (double)NSEC_PER_SEC);
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, torchQueue());
    if (!timer) return;
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 0), intervalNs, intervalNs / 10);
    dispatch_source_set_event_handler(timer, ^{
        triggerSinglePulseOnQueue(1.0);
    });
    sg_pulseTimer = timer;
    dispatch_resume(timer);
    updateStatusOnMain([NSString stringWithFormat:@"Active · %ld BPM", (long)SGFlashlightRateBPM()]);
}

void SGFlashlightSettingsChanged(void) {
    dispatch_async(torchQueue(), ^{
        restartTimerOnQueue();
    });
}

void SGFlashlightPlaybackStateChanged(BOOL isPlaying) {
    dispatch_async(torchQueue(), ^{
        sg_playing = isPlaying;
        restartTimerOnQueue();
    });
}

void SGFlashlightPulseBeat(double energy) {
    dispatch_async(torchQueue(), ^{
        if (!SGFlashlightEnabled() || !sg_playing) return;
        triggerSinglePulseOnQueue(energy);
    });
}

void SGFlashlightStop(void) {
    dispatch_async(torchQueue(), ^{
        sg_playing = NO;
        stopTimerOnQueue();
        updateStatusOnMain(SGFlashlightEnabled() ? @"Stopped" : @"Off");
    });
}

NSString *SGFlashlightStatus(void) {
    return sg_status;
}