// Spotify opened again by itself after an update, through LiveContainer (Relaunch.m).
#import <Foundation/Foundation.h>

NSURL *SGRelaunchURL(void);   // livecontainer://livecontainer-launch for this app and container; nil when unknown
BOOL SGCanRelaunch(void);     // running inside LiveContainer, which can open the app again
BOOL SGRelaunch(void);        // asks LiveContainer to start this app again and ends this process; NO when it cannot
BOOL SGRelaunchToList(void);  // asks LiveContainer to open its app list (where opening an app signs its tweaks)
// Signs files with LiveContainer's own signer and certificate, as its list does before it opens an app; `done` on main,
// with why not when it could not (not in LiveContainer, no certificate, the signer failed).
void SGSignForLiveContainer(NSArray<NSString *> *paths, void (^done)(BOOL ok, NSString *why));
// The libraries in TaurusX's Tweaks folder (TaurusX.dylib, TaurusFixes.dylib...); with `unloadedOnly`, those that
// did not load, which a library LiveContainer could not sign is (its "Failed to load tweaks"). Empty outside one.
NSArray<NSString *> *SGTweakLibraries(BOOL unloadedOnly);
// LiveContainer's prompt to switch to this app itself (LCPromptGuard.x), which is not shown.
@class UIViewController;
BOOL SGIsSelfSwitchPrompt(UIViewController *presented);
