#import "SMExceptionCatcher.h"

NSException *_Nullable SMCatchException(void (NS_NOESCAPE ^block)(void)) {
  @try {
    block();
    return nil;
  } @catch (NSException *exception) {
    return exception;
  }
}
