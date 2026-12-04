// The test runner's way in without the USB cable: a private GitHub repository (kRepo) the developer's computer puts a
// run in (run.json at its top) and reads the results from (results/). With Test builds on, a token set, and Spotify in
// front, the app looks for run.json every few seconds; a new one is deleted there (so the computer sees it was taken),
// run by the test runner (TestRunner.m), and its results file uploaded as results/<id>-<time>.txt.
//
// The token is a fine-grained GitHub token the phone's owner makes for that one repository (contents: read and write),
// pasted in Settings > About > Test channel token. It is kept in the Keychain, sent only to api.github.com for that
// repository, and never logged.
//
// A run taken is remembered (kPendingKey) until its results are sent. On 2 December a run (bar-tap-many) was taken and
// its results never came: the app quit during it, or the upload failed, and nothing sent them later. Now results not
// sent are sent at the next look, again every kRetryEvery, with a note of what happened and the app's log from the
// run's start (to the app's quitting, when it quit during the run); and a crash during a run is noted at the end of its
// results file before the app goes. No new run is taken while one's results wait to be sent.
#import <Security/Security.h>
#import <UIKit/UIKit.h>
#import <execinfo.h>
#import <fcntl.h>
#import <signal.h>
#import <unistd.h>
#import "Core/SGCore.h"
#import "App/About/About.h"
#import "TestRunner.h"

static NSString *const kRepo = @"Seifonyx/Vesper-tests";
static NSString *const kKeychainService = @"spotifyglass.testchannel";
static NSString *const kKeychainAccount = @"github";
static NSString *const kLastRunKey = @"spotifyglass.testchannel.lastRun";
// {file, name, started[, quitAt, noted, tries]}: the run whose results are yet to be sent. file is the results file's
// name in test-results (the app's folder can move when it is updated, so not its path).
static NSString *const kPendingKey = @"spotifyglass.testchannel.pending";
// Builds before this one kept nothing: their last run's results, if not sent, are looked for once.
static NSString *const kLeftoversLookedKey = @"spotifyglass.testchannel.leftoversLooked";
static const NSTimeInterval kLookEvery = 5;
static const NSTimeInterval kRetryEvery = 20;
static const NSInteger kMaxTries = 6;
static const NSUInteger kLogLines = 150;
static NSDate *sg_launched;

#pragma mark - the token, in the Keychain

static NSDictionary *tokenQuery(void) {
    return @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
             (__bridge id)kSecAttrService: kKeychainService,
             (__bridge id)kSecAttrAccount: kKeychainAccount};
}

NSString *SGTestChannelToken(void) {
    NSMutableDictionary *query = [tokenQuery() mutableCopy];
    query[(__bridge id)kSecReturnData] = @YES;
    query[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef data = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)query, &data) != errSecSuccess || !data) return nil;
    NSString *token = [[NSString alloc] initWithData:(__bridge_transfer NSData *)data encoding:NSUTF8StringEncoding];
    return token.length ? token : nil;
}

BOOL SGTestChannelSetToken(NSString *token) {
    SecItemDelete((__bridge CFDictionaryRef)tokenQuery());
    token = [token stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!token.length) {
        SGLog(@"test channel: token removed");
        return YES;
    }
    NSMutableDictionary *item = [tokenQuery() mutableCopy];
    item[(__bridge id)kSecValueData] = [token dataUsingEncoding:NSUTF8StringEncoding];
    item[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    OSStatus status = SecItemAdd((__bridge CFDictionaryRef)item, NULL);
    SGLog(@"test channel: token %@", status == errSecSuccess ? @"kept" : [NSString stringWithFormat:@"not kept (%d)", (int)status]);
    return status == errSecSuccess;
}

#pragma mark - GitHub

static NSMutableURLRequest *requestFor(NSString *path, NSString *method, NSString *token) {
    NSString *url = [NSString stringWithFormat:@"https://api.github.com/repos/%@/contents/%@", kRepo, path];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]
                                                           cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:20];
    request.HTTPMethod = method;
    [request setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
    [request setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    [request setValue:@"2022-11-28" forHTTPHeaderField:@"X-GitHub-Api-Version"];
    return request;
}

// Any other GitHub address (the releases the videos go to): the same headers.
static NSMutableURLRequest *requestAt(NSString *url, NSString *method, NSString *token, NSTimeInterval timeout) {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]
                                                           cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:timeout];
    request.HTTPMethod = method;
    [request setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
    [request setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    [request setValue:@"2022-11-28" forHTTPHeaderField:@"X-GitHub-Api-Version"];
    return request;
}

static NSURLSession *session(void) {
    static NSURLSession *made;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        configuration.timeoutIntervalForRequest = 20;
        made = [NSURLSession sessionWithConfiguration:configuration];
    });
    return made;
}

static void send(NSMutableURLRequest *request, NSDictionary *body, void (^done)(NSInteger status, NSDictionary *json)) {
    if (body) {
        request.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
        [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    [[session() dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        done(status, [json isKindOfClass:NSDictionary.class] ? json : nil);
    }] resume];
}

static BOOL sg_busy;   // main queue only

#pragma mark - a run's results until they are sent

static NSString *resultsFolder(void) {
    return [SGTestRunFolder() stringByAppendingPathComponent:@"test-results"];
}

static NSDictionary *pendingRun(void) {
    id pending = [NSUserDefaults.standardUserDefaults objectForKey:kPendingKey];
    return [pending isKindOfClass:NSDictionary.class] && [pending[@"file"] isKindOfClass:NSString.class] ? pending : nil;
}

static void setPending(NSDictionary *pending) {
    if (pending) [NSUserDefaults.standardUserDefaults setObject:pending forKey:kPendingKey];
    else [NSUserDefaults.standardUserDefaults removeObjectForKey:kPendingKey];
}

static void appendText(NSString *path, NSString *text) {
    NSFileHandle *file = [NSFileHandle fileHandleForWritingAtPath:path];
    [file seekToEndOfFile];
    [file writeData:[text dataUsingEncoding:NSUTF8StringEncoding]];
    [file closeFile];
}

// The app's log lines stamped from `from` to before `until` (with the unstamped lines that go on one of them), the last
// `limit` of them: SGLog stamps a line "yyyy-MM-dd HH:mm:ss.SSS" in the phone's time, so the stamps compare as text.
static NSArray<NSString *> *logLinesBetween(NSDate *from, NSDate *until, NSUInteger limit) {
    NSDateFormatter *format = [NSDateFormatter new];
    format.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    format.dateFormat = @"yyyy-MM-dd HH:mm:ss.SSS";
    NSString *start = [format stringFromDate:from], *end = [format stringFromDate:until];
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    BOOL inside = NO;
    for (NSString *line in [SGLogContents() componentsSeparatedByString:@"\n"]) {
        BOOL stamped = line.length >= 23 && [line characterAtIndex:4] == '-' && [line characterAtIndex:13] == ':';
        if (stamped) {
            NSString *stamp = [line substringToIndex:23];
            inside = [stamp compare:start] != NSOrderedAscending && [stamp compare:end] == NSOrderedAscending;
        }
        if (inside && line.length) [lines addObject:line];
    }
    return lines.count > limit ? [lines subarrayWithRange:NSMakeRange(lines.count - limit, limit)] : lines;
}

// The results of a run that were not sent: the one remembered, or (once, for a run of a build that remembered none)
// the newest results file of the last two days.
static NSDictionary *leftoverRun(void) {
    NSDictionary *pending = pendingRun();
    if (!pending && ![NSUserDefaults.standardUserDefaults boolForKey:kLeftoversLookedKey]) {
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:kLeftoversLookedKey];
        NSString *newest = nil;
        NSDate *newestDate = nil;
        for (NSString *file in [NSFileManager.defaultManager contentsOfDirectoryAtPath:resultsFolder() error:nil]) {
            if (![file.pathExtension isEqualToString:@"txt"]) continue;
            NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:[resultsFolder() stringByAppendingPathComponent:file] error:nil];
            NSDate *made = attributes.fileCreationDate ?: attributes.fileModificationDate;
            if (made && -made.timeIntervalSinceNow < 2 * 24 * 3600 && (!newestDate || [made compare:newestDate] == NSOrderedDescending)) {
                newest = file;
                newestDate = made;
            }
        }
        if (newest) {
            // When it ended is not known: its log is read for the 5 minutes from its start.
            pending = @{@"file": newest, @"name": newest.stringByDeletingPathExtension, @"started": newestDate,
                        @"quitAt": [newestDate dateByAddingTimeInterval:300], @"older": @YES};
            setPending(pending);
            SGLog(@"test channel: results of %@ from an earlier build, to be sent", newest.stringByDeletingPathExtension);
        }
    }
    if (pending && ![NSFileManager.defaultManager fileExistsAtPath:[resultsFolder() stringByAppendingPathComponent:pending[@"file"]]]) {
        SGLog(@"test channel: results file %@ of a run not sent is gone", pending[@"file"]);
        setPending(nil);
        return nil;
    }
    return pending;
}

// Pictures sent one at a time, from index on, then then(). One refused as a clash (409/422, the branch moved) is tried
// once more; one sent is deleted here, one not sent stays and is sent with the run's results next time.
static void sendInTurn(NSArray<NSDictionary *> *uploads, NSUInteger index, BOOL again, NSString *token, NSString *name, void (^then)(void)) {
    if (index >= uploads.count) { then(); return; }
    NSDictionary *upload = uploads[index];
    NSData *picture = [NSData dataWithContentsOfFile:upload[@"path"]];
    if (!picture.length) { sendInTurn(uploads, index + 1, NO, token, name, then); return; }
    send(requestFor(upload[@"target"], @"PUT", token), @{@"message": [@"picture of " stringByAppendingString:name],
                                                         @"content": [picture base64EncodedStringWithOptions:0]}, ^(NSInteger status, NSDictionary *json) {
        BOOL sent = status == 201 || status == 200;
        if (!sent && !again && (status == 409 || status == 422)) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                sendInTurn(uploads, index, YES, token, name, then);
            });
            return;
        }
        SGLog(@"test channel: %@ %@ (HTTP %ld)", upload[@"file"], sent ? @"uploaded" : @"not uploaded", (long)status);
        if (sent) [NSFileManager.defaultManager removeItemAtPath:upload[@"path"] error:nil];
        sendInTurn(uploads, index + 1, NO, token, name, then);
    });
}

// The videos (the run's own, the owner's recordings) are too big for a file in the repository (sent as base64 in one
// request): they go as files of a release, "videos", made the first time, each named results' way
// (<name>-<time>-video.mp4). One sent is deleted here and noted at the end of the results; one not sent stays, to go
// with the results next time.
static void videoRelease(NSString *token, void (^done)(NSNumber *releaseID)) {
    NSString *base = [NSString stringWithFormat:@"https://api.github.com/repos/%@/releases", kRepo];
    send(requestAt([base stringByAppendingString:@"/tags/videos"], @"GET", token, 20), nil, ^(NSInteger status, NSDictionary *json) {
        if (status == 200 && [json[@"id"] isKindOfClass:NSNumber.class]) {
            done(json[@"id"]);
            return;
        }
        send(requestAt(base, @"POST", token, 20), @{@"tag_name": @"videos", @"name": @"Test videos", @"prerelease": @YES,
                                                    @"body": @"Videos of the phone's test runs, beside their results in results/."},
             ^(NSInteger made, NSDictionary *release) {
            if (made != 201) SGLog(@"test channel: the videos release not made (HTTP %ld)", (long)made);
            done(made == 201 && [release[@"id"] isKindOfClass:NSNumber.class] ? release[@"id"] : nil);
        });
    });
}

static void sendVideos(NSArray<NSDictionary *> *videos, NSUInteger index, NSNumber *releaseID, NSString *token, NSString *resultsPath,
                       void (^then)(void)) {
    if (index >= videos.count) { then(); return; }
    NSDictionary *video = videos[index];
    if (!releaseID) {
        videoRelease(token, ^(NSNumber *found) {
            if (!found) { then(); return; }
            sendVideos(videos, index, found, token, resultsPath, then);
        });
        return;
    }
    NSString *url = [NSString stringWithFormat:@"https://uploads.github.com/repos/%@/releases/%@/assets?name=%@", kRepo, releaseID,
                     [video[@"target"] stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet]];
    NSMutableURLRequest *request = requestAt(url, @"POST", token, 300);
    [request setValue:@"video/mp4" forHTTPHeaderField:@"Content-Type"];
    unsigned long long bytes = [NSFileManager.defaultManager attributesOfItemAtPath:video[@"path"] error:nil].fileSize;
    [[session() uploadTaskWithRequest:request fromFile:[NSURL fileURLWithPath:video[@"path"]]
                    completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        BOOL sent = status == 201;
        SGLog(@"test channel: %@ (%.1f MB) %@ (HTTP %ld%@)", video[@"file"], bytes / 1048576.0, sent ? @"uploaded" : @"not uploaded",
              (long)status, error ? [@", " stringByAppendingString:error.localizedDescription] : @"");
        if (sent) {
            [NSFileManager.defaultManager removeItemAtPath:video[@"path"] error:nil];
            appendText(resultsPath, [NSString stringWithFormat:@"== sent: %@ (release videos)\n", video[@"target"]]);
        }
        sendVideos(videos, index + 1, releaseID, token, resultsPath, then);
    }] resume];
}

// Sent: the run is no longer remembered. Not sent: it stays, to be sent again.
static void uploadResults(NSString *token, NSString *name, NSString *path) {
    NSDateFormatter *format = [NSDateFormatter new];
    format.dateFormat = @"yyyyMMdd-HHmmss";
    format.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    format.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
    NSString *stamp = [format stringFromDate:NSDate.date];
    NSString *target = [NSString stringWithFormat:@"results/%@-%@.txt", name, stamp];
    // The run's pictures (its shot steps) go beside its results, each as results/<name>-<time>-shot-<n>.jpg, one after
    // another and the results last: each upload is a commit on the same branch, and on 3 December ten sent at once
    // clashed (GitHub refuses a commit whose branch moved under it) and only 3 of the 10 arrived.
    NSString *shotPrefix = [path.lastPathComponent.stringByDeletingPathExtension stringByAppendingString:@"-shot-"];
    NSMutableArray<NSDictionary *> *uploads = [NSMutableArray array];
    NSArray<NSString *> *files = [[NSFileManager.defaultManager contentsOfDirectoryAtPath:path.stringByDeletingLastPathComponent error:nil]
        sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
    NSString *runPrefix = [path.lastPathComponent.stringByDeletingPathExtension stringByAppendingString:@"-"];
    NSMutableArray<NSDictionary *> *videos = [NSMutableArray array];
    for (NSString *file in files) {
        NSString *filePath = [path.stringByDeletingLastPathComponent stringByAppendingPathComponent:file];
        if ([file hasPrefix:runPrefix] && [file.pathExtension isEqualToString:@"mp4"]) {
            // <run>-video.mp4, <run>-recording-1.mp4: <name>-<time>-video.mp4
            [videos addObject:@{@"file": file, @"path": filePath,
                                @"target": [NSString stringWithFormat:@"%@-%@-%@", name, stamp, [file substringFromIndex:runPrefix.length]]}];
            continue;
        }
        if (![file hasPrefix:shotPrefix] || ![file.pathExtension isEqualToString:@"jpg"]) continue;
        NSString *shotTarget = [NSString stringWithFormat:@"results/%@-%@-%@", name, stamp, [file substringFromIndex:shotPrefix.length - 5]];
        [uploads addObject:@{@"file": file, @"path": filePath, @"target": shotTarget}];
    }
    sendInTurn(uploads, 0, NO, token, name, ^{ sendVideos(videos, 0, nil, token, path, ^{
        NSData *data = [NSData dataWithContentsOfFile:path] ?: [@"== no results file\n" dataUsingEncoding:NSUTF8StringEncoding];
        send(requestFor(target, @"PUT", token), @{@"message": [@"results of " stringByAppendingString:name],
                                                  @"content": [data base64EncodedStringWithOptions:0]}, ^(NSInteger status, NSDictionary *json) {
            BOOL sent = status == 201 || status == 200;
            SGLog(@"test channel: results of %@ %@ (HTTP %ld)", name, sent ? @"uploaded" : @"not uploaded, to be sent again", (long)status);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (sent && [pendingRun()[@"file"] isEqualToString:path.lastPathComponent]) setPending(nil);
                sg_busy = NO;
            });
        });
    }); });
}

// Results not sent, sent: the first time with a note of what happened and the app's log from the run, then as they are.
// After kMaxTries they are given up on, so a run that can never be sent does not stop every run after it.
static void sendLeftover(NSString *token, NSDictionary *pending) {
    NSString *path = [resultsFolder() stringByAppendingPathComponent:pending[@"file"]];
    NSMutableDictionary *now = [pending mutableCopy];
    NSInteger tries = [pending[@"tries"] integerValue];
    if (tries >= kMaxTries) {
        SGLog(@"test channel: results of %@ not sent after %ld tries, given up", pending[@"name"], (long)tries);
        setPending(nil);
        sg_busy = NO;
        return;
    }
    if (![pending[@"noted"] boolValue]) {
        NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil] ?: @"";
        BOOL ended = [text containsString:@"\n== done"] || [text containsString:@"\n== failed at step"];
        NSDate *started = [pending[@"started"] isKindOfClass:NSDate.class] ? pending[@"started"] : [NSDate dateWithTimeIntervalSinceNow:-300];
        NSDate *quitAt = [pending[@"quitAt"] isKindOfClass:NSDate.class] ? pending[@"quitAt"] : nil;
        NSMutableString *note = [NSMutableString stringWithString:@"\n"];
        if ([pending[@"older"] boolValue])
            [note appendString:@"== sent by a later build: the build that ran this did not send it\n"];
        if (!ended && quitAt)
            [note appendString:@"== the app quit during the run, in the step above (crashed, or closed): sent when it was opened again\n"];
        else if (!ended)
            [note appendString:@"== the run did not end, and its results are sent as they are\n"];
        else
            [note appendString:@"== the run ended, but its results could not be sent then: sent again\n"];
        NSArray<NSString *> *lines = logLinesBetween([started dateByAddingTimeInterval:-1], quitAt ?: NSDate.date, kLogLines);
        [note appendFormat:@"== the app's log from the run's start%@, %lu line(s):\n", quitAt ? @" to the app's quitting" : @"", (unsigned long)lines.count];
        if (lines.count) [note appendFormat:@"%@\n", [lines componentsJoinedByString:@"\n"]];
        appendText(path, note);
        now[@"noted"] = @YES;
    }
    now[@"tries"] = @(tries + 1);
    setPending(now);
    SGLog(@"test channel: sending the results of %@ (try %ld)", pending[@"name"], (long)tries + 1);
    uploadResults(token, pending[@"name"] ?: pending[@"file"], path);
}

#pragma mark - a crash during a run, noted in its results

static char sg_crashPath[1024];
static struct sigaction sg_oldActions[NSIG];
static const int kCrashSignals[] = {SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGABRT, SIGFPE};
static NSUncaughtExceptionHandler *sg_oldExceptionHandler;
static volatile sig_atomic_t sg_crashNoted;

// Only what is safe in a signal handler: the note and the stack written to the file, the app's own handler put back,
// and the signal let go on to it.
static void crashSignal(int signal) {
    if (sg_crashPath[0] && !sg_crashNoted) {
        sg_crashNoted = 1;
        int fd = open(sg_crashPath, O_WRONLY | O_APPEND);
        if (fd >= 0) {
            char note[64] = "== the app crashed here: signal ";
            size_t at = strlen(note);
            if (signal >= 10) note[at++] = (char)('0' + signal / 10);
            note[at++] = (char)('0' + signal % 10);
            note[at++] = '\n';
            write(fd, note, at);
            void *frames[64];
            backtrace_symbols_fd(frames, backtrace(frames, 64), fd);
            close(fd);
        }
    }
    sigaction(signal, &sg_oldActions[signal], NULL);
    // Returning runs the faulting instruction again, now into the app's own handler; a raised signal is raised again.
    if (signal == SIGABRT || signal == SIGTRAP) raise(signal);
}

static void crashException(NSException *exception) {
    if (sg_crashPath[0]) {
        appendText(@(sg_crashPath), [NSString stringWithFormat:@"== the app crashed here: %@: %@\n%@\n", exception.name, exception.reason,
                                     [exception.callStackSymbols componentsJoinedByString:@"\n"]]);
        sg_crashNoted = 1;
    }
    if (sg_oldExceptionHandler) sg_oldExceptionHandler(exception);
}

static void noteCrashesIn(NSString *path) {
    strlcpy(sg_crashPath, path.fileSystemRepresentation, sizeof sg_crashPath);
    sg_crashNoted = 0;
    struct sigaction action = {0};
    action.sa_handler = crashSignal;
    sigemptyset(&action.sa_mask);
    for (size_t i = 0; i < sizeof kCrashSignals / sizeof *kCrashSignals; i++) sigaction(kCrashSignals[i], &action, &sg_oldActions[kCrashSignals[i]]);
    sg_oldExceptionHandler = NSGetUncaughtExceptionHandler();
    NSSetUncaughtExceptionHandler(crashException);
}

static void stopNotingCrashes(void) {
    for (size_t i = 0; i < sizeof kCrashSignals / sizeof *kCrashSignals; i++) sigaction(kCrashSignals[i], &sg_oldActions[kCrashSignals[i]], NULL);
    if (NSGetUncaughtExceptionHandler() == crashException) NSSetUncaughtExceptionHandler(sg_oldExceptionHandler);
    sg_crashPath[0] = 0;
}

#pragma mark - looking for runs

static void take(NSString *token, NSString *sha, NSDictionary *run);

static void look(void) {
    if (sg_busy || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    if (![NSUserDefaults.standardUserDefaults boolForKey:SGKeyUpdateTestBuilds]) return;
    NSString *token = SGTestChannelToken();
    if (!token) return;
    // Results not sent go first, and no new run is taken until they are.
    NSDictionary *leftover = leftoverRun();
    if (leftover) {
        static CFTimeInterval lastTry;
        if (lastTry && CACurrentMediaTime() - lastTry < kRetryEvery) return;
        lastTry = CACurrentMediaTime();
        sg_busy = YES;
        sendLeftover(token, leftover);
        return;
    }
    sg_busy = YES;
    send(requestFor(@"run.json", @"GET", token), nil, ^(NSInteger status, NSDictionary *json) {
        NSString *sha = [json[@"sha"] isKindOfClass:NSString.class] ? json[@"sha"] : nil;
        NSString *content = [json[@"content"] isKindOfClass:NSString.class] ? json[@"content"] : nil;
        if (status != 200 || !sha || !content) {
            static NSInteger lastStatus;
            if (status != 404 && status != lastStatus) SGLog(@"test channel: looking for a run, HTTP %ld", (long)status);
            lastStatus = status;
            dispatch_async(dispatch_get_main_queue(), ^{ sg_busy = NO; });
            return;
        }
        NSData *data = [[NSData alloc] initWithBase64EncodedString:content options:NSDataBase64DecodingIgnoreUnknownCharacters];
        id run = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        BOOL seen = [sha isEqualToString:[NSUserDefaults.standardUserDefaults stringForKey:kLastRunKey]];
        if (!seen && [run isKindOfClass:NSDictionary.class]) {
            // Asked first: Start takes it; Not now leaves it there for the next time the app comes to the front.
            dispatch_async(dispatch_get_main_queue(), ^{
                SGTestRunAsk(run, [@"github:" stringByAppendingString:sha], ^{
                    take(token, sha, run);
                }, ^{
                    sg_busy = NO;
                });
            });
            return;
        }
        // Run already, or unreadable: deleted there so the computer knows.
        send(requestFor(@"run.json", @"DELETE", token), @{@"message": @"taken by the phone", @"sha": sha}, ^(NSInteger deleted, NSDictionary *unused) {
            dispatch_async(dispatch_get_main_queue(), ^{ sg_busy = NO; });
        });
    });
}

// Started: taken from GitHub (deleted there, so the computer knows, and a run is never run twice), remembered until its
// results are sent, run, its results uploaded.
static void take(NSString *token, NSString *sha, NSDictionary *run) {
    [NSUserDefaults.standardUserDefaults setObject:sha forKey:kLastRunKey];
    NSString *name = [[run[@"id"] description] stringByReplacingOccurrencesOfString:@"/" withString:@"-"] ?: @"run";
    NSString *file = [name stringByAppendingPathExtension:@"txt"];
    setPending(@{@"file": file, @"name": name, @"started": NSDate.date});
    send(requestFor(@"run.json", @"DELETE", token), @{@"message": @"taken by the phone", @"sha": sha}, ^(NSInteger deleted, NSDictionary *unused) {
        [NSFileManager.defaultManager createDirectoryAtPath:resultsFolder() withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *path = [resultsFolder() stringByAppendingPathComponent:file];
        SGLog(@"test channel: run %@ taken from GitHub", name);
        dispatch_async(SGTestRunQueue(), ^{
            noteCrashesIn(path);
            SGTestRun(run, path);
            stopNotingCrashes();
            uploadResults(token, name, path);
        });
    });
}

__attribute__((constructor)) static void watchTheChannel(void) {
    sg_launched = NSDate.date;
    // A run remembered from before this launch: the app quit before its results were sent. When, is now (at the latest).
    NSDictionary *pending = pendingRun();
    if (pending && !pending[@"quitAt"]) {
        NSMutableDictionary *quit = [pending mutableCopy];
        quit[@"quitAt"] = sg_launched;
        setPending(quit);
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSTimer scheduledTimerWithTimeInterval:kLookEvery repeats:YES block:^(NSTimer *timer) { look(); }];
    });
}
