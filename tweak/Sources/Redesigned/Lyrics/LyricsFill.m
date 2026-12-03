#import "LyricsFill.h"
#import "LyricsLook.h"

static const CGFloat kSlowest = 0.5, kFastest = 2;

static void changed(id changer) {
    void (^post)(void) = ^{
        [NSNotificationCenter.defaultCenter postNotificationName:SGRLyricsLookDidChangeNotification object:changer];
    };
    if (NSThread.isMainThread) post();
    else dispatch_async(dispatch_get_main_queue(), post);
}

BOOL SGRLyricsWholeWords(void) {
    return [NSUserDefaults.standardUserDefaults boolForKey:SGRKeyLyricsWholeWords];
}

void SGRSetLyricsWholeWords(BOOL whole, id changer) {
    [NSUserDefaults.standardUserDefaults setBool:whole forKey:SGRKeyLyricsWholeWords];
    changed(changer);
}

CGFloat SGRLyricsScrollSpeed(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (![defaults objectForKey:SGRKeyLyricsScrollSpeed]) return 1;
    return MAX(kSlowest, MIN(kFastest, [defaults doubleForKey:SGRKeyLyricsScrollSpeed]));
}

void SGRSetLyricsScrollSpeed(CGFloat speed, id changer) {
    [NSUserDefaults.standardUserDefaults setDouble:MAX(kSlowest, MIN(kFastest, speed)) forKey:SGRKeyLyricsScrollSpeed];
    changed(changer);
}

NSTimeInterval SGRLyricsScrolledDuration(NSTimeInterval duration) {
    return duration / SGRLyricsScrollSpeed();
}

CGFloat SGRLyricsWholeWordCursor(const double *starts, const CGFloat *rightEdges, NSUInteger count, double ms, CGFloat before) {
    CGFloat cursor = before;
    for (NSUInteger i = 0; i < count; i++) {
        if (starts[i] > ms) break;
        cursor = rightEdges[i];
    }
    return cursor;
}
