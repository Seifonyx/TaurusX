#import "VSListen.h"

#ifndef SG_VERSION
#define SG_VERSION "dev"
#endif

NSNotificationName const VSListenStoreDidChangeNotification = @"vesper.listen.storeDidChange";

static NSString *const kFavourites = @"vesper.listen.favouriteStations";
static NSString *const kFollows = @"vesper.listen.followedShows";
static NSString *const kPositions = @"vesper.listen.episodePositions";

static NSString *text(id value) {
    if ([value isKindOfClass:NSString.class]) return [(NSString *)value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([value isKindOfClass:NSNumber.class]) return [(NSNumber *)value stringValue];
    return @"";
}

#pragma mark - parsing

NSArray<VSStation *> *VSParseStations(NSData *data) {
    id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![json isKindOfClass:NSArray.class]) return @[];
    NSMutableArray<VSStation *> *stations = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (NSDictionary *item in (NSArray *)json) {
        if (![item isKindOfClass:NSDictionary.class]) continue;
        NSString *url = text(item[@"url_resolved"]);
        if (!url.length) url = text(item[@"url"]);
        NSString *name = text(item[@"name"]);
        if (!name.length || ![url.lowercaseString hasPrefix:@"http"]) continue;
        if (item[@"lastcheckok"] && ![item[@"lastcheckok"] boolValue]) continue;
        NSString *codec = text(item[@"codec"]).uppercaseString;
        BOOL hls = [item[@"hls"] boolValue] || [url.lowercaseString containsString:@".m3u8"];
        // What AVPlayer plays: MP3 and AAC streams, and HLS. Ogg, FLAC and the rest are left out rather than fail.
        if (!hls && ![codec isEqualToString:@"MP3"] && ![codec isEqualToString:@"AAC"] && ![codec isEqualToString:@"AAC+"]) continue;
        if ([seen containsObject:url]) continue;
        [seen addObject:url];
        NSString *uuid = text(item[@"stationuuid"]);
        [stations addObject:@{
            @"name": name, @"url": url, @"favicon": text(item[@"favicon"]), @"country": text(item[@"country"]),
            @"tags": text(item[@"tags"]), @"codec": hls ? @"HLS" : codec, @"bitrate": @([text(item[@"bitrate"]) integerValue]),
            @"hls": @(hls), @"uuid": uuid.length ? uuid : url,
        }];
    }
    return stations;
}

NSArray<VSShow *> *VSParseShows(NSData *data) {
    id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    NSArray *results = [json isKindOfClass:NSDictionary.class] ? json[@"results"] : nil;
    if (![results isKindOfClass:NSArray.class]) return @[];
    NSMutableArray<VSShow *> *shows = [NSMutableArray array];
    for (NSDictionary *item in results) {
        if (![item isKindOfClass:NSDictionary.class]) continue;
        NSString *feed = text(item[@"feedUrl"]), *title = text(item[@"collectionName"]);
        if (!feed.length || !title.length) continue;
        NSString *artwork = text(item[@"artworkUrl600"]);
        if (!artwork.length) artwork = text(item[@"artworkUrl100"]);
        NSString *ident = text(item[@"collectionId"]);
        [shows addObject:@{@"id": ident.length ? ident : feed, @"title": title, @"author": text(item[@"artistName"]),
                           @"artwork": artwork, @"feed": feed}];
    }
    return shows;
}

NSTimeInterval VSParseDuration(NSString *value) {
    NSString *trimmed = text(value);
    if (!trimmed.length) return 0;
    NSArray<NSString *> *parts = [trimmed componentsSeparatedByString:@":"];
    if (parts.count > 3) return 0;
    NSTimeInterval total = 0;
    NSCharacterSet *digits = [NSCharacterSet characterSetWithCharactersInString:@"0123456789."];
    for (NSString *part in parts) {
        if (!part.length || [part rangeOfCharacterFromSet:digits.invertedSet].location != NSNotFound) return 0;
        total = total * 60 + part.doubleValue;
    }
    return total;
}

static NSDate *feedDate(NSString *value) {
    static NSArray<NSDateFormatter *> *formatters;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableArray *all = [NSMutableArray array];
        for (NSString *format in @[@"EEE, dd MMM yyyy HH:mm:ss zzz", @"EEE, dd MMM yyyy HH:mm:ss Z", @"EEE, d MMM yyyy HH:mm:ss zzz",
                                   @"EEE, d MMM yyyy HH:mm zzz", @"dd MMM yyyy HH:mm:ss Z", @"yyyy-MM-dd'T'HH:mm:ssZZZZZ"]) {
            NSDateFormatter *f = [NSDateFormatter new];
            f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
            f.dateFormat = format;
            [all addObject:f];
        }
        formatters = all;
    });
    NSString *trimmed = text(value);
    for (NSDateFormatter *f in formatters) {
        NSDate *date = [f dateFromString:trimmed];
        if (date) return date;
    }
    return nil;
}

// Feeds carry HTML in their summaries; a row shows one plain line of it.
static NSString *plain(NSString *html) {
    NSMutableString *out = [NSMutableString string];
    BOOL inTag = NO;
    for (NSUInteger i = 0; i < html.length; i++) {
        unichar c = [html characterAtIndex:i];
        if (c == '<') inTag = YES;
        else if (c == '>') { inTag = NO; [out appendString:@" "]; }
        else if (!inTag) [out appendFormat:@"%C", c];
    }
    NSString *s = [out stringByReplacingOccurrencesOfString:@"&amp;" withString:@"&"];
    s = [s stringByReplacingOccurrencesOfString:@"&nbsp;" withString:@" "];
    s = [s stringByReplacingOccurrencesOfString:@"&#39;" withString:@"'"];
    s = [s stringByReplacingOccurrencesOfString:@"&quot;" withString:@"\""];
    NSArray *words = [s componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return [[words filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]] componentsJoinedByString:@" "];
}

@interface VSFeedReader : NSObject <NSXMLParserDelegate>
@property (nonatomic, strong) NSMutableArray<VSEpisode *> *episodes;
@property (nonatomic, strong) NSMutableDictionary *show, *item;
@property (nonatomic, strong) NSMutableString *chars;
@property (nonatomic) NSInteger imageDepth;
@end

@implementation VSFeedReader
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _episodes = [NSMutableArray array];
    _show = [NSMutableDictionary dictionary];
    _chars = [NSMutableString string];
    return self;
}

- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)name namespaceURI:(NSString *)ns
 qualifiedName:(NSString *)qName attributes:(NSDictionary<NSString *, NSString *> *)attributes {
    [_chars setString:@""];
    // Without namespace processing (the default) the element's name is the prefixed one and qName is nil.
    NSString *tag = (qName ?: name).lowercaseString;
    if ([tag isEqualToString:@"item"]) { _item = [NSMutableDictionary dictionary]; return; }
    if ([tag isEqualToString:@"image"]) _imageDepth++;
    if ([tag isEqualToString:@"enclosure"] && _item && !_item[@"url"]) {
        NSString *url = text(attributes[@"url"]);
        if (url.length) _item[@"url"] = url;
    }
    if ([tag isEqualToString:@"itunes:image"]) {
        NSString *href = text(attributes[@"href"]);
        if (!href.length) return;
        if (_item) _item[@"artwork"] = href;
        else _show[@"artwork"] = href;
    }
}

- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)string { [_chars appendString:string]; }

- (void)parser:(NSXMLParser *)parser foundCDATA:(NSData *)CDATABlock {
    NSString *s = [[NSString alloc] initWithData:CDATABlock encoding:NSUTF8StringEncoding];
    if (s) [_chars appendString:s];
}

- (void)parser:(NSXMLParser *)parser didEndElement:(NSString *)name namespaceURI:(NSString *)ns qualifiedName:(NSString *)qName {
    NSString *tag = (qName ?: name).lowercaseString, *value = text(_chars);
    if ([tag isEqualToString:@"image"]) { _imageDepth--; return; }
    if (_item) {
        if ([tag isEqualToString:@"item"]) {
            if ([_item[@"url"] length] && [_item[@"title"] length]) {
                if (![_item[@"id"] length]) _item[@"id"] = _item[@"url"];
                if (!_item[@"duration"]) _item[@"duration"] = @0;
                [_episodes addObject:[_item copy]];
            }
            _item = nil;
        } else if ([tag isEqualToString:@"title"] && value.length) _item[@"title"] = value;
        else if ([tag isEqualToString:@"guid"] && value.length) _item[@"id"] = value;
        else if ([tag isEqualToString:@"pubdate"]) { NSDate *d = feedDate(value); if (d) _item[@"date"] = d; }
        else if ([tag isEqualToString:@"itunes:duration"]) _item[@"duration"] = @(VSParseDuration(value));
        else if (([tag isEqualToString:@"itunes:summary"] || [tag isEqualToString:@"description"]) && value.length && !_item[@"summary"])
            _item[@"summary"] = plain(value);
        return;
    }
    if ([tag isEqualToString:@"title"] && value.length && !_show[@"title"] && _imageDepth == 0) _show[@"title"] = value;
    else if ([tag isEqualToString:@"itunes:author"] && value.length) _show[@"author"] = value;
    else if ([tag isEqualToString:@"url"] && _imageDepth > 0 && value.length && !_show[@"artwork"]) _show[@"artwork"] = value;
}
@end

NSArray<VSEpisode *> *VSParseFeed(NSData *data, NSDictionary **show) {
    if (show) *show = nil;
    if (!data.length) return @[];
    VSFeedReader *reader = [VSFeedReader new];
    NSXMLParser *parser = [[NSXMLParser alloc] initWithData:data];
    parser.delegate = reader;
    if (![parser parse] && !reader.episodes.count) return @[];
    if (show) *show = [reader.show copy];
    return [reader.episodes sortedArrayUsingComparator:^NSComparisonResult(VSEpisode *a, VSEpisode *b) {
        NSDate *da = a[@"date"] ?: NSDate.distantPast, *db = b[@"date"] ?: NSDate.distantPast;
        return [db compare:da];
    }];
}

NSString *VSCleanStreamTitle(NSString *raw) {
    if (![raw isKindOfClass:NSString.class]) return nil;
    NSString *s = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    // Some stations send "Artist - Title" with stray separators, or only a dash, or their own name over and over.
    while ([s hasPrefix:@"-"] || [s hasSuffix:@"-"]) {
        s = [[s stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"-"]]
             stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    }
    if (s.length < 2) return nil;
    NSString *lower = s.lowercaseString;
    for (NSString *noise in @[@"unknown", @"advert", @"commercial", @"n/a"]) {
        if ([lower isEqualToString:noise] || [lower hasPrefix:[noise stringByAppendingString:@":"]]) return nil;
    }
    return s;
}

#pragma mark - network

static NSURLSession *session(void) {
    static NSURLSession *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *config = NSURLSessionConfiguration.defaultSessionConfiguration;
        config.timeoutIntervalForRequest = 15;
        config.HTTPAdditionalHeaders = @{@"User-Agent": @"Vesper/" SG_VERSION " (iOS music player)"};
        shared = [NSURLSession sessionWithConfiguration:config];
    });
    return shared;
}

static void fetch(NSURL *url, void (^done)(NSData *_Nullable data, NSString *_Nullable error)) {
    if (!url) { dispatch_async(dispatch_get_main_queue(), ^{ done(nil, @"That address doesn't work."); }); return; }
    [[session() dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        NSString *problem = nil;
        if (error) problem = error.code == NSURLErrorNotConnectedToInternet ? @"You're offline." : @"Couldn't reach the server.";
        else if (status < 200 || status >= 300) problem = [NSString stringWithFormat:@"The server answered %ld.", (long)status];
        dispatch_async(dispatch_get_main_queue(), ^{ done(problem ? nil : data, problem); });
    }] resume];
}

static NSArray<NSString *> *radioHosts(void) {
    return @[@"https://de1.api.radio-browser.info", @"https://de2.api.radio-browser.info",
             @"https://fi1.api.radio-browser.info", @"https://all.api.radio-browser.info"];
}

// Radio Browser runs several mirrors; the next is asked when one is down.
static void radio(NSString *path, NSArray<NSURLQueryItem *> *query, NSUInteger host, VSStationsDone done) {
    NSArray<NSString *> *hosts = radioHosts();
    NSURLComponents *c = [NSURLComponents componentsWithString:[hosts[host] stringByAppendingString:path]];
    c.queryItems = query;
    fetch(c.URL, ^(NSData *data, NSString *error) {
        NSArray *stations = error ? nil : VSParseStations(data);
        BOOL answered = !error && [[NSJSONSerialization JSONObjectWithData:data ?: [NSData data] options:0 error:nil] isKindOfClass:NSArray.class];
        if (!answered && host + 1 < hosts.count) { radio(path, query, host + 1, done); return; }
        done(stations ?: @[], answered ? nil : (error ?: @"The station list didn't load."));
    });
}

void VSRadioPopular(VSStationsDone done) {
    radio(@"/json/stations/topclick/80", @[[NSURLQueryItem queryItemWithName:@"hidebroken" value:@"true"]], 0, done);
}

void VSRadioSearch(NSString *query, VSStationsDone done) {
    radio(@"/json/stations/search", @[
        [NSURLQueryItem queryItemWithName:@"name" value:query],
        [NSURLQueryItem queryItemWithName:@"limit" value:@"80"],
        [NSURLQueryItem queryItemWithName:@"hidebroken" value:@"true"],
        [NSURLQueryItem queryItemWithName:@"order" value:@"clickcount"],
        [NSURLQueryItem queryItemWithName:@"reverse" value:@"true"],
    ], 0, done);
}

void VSRadioCountClick(VSStation *station) {
    NSString *uuid = station[@"uuid"];
    if (![uuid isKindOfClass:NSString.class] || [uuid hasPrefix:@"http"]) return;
    NSURL *url = [NSURL URLWithString:[radioHosts()[0] stringByAppendingFormat:@"/json/url/%@", uuid]];
    if (url) [[session() dataTaskWithURL:url] resume];
}

void VSPodcastSearch(NSString *query, void (^done)(NSArray<VSShow *> *, NSString *)) {
    NSURLComponents *c = [NSURLComponents componentsWithString:@"https://itunes.apple.com/search"];
    c.queryItems = @[[NSURLQueryItem queryItemWithName:@"media" value:@"podcast"],
                     [NSURLQueryItem queryItemWithName:@"entity" value:@"podcast"],
                     [NSURLQueryItem queryItemWithName:@"limit" value:@"40"],
                     [NSURLQueryItem queryItemWithName:@"term" value:query]];
    fetch(c.URL, ^(NSData *data, NSString *error) { done(error ? @[] : VSParseShows(data), error); });
}

void VSPodcastEpisodes(VSShow *show, void (^done)(NSArray<VSEpisode *> *, NSString *)) {
    NSString *feed = show[@"feed"];
    fetch([feed isKindOfClass:NSString.class] ? [NSURL URLWithString:feed] : nil, ^(NSData *data, NSString *error) {
        if (error) { done(@[], error); return; }
        NSArray *episodes = VSParseFeed(data, NULL);
        done(episodes, episodes.count ? nil : @"This show's feed has no episodes to play.");
    });
}

#pragma mark - stores

static NSArray<NSDictionary *> *stored(NSString *key) {
    NSArray *list = [NSUserDefaults.standardUserDefaults arrayForKey:key];
    return [list filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id item, NSDictionary *bindings) {
        return [item isKindOfClass:NSDictionary.class];
    }]] ?: @[];
}

// Property lists can't hold NSNull, and an episode's date is not needed in a store.
static NSDictionary *storable(NSDictionary *item) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    [item enumerateKeysAndObjectsUsingBlock:^(id key, id value, BOOL *stop) {
        if ([value isKindOfClass:NSString.class] || [value isKindOfClass:NSNumber.class]) out[key] = value;
    }];
    return out;
}

static BOOL listHas(NSString *key, NSString *matchKey, NSDictionary *item) {
    id value = item[matchKey];
    for (NSDictionary *entry in stored(key)) if ([entry[matchKey] isEqual:value]) return YES;
    return NO;
}

static void listSet(NSString *key, NSString *matchKey, NSDictionary *item, BOOL on) {
    id value = item[matchKey];
    if (!value) return;
    NSMutableArray *list = [NSMutableArray array];
    for (NSDictionary *entry in stored(key)) if (![entry[matchKey] isEqual:value]) [list addObject:entry];
    if (on) [list insertObject:storable(item) atIndex:0];
    [NSUserDefaults.standardUserDefaults setObject:list forKey:key];
    [NSNotificationCenter.defaultCenter postNotificationName:VSListenStoreDidChangeNotification object:nil];
}

NSArray<VSStation *> *VSFavouriteStations(void) { return stored(kFavourites); }
BOOL VSIsFavouriteStation(VSStation *station) { return listHas(kFavourites, @"url", station); }
void VSSetFavouriteStation(VSStation *station, BOOL on) { listSet(kFavourites, @"url", station, on); }
NSArray<VSShow *> *VSFollowedShows(void) { return stored(kFollows); }
BOOL VSIsFollowedShow(VSShow *show) { return listHas(kFollows, @"feed", show); }
void VSSetFollowedShow(VSShow *show, BOOL on) { listSet(kFollows, @"feed", show, on); }

NSTimeInterval VSEpisodePosition(VSEpisode *episode) {
    NSDictionary *all = [NSUserDefaults.standardUserDefaults dictionaryForKey:kPositions];
    id seconds = [episode[@"id"] isKindOfClass:NSString.class] ? all[episode[@"id"]] : nil;
    return [seconds isKindOfClass:NSNumber.class] ? [seconds doubleValue] : 0;
}

void VSSetEpisodePosition(VSEpisode *episode, NSTimeInterval seconds) {
    NSString *ident = episode[@"id"];
    if (![ident isKindOfClass:NSString.class]) return;
    NSMutableDictionary *all = [[NSUserDefaults.standardUserDefaults dictionaryForKey:kPositions] mutableCopy] ?: [NSMutableDictionary dictionary];
    if (seconds > 5) all[ident] = @(seconds);
    else [all removeObjectForKey:ident];
    // Only the latest few hundred are kept.
    if (all.count > 400) [all removeObjectsForKeys:[all.allKeys subarrayWithRange:NSMakeRange(0, all.count - 400)]];
    [NSUserDefaults.standardUserDefaults setObject:all forKey:kPositions];
}
