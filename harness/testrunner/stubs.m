// What Diagnostics/TestRunner.m calls outside itself: the bar's, the player's and the background's reports, the player,
// and the log.
#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Shared/Player/PlayerState.h"

NSString *const SGKeyUpdateTestBuilds = @"spotifyglass.update.testBuilds";
NSUInteger HarnessFrames;

void SGLogMessage(NSString *message) { NSLog(@"[harness] tweak: %@", message); }
NSString *SGScreenTree(void) { return @"UIWindow {{0, 0}, {390, 844}}"; }
NSString *SGRNowPlayingBarNow(void) { return HarnessFrames++ < 3 ? @"\"Deep End\"@0,0 | placeholder" : @"\"Death Metal\"@0,0 | mod cover"; }
NSString *SGRPlayerCoversNow(void) { return @"-"; }
UIImage *SGRNowPlayingArtwork(NSString **trackURI, NSString **identity) {
    if (identity) *identity = @"none:spotify:local:::Deep+End:19";
    return nil;
}
id<SPTPlayer> SGPlaybackPlayer(void) { return nil; }
SPTPlayerState *SGPlayerState(void) { return nil; }

void SGForEachView(UIView *view, void (^fn)(UIView *)) {
    if (!view) return;
    fn(view);
    for (UIView *sub in view.subviews) SGForEachView(sub, fn);
}

NSString *SGRNowPlayingPillNow(void) { return @""; }
void SGRNowPlayingOpenPlayer(void) {}
BOOL SGIsMarkedCover(UIImage *image) { return NO; }
NSString *SGLogContents(void) { return @""; }
UIViewController *SGTopController(void) { return nil; }
UIVisualEffect *SGGlassEffect(void) { return [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterialDark]; }
void SGShapeGlass(UIView *glass, CGFloat radius, BOOL capsule) { glass.layer.cornerRadius = radius; glass.clipsToBounds = YES; }
UIColor *SGRAccentColor(void) { return nil; }
UIColor *SGRPrimary(void) { return UIColor.whiteColor; }
UIColor *SGRSecondary(void) { return [UIColor colorWithWhite:1 alpha:0.65]; }

// The run's video (App/TestRunner/TestVideo.m, which needs a person to allow it): refused, as when the owner says no,
// unless HarnessVideoAllowed; allowed, it "records" on the clock from its start.
BOOL HarnessVideoAllowed;
static CFTimeInterval sg_videoFrom = -1;
BOOL SGTestVideoStart(NSString *path, NSString **why) {
    if (!HarnessVideoAllowed) {
        if (why) *why = @"not allowed";
        return NO;
    }
    sg_videoFrom = CACurrentMediaTime();
    return YES;
}
double SGTestVideoNow(void) { return sg_videoFrom >= 0 ? CACurrentMediaTime() - sg_videoFrom : -1; }
BOOL SGTestVideoRecording(void) { return sg_videoFrom >= 0; }
void SGTestVideoPause(BOOL paused) {}
BOOL SGTestVideoStop(double *seconds, unsigned long long *bytes) {
    if (seconds) *seconds = CACurrentMediaTime() - sg_videoFrom;
    if (bytes) *bytes = 1048576;
    sg_videoFrom = -1;
    return YES;
}
BOOL SGTestVideoShrink(NSURL *from, NSURL *to, unsigned long long bytesAtMost, double *seconds) { return NO; }
BOOL SGTestVideoPickRecording(NSURL *to, NSTimeInterval limit) { return NO; }
BOOL SGTestVideoScreenCaptured(void) { return NO; }

// The freeze watch's samples (Diagnostics/SGHangSampler.m, built in): logged, and their tags kept for check 9.
NSMutableArray<NSString *> *HarnessLongLogs;
void SGLogLong(NSString *tag, NSString *text) {
    SGLogMessage([NSString stringWithFormat:@"%@: %@", tag, text]);
    @synchronized (NSNull.null) {
        if (!HarnessLongLogs) HarnessLongLogs = [NSMutableArray array];
        [HarnessLongLogs addObject:tag];
    }
}
