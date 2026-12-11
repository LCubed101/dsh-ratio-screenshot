#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>

@interface OverlayWindow : NSWindow
@end
@implementation OverlayWindow
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@interface Selection : NSView
@property CGFloat ratio;
@property NSPoint start;
@property NSRect selected;
@property(copy) void (^finish)(NSRect);
@end

@implementation Selection
- (BOOL)acceptsFirstResponder { return YES; }
- (void)resetCursorRects { [self addCursorRect:self.bounds cursor:NSCursor.crosshairCursor]; }
- (void)drawRect:(NSRect)dirty {
    NSBezierPath *shade = [NSBezierPath bezierPathWithRect:self.bounds];
    [shade appendBezierPathWithRect:self.selected];
    shade.windingRule = NSWindingRuleEvenOdd;
    [[NSColor colorWithWhite:0 alpha:0.48] setFill];
    [shade fill];
    [NSColor.whiteColor setStroke];
    [NSBezierPath strokeRect:self.selected];
    NSString *hint = @"拖动框选 · 松开截图 · Esc 取消";
    NSDictionary *style = @{NSFontAttributeName: [NSFont systemFontOfSize:16],
                            NSForegroundColorAttributeName: NSColor.whiteColor};
    CGFloat width = [hint sizeWithAttributes:style].width;
    [hint drawAtPoint:NSMakePoint((NSWidth(self.bounds) - width) / 2, NSHeight(self.bounds) - 65)
       withAttributes:style];
}
- (void)mouseDown:(NSEvent *)event {
    self.start = [self convertPoint:event.locationInWindow fromView:nil];
}
- (void)mouseDragged:(NSEvent *)event {
    NSPoint start = self.start;
    NSPoint end = [self convertPoint:event.locationInWindow fromView:nil];
    BOOL right = end.x >= start.x, up = end.y >= start.y;
    CGFloat maxWidth = right ? NSMaxX(self.bounds) - start.x : start.x;
    CGFloat maxHeight = up ? NSMaxY(self.bounds) - start.y : start.y;
    CGFloat width = MIN(MIN(fabs(end.x - start.x), maxWidth),
                        MIN(fabs(end.y - start.y), maxHeight) * self.ratio);
    CGFloat height = width / self.ratio;
    self.selected = NSMakeRect(right ? start.x : start.x - width,
                               up ? start.y : start.y - height, width, height);
    self.needsDisplay = YES;
}
- (void)mouseUp:(NSEvent *)event {
    [self mouseDragged:event];
    if (NSWidth(self.selected) >= 12 && NSHeight(self.selected) >= 12) self.finish(self.selected);
}
- (void)keyDown:(NSEvent *)event {
    if (event.keyCode == 53) self.finish(NSZeroRect);
}
@end

typedef struct { NSInteger width; NSInteger height; } OutputSize;
static const OutputSize sizes[] = {{1080,1440}, {1080,1080}, {1440,1080}, {1080,1920}, {1920,1080}};

@interface ScreenshotApp : NSObject <NSApplicationDelegate>
@property(strong) NSStatusItem *status;
@property(strong) NSWindow *overlay;
@property BOOL busy;
@property EventHotKeyRef captureHotKey;
@property EventHandlerRef hotKeyHandler;
- (void)startCaptureWithPreset:(NSInteger)preset;
@end

static OSStatus StartCapture(EventHandlerCallRef next, EventRef event, void *context) {
    EventHotKeyID identifier;
    OSStatus result = GetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID,
                                        NULL, sizeof(identifier), NULL, &identifier);
    if (result != noErr || identifier.signature != 'Dwen' || identifier.id != 1) {
        return eventNotHandledErr;
    }
    ScreenshotApp *app = (__bridge ScreenshotApp *)context;
    [app startCaptureWithPreset:0];
    return noErr;
}

@implementation ScreenshotApp
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    self.status = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    self.status.button.title = @"截图";
    NSMenu *menu = [NSMenu new];
    NSArray *titles = @[@"3:4 小红书", @"1:1 方形", @"4:3 横版", @"9:16 竖版", @"16:9 横版"];
    [titles enumerateObjectsUsingBlock:^(NSString *title, NSUInteger index, BOOL *stop) {
        NSMenuItem *item = [menu addItemWithTitle:title action:@selector(selectPreset:) keyEquivalent:@""];
        item.target = self;
        item.tag = index;
    }];
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:@"退出比例截图" action:@selector(terminate:) keyEquivalent:@"q"];
    self.status.menu = menu;

    EventTypeSpec type = {kEventClassKeyboard, kEventHotKeyPressed};
    EventHandlerRef handler = NULL;
    EventHotKeyRef shortcut = NULL;
    OSStatus installed = InstallEventHandler(GetApplicationEventTarget(), StartCapture, 1, &type,
                                              (__bridge void *)self, &handler);
    self.hotKeyHandler = handler;
    if (installed == noErr) {
        EventHotKeyID identifier = {'Dwen', 1};
        installed = RegisterEventHotKey(kVK_ANSI_4, cmdKey | optionKey | shiftKey, identifier,
                                        GetApplicationEventTarget(), 0, &shortcut);
        self.captureHotKey = shortcut;
    }
    NSMenuItem *hint = [[NSMenuItem alloc]
        initWithTitle:installed == noErr ? @"全局快捷键 ⌥⇧⌘4：3:4 小红书" : @"全局快捷键不可用"
        action:NULL keyEquivalent:@""];
    [menu insertItem:hint atIndex:0];
    [menu insertItem:NSMenuItem.separatorItem atIndex:1];
}

- (void)applicationWillTerminate:(NSNotification *)note {
    if (self.captureHotKey) UnregisterEventHotKey(self.captureHotKey);
    if (self.hotKeyHandler) RemoveEventHandler(self.hotKeyHandler);
}

- (void)selectPreset:(NSMenuItem *)item {
    [self startCaptureWithPreset:item.tag];
}

- (void)startCaptureWithPreset:(NSInteger)preset {
    if (self.busy || self.overlay) return;
    NSPoint pointer = NSEvent.mouseLocation;
    NSScreen *screen = NSScreen.screens.firstObject;
    for (NSScreen *candidate in NSScreen.screens) {
        if (NSPointInRect(pointer, candidate.frame)) { screen = candidate; break; }
    }
    if (!screen) return;
    NSRect frame = screen.frame;
    CGFloat primaryTop = NSMaxY(NSScreen.screens.firstObject.frame);
    OutputSize size = sizes[preset];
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
        if (NSIsEmptyRect(selected)) return;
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
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:size.width
        pixelsHigh:size.height bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
        colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
    if (!context) { [self showError:@"无法创建输出图片。"]; return; }
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = context;
    context.imageInterpolation = NSImageInterpolationHigh;
    [source drawInRect:NSMakeRect(0, 0, size.width, size.height)];
    [NSGraphicsContext restoreGraphicsState];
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
    self.status.button.title = @"已截图";
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        self.status.button.title = @"截图";
    });
}

- (void)showError:(NSString *)message {
    NSAlert *alert = [NSAlert new];
    alert.messageText = message;
    [alert runModal];
}
@end

int main(void) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        ScreenshotApp *delegate = [ScreenshotApp new];
        app.delegate = delegate;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [app run];
    }
    return 0;
}
