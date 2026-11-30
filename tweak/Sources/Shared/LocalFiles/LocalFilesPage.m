#import <AVFoundation/AVFoundation.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "LocalFiles.h"
#import "LocalLyrics.h"
#import "LocalMatch.h"

@interface SGScannedLocalSong : NSObject
@property (nonatomic, copy) NSString *path, *filename, *title, *artist, *album, *uri;
@property (nonatomic) NSInteger seconds;
@end

@implementation SGScannedLocalSong
@end

static NSString *formEncodeLocalPart(NSString *text) {
    if (!text.length) return @"";
    NSMutableCharacterSet *allowed = [NSCharacterSet.alphanumericCharacterSet mutableCopy];
    [allowed addCharactersInString:@"-._* "];
    NSString *enc = [text stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: text;
    return [enc stringByReplacingOccurrencesOfString:@" " withString:@"+"];
}

static NSArray<SGScannedLocalSong *> *scanDocumentsSongs(void) {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    if (!docs.length) return @[];
    NSDirectoryEnumerator *enumerator = [NSFileManager.defaultManager enumeratorAtPath:docs];
    NSSet<NSString *> *audioExts = [NSSet setWithObjects:@"mp3", @"m4a", @"flac", @"wav", @"aac", @"ogg", @"alac", nil];
    NSMutableArray<SGScannedLocalSong *> *songs = [NSMutableArray array];

    for (NSString *rel in enumerator) {
        if ([rel hasPrefix:@"spoti.pw/"] || [rel hasPrefix:@"."]) continue;
        NSString *ext = rel.pathExtension.lowercaseString;
        if (![audioExts containsObject:ext]) continue;
        NSString *fullPath = [docs stringByAppendingPathComponent:rel];
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:fullPath] options:nil];
        NSString *title = nil, *artist = nil, *album = nil;
        for (AVMetadataItem *item in asset.commonMetadata) {
            if ([item.commonKey isEqualToString:AVMetadataCommonKeyTitle]) title = item.stringValue;
            else if ([item.commonKey isEqualToString:AVMetadataCommonKeyArtist]) artist = item.stringValue;
            else if ([item.commonKey isEqualToString:AVMetadataCommonKeyAlbumName]) album = item.stringValue;
        }
        NSString *base = rel.lastPathComponent.stringByDeletingPathExtension;
        if (!title.length) {
            NSRange dash = [base rangeOfString:@" - "];
            if (dash.location != NSNotFound) {
                if (!artist.length) artist = [base substringToIndex:dash.location];
                title = [base substringFromIndex:NSMaxRange(dash)];
            } else {
                title = base;
            }
        }
        CMTime dur = asset.duration;
        NSInteger secs = CMTIME_IS_NUMERIC(dur) ? MAX(0, (NSInteger)llround(CMTimeGetSeconds(dur))) : 0;
        NSString *uri = [NSString stringWithFormat:@"spotify:local:%@:%@:%@:%ld",
                         formEncodeLocalPart(artist ?: @""),
                         formEncodeLocalPart(album ?: @""),
                         formEncodeLocalPart(title ?: base),
                         (long)secs];
        NSDictionary *info = SGLocalFileInfo(uri);
        SGScannedLocalSong *song = [SGScannedLocalSong new];
        song.path = fullPath;
        song.filename = rel.lastPathComponent;
        song.uri = uri;
        song.title = info[@"title"] ?: title ?: base;
        song.artist = info[@"artist"] ?: artist ?: @"Unknown Artist";
        song.album = info[@"album"] ?: album ?: @"";
        song.seconds = secs;
        [songs addObject:song];
    }
    [songs sortUsingComparator:^NSComparisonResult(SGScannedLocalSong *a, SGScannedLocalSong *b) {
        return [a.title localizedCaseInsensitiveCompare:b.title];
    }];
    return songs;
}

// A song with no artist or album of its own (or of the user's) is one to tag.
static BOOL untagged(SGScannedLocalSong *song) {
    NSDictionary *tags = SGLocalFileInfo(song.uri);
    return ![tags[@"artist"] length] || ![tags[@"album"] length];
}

// Every untagged song looked up in turn; only a near-certain match (names close, length within 3 s) is applied, with
// its cover, and the rest are left for the user to pick in Find info online. One request at a time, as the catalog
// asks of its callers.
static void tagUntagged(NSArray<SGScannedLocalSong *> *songs, UIViewController *page) {
    NSMutableArray<SGScannedLocalSong *> *queue = [NSMutableArray array];
    for (SGScannedLocalSong *song in songs) if (untagged(song)) [queue addObject:song];
    if (!queue.count) {
        UIAlertController *done = [UIAlertController alertControllerWithTitle:@"All tagged"
            message:@"Every song here already has an artist and album." preferredStyle:UIAlertControllerStyleAlert];
        [done addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
        [page presentViewController:done animated:YES completion:nil];
        return;
    }
    UIAlertController *progress = [UIAlertController alertControllerWithTitle:@"Tagging songs"
        message:[NSString stringWithFormat:@"0 of %lu", (unsigned long)queue.count] preferredStyle:UIAlertControllerStyleAlert];
    __block BOOL stopped = NO;
    [progress addAction:[UIAlertAction actionWithTitle:@"Stop" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) { stopped = YES; }]];
    [page presentViewController:progress animated:YES completion:nil];
    __block NSUInteger index = 0, tagged = 0;
    NSMutableArray<NSString *> *unsure = [NSMutableArray array];
    __block void (^next)(void);
    __weak UIViewController *weakPage = page;
    void (^finish)(void) = ^{
        next = nil;
        NSString *message = [NSString stringWithFormat:@"Tagged %lu of %lu.", (unsigned long)tagged, (unsigned long)queue.count];
        if (unsure.count) message = [message stringByAppendingFormat:@" Not sure about: %@. Open one and use Find info online to pick.",
                                     [[unsure subarrayWithRange:NSMakeRange(0, MIN(unsure.count, 5))] componentsJoinedByString:@", "]];
        void (^report)(void) = ^{
            UIAlertController *done = [UIAlertController alertControllerWithTitle:@"Tagging done" message:message
                                                                    preferredStyle:UIAlertControllerStyleAlert];
            [done addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
            [weakPage presentViewController:done animated:YES completion:nil];
        };
        if (progress.presentingViewController) [progress dismissViewControllerAnimated:YES completion:report];
        else report();
    };
    // `next` holds itself through the callbacks it starts; finish sets it to nil, which ends the loop and the cycle.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-retain-cycles"
    next = ^{
        if (stopped || index >= queue.count || !weakPage) {
            finish();
            return;
        }
        SGScannedLocalSong *song = queue[index++];
        progress.message = [NSString stringWithFormat:@"%lu of %lu: %@", (unsigned long)index, (unsigned long)queue.count, song.title];
        NSDictionary *tags = SGLocalFileInfo(song.uri);
        SGLocalFileFindMatches(tags[@"title"] ?: song.title, tags[@"artist"], song.seconds, ^(NSArray<NSDictionary *> *matches) {
            NSDictionary *best = matches.firstObject;
            if (!SGLocalFileMatchConfident(best, song.seconds)) {
                [unsure addObject:song.title];
                next();
                return;
            }
            SGLocalFileMatchCover(best, ^(UIImage *cover) {
                NSError *error = nil;
                if (SGLocalFileSaveEdit(song.uri, @{@"title": best[@"title"], @"artist": best[@"artist"], @"album": best[@"album"] ?: @""},
                                        cover, YES, &error)) tagged++;
                else [unsure addObject:song.title];
                next();
            });
        });
    };
    next();
#pragma clang diagnostic pop
}

NSNotificationName const SGLocalFilesAddedNotification = @"spotifyglass.localfiles.added";

// The picker's delegate, kept while the picker is up.
@interface SGLocalAudioImportDelegate : NSObject <UIDocumentPickerDelegate>
@property (nonatomic, weak) UIViewController *presenter;
@end

static SGLocalAudioImportDelegate *sg_audioImporter;

static void presentOver(UIViewController *presenter, UIViewController *alert) {
    UIViewController *top = presenter.view.window ? presenter : SGTopController();
    while (top.presentedViewController) top = top.presentedViewController;
    [top presentViewController:alert animated:YES completion:nil];
}

@implementation SGLocalAudioImportDelegate
- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    __weak UIViewController *presenter = self.presenter;
    sg_audioImporter = nil;
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    // Moved off the main thread: a copy the picker could not hand over as its own is copied byte by byte.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray<NSString *> *skipped = nil;
        NSArray<NSString *> *placed = docs.length ? SGLocalFilePlaceImports(urls, docs, &skipped) : @[];
        dispatch_async(dispatch_get_main_queue(), ^{
            SGLog(@"local files: %lu added, %lu left out", (unsigned long)placed.count, (unsigned long)skipped.count);
            if (placed.count) [NSNotificationCenter.defaultCenter postNotificationName:SGLocalFilesAddedNotification object:placed];
            NSString *title = placed.count == 1 ? @"Song added" : [NSString stringWithFormat:@"%lu songs added", (unsigned long)placed.count];
            NSString *message = placed.count ? @"They're in Local Files in Your Library and in Your Files." : @"Nothing was added.";
            if (skipped.count)
                message = [message stringByAppendingFormat:@" Not added (not a song, or it could not be copied): %@.",
                           [[skipped subarrayWithRange:NSMakeRange(0, MIN(skipped.count, 5))] componentsJoinedByString:@", "]];
            UIAlertController *done = [UIAlertController alertControllerWithTitle:title message:message
                                                                   preferredStyle:UIAlertControllerStyleAlert];
            if (placed.count && SGFlag(SGKeyLocalFilesSuggest, YES)) {
                [done addAction:[UIAlertAction actionWithTitle:@"Find their info online" style:UIAlertActionStyleDefault
                                                       handler:^(UIAlertAction *action) {
                    NSSet<NSString *> *added = [NSSet setWithArray:placed];
                    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                        NSMutableArray<SGScannedLocalSong *> *songs = [NSMutableArray array];
                        for (SGScannedLocalSong *song in scanDocumentsSongs())
                            if ([added containsObject:song.filename]) [songs addObject:song];
                        dispatch_async(dispatch_get_main_queue(), ^{
                            UIViewController *page = presenter.view.window ? presenter : SGTopController();
                            if (page) tagUntagged(songs, page);
                        });
                    });
                }]];
            }
            [done addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
            presentOver(presenter, done);
        });
    });
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)picker {
    sg_audioImporter = nil;
}
@end

void SGLocalFilesPresentImporter(UIViewController *presenter) {
    sg_audioImporter = [SGLocalAudioImportDelegate new];
    sg_audioImporter.presenter = presenter;
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeAudio] asCopy:YES];
    picker.allowsMultipleSelection = YES;
    picker.delegate = sg_audioImporter;
    presentOver(presenter, picker);
}

UIViewController *SGYourFilesBrowserPage(void) {
    __block __weak SGModPage *weakPage;
    __block NSUInteger generation = 0;
    __block void (^show)(NSArray<SGScannedLocalSong *> *songs);
    // The files are read off the main thread: each one is opened for its tags and length, which took seconds on
    // the main thread for a few hundred songs.
    void (^rebuild)(void) = ^{
        NSUInteger mine = ++generation;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSArray<SGScannedLocalSong *> *songs = scanDocumentsSongs();
            dispatch_async(dispatch_get_main_queue(), ^{
                if (mine == generation && show) show(songs);
            });
        });
    };
    show = ^(NSArray<SGScannedLocalSong *> *songs) {
        SGModPage *page = weakPage;
        if (!page) return;
        NSMutableArray<SGModRow *> *songRows = [NSMutableArray array];
        for (SGScannedLocalSong *song in songs) {
            NSString *sub = song.album.length ? [NSString stringWithFormat:@"%@ • %@", song.artist, song.album] : song.artist;
            SGModRow *row = SGWithSymbol(SGActionRow(song.title, sub, ^{
                UIAlertController *sheet = [UIAlertController alertControllerWithTitle:song.title message:song.filename preferredStyle:UIAlertControllerStyleActionSheet];
                [sheet addAction:[UIAlertAction actionWithTitle:@"Edit info & cover" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                    SGTrackPresentEditor(weakPage, song.uri, nil, nil);
                }]];
                if (SGFlag(SGKeyLocalFilesSuggest, YES)) {
                    [sheet addAction:[UIAlertAction actionWithTitle:@"Find info online" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                        SGLocalFilePresentFinder(weakPage, song.uri);
                    }]];
                }
                [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
                sheet.popoverPresentationController.sourceView = weakPage.view;
                [weakPage presentViewController:sheet animated:YES completion:nil];
            }), @"music.note");
            [songRows addObject:row];
        }
        if (!songRows.count) {
            [songRows addObject:SGStatRow(@"No results in your files.", nil)];
        }
        SGModRow *importBtn = SGWithSymbol(SGActionRow(@"Add songs from Files…", @"MP3, M4A, FLAC, WAV and more: they show in Local Files in Your Library", ^{
            if (weakPage) SGLocalFilesPresentImporter(weakPage);
        }), @"plus.circle");
        NSUInteger untaggedCount = 0;
        for (SGScannedLocalSong *song in songs) if (untagged(song)) untaggedCount++;
        NSMutableArray<SGModRow *> *tools = [NSMutableArray arrayWithObject:importBtn];
        if (SGFlag(SGKeyLocalFilesSuggest, YES) && untaggedCount) {
            [tools addObject:SGWithSymbol(SGActionRow(@"Tag untagged songs",
                [NSString stringWithFormat:@"%lu without an artist or album: looked up online, applied only when sure",
                 (unsigned long)untaggedCount], ^{
                if (weakPage) tagUntagged(songs, weakPage);
            }), @"wand.and.stars")];
        }
        [page setSections:@[
            SGSection(@"Add", tools),
            SGSection([NSString stringWithFormat:@"Songs (%lu)", (unsigned long)songs.count], songRows),
        ]];
    };

    SGModPage *page = [[SGModPage alloc] initWithTitle:@"Your Files"
                                                 intro:@"Tap a song to edit its title, artist, album or cover, or find them online."
                                              sections:@[]
                                                footer:nil];
    weakPage = page;
    rebuild();
    [NSNotificationCenter.defaultCenter addObserverForName:SGLocalFileEditsDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        rebuild();
    }];
    [NSNotificationCenter.defaultCenter addObserverForName:SGLocalFilesAddedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        rebuild();
    }];
    return page;
}

UIViewController *SGLocalFilesSettingsPage(void) {
    SGModRow *openYourFiles = SGWithSymbol(SGPageRow(@"Open Your Files", ^UIViewController *{ return SGYourFilesBrowserPage(); }), @"folder");
    SGModRow *yourFilesToggle = SGOptionRow(@"Your Files Page", @"Dedicated page for your local songs, albums and artists", SGKeyLocalFilesPage);
    SGModRow *suggestTags = SGSwitchRow(@"Suggest Tags", @"Offer tag and cover suggestions for untagged local songs", SGKeyLocalFilesSuggest);
    SGModRow *animatedCovers = SGOptionRow(@"Download Animated Covers", @"Keep animated covers offline for your local albums", SGKeyLocalFilesAnimatedOffline);
    SGModRow *importedLrc = SGWithSymbol(SGPageRow(@"Imported LRC files", ^UIViewController *{ return SGImportedLRCPage(); }), @"quote.bubble");
    SGModRow *clearCovers = SGWithSymbol(SGActionRow(@"Clear Downloaded Covers and Artist Photos", nil, ^{
        [NSFileManager.defaultManager removeItemAtPath:SGLocalFileCoversDirectory() error:nil];
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Cleared"
                                                                   message:@"Downloaded local file covers and artist photos have been removed."
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
        [SGTopController() presentViewController:a animated:YES completion:nil];
    }), @"trash");
    clearCovers.color = SGRed();

    return [[SGModPage alloc] initWithTitle:@"Your files"
                                      intro:@"Your own songs get a Your Files page with suggested tags, custom covers and synced .lrc lyrics."
                                   sections:@[
                                       SGSection(nil, @[openYourFiles, importedLrc]),
                                       SGNotedSection(@"Options", @[yourFilesToggle, suggestTags, animatedCovers, clearCovers],
                                                      @"Your Files Page needs Redesigned UI. The other settings work with either look."),
                                   ]
                                     footer:nil];
}
