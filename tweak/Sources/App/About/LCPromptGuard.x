// LiveContainer's "Are you sure you want to switch to com.spotify.client.app? Doing so will terminate this app."
// over Spotify, naming Spotify itself (LiveContainer's TweakLoader/UIKit+GuestHooks.m, LCShowSwitchAppConfirmation).
// It comes of a livecontainer-launch link for this app that LiveContainer took for another app or another of its
// data folders: after a restart through LiveContainer it came up over Your Library, and OK closed Spotify only to
// open it again. Switching to the app already open is nothing to ask about, so the prompt is not shown and what it
// said goes to the log. A prompt for any other app is LiveContainer's as ever.
//
// LiveContainer reads the link in hooks of its own that run before any of the mod's, so it is the prompt that is
// stopped, as it is presented, in the window LiveContainer made for it; that window is hidden with it.
#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Relaunch.h"

BOOL SGIsSelfSwitchPrompt(UIViewController *presented) {
    if (![presented isKindOfClass:UIAlertController.class]) return NO;
    UIAlertController *alert = (UIAlertController *)presented;
    if (![alert.title isEqualToString:@"LiveContainer"] || alert.actions.count < 2) return NO;
    NSString *bundle = NSBundle.mainBundle.bundlePath.lastPathComponent;
    return bundle.length && [alert.message containsString:bundle];
}

%hook UIViewController
- (void)presentViewController:(UIViewController *)presented animated:(BOOL)animated completion:(void (^)(void))completion {
    if (SGIsSelfSwitchPrompt(presented)) {
        static NSUInteger told;
        if (told++ < 5) SGLog(@"LiveContainer: its prompt to switch to this app itself not shown: %@",
                              ((UIAlertController *)presented).message);
        UIWindow *window = ((UIViewController *)self).viewIfLoaded.window;
        if (window && window != UIApplication.sharedApplication.delegate.window && window.rootViewController == self)
            window.hidden = YES;
        if (completion) completion();
        return;
    }
    %orig;
}
%end

%ctor {
    // Only inside LiveContainer, whose shared utilities are in every app it runs.
    if (!NSClassFromString(@"LCSharedUtils")) return;
    %init;
}
