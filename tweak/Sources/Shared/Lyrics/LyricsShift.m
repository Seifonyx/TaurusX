#import "LyricsShift.h"

const NSInteger SGLyricsShiftStepMs = 250, SGLyricsShiftMostMs = 5000;
NSNotificationName const SGLyricsShiftDidChangeNotification = @"SGLyricsShiftDidChangeNotification";
// Songs past this many are forgotten, the ones nudged longest ago first.
static const NSUInteger kMostSongs = 300;
static NSString *const kOrderKey = @"order";

static NSDictionary *stored(void) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:SGKeyLyricsSongShifts];
    return [value isKindOfClass:NSDictionary.class] ? value : @{};
}

NSInteger SGLyricsSongShiftMs(NSString *trackID) {
    if (!trackID.length) return 0;
    id value = stored()[trackID];
    return [value isKindOfClass:NSNumber.class] ? [value integerValue] : 0;
}

void SGLyricsSetSongShiftMs(NSString *trackID, NSInteger ms) {
    if (!trackID.length || [trackID isEqualToString:kOrderKey]) return;
    ms = MAX(-SGLyricsShiftMostMs, MIN(SGLyricsShiftMostMs, ms));
    ms = (NSInteger)lround((double)ms / SGLyricsShiftStepMs) * SGLyricsShiftStepMs;
    if (ms == SGLyricsSongShiftMs(trackID)) return;
    NSMutableDictionary *shifts = [stored() mutableCopy];
    NSMutableArray *order = [shifts[kOrderKey] isKindOfClass:NSArray.class] ? [shifts[kOrderKey] mutableCopy] : [NSMutableArray array];
    [order removeObject:trackID];
    if (ms) {
        shifts[trackID] = @(ms);
        [order addObject:trackID];
    } else {
        [shifts removeObjectForKey:trackID];
    }
    while (order.count > kMostSongs) {
        [shifts removeObjectForKey:order.firstObject];
        [order removeObjectAtIndex:0];
    }
    shifts[kOrderKey] = order;
    [NSUserDefaults.standardUserDefaults setObject:shifts forKey:SGKeyLyricsSongShifts];
    void (^post)(void) = ^{
        [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsShiftDidChangeNotification object:trackID];
    };
    if (NSThread.isMainThread) post();
    else dispatch_async(dispatch_get_main_queue(), post);
}

NSInteger SGLyricsShiftedPositionMs(NSInteger positionMs, NSString *trackID) {
    if (positionMs < 0) return positionMs;
    return MAX(0, positionMs + SGLyricsSongShiftMs(trackID));
}

static NSString *seconds(NSInteger ms) {
    NSString *text = [NSString stringWithFormat:@"%.2f", labs(ms) / 1000.0];
    while ([text hasSuffix:@"0"]) text = [text substringToIndex:text.length - 1];
    if ([text hasSuffix:@"."]) text = [text substringToIndex:text.length - 1];
    return text;
}

NSString *SGLyricsShiftText(NSInteger ms) {
    if (ms == 0) return @"On time";
    return [NSString stringWithFormat:@"%@ s %@", seconds(ms), ms > 0 ? @"earlier" : @"later"];
}
