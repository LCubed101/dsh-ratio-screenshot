#import <AppKit/AppKit.h>
#import "../native/OutputSize.h"
#import "../native/ScrollCapture.h"
#import <Carbon/Carbon.h>
#import <os/log.h>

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

@interface RatioPresetButton : NSPopUpButton
@end

@implementation RatioPresetButton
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
@property BOOL freeRatio;
@property NSInteger resizeCorner;
@property OutputSize selectedOutputSize;
@property(strong) NSPopUpButton *ratioButton;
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
@property(copy) void (^finish)(NSRect, OutputSize);
- (void)showSelectionControls;
@end

@implementation Selection
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (NSPoint)pointForCorner:(NSInteger)corner inRect:(NSRect)rect {
    return NSMakePoint((corner & 1) ? NSMaxX(rect) : NSMinX(rect),
                       (corner & 2) ? NSMaxY(rect) : NSMinY(rect));
}

- (NSInteger)resizeCornerAtPoint:(NSPoint)point {
    if (!self.freeRatio || !self.hasSelection) return -1;
    NSInteger nearest = -1;
    CGFloat distance = 9;
    for (NSInteger corner = 0; corner < 4; corner++) {
        NSPoint center = [self pointForCorner:corner inRect:self.selected];
        CGFloat candidate = hypot(point.x - center.x, point.y - center.y);
        if (candidate < distance) {
            distance = candidate;
            nearest = corner;
        }
    }
    return nearest;
}

- (void)resizeSelectionToPoint:(NSPoint)point {
    NSRect original = self.selectionAtMouseDown;
    NSInteger corner = self.resizeCorner;
    NSPoint start = [self pointForCorner:corner inRect:original];
    NSPoint anchor = [self pointForCorner:(corner ^ 3) inRect:original];
    CGFloat x = start.x + point.x - self.start.x;
    CGFloat y = start.y + point.y - self.start.y;
    const CGFloat minimum = 12;
    x = (corner & 1) ? MAX(anchor.x + minimum, MIN(NSMaxX(self.bounds), x))
                     : MIN(anchor.x - minimum, MAX(NSMinX(self.bounds), x));
    y = (corner & 2) ? MAX(anchor.y + minimum, MIN(NSMaxY(self.bounds), y))
                     : MIN(anchor.y - minimum, MAX(NSMinY(self.bounds), y));
    [self updateSelection:NSMakeRect(MIN(x, anchor.x), MIN(y, anchor.y),
                                     fabs(x - anchor.x), fabs(y - anchor.y))];
}

- (void)resetCursorRects {
    [self addCursorRect:self.bounds cursor:NSCursor.crosshairCursor];
    if (!NSIsEmptyRect(self.selected)) [self addCursorRect:self.selected cursor:NSCursor.openHandCursor];
    if (self.freeRatio && self.hasSelection && !self.adjustingWindow) {
        for (NSInteger corner = 0; corner < 4; corner++) {
            NSPoint point = [self pointForCorner:corner inRect:self.selected];
            NSRect handle = NSIntersectionRect(self.bounds, NSMakeRect(point.x - 8, point.y - 8, 16, 16));
            [self addCursorRect:handle cursor:NSCursor.crosshairCursor];
        }
    }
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
    [[NSColor colorWithWhite:0 alpha:self.scrollingPage ? 0.02 : 0.12] setFill];
    NSRectFillUsingOperation(self.selected, NSCompositingOperationSourceOver);
    [(self.adjustingWindow ? [NSColor colorWithSRGBRed:1 green:0.67 blue:0.60 alpha:1] : NSColor.whiteColor) setStroke];
    [NSBezierPath strokeRect:self.selected];
    if (self.freeRatio && self.hasSelection && !self.adjustingWindow) {
        [NSColor.whiteColor setFill];
        for (NSInteger corner = 0; corner < 4; corner++) {
            NSPoint point = [self pointForCorner:corner inRect:self.selected];
            NSRect handle = NSMakeRect(point.x - 4, point.y - 4, 8, 8);
            [[NSBezierPath bezierPathWithRoundedRect:handle xRadius:2 yRadius:2] fill];
        }
    }

}
- (void)updateSelection:(NSRect)selection {
    NSRect previous = self.selected;
    if (NSEqualRects(previous, selection)) return;
    self.selected = selection;
    NSRect changed = NSUnionRect(previous, selection);
    [self setNeedsDisplayInRect:NSInsetRect(changed, -8, -8)];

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
    CGFloat width = 332;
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
    for (NSButton *button in @[self.scrollButton, self.captureButton, cancel]) {
        button.font = [NSFont systemFontOfSize:15 weight:NSFontWeightMedium];
    }
    if (!self.longScreenshot) {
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
    if (!self.longCapture) [self placeGripOnSelection:selected visible:bounds];
}

- (void)placeGripOnSelection:(NSRect)selection visible:(NSRect)visible {
    CGFloat width = 164, height = 32;
    CGFloat x = MAX(NSMinX(visible), MIN(NSMidX(selection) - width / 2, NSMaxX(visible) - width));
    CGFloat y = MAX(NSMinY(visible), MIN(NSMaxY(selection) + 6, NSMaxY(visible) - height));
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
        handle.frame = NSMakeRect(1, 0, 30, height);
        handle.toolTip = @"拖动整个选区";
        [handle setAccessibilityLabel:@"拖动选区"];
        [grip.contentView addSubview:handle];

        NSTextField *label = [NSTextField labelWithString:@"比例"];
        label.font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
        label.frame = NSMakeRect(36, 7, 30, 18);
        [grip.contentView addSubview:label];

        self.ratioButton = [[RatioPresetButton alloc] initWithFrame:NSMakeRect(68, 3, 92, 26) pullsDown:NO];
        self.ratioButton.target = self;
        self.ratioButton.action = @selector(changeSelectionRatio:);
        [self.ratioButton setAccessibilityLabel:@"调整当前选区比例"];
        self.ratioButton.toolTip = @"切换当前选区的比例，尽量保留选区中心和面积。";
        NSArray<NSString *> *titles = @[@"3:4", @"1:1", @"4:3", @"9:16", @"16:9", @"长截图", @"自由比例"];
        [titles enumerateObjectsUsingBlock:^(NSString *title, NSUInteger index, BOOL *stop) {
            [self.ratioButton addItemWithTitle:title];
            self.ratioButton.lastItem.tag = index < titles.count - 1 ? (NSInteger)index : RatioFreePreset;
        }];

        OutputSize current = self.selectedOutputSize;
        if (@available(macOS 14.0, *)) {
            // The long capture option is available.
        } else {
            self.ratioButton.autoenablesItems = NO;
            [self.ratioButton.menu itemWithTag:5].enabled = NO;
        }

        NSInteger initial = self.longScreenshot ? 5 : RatioFreePreset;
        if (!self.freeRatio && !self.longScreenshot) {
            initial = RatioCustomPreset;
            for (NSInteger index = 0; index < RatioCustomPreset - 1; index++) {
                if (current.width * sizes[index].height == current.height * sizes[index].width) {
                    initial = index;
                    break;
                }
            }
            if (initial == RatioCustomPreset) {
                NSString *title = [NSString stringWithFormat:@"%ld:%ld", (long)current.width, (long)current.height];
                [self.ratioButton addItemWithTitle:title];
                self.ratioButton.lastItem.tag = RatioCustomPreset;
                self.ratioButton.lastItem.representedObject = @[@(current.width), @(current.height)];
            }
        }
        [self.ratioButton selectItemWithTag:initial];
        [grip.contentView addSubview:self.ratioButton];
        self.selectionGrip = grip;
        [grip orderFrontRegardless];
    } else {
        [self.selectionGrip setFrameOrigin:frame.origin];
    }
}

- (void)changeSelectionRatio:(NSPopUpButton *)sender {
    NSMenuItem *item = sender.selectedItem;
    if (!item || !self.hasSelection || self.longCapture) return;
    NSInteger preset = item.tag;
    self.longScreenshot = preset == 5;
    self.freeRatio = preset == RatioFreePreset;
    OutputSize size = RatioFreeSize;
    if (preset == RatioCustomPreset) {
        NSArray<NSNumber *> *values = item.representedObject;
        size = (OutputSize){values[0].integerValue, values[1].integerValue};
    } else if (!self.freeRatio) {
        size = sizes[preset];
    }
    self.selectedOutputSize = size;
    if (!self.freeRatio && !self.longScreenshot) {
        self.ratio = (CGFloat)size.width / size.height;
        NSRect previous = self.selected;
        NSRect bounds = self.bounds;
        CGFloat idealWidth = sqrt(NSWidth(previous) * NSHeight(previous) * self.ratio);
        CGFloat maximumWidth = MIN(NSWidth(bounds), NSHeight(bounds) * self.ratio);
        CGFloat minimumWidth = MAX(12, 12 * self.ratio);
        CGFloat width = MIN(maximumWidth, MAX(minimumWidth, idealWidth));
        CGFloat height = width / self.ratio;
        CGFloat x = MAX(NSMinX(bounds), MIN(NSMidX(previous) - width / 2, NSMaxX(bounds) - width));
        CGFloat y = MAX(NSMinY(bounds), MIN(NSMidY(previous) - height / 2, NSMaxY(bounds) - height));
        [self updateSelection:NSMakeRect(x, y, width, height)];
    }
    self.adjustingWindow = NO;
    self.scrollingWithSpace = NO;
    [self setPageScrollingEnabled:NO];
    if (self.longScreenshot) {
        self.captureButton.title = @"开始长截图";
        self.scrollButton.toolTip = @"开始前可以拖动整个选区。";
    }
    self.needsDisplay = YES;
    [self.window invalidateCursorRectsForView:self];
    self.scrollButton.enabled = self.hasSelection;
    self.captureButton.enabled = self.hasSelection;
    [self placeControlsBySelection];
    [self focusSelectionWindow];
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
    self.ratioButton = nil;
    [self.selectionControls orderOut:nil];
    self.selectionControls = nil;
    void (^finish)(NSRect, OutputSize) = self.finish;
    self.finish = nil;
    if (finish) finish(selection, self.selectedOutputSize);
}

- (void)confirmSelection:(id)sender {
    if (!self.hasSelection) return;
    if (!self.longScreenshot) {
        [self completeSelection:self.selected];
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
        [self.selectionGrip orderOut:nil];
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
    [self.selectionGrip orderOut:nil];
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
    self.start = [self convertPoint:event.locationInWindow fromView:nil];
    self.lastDragPoint = self.start;
    self.selectionAtMouseDown = self.selected;
    self.resizeCorner = [self resizeCornerAtPoint:self.start];
    self.movingSelection = self.resizeCorner < 0 && NSPointInRect(self.start, self.selected);
    [self.window makeFirstResponder:self];
}
- (void)mouseDragged:(NSEvent *)event {
    NSPoint start = self.start;
    NSPoint end = [self convertPoint:event.locationInWindow fromView:nil];
    if (self.freeRatio && self.resizeCorner >= 0) {
        [self resizeSelectionToPoint:end];
        return;
    }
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
    if (!self.longScreenshot && !self.freeRatio) {
        CGFloat requestedWidth = MAX(width, height * self.ratio);
        width = MIN(requestedWidth, MIN(maxWidth, maxHeight * self.ratio));
        height = width / self.ratio;
    }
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
    self.resizeCorner = -1;
    [self.window invalidateCursorRectsForView:self];
    self.scrollButton.enabled = self.hasSelection;
    self.captureButton.enabled = self.hasSelection;
    [self placeControlsBySelection];
    if (self.longPreviewPanel) {
        [self.longPreviewPanel setFrame:[self longPreviewFrameBeside:[self selectionOnScreen]] display:YES];
    }
    if (self.hasSelection && !self.longScreenshot) [self setPageScrollingEnabled:NO];
}
- (void)keyDown:(NSEvent *)event {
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

#import "../native/RecentCapture.h"

static NSString *const ShortcutPreference = @"captureShortcut";
static NSString *const SoundPreference = @"captureSound";
static NSString *const PreviewPreference = @"previewDuration";
static NSString *const DefaultRatioPreference = @"defaultRatioPreset";
static NSString *const CustomRatioPreference = @"customRatio";
static NSString *const CustomKeyPreference = @"customKeyCode";
static NSString *const CustomModifiersPreference = @"customKeyModifiers";
static NSString *const CustomLabelPreference = @"customKeyLabel";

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

static const NSInteger CustomShortcutIndex = sizeof(shortcuts) / sizeof(shortcuts[0]);

static NSArray<NSString *> *RatioPresetNames(void) {
    return @[@"3:4 小红书", @"1:1 方形", @"4:3 横版", @"9:16 竖版", @"16:9 横版", @"长截图"];
}

@interface ShortcutRecorder : NSView
@property Shortcut recorded;
@property(strong) NSTextField *label;
@end

@implementation ShortcutRecorder
- (BOOL)acceptsFirstResponder { return YES; }

- (void)mouseDown:(NSEvent *)event { [self.window makeFirstResponder:self]; }

- (BOOL)recordEvent:(NSEvent *)event {
    if (event.keyCode == kVK_Escape) return NO;
    NSEventModifierFlags flags = event.modifierFlags;
    UInt32 modifiers = 0;
    NSMutableString *label = [NSMutableString string];
    if (flags & NSEventModifierFlagControl) { modifiers |= controlKey; [label appendString:@"⌃"]; }
    if (flags & NSEventModifierFlagOption) { modifiers |= optionKey; [label appendString:@"⌥"]; }
    if (flags & NSEventModifierFlagShift) { modifiers |= shiftKey; [label appendString:@"⇧"]; }
    if (flags & NSEventModifierFlagCommand) { modifiers |= cmdKey; [label appendString:@"⌘"]; }
    if (!(modifiers & (controlKey | optionKey | cmdKey))) {
        self.label.stringValue = @"请至少按住 Ctrl、Option 或 Command 之一";
        return YES;
    }

    NSDictionary *keyNames = @{
        @(kVK_ANSI_0): @"0", @(kVK_ANSI_1): @"1", @(kVK_ANSI_2): @"2", @(kVK_ANSI_3): @"3",
        @(kVK_ANSI_4): @"4", @(kVK_ANSI_5): @"5", @(kVK_ANSI_6): @"6", @(kVK_ANSI_7): @"7",
        @(kVK_ANSI_8): @"8", @(kVK_ANSI_9): @"9", @(kVK_Space): @"空格", @(kVK_Return): @"Enter",
        @(kVK_Tab): @"Tab", @(kVK_LeftArrow): @"←", @(kVK_RightArrow): @"→", @(kVK_UpArrow): @"↑",
        @(kVK_DownArrow): @"↓", @(kVK_Delete): @"Delete",
        @(kVK_F1): @"F1", @(kVK_F2): @"F2", @(kVK_F3): @"F3", @(kVK_F4): @"F4",
        @(kVK_F5): @"F5", @(kVK_F6): @"F6", @(kVK_F7): @"F7", @(kVK_F8): @"F8",
        @(kVK_F9): @"F9", @(kVK_F10): @"F10", @(kVK_F11): @"F11", @(kVK_F12): @"F12",
    };
    NSString *key = keyNames[@(event.keyCode)] ?: event.charactersIgnoringModifiers.uppercaseString;
    if (!key.length || [key rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) {
        self.label.stringValue = @"这个按键无法用于截图快捷键";
        return YES;
    }
    [label appendString:key];
    self.label.stringValue = label;
    self.recorded = (Shortcut){event.keyCode, modifiers, self.label.stringValue};
    return YES;
}

- (void)keyDown:(NSEvent *)event {
    if (![self recordEvent:event]) [super keyDown:event];
}

- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if (!(event.modifierFlags & (NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagCommand))) return NO;
    return [self recordEvent:event];
}
@end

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
@property(strong) NSMenu *ratioMenu;
@property(strong) NSMenuItem *soundItem;
- (void)startCaptureWithPreset:(NSInteger)preset;
- (NSInteger)preferredRatio;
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
    [app startCaptureWithPreset:[app preferredRatio]];
    return noErr;
}

@implementation ScreenshotApp
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    [NSUserDefaults.standardUserDefaults registerDefaults:@{
        ShortcutPreference: @0, SoundPreference: @NO, PreviewPreference: @2,
        DefaultRatioPreference: @0, CustomRatioPreference: @"3:4",
    }];
    self.status = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    self.status.button.title = @"小红书比例截图";
    NSMenu *menu = [NSMenu new];
    self.shortcutHint = [menu addItemWithTitle:@"全局快捷键" action:NULL keyEquivalent:@""];
    [menu addItem:NSMenuItem.separatorItem];
    NSArray *titles = RatioPresetNames();
    [titles enumerateObjectsUsingBlock:^(NSString *title, NSUInteger index, BOOL *stop) {
        NSMenuItem *item = [menu addItemWithTitle:title action:@selector(selectPreset:) keyEquivalent:@""];
        item.target = self;
        item.tag = index;
    }];
    NSMenuItem *freeRatio = [menu addItemWithTitle:@"自由比例" action:@selector(selectPreset:) keyEquivalent:@""];
    freeRatio.target = self;
    freeRatio.tag = RatioFreePreset;
    [menu addItem:NSMenuItem.separatorItem];
    NSMenu *recent = [NSMenu new];
    NSMenuItem *recentItem = [menu addItemWithTitle:@"最近一张截图" action:NULL keyEquivalent:@""];
    recentItem.submenu = recent;
    NSMenuItem *copy = [recent addItemWithTitle:@"复制图片" action:@selector(copyRecentScreenshot:) keyEquivalent:@""];
    copy.target = self;
    NSMenuItem *preview = [recent addItemWithTitle:@"显示可拖拽预览" action:@selector(previewRecentScreenshot:) keyEquivalent:@""];
    preview.target = self;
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
    [self.shortcutMenu addItem:NSMenuItem.separatorItem];
    NSMenuItem *customShortcut = [self.shortcutMenu addItemWithTitle:@"录入自定义快捷键…"
        action:@selector(configureCustomShortcut:) keyEquivalent:@""];
    customShortcut.target = self;
    customShortcut.tag = CustomShortcutIndex;

    NSMenuItem *ratioItem = [menu addItemWithTitle:@"默认截图比例" action:NULL keyEquivalent:@""];
    self.ratioMenu = [NSMenu new];
    ratioItem.submenu = self.ratioMenu;
    NSArray *presets = RatioPresetNames();
    for (NSInteger index = 0; index < RatioCustomPreset - 1; index++) {
        NSMenuItem *item = [self.ratioMenu addItemWithTitle:presets[index]
            action:@selector(changeRatio:) keyEquivalent:@""];
        item.target = self;
        item.tag = index;
    }
    NSMenuItem *freeRatio = [self.ratioMenu addItemWithTitle:@"自由比例" action:@selector(changeRatio:) keyEquivalent:@""];
    freeRatio.target = self;
    freeRatio.tag = RatioFreePreset;
    NSMenuItem *customRatio = [self.ratioMenu addItemWithTitle:@"输入自定义比例…"
        action:@selector(configureCustomRatio:) keyEquivalent:@""];
    customRatio.target = self;
    customRatio.tag = RatioCustomPreset;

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
    return shortcut >= 0 && shortcut <= CustomShortcutIndex ? shortcut : 0;
}

- (Shortcut)shortcutAtIndex:(NSInteger)index {
    if (index < CustomShortcutIndex) return shortcuts[index];
    NSUserDefaults *settings = NSUserDefaults.standardUserDefaults;
    NSString *label = [settings stringForKey:CustomLabelPreference] ?: @"自定义";
    return (Shortcut){(UInt32)[settings integerForKey:CustomKeyPreference],
        (UInt32)[settings integerForKey:CustomModifiersPreference], label};
}

- (OSStatus)registerShortcut:(NSInteger)index {
    return [self registerShortcutValue:[self shortcutAtIndex:index]];
}

- (OSStatus)registerShortcutValue:(Shortcut)shortcut {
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
        item.state = !item.isSeparatorItem && item.tag == shortcut ? NSControlStateValueOn : NSControlStateValueOff;
    }
    for (NSMenuItem *item in self.durationMenu.itemArray) {
        item.state = item.tag == [settings integerForKey:PreviewPreference] ? NSControlStateValueOn : NSControlStateValueOff;
    }
    self.soundItem.state = [settings boolForKey:SoundPreference] ? NSControlStateValueOn : NSControlStateValueOff;
    NSInteger ratio = [self preferredRatio];
    for (NSMenuItem *item in self.ratioMenu.itemArray) {
        item.state = item.tag == ratio ? NSControlStateValueOn : NSControlStateValueOff;
    }
    Shortcut value = [self shortcutAtIndex:shortcut];
    NSString *ratioLabel = @"自由比例";
    if (ratio == RatioCustomPreset) ratioLabel = [settings stringForKey:CustomRatioPreference];
    else if (ratio != RatioFreePreset) ratioLabel = RatioPresetNames()[ratio];
    self.shortcutHint.title = !value.modifiers ? @"全局快捷键已关闭" :
        self.captureHotKey ? [NSString stringWithFormat:@"全局快捷键 %@：%@", value.label, ratioLabel]
                           : @"全局快捷键不可用";
}

- (void)changeShortcut:(NSMenuItem *)item {
    Shortcut current = [self shortcutAtIndex:[self preferredShortcut]];
    Shortcut next = [self shortcutAtIndex:item.tag];
    BOOL alreadyRegistered = self.captureHotKey && current.key == next.key && current.modifiers == next.modifiers;
    if (!alreadyRegistered && [self registerShortcutValue:next] != noErr) {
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

- (void)configureCustomShortcut:(NSMenuItem *)item {
    NSInteger previous = [self preferredShortcut];
    if (self.captureHotKey) {
        UnregisterEventHotKey(self.captureHotKey);
        self.captureHotKey = NULL;
    }
    NSAlert *alert = [NSAlert new];
    alert.messageText = @"录入截图快捷键";
    alert.informativeText = @"按下要使用的组合键，再点保存。请包含 Ctrl、Option 或 Command。";
    [alert addButtonWithTitle:@"保存"];
    [alert addButtonWithTitle:@"取消"];
    ShortcutRecorder *recorder = [[ShortcutRecorder alloc] initWithFrame:NSMakeRect(0, 0, 275, 30)];
    recorder.label = [NSTextField labelWithString:@"按下组合键"];
    recorder.label.frame = NSMakeRect(0, 4, 275, 21);
    [recorder addSubview:recorder.label];
    alert.accessoryView = recorder;
    [alert layout];
    [alert.window makeFirstResponder:recorder];
    [NSApp activateIgnoringOtherApps:YES];
    NSModalResponse response = [alert runModal];
    Shortcut candidate = recorder.recorded;
    if (response == NSAlertFirstButtonReturn && candidate.modifiers &&
        [self registerShortcutValue:candidate] == noErr) {
        NSUserDefaults *settings = NSUserDefaults.standardUserDefaults;
        [settings setInteger:candidate.key forKey:CustomKeyPreference];
        [settings setInteger:candidate.modifiers forKey:CustomModifiersPreference];
        [settings setObject:candidate.label forKey:CustomLabelPreference];
        [settings setInteger:CustomShortcutIndex forKey:ShortcutPreference];
    } else {
        [self registerShortcut:previous];
        if (response == NSAlertFirstButtonReturn) {
            [self showError:candidate.modifiers ? @"该快捷键无法注册，已保留原快捷键。"
                                                : @"没有录入有效的组合键，已保留原快捷键。"];
        }
    }
    [self updateSettingsMenu];
}

- (NSInteger)preferredRatio {
    NSInteger value = [NSUserDefaults.standardUserDefaults integerForKey:DefaultRatioPreference];
    return (value >= 0 && value < RatioCustomPreset - 1) || value == RatioCustomPreset || value == RatioFreePreset ? value : 0;
}

- (void)changeRatio:(NSMenuItem *)item {
    [NSUserDefaults.standardUserDefaults setInteger:item.tag forKey:DefaultRatioPreference];
    [self updateSettingsMenu];
}

- (void)configureCustomRatio:(NSMenuItem *)item {
    NSUserDefaults *settings = NSUserDefaults.standardUserDefaults;
    NSAlert *alert = [NSAlert new];
    alert.messageText = @"设置默认宽高比";
    alert.informativeText = @"输入宽:高，例如 2:3。宽和高分别输入 1–1000 的整数。";
    [alert addButtonWithTitle:@"保存"];
    [alert addButtonWithTitle:@"取消"];
    NSTextField *input = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 240, 24)];
    input.stringValue = [settings stringForKey:CustomRatioPreference] ?: @"3:4";
    alert.accessoryView = input;
    [alert layout];
    [alert.window setInitialFirstResponder:input];
    [NSApp activateIgnoringOtherApps:YES];
    if ([alert runModal] != NSAlertFirstButtonReturn) return;
    OutputSize size;
    if (!RatioParseCustom(input.stringValue, &size)) {
        [self showError:@"宽高比无效，已保留原设置。"];
        return;
    }
    [settings setObject:[NSString stringWithFormat:@"%ld:%ld", (long)size.width, (long)size.height]
                 forKey:CustomRatioPreference];
    [settings setInteger:RatioCustomPreset forKey:DefaultRatioPreference];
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

- (void)copyRecentScreenshot:(NSMenuItem *)item {
    NSData *png = [NSData dataWithContentsOfURL:RatioRecentPNGURL()];
    if (!png.length) { [self showError:@"还没有最近截图。请先用小红书比例截图截一张。"]; return; }
    [NSPasteboard.generalPasteboard clearContents];
    [NSPasteboard.generalPasteboard setData:png forType:NSPasteboardTypePNG];
    self.status.button.title = @"已复制";
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        self.status.button.title = @"小红书比例截图";
    });
}

- (void)previewRecentScreenshot:(NSMenuItem *)item {
    NSURL *file = RatioRecentPNGURL();
    if (![NSFileManager.defaultManager fileExistsAtPath:file.path]) {
        [self showError:@"还没有最近截图。请先用小红书比例截图截一张。"];
        return;
    }
    [self showPreviewForFile:file];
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
    OutputSize size = sizes[0];
    if (preset == RatioCustomPreset) {
        RatioParseCustom([NSUserDefaults.standardUserDefaults stringForKey:CustomRatioPreference], &size);
    } else if (preset == RatioFreePreset) {
        size = RatioFreeSize;
    } else {
        size = sizes[preset];
    }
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
    view.selectedOutputSize = size;
    view.longScreenshot = size.height == 0;
    view.freeRatio = size.height < 0;
    view.resizeCorner = -1;
    if (!view.longScreenshot && !view.freeRatio) view.ratio = (CGFloat)size.width / size.height;
    __weak ScreenshotApp *weakSelf = self;
    view.finish = ^(NSRect selected, OutputSize outputSize) {
        ScreenshotApp *app = weakSelf;
        [app.overlay orderOut:nil];
        app.overlay = nil;
        if (NSIsEmptyRect(selected)) return;
        NSRect region = NSIntegralRect(NSMakeRect(NSMinX(frame) + NSMinX(selected),
            primaryTop - NSMinY(frame) - NSMaxY(selected), NSWidth(selected), NSHeight(selected)));
        app.busy = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            [app captureRegion:region outputSize:outputSize];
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
    if (size.height < 0) { [self savePNG:raw]; return; }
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
    NSURL *file = [desktop URLByAppendingPathComponent:name];
    if (!file || ![data writeToURL:file options:NSDataWritingAtomic error:&error]) {
        [self showError:error.localizedDescription];
        return;
    }
    RatioRememberRecentScreenshot(data);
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
    if ([NSUserDefaults.standardUserDefaults integerForKey:PreviewPreference] > 0) [self showPreviewForFile:file];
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
    NSTimeInterval duration = [NSUserDefaults.standardUserDefaults doubleForKey:PreviewPreference];
    self.previewTimer = [NSTimer scheduledTimerWithTimeInterval:duration > 0 ? duration : 2 repeats:NO block:^(NSTimer *timer) {
        [app dismissPreview];
    }];
}

- (void)showPreviewForFile:(NSURL *)file {
    [self dismissPreview];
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
