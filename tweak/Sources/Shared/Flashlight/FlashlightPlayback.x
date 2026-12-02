// Flashlight sync, from the Taurus 2 fork (gitlab.com/useriscoolb/taurus-3), runs while a song plays. The fork never told it
// when that is (nothing called SGFlashlightPlaybackStateChanged), so it never started: the player's state does here, and
// the app going to the background stops it unless "Keep active in background" is on.
#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Flashlight/Flashlight.h"

@interface SGFlashlightPlaybackWatch : NSObject <SGPlayerStateObserver>
@end

static NSInteger sg_lastPlaying = -1;

static BOOL playingNow(SPTPlayerState *state) {
    if (!state.track) return NO;
    if (!SGFlashlightKeepInBackground() && UIApplication.sharedApplication.applicationState == UIApplicationStateBackground) return NO;
    return !state.isPaused;
}

static void tellFlashlight(SPTPlayerState *state) {
    NSInteger playing = playingNow(state) ? 1 : 0;
    if (playing == sg_lastPlaying) return;
    sg_lastPlaying = playing;
    SGFlashlightPlaybackStateChanged(playing);
}

@implementation SGFlashlightPlaybackWatch
- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (!SGFlashlightEnabled() && sg_lastPlaying <= 0) return;
    tellFlashlight(state);
}
@end

static SGFlashlightPlaybackWatch *sg_flashlightWatch;

%ctor {
    sg_flashlightWatch = [SGFlashlightPlaybackWatch new];
    SGAddPlayerStateObserver(sg_flashlightWatch);
    for (NSNotificationName name in @[UIApplicationDidEnterBackgroundNotification, UIApplicationWillEnterForegroundNotification]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{ tellFlashlight(SGPlayerState()); });
        }];
    }
    // The switch turned on with a song already playing.
    [NSNotificationCenter.defaultCenter addObserverForName:SGFlashlightStatusDidChangeNotification object:nil queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *note) {
        if (SGFlashlightEnabled() && sg_lastPlaying != 1) {
            sg_lastPlaying = -1;
            tellFlashlight(SGPlayerState());
        }
    }];
}
