// What the files under test call outside themselves: the player's state and its observers, Flashlight's engine (its torch
// is not driven here, only what it is told), and the 3D Themes page.
#import <UIKit/UIKit.h>
#import "Shared/Player/PlayerState.h"
#import "Shared/Flashlight/Flashlight.h"
#import "Shared/Themes3D/SGThemes3DPage.h"

NSNotificationName const SGFlashlightStatusDidChangeNotification = @"harness.flashlight.status";
id<SGPlayerStateObserver> HarnessObserver;
SPTPlayerState *HarnessState;
NSMutableArray<NSNumber *> *HarnessTold;
BOOL HarnessFlashlightOn = YES, HarnessKeepInBackground = NO;

void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) { HarnessObserver = observer; }
SPTPlayerState *SGPlayerState(void) { return HarnessState; }
BOOL SGFlashlightEnabled(void) { return HarnessFlashlightOn; }
BOOL SGFlashlightKeepInBackground(void) { return HarnessKeepInBackground; }
void SGFlashlightPlaybackStateChanged(BOOL isPlaying) {
    if (!HarnessTold) HarnessTold = [NSMutableArray array];
    [HarnessTold addObject:@(isPlaying)];
}

@implementation SGThemes3DPageViewController
@end
@implementation SGThemes3DMenu
+ (UIViewController *)makePageViewController { return [SGThemes3DPageViewController new]; }
+ (void)attachOverlayToKeyWindow {}
+ (void)detachOverlayFromKeyWindow {}
@end
