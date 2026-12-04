// LyricsDownloadMenu.h says what this does.
#import "Core/SGCore.h"
#import "Shared/Lyrics/LyricsDownload.h"
#import "Shared/Lyrics/LyricsDownloadMenu.h"

UIAction *SGLyricsDownloadAction(NSString *contextURI) {
    NSString *context = SGLyricsDownloadContext(contextURI);
    if (!context) return nil;
    NSString *status = SGLyricsDownloadStatusFor(context);
    SGLyricsDownloadRun run;
    BOOL busy = [SGLyricsDownloadWaiting() containsObject:context]
             || (SGLyricsDownloadCurrent(&run) && [run.context isEqualToString:context]);
    BOOL saved = SGLyricsSavedContext(context) != nil;
    NSString *title = busy ? @"Stop Saving Lyrics" : saved ? @"Update Saved Lyrics" : @"Save Lyrics";
    UIAction *item = [UIAction actionWithTitle:title
                                         image:[UIImage systemImageNamed:busy ? @"stop.circle" : @"text.quote"]
                                    identifier:nil
                                       handler:^(UIAction *action) {
        if (busy) SGLyricsDownloadStop(context);
        else SGLyricsDownloadStart(context);
    }];
    item.subtitle = status ?: @"Keep them for offline and the lock screen";
    return item;
}

NSString *SGPageURIOf(UIView *view) {
    for (UIResponder *responder = view; responder; responder = responder.nextResponder) {
        if (![responder isKindOfClass:UIViewController.class] || ![responder respondsToSelector:@selector(spt_pageURI)]) continue;
        id uri = [(id)responder performSelector:@selector(spt_pageURI)];
        NSString *text = [uri isKindOfClass:NSURL.class] ? [uri absoluteString] : [uri isKindOfClass:NSString.class] ? uri : nil;
        if (text.length) return text;
    }
    return nil;
}
