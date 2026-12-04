// The Lyrics page's parts; App/Pages.m assembles the page.
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Lyrics.h"
#import "Shared/LocalFiles/LocalLyrics.h"
#import "Shared/LockScreenLyrics/LockScreenLyrics.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/LyricsSources/LyricsSources.h"
#import "Shared/Lyrics/LyricsDownload.h"
#import "Shared/Player/PlayerState.h"
#import "Settings/SGPageStyle.h"

SGModSection *SGLyricsSourcesSection(BOOL namingSource) {
    SGModRow *sources = SGPageRow(@"Sources", ^UIViewController *{ return SGLyricsSourcesPage(); });
    sources.value = ^NSString *{
        // The first one asked and how many follow it, short enough to sit beside the title.
        NSArray<NSString *> *order = SGLyricsOrder();
        if (!order.count) return @"Off";
        NSString *first = SGLyricsProviderFor(order.firstObject).name;
        return order.count == 1 ? first : [NSString stringWithFormat:@"%@ +%lu", first, (unsigned long)order.count - 1];
    };
    SGModRow *imported = SGPageRow(@"Imported LRC files", ^UIViewController *{ return SGImportedLRCPage(); });
    imported.value = ^NSString *{
        NSUInteger count = SGImportedLRCFiles().count;
        return count ? @(count).stringValue : @"None";
    };
    NSMutableArray<SGModRow *> *rows = [NSMutableArray arrayWithObjects:sources, imported,
        SGSwitchRow(@"Lyrics for every track", @"Even where Spotify has none", SGKeyLyricsAllTracks), nil];
    [rows addObject:SGSpicyLyricsKeyRow()];
    if (namingSource) [rows addObject:SGOptionRow(@"Show source", nil, SGKeyLyricsCredit)];
    if (SGEeveeLyricsOn()) {
        [rows addObject:SGOptionRow(@"Use these sources anyway", @"Only if EeveeSpotify's lyrics are really off", SGKeyLyricsBesideEevee)];
        return SGNotedSection(@"Sources", rows, @"EeveeSpotify's lyrics are on, so it answers Spotify's lyrics and these sources stay "
                                                @"off: both answering froze Spotify after launch. Turn its lyrics off in its own "
                                                @"settings to use these.");
    }
    return SGSection(@"Sources", rows);
}

SGModRow *SGLockScreenLyricsRow(void) {
    SGModRow *row = SGSwitchRow(@"Lock screen lyrics", @"Current line in place of the artist", SGKeyLockScreenLyrics);
    row.changed = ^(BOOL on) { SGLockScreenArtistLyricsChanged(on); };
    return row;
}

SGModRow *SGLyricsTranslationLanguageRow(void) {
    SGModRow *row = SGChoiceRow(@"Translation language", nil, SGKeyLyricsTranslationLanguage, SGLyricsTranslationLanguageNames(), 0);
    row.choiceFooter = @"Used when the lyrics come with translations. Any shows the first.";
    return row;
}

// Only the redesign's lyrics view sweeps words.
SGModRow *SGLyricsWordTimingRow(void) {
    return SGOptionRow(@"Simulate word timing", nil, SGKeyLyricsSimulateWords);
}

// Only the redesign's lyrics view draws it, and every one there is redrawn as the switch flips.
SGModRow *SGLyricsRomanisedRow(void) {
    SGModRow *row = SGOptionRow(@"Romanized lyrics", @"Lines in other alphabets, again in Latin letters", SGKeyLyricsRomanised);
    row.changed = ^(BOOL on) {
        [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsRomanisedDidChangeNotification object:nil];
    };
    return row;
}

SGModRow *SGLyricsPronunciationScriptRow(void) {
    SGModRow *row = SGChoiceRow(@"Pronunciation script", nil, SGKeyLyricsPronunciationScript, @[@"Latin", @"Hangul"], 0);
    row.choiceFooter = @"The alphabet used for pronunciation lines under lyrics.";
    row.chosen = ^(NSInteger index) {
        [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsRomanisedDidChangeNotification object:nil];
    };
    return row;
}

SGModRow *SGRLyricsFuriganaRow(void) {
    SGModRow *row = SGOptionRow(@"Furigana", @"Kana readings above Kanji words in Japanese lyrics", SGRKeyLyricsFurigana);
    row.changed = ^(BOOL on) {
        [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsFuriganaDidChangeNotification object:nil];
    };
    return row;
}

// A run's progress for a context, or what tapping starts.
static NSString *downloadValue(NSString *context, NSString *idle) {
    NSString *status = SGLyricsDownloadStatusFor(context);
    return status ?: idle;
}

static void startOrStop(NSString *context) {
    if (SGLyricsDownloading() && SGLyricsDownloadStatusFor(context)) SGLyricsDownloadCancel();
    else SGLyricsDownloadStart(context);
}

// Asks first, in an alert from the page on top: deleting saved lyrics can't be undone.
static void confirm(NSString *title, NSString *message, NSString *button, void (^go)(void)) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:button style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { go(); }]];
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

static NSString *songCount(NSUInteger count) {
    return [NSString stringWithFormat:@"%lu %@", (unsigned long)count, count == 1 ? @"song" : @"songs"];
}

// The songs with lyrics saved, by name, each one deletable, and Delete All at the bottom; both ask first.
@interface SGSavedLyricsPage : SGModPage
@end

@implementation SGSavedLyricsPage

- (void)viewDidLoad {
    [super viewDidLoad];
    [self rebuild];
    __weak SGSavedLyricsPage *weakSelf = self;
    SGLyricsLookUpNames(SGLyricsSavedTrackIDs(), ^{ [weakSelf rebuild]; });
}

- (void)rebuild {
    NSArray<NSString *> *ids = SGLyricsSavedTrackIDs();
    NSDictionary<NSString *, NSArray<NSString *> *> *names = SGLyricsSavedNames();
    NSArray<NSString *> *sorted = [ids sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        NSString *x = names[a].firstObject ?: @"~", *y = names[b].firstObject ?: @"~";
        return [x localizedCaseInsensitiveCompare:y];
    }];
    __weak SGSavedLyricsPage *weakSelf = self;
    NSMutableArray<SGModRow *> *songs = [NSMutableArray arrayWithCapacity:sorted.count];
    for (NSString *track in sorted) {
        NSArray<NSString *> *name = names[track];
        NSString *title = name.firstObject ?: @"Song";
        NSString *artist = name.count > 1 && name[1].length ? name[1] : (name ? nil : @"Looking up its name");
        [songs addObject:SGActionRow(title, artist, ^{
            confirm([NSString stringWithFormat:@"Delete the lyrics of %@?", title], @"They'll need a connection to show again.",
                    @"Delete", ^{
                SGLyricsForgetSaved(track);
                [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsDownloadDidChangeNotification object:nil];
                [weakSelf rebuild];
            });
        })];
    }
    SGModRow *all = SGWarningRow(@"Delete all saved lyrics", nil, ^{
        confirm([NSString stringWithFormat:@"Delete the lyrics of all %@?", songCount(SGLyricsSavedTrackIDs().count)],
                @"This can't be undone. Downloaded playlists save their lyrics again the next time you open them.", @"Delete All", ^{
            SGLyricsClearCache();
            SGLyricsDownloadForgetDone();
            [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsDownloadDidChangeNotification object:nil];
            [weakSelf rebuild];
        });
    });
    NSMutableArray<SGModSection *> *sections = [NSMutableArray array];
    if (songs.count) {
        [sections addObject:SGNotedSection(songCount(songs.count), songs, @"Tap a song to delete its saved lyrics.")];
        [sections addObject:SGSection(nil, @[all])];
    } else {
        [sections addObject:SGNotedSection(@"No saved lyrics", @[],
            @"Save a playlist's lyrics from its ⋯ (Save Lyrics of This Playlist), or download it with Spotify's Download button.")];
    }
    self.sections = sections;
}

@end

static UIViewController *savedLyricsPage(void) {
    return [[SGSavedLyricsPage alloc] initWithTitle:@"Saved Lyrics" intro:nil sections:@[] footer:nil];
}

SGModSection *SGLyricsOfflineCacheSection(void) {
    SGModRow *saveRow = SGOptionRow(@"Save as you play", @"Keep each song's lyrics on the phone once they load", SGKeyLyricsCache);
    SGModRow *withDownloads = SGSwitchRow(@"Save with downloads", @"Spotify's Download saves the lyrics too, and opening a downloaded playlist saves what it's missing", SGKeyLyricsWithDownloads);
    SGModRow *playing = SGStatActionRow(@"Save what's playing", @"Every song of the playlist or album playing; tap again to stop", ^NSString *{
        NSString *context = SGURIString(SGPlayerState().contextURI);
        NSString *kind = SGLyricsDownloadKind(context);
        return kind ? downloadValue(context, kind) : @"Play a playlist";
    }, ^{
        NSString *context = SGURIString(SGPlayerState().contextURI);
        if (SGLyricsDownloadKind(context)) startOrStop(context);
    });
    playing.refreshOn = SGLyricsDownloadDidChangeNotification;
    SGModRow *liked = SGStatActionRow(@"Save Liked Songs", @"Every liked song's lyrics; tap again to stop", ^NSString *{
        return downloadValue(@"spotify:collection:tracks", @"");
    }, ^{
        startOrStop(@"spotify:collection:tracks");
    });
    liked.refreshOn = SGLyricsDownloadDidChangeNotification;
    SGModRow *clearRow = SGPageRow(@"Saved lyrics", ^UIViewController *{ return savedLyricsPage(); });
    clearRow.value = ^NSString *{
        NSUInteger count = SGLyricsCachedTrackCount();
        return count ? songCount(count) : @"None";
    };
    clearRow.refreshOn = SGLyricsDownloadDidChangeNotification;
    return SGNotedSection(@"Offline", @[saveRow, withDownloads, playing, liked, clearRow],
                          @"Saved lyrics show with no connection, on the lock screen too. Any playlist or album: its ⋯ > Save Lyrics of This Playlist.");
}

// Read wherever lines are timed, so it applies as the thumb moves.
SGModRow *SGLyricsDelayRow(void) {
    return SGSliderRow(@"Delay", nil, 0, 1000, 25, ^double { return SGKaraokeDelayMs(); },
                       ^(double value) { SGSetInt(SGKeyLyricsDelay, lround(value)); },
                       ^NSString *(double value) { return [NSString stringWithFormat:@"%ld ms", lround(value)]; });
}
