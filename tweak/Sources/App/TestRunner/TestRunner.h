// The test runner (TestRunner.m): runs a test-run.json put in Documents/spoti.pw (with Test builds on), writing
// test-results/<id>.txt there.
#import <Foundation/Foundation.h>

NSString *SGTestRunFolder(void);
// Takes a pending run and starts it; NO when there is none, Test builds is off, or a run is going.
BOOL SGTestRunPending(void);
// Runs `run` ({id, steps}) on the caller's thread (not main), writing its lines to `resultPath`.
void SGTestRun(NSDictionary *run, NSString *resultPath);
