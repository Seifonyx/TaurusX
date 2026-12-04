// The network half of PlaylistImport.h: the services read, Spotify searched and the playlist made.
#import "Core/SGCore.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LocalFiles/LocalMatch.h"
#import "PlaylistImport.h"

static const NSUInteger kAtOnce = 3, kMostTracks = 2000, kAddPerCall = 100;
typedef void (^SGFetched)(NSData *data, NSInteger status, NSURL *finalURL, NSString *error);

static NSURLSession *session(void) {
    static NSURLSession *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        configuration.timeoutIntervalForRequest = 20;
        shared = [NSURLSession sessionWithConfiguration:configuration];
    });
    return shared;
}

static void fetch(NSURLRequest *request, SGFetched done) {
    [[session() dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        NSURL *finalURL = response.URL;
        dispatch_async(dispatch_get_main_queue(), ^{
            done(data, status, finalURL, error ? error.localizedDescription : nil);
        });
    }] resume];
}

// A page as Safari on the iPhone asks for it, in English; YouTube's consent page answered for the EU.
static NSMutableURLRequest *pageRequest(NSURL *url) {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    [request setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
   forHTTPHeaderField:@"User-Agent"];
    [request setValue:@"en-US,en;q=0.9" forHTTPHeaderField:@"Accept-Language"];
    if ([url.host containsString:@"youtube"]) [request setValue:@"SOCS=CAI; CONSENT=YES+1" forHTTPHeaderField:@"Cookie"];
    return request;
}

static id jsonIn(NSData *data) {
    return data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
}

static NSString *pageText(NSData *data) {
    return data.length ? ([[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"") : @"";
}

#pragma mark - reading the other service

static void readDeezerPages(NSString *address, NSMutableArray<SGImportTrack *> *into, void (^done)(NSString *error)) {
    fetch([NSURLRequest requestWithURL:[NSURL URLWithString:address]], ^(NSData *data, NSInteger status, NSURL *finalURL, NSString *error) {
        NSDictionary *json = jsonIn(data);
        if (status != 200 || ![json isKindOfClass:NSDictionary.class] || json[@"error"]) {
            done(error ?: [NSString stringWithFormat:@"Deezer did not give the songs (HTTP %ld)", (long)status]);
            return;
        }
        NSString *next = nil;
        [into addObjectsFromArray:SGImportDeezerTracks(json, &next)];
        if (next.length && into.count < kMostTracks && [next hasPrefix:@"https://api.deezer.com/"]) readDeezerPages(next, into, done);
        else done(nil);
    });
}

static void readDeezer(SGImportLink *link, void (^done)(NSString *, NSArray<SGImportTrack *> *, NSString *)) {
    NSString *kind = link.album ? @"album" : @"playlist";
    NSString *about = [NSString stringWithFormat:@"https://api.deezer.com/%@/%@", kind, link.identifier];
    fetch([NSURLRequest requestWithURL:[NSURL URLWithString:about]], ^(NSData *data, NSInteger status, NSURL *finalURL, NSString *error) {
        NSDictionary *json = jsonIn(data);
        if (status != 200 || ![json isKindOfClass:NSDictionary.class] || json[@"error"]) {
            done(nil, nil, error ?: @"Deezer did not find that playlist; it may be private");
            return;
        }
        NSString *name = [json[@"title"] isKindOfClass:NSString.class] ? json[@"title"] : nil;
        if (link.album) {
            done(name, SGImportDeezerTracks(json, NULL), nil);
            return;
        }
        NSMutableArray<SGImportTrack *> *tracks = [NSMutableArray array];
        readDeezerPages([about stringByAppendingString:@"/tracks?limit=500"], tracks, ^(NSString *pageError) {
            done(name, tracks, tracks.count ? nil : pageError);
        });
    });
}

static void readApple(SGImportLink *link, void (^done)(NSString *, NSArray<SGImportTrack *> *, NSString *)) {
    if (link.album) {
        NSString *country = [link.url.pathComponents count] > 1 ? link.url.pathComponents[1] : @"us";
        if (country.length != 2) country = @"us";
        NSString *address = [NSString stringWithFormat:@"https://itunes.apple.com/lookup?id=%@&entity=song&limit=200&country=%@", link.identifier, country];
        fetch([NSURLRequest requestWithURL:[NSURL URLWithString:address]], ^(NSData *data, NSInteger status, NSURL *finalURL, NSString *error) {
            NSString *name = nil;
            NSArray *tracks = status == 200 ? SGImportAppleLookupTracks(jsonIn(data), &name) : @[];
            done(name, tracks, tracks.count ? nil : (error ?: [NSString stringWithFormat:@"Apple did not give the album (HTTP %ld)", (long)status]));
        });
        return;
    }
    fetch(pageRequest(link.url), ^(NSData *data, NSInteger status, NSURL *finalURL, NSString *error) {
        NSString *name = nil;
        NSArray *tracks = status == 200 ? SGImportAppleTracks(pageText(data), &name) : @[];
        done(name, tracks, tracks.count ? nil : (error ?: [NSString stringWithFormat:@"No songs could be read from that Apple Music page (HTTP %ld)", (long)status]));
    });
}

static void readYouTube(SGImportLink *link, void (^done)(NSString *, NSArray<SGImportTrack *> *, NSString *)) {
    NSURLComponents *address = [NSURLComponents componentsWithString:@"https://www.youtube.com/playlist"];
    address.queryItems = @[[NSURLQueryItem queryItemWithName:@"list" value:link.identifier], [NSURLQueryItem queryItemWithName:@"hl" value:@"en"]];
    fetch(pageRequest(address.URL), ^(NSData *data, NSInteger status, NSURL *finalURL, NSString *error) {
        NSString *name = nil;
        NSArray *tracks = status == 200 ? SGImportYouTubeTracks(pageText(data), &name) : @[];
        NSString *why = error ?: ([link.identifier hasPrefix:@"RD"] ? @"YouTube's mixes are made as they play and cannot be read; save it as a playlist first"
                                                                   : [NSString stringWithFormat:@"No songs could be read from that playlist (HTTP %ld); it may be private", (long)status]);
        done(name, tracks, tracks.count ? nil : why);
    });
}

void SGImportRead(SGImportLink *link, void (^done)(NSString *name, NSArray<SGImportTrack *> *tracks, NSString *error)) {
    if (!link) {
        done(nil, nil, @"That is not a playlist or album link from Deezer, Apple Music or YouTube Music");
        return;
    }
    SGLog(@"playlist import: reading %@ %@ %@", SGImportSourceName(link.source), link.album ? @"album" : @"playlist", link.identifier ?: link.url.absoluteString);
    void (^finish)(NSString *, NSArray<SGImportTrack *> *, NSString *) = ^(NSString *name, NSArray<SGImportTrack *> *tracks, NSString *error) {
        SGLog(@"playlist import: read \"%@\", %lu songs%@", name ?: @"?", (unsigned long)tracks.count, error ? [@", " stringByAppendingString:error] : @"");
        done(name, tracks, error);
    };
    if (!link.identifier) {
        // A short link: followed to the page it stands for, then read as that one.
        fetch(pageRequest(link.url), ^(NSData *data, NSInteger status, NSURL *finalURL, NSString *error) {
            SGImportLink *followed = SGImportLinkFrom(finalURL.absoluteString);
            if (!followed.identifier) {
                finish(nil, nil, error ?: @"That link did not lead to a playlist or an album");
                return;
            }
            SGImportRead(followed, done);
        });
        return;
    }
    switch (link.source) {
        case SGImportSourceDeezer: readDeezer(link, finish); break;
        case SGImportSourceAppleMusic: readApple(link, finish); break;
        case SGImportSourceYouTube: readYouTube(link, finish); break;
        case SGImportSourceNone: finish(nil, nil, @"That link is not one this can read"); break;
    }
}

#pragma mark - Spotify

// The signed-in app's authorization, as its own requests carry it; nil when none came in 8 s.
static void withAuthorization(void (^use)(NSString *authorization)) {
    NSString *known = SGKaraokeSpotifyAuthorization();
    if (known.length) {
        use(known);
        return;
    }
    __block BOOL answered = NO;
    SGSpclientHeaders(^(NSDictionary<NSString *, NSString *> *headers) {
        if (answered) return;
        answered = YES;
        use(headers[@"authorization"]);
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (answered) return;
        answered = YES;
        use(nil);
    });
}

static void webAPI(NSString *method, NSString *address, id body, NSUInteger retries, SGWebAnswer done) {
    withAuthorization(^(NSString *authorization) {
        if (!authorization.length) {
            done(nil, 0, @"Spotify has not signed this app in yet; play something, then try again");
            return;
        }
        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:address]];
        request.HTTPMethod = method;
        [request setValue:authorization forHTTPHeaderField:@"Authorization"];
        [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
        if (body) {
            request.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
            [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        }
        [[session() dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            NSHTTPURLResponse *http = [response isKindOfClass:NSHTTPURLResponse.class] ? (NSHTTPURLResponse *)response : nil;
            NSInteger status = http.statusCode;
            NSTimeInterval wait = MIN(MAX([[http valueForHTTPHeaderField:@"Retry-After"] doubleValue], 1), 10);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (status == 429 && retries > 0) {
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        webAPI(method, address, body, retries - 1, done);
                    });
                    return;
                }
                id json = jsonIn(data);
                NSString *problem = error ? error.localizedDescription : nil;
                if (!problem && (status < 200 || status >= 300)) {
                    NSString *said = [json isKindOfClass:NSDictionary.class] && [json[@"error"] isKindOfClass:NSDictionary.class]
                        ? json[@"error"][@"message"] : nil;
                    problem = [NSString stringWithFormat:@"Spotify answered %ld%@", (long)status,
                               [said isKindOfClass:NSString.class] ? [@": " stringByAppendingString:said] : @""];
                }
                done(json, status, problem);
            });
        }] resume];
    });
}

void SGSpotifyWebAPI(NSString *method, NSString *address, id body, NSUInteger retries, SGWebAnswer done) {
    webAPI(method, address, body, retries, done);
}

static NSString *searchAddress(NSString *query) {
    NSURLComponents *address = [NSURLComponents componentsWithString:@"https://api.spotify.com/v1/search"];
    address.queryItems = @[[NSURLQueryItem queryItemWithName:@"q" value:query], [NSURLQueryItem queryItemWithName:@"type" value:@"track"],
                           [NSURLQueryItem queryItemWithName:@"limit" value:@"8"], [NSURLQueryItem queryItemWithName:@"market" value:@"from_token"]];
    return address.URL.absoluteString;
}

static void apply(SGImportTrack *track, NSDictionary *match) {
    track.uri = match[@"uri"];
    track.matchTitle = match[@"title"];
    track.matchArtist = match[@"artist"];
    track.sure = [match[@"sure"] boolValue];
}

// Two tries: the song and artist as words, then Spotify's own fields.
static void lookUp(SGImportTrack *track, void (^done)(NSString *refused)) {
    NSString *title = SGLocalFileCleanTitle(track.title);
    NSString *artist = [track.artist componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@",&"]].firstObject;
    artist = [artist stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    webAPI(@"GET", searchAddress([NSString stringWithFormat:@"%@ %@", title, artist]), nil, 2, ^(id json, NSInteger status, NSString *error) {
        if (status == 401 || status == 403) {
            done(error);
            return;
        }
        NSDictionary *match = error ? nil : SGImportBestMatch(track, json);
        if (match) {
            apply(track, match);
            done(nil);
            return;
        }
        NSString *fielded = [NSString stringWithFormat:@"track:%@ artist:%@", title, artist];
        webAPI(@"GET", searchAddress(fielded), nil, 2, ^(id again, NSInteger againStatus, NSString *againError) {
            NSDictionary *second = againError ? nil : SGImportBestMatch(track, again);
            if (second) apply(track, second);
            done(againStatus == 401 || againStatus == 403 ? againError : nil);
        });
    });
}

// The songs looked up a few at a time, in order; one refusal from Spotify (signed out, not allowed) stops the rest.
@interface SGImportMatcher : NSObject
@property (nonatomic, copy) NSArray<SGImportTrack *> *tracks;
@property (nonatomic, copy) void (^progress)(NSUInteger looked);
@property (nonatomic, copy) void (^finished)(NSString *error);
@property (nonatomic) NSUInteger next, looked, running;
@property (nonatomic, copy) NSString *refused;
@property (nonatomic) BOOL ended;
@end

@implementation SGImportMatcher

- (void)startMore {
    while (!self.refused && self.running < kAtOnce && self.next < self.tracks.count) {
        SGImportTrack *track = self.tracks[self.next];
        self.next++;
        self.running++;
        // The matcher keeps itself until its last answer is in.
        lookUp(track, ^(NSString *refusal) {
            self.running--;
            self.looked++;
            track.looked = YES;
            if (refusal && !self.refused) self.refused = refusal;
            self.progress(self.looked);
            if ((self.refused && self.running == 0) || self.looked == self.tracks.count) [self end];
            else [self startMore];
        });
    }
    if (!self.tracks.count) [self end];
}

- (void)end {
    if (self.ended) return;
    self.ended = YES;
    NSUInteger found = [[self.tracks filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"uri != nil"]] count];
    SGLog(@"playlist import: found %lu of %lu on Spotify%@", (unsigned long)found, (unsigned long)self.tracks.count,
          self.refused ? [@"; " stringByAppendingString:self.refused] : @"");
    self.finished(self.refused);
}

@end

void SGImportMatch(NSArray<SGImportTrack *> *tracks, void (^progress)(NSUInteger looked), void (^finished)(NSString *error)) {
    SGImportMatcher *matcher = [SGImportMatcher new];
    matcher.tracks = tracks;
    matcher.progress = progress;
    matcher.finished = finished;
    [matcher startMore];
}

static void addItems(NSString *playlistID, NSArray<NSString *> *uris, NSUInteger from, BOOL itemsPath, void (^done)(NSString *error)) {
    if (from >= uris.count) {
        done(nil);
        return;
    }
    NSArray *chunk = [uris subarrayWithRange:NSMakeRange(from, MIN(kAddPerCall, uris.count - from))];
    NSString *address = [NSString stringWithFormat:@"https://api.spotify.com/v1/playlists/%@/%@", playlistID, itemsPath ? @"items" : @"tracks"];
    webAPI(@"POST", address, @{@"uris": chunk}, 2, ^(id json, NSInteger status, NSString *error) {
        if (error && itemsPath && (status == 404 || status == 405)) {
            addItems(playlistID, uris, from, NO, done);   // the older address
            return;
        }
        if (error) {
            done(error);
            return;
        }
        addItems(playlistID, uris, from + chunk.count, itemsPath, done);
    });
}

void SGImportCreatePlaylist(NSString *name, NSString *description, NSArray<NSString *> *uris,
                            void (^done)(NSString *playlistURI, NSString *error)) {
    NSDictionary *body = @{@"name": name.length ? name : @"Imported playlist", @"description": description ?: @"", @"public": @NO};
    void (^made)(id, NSString *) = ^(id json, NSString *error) {
        NSString *playlistID = [json isKindOfClass:NSDictionary.class] && [json[@"id"] isKindOfClass:NSString.class] ? json[@"id"] : nil;
        if (!playlistID) {
            SGLog(@"playlist import: could not make the playlist: %@", error ?: @"no id");
            done(nil, error ?: @"Spotify did not make the playlist");
            return;
        }
        addItems(playlistID, uris, 0, YES, ^(NSString *addError) {
            SGLog(@"playlist import: made %@ with %lu songs%@", playlistID, (unsigned long)uris.count, addError ? [@", " stringByAppendingString:addError] : @"");
            done([@"spotify:playlist:" stringByAppendingString:playlistID], addError);
        });
    };
    webAPI(@"POST", @"https://api.spotify.com/v1/me/playlists", body, 2, ^(id json, NSInteger status, NSString *error) {
        if (!error || (status != 404 && status != 405)) {
            made(json, error);
            return;
        }
        // The older address, under the listener's own ID.
        webAPI(@"GET", @"https://api.spotify.com/v1/me", nil, 2, ^(id me, NSInteger meStatus, NSString *meError) {
            NSString *user = [me isKindOfClass:NSDictionary.class] && [me[@"id"] isKindOfClass:NSString.class] ? me[@"id"] : nil;
            if (!user) {
                made(nil, meError);
                return;
            }
            NSString *address = [NSString stringWithFormat:@"https://api.spotify.com/v1/users/%@/playlists",
                                 [user stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet]];
            webAPI(@"POST", address, body, 2, ^(id older, NSInteger olderStatus, NSString *olderError) { made(older, olderError); });
        });
    });
}
