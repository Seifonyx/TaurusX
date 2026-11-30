// The lock screen's favorite star cycles the configured artwork views.
//
// Spotify sets the lock screen's commands up again on a song change: it takes every target off the like command,
// disables it and sets whether it is "active" (filled). The star was then dead until the next player event put
// TaurusX's target back, so the first tap after a skip did nothing and the star showed off with the lyrics on.
// Now each of those writes is answered as it happens: a removed target is put straight back, and the command stays
// enabled and filled exactly while the lyrics view is on.
#import <MediaPlayer/MediaPlayer.h>
#import "Core/SGCore.h"
#import "AnimatedArtwork.h"
#import "Shared/Player/PlayerState.h"

static NSString *const kLikeDislikeFlag = @"ios-feature-lockscreen.like_dislike_enabled";
static MPFeedbackCommand *sg_like;
static id sg_target;
static BOOL sg_arming;

static NSString *currentStarView(void) {
    return SGLockScreenCurrentStarView();
}

static BOOL starOn(void) {
    return SGHidden(SGKeyLockScreenStar) && SGLockScreenAvailableStarViews().count > 1;
}

static BOOL lyricsActive(void) {
    return starOn() && [currentStarView() isEqualToString:@"lyrics"];
}

static MPRemoteCommandHandlerStatus tapped(void) {
    if (!starOn()) return MPRemoteCommandHandlerStatusCommandFailed;
    dispatch_async(dispatch_get_main_queue(), ^{
        SGLockScreenStarAdvanceView();
    });
    return MPRemoteCommandHandlerStatusSuccess;
}

static MPFeedbackCommand *likeCommand(void) {
    return MPRemoteCommandCenter.sharedCommandCenter.likeCommand;
}

// Idempotent: every call leaves the command as the settings say, whatever Spotify did to it in between.
static void arm(void) {
    SGLockScreenStarEnsureView();
    BOOL on = starOn(), active = on && [currentStarView() isEqualToString:@"lyrics"];
    MPFeedbackCommand *like = likeCommand();
    sg_arming = YES;
    if (!on) {
        if (sg_like) {
            [like removeTarget:sg_target];
            sg_target = nil;
            sg_like = nil;
            like.enabled = NO;
            like.active = NO;
            SGLog(@"lock star: off");
        }
        sg_arming = NO;
        return;
    }
    if (!sg_like || !sg_target) {
        [like removeTarget:nil];
        sg_target = [like addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) { return tapped(); }];
        like.localizedTitle = @"Cycle lock-screen artwork";
        sg_like = like;
        SGLog(@"lock star: target set");
    }
    if (!like.enabled) like.enabled = YES;
    if (like.active != active) like.active = active;
    sg_arming = NO;
}

static void armSoon(void) {
    if (NSThread.isMainThread) arm();
    else dispatch_async(dispatch_get_main_queue(), ^{ arm(); });
}

%hook MPRemoteCommand
- (void)setEnabled:(BOOL)enabled {
    if (!enabled && !sg_arming && sg_like && self == sg_like && starOn()) enabled = YES;
    %orig(enabled);
}

- (void)removeTarget:(id)target {
    BOOL ours = !sg_arming && sg_like && self == sg_like && (!target || target == sg_target);
    %orig;
    if (!ours) return;
    // Spotify cleared the command: ours goes back on at once, so the next tap is heard.
    sg_target = nil;
    if (starOn()) armSoon();
    else sg_like = nil;
}
%end

%hook MPFeedbackCommand
- (void)setActive:(BOOL)active {
    if (!sg_arming && sg_like && self == sg_like && starOn()) active = lyricsActive();
    %orig(active);
}
%end

@interface SGLockScreenStar : NSObject <SGPlayerStateObserver>
@end

@implementation SGLockScreenStar
- (void)playerStateDidChange:(SPTPlayerState *)state {
    arm();
}
@end

%ctor {
    if (@available(iOS 26.0, *)) {
        BOOL atLaunch = starOn();
        SGRegisterFlagForcer(YES, ^id(NSString *key) {
            return atLaunch && [key isEqualToString:kLikeDislikeFlag] ? @NO : nil;
        }, ^id(NSString *key) {
            return starOn() && [key isEqualToString:kLikeDislikeFlag] ? @NO : nil;
        });
        %init;
        static SGLockScreenStar *observer;
        observer = [SGLockScreenStar new];
        SGAddPlayerStateObserver(observer);
        [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil
                                                    usingBlock:^(NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{ arm(); });
        }];
        // Locking the phone is when the star is about to be used.
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil
                                                         queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            arm();
        }];
        SGLog(@"lock star: %@", atLaunch ? @"on" : @"off");
    }
}
