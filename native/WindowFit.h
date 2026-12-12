#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import "OutputSize.h"

typedef struct {
    CGWindowID identifier;
    pid_t owner;
    CGRect frame;
} RatioTargetWindow;

static RatioTargetWindow RatioWindowAtPoint(CGPoint point) {
    CFArrayRef list = CGWindowListCopyWindowInfo(
        kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID);
    NSArray<NSDictionary *> *windows = CFBridgingRelease(list);
    for (NSDictionary *window in windows) {
        pid_t owner = [window[(__bridge NSString *)kCGWindowOwnerPID] intValue];
        if ([window[(__bridge NSString *)kCGWindowLayer] integerValue] != 0 ||
            owner == NSProcessInfo.processInfo.processIdentifier ||
            [window[(__bridge NSString *)kCGWindowAlpha] doubleValue] <= 0) continue;
        CGRect bounds;
        NSDictionary *geometry = window[(__bridge NSString *)kCGWindowBounds];
        if (geometry && CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)geometry, &bounds) &&
            CGRectContainsPoint(bounds, point)) {
            return (RatioTargetWindow){[window[(__bridge NSString *)kCGWindowNumber] unsignedIntValue], owner, bounds};
        }
    }
    return (RatioTargetWindow){0};
}

static BOOL RatioAXRead(AXUIElementRef window, CFStringRef attribute, AXValueType type, void *value) {
    CFTypeRef result = NULL;
    if (AXUIElementCopyAttributeValue(window, attribute, &result) != kAXErrorSuccess || !result) return NO;
    BOOL success = CFGetTypeID(result) == AXValueGetTypeID() &&
        AXValueGetValue((AXValueRef)result, type, value);
    CFRelease(result);
    return success;
}

static BOOL RatioAXWrite(AXUIElementRef window, CFStringRef attribute, AXValueType type, const void *value) {
    AXValueRef encoded = AXValueCreate(type, value);
    if (!encoded) return NO;
    AXError result = AXUIElementSetAttributeValue(window, attribute, encoded);
    CFRelease(encoded);
    return result == kAXErrorSuccess;
}

static BOOL RatioAXFrame(AXUIElementRef window, CGRect *frame) {
    return RatioAXRead(window, kAXPositionAttribute, kAXValueCGPointType, &frame->origin) &&
        RatioAXRead(window, kAXSizeAttribute, kAXValueCGSizeType, &frame->size);
}

static CGFloat RatioFrameDistance(CGRect first, CGRect second) {
    return MAX(MAX(fabs(first.origin.x - second.origin.x), fabs(first.origin.y - second.origin.y)),
        MAX(fabs(first.size.width - second.size.width), fabs(first.size.height - second.size.height)));
}

static BOOL RatioApplyAXFrame(AXUIElementRef window, CGRect frame) {
    CGRect before;
    if (!RatioAXFrame(window, &before)) return NO;
    BOOL sameSize = fabs(before.size.width - frame.size.width) <= 1 &&
        fabs(before.size.height - frame.size.height) <= 1;
    if (!sameSize && !RatioAXWrite(window, kAXSizeAttribute, kAXValueCGSizeType, &frame.size)) return NO;
    // Electron may recenter the window while applying its new size.
    if (!sameSize) [NSThread sleepForTimeInterval:0.35];
    BOOL moved = RatioAXWrite(window, kAXPositionAttribute, kAXValueCGPointType, &frame.origin);
    return moved;
}

static NSString *RatioPlaceWindow(RatioTargetWindow target, CGRect destination) {
    AXUIElementRef app = AXUIElementCreateApplication(target.owner);
    AXUIElementSetMessagingTimeout(app, 0.5);
    CFTypeRef rawWindows = NULL;
    AXError result = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute, &rawWindows);
    CFRelease(app);
    __attribute__((objc_precise_lifetime)) NSArray *windows = CFBridgingRelease(rawWindows);
    if (result != kAXErrorSuccess || ![windows isKindOfClass:NSArray.class]) return @"无法调整窗口";
    AXUIElementRef selected = NULL;
    CGFloat distance = 5;
    for (id candidate in windows) {
        AXUIElementRef window = (__bridge AXUIElementRef)candidate;
        CGRect frame;
        if (!RatioAXFrame(window, &frame)) continue;
        CGFloat delta = RatioFrameDistance(frame, target.frame);
        if (delta < distance) {
            selected = window;
            distance = delta;
        } else if (selected && fabs(delta - distance) < 0.01) {
            // Overlapping windows with identical bounds cannot be identified safely.
            selected = NULL;
        }
    }
    if (!selected) return @"无法识别窗口";
    Boolean movable = false, resizable = false;
    AXUIElementIsAttributeSettable(selected, kAXPositionAttribute, &movable);
    AXUIElementIsAttributeSettable(selected, kAXSizeAttribute, &resizable);
    if (!movable || !resizable) return @"窗口不可缩放";

    CGRect original;
    if (!RatioAXFrame(selected, &original)) return @"无法读取窗口";
    if (RatioApplyAXFrame(selected, destination)) {
        for (NSInteger attempt = 0; attempt < 4; attempt++) {
            CGRect actual;
            if (RatioAXFrame(selected, &actual) && RatioFrameDistance(actual, destination) <= 2) {
                AXUIElementPerformAction(selected, kAXRaiseAction);
                return nil;
            }
            if (attempt < 3) [NSThread sleepForTimeInterval:0.05];
        }
    }
    RatioApplyAXFrame(selected, original);
    return @"框太小或窗口受限";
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
