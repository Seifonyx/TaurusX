// Spotify opened again by itself after an update, through LiveContainer (Relaunch.m).
#import <Foundation/Foundation.h>

NSURL *SGRelaunchURL(void);   // livecontainer://livecontainer-launch for this app and container; nil when unknown
BOOL SGCanRelaunch(void);     // running inside LiveContainer, which can open the app again
BOOL SGRelaunch(void);        // asks LiveContainer to start this app again and ends this process; NO when it cannot
