// Last.fm scrobbling: each song played on this iPhone is sent to the listener's Last.fm profile once it has played
// for half its length or four minutes, whichever comes first (Last.fm's own rule), and Last.fm shows it as playing
// while it plays. Songs under 30 seconds, podcasts and ads are not sent. A scrobble that cannot be sent (no network)
// waits and goes with the next one.
//
// It runs on the listener's own Last.fm API account (last.fm/api/account/create gives a key and a secret, entered
// under Player > Last.fm) and their sign-in on Last.fm's own page; what is kept (the key, the secret and the session
// Last.fm gives back) stays in this iPhone's Keychain. Nothing goes anywhere but ws.audioscrobbler.com.
#import <UIKit/UIKit.h>

#define SGKeyLastFMScrobble @"spotifyglass.lastfm.scrobble"     // the switch, on once connected
#define SGKeyLastFMUser @"spotifyglass.lastfm.user"             // the profile's name, to show
#define SGKeyLastFMQueue @"spotifyglass.lastfm.queue"           // scrobbles still to send
#define SGKeyLastFMSent @"spotifyglass.lastfm.sent"             // how many were sent, to show

@class SGModRow;

#pragma mark - the rules (LastFMCore.m)

// A song this long (seconds) played this much counts as listened to.
BOOL SGLastFMCounts(double durationSeconds, double playedSeconds);
// The played time a song of this length needs before it counts; 0 for a song too short to ever count.
double SGLastFMNeeded(double durationSeconds);
// Whether a URI is a song Last.fm takes (a track or a local file, not an episode or an ad).
BOOL SGLastFMTakesURI(NSString *uri);
// api_sig for a call: md5 of every parameter but format, name then value in name order, then the secret.
NSString *SGLastFMSignature(NSDictionary<NSString *, NSString *> *parameters, NSString *secret);

// One song as Last.fm wants it.
@interface SGLastFMPlay : NSObject <NSCopying>
@property (nonatomic, copy) NSString *uri, *track, *artist, *album;
@property (nonatomic) double duration;          // seconds
@property (nonatomic) NSTimeInterval startedAt; // Unix time the play began
- (NSDictionary *)dictionary;
+ (instancetype)playWithDictionary:(NSDictionary *)dictionary;
@end

// track.scrobble's parameters for up to 50 plays (artist[0], track[0], timestamp[0]...), without the key, session or
// signature.
NSDictionary<NSString *, NSString *> *SGLastFMScrobbleParameters(NSArray<SGLastFMPlay *> *plays);

// Follows the player: told what plays every few seconds, it says when a song started (Now Playing) and when it has
// counted (Scrobble), once per play; a song played again from its start is a new play.
@interface SGLastFMScrobbler : NSObject
@property (nonatomic, copy) void (^started)(SGLastFMPlay *play);
@property (nonatomic, copy) void (^counted)(SGLastFMPlay *play);
// `position` in seconds; `now` is wall-clock time (Unix).
- (void)noteURI:(NSString *)uri track:(NSString *)track artist:(NSString *)artist album:(NSString *)album
       duration:(double)duration position:(double)position playing:(BOOL)playing now:(NSTimeInterval)now;
@property (nonatomic, readonly) double played;   // seconds of the current play heard so far
@end

#pragma mark - the account and the sending (LastFM.m)

BOOL SGLastFMConnected(void);
// Starts following the player, from LastFMHook.x's %ctor; nothing while not connected or switched off.
void SGLastFMStart(void);
// The scrobbles waiting, oldest first; adding one keeps the newest 500.
NSArray<SGLastFMPlay *> *SGLastFMQueued(void);
void SGLastFMEnqueue(SGLastFMPlay *play);
// Player > Last.fm: the profile, Connect or Disconnect, the switch, and what was sent.
NSArray<SGModRow *> *SGLastFMRows(void);
