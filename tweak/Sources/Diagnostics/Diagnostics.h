#import <Foundation/Foundation.h>

void SGDriverSingSetEnabled(BOOL enabled);

BOOL SGIsDebugBuild(void);
NSString *SGScreenTree(void);
void SGDumpScreen(NSString *reason);

// DumpRequest.m: the folder a dump-request file is put in from outside (Documents/spoti.pw), and the answer to one,
// screen-dump.txt there; NO when there was no request. The app looks every two seconds while in front.
NSString *SGDumpRequestFolder(void);
BOOL SGAnswerDumpRequest(void);

// TestRunner.m: runs a test-run.json put in that folder (with Test builds on), writing test-results/<id>.txt there.
NSString *SGTestRunFolder(void);
// Takes a pending run and starts it; NO when there is none, Test builds is off, or a run is going.
BOOL SGTestRunPending(void);
// Runs `run` ({id, steps}) on the caller's thread (not main), writing its lines to `resultPath`.
void SGTestRun(NSDictionary *run, NSString *resultPath);
