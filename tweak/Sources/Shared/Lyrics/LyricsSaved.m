// LyricsDownload.h's record of what is saved: the playlists, albums and Liked Songs saved (LyricsLibrary.plist) and
// the songs' names (LyricsNames.plist), both beside the lyrics, read once. Main queue.
#import "Core/SGCore.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Lyrics/LyricsDownload.h"
#import "Shared/PlaylistImport/PlaylistImport.h"

static NSMutableDictionary<NSString *, NSArray<NSString *> *> *sg_names;
static NSMutableDictionary<NSString *, NSDictionary *> *sg_library;

static NSString *pathOf(NSString *file) {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    return docs.length ? [docs stringByAppendingPathComponent:[@"spoti.pw" stringByAppendingPathComponent:file]] : nil;
}

static NSMutableDictionary *readOnce(NSString *file) {
    NSString *path = pathOf(file);
    NSDictionary *read = path ? [NSDictionary dictionaryWithContentsOfFile:path] : nil;
    return [read isKindOfClass:NSDictionary.class] ? [read mutableCopy] : [NSMutableDictionary dictionary];
}

static void writeLater(NSDictionary *contents, NSString *file) {
    NSDictionary *copy = [contents copy];
    NSString *path = pathOf(file);
    if (!path) return;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES
                                                 attributes:nil error:nil];
        [copy writeToFile:path atomically:YES];
    });
}

#pragma mark - names

static NSMutableDictionary *names(void) {
    if (!sg_names) sg_names = readOnce(@"LyricsNames.plist");
    return sg_names;
}

NSDictionary<NSString *, NSArray<NSString *> *> *SGLyricsSavedNames(void) {
    return [names() copy];
}

void SGLyricsRememberNames(NSDictionary<NSString *, NSArray<NSString *> *> *found) {
    if (!found.count) return;
    [names() addEntriesFromDictionary:found];
    writeLater(sg_names, @"LyricsNames.plist");
}

static void lookUp(NSArray<NSString *> *left, void (^done)(void)) {
    if (!left.count) {
        if (done) done();
        return;
    }
    NSArray<NSString *> *batch = [left subarrayWithRange:NSMakeRange(0, MIN((NSUInteger)50, left.count))];
    NSArray<NSString *> *rest = [left subarrayWithRange:NSMakeRange(batch.count, left.count - batch.count)];
    NSString *address = [@"https://api.spotify.com/v1/tracks?ids=" stringByAppendingString:[batch componentsJoinedByString:@","]];
    SGSpotifyWebAPI(@"GET", address, nil, 2, ^(id json, NSInteger status, NSString *error) {
        if (!(json && status >= 200 && status < 300)) {
            SGLog(@"lyrics download: names not found (HTTP %ld %@)", (long)status, error ?: @"");
            if (done) done();
            return;
        }
        SGLyricsRememberNames(SGLyricsDownloadNamesIn(json));
        lookUp(rest, done);
    });
}

void SGLyricsLookUpNames(NSArray<NSString *> *trackIDs, void (^done)(void)) {
    NSMutableArray<NSString *> *missing = [NSMutableArray array];
    NSDictionary *known = names();
    for (NSString *track in trackIDs) {
        if (!known[track]) [missing addObject:track];
    }
    lookUp(missing, done);
}

#pragma mark - playlists saved

static NSMutableDictionary *library(void) {
    if (!sg_library) {
        sg_library = readOnce(@"LyricsLibrary.plist");
        // The record before this one kept only when each context was last saved, with no songs or name: those
        // contexts catch up (and are recorded) the next time their downloaded page is opened.
        [NSUserDefaults.standardUserDefaults removeObjectForKey:@"spotifyglass.lyrics.savedContexts"];
    }
    return sg_library;
}

void SGLyricsRememberContext(NSString *contextURI, NSString *name, NSArray<NSString *> *songs, BOOL complete) {
    NSString *context = SGLyricsDownloadContext(contextURI);
    if (!context) return;
    NSMutableDictionary *entry = [library()[context] mutableCopy];
    if (!entry && !songs) return;
    if (!entry) entry = [NSMutableDictionary dictionaryWithObjectsAndKeys:context, @"uri", SGLyricsDownloadKind(context), @"kind", nil];
    if (name.length) entry[@"name"] = name;
    if (songs) entry[@"songs"] = [songs copy];
    if (complete) entry[@"date"] = [NSDate date];
    // Newest first in the list: the last saved, or started.
    entry[@"touched"] = [NSDate date];
    sg_library[context] = entry;
    writeLater(sg_library, @"LyricsLibrary.plist");
}

NSArray<NSDictionary *> *SGLyricsSavedContexts(void) {
    return [library().allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSDate *x = a[@"touched"] ?: NSDate.distantPast, *y = b[@"touched"] ?: NSDate.distantPast;
        return [y compare:x];
    }];
}

NSDictionary *SGLyricsSavedContext(NSString *contextURI) {
    NSString *context = SGLyricsDownloadContext(contextURI);
    return context ? library()[context] : nil;
}

NSString *SGLyricsContextName(NSString *contextURI) {
    NSString *context = SGLyricsDownloadContext(contextURI);
    NSString *name = context ? library()[context][@"name"] : nil;
    return name.length ? name : SGLyricsDownloadKind(contextURI) ?: @"Playlist";
}

NSUInteger SGLyricsSavedCountIn(NSDictionary *context) {
    NSUInteger count = 0;
    for (NSString *track in context[@"songs"]) {
        if (SGKaraokeSavedOffline(track)) count++;
    }
    return count;
}

static NSSet<NSString *> *songsOfContexts(NSString *except) {
    NSMutableSet<NSString *> *songs = [NSMutableSet set];
    [library() enumerateKeysAndObjectsUsingBlock:^(NSString *uri, NSDictionary *entry, BOOL *stop) {
        if (![uri isEqualToString:except]) [songs addObjectsFromArray:entry[@"songs"] ?: @[]];
    }];
    return songs;
}

NSArray<NSString *> *SGLyricsLooseTrackIDs(void) {
    NSSet<NSString *> *inContexts = songsOfContexts(nil);
    NSMutableArray<NSString *> *loose = [NSMutableArray array];
    for (NSString *track in SGLyricsSavedTrackIDs()) {
        if (![inContexts containsObject:track]) [loose addObject:track];
    }
    return loose;
}

void SGLyricsForgetContext(NSString *contextURI) {
    NSString *context = SGLyricsDownloadContext(contextURI);
    NSDictionary *entry = context ? library()[context] : nil;
    if (!entry) return;
    SGLyricsDownloadStop(context);
    NSSet<NSString *> *kept = songsOfContexts(context);
    NSUInteger deleted = 0;
    for (NSString *track in entry[@"songs"]) {
        if ([kept containsObject:track] || !SGKaraokeSavedOffline(track)) continue;
        SGLyricsForgetSaved(track);
        deleted++;
    }
    [sg_library removeObjectForKey:context];
    writeLater(sg_library, @"LyricsLibrary.plist");
    SGLog(@"lyrics download: forgot %@, %lu songs' lyrics deleted", context, (unsigned long)deleted);
    [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsDownloadDidChangeNotification object:nil];
}

void SGLyricsForgetAll(void) {
    SGLyricsDownloadStopAll();
    SGLyricsClearCache();
    [library() removeAllObjects];
    writeLater(sg_library, @"LyricsLibrary.plist");
    SGLog(@"lyrics download: every saved lyric deleted");
    [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsDownloadDidChangeNotification object:nil];
}
