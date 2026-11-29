// Genius, the web fallback: plain text, untimed, but it has the words for nearly every song anyone has
// written down, including the ones no timed source carries. Searched by title and artist on its public
// search (the one its own site uses), and the lyrics read off the song's page, where they sit in
// data-lyrics-container blocks. Asked last; anything timed that another source finds is kept over it.
#import "Core/SGCore.h"
#import "LyricsSources.h"

static NSString *const kSearch = @"https://genius.com/api/search/multi";

// The page and the search answer a browser; a bare client is sometimes turned away.
static NSMutableURLRequest *browserRequest(NSURL *url) {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestUseProtocolCachePolicy
                                                       timeoutInterval:15];
    [request setValue:SGLyricsBrowserAgent forHTTPHeaderField:@"User-Agent"];
    [request setValue:@"en-US,en;q=0.9" forHTTPHeaderField:@"Accept-Language"];
    return request;
}

// Calls back on the main queue, nil when it failed.
static void fetch(NSURL *url, void (^done)(NSData *body)) {
    if (!url) {
        done(nil);
        return;
    }
    [[NSURLSession.sharedSession dataTaskWithRequest:browserRequest(url)
                                   completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        SGLyricsNoteReply(response, error);
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        NSData *body = !error && status >= 200 && status < 300 && data.length ? data : nil;
        dispatch_async(dispatch_get_main_queue(), ^{ done(body); });
    }] resume];
}

static NSString *stringIn(id value) {
    return [value isKindOfClass:NSString.class] ? value : nil;
}

// The song hits of a multi search, in Genius's own order.
static NSArray<NSDictionary *> *songHits(id root) {
    NSMutableArray<NSDictionary *> *songs = [NSMutableArray array];
    NSDictionary *response = [root isKindOfClass:NSDictionary.class] ? root[@"response"] : nil;
    NSArray *sections = [response isKindOfClass:NSDictionary.class] ? response[@"sections"] : nil;
    for (NSDictionary *section in [sections isKindOfClass:NSArray.class] ? sections : @[]) {
        if (![section isKindOfClass:NSDictionary.class]) continue;
        NSString *type = stringIn(section[@"type"]);
        if (![type isEqualToString:@"song"] && ![type isEqualToString:@"top_hit"]) continue;
        for (NSDictionary *hit in [section[@"hits"] isKindOfClass:NSArray.class] ? section[@"hits"] : @[]) {
            if (![hit isKindOfClass:NSDictionary.class] || ![stringIn(hit[@"type"]) isEqualToString:@"song"]) continue;
            NSDictionary *song = hit[@"result"];
            if ([song isKindOfClass:NSDictionary.class] && ![songs containsObject:song]) [songs addObject:song];
        }
    }
    return songs;
}

// "Song (feat. X) - Remastered 2011" as a match key: the part before any bracket or dash.
static NSString *bareTitle(NSString *title) {
    NSRange cut = [title rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"([-–—"]];
    NSString *kept = cut.location == NSNotFound || cut.location == 0 ? title : [title substringToIndex:cut.location];
    return SGLyricsMatchKey(kept);
}

// The first hit whose artist is the track's and whose title agrees, by Genius's ranking.
static NSDictionary *matching(NSArray<NSDictionary *> *songs, SGLyricsQuery *query) {
    NSString *wanted = bareTitle(query.title);
    for (NSDictionary *song in songs) {
        NSDictionary *primary = [song[@"primary_artist"] isKindOfClass:NSDictionary.class] ? song[@"primary_artist"] : nil;
        NSString *artist = stringIn(primary[@"name"]) ?: stringIn(song[@"artist_names"]);
        NSString *title = stringIn(song[@"title"]);
        if (!artist.length || !title.length || !stringIn(song[@"url"]).length) continue;
        if (!SGLyricsSameArtist(artist, query.artist) && !SGLyricsSameArtist(stringIn(song[@"artist_names"]), query.artist)) continue;
        NSString *found = bareTitle(title);
        if (wanted.length && found.length && ([found containsString:wanted] || [wanted containsString:found])) return song;
    }
    return nil;
}

static NSString *decodeEntities(NSString *text) {
    static NSDictionary<NSString *, NSString *> *named;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        named = @{@"amp": @"&", @"lt": @"<", @"gt": @">", @"quot": @"\"", @"apos": @"'", @"nbsp": @" ",
                  @"#x27": @"'", @"#39": @"'", @"rsquo": @"’", @"lsquo": @"‘", @"ldquo": @"“",
                  @"rdquo": @"”", @"hellip": @"…", @"mdash": @"—", @"ndash": @"–"};
    });
    NSMutableString *out = [NSMutableString stringWithCapacity:text.length];
    NSScanner *scanner = [NSScanner scannerWithString:text];
    scanner.charactersToBeSkipped = nil;
    while (!scanner.atEnd) {
        NSString *plain = nil;
        if ([scanner scanUpToString:@"&" intoString:&plain]) [out appendString:plain];
        if (scanner.atEnd) break;
        scanner.scanLocation += 1;
        NSString *name = nil;
        NSUInteger mark = scanner.scanLocation;
        if ([scanner scanUpToString:@";" intoString:&name] && !scanner.atEnd && name.length <= 8) {
            scanner.scanLocation += 1;
            NSString *value = named[name];
            if (!value && [name hasPrefix:@"#"]) {
                unsigned int code = 0;
                BOOL hex = [name hasPrefix:@"#x"] || [name hasPrefix:@"#X"];
                NSScanner *number = [NSScanner scannerWithString:[name substringFromIndex:hex ? 2 : 1]];
                int decimal = 0;
                BOOL ok = hex ? [number scanHexInt:&code] : [number scanInt:&decimal];
                if (!hex) code = (unsigned int)MAX(decimal, 0);
                if (ok && code > 0 && code < 0x110000) {
                    UTF32Char c = code;
                    value = [[NSString alloc] initWithBytes:&c length:4 encoding:NSUTF32LittleEndianStringEncoding];
                }
            }
            [out appendString:value ?: [NSString stringWithFormat:@"&%@;", name]];
        } else {
            scanner.scanLocation = mark;
            [out appendString:@"&"];
        }
    }
    return out;
}

// The inner HTML of every lyrics container on the page, each followed to its own closing tag (the
// containers hold divs of their own, so the first </div> is not the end of one).
static NSArray<NSString *> *containers(NSString *html) {
    NSMutableArray<NSString *> *found = [NSMutableArray array];
    NSRange search = NSMakeRange(0, html.length);
    while (YES) {
        NSRange mark = [html rangeOfString:@"data-lyrics-container=\"true\"" options:0 range:search];
        if (mark.location == NSNotFound) break;
        NSRange open = [html rangeOfString:@">" options:0 range:NSMakeRange(NSMaxRange(mark), html.length - NSMaxRange(mark))];
        if (open.location == NSNotFound) break;
        NSUInteger start = NSMaxRange(open), at = start;
        NSInteger depth = 1;
        while (depth > 0 && at < html.length) {
            NSRange next = [html rangeOfString:@"<div" options:0 range:NSMakeRange(at, html.length - at)];
            NSRange close = [html rangeOfString:@"</div>" options:0 range:NSMakeRange(at, html.length - at)];
            if (close.location == NSNotFound) { at = html.length; break; }
            if (next.location != NSNotFound && next.location < close.location) {
                depth++;
                at = NSMaxRange(next);
            } else {
                depth--;
                at = depth ? NSMaxRange(close) : close.location;
            }
        }
        [found addObject:[html substringWithRange:NSMakeRange(start, at - start)]];
        search = NSMakeRange(MIN(at + 1, html.length), html.length - MIN(at + 1, html.length));
    }
    return found;
}

static NSString *replacing(NSString *text, NSString *pattern, NSString *with) {
    NSRegularExpression *expression = [NSRegularExpression regularExpressionWithPattern:pattern
        options:NSRegularExpressionCaseInsensitive | NSRegularExpressionDotMatchesLineSeparators error:nil];
    return [expression stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0, text.length) withTemplate:with];
}

// The page's lyrics as rows: <br> breaks lines, the rest of the markup goes, the [Chorus] style section
// names go, and the blank rows between sections are kept as one break each.
NSArray<NSString *> *SGGeniusLyricsRows(NSString *html) {
    NSMutableArray<NSString *> *rows = [NSMutableArray array];
    for (NSString *block in containers(html ?: @"")) {
        // The header Genius puts inside the first container ("N Contributors", the song's name) is marked
        // to be left out of selection, and is left out here too.
        NSString *text = replacing(block, @"<div[^>]*data-exclude-from-selection=\"true\"[^>]*>.*?</div>", @"");
        text = replacing(text, @"<br\\s*/?>", @"\n");
        text = replacing(text, @"<[^>]+>", @"");
        text = decodeEntities(text);
        for (NSString *raw in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
            NSString *row = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            if ([row hasPrefix:@"["] && [row hasSuffix:@"]"]) row = @"";
            if (!row.length && (!rows.count || !rows.lastObject.length)) continue;
            [rows addObject:row];
        }
        if (rows.count && rows.lastObject.length) [rows addObject:@""];
    }
    while (rows.count && !rows.lastObject.length) [rows removeLastObject];
    return rows;
}

SGLyricsAsk SGGeniusLyricsAsk = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *result)) {
    if (!query.title.length || !query.artist.length) {
        SGLog(@"genius: nothing to search with for %@", query.trackID);
        done(nil);
        return;
    }
    NSString *question = [NSString stringWithFormat:@"%@ %@", SGLyricsLeadArtist(query.artist) ?: query.artist,
                          query.title];
    fetch(SGLyricsURL(kSearch, @{@"q": question, @"per_page": @"5"}), ^(NSData *body) {
        id root = body ? [NSJSONSerialization JSONObjectWithData:body options:0 error:nil] : nil;
        NSDictionary *song = matching(songHits(root), query);
        NSURL *page = song ? [NSURL URLWithString:stringIn(song[@"url"])] : nil;
        if (!page) {
            SGLog(@"genius: no song for %@ by %@", query.title, query.artist);
            done(nil);
            return;
        }
        fetch(page, ^(NSData *html) {
            NSString *text = html ? [[NSString alloc] initWithData:html encoding:NSUTF8StringEncoding] : nil;
            NSArray<NSString *> *rows = SGGeniusLyricsRows(text);
            if (!rows.count) {
                SGLog(@"genius: %@ has no lyrics on its page", page.lastPathComponent);
                done(nil);
                return;
            }
            SGLyricsResult *result = [SGLyricsResult new];
            NSMutableArray<NSNumber *> *starts = [NSMutableArray array];
            NSMutableArray<NSString *> *texts = [NSMutableArray array];
            for (NSString *row in rows) {
                [starts addObject:@0];
                [texts addObject:row.length ? row : @"♪"];
            }
            result.starts = starts;
            result.texts = texts;
            result.karaokeLines = SGKaraokeStaticLines(texts);
            result.creditLinks = @[({
                SGLyricsLink *link = [SGLyricsLink new];
                link.title = @"Genius";
                link.url = page;
                link;
            })];
            SGLog(@"genius: %@ gave %lu untimed lines", page.lastPathComponent, (unsigned long)texts.count);
            done(result);
        });
    });
};
