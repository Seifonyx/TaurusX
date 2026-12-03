// What the files under test call outside themselves: the log, the switches, the player's speed and pitch, the
// effects' reverb, the haptics, the lyrics and the player. The speed, pitch and reverb are the harness's own, so a
// preset's effect can be read back (HarnessSpeed, HarnessReverb...).
#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Haptics/Haptics.h"

double HarnessSpeed = 1;
float HarnessPitch = 0;
BOOL HarnessFollows = NO, HarnessSpeedAllowed = YES;
double HarnessReverb = 0;
BOOL HarnessReverbOn = NO;
NSInteger HarnessPositionMs = 0;
NSArray<SGKaraokeLine *> *HarnessLines;

NSMutableArray<NSString *> *HarnessLog;
void SGLogMessage(NSString *message) {
    NSLog(@"[harness] tweak: %@", message);
    if (!HarnessLog) HarnessLog = [NSMutableArray array];
    @synchronized (HarnessLog) { [HarnessLog addObject:message ?: @""]; }
}
NSString *SGLogContents(void) { return @""; }
void SGRequireClasses(NSArray<NSString *> *names) {}
BOOL SGFlag(NSString *key, BOOL fallback) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:key];
    return value ? [value boolValue] : fallback;
}
UIColor *SGGreen(void) { return UIColor.systemGreenColor; }
UIColor *SGRAccentColor(void) { return [UIColor colorWithRed:0x4F / 255.0 green:0x72 / 255.0 blue:0xDB / 255.0 alpha:1]; }
void SGPlayFeedback(SGFeedback feedback) {}

double SGPlayerSpeed(void) { return HarnessSpeed; }
BOOL SGPlayerSpeedAllowed(void) { return HarnessSpeedAllowed; }
void SGSetPlayerSpeed(double speed) { HarnessSpeed = speed; }
float SGPlayerPitch(void) { return HarnessFollows ? 0 : HarnessPitch; }
void SGSetPlayerPitch(float semitones) { if (!HarnessFollows) HarnessPitch = semitones; }
BOOL SGPlayerPitchAvailable(void) { return YES; }
BOOL SGPlayerPitchFollowsSpeed(void) { return HarnessFollows && HarnessSpeedAllowed; }
void SGSetPlayerPitchFollowsSpeed(BOOL follows) { HarnessFollows = follows; if (follows) HarnessPitch = 0; }
BOOL SGPlayerKeepForCurrentSong(void) { return NO; }
void SGSetPlayerKeepForCurrentSong(BOOL keep) {}
BOOL SGPlayerFadeOnPause(void) { return NO; }
void SGSetPlayerFadeOnPause(BOOL on) {}
void SGPlayerSaveSongSpeedPitchIfKept(void) {}

BOOL SGDSPSwitch(NSString *key) { return HarnessReverbOn; }
double SGDSPNumber(NSString *key) { return HarnessReverb; }
void SGDSPSetReverbAmount(double amount) { HarnessReverb = amount; HarnessReverbOn = amount > 0; }

BOOL SGRPlayerLyricsAvailable(void) { return HarnessLines != nil; }
BOOL SGRPlayerLyricsOpen(void) { return NO; }
void SGRPlayerToggleLyrics(void) {}
BOOL SGRPlayerIsTransitioning(void) { return NO; }
NSString *SGKaraokePlayingTrack(void) { return HarnessLines ? @"harness" : nil; }
NSArray<SGKaraokeLine *> *SGKaraokeLinesForTrack(NSString *trackID) { return HarnessLines; }
NSInteger SGKaraokePositionMs(void) { return HarnessPositionMs; }

NSNotificationName const SGRLyricsLookDidChangeNotification = @"harness.lyricsLook";

// Spotify's context menu, so SpeedPitchMenu.x's hook has its class to go into.
@interface _TtC24ContextMenu_InternalImpl25ContextMenuViewController : UIViewController
@end
@implementation _TtC24ContextMenu_InternalImpl25ContextMenuViewController
@end
