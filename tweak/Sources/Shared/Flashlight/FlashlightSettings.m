#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Flashlight/Flashlight.h"
#include <math.h>

UIViewController *SGFlashlightSettingsPage(void) {
    SGModRow *enabled = SGOptionRow(@"Flashlight sync", @"Pulse the rear flashlight in sync with music playback", SGKeyFlashlight);
    enabled.changed = ^(BOOL on) { SGFlashlightSettingsChanged(); };

    SGModRow *mode = SGChoiceRow(@"Sync style", nil, SGKeyFlashlightMode,
                                 @[@"Beat pulse", @"Strobe", @"Soft glow"], 0);
    mode.choiceNotes = @[
        @"Short rhythmic pulses timed to the selected rate or beat trigger.",
        @"Quick sharp flashes for high-energy tracks.",
        @"Steady low-to-medium glow while music is playing."
    ];
    mode.waitsOn = SGKeyFlashlight;
    mode.chosen = ^(NSInteger index) { SGFlashlightSettingsChanged(); };

    SGModRow *intensity = SGSliderRow(@"Brightness", @"Maximum flashlight level while syncing",
                                      10, 100, 5,
                                      ^double { return SGFlashlightIntensity() * 100.0; },
                                      ^(double value) {
        SGSetInt(SGKeyFlashlightIntensity, (NSInteger)llround(value));
        SGFlashlightSettingsChanged();
    },
                                      ^NSString *(double value) {
        return [NSString stringWithFormat:@"%.0f%%", value];
    });
    intensity.waitsOn = SGKeyFlashlight;

    SGModRow *rate = SGSliderRow(@"Pulse rate", @"Tempo speed when beat events are not provided",
                                 60, 180, 5,
                                 ^double { return (double)SGFlashlightRateBPM(); },
                                 ^(double value) {
        SGSetInt(SGKeyFlashlightRate, (NSInteger)llround(value));
        SGFlashlightSettingsChanged();
    },
                                 ^NSString *(double value) {
        return [NSString stringWithFormat:@"%.0f BPM", value];
    });
    rate.waitsOn = SGKeyFlashlight;

    SGModRow *backgroundRow = SGSwitchRow(@"Keep active in background", @"Allow flashlight sync while Spotify is backgrounded",
                                          SGKeyFlashlightKeepInBackground);
    backgroundRow.defaultOn = NO;
    backgroundRow.waitsOn = SGKeyFlashlight;
    backgroundRow.changed = ^(BOOL on) { SGFlashlightSettingsChanged(); };

    SGModRow *statusRow = SGStatRow(@"Status", ^NSString *{ return SGFlashlightStatus(); });
    statusRow.refreshOn = SGFlashlightStatusDidChangeNotification;

    SGModRow *stopRow = SGActionRow(@"Turn off flashlight now", @"Immediately switch the torch off", ^{
        SGFlashlightStop();
    });

    return [[SGModPage alloc] initWithTitle:@"Flashlight Sync"
                                      intro:@"Controls the rear flashlight during playback on its own page. Turning off playback or disabling the toggle turns the flashlight off automatically."
                                   sections:@[
        SGSection(nil, @[enabled, mode]),
        SGSection(@"Timing & Level", @[intensity, rate]),
        SGSection(@"Behavior", @[backgroundRow, stopRow]),
        SGSection(@"Status", @[statusRow]),
    ] footer:@"Flashlight use increases battery drain and camera/LED heat during long sessions."];
}