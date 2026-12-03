#import "LastFM.h"
#import <CommonCrypto/CommonDigest.h>

static const double kShortest = 30, kHalf = 0.5, kMostNeeded = 240;
// A jump back to here from past where the song counted is it played again.
static const double kRestartedWithin = 3;

double SGLastFMNeeded(double durationSeconds) {
    if (durationSeconds <= kShortest) return 0;
    return MIN(durationSeconds * kHalf, kMostNeeded);
}

BOOL SGLastFMCounts(double durationSeconds, double playedSeconds) {
    double needed = SGLastFMNeeded(durationSeconds);
    return needed > 0 && playedSeconds >= needed;
}

BOOL SGLastFMTakesURI(NSString *uri) {
    return [uri hasPrefix:@"spotify:track:"] || [uri hasPrefix:@"spotify:local:"];
}

NSString *SGLastFMSignature(NSDictionary<NSString *, NSString *> *parameters, NSString *secret) {
    NSMutableString *text = [NSMutableString string];
    for (NSString *name in [parameters.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        if ([name isEqualToString:@"format"] || [name isEqualToString:@"callback"]) continue;
        [text appendString:name];
        [text appendString:parameters[name]];
    }
    [text appendString:secret ?: @""];
    NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_MD5_DIGEST_LENGTH];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    CC_MD5(data.bytes, (CC_LONG)data.length, digest);   // Last.fm's signatures are MD5, whatever else is preferred
#pragma clang diagnostic pop
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_MD5_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_MD5_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

@implementation SGLastFMPlay

- (id)copyWithZone:(NSZone *)zone {
    return [SGLastFMPlay playWithDictionary:[self dictionary]];
}

- (NSDictionary *)dictionary {
    return @{@"uri": self.uri ?: @"", @"track": self.track ?: @"", @"artist": self.artist ?: @"", @"album": self.album ?: @"",
             @"duration": @(self.duration), @"startedAt": @(self.startedAt)};
}

+ (instancetype)playWithDictionary:(NSDictionary *)dictionary {
    if (![dictionary isKindOfClass:NSDictionary.class]) return nil;
    SGLastFMPlay *play = [SGLastFMPlay new];
    NSString *(^text)(NSString *) = ^NSString *(NSString *key) {
        id value = dictionary[key];
        return [value isKindOfClass:NSString.class] ? value : @"";
    };
    play.uri = text(@"uri");
    play.track = text(@"track");
    play.artist = text(@"artist");
    play.album = text(@"album");
    play.duration = [dictionary[@"duration"] respondsToSelector:@selector(doubleValue)] ? [dictionary[@"duration"] doubleValue] : 0;
    play.startedAt = [dictionary[@"startedAt"] respondsToSelector:@selector(doubleValue)] ? [dictionary[@"startedAt"] doubleValue] : 0;
    return play.track.length && play.artist.length ? play : nil;
}

@end

NSDictionary<NSString *, NSString *> *SGLastFMScrobbleParameters(NSArray<SGLastFMPlay *> *plays) {
    NSMutableDictionary<NSString *, NSString *> *parameters = [NSMutableDictionary dictionary];
    parameters[@"method"] = @"track.scrobble";
    NSUInteger count = MIN(plays.count, (NSUInteger)50);
    for (NSUInteger i = 0; i < count; i++) {
        SGLastFMPlay *play = plays[i];
        parameters[[NSString stringWithFormat:@"artist[%lu]", (unsigned long)i]] = play.artist;
        parameters[[NSString stringWithFormat:@"track[%lu]", (unsigned long)i]] = play.track;
        parameters[[NSString stringWithFormat:@"timestamp[%lu]", (unsigned long)i]] = [NSString stringWithFormat:@"%lld", (long long)play.startedAt];
        if (play.album.length) parameters[[NSString stringWithFormat:@"album[%lu]", (unsigned long)i]] = play.album;
        if (play.duration > 0) parameters[[NSString stringWithFormat:@"duration[%lu]", (unsigned long)i]] = [NSString stringWithFormat:@"%ld", lround(play.duration)];
    }
    return parameters;
}

@implementation SGLastFMScrobbler {
    SGLastFMPlay *_play;
    BOOL _hasCounted;
    double _lastPosition;
    NSTimeInterval _lastNoted;
    BOOL _wasPlaying;
    double _playedSeconds;
}

- (double)played {
    return _playedSeconds;
}

- (void)begin:(NSString *)uri track:(NSString *)track artist:(NSString *)artist album:(NSString *)album duration:(double)duration
     position:(double)position now:(NSTimeInterval)now {
    _play = [SGLastFMPlay new];
    _play.uri = uri;
    _play.track = track;
    _play.artist = artist;
    _play.album = album;
    _play.duration = duration;
    _play.startedAt = now - MAX(0, position);
    _hasCounted = NO;
    _playedSeconds = 0;
    if (SGLastFMTakesURI(uri) && SGLastFMNeeded(duration) > 0 && self.started) self.started([_play copy]);
}

- (void)noteURI:(NSString *)uri track:(NSString *)track artist:(NSString *)artist album:(NSString *)album
       duration:(double)duration position:(double)position playing:(BOOL)playing now:(NSTimeInterval)now {
    if (!uri.length || !track.length || !artist.length) {
        _wasPlaying = NO;
        return;
    }
    BOOL newSong = ![uri isEqualToString:_play.uri];
    // The same song again from its start, after it had counted or been heard well past it.
    BOOL again = !newSong && position < kRestartedWithin && _lastPosition > position + 10 && (_hasCounted || _playedSeconds > 10);
    if (newSong || again) {
        if (!playing) {
            // A song loaded paused is not a play yet.
            _play = nil;
            _wasPlaying = NO;
            _lastPosition = position;
            _lastNoted = now;
            return;
        }
        [self begin:uri track:track artist:artist album:album duration:duration position:position now:now];
    } else if (playing && _wasPlaying) {
        // Heard time is the wall clock between two readings while playing, never more than the player moved on
        // (a seek forward is not listening) and never more than a reading's gap.
        double clock = MAX(0, now - _lastNoted), moved = position - _lastPosition;
        double heard = moved >= 0 ? MIN(clock, moved + 1) : 0;
        _playedSeconds += MIN(heard, 30);
    }
    _wasPlaying = playing;
    _lastPosition = position;
    _lastNoted = now;
    if (_play && !_hasCounted && SGLastFMTakesURI(_play.uri) && SGLastFMCounts(_play.duration, _playedSeconds)) {
        _hasCounted = YES;
        if (self.counted) self.counted([_play copy]);
    }
}

@end
