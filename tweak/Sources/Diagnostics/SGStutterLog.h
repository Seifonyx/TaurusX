// The stutter log, for finding what makes the screen stop: while it is on, each time a frame comes 100 ms or more
// after the one before (the screen held still that long), the log gets a line saying how long, and which view was
// laid out last and which took longest in that time, e.g.
//   stutter: 240 ms; slowest layout SGRKaraokeView 180 ms, last _UISystemBackgroundView
// Off by default (About > Stutter log): it keeps the screen at its full rate while on. It never sets a frame rate of
// its own, so it does not hold a 120 Hz screen at 60.
#import <Foundation/Foundation.h>

#define SGKeyStutterLog @"spotifyglass.diagnostics.stutterLog"
extern NSString *const SGStutterLogDidChangeNotification;

// A frame gap this long or longer is a stutter.
extern const double SGStutterThreshold;
// The line for one stutter, `slowestMs` below 0 when nothing was laid out in it.
NSString *SGStutterDescribe(double gapSeconds, NSString *slowest, double slowestMs, NSString *last);

// From BlackBoxHook.x's %ctor: follows the switch, starting and stopping the watch with it.
void SGStutterLogStart(void);
BOOL SGStutterLogOn(void);
void SGStutterLogSetOn(BOOL on);
// For the harness: the stutters noted since the watch started.
NSUInteger SGStutterCount(void);
