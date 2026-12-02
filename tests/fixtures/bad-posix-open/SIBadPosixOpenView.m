#import <ScreenSaver/ScreenSaver.h>

// Declared by hand: no header is needed to reach libSystem, which is why the binary is checked too.
extern int open(const char *path, int flags, ...);

@interface SIBadPosixOpenView : ScreenSaverView
@end

@implementation SIBadPosixOpenView

- (void)startAnimation {
    [super startAnimation];
    self.toolTip = [NSString stringWithFormat:@"%d", open("hosts", 0)];
}

@end
