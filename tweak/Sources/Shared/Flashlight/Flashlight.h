#import <UIKit/UIKit.h>

#define SGKeyFlashlight @"spotifyglass.flashlight"
#define SGKeyFlashlightMode @"spotifyglass.flashlight.mode"
#define SGKeyFlashlightIntensity @"spotifyglass.flashlight.intensity"
#define SGKeyFlashlightRate @"spotifyglass.flashlight.rate"
#define SGKeyFlashlightKeepInBackground @"spotifyglass.flashlight.background"

extern NSNotificationName const SGFlashlightStatusDidChangeNotification;

BOOL SGFlashlightEnabled(void);
NSInteger SGFlashlightMode(void);
double SGFlashlightIntensity(void);
NSInteger SGFlashlightRateBPM(void);
BOOL SGFlashlightKeepInBackground(void);
NSString *SGFlashlightStatus(void);

void SGFlashlightSettingsChanged(void);
void SGFlashlightPlaybackStateChanged(BOOL isPlaying);
void SGFlashlightPulseBeat(double energy);
void SGFlashlightStop(void);

UIViewController *SGFlashlightSettingsPage(void);