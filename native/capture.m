#import <AppKit/AppKit.h>
#import "WindowFit.h"
#import "ScrollCapture.h"

@interface OverlayWindow : NSWindow
@end
@implementation OverlayWindow
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@interface RatioToolbarButton : NSButton
@end

@implementation RatioToolbarButton
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
@end

@interface RatioMoveButton : RatioToolbarButton
@property(copy) void (^moveSelection)(CGFloat, CGFloat);
@property(copy) void (^endMove)(void);
@end

@implementation RatioMoveButton
- (void)mouseDown:(NSEvent *)event {
    if (!self.enabled) return;
    NSWindow *window = self.window;
    NSPoint initial = [window convertPointToScreen:event.locationInWindow];
    NSPoint last = initial;
    BOOL moved = NO;
    [self highlight:YES];
    while (YES) {
        NSEvent *next = [window nextEventMatchingMask:NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp
            untilDate:NSDate.distantFuture inMode:NSEventTrackingRunLoopMode dequeue:YES];
        if (!next) break;
        NSPoint point = [window convertPointToScreen:next.locationInWindow];
        if (!moved && hypot(point.x - initial.x, point.y - initial.y) >= 3) {
            moved = YES;
            [NSCursor.closedHandCursor push];
        }
        if (moved) {
            if (self.moveSelection) self.moveSelection(point.x - last.x, point.y - last.y);
            last = point;
        }
        if (next.type == NSEventTypeLeftMouseUp) {
            [self highlight:NO];
            if (!moved && NSPointInRect([self convertPoint:next.locationInWindow fromView:nil], self.bounds)) {
                [self sendAction:self.action to:self.target];
            }
            break;
        }
    }
    [self highlight:NO];
    if (moved) {
        [NSCursor pop];
        if (self.endMove) self.endMove();
    }
}
@end

@interface Selection : NSView
@property CGFloat ratio;
@property NSPoint start;
@property NSPoint lastDragPoint;
@property NSRect selected;
@property NSRect selectionAtMouseDown;
@property BOOL movingSelection;
@property BOOL scrollingPage;
@property BOOL scrollingWithSpace;
@property BOOL adjustingWindow;
@property(strong) NSButton *cancelButton;
@property BOOL longScreenshot;
@property BOOL pickingWindow;
@property OutputSize windowFitSize;
@property BOOL customWindowFit;
@property CGWindowID placedWindow;
@property(strong) NSButton *fitButton;
@property(strong) RatioScrollCapture *longCapture;
@property(strong) NSPanel *longPreviewPanel;
@property(strong) NSImageView *longPreviewImage;
@property NSInteger longPreviewHeight;
@property NSRect recordingSelection;
@property(strong) NSTextField *longPreviewTitle;
@property(copy) void (^longFinish)(NSData *, NSString *);
@property(strong) NSPanel *selectionControls;
@property(strong) NSPanel *selectionGrip;
@property(strong) NSButton *scrollButton;
@property(strong) NSButton *captureButton;
@property(copy) void (^finish)(NSRect, NSData *);
- (void)showSelectionControls;
@end

@implementation Selection
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)resetCursorRects {
    [self addCursorRect:self.bounds cursor:NSCursor.crosshairCursor];
    if (!self.pickingWindow && !NSIsEmptyRect(self.selected)) [self addCursorRect:self.selected cursor:NSCursor.openHandCursor];
}
- (void)drawRect:(NSRect)dirty {
    [NSColor.clearColor setFill];
    NSRectFillUsingOperation(dirty, NSCompositingOperationCopy);
    NSBezierPath *shade = [NSBezierPath bezierPathWithRect:self.bounds];
    [shade appendBezierPathWithRect:self.selected];
    shade.windingRule = NSWindingRuleEvenOdd;
    [[NSColor colorWithWhite:0 alpha:self.adjustingWindow ? 0.12 : 0.48] setFill];
    [shade fill];
    // Borderless windows pass pointer events through fully transparent pixels.
    [[NSColor colorWithWhite:0 alpha:(self.scrollingPage || self.placedWindow) ? 0.02 : 0.12] setFill];
    NSRectFillUsingOperation(self.selected, NSCompositingOperationSourceOver);
    [(self.adjustingWindow ? [NSColor colorWithSRGBRed:1 green:0.67 blue:0.60 alpha:1] : NSColor.whiteColor) setStroke];
    [NSBezierPath strokeRect:self.selected];

}
- (void)updateSelection:(NSRect)selection {
    NSRect previous = self.selected;
    if (NSEqualRects(previous, selection)) return;
    self.selected = selection;
    if (self.placedWindow) {
        self.placedWindow = kCGNullWindowID;
        self.fitButton.title = @"窗口贴合";
    }
    NSRect changed = NSUnionRect(previous, selection);
    [self setNeedsDisplayInRect:NSInsetRect(changed, -2, -2)];

}

- (BOOL)hasSelection {
    return NSWidth(self.selected) >= 12 && NSHeight(self.selected) >= 12;
}

- (RatioMoveButton *)moveButtonWithTitle:(NSString *)title action:(SEL)action {
    RatioMoveButton *move = [RatioMoveButton buttonWithTitle:title target:self action:action];
    __weak Selection *view = self;
    move.moveSelection = ^(CGFloat dx, CGFloat dy) { [view moveSelectionByX:dx y:dy]; };
    move.endMove = ^{
        [view placeControlsBySelection];
        [view setPageScrollingEnabled:NO];
        [view.window invalidateCursorRectsForView:view];
    };
    return move;
}

- (void)showSelectionControls {
    NSRect visible = self.window.screen.visibleFrame;
    CGFloat width = self.longScreenshot ? 332 : 462;
    NSRect frame = NSMakeRect(NSMidX(visible) - width / 2, NSMaxY(visible) - 58, width, 42);
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:frame
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    panel.releasedWhenClosed = NO;
    panel.level = self.window.level + 1;
    panel.hidesOnDeactivate = NO;
    panel.collectionBehavior = self.window.collectionBehavior;
    panel.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    panel.backgroundColor = [NSColor colorWithWhite:0.14 alpha:1];

    if (self.longScreenshot) {
        self.scrollButton = [RatioToolbarButton buttonWithTitle:@"移动选区" target:self action:@selector(togglePageScrolling:)];
    } else {
        self.scrollButton = [RatioToolbarButton buttonWithTitle:@"固定框调窗口" target:self action:@selector(togglePageScrolling:)];
        self.scrollButton.toolTip = @"固定选区，直接操作下方窗口。";
    }
    self.scrollButton.frame = NSMakeRect(8, 7, 112, 28);
    self.scrollButton.enabled = NO;
    self.captureButton = [RatioToolbarButton buttonWithTitle:self.longScreenshot ? @"开始长截图" : @"截图 (Enter)"
        target:self action:@selector(confirmSelection:)];
    self.captureButton.frame = NSMakeRect(122, 7, 109, 28);
    self.captureButton.enabled = NO;
    NSButton *cancel = [RatioToolbarButton buttonWithTitle:@"取消 (Esc)" target:self action:@selector(cancelSelection:)];
    cancel.frame = NSMakeRect(width - 99, 7, 91, 28);
    self.cancelButton = cancel;
    if (!self.longScreenshot) {
        self.fitButton = [RatioToolbarButton buttonWithTitle:@"窗口贴合" target:self action:@selector(toggleWindowPicker:)];
        self.fitButton.frame = NSMakeRect(233, 7, 127, 28);
        self.fitButton.enabled = NO;
        self.fitButton.toolTip = @"点击可缩放的应用窗口，将真实窗口移动并缩放到选区。";
        [panel.contentView addSubview:self.fitButton];
        self.captureButton.bezelColor = [NSColor colorWithSRGBRed:0.92 green:0.39 blue:0.36 alpha:1];
    }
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
    if (!self.longScreenshot) [self placeGripOnSelection:selected visible:bounds];
}

- (void)placeGripOnSelection:(NSRect)selection visible:(NSRect)visible {
    CGFloat width = 64, height = 22;
    CGFloat x = MAX(NSMinX(visible), MIN(NSMidX(selection) - width / 2, NSMaxX(visible) - width));
    CGFloat y = MAX(NSMinY(visible), MIN(NSMaxY(selection) - height, NSMaxY(visible) - height));
    NSRect frame = NSMakeRect(x, y, width, height);
    if (NSIntersectsRect(frame, self.selectionControls.frame)) {
        frame.origin.y = MAX(NSMinY(visible), NSMinY(self.selectionControls.frame) - height - 4);
    }

    if (!self.selectionGrip) {
        NSPanel *grip = [[NSPanel alloc] initWithContentRect:frame
            styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
            backing:NSBackingStoreBuffered defer:NO];
        grip.releasedWhenClosed = NO;
        grip.level = self.window.level + 1;
        grip.collectionBehavior = self.window.collectionBehavior;
        grip.hidesOnDeactivate = NO;
        grip.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        grip.backgroundColor = [NSColor colorWithWhite:0.14 alpha:1];

        RatioMoveButton *handle = [self moveButtonWithTitle:@"⠿" action:NULL];
        handle.bordered = NO;
        handle.font = [NSFont systemFontOfSize:17 weight:NSFontWeightSemibold];
        handle.frame = NSMakeRect(0, 0, width, height);
        handle.toolTip = @"按住拖动 3:4 或其他固定比例的选区";
        [handle setAccessibilityLabel:@"拖动选区"];
        grip.contentView = handle;
        self.selectionGrip = grip;
        [grip orderFrontRegardless];
    } else {
        [self.selectionGrip setFrameOrigin:frame.origin];
    }
}

- (void)setPageScrollingEnabled:(BOOL)enabled {
    self.scrollingPage = enabled;
    self.window.ignoresMouseEvents = enabled;
    [self setNeedsDisplayInRect:self.selected];
    if (self.longScreenshot) {
        self.scrollButton.title = @"移动选区";
        return;
    }
    self.scrollButton.title = self.adjustingWindow ? @"恢复拖框" : @"固定框调窗口";
    self.scrollButton.toolTip = self.adjustingWindow
        ? @"框已固定。可拖动窗口、拉边缘或滚动页面。调好后点「截图」。"
        : @"固定选区后可直接操作下方窗口。按住空格也可临时滚动页面。";
    self.captureButton.title = self.adjustingWindow ? @"截图" : @"截图 (Enter)";
    self.cancelButton.title = self.adjustingWindow ? @"取消" : @"取消 (Esc)";
    if (self.adjustingWindow) [self.selectionGrip orderOut:nil];
    else if (self.hasSelection && self.selectionGrip) [self.selectionGrip orderFrontRegardless];
}

- (void)focusSelectionWindow {
    [NSApp activateIgnoringOtherApps:YES];
    [self.window makeKeyAndOrderFront:nil];
    [self.window makeFirstResponder:self];
}

- (void)togglePageScrolling:(id)sender {
    if (!self.hasSelection) return;
    if (self.longScreenshot) {
        if (!self.longCapture) {
            [self focusSelectionWindow];
        } else if (self.scrollingPage) {
            [self.longCapture pause];
            [self setPageScrollingEnabled:NO];
            self.scrollButton.title = @"继续拼接";
            self.scrollButton.toolTip = @"拖动选区后点此继续长截图。";
            self.longPreviewTitle.stringValue = @"已暂停，可拖动选区";
            [self focusSelectionWindow];
        } else {
            [self resumeLongScreenshot];
        }
        return;
    }
    self.scrollingWithSpace = NO;
    self.adjustingWindow = !self.adjustingWindow;
    if (self.adjustingWindow && self.placedWindow) {
        self.placedWindow = kCGNullWindowID;
        self.fitButton.title = @"窗口贴合";
    }
    [self setPageScrollingEnabled:self.adjustingWindow];
    self.needsDisplay = YES;
    if (!self.adjustingWindow) [self focusSelectionWindow];
}

- (void)completeSelection:(NSRect)selection {
    [self.longCapture cancel];
    self.longCapture = nil;
    [self dismissLongPreview];
    [self.selectionGrip orderOut:nil];
    self.selectionGrip = nil;
    [self.selectionControls orderOut:nil];
    self.selectionControls = nil;
    void (^finish)(NSRect, NSData *) = self.finish;
    self.finish = nil;
    if (finish) finish(selection, nil);
}

- (void)toggleWindowPicker:(id)sender {
    if (!self.hasSelection || self.longScreenshot) return;
    if (!self.pickingWindow && !AXIsProcessTrusted()) {
        self.fitButton.title = @"需辅助功能权限";
        self.fitButton.toolTip = @"在「系统设置 → 隐私与安全性 → 辅助功能」授权后，再点窗口贴合。";
        AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)@{(__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES});
        return;
    }
    self.pickingWindow = !self.pickingWindow;
    if (self.pickingWindow) {
        self.scrollingWithSpace = NO;
        self.adjustingWindow = NO;
        [self setPageScrollingEnabled:NO];
        self.needsDisplay = YES;
        [self focusSelectionWindow];
    }
    self.fitButton.title = self.pickingWindow ? @"点击窗口…" : (self.placedWindow ? @"重新贴合" : @"窗口贴合");
    self.scrollButton.enabled = !self.pickingWindow;
    self.captureButton.enabled = !self.pickingWindow;
    [self.window invalidateCursorRectsForView:self];
}

- (void)confirmSelection:(id)sender {
    if (!self.hasSelection || self.pickingWindow) return;
    if (!self.longScreenshot) {
        if (self.placedWindow) {
            OutputSize canvas = RatioWindowCanvas(self.windowFitSize, self.customWindowFit,
                self.selected, self.window.backingScaleFactor);
            NSData *png = RatioCaptureFittedWindow(self.placedWindow, canvas);
            if (!png) {
                self.fitButton.title = @"重新贴合";
                return;
            }
            void (^finish)(NSRect, NSData *) = self.finish;
            self.finish = nil;
            [self completeSelection:self.selected];
            if (finish) finish(self.selected, png);
        } else {
            [self completeSelection:self.selected];
        }
        return;
    }
    if (@available(macOS 14.0, *)) {
        if (self.longCapture) {
            self.captureButton.enabled = NO;
            self.scrollButton.enabled = NO;
            [self.longCapture save];
        } else {
            [self beginLongScreenshot];
        }
    } else {
        void (^finish)(NSData *, NSString *) = self.longFinish;
        self.longFinish = nil;
        [self.selectionControls orderOut:nil];
        if (finish) finish(nil, @"长截图需要 macOS 14 或更新版本。");
    }
}

- (NSRect)longPreviewFrameBeside:(NSRect)selection {
    NSRect visible = self.window.screen.visibleFrame;
    CGFloat width = 132, height = 262, margin = 8;
    CGFloat x = NSMinX(selection) - width - margin;
    if (x < NSMinX(visible) + margin) x = NSMaxX(selection) + margin;
    x = MAX(NSMinX(visible) + margin, MIN(x, NSMaxX(visible) - width - margin));
    CGFloat y = MAX(NSMinY(visible) + margin, MIN(NSMaxY(selection) - height, NSMaxY(visible) - height - margin));
    return NSMakeRect(x, y, width, height);
}


- (void)showLongPreviewBeside:(NSRect)selection {
    NSRect frame = [self longPreviewFrameBeside:selection];
    CGFloat width = NSWidth(frame), height = NSHeight(frame);
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:frame
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    panel.releasedWhenClosed = NO;
    panel.level = self.window.level + 1;
    panel.hidesOnDeactivate = NO;
    panel.ignoresMouseEvents = YES;
    panel.collectionBehavior = self.window.collectionBehavior;
    panel.backgroundColor = [NSColor colorWithWhite:0.14 alpha:1];

    NSTextField *title = [NSTextField labelWithString:@"长图预览"];
    self.longPreviewTitle = title;
    title.frame = NSMakeRect(8, height - 23, width - 16, 16);
    title.textColor = NSColor.whiteColor;
    title.font = [NSFont systemFontOfSize:11 weight:NSFontWeightMedium];
    title.alignment = NSTextAlignmentCenter;
    [panel.contentView addSubview:title];
    self.longPreviewImage = [[NSImageView alloc] initWithFrame:NSMakeRect(8, 6, 116, 232)];
    self.longPreviewImage.imageAlignment = NSImageAlignTop;
    self.longPreviewImage.imageScaling = NSImageScaleProportionallyDown;
    [panel.contentView addSubview:self.longPreviewImage];
    self.longPreviewPanel = panel;
    [panel orderFrontRegardless];
}

- (void)refreshLongPreview {
    RatioScrollStitch *stitch = self.longCapture.stitch;
    NSInteger height = stitch.maxBottom - stitch.minTop;
    if (height <= 0 || height == self.longPreviewHeight) return;
    self.longPreviewImage.image = stitch.preview;
    self.longPreviewHeight = height;
}

- (void)dismissLongPreview {
    [self.longPreviewPanel orderOut:nil];
    self.longPreviewPanel = nil;
    self.longPreviewImage = nil;
    self.longPreviewTitle = nil;
    self.longPreviewHeight = 0;
}

- (NSRect)selectionOnScreen {
    return [self.window convertRectToScreen:[self convertRect:self.selected toView:nil]];
}

- (NSRect)captureRegionForSelection:(NSRect)selection {
    NSRect frame = self.window.screen.frame;
    return NSIntegralRect(NSMakeRect(NSMinX(selection) - NSMinX(frame),
        NSMaxY(frame) - NSMaxY(selection), NSWidth(selection), NSHeight(selection)));
}

- (void)resumeLongScreenshot API_AVAILABLE(macos(14.0)) {
    NSRect region = [self captureRegionForSelection:[self selectionOnScreen]];
    NSRect oldRegion = self.longCapture.configuration.sourceRect;
    BOOL changedColumn = NSMinX(region) != NSMinX(oldRegion) ||
        NSWidth(region) != NSWidth(oldRegion) || NSHeight(region) != NSHeight(oldRegion);
    if (changedColumn) {
        RatioScrollStitch *stitch = self.longCapture.stitch;
        if (stitch.maxBottom - stitch.minTop > stitch.height) {
            NSAlert *alert = [NSAlert new];
            alert.messageText = @"新选区与已有长图的宽度或横向位置不同";
            alert.informativeText = @"可以返回原选区继续拼接，或先保存已有长图，再从新位置开始。";
            [alert addButtonWithTitle:@"返回原选区"];
            [alert addButtonWithTitle:@"继续调整"];
            if ([alert runModal] != NSAlertFirstButtonReturn) return;
            [self updateSelection:self.recordingSelection];
            [self placeControlsBySelection];
            region = oldRegion;
        } else {
            [self.longCapture cancel];
            self.longCapture = nil;
            [self dismissLongPreview];
            [self beginLongScreenshot];
            return;
        }
    }
    self.recordingSelection = self.selected;
    [self.longPreviewPanel setFrame:[self longPreviewFrameBeside:[self selectionOnScreen]] display:YES];
    [self setPageScrollingEnabled:YES];
    self.longPreviewTitle.stringValue = @"继续滚动";
    [self.longCapture resumeWithRegion:region];
}

- (void)beginLongScreenshot API_AVAILABLE(macos(14.0)) {
    NSScreen *screen = self.window.screen;
    NSRect selected = [self selectionOnScreen];
    NSRect region = [self captureRegionForSelection:selected];
    self.recordingSelection = self.selected;
    self.captureButton.enabled = NO;
    self.captureButton.title = @"准备中…";
    self.scrollButton.enabled = NO;
    RatioScrollCapture *capture = [RatioScrollCapture new];
    self.longCapture = capture;
    [self showLongPreviewBeside:selected];
    __weak Selection *weakView = self;
    capture.status = ^(NSString *text, BOOL began) {
        Selection *view = weakView;
        if (!view) return;
        if (began) {
            [view setPageScrollingEnabled:YES];
            view.captureButton.title = @"保存长图";
            view.captureButton.enabled = YES;
            view.scrollButton.enabled = YES;
        }
        view.longPreviewTitle.stringValue = text;
        [view refreshLongPreview];
    };
    capture.finish = ^(NSData *png, NSString *error) {
        Selection *view = weakView;
        if (!view) return;
        [view.selectionControls orderOut:nil];
        view.selectionControls = nil;
        [view dismissLongPreview];
        view.longCapture = nil;
        void (^finish)(NSData *, NSString *) = view.longFinish;
        view.longFinish = nil;
        if (finish) finish(png, error);
    };
    NSSet *overlays = [NSSet setWithArray:@[
        @(self.window.windowNumber), @(self.selectionControls.windowNumber), @(self.longPreviewPanel.windowNumber)
    ]];
    [capture startOnScreen:screen region:region excludingWindows:overlays];
}

- (void)cancelSelection:(id)sender {
    [self completeSelection:NSZeroRect];
}

- (void)moveSelectionByX:(CGFloat)dx y:(CGFloat)dy {
    NSRect moved = NSOffsetRect(self.selected, dx, dy);
    moved.origin.x = MAX(NSMinX(self.bounds), MIN(moved.origin.x, NSMaxX(self.bounds) - NSWidth(moved)));
    moved.origin.y = MAX(NSMinY(self.bounds), MIN(moved.origin.y, NSMaxY(self.bounds) - NSHeight(moved)));
    [self updateSelection:moved];
}

- (void)mouseDown:(NSEvent *)event {
    if (self.pickingWindow) return;
    self.start = [self convertPoint:event.locationInWindow fromView:nil];
    self.lastDragPoint = self.start;
    self.selectionAtMouseDown = self.selected;
    self.movingSelection = NSPointInRect(self.start, self.selected);
    [self.window makeFirstResponder:self];
}
- (void)mouseDragged:(NSEvent *)event {
    if (self.pickingWindow) return;
    NSPoint start = self.start;
    NSPoint end = [self convertPoint:event.locationInWindow fromView:nil];
    if (self.movingSelection) {
        NSPoint last = self.lastDragPoint;
        self.lastDragPoint = end;
        [self moveSelectionByX:end.x - last.x y:end.y - last.y];
        return;
    }
    if (self.longCapture) return;
    BOOL right = end.x >= start.x, up = end.y >= start.y;
    CGFloat maxWidth = right ? NSMaxX(self.bounds) - start.x : start.x;
    CGFloat maxHeight = up ? NSMaxY(self.bounds) - start.y : start.y;
    CGFloat width = MIN(fabs(end.x - start.x), maxWidth);
    CGFloat height = MIN(fabs(end.y - start.y), maxHeight);
    if (!self.longScreenshot) {
        CGFloat requestedWidth = MAX(width, height * self.ratio);
        width = MIN(requestedWidth, MIN(maxWidth, maxHeight * self.ratio));
        height = width / self.ratio;
    }
    [self updateSelection:NSMakeRect(right ? start.x : start.x - width,
                                    up ? start.y : start.y - height, width, height)];
}
- (void)mouseUp:(NSEvent *)event {
    if (self.pickingWindow) {
        NSPoint point = [self.window convertPointToScreen:event.locationInWindow];
        CGFloat top = NSMaxY(NSScreen.screens.firstObject.frame);
        RatioTargetWindow window = RatioWindowAtPoint(CGPointMake(point.x, top - point.y));
        if (window.identifier == kCGNullWindowID) {
            self.fitButton.title = @"再点窗口";
            return;
        }
        NSRect target = [self selectionOnScreen];
        CGRect bounds = CGRectMake(round(NSMinX(target)), round(top - NSMaxY(target)),
                                   round(NSWidth(target)), round(NSHeight(target)));
        NSString *failure = RatioPlaceWindow(window, bounds);
        [self toggleWindowPicker:nil];
        if (failure) {
            self.fitButton.title = failure;
            self.fitButton.toolTip = @"可先画大一点，或选择支持调整大小且已退出全屏的窗口。";
            return;
        }
        self.placedWindow = window.identifier;
        self.fitButton.title = @"已贴合";
        self.fitButton.toolTip = @"窗口已移动并缩放到选区，按 Enter 保存。";
        [self setNeedsDisplayInRect:self.selected];
        return;
    }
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
    self.fitButton.enabled = self.hasSelection;
    [self placeControlsBySelection];
    if (self.longPreviewPanel) {
        [self.longPreviewPanel setFrame:[self longPreviewFrameBeside:[self selectionOnScreen]] display:YES];
    }
    if (self.hasSelection && !self.longScreenshot) [self setPageScrollingEnabled:NO];
}
- (void)keyDown:(NSEvent *)event {
    if (self.pickingWindow) {
        if (event.keyCode == 53) [self toggleWindowPicker:nil];
        return;
    }
    if (event.keyCode == 53) [self cancelSelection:nil];
    else if (event.keyCode == 36 || event.keyCode == 76) [self confirmSelection:nil];
    else if (event.keyCode == 49 && !self.longScreenshot && self.hasSelection &&
             !self.movingSelection && !self.scrollingPage && !event.isARepeat) {
        self.scrollingWithSpace = YES;
        [self setPageScrollingEnabled:YES];
    }
}

- (void)keyUp:(NSEvent *)event {
    if (event.keyCode == 49 && self.scrollingWithSpace) {
        self.scrollingWithSpace = NO;
        [self setPageScrollingEnabled:NO];
    }
}

@end

#import "OutputSize.h"
#import "RecentCapture.h"

@interface ScreenshotApp : NSObject <NSApplicationDelegate>
@property OutputSize outputSize;
@property BOOL customRatio;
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
    OutputSize size = self.outputSize;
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
    view.longScreenshot = size.height == 0;
    if (!view.longScreenshot) view.ratio = (CGFloat)size.width / size.height;
    __weak ScreenshotApp *weakSelf = self;
    view.windowFitSize = size;
    view.customWindowFit = self.customRatio;
    view.finish = ^(NSRect selected, NSData *fittedPNG) {
        ScreenshotApp *app = weakSelf;
        [app.overlay orderOut:nil];
        app.overlay = nil;
        if (NSIsEmptyRect(selected)) { exit(3); }
        if (fittedPNG) {
            [app savePNG:fittedPNG];
            return;
        }
        NSRect region = NSIntegralRect(NSMakeRect(NSMinX(frame) + NSMinX(selected),
            primaryTop - NSMinY(frame) - NSMaxY(selected), NSWidth(selected), NSHeight(selected)));
        app.busy = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            [app captureRegion:region outputSize:size];
            app.busy = NO;
        });
    };
    window.contentView = view;
    view.longFinish = ^(NSData *png, NSString *error) {
        ScreenshotApp *app = weakSelf;
        [app.overlay orderOut:nil];
        app.overlay = nil;
        if (png) [app savePNG:png];
        else [app showError:error ?: @"无法保存长截图。"];
    };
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
    [self savePNG:data];
}

- (void)savePNG:(NSData *)data {
    NSError *error = nil;
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.dateFormat = @"yyyy-MM-dd HH.mm.ss.SSS";
    NSString *name = [NSString stringWithFormat:@"截图 %@.png", [formatter stringFromDate:NSDate.date]];
    NSURL *desktop = [NSFileManager.defaultManager URLForDirectory:NSDesktopDirectory inDomain:NSUserDomainMask
                                                  appropriateForURL:nil create:NO error:&error];
    if (!desktop || ![data writeToURL:[desktop URLByAppendingPathComponent:name] options:NSDataWritingAtomic error:&error]) {
        [self showError:error.localizedDescription];
        return;
    }
    RatioRememberRecentScreenshot(data);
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
    OutputSize size;
    if (argc == 2 && strlen(argv[1]) == 1 && argv[1][0] >= '0' && argv[1][0] < '0' + RatioCustomPreset) {
        size = sizes[argv[1][0] - '0'];
    } else if (argc != 3 || strcmp(argv[1], "custom") != 0 ||
               !RatioParseCustom([NSString stringWithUTF8String:argv[2]], &size)) {
        fprintf(stderr, "截图比例无效。\n");
        return 2;
    }
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        ScreenshotApp *delegate = [ScreenshotApp new];
        delegate.outputSize = size;
        delegate.customRatio = argc == 3;
        app.delegate = delegate;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [app run];
    }
    return 0;
}
