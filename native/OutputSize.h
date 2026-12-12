#pragma once
#import <Foundation/Foundation.h>

typedef struct { NSInteger width; NSInteger height; } OutputSize;
static const OutputSize sizes[] = {{1080,1440}, {1080,1080}, {1440,1080}, {1080,1920}, {1920,1080}, {0,0}};
static const NSInteger RatioCustomPreset = sizeof(sizes) / sizeof(sizes[0]);
static const NSInteger RatioFreePreset = 7;
static const OutputSize RatioFreeSize = {0, -1};

static BOOL RatioParseCustom(NSString *text, OutputSize *size) {
    NSString *trimmed = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (trimmed.length > 9) return NO;
    NSArray<NSString *> *parts = [trimmed componentsSeparatedByString:@":"];
    NSCharacterSet *other = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet];
    if (parts.count != 2) return NO;
    for (NSString *part in parts) {
        if (!part.length || [part rangeOfCharacterFromSet:other].location != NSNotFound ||
            part.integerValue < 1 || part.integerValue > 1000) return NO;
    }
    *size = (OutputSize){parts[0].integerValue, parts[1].integerValue};
    return YES;
}
