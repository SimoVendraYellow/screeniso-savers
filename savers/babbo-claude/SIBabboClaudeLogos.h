#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN

// The models pulling the sleigh, lead reindeer first.
typedef enum {
    SIBabboClaudeBrandChatGPT,
    SIBabboClaudeBrandGemini,
    SIBabboClaudeBrandGrok,
    SIBabboClaudeBrandQwen,
    SIBabboClaudeBrandDeepSeek,
    SIBabboClaudeBrandCount,
} SIBabboClaudeBrand;

// A round white badge, `pixels` wide and tall, with the brand's logo from Resources/logo-<brand>.png in `bundle`.
// The caller releases it; NULL if drawing failed. Without the logo file the badge is plain white.
CGImageRef _Nullable SIBabboClaudeCreateLogo(NSBundle *bundle, SIBabboClaudeBrand brand, size_t pixels);

NS_ASSUME_NONNULL_END
