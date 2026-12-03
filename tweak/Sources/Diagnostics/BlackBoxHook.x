#import <UIKit/UIKit.h>
#import "SGBlackBox.h"
#import "SGStutterLog.h"

%ctor {
    SGBlackBoxStart();
    dispatch_async(dispatch_get_main_queue(), ^{ SGStutterLogStart(); });
}
