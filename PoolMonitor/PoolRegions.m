#import "PoolMonitor-Bridging-Header.h"

#if __has_include(<UIKit/UIViewReservedRegion.h>)
#import <UIKit/UIViewReservedRegion.h>
#else
// Public UIKit declarations for building the iOS 17 fallback with older SDKs.
@interface UIViewReservedRegionKind : NSObject
+ (instancetype)divisionRegionKind;
+ (instancetype)occlusionRegionKind;
@end
@interface UIViewReservedRegion : NSObject
@property(nonatomic, readonly) CGRect frame;
@end
@interface UIView (PoolReservedRegionAvailability)
- (NSArray<UIViewReservedRegion *> *)reservedRegionsOfKind:(UIViewReservedRegionKind *)kind;
@end
#endif

CGRect PoolActiveDivision(UIView *view) {
    if (@available(iOS 27.1, *)) {
        Class kinds = NSClassFromString(@"UIViewReservedRegionKind");
        if (kinds && [view respondsToSelector:@selector(reservedRegionsOfKind:)]) {
            for (UIViewReservedRegion *region in [view reservedRegionsOfKind:[kinds divisionRegionKind]]) {
                if (CGRectIntersectsRect(view.bounds, region.frame)) return region.frame;
            }
        }
    }
    return CGRectNull;
}

NSArray<NSValue *> *PoolActiveOcclusions(UIView *view) {
    if (@available(iOS 27.1, *)) {
        Class kinds = NSClassFromString(@"UIViewReservedRegionKind");
        if (kinds && [view respondsToSelector:@selector(reservedRegionsOfKind:)]) {
            NSMutableArray<NSValue *> *frames = [NSMutableArray array];
            for (UIViewReservedRegion *region in [view reservedRegionsOfKind:[kinds occlusionRegionKind]]) {
                if (CGRectIntersectsRect(view.bounds, region.frame)) {
                    [frames addObject:[NSValue valueWithCGRect:region.frame]];
                }
            }
            return frames;
        }
    }
    return @[];
}
