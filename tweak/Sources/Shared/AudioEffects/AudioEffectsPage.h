#import <UIKit/UIKit.h>
#import "AudioEffects.h"

UIViewController *SGDSPSettingsPage(void);
// What the Mod Settings row reads out: Off, On, or how many effects are on.
NSString *SGDSPSummary(void);

// The pages the effects' rows push (AudioEffectsLibraryPage.m & AudioEffectsPresetsPage.m).
UIViewController *SGDSPLibraryPage(SGDSPFileKind kind);
UIViewController *SGDSPGraphicEqPage(void);
UIViewController *SGDSPPresetsPage(void);
UIViewController *SGDSPHeadphonesPage(void);

// Summaries for file and headphone rows.
NSString *SGDSPChosenFile(SGDSPFileKind kind);
NSString *SGDSPHeadphoneSummary(void);