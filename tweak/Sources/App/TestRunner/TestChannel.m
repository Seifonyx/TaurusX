// The test runner's way in without the USB cable: a private GitHub repository (kRepo) the developer's computer puts a
// run in (run.json at its top) and reads the results from (results/). With Test builds on, a token set, and Spotify in
// front, the app looks for run.json every few seconds; a new one is deleted there (so the computer sees it was taken),
// run by the test runner (TestRunner.m), and its results file uploaded as results/<id>-<time>.txt.
//
// The token is a fine-grained GitHub token the phone's owner makes for that one repository (contents: read and write),
// pasted in Settings > About > Test channel token. It is kept in the Keychain, sent only to api.github.com for that
// repository, and never logged.
#import <Security/Security.h>
#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "App/About/About.h"
#import "TestRunner.h"

static NSString *const kRepo = @"Seifonyx/TaurusX-tests";
static NSString *const kKeychainService = @"spotifyglass.testchannel";
static NSString *const kKeychainAccount = @"github";
static NSString *const kLastRunKey = @"spotifyglass.testchannel.lastRun";
static const NSTimeInterval kLookEvery = 5;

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

static void uploadResults(NSString *token, NSString *name, NSString *path) {
    NSData *data = [NSData dataWithContentsOfFile:path] ?: [@"== no results file\n" dataUsingEncoding:NSUTF8StringEncoding];
    NSDateFormatter *format = [NSDateFormatter new];
    format.dateFormat = @"yyyyMMdd-HHmmss";
    format.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    format.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
    NSString *target = [NSString stringWithFormat:@"results/%@-%@.txt", name, [format stringFromDate:NSDate.date]];
    send(requestFor(target, @"PUT", token), @{@"message": [@"results of " stringByAppendingString:name],
                                              @"content": [data base64EncodedStringWithOptions:0]}, ^(NSInteger status, NSDictionary *json) {
        SGLog(@"test channel: results of %@ %@ (HTTP %ld)", name, status == 201 || status == 200 ? @"uploaded" : @"not uploaded", (long)status);
        dispatch_async(dispatch_get_main_queue(), ^{ sg_busy = NO; });
    });
}

static void take(NSString *token, NSString *sha, NSDictionary *run);

static void look(void) {
    if (sg_busy || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    if (![NSUserDefaults.standardUserDefaults boolForKey:SGKeyUpdateTestBuilds]) return;
    NSString *token = SGTestChannelToken();
    if (!token) return;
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

// Started: taken from GitHub (deleted there, so the computer knows, and a run is never run twice), run, its results
// uploaded.
static void take(NSString *token, NSString *sha, NSDictionary *run) {
    [NSUserDefaults.standardUserDefaults setObject:sha forKey:kLastRunKey];
    send(requestFor(@"run.json", @"DELETE", token), @{@"message": @"taken by the phone", @"sha": sha}, ^(NSInteger deleted, NSDictionary *unused) {
        NSString *name = [[run[@"id"] description] stringByReplacingOccurrencesOfString:@"/" withString:@"-"] ?: @"run";
        NSString *folder = [SGTestRunFolder() stringByAppendingPathComponent:@"test-results"];
        [NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *path = [folder stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"txt"]];
        SGLog(@"test channel: run %@ taken from GitHub", name);
        dispatch_async(SGTestRunQueue(), ^{
            SGTestRun(run, path);
            uploadResults(token, name, path);
        });
    });
}

__attribute__((constructor)) static void watchTheChannel(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSTimer scheduledTimerWithTimeInterval:kLookEvery repeats:YES block:^(NSTimer *timer) { look(); }];
    });
}
