#import <Foundation/Foundation.h>

// Runs the sampler until the matching stop, or for `seconds` when that is above 0 (no stop then).
void SGHangSamplerStart(NSString *reason, NSTimeInterval seconds);
void SGHangSamplerStop(void);
// Freezes only (the main thread held over a second), until the matching stop; callable from any thread. For test runs:
// on 4 December the app froze on the phone as Vesper's page opened mid-test and iOS closed it, and the log could not
// say where it was stuck.
void SGHangSamplerWatchFreezes(NSString *reason);
void SGHangSamplerStopFreezes(void);
