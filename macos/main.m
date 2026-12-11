#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <os/log.h>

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

@interface CapturePreview : NSImageView <NSDraggingSource>
@property(copy) NSURL *file;
@property(copy) void (^scheduleDismissal)(void);
@property(copy) void (^cancelDismissal)(void);
@property(copy) void (^dismiss)(void);
@property(strong) NSTrackingArea *hoverArea;
@property BOOL dragging;
@end

@implementation CapturePreview
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.hoverArea) [self removeTrackingArea:self.hoverArea];
    self.hoverArea = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect
        owner:self userInfo:nil];
    [self addTrackingArea:self.hoverArea];
}

- (void)mouseEntered:(NSEvent *)event { self.cancelDismissal(); }
- (void)mouseExited:(NSEvent *)event {
    if (!self.dragging) self.scheduleDismissal();
}
- (void)mouseDown:(NSEvent *)event { self.cancelDismissal(); }
- (void)mouseUp:(NSEvent *)event {
    if (!self.dragging) self.scheduleDismissal();
}
- (void)mouseDragged:(NSEvent *)event {
    if (self.dragging) return;
    self.dragging = YES;
    self.cancelDismissal();
    NSDraggingItem *item = [[NSDraggingItem alloc] initWithPasteboardWriter:self.file];
    [item setDraggingFrame:self.bounds contents:self.image];
    [self beginDraggingSessionWithItems:@[item] event:event source:self];
}

- (NSDragOperation)draggingSession:(NSDraggingSession *)session
    sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
    return NSDragOperationCopy;
}

- (void)draggingSession:(NSDraggingSession *)session endedAtPoint:(NSPoint)point
    operation:(NSDragOperation)operation {
    self.dragging = NO;
    self.dismiss();
}
@end

typedef struct { NSInteger width; NSInteger height; } OutputSize;
static const OutputSize sizes[] = {{1080,1440}, {1080,1080}, {1440,1080}, {1080,1920}, {1920,1080}};

static NSString *const ShortcutPreference = @"captureShortcut";
static NSString *const SoundPreference = @"captureSound";
static NSString *const PreviewPreference = @"previewDuration";

typedef struct {
    UInt32 key;
    UInt32 modifiers;
    NSString *label;
} Shortcut;

static const Shortcut shortcuts[] = {
    {kVK_ANSI_4, controlKey, @"⌃4"},
    {kVK_ANSI_4, controlKey | shiftKey, @"⌃⇧4"},
    {kVK_ANSI_4, cmdKey | optionKey | shiftKey, @"⌥⇧⌘4"},
    {0, 0, @"关闭"},
};
static const NSInteger previewDurations[] = {0, 2, 5, 10};

@interface ScreenshotApp : NSObject <NSApplicationDelegate>
@property(strong) NSStatusItem *status;
@property(strong) NSWindow *overlay;
@property(strong) NSPanel *preview;
@property(strong) NSTimer *previewTimer;
@property BOOL busy;
@property EventHotKeyRef captureHotKey;
@property EventHandlerRef hotKeyHandler;
@property(strong) NSMenuItem *shortcutHint;
@property(strong) NSMenu *shortcutMenu;
@property(strong) NSMenu *durationMenu;
@property(strong) NSMenuItem *soundItem;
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
    os_log_info(OS_LOG_DEFAULT, "Ratio Screenshot global shortcut triggered");
    [app startCaptureWithPreset:0];
    return noErr;
}

@implementation ScreenshotApp
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    [NSUserDefaults.standardUserDefaults registerDefaults:@{
        ShortcutPreference: @0, SoundPreference: @NO, PreviewPreference: @2,
    }];
    self.status = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    self.status.button.title = @"小红书比例截图";
    NSMenu *menu = [NSMenu new];
    self.shortcutHint = [menu addItemWithTitle:@"全局快捷键" action:NULL keyEquivalent:@""];
    [menu addItem:NSMenuItem.separatorItem];
    NSArray *titles = @[@"3:4 小红书", @"1:1 方形", @"4:3 横版", @"9:16 竖版", @"16:9 横版"];
    [titles enumerateObjectsUsingBlock:^(NSString *title, NSUInteger index, BOOL *stop) {
        NSMenuItem *item = [menu addItemWithTitle:title action:@selector(selectPreset:) keyEquivalent:@""];
        item.target = self;
        item.tag = index;
    }];
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *settings = [menu addItemWithTitle:@"设置" action:NULL keyEquivalent:@""];
    settings.submenu = [self makeSettingsMenu];
    NSMenuItem *permissions = [menu addItemWithTitle:@"打开录屏设置" action:@selector(openScreenSettings:) keyEquivalent:@""];
    permissions.target = self;
    [menu addItemWithTitle:@"退出小红书比例截图" action:@selector(terminate:) keyEquivalent:@"q"];
    self.status.menu = menu;

    EventTypeSpec type = {kEventClassKeyboard, kEventHotKeyPressed};
    EventHandlerRef handler = NULL;
    OSStatus installed = InstallEventHandler(GetApplicationEventTarget(), StartCapture, 1, &type,
                                              (__bridge void *)self, &handler);
    self.hotKeyHandler = handler;
    NSInteger shortcut = [self preferredShortcut];
    if (installed == noErr) installed = [self registerShortcut:shortcut];
    [self updateSettingsMenu];
    if (installed != noErr) self.shortcutHint.title = @"全局快捷键不可用";
}

- (NSMenu *)makeSettingsMenu {
    NSMenu *menu = [NSMenu new];
    NSMenuItem *shortcutItem = [menu addItemWithTitle:@"全局快捷键" action:NULL keyEquivalent:@""];
    self.shortcutMenu = [NSMenu new];
    shortcutItem.submenu = self.shortcutMenu;
    for (NSInteger index = 0; index < sizeof(shortcuts) / sizeof(shortcuts[0]); index++) {
        NSMenuItem *item = [self.shortcutMenu addItemWithTitle:shortcuts[index].label
            action:@selector(changeShortcut:) keyEquivalent:@""];
        item.target = self;
        item.tag = index;
    }
    self.soundItem = [menu addItemWithTitle:@"截图声音" action:@selector(toggleSound:) keyEquivalent:@""];
    self.soundItem.target = self;
    NSMenuItem *durationItem = [menu addItemWithTitle:@"预览停留时间" action:NULL keyEquivalent:@""];
    self.durationMenu = [NSMenu new];
    durationItem.submenu = self.durationMenu;
    for (NSInteger index = 0; index < sizeof(previewDurations) / sizeof(previewDurations[0]); index++) {
        NSInteger duration = previewDurations[index];
        NSString *title = duration ? [NSString stringWithFormat:@"%ld 秒", (long)duration] : @"不显示";
        NSMenuItem *item = [self.durationMenu addItemWithTitle:title
            action:@selector(changeDuration:) keyEquivalent:@""];
        item.target = self;
        item.tag = duration;
    }
    return menu;
}

- (NSInteger)preferredShortcut {
    NSInteger shortcut = [NSUserDefaults.standardUserDefaults integerForKey:ShortcutPreference];
    return shortcut >= 0 && shortcut < sizeof(shortcuts) / sizeof(shortcuts[0]) ? shortcut : 0;
}

- (OSStatus)registerShortcut:(NSInteger)index {
    Shortcut shortcut = shortcuts[index];
    if (!shortcut.modifiers) return noErr;
    if (!self.hotKeyHandler) return eventInternalErr;
    EventHotKeyID identifier = {'Dwen', 1};
    EventHotKeyRef ref = NULL;
    OSStatus result = RegisterEventHotKey(shortcut.key, shortcut.modifiers, identifier,
                                          GetApplicationEventTarget(), 0, &ref);
    if (result == noErr) {
        if (self.captureHotKey) UnregisterEventHotKey(self.captureHotKey);
        self.captureHotKey = ref;
    }
    os_log_info(OS_LOG_DEFAULT, "Ratio Screenshot hotkey registration status: %d", (int)result);
    return result;
}

- (void)updateSettingsMenu {
    NSUserDefaults *settings = NSUserDefaults.standardUserDefaults;
    NSInteger shortcut = [self preferredShortcut];
    for (NSMenuItem *item in self.shortcutMenu.itemArray) {
        item.state = item.tag == shortcut ? NSControlStateValueOn : NSControlStateValueOff;
    }
    for (NSMenuItem *item in self.durationMenu.itemArray) {
        item.state = item.tag == [settings integerForKey:PreviewPreference] ? NSControlStateValueOn : NSControlStateValueOff;
    }
    self.soundItem.state = [settings boolForKey:SoundPreference] ? NSControlStateValueOn : NSControlStateValueOff;
    self.shortcutHint.title = !shortcuts[shortcut].modifiers ? @"全局快捷键已关闭" :
        self.captureHotKey ? [NSString stringWithFormat:@"全局快捷键 %@：3:4 小红书", shortcuts[shortcut].label]
                           : @"全局快捷键不可用";
}

- (void)changeShortcut:(NSMenuItem *)item {
    if (item.tag == [self preferredShortcut] && self.captureHotKey) return;
    if ([self registerShortcut:item.tag] != noErr) {
        [self showError:@"该快捷键无法注册，可能已被其他应用使用。"];
        return;
    }
    if (!shortcuts[item.tag].modifiers && self.captureHotKey) {
        UnregisterEventHotKey(self.captureHotKey);
        self.captureHotKey = NULL;
    }
    [NSUserDefaults.standardUserDefaults setInteger:item.tag forKey:ShortcutPreference];
    [self updateSettingsMenu];
}

- (void)toggleSound:(NSMenuItem *)item {
    NSUserDefaults *settings = NSUserDefaults.standardUserDefaults;
    [settings setBool:![settings boolForKey:SoundPreference] forKey:SoundPreference];
    [self updateSettingsMenu];
}

- (void)changeDuration:(NSMenuItem *)item {
    [NSUserDefaults.standardUserDefaults setInteger:item.tag forKey:PreviewPreference];
    if (!item.tag) [self dismissPreview];
    else if (self.previewTimer) [self schedulePreviewDismissal];
    [self updateSettingsMenu];
}

- (void)openScreenSettings:(NSMenuItem *)item {
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:
        @"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"]];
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
    if (!CGPreflightScreenCaptureAccess() && !CGRequestScreenCaptureAccess()) return;
    [self dismissPreview];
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
    [view showSelectionControls];
    os_log_info(OS_LOG_DEFAULT, "Ratio Screenshot selection ready: %ld:%ld", (long)size.width, (long)size.height);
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
    NSURL *file = [desktop URLByAppendingPathComponent:name];
    if (!file || ![data writeToURL:file options:NSDataWritingAtomic error:&error]) {
        [self showError:error.localizedDescription];
        return;
    }
    [NSPasteboard.generalPasteboard clearContents];
    [NSPasteboard.generalPasteboard setData:data forType:NSPasteboardTypePNG];

    if ([NSUserDefaults.standardUserDefaults boolForKey:SoundPreference]) {
        NSString *sound = @"/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Grab.aif";
        if (![NSFileManager.defaultManager fileExistsAtPath:sound]) sound = @"/System/Library/Sounds/Pop.aiff";
        NSTask *player = [NSTask new];
        player.executableURL = [NSURL fileURLWithPath:@"/usr/bin/afplay"];
        player.arguments = @[sound];
        [player launchAndReturnError:NULL];
    }
    [self showPreviewForFile:file];
    self.status.button.title = @"已截图";
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        self.status.button.title = @"小红书比例截图";
    });
}

- (void)cancelPreviewTimer {
    [self.previewTimer invalidate];
    self.previewTimer = nil;
}

- (void)dismissPreview {
    [self cancelPreviewTimer];
    [self.preview orderOut:nil];
    self.preview = nil;
}

- (void)schedulePreviewDismissal {
    [self cancelPreviewTimer];
    __weak ScreenshotApp *app = self;
    self.previewTimer = [NSTimer scheduledTimerWithTimeInterval:[NSUserDefaults.standardUserDefaults doubleForKey:PreviewPreference] repeats:NO block:^(NSTimer *timer) {
        [app dismissPreview];
    }];
}

- (void)showPreviewForFile:(NSURL *)file {
    [self dismissPreview];
    if ([NSUserDefaults.standardUserDefaults integerForKey:PreviewPreference] == 0) return;
    NSImage *image = [[NSImage alloc] initWithContentsOfURL:file];
    if (!image || image.size.width <= 0 || image.size.height <= 0) return;

    NSScreen *screen = NSScreen.mainScreen;
    for (NSScreen *candidate in NSScreen.screens) {
        if (NSPointInRect(NSEvent.mouseLocation, candidate.frame)) { screen = candidate; break; }
    }
    if (!screen) return;
    CGFloat scale = 156 / MAX(image.size.width, image.size.height);
    NSSize size = NSMakeSize(ceil(image.size.width * scale), ceil(image.size.height * scale));
    NSRect visible = screen.visibleFrame;
    NSRect frame = NSMakeRect(NSMaxX(visible) - size.width - 16, NSMinY(visible) + 16,
                             size.width, size.height);
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:frame
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    panel.releasedWhenClosed = NO;
    panel.level = NSFloatingWindowLevel;
    panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                               NSWindowCollectionBehaviorFullScreenAuxiliary;
    panel.hidesOnDeactivate = NO;
    panel.opaque = NO;
    panel.backgroundColor = NSColor.clearColor;
    panel.hasShadow = YES;

    CapturePreview *preview = [[CapturePreview alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)];
    preview.image = image;
    preview.imageScaling = NSImageScaleProportionallyUpOrDown;
    preview.file = file;
    preview.toolTip = @"拖动截图可发送或上传";
    preview.wantsLayer = YES;
    preview.layer.cornerRadius = 8;
    preview.layer.masksToBounds = YES;
    __weak ScreenshotApp *app = self;
    preview.scheduleDismissal = ^{ [app schedulePreviewDismissal]; };
    preview.cancelDismissal = ^{ [app cancelPreviewTimer]; };
    preview.dismiss = ^{ [app dismissPreview]; };

    panel.contentView = preview;
    self.preview = panel;
    [panel orderFrontRegardless];
    if (!NSPointInRect(NSEvent.mouseLocation, frame)) [self schedulePreviewDismissal];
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
