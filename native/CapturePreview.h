#pragma once
#import <AppKit/AppKit.h>

static const NSTimeInterval RatioDefaultPreviewDuration = 3;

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
    if (!self.dragging && !NSPointInRect(NSEvent.mouseLocation, self.window.frame)) self.scheduleDismissal();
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
    if (operation != NSDragOperationNone) self.dismiss();
    else if (!NSPointInRect(NSEvent.mouseLocation, self.window.frame)) self.scheduleDismissal();
}
@end

#import "../native/RecentCapture.h"

static NSPanel *RatioCreatePreview(NSURL *file) {
    NSImage *image = [[NSImage alloc] initWithContentsOfURL:file];
    if (!image || image.size.width <= 0 || image.size.height <= 0) return nil;

    NSScreen *screen = NSScreen.mainScreen;
    for (NSScreen *candidate in NSScreen.screens) {
        if (NSPointInRect(NSEvent.mouseLocation, candidate.frame)) { screen = candidate; break; }
    }
    if (!screen) return nil;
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

    panel.contentView = preview;
    return panel;
}
