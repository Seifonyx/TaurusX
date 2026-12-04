// Stand-ins for what saving lyrics leans on: Spotify's Web API (a playlist over two pages, an album, a slow playlist),
// the lyrics loader (answers a moment after it is asked, nothing for songs named n…) and the saved lyrics on disk.
// main.m reads the counters to check how the songs were asked for.
#import <UIKit/UIKit.h>
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/PlaylistImport/PlaylistImport.h"

NSNotificationName const SGKaraokeLinesDidChangeNotification = @"spotifyglass.karaoke.linesDidChange";

NSMutableSet<NSString *> *HarnessSaved;          // lyrics on disk
NSMutableDictionary<NSString *, NSArray *> *HarnessKept;   // lyrics held after loading
NSMutableArray<NSString *> *HarnessAsked;         // songs the loader was asked for, in order
NSUInteger HarnessInFlight, HarnessMostInFlight;
double HarnessAnswerDelay = 0.05;

static void setUp(void) {
    if (HarnessSaved) return;
    HarnessSaved = [NSMutableSet set];
    HarnessKept = [NSMutableDictionary dictionary];
    HarnessAsked = [NSMutableArray array];
}

static NSDictionary *track(NSString *identifier, NSString *name) {
    return @{@"id": identifier, @"type": @"track", @"name": name, @"artists": @[@{@"name": @"Lune"}]};
}

void SGSpotifyWebAPI(NSString *method, NSString *address, id body, NSUInteger retries, SGWebAnswer done) {
    id json = nil;
    if ([address containsString:@"/playlists/PL1?fields=name"]) json = @{@"name": @"Night Drive"};
    // The second page first: its address holds the first's.
    else if ([address containsString:@"/playlists/PL1/items?offset=4"])
        json = @{@"items": @[@{@"track": track(@"t5", @"Say It Slow")}, @{@"track": track(@"n6", @"Instrumental")},
                             @{@"track": track(@"t7", @"One More Time")}], @"next": [NSNull null]};
    else if ([address containsString:@"/playlists/PL1/items?"])
        json = @{@"items": @[@{@"track": track(@"t1", @"City Lights")}, @{@"track": track(@"t2", @"Hold the Light")},
                             @{@"track": track(@"t3", @"Every Window")}, @{@"track": track(@"t4", @"Morning")}],
                 @"next": @"https://api.spotify.com/v1/playlists/PL1/items?offset=4"};
    // A playlist whose pages name the same page again: read once, not forever.
    else if ([address containsString:@"/playlists/PL3?fields=name"]) json = @{@"name": @"Loop"};
    else if ([address containsString:@"/playlists/PL3/items?"])
        json = @{@"items": @[@{@"track": track(@"t1", @"City Lights")}], @"next": @"https://api.spotify.com/v1/playlists/PL3/items?limit=100"};
    else if ([address hasSuffix:@"/albums/AL1"]) json = @{@"name": @"Lune"};
    else if ([address containsString:@"/albums/AL1/tracks?"])
        json = @{@"items": @[track(@"t7", @"One More Time"), track(@"a1", @"Tide"), track(@"a2", @"Harbour")], @"next": [NSNull null]};
    else if ([address containsString:@"/playlists/PL2?fields=name"]) json = @{@"name": @"Long Drive"};
    else if ([address containsString:@"/playlists/PL2/items?"]) {
        NSMutableArray *items = [NSMutableArray array];
        for (int i = 0; i < 30; i++) [items addObject:@{@"track": track([NSString stringWithFormat:@"s%d", i], @"Song")}];
        json = @{@"items": items, @"next": [NSNull null]};
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.02 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        done(json, json ? 200 : 404, json ? nil : @"not found");
    });
}

void SGKaraokeRequestLyrics(NSString *trackID) {
    setUp();
    [HarnessAsked addObject:trackID];
    HarnessInFlight++;
    HarnessMostInFlight = MAX(HarnessMostInFlight, HarnessInFlight);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(HarnessAnswerDelay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        HarnessInFlight--;
        if (![trackID hasPrefix:@"n"]) HarnessKept[trackID] = @[@"a line"];
        [NSNotificationCenter.defaultCenter postNotificationName:SGKaraokeLinesDidChangeNotification object:[trackID mutableCopy]];
    });
}

NSArray<SGKaraokeLine *> *SGKaraokeLinesForTrack(NSString *trackID) {
    setUp();
    return (NSArray *)HarnessKept[trackID];
}

SGKaraokeTiming SGKaraokeLinesTiming(NSArray<SGKaraokeLine *> *lines) {
    return lines.count ? SGKaraokeTimingWords : SGKaraokeTimingNone;
}

BOOL SGKaraokeLooking(NSString *trackID) {
    return NO;
}

BOOL SGKaraokeSaveOffline(NSString *trackID) {
    setUp();
    if (!HarnessKept[trackID]) return NO;
    [HarnessSaved addObject:trackID];
    return YES;
}

BOOL SGKaraokeSavedOffline(NSString *trackID) {
    setUp();
    return [HarnessSaved containsObject:trackID];
}

NSArray<NSString *> *SGLyricsSavedTrackIDs(void) {
    setUp();
    return HarnessSaved.allObjects;
}

NSUInteger SGLyricsCachedTrackCount(void) {
    setUp();
    return HarnessSaved.count;
}

void SGLyricsForgetSaved(NSString *trackID) {
    [HarnessSaved removeObject:trackID];
}

void SGLyricsClearCache(void) {
    [HarnessSaved removeAllObjects];
}
