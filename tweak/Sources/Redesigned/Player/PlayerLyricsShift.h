// Lyrics Timing in the player's ⋯: Earlier and Later move this song's lyrics a quarter of a second at a time
// (Shared/Lyrics/LyricsShift.h), the middle says where they are and a tap on it puts them back on time.
#import <UIKit/UIKit.h>

@interface SGRLyricsShiftPanel : UIView
// The song it moves; the playing one when the panel is made.
@property (nonatomic, copy) NSString *trackID;
// After each change, with what the row should now say under its name.
@property (nonatomic, copy) void (^changed)(NSString *summary);
@property (nonatomic, readonly) UIButton *earlier, *later, *reset;
@end

CGFloat SGRLyricsShiftPanelHeight(void);
SGRLyricsShiftPanel *SGRLyricsShiftPanelMake(NSString *trackID);
