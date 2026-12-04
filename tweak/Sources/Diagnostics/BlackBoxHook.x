#import <UIKit/UIKit.h>
#import "SGBlackBox.h"
#import "SGStutterLog.h"
#import "SGHangSampler.h"

%ctor {
    SGBlackBoxStart();
    dispatch_async(dispatch_get_main_queue(), ^{ SGStutterLogStart(); });
    // While on screen, a freeze over a second logs where the main thread was stuck, so the black box's report of a close
    // (which shows the log's end) names the code: on 4 December the app froze opening Settings, "a lot", and the
    // report could only say it closed. Off in the background, where there is no screen to freeze.
    dispatch_async(dispatch_get_main_queue(), ^{
        __block BOOL watching = NO;
        void (^follow)(BOOL) = ^(BOOL front) {
            if (front == watching) return;
            watching = front;
            if (front) SGHangSamplerWatchFreezes(@"freeze");
            else SGHangSamplerStopFreezes();
        };
        follow(UIApplication.sharedApplication.applicationState != UIApplicationStateBackground);
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserverForName:UIApplicationWillEnterForegroundNotification object:nil queue:NSOperationQueue.mainQueue
                        usingBlock:^(NSNotification *note) { follow(YES); }];
        [center addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue
                        usingBlock:^(NSNotification *note) { follow(NO); }];
    });
}
