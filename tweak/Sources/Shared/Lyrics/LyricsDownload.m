// LyricsDownload.h says what this does.
#import "Core/SGCore.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Lyrics/LyricsDownload.h"
#import "Shared/PlaylistImport/PlaylistImport.h"

NSNotificationName const SGLyricsDownloadDidChangeNotification = @"spotifyglass.lyrics.downloadDidChange";
// How long a song's lyrics are waited for, and the pause between songs, so Spotify is not asked in a burst.
static const NSTimeInterval kAnswerWait = 12, kBetween = 0.3;
// Past this many songs a context is cut: a 10,000-song Liked Songs would take an hour.
static const NSUInteger kMostSongs = 2000;

static NSString *sg_context, *sg_status;
static NSArray<NSString *> *sg_tracks;
static NSUInteger sg_run, sg_saved, sg_none;
static BOOL sg_running;
// Contexts started while another ran, in order; each runs when the one before it ends (not when it is stopped).
static NSMutableArray<NSString *> *sg_queue;
static id sg_waiting;   // the observer of the song being waited for
// Counts the songs asked for, so a late timeout or answer for one song never moves the run on a second time.
static NSUInteger sg_song;

static void changed(void) {
    [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsDownloadDidChangeNotification object:nil];
}

static void setStatus(NSString *status) {
    sg_status = status;
    changed();
}

static void stopWaiting(void) {
    if (sg_waiting) [NSNotificationCenter.defaultCenter removeObserver:sg_waiting];
    sg_waiting = nil;
}

// When each context's run last ended with every song looked at, for SGLyricsDownloadCatchUp.
static NSString *const kDoneKey = @"spotifyglass.lyrics.savedContexts";

static NSDate *lastDone(NSString *context) {
    NSDictionary *done = [NSUserDefaults.standardUserDefaults dictionaryForKey:kDoneKey];
    return context ? done[context] : nil;
}

static void markDone(NSString *context) {
    if (!context) return;
    NSMutableDictionary *done = [[NSUserDefaults.standardUserDefaults dictionaryForKey:kDoneKey] mutableCopy] ?: [NSMutableDictionary dictionary];
    done[context] = [NSDate date];
    [NSUserDefaults.standardUserDefaults setObject:done forKey:kDoneKey];
}

static void finish(NSString *status) {
    stopWaiting();
    sg_running = NO;
    SGLog(@"lyrics download: %@ for %@", status, sg_context);
    setStatus(status);
    if (sg_queue.count) {
        NSString *following = sg_queue.firstObject;
        [sg_queue removeObjectAtIndex:0];
        dispatch_async(dispatch_get_main_queue(), ^{ SGLyricsDownloadStart(following); });
    }
}

static void step(NSUInteger run, NSUInteger index);

static void next(NSUInteger run, NSUInteger index, BOOL saved) {
    if (run != sg_run) return;
    sg_song++;
    stopWaiting();
    if (saved) sg_saved++;
    else sg_none++;
    setStatus([NSString stringWithFormat:@"%lu of %lu", (unsigned long)(index + 1), (unsigned long)sg_tracks.count]);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kBetween * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        step(run, index + 1);
    });
}

static void step(NSUInteger run, NSUInteger index) {
    if (run != sg_run) return;
    if (index >= sg_tracks.count) {
        NSString *status = [NSString stringWithFormat:@"Saved %lu of %lu", (unsigned long)sg_saved, (unsigned long)sg_tracks.count];
        if (sg_none) status = [status stringByAppendingFormat:@" (%lu without lyrics)", (unsigned long)sg_none];
        markDone(sg_context);
        finish(status);
        return;
    }
    NSString *track = sg_tracks[index];
    if (SGKaraokeSavedOffline(track)) {
        // Kept already, from a run before or from playing it: no need to ask again, and no pause.
        sg_saved++;
        step(run, index + 1);
        return;
    }
    NSArray<SGKaraokeLine *> *lines = SGKaraokeLinesForTrack(track);
    if (lines.count) {
        next(run, index, SGKaraokeSaveOffline(track));
        return;
    }
    // Waited for until the look for it is over: plain lines can come first, and the timed ones after them. Matched by
    // the ID's text: the notice's object may be another string with the same ID.
    NSUInteger song = sg_song;
    sg_waiting = [NSNotificationCenter.defaultCenter addObserverForName:SGKaraokeLinesDidChangeNotification object:nil
                                                                   queue:NSOperationQueue.mainQueue
                                                              usingBlock:^(NSNotification *note) {
        if (run != sg_run || song != sg_song || ![track isEqual:note.object]) return;
        NSArray<SGKaraokeLine *> *found = SGKaraokeLinesForTrack(track);
        BOOL timed = found.count && SGKaraokeLinesTiming(found) != SGKaraokeTimingNone;
        if (timed || !SGKaraokeLooking(track)) next(run, index, found.count && SGKaraokeSaveOffline(track));
    }];
    SGKaraokeRequestLyrics(track);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kAnswerWait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (run != sg_run || song != sg_song || !sg_running) return;
        // Not answered in time: whatever came is kept.
        NSArray<SGKaraokeLine *> *found = SGKaraokeLinesForTrack(track);
        next(run, index, found.count && SGKaraokeSaveOffline(track));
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
            finish(status ? [NSString stringWithFormat:@"Could not read the songs (HTTP %ld)", (long)status]
                          : error ?: @"Could not read the songs");
            return;
        }
        NSString *following = nil;
        SGLyricsRememberNames(SGLyricsDownloadNamesIn(json));
        for (NSString *track in SGLyricsDownloadTrackIDsIn(json, &following)) {
            if (![found containsObject:track]) [found addObject:track];
        }
        setStatus([NSString stringWithFormat:@"Reading the songs: %lu", (unsigned long)found.count]);
        if (following.length && found.count < kMostSongs) {
            readPage(run, following, found, triedOld);
            return;
        }
        sg_tracks = found.count > kMostSongs ? [found subarrayWithRange:NSMakeRange(0, kMostSongs)] : [found copy];
        SGLog(@"lyrics download: %lu songs in %@", (unsigned long)sg_tracks.count, sg_context);
        if (!sg_tracks.count) {
            finish(@"No songs to save lyrics for");
            return;
        }
        step(run, 0);
    });
}

void SGLyricsDownloadStart(NSString *contextURI) {
    NSString *first = SGLyricsDownloadFirstPage(contextURI);
    if (!first) return;
    if (sg_running) {
        if (!sg_queue) sg_queue = [NSMutableArray array];
        if (![contextURI isEqualToString:sg_context] && ![sg_queue containsObject:contextURI]) {
            [sg_queue addObject:[contextURI copy]];
            SGLog(@"lyrics download: %@ waits for %@", contextURI, sg_context);
            changed();
        }
        return;
    }
    sg_run++;
    sg_running = YES;
    sg_context = [contextURI copy];
    sg_tracks = nil;
    sg_saved = sg_none = 0;
    SGLog(@"lyrics download: started for %@", contextURI);
    setStatus(@"Reading the songs");
    readPage(sg_run, first, [NSMutableArray array], NO);
}

void SGLyricsDownloadForgetDone(void) {
    [NSUserDefaults.standardUserDefaults removeObjectForKey:kDoneKey];
}

void SGLyricsDownloadCatchUp(NSString *contextURI) {
    if (!SGLyricsDownloadFirstPage(contextURI)) return;
    if ([contextURI isEqualToString:sg_context] && sg_running) return;
    if (!SGLyricsDownloadDue(lastDone(contextURI), [NSDate date])) return;
    SGLog(@"lyrics download: %@ is downloaded, saving the lyrics it is missing", contextURI);
    SGLyricsDownloadStart(contextURI);
}

void SGLyricsDownloadCancel(void) {
    if (!sg_running) return;
    [sg_queue removeAllObjects];
    sg_run++;
    finish([NSString stringWithFormat:@"Stopped: saved %lu", (unsigned long)sg_saved]);
}

BOOL SGLyricsDownloading(void) {
    return sg_running;
}

NSString *SGLyricsDownloadStatusFor(NSString *contextURI) {
    if ([sg_queue containsObject:contextURI]) return @"Waiting";
    return [contextURI isEqualToString:sg_context] ? sg_status : nil;
}
