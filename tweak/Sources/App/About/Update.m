// GitHub Releases for TaurusX, the personal build. The settings page checks quietly when it opens and caches the
// result; a newer release is installed from there, file by file: spotifyglass.dylib (this) and TaurusFixes.dylib,
// put in place of the loaded ones, so an update needs no IPA and no Files app.
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "About.h"
#import "Relaunch.h"

static NSString *const kGitHubURL = @"https://api.github.com/repos/Seifonyx/TaurusX/releases?per_page=20";
NSString *const SGUpdateCheckedNotification = @"spotifyglass.update.checked.notification";

static NSString *const kLatestRelease = @"spotifyglass.update.taurus.latest";
NSString *const SGKeyUpdateTestBuilds = @"spotifyglass.update.testBuilds";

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
    release.tweakURL = stringOr(stored[@"tweak"], nil);
    release.notes = stringOr(stored[@"notes"], nil);
    return release;
}

NSString *SGUpdateVersion(void) {
    NSString *version = SGUpdateNewestRelease().version;
    return version.length && isNewer(version, @(SG_VERSION)) ? version : nil;
}

#pragma mark - the check

// Ignore drafts and pre-releases (every build is published as a pre-release, a test build, until it is confirmed on a
// device and made a release; with Test builds on, those are found too); compare stable tags rather than trusting API
// ordering.
static NSDictionary *latestReleaseFrom(NSData *data) {
    BOOL testBuilds = [NSUserDefaults.standardUserDefaults boolForKey:SGKeyUpdateTestBuilds];
    id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
    if (![json isKindOfClass:NSArray.class]) return nil;
    NSDictionary *latest = nil;
    for (id item in (NSArray *)json) {
        if (![item isKindOfClass:NSDictionary.class]) continue;
        NSDictionary *release = item;
        if ([release[@"draft"] boolValue] || ([release[@"prerelease"] boolValue] && !testBuilds)) continue;
        NSString *tag = stringOr(release[@"tag_name"], nil);
        if (!tag.length) continue;
        NSString *version = [tag hasPrefix:@"v"] ? [tag substringFromIndex:1] : tag;
        if (!latest || isNewer(version, latest[@"version"])) {
            NSMutableDictionary *found = [@{@"version": version, @"url": stringOr(release[@"html_url"], @""),
                                            @"notes": stringOr(release[@"body"], @"")} mutableCopy];
            for (NSDictionary *asset in [release[@"assets"] isKindOfClass:NSArray.class] ? release[@"assets"] : @[]) {
                if (![asset isKindOfClass:NSDictionary.class]) continue;
                NSString *name = stringOr(asset[@"name"], @""), *link = stringOr(asset[@"browser_download_url"], nil);
                if (!link.length) continue;
                if ([name isEqualToString:@"spotifyglass.dylib"]) found[@"dylib"] = link;
                else if ([name isEqualToString:@"TaurusX.dylib"]) found[@"tweak"] = link;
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

// The file this library was loaded from: TaurusX.dylib in the Tweaks folder, or spotifyglass.dylib in the app.
static NSString *ownPath(void) {
    Dl_info info;
    return dladdr((const void *)&SGUpdateInstall, &info) && info.dli_fname ? @(info.dli_fname) : nil;
}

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

// Calls back on the main queue with the bytes, or why not. The task is handed back so its progress can be shown.
static NSURLSessionDataTask *download(NSString *link, void (^done)(NSData *data, NSString *problem)) {
    NSURL *url = link.length ? [NSURL URLWithString:link] : nil;
    if (!url) {
        done(nil, nil);
        return nil;
    }
    NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    configuration.timeoutIntervalForRequest = 30;
    NSURLSessionDataTask *task = [[NSURLSession sessionWithConfiguration:configuration] dataTaskWithURL:url
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        NSString *problem = error ? error.localizedDescription
                          : status != 200 ? [NSString stringWithFormat:@"HTTP %ld", (long)status]
                          : !looksLikeLibrary(data) ? @"the download is not a library" : nil;
        dispatch_async(dispatch_get_main_queue(), ^{ done(problem ? nil : data, problem); });
    }];
    [task resume];
    return task;
}

// The release notes as plain lines: Markdown's headings, list marks and emphasis dropped, list items as bullets.
static NSString *plainNotes(NSString *markdown) {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    for (NSString *raw in [markdown componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *line = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (!line.length) {
            if (lines.count && [lines.lastObject length]) [lines addObject:@""];
            continue;
        }
        while ([line hasPrefix:@"#"]) line = [[line substringFromIndex:1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if ([line hasPrefix:@"- "] || [line hasPrefix:@"* "]) line = [@"• " stringByAppendingString:[line substringFromIndex:2]];
        line = [[line stringByReplacingOccurrencesOfString:@"**" withString:@""] stringByReplacingOccurrencesOfString:@"`" withString:@""];
        [lines addObject:line];
    }
    while (lines.count && ![lines.lastObject length]) [lines removeLastObject];
    return [lines componentsJoinedByString:@"\n"];
}

@interface SGUpdateSheet : UIViewController
@end

@implementation SGUpdateSheet {
    SGUpdateRelease *_release;
    UIScrollView *_scroll;
    UIView *_mark;
    UILabel *_kicker, *_name, *_current, *_whatsNew, *_notes, *_status, *_footnote;
    UIProgressView *_bar;
    UIButton *_install, *_later;
    NSTimer *_poll;
    NSURLSessionDataTask *_task;
    BOOL _installed, _busy, _signNote, _toList;
    NSArray<NSString *> *_signPaths;   // the libraries just put in place, for LiveContainer to sign
}

- (instancetype)initWithRelease:(SGUpdateRelease *)release {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    _release = release;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    return self;
}

static UILabel *sheetLabel(UIFont *font, UIColor *color) {
    UILabel *label = [UILabel new];
    label.font = font;
    label.textColor = color;
    label.numberOfLines = 0;
    return label;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    UIColor *accent = SGGreen();
    self.view.backgroundColor = SGCardBackground();
    _scroll = [UIScrollView new];
    _scroll.alwaysBounceVertical = YES;
    [self.view addSubview:_scroll];
    _mark = [UIView new];
    _mark.backgroundColor = accent;
    _mark.layer.cornerRadius = 15;
    _mark.layer.cornerCurve = kCACornerCurveContinuous;
    UIImageView *glyph = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"music.quarternote.3"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:26 weight:UIImageSymbolWeightBold]]];
    glyph.tintColor = SGOnAccent();
    glyph.contentMode = UIViewContentModeCenter;
    glyph.tag = 1;
    [_mark addSubview:glyph];
    _kicker = sheetLabel([UIFont systemFontOfSize:13 weight:UIFontWeightSemibold], accent);
    _kicker.text = @"Update available";
    _name = sheetLabel([UIFont systemFontOfSize:22 weight:UIFontWeightHeavy], UIColor.whiteColor);
    _name.text = [@"TaurusX " stringByAppendingString:_release.version ?: @""];
    _current = sheetLabel(SGSubtitleFont(), SGGrey());
    _current.text = [@"You have " stringByAppendingString:@(SG_VERSION)];
    _whatsNew = sheetLabel([UIFont systemFontOfSize:15 weight:UIFontWeightBold], UIColor.whiteColor);
    _whatsNew.text = @"What's new";
    _notes = sheetLabel([UIFont systemFontOfSize:14], [UIColor colorWithWhite:0.82 alpha:1]);
    NSString *notes = plainNotes(_release.notes ?: @"");
    _notes.text = notes.length ? notes : @"No notes came with this release.";
    _status = sheetLabel([UIFont systemFontOfSize:12], SGGrey());
    _bar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    _bar.progressTintColor = accent;
    _bar.trackTintColor = [UIColor colorWithWhite:1 alpha:0.1];
    _bar.hidden = YES;
    _status.hidden = YES;
    _install = [UIButton buttonWithType:UIButtonTypeSystem];
    _install.backgroundColor = accent;
    _install.layer.cornerRadius = 16;
    _install.layer.cornerCurve = kCACornerCurveContinuous;
    _install.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightBold];
    [_install setTitleColor:SGOnAccent() forState:UIControlStateNormal];
    [_install setTitle:@"Install" forState:UIControlStateNormal];
    [_install addTarget:self action:@selector(installTapped) forControlEvents:UIControlEventTouchUpInside];
    _later = [UIButton buttonWithType:UIButtonTypeSystem];
    _later.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    [_later setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [_later setTitle:@"Later" forState:UIControlStateNormal];
    [_later addTarget:self action:@selector(laterTapped) forControlEvents:UIControlEventTouchUpInside];
    _footnote = sheetLabel([UIFont systemFontOfSize:12], SGGrey());
    _footnote.textAlignment = NSTextAlignmentCenter;
    _footnote.text = @"Your current version is kept as a backup beside the new one.";
    for (UIView *view in @[_mark, _kicker, _name, _current, _whatsNew, _notes, _status, _bar, _install, _later, _footnote])
        [_scroll addSubview:view];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = self.view.bounds.size.width, side = 20, inner = width - 2 * side;
    _scroll.frame = self.view.bounds;
    CGFloat y = 28;
    _mark.frame = CGRectMake(side, y, 60, 60);
    [_mark viewWithTag:1].frame = _mark.bounds;
    CGFloat textX = side + 74, textWidth = width - side - textX;
    _kicker.frame = CGRectMake(textX, y + 4, textWidth, 16);
    _name.frame = CGRectMake(textX, y + 20, textWidth, 28);
    _current.frame = CGRectMake(textX, y + 46, textWidth, 16);
    y += 60 + 24;
    _whatsNew.frame = CGRectMake(side, y, inner, 20);
    y += 20 + 8;
    CGFloat notesHeight = ceil([_notes sizeThatFits:CGSizeMake(inner, CGFLOAT_MAX)].height);
    _notes.frame = CGRectMake(side, y, inner, notesHeight);
    y += notesHeight + 22;
    if (!_bar.hidden) {
        _status.frame = CGRectMake(side, y, inner, 16);
        _bar.frame = CGRectMake(side, y + 22, inner, 6);
        y += 22 + 6 + 20;
    }
    _install.frame = CGRectMake(side, y, inner, 52);
    y += 52 + 8;
    _later.frame = CGRectMake(side, y, inner, 44);
    y += 44 + 8;
    CGFloat footHeight = ceil([_footnote sizeThatFits:CGSizeMake(inner, CGFLOAT_MAX)].height);
    _footnote.frame = CGRectMake(side, y, inner, footHeight);
    y += footHeight + 24;
    _scroll.contentSize = CGSizeMake(width, y);
}

- (void)laterTapped {
    [_task cancel];
    [_poll invalidate];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)showStatus:(NSString *)text progress:(float)progress {
    _bar.hidden = NO;
    _status.hidden = NO;
    _status.text = text;
    [_bar setProgress:progress animated:YES];
    [self.view setNeedsLayout];
}

- (void)fail:(NSString *)why {
    _busy = NO;
    [_poll invalidate];
    _status.textColor = SGRed();
    [self showStatus:why progress:0];
    _install.enabled = YES;
    [_install setTitle:@"Try again" forState:UIControlStateNormal];
}

- (void)installTapped {
    if (_installed) {
        if (_toList && SGRelaunchToList()) return;
        exit(0);
    }
    if (_busy) return;
    // Run from the Tweaks folder, the library is TaurusX.dylib, which LiveContainer signs again by itself at the next
    // launch; run from inside the app (spotifyglass.dylib) it is replaced there, and needs a Force Sign.
    NSString *own = ownPath(), *fixesPath = loadedPath(@"TaurusFixes.dylib");
    BOOL asTweak = [own.lastPathComponent isEqualToString:@"TaurusX.dylib"];
    NSString *link = asTweak ? (_release.tweakURL ?: _release.dylibURL) : _release.dylibURL;
    if (!link.length || !own) {
        SGLog(@"update: nothing to install (release file %@, loaded from %@)", link ?: @"none", own ?: @"nowhere");
        if (_release.url.length) SGOpenURL(_release.url);
        return;
    }
    _busy = YES;
    _install.enabled = NO;
    _status.textColor = SGGrey();
    [self showStatus:@"Downloading…" progress:0];
    SGLog(@"update: installing %@ over %s", _release.version, SG_VERSION);
    __weak SGUpdateSheet *weakSelf = self;
    _signNote = !asTweak;
    _task = download(link, ^(NSData *dylib, NSString *problem) {
        SGUpdateSheet *sheet = weakSelf;
        if (!sheet) return;
        if (!dylib) {
            [sheet fail:[NSString stringWithFormat:@"The download failed: %@.", problem ?: @"no file"]];
            return;
        }
        [sheet showStatus:@"Installing…" progress:0.95f];
        void (^finish)(NSData *) = ^(NSData *fixes) {
            NSString *failed = replaceFile(own, dylib);
            if (failed) {
                SGLog(@"update: could not replace %@: %@", own, failed);
                [sheet fail:[NSString stringWithFormat:@"TaurusX could not be put in place: %@.", failed]];
                return;
            }
            NSString *fixesFailed = fixes && fixesPath ? replaceFile(fixesPath, fixes) : nil;
            if (fixesFailed) SGLog(@"update: TaurusFixes not replaced: %@", fixesFailed);
            SGLog(@"update: %@ installed%@", sheet->_release.version, fixes && !fixesFailed ? @", with TaurusFixes" : @"");
            sheet->_signPaths = fixes && !fixesFailed ? @[own, fixesPath] : @[own];
            [sheet installed];
        };
        if (!fixesPath || !sheet->_release.fixesURL.length) {
            finish(nil);
            return;
        }
        download(sheet->_release.fixesURL, ^(NSData *fixes, NSString *fixesProblem) {
            if (!fixes) SGLog(@"update: TaurusFixes did not download: %@", fixesProblem ?: @"no file");
            finish(fixes);
        });
    });
    _poll = [NSTimer scheduledTimerWithTimeInterval:0.15 repeats:YES block:^(NSTimer *timer) {
        SGUpdateSheet *sheet = weakSelf;
        if (!sheet) {
            [timer invalidate];
            return;
        }
        NSURLSessionDataTask *task = sheet->_task;
        if (!task || task.state != NSURLSessionTaskStateRunning) return;
        int64_t expected = task.countOfBytesExpectedToReceive;
        if (expected <= 0) return;
        float done = (float)task.countOfBytesReceived / (float)expected;
        [sheet showStatus:[NSString stringWithFormat:@"Downloading… %d%%", (int)lroundf(done * 100)] progress:done * 0.9f];
    }];
}

- (void)installed {
    _busy = NO;
    _installed = YES;
    [_poll invalidate];
    _kicker.text = @"Installed";
    // From the Tweaks folder the new libraries are signed here, with LiveContainer's own signer, and Spotify is opened
    // again straight away. LiveContainer's restart goes straight into the app without the signing its list does, and
    // a library left unsigned was refused ("Failed to load tweaks ... code signature invalid"). Where it cannot be
    // signed here, Spotify goes back to LiveContainer's list, whose opening of it signs them. Inside the app it needs
    // a Force Sign first, which only the user can do; outside LiveContainer nothing can open the app again.
    if (!_signNote && SGCanRelaunch()) {
        [self showStatus:@"Installed. Signing…" progress:1];
        _install.enabled = NO;
        [_install setTitle:@"Signing…" forState:UIControlStateNormal];
        __weak SGUpdateSheet *weakSelf = self;
        SGSignForLiveContainer(_signPaths ?: @[], ^(BOOL ok, NSString *why) {
            SGUpdateSheet *sheet = weakSelf;
            if (!sheet) return;
            if (ok) {
                SGLog(@"update: signed %lu libraries, restarting through LiveContainer (%@)",
                      (unsigned long)sheet->_signPaths.count, SGRelaunchURL().absoluteString);
                [sheet showStatus:@"Installed. Restarting Spotify…" progress:1];
                [sheet->_install setTitle:@"Restarting…" forState:UIControlStateNormal];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    if (SGRelaunch()) return;
                    SGLog(@"update: LiveContainer did not restart Spotify");
                    [sheet offerList];
                });
                return;
            }
            SGLog(@"update: not signed here (%@), Spotify goes back to LiveContainer's list", why);
            [sheet offerList];
        });
        return;
    }
    [self showStatus:_signNote ? @"Installed. Force Sign Spotify in LiveContainer, then open it again."
                                : @"Installed. LiveContainer signs it as Spotify opens again." progress:1];
    _install.enabled = YES;
    [_install setTitle:@"Close Spotify" forState:UIControlStateNormal];
}
// Opened from LiveContainer's list, Spotify has its new libraries signed on the way in.
- (void)offerList {
    _toList = YES;
    [self showStatus:@"Installed. Open Spotify from LiveContainer's list to finish: it signs the update there." progress:1];
    _install.enabled = YES;
    [_install setTitle:@"Open LiveContainer" forState:UIControlStateNormal];
}
@end

void SGUpdateInstall(void) {
    SGUpdateRelease *release = SGUpdateNewestRelease();
    if (!release.version.length) return;
    SGUpdateSheet *sheet = [[SGUpdateSheet alloc] initWithRelease:release];
    sheet.modalPresentationStyle = UIModalPresentationPageSheet;
    UISheetPresentationController *presentation = sheet.sheetPresentationController;
    presentation.detents = @[UISheetPresentationControllerDetent.mediumDetent, UISheetPresentationControllerDetent.largeDetent];
    presentation.prefersGrabberVisible = YES;
    presentation.preferredCornerRadius = 28;
    [SGTopController() presentViewController:sheet animated:YES completion:nil];
}

#pragma mark - signing the Tweaks folder again

// Signs `paths` with LiveContainer's signer and opens Spotify again; where they cannot be signed here, says why and
// offers LiveContainer's list, whose opening of Spotify signs them.
void SGSignTweaksAndRestart(NSArray<NSString *> *paths) {
    UIAlertController *working = [UIAlertController alertControllerWithTitle:@"Signing…"
        message:[NSString stringWithFormat:@"%lu %@ with LiveContainer's certificate", (unsigned long)paths.count,
                 paths.count == 1 ? @"library" : @"libraries"] preferredStyle:UIAlertControllerStyleAlert];
    UIViewController *top = SGTopController();
    [top presentViewController:working animated:YES completion:nil];
    SGSignForLiveContainer(paths, ^(BOOL ok, NSString *why) {
        SGLog(@"tweaks: %lu signed again here: %@", (unsigned long)paths.count, ok ? @"done, restarting" : why);
        [working dismissViewControllerAnimated:YES completion:^{
            if (ok && SGRelaunch()) return;
            UIAlertController *failed = [UIAlertController alertControllerWithTitle:@"Not signed"
                message:[NSString stringWithFormat:@"%@. Open Spotify from LiveContainer's list instead: it signs them as Spotify opens.",
                         ok ? @"LiveContainer did not restart Spotify" : why]
                preferredStyle:UIAlertControllerStyleAlert];
            [failed addAction:[UIAlertAction actionWithTitle:@"Open LiveContainer" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                if (!SGRelaunchToList()) exit(0);
            }]];
            [failed addAction:[UIAlertAction actionWithTitle:@"Not now" style:UIAlertActionStyleCancel handler:nil]];
            [SGTopController() presentViewController:failed animated:YES completion:nil];
        }];
    });
}

// Once a launch: a library of the Tweaks folder that did not load (LiveContainer refused it unsigned, "Failed to load
// tweaks") is offered to be signed here and Spotify opened again.
void SGOfferTweakRepairOnce(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!SGCanRelaunch()) return;
            NSArray<NSString *> *unloaded = SGTweakLibraries(YES);
            if (!unloaded.count) return;
            NSMutableArray<NSString *> *names = [NSMutableArray array];
            for (NSString *path in unloaded) [names addObject:path.lastPathComponent];
            SGLog(@"tweaks: not loaded: %@", [names componentsJoinedByString:@", "]);
            UIAlertController *offer = [UIAlertController alertControllerWithTitle:@"Not everything loaded"
                message:[NSString stringWithFormat:@"%@ did not load: it is not signed for LiveContainer yet. Sign it now and open Spotify again?",
                         [names componentsJoinedByString:@", "]]
                preferredStyle:UIAlertControllerStyleAlert];
            [offer addAction:[UIAlertAction actionWithTitle:@"Sign and restart" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                SGSignTweaksAndRestart(unloaded);
            }]];
            [offer addAction:[UIAlertAction actionWithTitle:@"Not now" style:UIAlertActionStyleCancel handler:nil]];
            [SGTopController() presentViewController:offer animated:YES completion:nil];
        });
    });
}
