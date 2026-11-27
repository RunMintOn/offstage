// The private display declarations and descriptor setup are adapted from SpaceO.
// See THIRD_PARTY_NOTICES.md.
#import "DisplayBridge.h"
#import <dlfcn.h>

@interface CGVirtualDisplayDescriptor : NSObject
@property(nonatomic, assign) unsigned int vendorID, productID, serialNum;
@property(nonatomic, strong) NSString *name;
@property(nonatomic, assign) CGSize sizeInMillimeters;
@property(nonatomic, assign) unsigned int maxPixelsWide, maxPixelsHigh;
@property(nonatomic, assign) CGPoint redPrimary, greenPrimary, bluePrimary, whitePoint;
@property(nonatomic, strong) dispatch_queue_t queue;
@end

@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned int)width height:(unsigned int)height refreshRate:(double)rate;
@end

@interface CGVirtualDisplaySettings : NSObject
@property(nonatomic, strong) NSArray *modes;
@property(nonatomic, assign) unsigned int hiDPI;
@end

@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;
@property(nonatomic, readonly) CGDirectDisplayID displayID;
@end

@implementation OffstageVirtualDisplay {
    CGVirtualDisplay *_display;
}

- (nullable instancetype)initWithName:(NSString *)name {
    Class descClass = NSClassFromString(@"CGVirtualDisplayDescriptor");
    Class modeClass = NSClassFromString(@"CGVirtualDisplayMode");
    Class settingsClass = NSClassFromString(@"CGVirtualDisplaySettings");
    Class displayClass = NSClassFromString(@"CGVirtualDisplay");
    if (!descClass || !modeClass || !settingsClass || !displayClass) return nil;

    if (!(self = [super init])) return nil;
    CGVirtualDisplayDescriptor *desc = [[descClass alloc] init];
    desc.name = name;
    desc.vendorID = 0x4F53;
    desc.productID = 1;
    desc.serialNum = 1;
    desc.maxPixelsWide = 1920;
    desc.maxPixelsHigh = 1080;
    desc.sizeInMillimeters = CGSizeMake(480, 270);
    desc.redPrimary = CGPointMake(0.64, 0.33);
    desc.greenPrimary = CGPointMake(0.30, 0.60);
    desc.bluePrimary = CGPointMake(0.15, 0.06);
    desc.whitePoint = CGPointMake(0.3127, 0.3290);
    desc.queue = dispatch_get_main_queue();

    _display = [[displayClass alloc] initWithDescriptor:desc];
    if (!_display) return nil;
    CGVirtualDisplaySettings *settings = [[settingsClass alloc] init];
    settings.modes = @[
        [[modeClass alloc] initWithWidth:1920 height:1080 refreshRate:60],
        [[modeClass alloc] initWithWidth:1600 height:900 refreshRate:60],
        [[modeClass alloc] initWithWidth:1280 height:720 refreshRate:60],
    ];
    settings.hiDPI = 0;
    return [_display applySettings:settings] ? self : nil;
}

- (CGDirectDisplayID)displayID { return _display.displayID; }
@end

CGWindowID OffstageWindowID(AXUIElementRef window) {
    static AXError (*resolve)(AXUIElementRef, CGWindowID *);
    static dispatch_once_t once;
    dispatch_once(&once, ^{ resolve = dlsym(RTLD_DEFAULT, "_AXUIElementGetWindow"); });
    CGWindowID windowID = 0;
    return resolve && resolve(window, &windowID) == kAXErrorSuccess ? windowID : 0;
}

void OffstageRequestAccessibility(void) {
    NSDictionary *options = @{(__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES};
    AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options);
}
