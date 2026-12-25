#import <UIKit/UIKit.h>

/// Active UIView reserved regions in the coordinate space of the supplied view.
CGRect PoolActiveDivision(UIView * _Nonnull view);
NSArray<NSValue *> * _Nonnull PoolActiveOcclusions(UIView * _Nonnull view);
