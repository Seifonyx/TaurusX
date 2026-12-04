// What App/TestRunner/TestVideo.m calls outside itself: the log, and the page on top (none here: the picker is the
// phone's to show).
#import <UIKit/UIKit.h>

void SGLogMessage(NSString *message) { NSLog(@"[harness] tweak: %@", message); }
UIViewController *SGTopController(void) { return nil; }
