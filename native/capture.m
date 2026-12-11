#import <AppKit/AppKit.h>

@interface OverlayWindow : NSWindow
@end
@implementation OverlayWindow
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@interface Selection : NSView
@property CGFloat ratio;
@property NSPoint start;
@property NSPoint lastDragPoint;
@property NSRect selected;
@property NSRect selectionAtMouseDown;
@property BOOL movingSelection;
@property BOOL scrollingPage;
@property(strong) NSPanel *selectionControls;
@property(strong) NSButton *scrollButton;
@property(strong) NSButton *captureButton;
@property(copy) void (^finish)(NSRect);
- (void)showSelectionControls;
@end

@implementation Selection
- (BOOL)acceptsFirstResponder { return YES; }
- (void)resetCursorRects {
    [self addCursorRect:self.bounds cursor:NSCursor.crosshairCursor];
    if (!NSIsEmptyRect(self.selected)) [self addCursorRect:self.selected cursor:NSCursor.openHandCursor];
}
- (void)drawRect:(NSRect)dirty {
    [NSColor.clearColor setFill];
    NSRectFillUsingOperation(dirty, NSCompositingOperationCopy);
    NSBezierPath *shade = [NSBezierPath bezierPathWithRect:self.bounds];
    [shade appendBezierPathWithRect:self.selected];
    shade.windingRule = NSWindingRuleEvenOdd;
    [[NSColor colorWithWhite:0 alpha:0.48] setFill];
    [shade fill];
    // Borderless windows pass pointer events through fully transparent pixels.
    [[NSColor colorWithWhite:0 alpha:0.02] setFill];
    NSRectFillUsingOperation(self.selected, NSCompositingOperationSourceOver);
    [NSColor.whiteColor setStroke];
    [NSBezierPath strokeRect:self.selected];

}
- (void)updateSelection:(NSRect)selection {
    NSRect previous = self.selected;
    if (NSEqualRects(previous, selection)) return;
    self.selected = selection;
    NSRect changed = NSUnionRect(previous, selection);
    [self setNeedsDisplayInRect:NSInsetRect(changed, -2, -2)];

}

- (BOOL)hasSelection {
    return NSWidth(self.selected) >= 12 && NSHeight(self.selected) >= 12;
}

- (void)showSelectionControls {
    NSRect visible = self.window.screen.visibleFrame;
    NSRect frame = NSMakeRect(NSMidX(visible) - 166, NSMaxY(visible) - 58, 332, 42);
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:frame
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    panel.releasedWhenClosed = NO;
    panel.level = self.window.level + 1;
    panel.hidesOnDeactivate = NO;
    panel.collectionBehavior = self.window.collectionBehavior;
    panel.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    panel.backgroundColor = [NSColor colorWithWhite:0.14 alpha:1];

    self.scrollButton = [NSButton buttonWithTitle:@"移动选区" target:self action:@selector(togglePageScrolling:)];
    self.scrollButton.frame = NSMakeRect(8, 7, 112, 28);
    self.scrollButton.enabled = NO;
    self.captureButton = [NSButton buttonWithTitle:@"截图 (Enter)" target:self action:@selector(confirmSelection:)];
    self.captureButton.frame = NSMakeRect(122, 7, 109, 28);
    self.captureButton.enabled = NO;
    NSButton *cancel = [NSButton buttonWithTitle:@"取消 (Esc)" target:self action:@selector(cancelSelection:)];
    cancel.frame = NSMakeRect(233, 7, 91, 28);
    [panel.contentView addSubview:self.scrollButton];
    [panel.contentView addSubview:self.captureButton];
    [panel.contentView addSubview:cancel];

    self.selectionControls = panel;
    [panel orderFrontRegardless];
}

- (void)placeControlsBySelection {
    if (!self.hasSelection || !self.selectionControls) return;
    NSRect bounds = self.window.screen.visibleFrame;
    NSRect selected = [self.window convertRectToScreen:[self convertRect:self.selected toView:nil]];
    NSRect controls = self.selectionControls.frame;
    CGFloat margin = 8;
    CGFloat left = NSMinX(bounds) + margin;
    CGFloat right = NSMaxX(bounds) - NSWidth(controls) - margin;
    CGFloat bottom = NSMinY(bounds) + margin;
    CGFloat top = NSMaxY(bounds) - NSHeight(controls) - margin;
    CGFloat x = MAX(left, MIN(NSMidX(selected) - NSWidth(controls) / 2, right));
    CGFloat y = NSMinY(selected) - NSHeight(controls) - margin;
    if (y < bottom) y = NSMaxY(selected) + margin;
    y = MAX(bottom, MIN(y, top));
    [self.selectionControls setFrameOrigin:NSMakePoint(x, y)];
}

- (void)setPageScrollingEnabled:(BOOL)enabled {
    self.scrollingPage = enabled;
    self.window.ignoresMouseEvents = enabled;
    self.scrollButton.title = enabled ? @"移动选区" : @"滚动页面";
    self.scrollButton.toolTip = enabled ? @"网页可直接滚动。点此可调整选区位置。" : @"点此恢复滚动网页。";
}

- (void)togglePageScrolling:(id)sender {
    if (!self.hasSelection) return;
    [self setPageScrollingEnabled:!self.scrollingPage];
    if (!self.scrollingPage) {
        [NSApp activateIgnoringOtherApps:YES];
        [self.window makeKeyAndOrderFront:nil];
        [self.window makeFirstResponder:self];
    }
}

- (void)completeSelection:(NSRect)selection {
    [self.selectionControls orderOut:nil];
    self.selectionControls = nil;
    void (^finish)(NSRect) = self.finish;
    self.finish = nil;
    if (finish) finish(selection);
}

- (void)confirmSelection:(id)sender {
    if (self.hasSelection) [self completeSelection:self.selected];
}

- (void)cancelSelection:(id)sender {
    [self completeSelection:NSZeroRect];
}

- (void)mouseDown:(NSEvent *)event {
    self.start = [self convertPoint:event.locationInWindow fromView:nil];
    self.lastDragPoint = self.start;
    self.selectionAtMouseDown = self.selected;
    self.movingSelection = NSPointInRect(self.start, self.selected);
    [self.window makeFirstResponder:self];
}
- (void)mouseDragged:(NSEvent *)event {
    NSPoint start = self.start;
    NSPoint end = [self convertPoint:event.locationInWindow fromView:nil];
    if (self.movingSelection) {
        NSPoint last = self.lastDragPoint;
        self.lastDragPoint = end;
        NSRect moved = NSOffsetRect(self.selected, end.x - last.x, end.y - last.y);
        moved.origin.x = MAX(NSMinX(self.bounds), MIN(moved.origin.x, NSMaxX(self.bounds) - NSWidth(moved)));
        moved.origin.y = MAX(NSMinY(self.bounds), MIN(moved.origin.y, NSMaxY(self.bounds) - NSHeight(moved)));
        [self updateSelection:moved];
        return;
    }
    BOOL right = end.x >= start.x, up = end.y >= start.y;
    CGFloat maxWidth = right ? NSMaxX(self.bounds) - start.x : start.x;
    CGFloat maxHeight = up ? NSMaxY(self.bounds) - start.y : start.y;
    CGFloat requestedWidth = MAX(fabs(end.x - start.x), fabs(end.y - start.y) * self.ratio);
    CGFloat width = MIN(requestedWidth, MIN(maxWidth, maxHeight * self.ratio));
    CGFloat height = width / self.ratio;
    [self updateSelection:NSMakeRect(right ? start.x : start.x - width,
                                    up ? start.y : start.y - height, width, height)];
}
- (void)mouseUp:(NSEvent *)event {
    if (self.movingSelection && event.clickCount == 2 &&
        fabs(event.locationInWindow.x - [self convertPoint:self.start toView:nil].x) < 3 &&
        fabs(event.locationInWindow.y - [self convertPoint:self.start toView:nil].y) < 3) {
        [self confirmSelection:nil];
        return;
    }
    [self mouseDragged:event];
    if (NSWidth(self.selected) < 12 || NSHeight(self.selected) < 12) {
        [self updateSelection:self.selectionAtMouseDown];
    }
    self.movingSelection = NO;
    [self.window invalidateCursorRectsForView:self];
    self.scrollButton.enabled = self.hasSelection;
    self.captureButton.enabled = self.hasSelection;
    [self placeControlsBySelection];
    if (self.hasSelection) [self setPageScrollingEnabled:YES];
}
- (void)keyDown:(NSEvent *)event {
    if (event.keyCode == 53) [self cancelSelection:nil];
    else if (event.keyCode == 36 || event.keyCode == 76) [self confirmSelection:nil];
}
@end

typedef struct { NSInteger width; NSInteger height; } OutputSize;
static const OutputSize sizes[] = {{1080,1440}, {1080,1080}, {1440,1080}, {1080,1920}, {1920,1080}};

@interface ScreenshotApp : NSObject <NSApplicationDelegate>
@property NSInteger preset;
- (void)selectPreset;
@property(strong) NSWindow *overlay;
@property BOOL busy;
@end

@implementation ScreenshotApp
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    [self selectPreset];
}

- (void)selectPreset {
    if (self.busy || self.overlay) return;
    NSPoint pointer = NSEvent.mouseLocation;
    NSScreen *screen = NSScreen.screens.firstObject;
    for (NSScreen *candidate in NSScreen.screens) {
        if (NSPointInRect(pointer, candidate.frame)) { screen = candidate; break; }
    }
    if (!screen) { exit(2); }
    NSRect frame = screen.frame;
    CGFloat primaryTop = NSMaxY(NSScreen.screens.firstObject.frame);
    OutputSize size = sizes[self.preset];
    OverlayWindow *window = [[OverlayWindow alloc] initWithContentRect:frame
        styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    window.releasedWhenClosed = NO;
    window.level = NSScreenSaverWindowLevel;
    window.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                                NSWindowCollectionBehaviorFullScreenAuxiliary;
    window.opaque = NO;
    window.backgroundColor = NSColor.clearColor;
    window.hasShadow = NO;
    Selection *view = [[Selection alloc] initWithFrame:NSMakeRect(0, 0, frame.size.width, frame.size.height)];
    view.ratio = (CGFloat)size.width / size.height;
    __weak ScreenshotApp *weakSelf = self;
    view.finish = ^(NSRect selected) {
        ScreenshotApp *app = weakSelf;
        [app.overlay orderOut:nil];
        app.overlay = nil;
        if (NSIsEmptyRect(selected)) { exit(3); }
        NSRect region = NSIntegralRect(NSMakeRect(NSMinX(frame) + NSMinX(selected),
            primaryTop - NSMinY(frame) - NSMaxY(selected), NSWidth(selected), NSHeight(selected)));
        app.busy = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            [app captureRegion:region outputSize:size];
            app.busy = NO;
        });
    };
    window.contentView = view;
    self.overlay = window;
    [NSApp activateIgnoringOtherApps:YES];
    [window makeKeyAndOrderFront:nil];
    [window makeFirstResponder:view];
    [view showSelectionControls];
}

- (void)captureRegion:(NSRect)region outputSize:(OutputSize)size {
    NSURL *temp = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]
        URLByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingString:@".png"]];
    NSString *coords = [NSString stringWithFormat:@"%.0f,%.0f,%.0f,%.0f",
        region.origin.x, region.origin.y, region.size.width, region.size.height];
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/sbin/screencapture"];
    task.arguments = @[@"-x", @"-R", coords, temp.path];
    NSError *error;
    if (![task launchAndReturnError:&error]) { [self showError:error.localizedDescription]; return; }
    [task waitUntilExit];
    NSData *raw = [NSData dataWithContentsOfURL:temp];
    [NSFileManager.defaultManager removeItemAtURL:temp error:NULL];
    NSBitmapImageRep *source = raw ? [[NSBitmapImageRep alloc] initWithData:raw] : nil;
    if (task.terminationStatus || !source) {
        [self showError:@"截图失败。请在系统设置 → 隐私与安全性 → 屏幕与系统录音中检查截图权限。"];
        return;
    }
    // Convert the preset to its smallest integer ratio, then use as many
    // captured pixels as possible while keeping the requested aspect ratio.
    NSInteger divisor = size.width;
    for (NSInteger remainder = size.height; remainder != 0;) {
        NSInteger next = divisor % remainder;
        divisor = remainder;
        remainder = next;
    }
    NSInteger unitWidth = size.width / divisor;
    NSInteger unitHeight = size.height / divisor;
    NSInteger units = MIN(source.pixelsWide / unitWidth, source.pixelsHigh / unitHeight);
    NSInteger width = units * unitWidth;
    NSInteger height = units * unitHeight;
    CGImageRef image = source.CGImage;
    if (!image || units == 0) { [self showError:@"截图区域太小，请选大一点。"]; return; }
    CGRect crop = CGRectMake((source.pixelsWide - width) / 2, (source.pixelsHigh - height) / 2, width, height);
    CGImageRef cropped = CGImageCreateWithImageInRect(image, crop);
    if (!cropped) { [self showError:@"无法裁切截图。"]; return; }
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithCGImage:cropped];
    CGImageRelease(cropped);
    NSData *data = [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    if (!data) { [self showError:@"无法编码 PNG。"]; return; }
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.dateFormat = @"yyyy-MM-dd HH.mm.ss.SSS";
    NSString *name = [NSString stringWithFormat:@"截图 %@.png", [formatter stringFromDate:NSDate.date]];
    NSURL *desktop = [NSFileManager.defaultManager URLForDirectory:NSDesktopDirectory inDomain:NSUserDomainMask
                                                  appropriateForURL:nil create:NO error:&error];
    if (!desktop || ![data writeToURL:[desktop URLByAppendingPathComponent:name] options:NSDataWritingAtomic error:&error]) {
        [self showError:error.localizedDescription];
        return;
    }
    [NSPasteboard.generalPasteboard clearContents];
    [NSPasteboard.generalPasteboard setData:data forType:NSPasteboardTypePNG];

    puts(name.UTF8String);
    exit(0);
}

- (void)showError:(NSString *)message {
    fprintf(stderr, "%s\n", message.UTF8String);
    exit(2);
}
@end

int main(int argc, const char *argv[]) {
    if (argc != 2 || strlen(argv[1]) != 1 || argv[1][0] < '0' || argv[1][0] > '4') return 2;
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        ScreenshotApp *delegate = [ScreenshotApp new];
        delegate.preset = argv[1][0] - '0';
        app.delegate = delegate;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [app run];
    }
    return 0;
}
