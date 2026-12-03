#import "SpeedPitchPresets.h"
#import "Core/SGLog.h"
#import "Shared/AudioEffects/AudioEffects.h"
#import "SpeedPitch.h"

// Slowed + reverb: 0.85x, which with pitch following is 2.8 semitones down, under a wide reverb. Nightcore: 1.25x,
// 3.9 up, dry. Both are where the edits people upload usually sit.
SGSoundPresetValues SGSoundPresetValuesFor(SGSoundPreset preset) {
    switch (preset) {
        case SGSoundPresetSlowed: return (SGSoundPresetValues){0.85f, 45};
        case SGSoundPresetNightcore: return (SGSoundPresetValues){1.25f, 0};
        default: return (SGSoundPresetValues){1, 0};
    }
}

NSString *SGSoundPresetName(SGSoundPreset preset) {
    switch (preset) {
        case SGSoundPresetNormal: return @"Normal";
        case SGSoundPresetSlowed: return @"Slowed + reverb";
        case SGSoundPresetNightcore: return @"Nightcore";
        default: return nil;
    }
}

BOOL SGApplySoundPreset(SGSoundPreset preset) {
    if (preset == SGSoundPresetNone || !SGPlayerSpeedAllowed()) return NO;
    SGSoundPresetValues values = SGSoundPresetValuesFor(preset);
    // Normal leaves the switch as it was; the two edits are a record's speed, so pitch follows.
    if (preset != SGSoundPresetNormal) SGSetPlayerPitchFollowsSpeed(YES);
    else if (!SGPlayerPitchFollowsSpeed()) SGSetPlayerPitch(0);
    SGSetPlayerSpeed(values.speed);
    SGDSPSetReverbAmount(values.reverb);
    SGPlayerSaveSongSpeedPitchIfKept();
    SGLog(@"speed and pitch: %@ (%.2fx, reverb %.0f%%)", SGSoundPresetName(preset), values.speed, values.reverb);
    return YES;
}

static BOOL near(float a, float b, float within) {
    return fabsf(a - b) <= within;
}

SGSoundPreset SGCurrentSoundPreset(void) {
    float speed = (float)SGPlayerSpeed();
    float reverb = SGDSPSwitch(SGKeyDSPReverb) ? (float)SGDSPNumber(SGKeyDSPReverbAmount) : 0;
    BOOL follows = SGPlayerPitchFollowsSpeed();
    for (SGSoundPreset preset = SGSoundPresetNormal; preset <= SGSoundPresetNightcore; preset++) {
        SGSoundPresetValues values = SGSoundPresetValuesFor(preset);
        if (!near(speed, values.speed, 0.01f) || !near(reverb, values.reverb, 0.5f)) continue;
        if (preset == SGSoundPresetNormal ? (!follows && SGPlayerPitch() != 0) : !follows) continue;
        return preset;
    }
    return SGSoundPresetNone;
}
