// What the files under test call outside themselves: the log, the switches, the accent, the Kit's finding and image
// watching, Home's probes, the player's state and the spectrum. The player's state and the spectrum's readings are
// the harness's to set (HarnessPosition, HarnessLevel).
#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Home/Home.h"
#import "Shared/Player/PlayerState.h"
#import "SGRSpectrum.h"
#import "Shared/Lyrics/Lyrics.h"

double HarnessPosition = 0, HarnessDuration = 200;
float HarnessLevel = -30;
BOOL HarnessPlaying = YES;
static uint64_t sg_generation;

void SGLogMessage(NSString *message) { NSLog(@"[harness] tweak: %@", message); }
BOOL SGFlag(NSString *key, BOOL fallback) { return fallback; }
UIColor *SGRAccentColor(void) { return [UIColor colorWithRed:0x4F / 255.0 green:0x72 / 255.0 blue:0xDB / 255.0 alpha:1]; }
BOOL SGRHomeGlassStyle(void) { return YES; }
CFTimeInterval SGRHomeProbeBegin(void) { return 0; }
void SGRHomeProbeEnd(SGRHomeProbe probe, CFTimeInterval began) {}
BOOL SGRObserveImage(UIImageView *view, void (^changed)(UIImageView *view)) { return YES; }

static void each(UIView *view, void (^fn)(UIView *)) {
    if (!view) return;
    fn(view);
    for (UIView *sub in view.subviews) each(sub, fn);
}

UIView *SGRFindByIdentifier(UIView *root, NSString *identifier, const void *cacheKey) {
    __block UIView *found = nil;
    each(root, ^(UIView *view) {
        if (!found && [view.accessibilityIdentifier isEqualToString:identifier]) found = view;
    });
    return found;
}

@interface HarnessTrack : NSObject
@property (nonatomic) id URI;
@end
@implementation HarnessTrack
@end

@interface HarnessState : NSObject
@property (nonatomic) HarnessTrack *track;
@property (nonatomic) BOOL isPaused, isPlaying;
@property (nonatomic) double position, duration;
@end
@implementation HarnessState
@end

NSString *SGURIString(id uri) { return [uri isKindOfClass:NSString.class] ? uri : nil; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {}

SPTPlayerState *SGPlayerState(void) {
    HarnessState *state = [HarnessState new];
    state.track = [HarnessTrack new];
    state.track.URI = @"spotify:track:harness";
    state.isPlaying = HarnessPlaying;
    state.isPaused = !HarnessPlaying;
    state.position = HarnessPosition;
    state.duration = HarnessDuration;
    return (SPTPlayerState *)state;
}

// Every read is a new analysis, all bands at HarnessLevel dB.
uint64_t SGRSpectrumRead(float levels[SGRSpectrumBands]) {
    for (int band = 0; band < SGRSpectrumBands; band++) levels[band] = HarnessLevel;
    return ++sg_generation;
}
void SGRSpectrumSetReading(id owner, BOOL reading) {}

// The tree walk and the plain surface test (Core/SGViewTree.m), as small as the files under test use them.
void SGForEachView(UIView *view, void (^fn)(UIView *)) { each(view, fn); }
BOOL SGIsBaseSurface(CGColorRef color) {
    if (!color) return NO;
    const CGFloat *c = CGColorGetComponents(color);
    size_t n = CGColorGetNumberOfComponents(color);
    if (n < 3 || CGColorGetAlpha(color) < 0.99) return NO;
    return fabs(c[0] - c[1]) < 0.02 && fabs(c[1] - c[2]) < 0.02 && c[0] < 0.2;
}

NSNotificationName const SGRNowPlayingArtworkDidChangeNotification = @"harness.artwork";

// The player's lyrics, as the lyrics card reads them: a song with three timed lines, closed until toggled.
BOOL HarnessLyricsOpen = NO;
NSInteger HarnessPositionMs = 0;
NSArray<SGKaraokeLine *> *HarnessLines;
BOOL SGRPlayerLyricsAvailable(void) { return HarnessLines != nil; }
BOOL SGRPlayerLyricsOpen(void) { return HarnessLyricsOpen; }
void SGRPlayerToggleLyrics(void) { HarnessLyricsOpen = !HarnessLyricsOpen; }
BOOL SGRPlayerIsTransitioning(void) { return NO; }
NSString *SGKaraokePlayingTrack(void) { return HarnessLines ? @"harness" : nil; }
NSArray<SGKaraokeLine *> *SGKaraokeLinesForTrack(NSString *trackID) { return HarnessLines; }
NSInteger SGKaraokePositionMs(void) { return HarnessPositionMs; }
