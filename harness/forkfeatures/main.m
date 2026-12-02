// What came over from the Taurus 2 fork (gitlab.com/useriscoolb/taurus-3), checked on its own. Checks:
//   1 a local song's Canvas key is the same for the same song, and there is none for a song that is not a local file
//   2 a video saved under a key is found by it, and gone once removed
//   3 Flashlight sync is told a song plays, once however many times the state says so again, and told when it pauses
//   4 with "Keep active in background" off, Spotify in the background counts as not playing
//   5 3D Themes off (as for everyone who never turns it on): UIKit's -viewDidAppear: is left as it is
// The log ends with "forkfeatures checks: n of 5 right -- PASS".
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <objc/runtime.h>
#import "Shared/SGRLocalCanvasStore.h"
#import "Shared/Player/PlayerState.h"

extern id<SGPlayerStateObserver> HarnessObserver;
extern SPTPlayerState *HarnessState;
extern NSMutableArray<NSNumber *> *HarnessTold;
extern BOOL HarnessKeepInBackground;

// A player state with only what Flashlight's tie reads: a track and whether it is paused.
@interface HarnessPlayerState : NSObject
@property (nonatomic, strong) id track;
@property (nonatomic) BOOL isPaused;
@end
@implementation HarnessPlayerState
@end

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, copy) void (^restoreState)(void);
@end

static NSUInteger checks, failures;

static void check(BOOL right, NSString *what) {
    checks++;
    if (!right) failures++;
    NSLog(@"[harness] check %lu %@ -- %@", (unsigned long)checks, what, right ? @"ok" : @"WRONG");
}

static void playerSays(BOOL paused) {
    HarnessPlayerState *state = [HarnessPlayerState new];
    state.track = @"spotify:local:Artist:Album:Song:200";
    state.isPaused = paused;
    HarnessState = (SPTPlayerState *)state;
    [HarnessObserver playerStateDidChange:(SPTPlayerState *)state];
}

@implementation HarnessDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    [self performSelector:@selector(run) withObject:nil afterDelay:1];
    return YES;
}

- (void)run {
    SGRLocalCanvasStore *store = SGRLocalCanvasStore.sharedStore;
    NSString *key = [store trackKeyForTitle:@"Deep End" artist:@"Fousheé" album:@"time machine" durationMillis:200400 isLocalFile:YES];
    NSString *again = [store trackKeyForTitle:@"  deep   end " artist:@"FOUSHEÉ" album:@"Time Machine" durationMillis:200100 isLocalFile:YES];
    NSString *notLocal = [store trackKeyForTitle:@"Deep End" artist:@"Fousheé" album:@"time machine" durationMillis:200400 isLocalFile:NO];
    check(key.length && [key isEqualToString:again] && !notLocal,
          [NSString stringWithFormat:@"canvas key %@, the same song again %@, not a local file %@", key, again, notLocal]);

    NSURL *source = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"clip.mp4"]];
    [[@"not really a video" dataUsingEncoding:NSUTF8StringEncoding] writeToURL:source atomically:YES];
    NSError *error = nil;
    BOOL saved = [store saveVideoFromURL:source forTrackKey:key error:&error];
    NSURL *found = [store videoURLForTrackKey:key];
    // Compared before the remove below deletes it.
    BOOL same = found && [NSFileManager.defaultManager contentsEqualAtPath:found.path andPath:source.path];
    BOOL removed = [store removeVideoForTrackKey:key error:nil];
    NSURL *after = [store videoURLForTrackKey:key];
    check(saved && same && removed && !after,
          [NSString stringWithFormat:@"saved %d (%@), found %@, removed %d, found after %@", saved, error.localizedDescription, found.lastPathComponent,
           removed, after]);

    playerSays(NO);
    playerSays(NO);
    playerSays(NO);
    playerSays(YES);
    check(HarnessObserver && [HarnessTold isEqualToArray:@[@YES, @NO]],
          [NSString stringWithFormat:@"flashlight told %@ (1, 0) for playing x3 then paused", [HarnessTold componentsJoinedByString:@","]]);

    // Spotify sent to the background with a song playing: the app's state is made to read "background" for this.
    playerSays(NO);
    [HarnessTold removeAllObjects];
    Method state = class_getInstanceMethod(UIApplication.class, @selector(applicationState));
    IMP real = method_setImplementation(state, imp_implementationWithBlock(^UIApplicationState(id app) { return UIApplicationStateBackground; }));
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
    self.restoreState = ^{ method_setImplementation(state, real); };
    [self performSelector:@selector(background) withObject:nil afterDelay:0.5];
}

- (void)background {
    self.restoreState();
    check([HarnessTold isEqualToArray:@[@NO]],
          [NSString stringWithFormat:@"in the background with Keep active off: told %@ (0)", [HarnessTold componentsJoinedByString:@","]]);

    Method method = class_getInstanceMethod(UIViewController.class, @selector(viewDidAppear:));
    Dl_info info = {0};
    dladdr((const void *)method_getImplementation(method), &info);
    NSString *image = info.dli_fname ? @(info.dli_fname).lastPathComponent : @"?";
    check([image isEqualToString:@"UIKitCore"], [NSString stringWithFormat:@"3D Themes off: -viewDidAppear: is from %@ (UIKitCore)", image]);

    NSLog(@"[harness] forkfeatures checks: %lu of %lu right -- %@", (unsigned long)(checks - failures), (unsigned long)checks,
          failures ? @"FAIL" : @"PASS");
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
