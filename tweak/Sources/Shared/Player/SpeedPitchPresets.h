// One-tap sounds at the top of Speed, pitch and reverb: Slowed + reverb and Nightcore, the two edits people make
// of songs, and Normal to undo either. Each sets speed with pitch following it (a record played slower or faster)
// and the reverb, through the same calls the sliders use, so the sliders show what a preset did and can move on
// from it.
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, SGSoundPreset) {
    SGSoundPresetNone = -1, // the sliders are somewhere no preset puts them
    SGSoundPresetNormal = 0,
    SGSoundPresetSlowed,
    SGSoundPresetNightcore,
};

typedef struct {
    float speed;   // with pitch following it
    float reverb;  // percent
} SGSoundPresetValues;

SGSoundPresetValues SGSoundPresetValuesFor(SGSoundPreset preset);
NSString *SGSoundPresetName(SGSoundPreset preset);
// Sets speed, pitch following and reverb; NO where speed cannot apply here (the sliders are greyed out too).
BOOL SGApplySoundPreset(SGSoundPreset preset);
// The preset the sound is at now, or None.
SGSoundPreset SGCurrentSoundPreset(void);
