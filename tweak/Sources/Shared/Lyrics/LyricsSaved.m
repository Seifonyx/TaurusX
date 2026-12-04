// LyricsDownload.h's names of the songs with lyrics saved: a plist beside the lyrics, read once.
#import "Core/SGCore.h"
#import "Shared/Lyrics/LyricsDownload.h"
#import "Shared/PlaylistImport/PlaylistImport.h"

static NSMutableDictionary<NSString *, NSArray<NSString *> *> *sg_names;

static NSString *namesPath(void) {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    return docs.length ? [docs stringByAppendingPathComponent:@"spoti.pw/LyricsNames.plist"] : nil;
}

static NSMutableDictionary *names(void) {
    if (!sg_names) {
        NSString *path = namesPath();
        NSDictionary *read = path ? [NSDictionary dictionaryWithContentsOfFile:path] : nil;
        sg_names = [read isKindOfClass:NSDictionary.class] ? [read mutableCopy] : [NSMutableDictionary dictionary];
    }
    return sg_names;
}

NSDictionary<NSString *, NSArray<NSString *> *> *SGLyricsSavedNames(void) {
    return [names() copy];
}

void SGLyricsRememberNames(NSDictionary<NSString *, NSArray<NSString *> *> *found) {
    if (!found.count) return;
    [names() addEntriesFromDictionary:found];
    NSDictionary *copy = [sg_names copy];
    NSString *path = namesPath();
    if (!path) return;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        [copy writeToFile:path atomically:YES];
    });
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
