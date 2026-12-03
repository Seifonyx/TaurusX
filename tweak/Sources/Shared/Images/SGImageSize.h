// Pictures decoded at the size they are shown, not the size they were saved at. A photo from the library chosen as
// the player's background is 12 megapixels, 48 MB once decoded; at the screen's size it is about 11 MB, and a cover
// shown in the playing bar at 48 points needs 150 pixels of a 640-pixel file. ImageIO reads the file straight to the
// smaller size (it never holds the full one), already decoded, so drawing it later costs nothing on the main thread.
#import <UIKit/UIKit.h>

// The picture at most `points` on its longer side at the screen's scale; one already smaller is kept at its own size.
// nil when the data is no picture.
UIImage *SGImageFromData(NSData *data, CGFloat points);
UIImage *SGImageFromFile(NSString *path, CGFloat points);
// The longest side of the screen, in points: for pictures shown across it.
CGFloat SGImageScreenPoints(void);
