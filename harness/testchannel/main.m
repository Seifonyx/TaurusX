// The test channel (App/TestRunner/TestChannel.m) with GitHub played here: a URL protocol answers its requests to
// api.github.com. Before its code starts, a run of an earlier launch is left as one whose app quit during it (on
// 2 December a run was taken and its results never came): remembered, its results file two steps in, not sent. Checks:
//   1 its results are sent first, and when that fails they are still remembered, with no run looked for meanwhile
//   2 sent again: with a note that the app quit during the run and the app's log from the run's start to the quitting
//     (not before, not after), the note once
//   3 a new run is looked for only after that, taken, remembered while it runs, its results sent, then forgotten
//   4 the newest results of a build that remembered nothing are sent once, noted as such
// The log ends with "testchannel checks: n of 4 right -- PASS".
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

extern NSString *const SGKeyUpdateTestBuilds;
extern NSDate *HarnessLaunched;
extern NSString *HarnessPendingDuringRun;
NSString *SGTestRunFolder(void);

static NSString *const kPendingKey = @"spotifyglass.testchannel.pending";

#pragma mark - GitHub, played here

static NSMutableArray<NSDictionary *> *Requests;   // {method, path, status, body}
static NSInteger PutsToFail = 1;
static NSDictionary *RunWaiting;

@interface FakeGitHub : NSURLProtocol
@end

@implementation FakeGitHub
+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    return [request.URL.host isEqualToString:@"api.github.com"];
}
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request {
    return request;
}
- (void)startLoading {
    NSURLRequest *request = self.request;
    NSData *body = request.HTTPBody;
    if (!body && request.HTTPBodyStream) {
        NSMutableData *read = [NSMutableData data];
        NSInputStream *stream = request.HTTPBodyStream;
        [stream open];
        uint8_t buffer[4096];
        NSInteger n;
        while ((n = [stream read:buffer maxLength:sizeof buffer]) > 0) [read appendBytes:buffer length:n];
        [stream close];
        body = read;
    }
    NSDictionary *json = body.length ? [NSJSONSerialization JSONObjectWithData:body options:0 error:nil] : nil;
    NSString *path = [request.URL.path stringByReplacingOccurrencesOfString:@"/repos/Seifonyx/TaurusX-tests/contents/" withString:@""];
    NSString *method = request.HTTPMethod;
    NSInteger status = 404;
    NSDictionary *answer = @{};
    NSString *uploaded = nil;
    if ([method isEqualToString:@"PUT"] && [json[@"content"] isKindOfClass:NSString.class])
        uploaded = [[NSString alloc] initWithData:[[NSData alloc] initWithBase64EncodedString:json[@"content"] options:0]
                                         encoding:NSUTF8StringEncoding];
    @synchronized (Requests) {
        if ([method isEqualToString:@"GET"] && [path isEqualToString:@"run.json"] && RunWaiting) {
            status = 200;
            answer = @{@"sha": @"run2sha", @"content": [[NSJSONSerialization dataWithJSONObject:RunWaiting options:0 error:nil]
                                                          base64EncodedStringWithOptions:0]};
        } else if ([method isEqualToString:@"DELETE"]) {
            status = 200;
            RunWaiting = nil;
        } else if ([method isEqualToString:@"PUT"]) {
            status = PutsToFail-- > 0 ? 500 : 201;
        }
        [Requests addObject:@{@"method": method, @"path": path, @"status": @(status), @"body": uploaded ?: @""}];
    }
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:request.URL statusCode:status HTTPVersion:@"HTTP/1.1"
                                                            headerFields:@{@"Content-Type": @"application/json"}];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [self.client URLProtocol:self didLoadData:[NSJSONSerialization dataWithJSONObject:answer options:0 error:nil]];
    [self.client URLProtocolDidFinishLoading:self];
}
- (void)stopLoading {
}
@end

static NSURLSessionConfiguration *(*originalEphemeral)(id, SEL);
static NSURLSessionConfiguration *ephemeralThroughFake(id self, SEL _cmd) {
    NSURLSessionConfiguration *configuration = originalEphemeral(self, _cmd);
    configuration.protocolClasses = [@[FakeGitHub.class] arrayByAddingObjectsFromArray:configuration.protocolClasses ?: @[]];
    return configuration;
}

static NSString *resultsFolder(void) {
    return [SGTestRunFolder() stringByAppendingPathComponent:@"test-results"];
}

// Before the channel's own constructor: GitHub played here, and the earlier launch's run left as the app's quitting left it.
__attribute__((constructor(101))) static void setUp(void) {
    Requests = [NSMutableArray array];
    Method ephemeral = class_getClassMethod(NSURLSessionConfiguration.class, @selector(ephemeralSessionConfiguration));
    originalEphemeral = (void *)method_setImplementation(ephemeral, (IMP)ephemeralThroughFake);

    HarnessLaunched = NSDate.date;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setBool:YES forKey:SGKeyUpdateTestBuilds];
    [defaults setBool:YES forKey:@"spotifyglass.testchannel.leftoversLooked"];
    [defaults removeObjectForKey:@"spotifyglass.testchannel.lastRun"];
    [NSFileManager.defaultManager removeItemAtPath:resultsFolder() error:nil];
    [NSFileManager.defaultManager createDirectoryAtPath:resultsFolder() withIntermediateDirectories:YES attributes:nil error:nil];
    [@"== run crashy, 3 step(s)\n      0 ms step 1: tap\n   1200 ms step 2: record (tap 1)\n"
        writeToFile:[resultsFolder() stringByAppendingPathComponent:@"crashy.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [defaults setObject:@{@"file": @"crashy.txt", @"name": @"crashy", @"started": [HarnessLaunched dateByAddingTimeInterval:-120]}
                 forKey:kPendingKey];
}

#pragma mark - the checks

@interface HarnessDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

static NSUInteger checks, failures;

static void check(BOOL right, NSString *what) {
    checks++;
    if (!right) failures++;
    NSLog(@"[harness] check %lu %@ -- %@", (unsigned long)checks, what, right ? @"ok" : @"WRONG");
}

static NSArray<NSDictionary *> *requestsNow(void) {
    @synchronized (Requests) { return [Requests copy]; }
}

static NSUInteger count(NSString *text, NSString *part) {
    return [text componentsSeparatedByString:part].count - 1;
}

@implementation HarnessDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    [self performSelector:@selector(first) withObject:nil afterDelay:9];
    return YES;
}

// About 5 s in, the first look: the results not sent go first, and that upload fails.
- (void)first {
    NSArray<NSDictionary *> *requests = requestsNow();
    NSDictionary *pending = [NSUserDefaults.standardUserDefaults objectForKey:kPendingKey];
    NSDictionary *put = requests.firstObject;
    BOOL lookedForRun = NO;
    for (NSDictionary *r in requests) if ([r[@"method"] isEqualToString:@"GET"]) lookedForRun = YES;
    check(requests.count == 1 && [put[@"method"] isEqualToString:@"PUT"] && [put[@"path"] hasPrefix:@"results/crashy-"] &&
          [put[@"status"] integerValue] == 500 && [pending[@"file"] isEqualToString:@"crashy.txt"] && !lookedForRun,
          [NSString stringWithFormat:@"results not sent go first; the upload failing, they stay: requests %@, remembered %@, looked for a run %d",
           [requests valueForKey:@"path"], pending[@"file"] ?: @"none", lookedForRun]);
    // A new run waits on GitHub meanwhile: it is not to be taken until the results before it are sent.
    @synchronized (Requests) {
        RunWaiting = @{@"id": @"run-2", @"steps": @[@{@"do": @"wait", @"s": @0.1}]};
    }
    [self performSelector:@selector(second) withObject:nil afterDelay:36];
}

// The retry (20 s after the first try) sent them; then the run was looked for, taken, run and sent.
- (void)second {
    NSArray<NSDictionary *> *requests = requestsNow();
    NSDictionary *sent = nil;
    NSUInteger sentAt = NSNotFound, firstGet = NSNotFound;
    for (NSUInteger i = 0; i < requests.count; i++) {
        NSDictionary *r = requests[i];
        if (!sent && [r[@"path"] hasPrefix:@"results/crashy-"] && [r[@"status"] integerValue] == 201) { sent = r; sentAt = i; }
        if (firstGet == NSNotFound && [r[@"method"] isEqualToString:@"GET"]) firstGet = i;
    }
    NSString *body = sent[@"body"] ?: @"";
    NSLog(@"[harness] sent again:\n%@", body);
    BOOL steps = [body containsString:@"step 2: record (tap 1)"];
    BOOL note = count(body, @"== the app quit during the run") == 1;
    BOOL during = [body containsString:@"test runner: a line during the run"] && [body containsString:@"  its second line"];
    BOOL outside = [body containsString:@"before the run"] || [body containsString:@"after the relaunch"];
    check(sent && steps && note && during && !outside,
          [NSString stringWithFormat:@"sent again: steps %d, the quit noted once %d, the log in the run %d, lines outside it %d", steps, note,
           during, outside]);

    NSDictionary *runPut = nil;
    BOOL deleted = NO;
    for (NSDictionary *r in requests) {
        if ([r[@"method"] isEqualToString:@"DELETE"] && [r[@"path"] isEqualToString:@"run.json"]) deleted = YES;
        if ([r[@"path"] hasPrefix:@"results/run-2-"] && [r[@"status"] integerValue] == 201) runPut = r;
    }
    id pending = [NSUserDefaults.standardUserDefaults objectForKey:kPendingKey];
    check(sentAt != NSNotFound && firstGet != NSNotFound && firstGet > sentAt && deleted && [HarnessPendingDuringRun isEqualToString:@"run-2.txt"] &&
          [runPut[@"body"] containsString:@"== done"] && !pending,
          [NSString stringWithFormat:@"then a run: looked for at request %lu, after the results sent at %lu; taken %d; remembered while it ran as %@; "
           @"sent %d; remembered after %@", (unsigned long)firstGet, (unsigned long)sentAt, deleted, HarnessPendingDuringRun,
           runPut != nil, pending ? @"yes" : @"no"]);

    // A build that remembered nothing left the newest results: sent once.
    [@"== run older, 2 step(s)\n      0 ms step 1: tap\n"
        writeToFile:[resultsFolder() stringByAppendingPathComponent:@"older.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [NSUserDefaults.standardUserDefaults setBool:NO forKey:@"spotifyglass.testchannel.leftoversLooked"];
    [self performSelector:@selector(third) withObject:nil afterDelay:12];
}

- (void)third {
    NSUInteger olderSent = 0;
    NSString *body = @"";
    for (NSDictionary *r in requestsNow()) {
        if ([r[@"path"] hasPrefix:@"results/older-"] && [r[@"status"] integerValue] == 201) { olderSent++; body = r[@"body"]; }
    }
    BOOL noted = [body containsString:@"== sent by a later build"];
    check(olderSent == 1 && noted && ![NSUserDefaults.standardUserDefaults objectForKey:kPendingKey],
          [NSString stringWithFormat:@"an earlier build's results: sent %lu time(s), noted %d", (unsigned long)olderSent, noted]);
    NSLog(@"[harness] testchannel checks: %lu of %lu right -- %@", (unsigned long)(checks - failures), (unsigned long)checks,
          failures ? @"FAIL" : @"PASS");
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(HarnessDelegate.class));
    }
}
