// What App/TestRunner/TestChannel.m calls outside itself: the log (with lines from before, during and after a run in an
// earlier launch), the test runner (a run that writes its file and ends), the Start prompt (started at once), and the
// Keychain (a token there).
#import <UIKit/UIKit.h>
#import <Security/Security.h>

NSString *const SGKeyUpdateTestBuilds = @"spotifyglass.update.testBuilds";
NSDate *HarnessLaunched;
NSString *HarnessPendingDuringRun;

void SGLogMessage(NSString *message) { NSLog(@"[harness] tweak: %@", message); }

static NSString *stamp(NSTimeInterval fromLaunch) {
    NSDateFormatter *format = [NSDateFormatter new];
    format.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    format.dateFormat = @"yyyy-MM-dd HH:mm:ss.SSS";
    return [format stringFromDate:[HarnessLaunched dateByAddingTimeInterval:fromLaunch]];
}

// The run of the earlier launch started 120 s before this one.
NSString *SGLogContents(void) {
    return [@[[NSString stringWithFormat:@"%@ [spotifyglass] before the run", stamp(-200)],
              [NSString stringWithFormat:@"%@ [spotifyglass] test runner: a line during the run", stamp(-100)],
              [NSString stringWithFormat:@"%@ [spotifyglass] a long line during the run 1/1", stamp(-99)],
              @"  its second line",
              [NSString stringWithFormat:@"%@ [spotifyglass] after the relaunch", stamp(2)], @""] componentsJoinedByString:@"\n"];
}

NSString *SGTestRunFolder(void) {
    NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    return [documents stringByAppendingPathComponent:@"spoti.pw"];
}

dispatch_queue_t SGTestRunQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("harness.testrunner", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

void SGTestRun(NSDictionary *run, NSString *resultPath) {
    id pending = [NSUserDefaults.standardUserDefaults objectForKey:@"spotifyglass.testchannel.pending"];
    HarnessPendingDuringRun = [pending isKindOfClass:NSDictionary.class] ? pending[@"file"] : @"none";
    NSString *text = [NSString stringWithFormat:@"== run %@, 1 step(s)\n      0 ms step 1: wait\n== done in 0.1 s\n", run[@"id"]];
    [text writeToFile:resultPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
    // A run with {"video": true} leaves its video beside its results, as the runner does.
    if ([run[@"video"] boolValue])
        [[NSData dataWithBytes:"\0\0\0\x18" "ftypmp42" length:12] writeToFile:[resultPath.stringByDeletingPathExtension stringByAppendingString:@"-video.mp4"]
                                                              atomically:YES];
    // A run with {"shots": n} leaves n pictures beside its results, as the runner's shot step does.
    NSInteger shots = [run[@"shots"] integerValue];
    for (NSInteger i = 1; i <= shots; i++) {
        NSMutableData *jpeg = [NSMutableData dataWithBytes:(uint8_t[]){0xFF, 0xD8, 0xFF, 0xE0} length:4];
        [jpeg appendData:[[NSString stringWithFormat:@"picture %ld", (long)i] dataUsingEncoding:NSUTF8StringEncoding]];
        [jpeg writeToFile:[NSString stringWithFormat:@"%@-shot-%ld.jpg", resultPath.stringByDeletingPathExtension, (long)i] atomically:YES];
    }
}

void SGTestRunAsk(NSDictionary *run, NSString *key, void (^start)(void), void (^later)(void)) { start(); }

// The Keychain: a token set. These stand in for Security's own in this app's code only.
OSStatus SecItemCopyMatching(CFDictionaryRef query, CFTypeRef *result) {
    if (result) *result = CFBridgingRetain([@"harness-token" dataUsingEncoding:NSUTF8StringEncoding]);
    return errSecSuccess;
}
OSStatus SecItemAdd(CFDictionaryRef attributes, CFTypeRef *result) { return errSecSuccess; }
OSStatus SecItemDelete(CFDictionaryRef query) { return errSecSuccess; }
