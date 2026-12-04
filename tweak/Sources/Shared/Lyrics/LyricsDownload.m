// LyricsDownload.h says what this does.
#import "Core/SGCore.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Lyrics/LyricsDownload.h"
#import "Shared/PlaylistImport/PlaylistImport.h"

NSNotificationName const SGLyricsDownloadDidChangeNotification = @"spotifyglass.lyrics.downloadDidChange";
// How long a song's lyrics are waited for, and how many songs are asked for at once: a few, so a playlist goes
// quickly without asking Spotify or a source in a burst.
static const NSTimeInterval kAnswerWait = 12;
static const NSUInteger kAtOnce = 3;
// Past this many songs a context is cut: a 10,000-song Liked Songs would take an hour.
static const NSUInteger kMostSongs = 2000;

// The run going now.
static NSString *sg_context, *sg_name;
static NSArray<NSString *> *sg_tracks;            // nil while the songs are read
static NSUInteger sg_run, sg_next, sg_done;
static BOOL sg_running;
static NSMutableDictionary<NSString *, NSNumber *> *sg_asked;   // songs asked for and not answered, by the ask
static NSUInteger sg_ask;
static id sg_observer;
// Contexts started while another ran, in order.
static NSMutableArray<NSString *> *sg_queue;
// How a run ended this session when it did not save every song ("Couldn't read the songs", "Stopped, ..."), by context.
static NSMutableDictionary<NSString *, NSString *> *sg_outcome;

static void changed(void) {
    [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsDownloadDidChangeNotification object:nil];
}

static void startNext(void);

// Ends the run: keeps the context's name and songs, and starts the one waiting next.
static void finish(BOOL complete, NSString *outcome) {
    if (sg_observer) [NSNotificationCenter.defaultCenter removeObserver:sg_observer];
    sg_observer = nil;
    [sg_asked removeAllObjects];
    NSString *context = sg_context;
    if (sg_tracks.count) SGLyricsRememberContext(context, sg_name, sg_tracks, complete);
    if (!sg_outcome) sg_outcome = [NSMutableDictionary dictionary];
    if (context) sg_outcome[context] = outcome;   // nil clears an older one
    SGLog(@"lyrics download: %@ for %@ (%lu of %lu looked at)", outcome ?: @"done", context, (unsigned long)sg_done,
          (unsigned long)sg_tracks.count);
    sg_running = NO;
    sg_context = sg_name = nil;
    sg_tracks = nil;
    changed();
    startNext();
}

static void pump(NSUInteger run);

// A song is over: answered, or waited for long enough. Whatever came is kept.
static void settle(NSUInteger run, NSString *track) {
    if (run != sg_run || !sg_asked[track]) return;
    [sg_asked removeObjectForKey:track];
    sg_done++;
    if (SGKaraokeLinesForTrack(track).count) SGKaraokeSaveOffline(track);
    pump(run);
}

// Keeps kAtOnce songs asked for; songs already saved, or held from playing, count at once.
static void pump(NSUInteger run) {
    if (run != sg_run || !sg_running || !sg_tracks) return;
    while (sg_asked.count < kAtOnce && sg_next < sg_tracks.count) {
        NSString *track = sg_tracks[sg_next++];
        if (SGKaraokeSavedOffline(track)) {
            sg_done++;
            continue;
        }
        if (SGKaraokeLinesForTrack(track).count) {
            SGKaraokeSaveOffline(track);
            sg_done++;
            continue;
        }
        NSUInteger ask = ++sg_ask;
        sg_asked[track] = @(ask);
        SGKaraokeRequestLyrics(track);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kAnswerWait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if ([sg_asked[track] isEqual:@(ask)]) settle(run, track);
        });
    }
    changed();
    if (sg_next >= sg_tracks.count && !sg_asked.count) finish(YES, nil);
}

static void readName(NSUInteger run, NSString *context) {
    NSString *address = SGLyricsDownloadNameAddress(context);
    if (!address) return;
    SGSpotifyWebAPI(@"GET", address, nil, 2, ^(id json, NSInteger status, NSString *error) {
        NSString *name = [json isKindOfClass:NSDictionary.class] && [json[@"name"] isKindOfClass:NSString.class] ? json[@"name"] : nil;
        if (!name.length || !(status >= 200 && status < 300)) return;
        // A run that ended first has kept the context already: it takes the name there.
        if (run == sg_run && sg_running) {
            sg_name = name;
            changed();
        } else {
            SGLyricsRememberContext(context, name, nil, NO);
            changed();
        }
    });
}

static void readPage(NSUInteger run, NSString *address, NSMutableArray<NSString *> *found, BOOL triedOld) {
    SGSpotifyWebAPI(@"GET", address, nil, 2, ^(id json, NSInteger status, NSString *error) {
        if (run != sg_run) return;
        // A failure answers with JSON too (its error), so only a 2xx is the songs.
        BOOL ok = json && status >= 200 && status < 300;
        if (!ok && !triedOld && (status == 403 || status == 404) && [address containsString:@"/items?"]) {
            // The older address of a playlist's songs.
            readPage(run, [address stringByReplacingOccurrencesOfString:@"/items?" withString:@"/tracks?"], found, YES);
            return;
        }
        if (!ok) {
            SGLog(@"lyrics download: songs not read (HTTP %ld %@)", (long)status, error ?: @"");
            finish(NO, @"Couldn't read the songs. Try again later.");
            return;
        }
        NSString *following = nil;
        SGLyricsRememberNames(SGLyricsDownloadNamesIn(json));
        NSUInteger before = found.count;
        for (NSString *track in SGLyricsDownloadTrackIDsIn(json, &following)) {
            if (![found containsObject:track]) [found addObject:track];
        }
        // A page with no new songs, or one that names itself as the next, ends the reading: else it went round forever.
        if (following.length && (found.count == before || [following isEqualToString:address])) {
            SGLog(@"lyrics download: the next page (%@) brought nothing new, reading stopped at %lu songs", following,
                  (unsigned long)found.count);
            following = nil;
        }
        if (following.length && found.count < kMostSongs) {
            readPage(run, following, found, triedOld);
            return;
        }
        sg_tracks = found.count > kMostSongs ? [found subarrayWithRange:NSMakeRange(0, kMostSongs)] : [found copy];
        SGLog(@"lyrics download: %lu songs in %@", (unsigned long)sg_tracks.count, sg_context);
        if (!sg_tracks.count) {
            finish(NO, @"No songs to save lyrics for");
            return;
        }
        pump(run);
    });
}

static void begin(NSString *context) {
    sg_run++;
    sg_running = YES;
    sg_context = context;
    sg_name = SGLyricsContextName(context);
    sg_tracks = nil;
    sg_next = sg_done = 0;
    if (!sg_asked) sg_asked = [NSMutableDictionary dictionary];
    [sg_asked removeAllObjects];
    [sg_outcome removeObjectForKey:context];
    NSUInteger run = sg_run;
    // Answers for the songs asked: timed lines end the look at once; plain ones wait until the look is over, as the
    // timed ones can come after them. Matched by the ID's text: the notice's object may be another string.
    sg_observer = [NSNotificationCenter.defaultCenter addObserverForName:SGKaraokeLinesDidChangeNotification object:nil
                                                                    queue:NSOperationQueue.mainQueue
                                                               usingBlock:^(NSNotification *note) {
        NSString *track = [note.object isKindOfClass:NSString.class] ? note.object : nil;
        if (run != sg_run || !track || !sg_asked[track]) return;
        NSArray<SGKaraokeLine *> *found = SGKaraokeLinesForTrack(track);
        BOOL timed = found.count && SGKaraokeLinesTiming(found) != SGKaraokeTimingNone;
        if (timed || !SGKaraokeLooking(track)) settle(run, track);
    }];
    SGLog(@"lyrics download: started for %@", context);
    changed();
    readName(run, context);
    readPage(run, SGLyricsDownloadFirstPage(context), [NSMutableArray array], NO);
}

static void startNext(void) {
    if (sg_running || !sg_queue.count) return;
    NSString *following = sg_queue.firstObject;
    [sg_queue removeObjectAtIndex:0];
    // After this run has told its end.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (sg_running) [sg_queue insertObject:following atIndex:0];
        else begin(following);
    });
}

void SGLyricsDownloadStart(NSString *contextURI) {
    NSString *context = SGLyricsDownloadContext(contextURI);
    if (!context || !SGLyricsDownloadFirstPage(context)) return;
    if (sg_running) {
        if (!sg_queue) sg_queue = [NSMutableArray array];
        if (![context isEqualToString:sg_context] && ![sg_queue containsObject:context]) {
            [sg_queue addObject:context];
            SGLog(@"lyrics download: %@ waits for %@", context, sg_context);
            changed();
        }
        return;
    }
    begin(context);
}

void SGLyricsDownloadCatchUp(NSString *contextURI) {
    NSString *context = SGLyricsDownloadContext(contextURI);
    if (!context || [context isEqualToString:sg_context] || [sg_queue containsObject:context]) return;
    NSDate *last = SGLyricsSavedContext(context)[@"date"];
    if (!SGLyricsDownloadDue(last, [NSDate date])) return;
    SGLog(@"lyrics download: %@ is downloaded, saving the lyrics it is missing", context);
    SGLyricsDownloadStart(context);
}

void SGLyricsDownloadStop(NSString *contextURI) {
    NSString *context = SGLyricsDownloadContext(contextURI);
    if (!context) return;
    if ([sg_queue containsObject:context]) {
        [sg_queue removeObject:context];
        changed();
        return;
    }
    if (!sg_running || ![context isEqualToString:sg_context]) return;
    NSUInteger done = sg_done, total = sg_tracks.count;
    sg_run++;
    finish(NO, total ? [NSString stringWithFormat:@"Stopped at %@", SGLyricsDownloadCount(done, total)] : @"Stopped");
}

void SGLyricsDownloadStopAll(void) {
    [sg_queue removeAllObjects];
    if (sg_context) SGLyricsDownloadStop(sg_context);
    else changed();
}

BOOL SGLyricsDownloading(void) {
    return sg_running;
}

BOOL SGLyricsDownloadCurrent(SGLyricsDownloadRun *run) {
    if (!sg_running) return NO;
    if (run) *run = (SGLyricsDownloadRun){sg_context, sg_name, sg_done, sg_tracks.count};
    return YES;
}

NSArray<NSString *> *SGLyricsDownloadWaiting(void) {
    return [sg_queue copy] ?: @[];
}

NSString *SGLyricsDownloadStatusFor(NSString *contextURI) {
    NSString *context = SGLyricsDownloadContext(contextURI);
    if (!context) return nil;
    if (sg_running && [context isEqualToString:sg_context])
        return sg_tracks ? [@"Saving, " stringByAppendingString:SGLyricsDownloadCount(sg_done, sg_tracks.count)] : @"Reading the songs";
    if ([sg_queue containsObject:context]) return @"Waiting";
    if (sg_outcome[context]) return sg_outcome[context];
    NSDictionary *saved = SGLyricsSavedContext(context);
    NSUInteger total = [saved[@"songs"] count];
    return total ? [@"Saved " stringByAppendingString:SGLyricsDownloadCount(SGLyricsSavedCountIn(saved), total)] : nil;
}
