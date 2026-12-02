#import <ScreenSaver/ScreenSaver.h>

@interface SIBadAsmView : ScreenSaverView
@end

@implementation SIBadAsmView

- (void)startAnimation {
    [super startAnimation];
    __asm__ volatile("nop");
}

@end
