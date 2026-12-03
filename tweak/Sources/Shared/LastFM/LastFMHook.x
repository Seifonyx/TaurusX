// Last.fm follows the player from launch (LastFM.h); it sends nothing until an account is connected.
#import "LastFM.h"

%ctor {
    dispatch_async(dispatch_get_main_queue(), ^{ SGLastFMStart(); });
}
