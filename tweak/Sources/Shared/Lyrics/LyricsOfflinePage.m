// Settings > Lyrics > Offline, and its Saved Lyrics page: what is saving now and what waits, each playlist, album or
// Liked Songs saved with how many of its songs have lyrics, the songs kept as they played, and deleting any of it
// (always after asking). LyricsDownload.h holds the saving.
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Settings/SGVesperArt.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Lyrics/LyricsDownload.h"

static NSString *songCount(NSUInteger count) {
    return [NSString stringWithFormat:@"%lu %@", (unsigned long)count, count == 1 ? @"song" : @"songs"];
}

// Asks first, in an alert from the page on top: deleting saved lyrics can't be undone.
static void confirm(NSString *title, NSString *message, NSString *button, BOOL destructive, void (^go)(void)) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:button
                                              style:destructive ? UIAlertActionStyleDestructive : UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *a) { go(); }]];
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

static NSString *kindLine(NSDictionary *context) {
    NSArray *songs = context[@"songs"];
    return [NSString stringWithFormat:@"%@ · %@", context[@"kind"] ?: @"Playlist",
            SGLyricsDownloadCount(SGLyricsSavedCountIn(context), songs.count)];
}

#pragma mark - a list of songs

// The songs of one saved playlist (or the ones kept as they played), by name; a tap deletes one song's lyrics.
@interface SGSavedSongsPage : SGModPage
@property (nonatomic, copy) NSString *context;   // nil: the songs kept as they played
@end

@implementation SGSavedSongsPage

- (void)viewDidLoad {
    [super viewDidLoad];
    [self rebuild];
    __weak SGSavedSongsPage *weakSelf = self;
    SGLyricsLookUpNames([self songs], ^{ [weakSelf rebuild]; });
}

- (NSArray<NSString *> *)songs {
    if (!self.context) return SGLyricsLooseTrackIDs();
    NSMutableArray<NSString *> *saved = [NSMutableArray array];
    for (NSString *track in SGLyricsSavedContext(self.context)[@"songs"]) {
        if (SGKaraokeSavedOffline(track)) [saved addObject:track];
    }
    return saved;
}

- (void)rebuild {
    NSDictionary<NSString *, NSArray<NSString *> *> *names = SGLyricsSavedNames();
    NSArray<NSString *> *songs = [self songs];
    // A playlist's songs in its own order; the loose ones by name.
    if (!self.context) {
        songs = [songs sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
            NSString *x = names[a].firstObject ?: @"~", *y = names[b].firstObject ?: @"~";
            return [x localizedCaseInsensitiveCompare:y];
        }];
    }
    __weak SGSavedSongsPage *weakSelf = self;
    NSMutableArray<SGModRow *> *rows = [NSMutableArray arrayWithCapacity:songs.count];
    for (NSString *track in songs) {
        NSArray<NSString *> *name = names[track];
        NSString *title = name.firstObject ?: @"Song";
        NSString *artist = name.count > 1 && name[1].length ? name[1] : (name ? nil : @"Looking up its name");
        [rows addObject:SGActionRow(title, artist, ^{
            confirm([NSString stringWithFormat:@"Delete the lyrics of %@?", title], @"They'll need a connection to show again.",
                    @"Delete", YES, ^{
                SGLyricsForgetSaved(track);
                [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsDownloadDidChangeNotification object:nil];
                [weakSelf rebuild];
            });
        })];
    }
    NSMutableArray<SGModSection *> *sections = [NSMutableArray array];
    NSDictionary *context = self.context ? SGLyricsSavedContext(self.context) : nil;
    if (context) {
        NSString *name = SGLyricsContextName(self.context), *uri = self.context;
        SGModRow *update = SGStatActionRow(@"Save missing lyrics", @"Looks again for the songs without lyrics", ^NSString *{
            NSString *status = SGLyricsDownloadStatusFor(uri);
            return [status hasPrefix:@"Saved"] ? @"" : status ?: @"";
        }, ^{ SGLyricsDownloadStart(uri); });
        update.refreshOn = SGLyricsDownloadDidChangeNotification;
        SGModRow *forget = SGWarningRow([NSString stringWithFormat:@"Delete lyrics of %@", name], nil, ^{
            confirm([NSString stringWithFormat:@"Delete the lyrics of %@?", name],
                    @"Songs that another saved playlist has keep theirs. This can't be undone.", @"Delete", YES, ^{
                SGLyricsForgetContext(uri);
                [weakSelf.navigationController popViewControllerAnimated:YES];
            });
        });
        [sections addObject:SGNotedSection(nil, @[update, forget], nil)];
    }
    [sections addObject:SGNotedSection(rows.count ? songCount(rows.count) : @"No songs", rows,
                                       rows.count ? @"Tap a song to delete its lyrics." : nil)];
    self.sections = sections;
}

@end

static UIViewController *songsPage(NSString *context, NSString *title) {
    SGSavedSongsPage *page = [[SGSavedSongsPage alloc] initWithTitle:title intro:nil sections:@[] footer:nil];
    page.context = context;
    return page;
}

#pragma mark - Saved Lyrics

@interface SGSavedLyricsPage : SGModPage
@end

@implementation SGSavedLyricsPage {
    NSString *_shape;   // what the sections were built from; a change of it rebuilds them
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [self rebuild];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(downloadChanged)
                                               name:SGLyricsDownloadDidChangeNotification object:nil];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [self rebuild];
    [super viewWillAppear:animated];
}

// The run's progress is read by the rows as it moves; the sections are built again only when a run starts or ends,
// one waits or stops waiting, or a playlist is saved or deleted.
- (NSString *)currentShape {
    SGLyricsDownloadRun run = {nil, nil, 0, 0};
    BOOL running = SGLyricsDownloadCurrent(&run);
    NSMutableArray *parts = [NSMutableArray arrayWithObjects:running ? run.context : @"-", running ? run.name ?: @"" : @"", nil];
    [parts addObjectsFromArray:SGLyricsDownloadWaiting()];
    for (NSDictionary *context in SGLyricsSavedContexts()) [parts addObject:[NSString stringWithFormat:@"%@=%@", context[@"uri"], context[@"name"]]];
    [parts addObject:@(SGLyricsSavedTrackIDs().count)];
    return [parts componentsJoinedByString:@"|"];
}

- (void)downloadChanged {
    if (![[self currentShape] isEqualToString:_shape]) [self rebuild];
}

- (void)rebuild {
    _shape = [self currentShape];
    NSMutableArray<SGModSection *> *sections = [NSMutableArray array];

    SGLyricsDownloadRun run = {nil, nil, 0, 0};
    if (SGLyricsDownloadCurrent(&run)) {
        NSMutableArray<SGModRow *> *rows = [NSMutableArray array];
        NSString *context = run.context, *name = run.name ?: SGLyricsContextName(context);
        SGModRow *now = SGStatActionRow(name, @"Tap to stop", ^NSString *{
            SGLyricsDownloadRun live = {nil, nil, 0, 0};
            if (!SGLyricsDownloadCurrent(&live)) return @"";
            return live.total ? SGLyricsDownloadCount(live.done, live.total) : @"Reading the songs";
        }, ^{
            confirm([NSString stringWithFormat:@"Stop saving the lyrics of %@?", name], @"The lyrics saved so far are kept.", @"Stop", NO,
                    ^{ SGLyricsDownloadStop(context); });
        });
        now.progress = ^double {
            SGLyricsDownloadRun live = {nil, nil, 0, 0};
            return SGLyricsDownloadCurrent(&live) && live.total ? (double)live.done / live.total : 0;
        };
        now.refreshOn = SGLyricsDownloadDidChangeNotification;
        [rows addObject:now];
        for (NSString *waiting in SGLyricsDownloadWaiting()) {
            NSString *waitingName = SGLyricsContextName(waiting);
            [rows addObject:SGStatActionRow(waitingName, @"Tap to take it off", ^NSString *{ return @"Waiting"; }, ^{
                SGLyricsDownloadStop(waiting);
            })];
        }
        [sections addObject:SGNotedSection(@"Saving now", rows, @"Three songs at a time. You can keep using Spotify meanwhile.")];
    }

    NSMutableArray<SGModRow *> *saved = [NSMutableArray array];
    for (NSDictionary *context in SGLyricsSavedContexts()) {
        NSString *uri = context[@"uri"], *name = SGLyricsContextName(uri);
        SGModRow *row = SGPageRow(name, ^UIViewController *{ return songsPage(uri, name); });
        row.subtitle = kindLine(context);
        [saved addObject:row];
    }
    NSArray<NSString *> *loose = SGLyricsLooseTrackIDs();
    if (loose.count) {
        SGModRow *played = SGPageRow(@"Songs you played", ^UIViewController *{ return songsPage(nil, @"Songs You Played"); });
        played.subtitle = songCount(loose.count);
        [saved addObject:played];
    }
    if (saved.count) {
        [sections addObject:SGNotedSection(@"Saved", saved, @"Open one to see its songs or delete its lyrics.")];
        NSUInteger total = SGLyricsSavedTrackIDs().count;
        [sections addObject:SGSection(nil, @[SGWarningRow(@"Delete all saved lyrics", nil, ^{
            confirm([NSString stringWithFormat:@"Delete the lyrics of all %@?", songCount(total)], @"This can't be undone.",
                    @"Delete All", YES, ^{ SGLyricsForgetAll(); });
        })])];
    } else if (!sections.count) {
        [sections addObject:SGNotedSection(@"Nothing saved yet", @[],
            @"Download a playlist or album with Spotify's Download button, or choose Save Lyrics in its ⋯ menu.")];
    }
    // Nothing saved and nothing saving: Vesper's pixel player above the note, so the page is not just a line of text.
    BOOL empty = !saved.count && sections.count == 1 && [sections.firstObject.title isEqualToString:@"Nothing saved yet"];
    if (self.isViewLoaded && empty != [self.tableView.tableHeaderView.subviews.firstObject.accessibilityIdentifier isEqualToString:@"vesper.art"]) {
        CGFloat width = self.tableView.bounds.size.width ?: UIScreen.mainScreen.bounds.size.width;
        self.tableView.tableHeaderView = empty ? SGVesperArtHeader(SGVesperArtListening, width) : nil;
        if (empty) SGLog(@"identity: Saved Lyrics is empty, Vesper's pixel player shown above its note");
    }
    self.sections = sections;
}

@end

static UIViewController *savedLyricsPage(void) {
    return [[SGSavedLyricsPage alloc] initWithTitle:@"Saved Lyrics" intro:nil sections:@[] footer:nil];
}

SGModSection *SGLyricsOfflineCacheSection(void) {
    SGModRow *saved = SGPageRow(@"Saved lyrics", ^UIViewController *{ return savedLyricsPage(); });
    saved.value = ^NSString *{
        SGLyricsDownloadRun run = {nil, nil, 0, 0};
        if (SGLyricsDownloadCurrent(&run)) return run.total ? [@"Saving " stringByAppendingString:SGLyricsDownloadCount(run.done, run.total)] : @"Saving";
        NSUInteger count = SGLyricsCachedTrackCount();
        return count ? songCount(count) : @"None";
    };
    saved.refreshOn = SGLyricsDownloadDidChangeNotification;
    SGModRow *withDownloads = SGSwitchRow(@"Save with downloads", @"Downloading a playlist or album saves its lyrics too",
                                          SGKeyLyricsWithDownloads);
    SGModRow *asPlayed = SGOptionRow(@"Save songs as you play", @"Keeps each song's lyrics once they load", SGKeyLyricsCache);
    return SGNotedSection(@"Offline", @[saved, withDownloads, asPlayed],
                          @"Saved lyrics show with no connection, on the lock screen too. Any playlist or album: Save Lyrics in its ⋯ menu.");
}
