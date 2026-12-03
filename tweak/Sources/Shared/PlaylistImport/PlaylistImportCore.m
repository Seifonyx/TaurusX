// The pure half of PlaylistImport.h: links recognised, the services' answers read, Spotify's answer ranked.
#import "PlaylistImport.h"
#import "Shared/LocalFiles/LocalMatch.h"

@implementation SGImportLink
@end

@implementation SGImportTrack
@end

static NSString *textIn(id value) {
    return [value isKindOfClass:NSString.class] ? value : nil;
}

static NSDictionary *dictionaryIn(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

static NSArray *arrayIn(id value) {
    return [value isKindOfClass:NSArray.class] ? value : nil;
}

static NSInteger integerIn(id value) {
    return [value respondsToSelector:@selector(integerValue)] ? [value integerValue] : 0;
}

static NSString *captured(NSString *pattern, NSString *text, NSUInteger group) {
    if (!text.length) return nil;
    NSRegularExpression *expression = [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:nil];
    NSTextCheckingResult *found = [expression firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
    if (!found || group >= found.numberOfRanges || [found rangeAtIndex:group].location == NSNotFound) return nil;
    return [text substringWithRange:[found rangeAtIndex:group]];
}

#pragma mark - links

SGImportLink *SGImportLinkFrom(NSString *input) {
    if (!input.length) return nil;
    NSDataDetector *detector = [NSDataDetector dataDetectorWithTypes:NSTextCheckingTypeLink error:nil];
    NSArray<NSTextCheckingResult *> *found = [detector matchesInString:input options:0 range:NSMakeRange(0, input.length)];
    for (NSTextCheckingResult *result in found) {
        NSURL *url = result.URL;
        NSString *host = url.host.lowercaseString ?: @"";
        NSString *path = url.path ?: @"";
        SGImportLink *link = [SGImportLink new];
        link.url = url;
        if ([host isEqualToString:@"deezer.com"] || [host hasSuffix:@".deezer.com"] || [host hasSuffix:@"page.link"]) {
            if ([host hasSuffix:@"page.link"] && ![host containsString:@"dzr"] && ![host containsString:@"deezer"]) continue;
            link.source = SGImportSourceDeezer;
            NSString *kind = captured(@"/(playlist|album)/(\\d+)", path, 1);
            if (kind) {
                link.album = [kind.lowercaseString isEqualToString:@"album"];
                link.identifier = captured(@"/(playlist|album)/(\\d+)", path, 2);
                return link;
            }
            // A short link (link.deezer.com/s/..., deezer.page.link/...) is followed to the page it stands for.
            if ([host hasPrefix:@"link."] || [host hasSuffix:@"page.link"]) return link;
            continue;
        }
        if ([host isEqualToString:@"music.apple.com"] || [host hasSuffix:@".music.apple.com"]) {
            link.source = SGImportSourceAppleMusic;
            NSString *playlist = captured(@"/playlist/(?:[^/]+/)?(pl\\.[A-Za-z0-9._-]+)", path, 1);
            if (playlist) {
                link.identifier = playlist;
                return link;
            }
            NSString *album = captured(@"/album/(?:[^/]+/)?(\\d+)", path, 1);
            if (album) {
                link.album = YES;
                link.identifier = album;
                return link;
            }
            continue;
        }
        if ([host isEqualToString:@"youtube.com"] || [host hasSuffix:@".youtube.com"]) {
            NSURLComponents *components = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
            for (NSURLQueryItem *item in components.queryItems) {
                if (![item.name isEqualToString:@"list"] || !item.value.length) continue;
                link.source = SGImportSourceYouTube;
                link.identifier = item.value;
                return link;
            }
        }
    }
    return nil;
}

NSString *SGImportSourceName(SGImportSource source) {
    switch (source) {
        case SGImportSourceDeezer: return @"Deezer";
        case SGImportSourceAppleMusic: return @"Apple Music";
        case SGImportSourceYouTube: return @"YouTube Music";
        case SGImportSourceNone: break;
    }
    return @"another service";
}

#pragma mark - the services' answers

static SGImportTrack *trackWith(NSString *title, NSString *artist, NSString *album, NSInteger seconds) {
    if (!title.length || !artist.length) return nil;
    SGImportTrack *track = [SGImportTrack new];
    track.title = title;
    track.artist = artist;
    track.album = album ?: @"";
    track.seconds = MAX(0, seconds);
    return track;
}

NSArray<SGImportTrack *> *SGImportDeezerTracks(NSDictionary *json, NSString **next) {
    if (next) *next = nil;
    if (![json isKindOfClass:NSDictionary.class]) return @[];
    NSArray *data = arrayIn(json[@"data"]);
    NSString *albumTitle = nil;
    if (!data) {
        data = arrayIn(dictionaryIn(json[@"tracks"])[@"data"]);
        albumTitle = textIn(json[@"title"]);
    }
    NSMutableArray<SGImportTrack *> *tracks = [NSMutableArray array];
    for (id entry in data) {
        NSDictionary *item = dictionaryIn(entry);
        NSString *album = textIn(dictionaryIn(item[@"album"])[@"title"]) ?: albumTitle;
        SGImportTrack *track = trackWith(textIn(item[@"title"]), textIn(dictionaryIn(item[@"artist"])[@"name"]), album, integerIn(item[@"duration"]));
        if (track) [tracks addObject:track];
    }
    if (next) *next = textIn(json[@"next"]);
    return tracks;
}

NSArray<SGImportTrack *> *SGImportAppleLookupTracks(NSDictionary *json, NSString **name) {
    if (name) *name = nil;
    NSMutableArray<SGImportTrack *> *tracks = [NSMutableArray array];
    for (id entry in arrayIn(dictionaryIn(json)[@"results"])) {
        NSDictionary *item = dictionaryIn(entry);
        NSString *wrapper = textIn(item[@"wrapperType"]);
        if ([wrapper isEqualToString:@"collection"]) {
            if (name && !*name) *name = textIn(item[@"collectionName"]);
            continue;
        }
        if (![wrapper isEqualToString:@"track"]) continue;
        SGImportTrack *track = trackWith(textIn(item[@"trackName"]), textIn(item[@"artistName"]), textIn(item[@"collectionName"]),
                                         integerIn(item[@"trackTimeMillis"]) / 1000);
        if (track) [tracks addObject:track];
    }
    return tracks;
}

static void walk(id node, void (^visit)(NSDictionary *dictionary)) {
    if ([node isKindOfClass:NSDictionary.class]) {
        visit(node);
        for (id value in [(NSDictionary *)node allValues]) walk(value, visit);
    } else if ([node isKindOfClass:NSArray.class]) {
        for (id value in (NSArray *)node) walk(value, visit);
    }
}

static NSString *unescaped(NSString *html) {
    NSString *text = html ?: @"";
    NSDictionary<NSString *, NSString *> *entities = @{@"&quot;": @"\"", @"&#39;": @"'", @"&#x27;": @"'", @"&apos;": @"'",
                                                       @"&lt;": @"<", @"&gt;": @">", @"&nbsp;": @" "};
    for (NSString *entity in entities) text = [text stringByReplacingOccurrencesOfString:entity withString:entities[entity]];
    text = [text stringByReplacingOccurrencesOfString:@"&amp;" withString:@"&"];
    NSCharacterSet *marks = [NSCharacterSet characterSetWithCharactersInString:@"\u200e\u200f \n\t"];
    return [text stringByTrimmingCharactersInSet:marks];
}

// The page's own title (og:title), less the service's name around it.
static NSString *pageTitle(NSString *html) {
    NSString *title = captured(@"<meta[^>]+property=\"og:title\"[^>]+content=\"([^\"]*)\"", html, 1)
                   ?: captured(@"<meta[^>]+content=\"([^\"]*)\"[^>]+property=\"og:title\"", html, 1)
                   ?: captured(@"<title>([^<]*)</title>", html, 1);
    title = unescaped(title);
    for (NSString *suffix in @[@" - Playlist - Apple Music", @" - Album by", @" on Apple Music", @" - Apple Music", @" - YouTube Music", @" - YouTube"]) {
        NSRange range = [title rangeOfString:suffix];
        if (range.location != NSNotFound && range.location > 0) title = [title substringToIndex:range.location];
    }
    return unescaped(title);
}

// The JSON inside the first <script> that `marker` names, from its first `opening` to its </script>.
static id scriptJSON(NSString *html, NSString *marker, NSString *opening) {
    NSRange at = [html rangeOfString:marker];
    if (at.location == NSNotFound) return nil;
    NSRange start = [html rangeOfString:opening options:0 range:NSMakeRange(NSMaxRange(at), html.length - NSMaxRange(at))];
    if (start.location == NSNotFound) return nil;
    NSRange end = [html rangeOfString:@"</script>" options:0 range:NSMakeRange(start.location, html.length - start.location)];
    if (end.location == NSNotFound) return nil;
    NSString *body = [[html substringWithRange:NSMakeRange(start.location, end.location - start.location)]
                      stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    while ([body hasSuffix:@";"]) body = [body substringToIndex:body.length - 1];
    NSData *data = [body dataUsingEncoding:NSUTF8StringEncoding];
    return data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
}

NSInteger SGImportISODuration(NSString *text) {
    if (![text isKindOfClass:NSString.class]) return 0;
    NSString *hours = captured(@"PT(?:(\\d+)H)?(?:(\\d+)M)?(?:(\\d+)S)?", text, 1), *minutes = captured(@"PT(?:(\\d+)H)?(?:(\\d+)M)?(?:(\\d+)S)?", text, 2),
             *seconds = captured(@"PT(?:(\\d+)H)?(?:(\\d+)M)?(?:(\\d+)S)?", text, 3);
    return hours.integerValue * 3600 + minutes.integerValue * 60 + seconds.integerValue;
}

NSArray<SGImportTrack *> *SGImportAppleTracks(NSString *html, NSString **name) {
    if (name) *name = html.length ? pageTitle(html) : nil;
    NSMutableArray<SGImportTrack *> *tracks = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    // The page's own data: each song of the list is an item with its title, its artist's name and its length in ms.
    id data = scriptJSON(html, @"id=\"serialized-server-data\"", @"[") ?: scriptJSON(html, @"id=\"serialized-server-data\"", @"{");
    walk(data, ^(NSDictionary *item) {
        NSString *title = textIn(item[@"title"]), *artist = textIn(item[@"artistName"]);
        if (!title.length || !artist.length || ![item[@"duration"] respondsToSelector:@selector(integerValue)]) return;
        NSInteger duration = integerIn(item[@"duration"]);
        NSString *key = [NSString stringWithFormat:@"%@\n%@\n%ld", title, artist, (long)duration];
        if ([seen containsObject:key]) return;
        [seen addObject:key];
        SGImportTrack *track = trackWith(title, artist, textIn(item[@"albumName"]), duration >= 10000 ? duration / 1000 : duration);
        if (track) [tracks addObject:track];
    });
    if (tracks.count) return tracks;
    // Else its schema.org description: MusicPlaylist's track, each a MusicRecording with byArtist.
    id schema = scriptJSON(html, @"application/ld+json", @"{");
    for (id entry in arrayIn(dictionaryIn(schema)[@"track"]) ?: arrayIn(dictionaryIn(schema)[@"tracks"])) {
        NSDictionary *item = dictionaryIn(entry);
        id by = item[@"byArtist"];
        NSDictionary *artist = dictionaryIn(by) ?: dictionaryIn(arrayIn(by).firstObject);
        SGImportTrack *track = trackWith(unescaped(textIn(item[@"name"])), unescaped(textIn(artist[@"name"])), nil,
                                         SGImportISODuration(textIn(item[@"duration"])));
        if (track) [tracks addObject:track];
    }
    return tracks;
}

static NSString *runsText(NSDictionary *node) {
    NSString *simple = textIn(node[@"simpleText"]);
    if (simple) return simple;
    NSMutableString *text = [NSMutableString string];
    for (id run in arrayIn(node[@"runs"])) [text appendString:textIn(dictionaryIn(run)[@"text"]) ?: @""];
    return text.length ? text : nil;
}

NSArray<SGImportTrack *> *SGImportYouTubeTracks(NSString *html, NSString **name) {
    if (name) *name = html.length ? pageTitle(html) : nil;
    id data = scriptJSON(html, @"ytInitialData", @"{");
    NSMutableArray<NSDictionary *> *renderers = [NSMutableArray array];
    walk(data, ^(NSDictionary *item) {
        NSDictionary *renderer = dictionaryIn(item[@"playlistVideoRenderer"]);
        if (renderer) [renderers addObject:renderer];
    });
    NSMutableArray<SGImportTrack *> *tracks = [NSMutableArray array];
    for (NSDictionary *renderer in renderers) {
        NSString *title = runsText(dictionaryIn(renderer[@"title"]));
        NSString *channel = runsText(dictionaryIn(renderer[@"shortBylineText"])) ?: @"";
        if (!title.length || ([title hasPrefix:@"["] && [title hasSuffix:@"]"])) continue;   // [Deleted video], [Private video]
        NSString *artist = channel;
        if ([channel hasSuffix:@" - Topic"]) {
            // YouTube Music's own uploads: the channel is the artist's, the title the song's.
            artist = [channel substringToIndex:channel.length - 8];
        } else {
            NSRange dash = [title rangeOfString:@" - "];
            if (dash.location == NSNotFound) dash = [title rangeOfString:@" – "];
            if (dash.location != NSNotFound && dash.location > 0) {
                artist = [title substringToIndex:dash.location];
                title = [title substringFromIndex:NSMaxRange(dash)];
            } else if ([artist hasSuffix:@"VEVO"]) {
                artist = [artist substringToIndex:artist.length - 4];
            }
        }
        SGImportTrack *track = trackWith(SGLocalFileCleanTitle(title), artist, nil, integerIn(renderer[@"lengthSeconds"]));
        if (track) [tracks addObject:track];
    }
    return tracks;
}

#pragma mark - Spotify's answer

// What a catalog adds after a dash for the same recording: "Song - Remastered 2011", "Song - Radio Edit".
static NSString *withoutEdition(NSString *name) {
    NSString *plain = [name stringByReplacingOccurrencesOfString:@"\\s+-\\s+[^-]*\\b(remaster(ed)?|mono|stereo|single version|radio edit|"
                                                                  @"\\d{4} (version|mix)|bonus track|from [^-]+)\\b[^-]*$"
                                                      withString:@"" options:NSRegularExpressionSearch | NSCaseInsensitiveSearch
                                                           range:NSMakeRange(0, name.length)];
    return plain.length ? plain : name;
}

NSDictionary *SGImportBestMatch(SGImportTrack *track, NSDictionary *answer) {
    NSMutableArray<NSDictionary *> *results = [NSMutableArray array];
    for (id entry in arrayIn(dictionaryIn(dictionaryIn(answer)[@"tracks"])[@"items"])) {
        NSDictionary *item = dictionaryIn(entry);
        NSString *name = textIn(item[@"name"]), *uri = textIn(item[@"uri"]);
        NSString *artist = textIn(dictionaryIn(arrayIn(item[@"artists"]).firstObject)[@"name"]);
        if (!name.length || !uri.length || !artist.length) continue;
        [results addObject:@{@"trackName": withoutEdition(name), @"artistName": artist,
                             @"collectionName": textIn(dictionaryIn(item[@"album"])[@"name"]) ?: @"",
                             @"trackTimeMillis": @(integerIn(item[@"duration_ms"])), @"uri": uri, @"fullName": name}];
    }
    NSDictionary *best = SGLocalFileRankMatches(results, track.title, track.artist, track.seconds).firstObject;
    if (!best[@"uri"]) return nil;
    double titleScore = [best[@"titleScore"] doubleValue], artistScore = [best[@"artistScore"] doubleValue];
    NSInteger delta = [best[@"delta"] integerValue];
    if (titleScore < 0.75 || artistScore < 0.5 || delta > 15) return nil;
    NSMutableDictionary *match = [best mutableCopy];
    match[@"sure"] = @(SGLocalFileMatchConfident(best, track.seconds) || (track.seconds == 0 && titleScore >= 0.9 && artistScore >= 0.8));
    for (NSDictionary *result in results) {
        if ([result[@"uri"] isEqualToString:best[@"uri"]]) match[@"title"] = result[@"fullName"];
    }
    return match;
}
