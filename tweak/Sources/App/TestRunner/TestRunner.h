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
