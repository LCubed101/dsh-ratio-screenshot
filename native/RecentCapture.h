#import <Foundation/Foundation.h>

static NSURL *RatioRecentDirectory(void) {
    NSURL *support = [[NSFileManager defaultManager] URLsForDirectory:NSApplicationSupportDirectory
                                                           inDomains:NSUserDomainMask].firstObject;
    return [support URLByAppendingPathComponent:@"比例截图/Recent" isDirectory:YES];
}

static NSURL *RatioRecentPNGURL(void) {
    return [RatioRecentDirectory() URLByAppendingPathComponent:@"Latest.png"];
}

static void RatioRememberRecentScreenshot(NSData *png) {
    NSURL *directory = RatioRecentDirectory();
    if (!directory || ![[NSFileManager defaultManager] createDirectoryAtURL:directory
            withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions: @0700} error:NULL]) return;
    [png writeToURL:RatioRecentPNGURL() options:NSDataWritingAtomic error:NULL];
}
