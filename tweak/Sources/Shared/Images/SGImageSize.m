#import <ImageIO/ImageIO.h>
#import "SGImageSize.h"

static UIImage *fromSource(CGImageSourceRef source, CGFloat points) {
    if (!source || CGImageSourceGetCount(source) == 0) return nil;
    CGFloat scale = UIScreen.mainScreen.scale ?: 3;
    NSInteger largest = (NSInteger)ceil(MAX(1, points) * scale);
    NSDictionary *options = @{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (__bridge NSString *)kCGImageSourceShouldCacheImmediately: @YES,
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform: @YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize: @(largest),
    };
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    if (!image) return nil;
    // The thumbnail is never larger than the file, so a small picture keeps its own pixels.
    UIImage *result = [UIImage imageWithCGImage:image scale:scale orientation:UIImageOrientationUp];
    CGImageRelease(image);
    return result;
}

UIImage *SGImageFromData(NSData *data, CGFloat points) {
    if (!data.length) return nil;
    NSDictionary *options = @{(__bridge NSString *)kCGImageSourceShouldCache: @NO};
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, (__bridge CFDictionaryRef)options);
    UIImage *image = fromSource(source, points);
    if (source) CFRelease(source);
    return image;
}

UIImage *SGImageFromFile(NSString *path, CGFloat points) {
    if (!path.length) return nil;
    NSDictionary *options = @{(__bridge NSString *)kCGImageSourceShouldCache: @NO};
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], (__bridge CFDictionaryRef)options);
    UIImage *image = fromSource(source, points);
    if (source) CFRelease(source);
    return image;
}

CGFloat SGImageScreenPoints(void) {
    CGSize size = UIScreen.mainScreen.bounds.size;
    return MAX(size.width, size.height);
}
