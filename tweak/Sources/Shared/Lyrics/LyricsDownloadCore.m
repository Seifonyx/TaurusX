// LyricsDownload.h's pure parts: what a context is and how its songs are read, for the harness too.
#import "Shared/Lyrics/LyricsDownload.h"

static NSArray<NSString *> *partsOf(NSString *uri) {
    return [uri isKindOfClass:NSString.class] ? [uri componentsSeparatedByString:@":"] : @[];
}

static BOOL isLiked(NSArray<NSString *> *parts) {
    // spotify:collection:tracks (or spotify:collection), or the older spotify:user:<name>:collection; not Your Episodes'
    // spotify:collection:podcasts:episodes or the other collections.
    if (parts.count < 2 || ![parts[0] isEqualToString:@"spotify"]) return NO;
    if ([parts[1] isEqualToString:@"collection"]) return parts.count == 2 || (parts.count == 3 && [parts[2] isEqualToString:@"tracks"]);
    return parts.count == 4 && [parts[1] isEqualToString:@"user"] && [parts[3] isEqualToString:@"collection"];
}

NSString *SGLyricsDownloadKind(NSString *contextURI) {
    NSArray<NSString *> *parts = partsOf(contextURI);
    if (isLiked(parts)) return @"Liked Songs";
    if (parts.count != 3 || ![parts[0] isEqualToString:@"spotify"] || !parts[2].length) return nil;
    if ([parts[1] isEqualToString:@"playlist"]) return @"Playlist";
    if ([parts[1] isEqualToString:@"album"]) return @"Album";
    return nil;
}

NSString *SGLyricsDownloadFirstPage(NSString *contextURI) {
    NSArray<NSString *> *parts = partsOf(contextURI);
    if (isLiked(parts)) return @"https://api.spotify.com/v1/me/tracks?limit=50";
    NSString *kind = SGLyricsDownloadKind(contextURI);
    if ([kind isEqualToString:@"Playlist"])
        return [NSString stringWithFormat:@"https://api.spotify.com/v1/playlists/%@/items?limit=100", parts[2]];
    if ([kind isEqualToString:@"Album"])
        return [NSString stringWithFormat:@"https://api.spotify.com/v1/albums/%@/tracks?limit=50", parts[2]];
    return nil;
}

NSString *SGLyricsDownloadContext(NSString *contextURI) {
    if (!SGLyricsDownloadKind(contextURI)) return nil;
    return isLiked(partsOf(contextURI)) ? @"spotify:collection:tracks" : [contextURI copy];
}

NSString *SGLyricsDownloadNameAddress(NSString *contextURI) {
    NSArray<NSString *> *parts = partsOf(contextURI);
    NSString *kind = SGLyricsDownloadKind(contextURI);
    if ([kind isEqualToString:@"Playlist"])
        return [NSString stringWithFormat:@"https://api.spotify.com/v1/playlists/%@?fields=name", parts[2]];
    if ([kind isEqualToString:@"Album"]) return [NSString stringWithFormat:@"https://api.spotify.com/v1/albums/%@", parts[2]];
    return nil;
}

NSString *SGLyricsDownloadCount(NSUInteger done, NSUInteger total) {
    if (total == 1 && done == 1) return @"1 song";
    if (done == total) return [NSString stringWithFormat:@"%lu songs", (unsigned long)total];
    return [NSString stringWithFormat:@"%lu of %lu %@", (unsigned long)done, (unsigned long)total, total == 1 ? @"song" : @"songs"];
}

NSString *SGLyricsDownloadContextForTap(NSString *identifier, NSString *pageURI) {
    static NSString *const prefix = @"DownloadButton.Granular.";
    if (![identifier isKindOfClass:NSString.class] || ![identifier hasPrefix:prefix]) return nil;
    NSString *state = [identifier substringFromIndex:prefix.length];
    // None or Error: the tap starts (or retries) a download. Waiting, Downloading or Downloaded: it stops or removes one.
    if (![state isEqualToString:@"None"] && ![state isEqualToString:@"Error"]) return nil;
    if (!SGLyricsDownloadKind(pageURI)) return nil;
    return isLiked(partsOf(pageURI)) ? @"spotify:collection:tracks" : pageURI;
}

NSString *SGLyricsDownloadContextShown(NSString *identifier, NSString *pageURI) {
    if (![identifier isKindOfClass:NSString.class] || ![identifier isEqualToString:@"DownloadButton.Granular.Downloaded"]) return nil;
    if (!SGLyricsDownloadKind(pageURI)) return nil;
    return isLiked(partsOf(pageURI)) ? @"spotify:collection:tracks" : pageURI;
}

BOOL SGLyricsDownloadDue(NSDate *last, NSDate *now) {
    if (![last isKindOfClass:NSDate.class]) return YES;
    NSTimeInterval since = [now timeIntervalSinceDate:last];
    // A clock set back reads as due.
    return since < 0 || since >= 12 * 60 * 60;
}

NSDictionary<NSString *, NSArray<NSString *> *> *SGLyricsDownloadNamesIn(id json) {
    if (![json isKindOfClass:NSDictionary.class]) return @{};
    NSArray *items = [json[@"items"] isKindOfClass:NSArray.class] ? json[@"items"] : [json[@"tracks"] isKindOfClass:NSArray.class] ? json[@"tracks"] : @[];
    NSMutableDictionary<NSString *, NSArray<NSString *> *> *names = [NSMutableDictionary dictionary];
    for (id item in items) {
        if (![item isKindOfClass:NSDictionary.class]) continue;
        id song = [item[@"track"] isKindOfClass:NSDictionary.class] ? item[@"track"]
                : [item[@"item"] isKindOfClass:NSDictionary.class] ? item[@"item"] : item;
        NSString *identifier = [song[@"id"] isKindOfClass:NSString.class] ? song[@"id"] : nil;
        NSString *name = [song[@"name"] isKindOfClass:NSString.class] ? song[@"name"] : nil;
        if (!identifier.length || !name.length) continue;
        NSMutableArray<NSString *> *artists = [NSMutableArray array];
        for (id artist in [song[@"artists"] isKindOfClass:NSArray.class] ? song[@"artists"] : @[]) {
            if ([artist isKindOfClass:NSDictionary.class] && [artist[@"name"] isKindOfClass:NSString.class]) [artists addObject:artist[@"name"]];
        }
        names[identifier] = @[name, [artists componentsJoinedByString:@", "]];
    }
    return names;
}

NSArray<NSString *> *SGLyricsDownloadTrackIDsIn(id json, NSString **next) {
    if (next) *next = nil;
    if (![json isKindOfClass:NSDictionary.class]) return @[];
    NSArray *items = [json[@"items"] isKindOfClass:NSArray.class] ? json[@"items"] : @[];
    NSMutableArray<NSString *> *ids = [NSMutableArray arrayWithCapacity:items.count];
    for (id item in items) {
        if (![item isKindOfClass:NSDictionary.class]) continue;
        // A playlist's and Liked Songs' items hold the song under "track" ("item" in the newer answer); an album's
        // items are the songs themselves.
        id song = [item[@"track"] isKindOfClass:NSDictionary.class] ? item[@"track"]
                : [item[@"item"] isKindOfClass:NSDictionary.class] ? item[@"item"] : item;
        NSString *type = [song[@"type"] isKindOfClass:NSString.class] ? song[@"type"] : @"track";
        NSString *identifier = [song[@"id"] isKindOfClass:NSString.class] ? song[@"id"] : nil;
        // Episodes and local files have no lyrics to ask Spotify for.
        if (![type isEqualToString:@"track"] || !identifier.length || [song[@"is_local"] boolValue]) continue;
        if (![ids containsObject:identifier]) [ids addObject:identifier];
    }
    if (next && [json[@"next"] isKindOfClass:NSString.class]) *next = json[@"next"];
    return ids;
}
