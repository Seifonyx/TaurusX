// The screen as the app has it, written out when asked from outside: a file named dump-request in the app's
// Documents/spoti.pw (put there over USB, as the Files app's sharing or pymobiledevice3's house_arrest can) has the
// current screen's views written to Documents/spoti.pw/screen-dump.txt (SGScreenTree: every window's views with
// their class, frame, colours, text and the symbol each picture draws) and the request taken away. What is on the
// phone's screen is then known, not guessed from recordings: fixes are checked against the real views.
//
// Looked for every two seconds while the app is in front, on the main thread; nothing else is done until a request
// comes. Any build, not only a debug one.
#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Diagnostics.h"

NSString *SGDumpRequestFolder(void) {
    NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    return [documents stringByAppendingPathComponent:@"spoti.pw"];
}

BOOL SGAnswerDumpRequest(void) {
    NSString *folder = SGDumpRequestFolder();
    NSString *request = [folder stringByAppendingPathComponent:@"dump-request"];
    if (![NSFileManager.defaultManager fileExistsAtPath:request]) return NO;
    NSString *label = [NSString stringWithContentsOfFile:request encoding:NSUTF8StringEncoding error:nil] ?: @"";
    [NSFileManager.defaultManager removeItemAtPath:request error:nil];
    NSString *tree = SGScreenTree();
    NSString *text = [NSString stringWithFormat:@"== asked: %@\n== at: %@\n%@", label, NSDate.date, tree];
    NSError *error = nil;
    BOOL written = [text writeToFile:[folder stringByAppendingPathComponent:@"screen-dump.txt"] atomically:YES
                            encoding:NSUTF8StringEncoding error:&error];
    SGLog(@"screen dump: %@ (%lu characters)%@", written ? @"written" : @"not written", (unsigned long)text.length,
          written ? @"" : [@", " stringByAppendingString:error.localizedDescription ?: @"?"]);
    return written;
}

__attribute__((constructor)) static void watchForDumpRequests(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSFileManager.defaultManager createDirectoryAtPath:SGDumpRequestFolder() withIntermediateDirectories:YES attributes:nil error:nil];
        // A run-loop timer: it does not fire while the app is in the background, when there is no screen to write.
        [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *timer) { SGAnswerDumpRequest(); }];
    });
}
