#import <ScreenSaver/ScreenSaver.h>

@interface SIBadDynamicLookupView : ScreenSaverView
@end

@implementation SIBadDynamicLookupView

- (void)startAnimation {
    [super startAnimation];
    Class hidden = NSClassFromString(@"NSObject");
    self.toolTip = NSStringFromClass(hidden);
}

@end
