#import <Foundation/Foundation.h>

void SGDriverSingSetEnabled(BOOL enabled);

BOOL SGIsDebugBuild(void);
NSString *SGScreenTree(void);
void SGDumpScreen(NSString *reason);

// DumpRequest.m: the folder a dump-request file is put in from outside (Documents/spoti.pw), and the answer to one,
// screen-dump.txt there; NO when there was no request. The app looks every two seconds while in front.
NSString *SGDumpRequestFolder(void);
BOOL SGAnswerDumpRequest(void);

