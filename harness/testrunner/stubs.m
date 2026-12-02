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
