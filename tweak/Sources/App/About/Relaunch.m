// Opening Spotify again by itself, the way LiveContainer switches apps: its LCSharedUtils (loaded into every app it
// runs) is handed a livecontainer-launch link naming this app and its container, asks the system to open
// LiveContainer, and ends this process; LiveContainer then starts the app it was told to, signing any tweak that
// changed on the way (LiveContainer's TweakLoader/UIKit+GuestHooks.m and LCSharedUtils.m, launchToGuestAppWithURL:).
// iOS gives an app no way to restart itself, so outside LiveContainer there is none: SGCanRelaunch answers NO.
#import <UIKit/UIKit.h>
#import "Relaunch.h"

static Class sharedUtils(void) {
    Class utils = NSClassFromString(@"LCSharedUtils");
    return [utils respondsToSelector:@selector(launchToGuestAppWithURL:)] ? utils : nil;
}

NSURL *SGRelaunchURL(void) {
    NSString *bundle = NSBundle.mainBundle.bundlePath.lastPathComponent;
    const char *home = getenv("HOME");
    NSString *container = home ? @(home).lastPathComponent : nil;
    if (!bundle.length) return nil;
    NSURLComponents *link = [NSURLComponents componentsWithString:@"livecontainer://livecontainer-launch"];
    NSMutableArray<NSURLQueryItem *> *items = [NSMutableArray arrayWithObject:[NSURLQueryItem queryItemWithName:@"bundle-name" value:bundle]];
    if (container.length) [items addObject:[NSURLQueryItem queryItemWithName:@"container-folder-name" value:container]];
    link.queryItems = items;
    return link.URL;
}

BOOL SGCanRelaunch(void) {
    return sharedUtils() != nil && SGRelaunchURL() != nil;
}

BOOL SGRelaunch(void) {
    Class utils = sharedUtils();
    NSURL *url = SGRelaunchURL();
    if (!utils || !url) return NO;
    BOOL (*launch)(id, SEL, NSURL *) = (BOOL (*)(id, SEL, NSURL *))[utils methodForSelector:@selector(launchToGuestAppWithURL:)];
    return launch(utils, @selector(launchToGuestAppWithURL:), url);
}
