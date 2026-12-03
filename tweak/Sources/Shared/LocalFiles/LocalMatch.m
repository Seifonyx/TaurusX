// LocalMatch.h says what this is for.
#import <UIKit/UIKit.h>
#import "LocalMatch.h"

static NSString *const kNoise = @"official|video|audio|lyrics?|visuali[sz]er|hd|hq|4k|1080p|720p|mv|m/v|clip|"
                                @"explicit|clean|full song|\\d+\\s*kbps|free download|out now";

static NSString *collapsed(NSString *text) {
    NSArray<NSString *> *parts = [text componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return [[parts filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]] componentsJoinedByString:@" "];
}

NSString *SGLocalFileCleanTitle(NSString *raw) {
    if (!raw.length) return raw ?: @"";
    NSString *text = [raw stringByReplacingOccurrencesOfString:@"_" withString:@" "];
    // Brackets that only say what kind of upload it was.
    NSString *noisy = [NSString stringWithFormat:@"\\s*[\\(\\[][^\\)\\]]*\\b(%@)\\b[^\\)\\]]*[\\)\\]]", kNoise];
    text = [text stringByReplacingOccurrencesOfString:noisy withString:@""
                                              options:NSRegularExpressionSearch | NSCaseInsensitiveSearch range:NSMakeRange(0, text.length)];
    // A track number in front: "1. ", "03 - ", "12) ", or "07 " with its leading zero, only when words follow. A
    // number and a space alone stay: "99 Problems" is the song's name.
    text = [text stringByReplacingOccurrencesOfString:@"^\\s*(?:\\d{1,3}\\s*[.)\\-–]\\s*|0\\d\\s+)(?=\\D)" withString:@""
                                              options:NSRegularExpressionSearch range:NSMakeRange(0, text.length)];
    text = collapsed(text);
    text = [text stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" -–"]];
    return text.length ? text : collapsed(raw);
}

// Lower case, accents off, punctuation to spaces, split.
static NSArray<NSString *> *wordsOf(NSString *text) {
    if (!text.length) return @[];
    NSString *folded = [text stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch
                                                 locale:[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]];
    NSMutableString *plain = [NSMutableString stringWithCapacity:folded.length];
    [folded enumerateSubstringsInRange:NSMakeRange(0, folded.length) options:NSStringEnumerationByComposedCharacterSequences
                            usingBlock:^(NSString *ch, NSRange r, NSRange e, BOOL *stop) {
        unichar c = [ch characterAtIndex:0];
        BOOL keep = ch.length > 1 || [NSCharacterSet.alphanumericCharacterSet characterIsMember:c];
        [plain appendString:keep ? ch : @" "];
    }];
    NSMutableArray<NSString *> *words = [NSMutableArray array];
    for (NSString *word in [plain componentsSeparatedByString:@" "]) {
        if (!word.length || [word isEqualToString:@"the"] || [word isEqualToString:@"feat"] || [word isEqualToString:@"ft"]) continue;
        [words addObject:word];
    }
    return words;
}

// Shared words over the words of the shorter side: 1 when one name holds the other.
static double overlap(NSString *a, NSString *b) {
    NSArray<NSString *> *x = wordsOf(a), *y = wordsOf(b);
    if (!x.count || !y.count) return 0;
    NSCountedSet *pool = [NSCountedSet setWithArray:y];
    NSUInteger shared = 0;
    for (NSString *word in x) {
        if ([pool countForObject:word]) {
            shared++;
            [pool removeObject:word];
        }
    }
    // Both lengths count, so "Song" does not fully match "Song (Live at Wembley 1986)".
    return (double)shared * 2 / (double)(x.count + y.count) * 0.6 + (double)shared / (double)MIN(x.count, y.count) * 0.4;
}

static NSString *withoutBrackets(NSString *text) {
    NSString *plain = [text stringByReplacingOccurrencesOfString:@"\\s*[\\(\\[][^\\)\\]]*[\\)\\]]" withString:@""
                                                         options:NSRegularExpressionSearch range:NSMakeRange(0, text.length)];
    return plain.length ? plain : text;
}

NSArray<NSDictionary<NSString *, id> *> *SGLocalFileRankMatches(NSArray<NSDictionary *> *results, NSString *title,
                                                                NSString *artist, NSInteger seconds) {
    NSString *clean = SGLocalFileCleanTitle(title);
    NSMutableArray<NSDictionary *> *ranked = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (NSDictionary *result in results) {
        if (![result isKindOfClass:NSDictionary.class]) continue;
        NSString *name = [result[@"trackName"] isKindOfClass:NSString.class] ? result[@"trackName"] : nil;
        NSString *by = [result[@"artistName"] isKindOfClass:NSString.class] ? result[@"artistName"] : nil;
        if (!name.length || !by.length) continue;
        NSString *album = [result[@"collectionName"] isKindOfClass:NSString.class] ? result[@"collectionName"] : @"";
        NSInteger length = [result[@"trackTimeMillis"] respondsToSelector:@selector(integerValue)]
            ? (NSInteger)llround([result[@"trackTimeMillis"] doubleValue] / 1000) : 0;
        NSString *key = [NSString stringWithFormat:@"%@\n%@\n%@\n%ld", name.lowercaseString, by.lowercaseString,
                         album.lowercaseString, (long)length];
        if ([seen containsObject:key]) continue;
        [seen addObject:key];
        double titleScore = MAX(overlap(clean, name), overlap(clean, withoutBrackets(name)) * 0.97);
        // The file's artist is often missing, or the title holds it ("Artist - Song" read as the title).
        double artistScore = artist.length ? overlap(artist, by) : MIN(overlap(clean, by), 1.0) * 0.6 + 0.2;
        NSInteger delta = seconds > 0 && length > 0 ? labs(length - seconds) : -1;
        double lengthScore = delta < 0 ? 0.5 : delta <= 2 ? 1 : MAX(0.0, 1 - (double)(delta - 2) / 20);
        double score = titleScore * 0.5 + artistScore * 0.25 + lengthScore * 0.25;
        NSMutableDictionary *match = [@{
            @"title": name, @"artist": by, @"album": album, @"seconds": @(length), @"score": @(score),
            @"titleScore": @(titleScore), @"artistScore": @(artistScore), @"delta": @(delta),
        } mutableCopy];
        // A catalog's own address for the song, kept for a caller that ranks another catalog's results (a playlist import).
        if ([result[@"uri"] isKindOfClass:NSString.class]) match[@"uri"] = result[@"uri"];
        NSString *art = [result[@"artworkUrl100"] isKindOfClass:NSString.class] ? result[@"artworkUrl100"] : nil;
        if (art.length) match[@"artwork"] = [art stringByReplacingOccurrencesOfString:@"100x100bb" withString:@"1200x1200bb"];
        [ranked addObject:match];
    }
    [ranked sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [b[@"score"] compare:a[@"score"]];
    }];
    return ranked;
}

BOOL SGLocalFileMatchConfident(NSDictionary<NSString *, id> *match, NSInteger seconds) {
    if (!match) return NO;
    NSInteger delta = [match[@"delta"] integerValue];
    return [match[@"titleScore"] doubleValue] >= 0.8 && [match[@"artistScore"] doubleValue] >= 0.6
        && seconds > 0 && delta >= 0 && delta <= 3;
}

static void search(NSString *term, void (^done)(NSArray *results)) {
    NSURLComponents *url = [NSURLComponents componentsWithString:@"https://itunes.apple.com/search"];
    NSMutableArray<NSURLQueryItem *> *query = [NSMutableArray arrayWithArray:@[
        [NSURLQueryItem queryItemWithName:@"media" value:@"music"],
        [NSURLQueryItem queryItemWithName:@"entity" value:@"song"],
        [NSURLQueryItem queryItemWithName:@"limit" value:@"20"],
        [NSURLQueryItem queryItemWithName:@"term" value:term],
    ]];
    // The phone's own store first: songs sold in one country only are not in the others' catalogs.
    NSString *country = [NSLocale.currentLocale objectForKey:NSLocaleCountryCode];
    if (country.length == 2) [query addObject:[NSURLQueryItem queryItemWithName:@"country" value:country.lowercaseString]];
    url.queryItems = query;
    if (!url.URL) {
        done(@[]);
        return;
    }
    [[NSURLSession.sharedSession dataTaskWithURL:url.URL completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSArray *results = [json isKindOfClass:NSDictionary.class] && [json[@"results"] isKindOfClass:NSArray.class] ? json[@"results"] : @[];
        done(results);
    }] resume];
}

void SGLocalFileFindMatches(NSString *title, NSString *artist, NSInteger seconds,
                            void (^done)(NSArray<NSDictionary<NSString *, id> *> *matches)) {
    NSString *clean = SGLocalFileCleanTitle(title);
    NSString *term = collapsed([NSString stringWithFormat:@"%@ %@", artist ?: @"", clean ?: @""]);
    void (^finish)(NSArray *) = ^(NSArray *results) {
        NSArray *ranked = SGLocalFileRankMatches(results, title, artist, seconds);
        dispatch_async(dispatch_get_main_queue(), ^{ done(ranked); });
    };
    search(term, ^(NSArray *results) {
        // A wrong artist tag finds nothing together with the title: the title alone is asked next.
        if (results.count || !artist.length || !clean.length) {
            finish(results);
            return;
        }
        search(clean, finish);
    });
}

void SGLocalFileMatchCover(NSDictionary<NSString *, id> *match, void (^done)(id image)) {
    NSURL *url = [match[@"artwork"] isKindOfClass:NSString.class] ? [NSURL URLWithString:match[@"artwork"]] : nil;
    if (!url) {
        done(nil);
        return;
    }
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        UIImage *image = data.length ? [UIImage imageWithData:data] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{ done(image); });
    }] resume];
}

NSArray<NSString *> *SGLocalFilePlaceImports(NSArray<NSURL *> *files, NSString *folder, NSArray<NSString *> **skipped) {
    static NSSet<NSString *> *audio;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        audio = [NSSet setWithObjects:@"mp3", @"m4a", @"flac", @"wav", @"aac", @"ogg", @"alac", @"aif", @"aiff", @"opus", nil];
    });
    NSFileManager *manager = NSFileManager.defaultManager;
    NSMutableArray<NSString *> *placed = [NSMutableArray array], *left = [NSMutableArray array];
    [manager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
    for (NSURL *file in files) {
        NSString *name = file.lastPathComponent;
        if (!name.length || ![audio containsObject:name.pathExtension.lowercaseString]) {
            if (name.length) [left addObject:name];
            continue;
        }
        NSString *base = name.stringByDeletingPathExtension, *extension = name.pathExtension;
        NSString *given = name;
        for (NSUInteger n = 2; [manager fileExistsAtPath:[folder stringByAppendingPathComponent:given]] && n < 1000; n++)
            given = [[NSString stringWithFormat:@"%@ %lu", base, (unsigned long)n] stringByAppendingPathExtension:extension];
        NSString *destination = [folder stringByAppendingPathComponent:given];
        BOOL scoped = [file startAccessingSecurityScopedResource];
        BOOL ok = [manager moveItemAtPath:file.path toPath:destination error:nil]
               || [manager copyItemAtPath:file.path toPath:destination error:nil];
        if (scoped) [file stopAccessingSecurityScopedResource];
        if (ok) [placed addObject:given];
        else [left addObject:name];
    }
    if (skipped) *skipped = left;
    return placed;
}

NSString *SGLocalFileBaseURI(NSString *uri) {
    if (![uri isKindOfClass:NSString.class] || ![uri hasPrefix:@"spotify:local:"]) return uri;
    NSRange mark = [uri rangeOfString:@"#"];
    return mark.location == NSNotFound ? uri : [uri substringToIndex:mark.location];
}

NSString *SGLocalFileTitleKey(NSString *title) {
    if (![title isKindOfClass:NSString.class]) return nil;
    NSMutableCharacterSet *edge = [NSMutableCharacterSet whitespaceAndNewlineCharacterSet];
    [edge formUnionWithCharacterSet:NSCharacterSet.punctuationCharacterSet];
    [edge formUnionWithCharacterSet:NSCharacterSet.symbolCharacterSet];
    [edge removeCharactersInString:@"()[]'\u2019!?&"];
    NSString *trimmed = [title stringByTrimmingCharactersInSet:edge];
    if (!trimmed.length) return nil;
    return [trimmed stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch
                                        locale:nil];
}

NSDictionary<NSString *, NSString *> *SGLocalFileCoversByTitle(NSDictionary<NSString *, NSDictionary *> *edits,
                                                              NSString *(^fileTitle)(NSString *uri)) {
    NSMutableDictionary<NSString *, NSString *> *covers = [NSMutableDictionary dictionary];
    NSMutableSet<NSString *> *clashing = [NSMutableSet set];
    for (NSString *uri in edits) {
        NSDictionary *edit = edits[uri];
        if (![edit isKindOfClass:NSDictionary.class]) continue;
        NSString *cover = [edit[@"cover"] isKindOfClass:NSString.class] ? edit[@"cover"] : nil;
        if (!cover.length) continue;
        NSString *title = [edit[@"title"] isKindOfClass:NSString.class] && [edit[@"title"] length] ? edit[@"title"] : fileTitle(uri);
        NSString *key = SGLocalFileTitleKey(title);
        if (!key.length) continue;
        if (covers[key] && ![covers[key] isEqualToString:cover]) [clashing addObject:key];
        covers[key] = cover;
    }
    [covers removeObjectsForKeys:clashing.allObjects];
    return covers;
}
