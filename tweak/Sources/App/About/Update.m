// GitHub Releases for TaurusX, the personal build. The settings page checks quietly when it opens and caches the
// result; a newer release is installed from there, file by file: spotifyglass.dylib (this) and TaurusFixes.dylib,
// put in place of the loaded ones, so an update needs no IPA and no Files app.
#import <mach-o/dyld.h>
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "About.h"

static NSString *const kGitHubURL = @"https://api.github.com/repos/Seifonyx/TaurusX/releases?per_page=20";
NSString *const SGUpdateCheckedNotification = @"spotifyglass.update.checked.notification";

static NSString *const kLatestRelease = @"spotifyglass.update.taurus.latest";

static BOOL sg_running;

@implementation SGUpdateRelease
@end

// "0.14.1" against "0.15": the numbers position by position, a missing one counting zero.
static BOOL isNewer(NSString *candidate, NSString *current) {
    NSArray<NSString *> *left = [candidate componentsSeparatedByString:@"."];
    NSArray<NSString *> *right = [current componentsSeparatedByString:@"."];
    for (NSUInteger i = 0; i < MAX(left.count, right.count); i++) {
        NSInteger a = i < left.count ? left[i].integerValue : 0;
        NSInteger b = i < right.count ? right[i].integerValue : 0;
        if (a != b) return a > b;
    }
    return NO;
}

static NSString *stringOr(id value, NSString *fallback) {
    return [value isKindOfClass:NSString.class] ? value : fallback;
}

#pragma mark - latest release

SGUpdateRelease *SGUpdateNewestRelease(void) {
    NSDictionary *stored = [NSUserDefaults.standardUserDefaults dictionaryForKey:kLatestRelease];
    NSString *version = stringOr(stored[@"version"], nil);
    if (!version.length) return nil;
    SGUpdateRelease *release = [SGUpdateRelease new];
    release.version = version;
    release.url = stringOr(stored[@"url"], nil);
    release.dylibURL = stringOr(stored[@"dylib"], nil);
    release.fixesURL = stringOr(stored[@"fixes"], nil);
    return release;
}

NSString *SGUpdateVersion(void) {
    NSString *version = SGUpdateNewestRelease().version;
    return version.length && isNewer(version, @(SG_VERSION)) ? version : nil;
}

#pragma mark - the check

// Ignore drafts and pre-releases; compare stable tags rather than trusting API ordering.
static NSDictionary *latestReleaseFrom(NSData *data) {
    id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
    if (![json isKindOfClass:NSArray.class]) return nil;
    NSDictionary *latest = nil;
    for (id item in (NSArray *)json) {
        if (![item isKindOfClass:NSDictionary.class]) continue;
        NSDictionary *release = item;
        if ([release[@"draft"] boolValue] || [release[@"prerelease"] boolValue]) continue;
        NSString *tag = stringOr(release[@"tag_name"], nil);
        if (!tag.length) continue;
        NSString *version = [tag hasPrefix:@"v"] ? [tag substringFromIndex:1] : tag;
        if (!latest || isNewer(version, latest[@"version"])) {
            NSMutableDictionary *found = [@{@"version": version, @"url": stringOr(release[@"html_url"], @"")} mutableCopy];
            for (NSDictionary *asset in [release[@"assets"] isKindOfClass:NSArray.class] ? release[@"assets"] : @[]) {
                if (![asset isKindOfClass:NSDictionary.class]) continue;
                NSString *name = stringOr(asset[@"name"], @""), *link = stringOr(asset[@"browser_download_url"], nil);
                if (!link.length) continue;
                if ([name isEqualToString:@"spotifyglass.dylib"]) found[@"dylib"] = link;
                else if ([name isEqualToString:@"TaurusFixes.dylib"]) found[@"fixes"] = link;
            }
            latest = found;
        }
    }
    return latest ?: @{};
}

static void ask(NSString *url, void (^done)(NSDictionary *release, NSInteger status, NSError *error)) {
    NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    configuration.timeoutIntervalForRequest = 10;
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]
                                                           cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                       timeoutInterval:10];
    [request setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    NSURLSessionDataTask *task = [[NSURLSession sessionWithConfiguration:configuration]
        dataTaskWithRequest:request
          completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
                done(status == 200 ? latestReleaseFrom(data) : nil, status, error);
    }];
    [task resume];
}

void SGCheckForUpdate(void) {
    if (sg_running) return;
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;

    sg_running = YES;
    void (^finish)(NSDictionary *, NSInteger, NSError *) = ^(NSDictionary *release, NSInteger status, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            sg_running = NO;
            if (!release) {
                SGLog(@"update check failed: HTTP %ld, %@", (long)status,
                      error.localizedDescription ?: @"no release in the reply");
            } else {
                [store setObject:release forKey:kLatestRelease];
                SGLog(@"update check: the newest is %@, this build is %s", release[@"version"] ?: @"none", SG_VERSION);
            }
            [NSNotificationCenter.defaultCenter postNotificationName:SGUpdateCheckedNotification object:nil];
        });
    };
    SGLog(@"update check: asking TaurusX GitHub Releases");
    ask(kGitHubURL, finish);
}

#pragma mark - install

// The file a loaded image came from, by the end of its path; nil when none is loaded.
static NSString *loadedPath(NSString *name) {
    NSString *suffix = [@"/" stringByAppendingString:name];
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *path = _dyld_get_image_name(i);
        if (path && [@(path) hasSuffix:suffix]) return @(path);
    }
    return nil;
}

// A Mach-O library and not, say, an error page: thin arm64 or fat, and of a believable size.
static BOOL looksLikeLibrary(NSData *data) {
    if (data.length < 16 * 1024) return NO;
    uint32_t magic = 0;
    [data getBytes:&magic length:4];
    return magic == 0xFEEDFACF || magic == 0xBEBAFECA || magic == 0xCAFEBABE;
}

// Puts `data` where `path` is, the old file kept beside it as .bak; nil when done, else why not.
static NSString *replaceFile(NSString *path, NSData *data) {
    NSFileManager *files = NSFileManager.defaultManager;
    NSString *fresh = [path stringByAppendingString:@".new"], *backup = [path stringByAppendingString:@".bak"];
    NSError *error = nil;
    [files removeItemAtPath:fresh error:nil];
    if (![data writeToFile:fresh options:NSDataWritingAtomic error:&error]) return error.localizedDescription;
    [files removeItemAtPath:backup error:nil];
    if (![files moveItemAtPath:path toPath:backup error:&error]) {
        [files removeItemAtPath:fresh error:nil];
        return error.localizedDescription;
    }
    if (![files moveItemAtPath:fresh toPath:path error:&error]) {
        [files moveItemAtPath:backup toPath:path error:nil];
        return error.localizedDescription;
    }
    return nil;
}

static void download(NSString *link, void (^done)(NSData *data, NSString *problem)) {
    NSURL *url = link.length ? [NSURL URLWithString:link] : nil;
    if (!url) {
        done(nil, nil);
        return;
    }
    NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    configuration.timeoutIntervalForRequest = 30;
    [[[NSURLSession sessionWithConfiguration:configuration] dataTaskWithURL:url
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        NSString *problem = error ? error.localizedDescription
                          : status != 200 ? [NSString stringWithFormat:@"HTTP %ld", (long)status]
                          : !looksLikeLibrary(data) ? @"the download is not a library" : nil;
        dispatch_async(dispatch_get_main_queue(), ^{ done(problem ? nil : data, problem); });
    }] resume];
}

static void showOutcome(UIAlertController *progress, NSString *title, NSString *message, BOOL offerRestart) {
    void (^show)(void) = ^{
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message
                                                                preferredStyle:UIAlertControllerStyleAlert];
        if (offerRestart) {
            [alert addAction:[UIAlertAction actionWithTitle:@"Close Spotify" style:UIAlertActionStyleDestructive
                                                    handler:^(UIAlertAction *action) { exit(0); }]];
            [alert addAction:[UIAlertAction actionWithTitle:@"Later" style:UIAlertActionStyleCancel handler:nil]];
        } else {
            [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
        }
        [SGTopController() presentViewController:alert animated:YES completion:nil];
    };
    if (progress.presentingViewController) [progress dismissViewControllerAnimated:YES completion:show];
    else show();
}

void SGUpdateInstall(void) {
    SGUpdateRelease *release = SGUpdateNewestRelease();
    NSString *ownPath = loadedPath(@"spotifyglass.dylib"), *fixesPath = loadedPath(@"TaurusFixes.dylib");
    if (!release.dylibURL.length || !ownPath) {
        SGLog(@"update: nothing to install (release file %@, loaded from %@)", release.dylibURL ?: @"none", ownPath ?: @"nowhere");
        if (release.url.length) SGOpenURL(release.url);
        return;
    }
    UIAlertController *progress = [UIAlertController alertControllerWithTitle:@"Updating TaurusX"
        message:[NSString stringWithFormat:@"Downloading %@…", release.version] preferredStyle:UIAlertControllerStyleAlert];
    [SGTopController() presentViewController:progress animated:YES completion:nil];
    SGLog(@"update: installing %@ over %s", release.version, SG_VERSION);
    download(release.dylibURL, ^(NSData *dylib, NSString *problem) {
        if (!dylib) {
            showOutcome(progress, @"Update failed", [NSString stringWithFormat:@"TaurusX did not download: %@.", problem ?: @"no file"], NO);
            return;
        }
        // TaurusFixes goes along when it is loaded and the release carries it; Taurus is installed either way.
        void (^finish)(NSData *) = ^(NSData *fixes) {
            NSString *failed = replaceFile(ownPath, dylib);
            if (failed) {
                SGLog(@"update: could not replace %@: %@", ownPath, failed);
                showOutcome(progress, @"Update failed", [NSString stringWithFormat:@"TaurusX could not be put in place: %@.", failed], NO);
                return;
            }
            NSString *fixesFailed = fixes && fixesPath ? replaceFile(fixesPath, fixes) : nil;
            if (fixesFailed) SGLog(@"update: TaurusFixes not replaced: %@", fixesFailed);
            SGLog(@"update: %@ installed%@", release.version, fixes && !fixesFailed ? @", with TaurusFixes" : @"");
            showOutcome(progress, [NSString stringWithFormat:@"TaurusX %@ installed", release.version],
                        @"It takes effect when Spotify opens again. The previous version is kept as a .bak file beside it.", YES);
        };
        if (!fixesPath || !release.fixesURL.length) {
            finish(nil);
            return;
        }
        download(release.fixesURL, ^(NSData *fixes, NSString *fixesProblem) {
            if (!fixes) SGLog(@"update: TaurusFixes did not download: %@", fixesProblem ?: @"no file");
            finish(fixes);
        });
    });
}
