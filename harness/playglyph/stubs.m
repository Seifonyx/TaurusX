// What Redesigned/Player/PlayerControls.x calls outside itself: the player's state (HarnessPaused, told to the
// observer the file registers) and the Kit's finding and suppressing. The glyph view is the Kit's own (SGRGlyph.m).
#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/Player/PlayerState.h"

BOOL HarnessPaused = YES;
id<SGPlayerStateObserver> HarnessObserver;

@interface HarnessState : NSObject
@property (nonatomic) BOOL isPaused, isPlaying, isLoading;
@property (nonatomic) id options;
@end
@implementation HarnessState
@end

void SGLogMessage(NSString *message) { NSLog(@"[harness] tweak: %@", message); }
void SGLogLong(NSString *tag, NSString *text) { NSLog(@"[harness] tweak: %@ %@", tag, text); }
BOOL SGFlag(NSString *key, BOOL fallback) { return fallback; }
BOOL SGHidden(NSString *key) { return NO; }
BOOL SGRedesignedUI(void) { return YES; }
void SGRequireClasses(NSArray<NSString *> *names) {}
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) { HarnessObserver = observer; }

SPTPlayerState *SGPlayerState(void) {
    HarnessState *state = [HarnessState new];
    state.isPaused = HarnessPaused;
    state.isPlaying = YES;
    return (SPTPlayerState *)state;
}

NSInteger SGKaraokePositionMs(void) { return 0; }
void SGKaraokeSeek(NSInteger ms) {}
void SGPlayFeedback(SGFeedback feedback) {}
UIColor *SGRAccentColor(void) { return nil; }
UIColor *SGRPrimary(void) { return UIColor.whiteColor; }
void SGRMonospacedDigits(UILabel *label) {}
void SGRSuppress(UIView *view) { view.alpha = 0; }
UIStackView *SGRowIn(UIView *host) { return nil; }

void SGForEachView(UIView *view, void (^fn)(UIView *)) {
    if (!view) return;
    fn(view);
    for (UIView *sub in view.subviews) SGForEachView(sub, fn);
}

UIView *SGRFindByIdentifier(UIView *root, NSString *identifier, const void *cacheKey) {
    __block UIView *found = nil;
    SGForEachView(root, ^(UIView *view) {
        if (!found && [view.accessibilityIdentifier isEqualToString:identifier]) found = view;
    });
    return found;
}

BOOL SGRReduceMotion(void) { return NO; }
void SGRAnimate(SGRMotion motion, void (^animations)(void), void (^completion)(BOOL finished)) {
    if (animations) animations();
    if (completion) completion(YES);
}

// The trace (PlayerTrace.m) has its own harness (harness/trace); here the slider keeps whatever look it has.
void SGRTraceStyleSlider(UISlider *slider, BOOL held) {}
void SGRTraceFollowSlider(UISlider *slider) {}
void SGRTraceStart(void) {}
