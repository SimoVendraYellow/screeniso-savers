#import <ScreenSaver/ScreenSaver.h>

@interface SIBadKeyboardView : ScreenSaverView
@end

@implementation SIBadKeyboardView

- (void)keyDown:(NSEvent *)event {
    self.toolTip = event.characters;
}

@end
