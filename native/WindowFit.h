#import <AppKit/AppKit.h>
#import "OutputSize.h"

static CGWindowID RatioWindowAtPoint(CGPoint point) {
    CFArrayRef list = CGWindowListCopyWindowInfo(
        kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID);
    NSArray<NSDictionary *> *windows = CFBridgingRelease(list);
    for (NSDictionary *window in windows) {
        if ([window[(__bridge NSString *)kCGWindowLayer] integerValue] != 0 ||
            [window[(__bridge NSString *)kCGWindowOwnerPID] intValue] == NSProcessInfo.processInfo.processIdentifier ||
            [window[(__bridge NSString *)kCGWindowAlpha] doubleValue] <= 0) continue;
        CGRect bounds;
        NSDictionary *geometry = window[(__bridge NSString *)kCGWindowBounds];
        if (geometry && CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)geometry, &bounds) &&
            CGRectContainsPoint(bounds, point)) {
            return [window[(__bridge NSString *)kCGWindowNumber] unsignedIntValue];
        }
    }
    return kCGNullWindowID;
}

static NSData *RatioFitWindowImage(CGImageRef image, OutputSize size) {
    if (!image || size.width <= 0 || size.height <= 0) return nil;
    CGColorSpaceRef color = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef canvas = CGBitmapContextCreate(NULL, size.width, size.height, 8, 0,
        color, kCGImageAlphaNoneSkipLast);
    CGColorSpaceRelease(color);
    if (!canvas) return nil;
    CGContextSetRGBFillColor(canvas, 0.94, 0.93, 0.92, 1);
    CGContextFillRect(canvas, CGRectMake(0, 0, size.width, size.height));
    CGFloat scale = MIN((CGFloat)size.width / CGImageGetWidth(image), (CGFloat)size.height / CGImageGetHeight(image));
    CGFloat width = CGImageGetWidth(image) * scale;
    CGFloat height = CGImageGetHeight(image) * scale;
    CGContextSetInterpolationQuality(canvas, kCGInterpolationHigh);
    CGContextDrawImage(canvas, CGRectMake((size.width - width) / 2, (size.height - height) / 2, width, height), image);
    CGImageRef fitted = CGBitmapContextCreateImage(canvas);
    CGContextRelease(canvas);
    if (!fitted) return nil;
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithCGImage:fitted];
    CGImageRelease(fitted);
    return [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
}

static OutputSize RatioWindowCanvas(OutputSize size, BOOL custom, NSRect selection, CGFloat backingScale) {
    if (!custom) return size;
    NSInteger a = size.width;
    NSInteger b = size.height;
    while (b) {
        NSInteger remainder = a % b;
        a = b;
        b = remainder;
    }
    NSInteger widthUnit = size.width / a;
    NSInteger heightUnit = size.height / a;
    NSInteger copies = MAX(1, (NSInteger)floor(MIN(NSWidth(selection) * backingScale / widthUnit,
                                                     NSHeight(selection) * backingScale / heightUnit)));
    return (OutputSize){widthUnit * copies, heightUnit * copies};
}

static NSData *RatioCaptureFittedWindow(CGWindowID window, OutputSize canvas) {
    NSURL *file = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]
        URLByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingString:@".png"]];
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/sbin/screencapture"];
    task.arguments = @[@"-x", @"-o", @"-l", [NSString stringWithFormat:@"%u", window], file.path];
    if (![task launchAndReturnError:NULL]) return nil;
    [task waitUntilExit];
    NSData *raw = task.terminationStatus ? nil : [NSData dataWithContentsOfURL:file];
    [NSFileManager.defaultManager removeItemAtURL:file error:NULL];
    NSBitmapImageRep *bitmap = raw ? [[NSBitmapImageRep alloc] initWithData:raw] : nil;
    return RatioFitWindowImage(bitmap.CGImage, canvas);
}
