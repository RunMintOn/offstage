#import <ApplicationServices/ApplicationServices.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface OffstageVirtualDisplay : NSObject
@property(nonatomic, readonly) CGDirectDisplayID displayID;
- (nullable instancetype)initWithName:(NSString *)name NS_SWIFT_NAME(init(name:));
@end

CGWindowID OffstageWindowID(AXUIElementRef window);
void OffstageRequestAccessibility(void);

NS_ASSUME_NONNULL_END
