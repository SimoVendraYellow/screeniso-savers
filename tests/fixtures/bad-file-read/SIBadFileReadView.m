#import <ScreenSaver/ScreenSaver.h>

@interface SIBadFileReadView : ScreenSaverView
@end

@implementation SIBadFileReadView

- (void)startAnimation {
    [super startAnimation];
    NSString *text = [NSString stringWithContentsOfFile:@"hosts" encoding:NSUTF8StringEncoding error:nil];
    self.toolTip = text;
}

@end
