// The test runner (TestRunner.m): runs a test-run.json put in Documents/spoti.pw (with Test builds on), writing
// test-results/<id>.txt there.
#import <Foundation/Foundation.h>

NSString *SGTestRunFolder(void);
// Takes a pending run and starts it; NO when there is none, Test builds is off, or a run is going.
BOOL SGTestRunPending(void);
// Runs `run` ({id, steps}) on the caller's thread (not main), writing its lines to `resultPath`.
void SGTestRun(NSDictionary *run, NSString *resultPath);
// The queue runs go on, one at a time, whichever way they came.
dispatch_queue_t SGTestRunQueue(void);

// TestChannel.m: runs from a private GitHub repository, for testing without the USB cable. The token (a fine-grained
// one for that repository) is kept in the Keychain; nil when none is set. An empty one removes it.
NSString *SGTestChannelToken(void);
BOOL SGTestChannelSetToken(NSString *token);
// Asks the phone's owner before a run: a card at the top with Start, which can be shrunk to a pill and brought back, so
// the run waits there until started; `start` on Start. When a run is asked about already, or there is no screen,
// `later` is called at once. Main thread.
void SGTestRunAsk(NSDictionary *run, NSString *key, void (^start)(void), void (^later)(void));

// TestVideo.m: a run on video. The app itself through ReplayKit (iOS asks the owner once to allow it), and the owner's
// own screen recording picked in the photo picker; both written small (H.264, the long side at most 1280 pixels).
// Starts the app's video, written to `path`; NO with why when it cannot (not allowed, not available). Not main.
BOOL SGTestVideoStart(NSString *path, NSString **why);
// Seconds into the app's video now; -1 when none is being made (or its first frame has not come).
double SGTestVideoNow(void);
BOOL SGTestVideoRecording(void);
// Stops the app's capture for a time (the owner's own recording), its file kept open; NO starts it again. Not main.
void SGTestVideoPause(BOOL paused);
// Ends the app's video: NO when nothing was written. Not main.
BOOL SGTestVideoStop(double *seconds, unsigned long long *bytes);
// A video made smaller to send, near `bytesAtMost` (3 Mbit/s at most). Not main.
BOOL SGTestVideoShrink(NSURL *from, NSURL *to, unsigned long long bytesAtMost, double *seconds);
// The photo picker, showing screen recordings; the one picked copied to `to`. NO when none was picked in `limit` s. Not main.
BOOL SGTestVideoPickRecording(NSURL *to, NSTimeInterval limit);
// Whether the screen is being recorded (the owner's screen recording, or this app's own video).
BOOL SGTestVideoScreenCaptured(void);
