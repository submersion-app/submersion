#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Runs [block] and returns the Objective-C exception it raised, or nil.
/// Swift cannot catch these; HealthKit raises one when asked to share a type
/// the app may not share.
NSException *_Nullable SMCatchException(void (NS_NOESCAPE ^block)(void));

NS_ASSUME_NONNULL_END
