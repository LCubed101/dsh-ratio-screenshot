#import <AppKit/AppKit.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>

// Compare vertical overlaps on a low-width, full-height luminance image.
static const size_t RatioSampleWidth = 32;

static NSData *RatioLuminance(CGImageRef image) {
    size_t height = CGImageGetHeight(image);
    NSMutableData *data = [NSMutableData dataWithLength:RatioSampleWidth * height];
    CGColorSpaceRef grayscale = CGColorSpaceCreateDeviceGray();
    CGContextRef context = CGBitmapContextCreate(data.mutableBytes, RatioSampleWidth, height,
        8, RatioSampleWidth, grayscale, kCGImageAlphaNone);
    CGColorSpaceRelease(grayscale);
    if (!context) return nil;
    CGContextSetInterpolationQuality(context, kCGInterpolationMedium);
    CGContextDrawImage(context, CGRectMake(0, 0, RatioSampleWidth, height), image);
    CGContextRelease(context);
    return data;
}

static double RatioOverlapScore(const uint8_t *previous, const uint8_t *current, NSInteger height, NSInteger shift) {
    NSInteger start = MAX(0, -shift);
    NSInteger end = MIN(height, height - shift);
    NSInteger margin = (end - start) / 12;
    start += margin;
    end -= margin;
    NSInteger step = MAX(1, (end - start) / 48);
    double error = 0;
    NSInteger count = 0;
    for (NSInteger row = start; row < end; row += step) {
        for (size_t col = 0; col < RatioSampleWidth; col++) {
            int delta = (int)previous[(row + shift) * RatioSampleWidth + col] -
                        (int)current[row * RatioSampleWidth + col];
            error += MIN(32, abs(delta));
            count++;
        }
    }
    return count ? error / count : INFINITY;
}

// Positive shift means the document was scrolled down. NSNotFound means the
// view changed too much to safely stitch it to the previous frame.
static NSInteger RatioVerticalShift(NSData *previous, NSData *current, NSInteger height) {
    const uint8_t *before = previous.bytes;
    const uint8_t *after = current.bytes;
    double baseline = RatioOverlapScore(before, after, height, 0);
    if (baseline < 0.65) return 0;

    NSInteger limit = height * 2 / 3;
    NSInteger best = 0;
    double bestScore = baseline;
    for (NSInteger shift = -limit; shift <= limit; shift++) {
        double score = RatioOverlapScore(before, after, height, shift) + fabs((double)shift) * 0.0006;
        if (score < bestScore) { best = shift; bestScore = score; }
    }
    if (best == 0 || bestScore > 8 || bestScore > baseline * 0.68) return NSNotFound;
    return best;
}

static CGContextRef RatioCreateCanvas(size_t width, size_t height) {
    CGColorSpaceRef color = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, color, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(color);
    return context;
}

@interface RatioScrollStitch : NSObject
@property(strong) NSMutableArray<NSBitmapImageRep *> *strips;
@property(strong) NSData *previous;
@property NSInteger width;
@property NSInteger height;
@property NSInteger lastTop;
@property NSInteger minTop;
@property NSInteger maxBottom;
- (NSString *)addImage:(CGImageRef)image;
- (NSData *)PNG;
- (NSImage *)preview;
@end

@implementation RatioScrollStitch
- (instancetype)init {
    self = [super init];
    if (self) _strips = [NSMutableArray array];
    return self;
}

- (NSString *)addImage:(CGImageRef)image {
    NSInteger width = CGImageGetWidth(image), height = CGImageGetHeight(image);
    if (width < 32 || height < 48) return @"选区太小";
    NSData *sample = RatioLuminance(image);
    if (!sample) return @"读取画面失败";
    if (!self.previous) {
        self.width = width;
        self.height = height;
        self.maxBottom = height;
        self.previous = sample;
        [self.strips addObject:[[NSBitmapImageRep alloc] initWithCGImage:image]];
        return @"可以开始滚动";
    }
    if (width != self.width || height != self.height) return @"选区尺寸已变化";
    NSInteger offset = RatioVerticalShift(self.previous, sample, height);
    if (offset == NSNotFound) return @"请慢一点滚动";
    if (!offset) return nil;

    NSInteger top = self.lastTop + offset;
    NSInteger bottom = top + height;
    NSInteger combinedHeight = MAX(bottom, self.maxBottom) - MIN(top, self.minTop);
    if (combinedHeight > 20000 || (int64_t)combinedHeight * width > 50000000) {
        return @"已到长度上限";
    }
    BOOL prepend = top < self.minTop;
    NSInteger newHeight = prepend ? self.minTop - top : MAX(0, bottom - self.maxBottom);
    if (newHeight) {
        CGRect rect = CGRectMake(0, prepend ? 0 : height - newHeight, width, newHeight);
        CGImageRef cropped = CGImageCreateWithImageInRect(image, rect);
        CGContextRef canvas = RatioCreateCanvas(width, newHeight);
        if (!cropped || !canvas) {
            if (cropped) CGImageRelease(cropped);
            if (canvas) CGContextRelease(canvas);
            return @"读取画面失败";
        }
        CGContextDrawImage(canvas, CGRectMake(0, 0, width, newHeight), cropped);
        CGImageRef strip = CGBitmapContextCreateImage(canvas);
        CGContextRelease(canvas);
        CGImageRelease(cropped);
        if (!strip) return @"读取画面失败";
        NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithCGImage:strip];
        CGImageRelease(strip);
        if (prepend) [self.strips insertObject:bitmap atIndex:0];
        else [self.strips addObject:bitmap];
        self.minTop = MIN(self.minTop, top);
        self.maxBottom = MAX(self.maxBottom, bottom);
    }
    self.lastTop = top;
    self.previous = sample;
    return [NSString stringWithFormat:@"已拼接 %ld px", (long)combinedHeight];
}

- (NSBitmapImageRep *)renderWidth:(NSInteger)width height:(NSInteger)height {
    NSInteger total = self.maxBottom - self.minTop;
    if (total <= 0 || width <= 0 || height <= 0) return nil;
    CGContextRef canvas = RatioCreateCanvas(width, height);
    if (!canvas) return nil;
    NSInteger cursor = total;
    for (NSBitmapImageRep *strip in self.strips) {
        NSInteger upper = llround((double)cursor * height / total);
        cursor -= strip.pixelsHigh;
        NSInteger lower = llround((double)cursor * height / total);
        if (upper > lower) {
            CGContextDrawImage(canvas, CGRectMake(0, lower, width, upper - lower), strip.CGImage);
        }
    }
    CGImageRef image = CGBitmapContextCreateImage(canvas);
    CGContextRelease(canvas);
    if (!image) return nil;
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithCGImage:image];
    CGImageRelease(image);
    return bitmap;
}

- (NSData *)PNG {
    NSBitmapImageRep *bitmap = [self renderWidth:self.width height:self.maxBottom - self.minTop];
    return [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
}

- (NSImage *)preview {
    NSInteger total = self.maxBottom - self.minTop;
    if (total <= 0 || self.width <= 0) return nil;
    double scale = MIN(1, MIN(116.0 / self.width, 232.0 / total));
    NSBitmapImageRep *bitmap = [self renderWidth:MAX(1, llround(self.width * scale))
                                         height:MAX(1, llround(total * scale))];
    if (!bitmap) return nil;
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(bitmap.pixelsWide, bitmap.pixelsHigh)];
    [image addRepresentation:bitmap];
    return image;
}
@end

API_AVAILABLE(macos(14.0))
@interface RatioScrollCapture : NSObject
@property(strong) RatioScrollStitch *stitch;
@property(strong) SCContentFilter *filter;
@property(strong) SCStreamConfiguration *configuration;
@property(strong) NSTimer *timer;
@property BOOL stopped;
@property BOOL pending;
@property BOOL paused;
@property NSUInteger generation;
@property BOOL finishing;
@property(copy) void (^status)(NSString *, BOOL);
@property(copy) void (^finish)(NSData *, NSString *);
- (void)startOnScreen:(NSScreen *)screen region:(NSRect)region excludingWindows:(NSSet<NSNumber *> *)windowIDs;
- (void)pause;
- (void)resumeWithRegion:(NSRect)region;
- (void)save;
- (void)cancel;
@end

@implementation RatioScrollCapture
- (void)startOnScreen:(NSScreen *)screen region:(NSRect)region excludingWindows:(NSSet<NSNumber *> *)windowIDs {
    self.stitch = [RatioScrollStitch new];
    NSNumber *displayID = screen.deviceDescription[@"NSScreenNumber"];
    CGFloat scale = screen.backingScaleFactor;
    [SCShareableContent getShareableContentExcludingDesktopWindows:NO onScreenWindowsOnly:YES
        completionHandler:^(SCShareableContent *content, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.stopped) return;
            SCDisplay *display = nil;
            for (SCDisplay *candidate in content.displays) {
                if (candidate.displayID == displayID.unsignedIntValue) { display = candidate; break; }
            }
            if (!display) {
                [self complete:nil error:error.localizedDescription ?: @"找不到选区所在的屏幕。"];
                return;
            }
            NSMutableArray<SCWindow *> *overlays = [NSMutableArray array];
            for (SCWindow *window in content.windows) {
                if ([windowIDs containsObject:@(window.windowID)]) [overlays addObject:window];
            }
            self.filter = [[SCContentFilter alloc] initWithDisplay:display excludingWindows:overlays];
            SCStreamConfiguration *config = [SCStreamConfiguration new];
            config.sourceRect = region;
            config.width = (size_t)round(NSWidth(region) * scale);
            config.height = (size_t)round(NSHeight(region) * scale);
            config.showsCursor = NO;
            self.configuration = config;
            [self sample];
        });
    }];
}

- (void)sample {
    if (self.stopped || self.pending || self.paused) return;
    self.pending = YES;
    NSUInteger generation = self.generation;
    [SCScreenshotManager captureImageWithFilter:self.filter configuration:self.configuration
        completionHandler:^(CGImageRef image, NSError *error) {
        if (image) CGImageRetain(image);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.stopped || generation != self.generation) {
                if (image) CGImageRelease(image);
                return;
            }
            self.pending = NO;
            BOOL hadFrame = self.stitch.previous != nil;
            if (!image && !hadFrame) {
                [self complete:nil error:error.localizedDescription ?: @"无法读取选区画面。"];
                return;
            }
            NSString *status = image ? [self.stitch addImage:image] : @"读取画面失败";
            if (image) CGImageRelease(image);
            BOOL ready = self.stitch.previous != nil;
            if (!ready) {
                [self complete:nil error:status ?: @"无法读取选区画面。"];
                return;
            }
            if (status && self.status) self.status(status, !hadFrame);
            if (self.finishing) {
                NSData *png = [self.stitch PNG];
                [self complete:png error:png ? nil : @"无法保存长截图。"];
            } else if (!self.timer) {
                __weak RatioScrollCapture *capture = self;
                self.timer = [NSTimer scheduledTimerWithTimeInterval:0.22 repeats:YES block:^(NSTimer *timer) {
                    [capture sample];
                }];
            }
        });
    }];
}

- (void)pause {
    self.paused = YES;
    self.generation++;
    self.pending = NO;
    [self.timer invalidate];
    self.timer = nil;
}

- (void)resumeWithRegion:(NSRect)region {
    if (self.stopped || !self.paused) return;
    SCStreamConfiguration *config = [SCStreamConfiguration new];
    config.sourceRect = region;
    config.width = self.configuration.width;
    config.height = self.configuration.height;
    config.showsCursor = NO;
    self.configuration = config;
    self.paused = NO;
    [self sample];
}

- (void)save {
    if (self.stopped || !self.stitch.previous) return;
    if (self.paused) {
        NSData *png = [self.stitch PNG];
        [self complete:png error:png ? nil : @"无法保存长截图。"];
        return;
    }
    self.finishing = YES;
    [self.timer invalidate];
    self.timer = nil;
    [self sample];
}

- (void)cancel {
    self.stopped = YES;
    [self.timer invalidate];
    self.timer = nil;
    self.status = nil;
    self.finish = nil;
}

- (void)complete:(NSData *)image error:(NSString *)error {
    void (^finish)(NSData *, NSString *) = self.finish;
    [self cancel];
    if (finish) finish(image, error);
}
@end
