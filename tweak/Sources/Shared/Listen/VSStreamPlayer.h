// Plays a radio station or a podcast episode inside Vesper. Spotify is paused first and this stops when Spotify plays
// again (its own play button, a Connect device), as the Downloads page's player does (Shared/Lossless/SLLocalPlayer).
// The lock screen shows the station or episode with its buttons; a station's song title comes from its stream.
//
// Main thread only.
#import <UIKit/UIKit.h>
#import "VSListen.h"

NS_ASSUME_NONNULL_BEGIN

extern NSNotificationName const VSStreamPlayerDidChangeNotification;

@interface VSStreamPlayer : NSObject
+ (instancetype)shared;
- (void)playStation:(VSStation *)station;
// Starts where the episode was left (VSEpisodePosition) unless it was near its end.
- (void)playEpisode:(VSEpisode *)episode show:(VSShow *)show;
- (void)pause;
- (void)resume;
- (void)toggle;
- (void)stop;
- (void)seek:(NSTimeInterval)seconds;
- (void)skipBy:(NSTimeInterval)seconds;

@property (nonatomic, readonly) BOOL active;    // something is loaded, playing or paused
@property (nonatomic, readonly) BOOL playing;   // asked to play (it may still be buffering)
@property (nonatomic, readonly) BOOL loading;   // asked to play and waiting for sound
@property (nonatomic, readonly) BOOL live;      // a station: no seeking, no length
@property (nonatomic, readonly, nullable) VSStation *station;
@property (nonatomic, readonly, nullable) VSEpisode *episode;
@property (nonatomic, readonly, nullable) VSShow *show;
// A station's name or an episode's title; the song on air or the show's name.
@property (nonatomic, readonly, nullable) NSString *title, *subtitle;
@property (nonatomic, readonly, nullable) UIImage *artwork;
@property (nonatomic, readonly) NSTimeInterval position, duration;
// Why the last start failed, for people; nil once something plays.
@property (nonatomic, readonly, nullable) NSString *problem;
@end

NS_ASSUME_NONNULL_END
