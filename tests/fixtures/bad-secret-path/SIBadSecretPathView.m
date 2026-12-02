#import <ScreenSaver/ScreenSaver.h>

@interface SIBadSecretPathView : ScreenSaverView
@end

@implementation SIBadSecretPathView

- (void)startAnimation {
    [super startAnimation];
    self.toolTip = @"/.ssh/id_ed25519";
}

@end
