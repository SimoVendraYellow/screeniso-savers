#import <ScreenSaver/ScreenSaver.h>

@interface Helper : NSObject
@end

@implementation Helper
@end

@interface SIBadClassPrefixView : ScreenSaverView
@end

@implementation SIBadClassPrefixView

- (void)startAnimation {
    [super startAnimation];
    self.toolTip = [[[Helper alloc] init] description];
}

@end
