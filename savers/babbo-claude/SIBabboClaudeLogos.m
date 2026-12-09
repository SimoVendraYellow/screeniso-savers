#import "SIBabboClaudeLogos.h"

#import <AppKit/AppKit.h>

// The logo files in Resources/ (icons from the LobeHub set; the marks belong to their companies).
static NSString *SIBabboClaudeLogoName(SIBabboClaudeBrand brand) {
    switch (brand) {
        case SIBabboClaudeBrandChatGPT:
            return @"logo-chatgpt";
        case SIBabboClaudeBrandGemini:
            return @"logo-gemini";
        case SIBabboClaudeBrandGrok:
            return @"logo-grok";
        case SIBabboClaudeBrandQwen:
            return @"logo-qwen";
        case SIBabboClaudeBrandDeepSeek:
        case SIBabboClaudeBrandCount:
            return @"logo-deepseek";
    }
    return @"logo-deepseek";
}

// How much of the badge the logo takes, so a white ring stays around it.
static const CGFloat kLogoShare = 0.64;

CGImageRef SIBabboClaudeCreateLogo(NSBundle *bundle, SIBabboClaudeBrand brand, size_t pixels) {
    if (pixels == 0) {
        return NULL;
    }
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, pixels, pixels, 8, 0, space,
                                                 (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    if (context == NULL) {
        return NULL;
    }
    // A white disc keeps every logo readable, the black ones too, on the brown fur and the night sky.
    CGFloat side = (CGFloat)pixels;
    CGContextSetRGBFillColor(context, 1.0, 1.0, 1.0, 1.0);
    CGContextFillEllipseInRect(context, CGRectMake(0.0, 0.0, side, side));

    NSImage *logo = [bundle imageForResource:SIBabboClaudeLogoName(brand)];
    CGRect box = CGRectInset(CGRectMake(0.0, 0.0, side, side), side * (1.0 - kLogoShare) / 2.0,
                             side * (1.0 - kLogoShare) / 2.0);
    CGImageRef mark = [logo CGImageForProposedRect:&box context:nil hints:nil];
    if (mark != NULL) {
        CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
        CGContextDrawImage(context, box, mark);
    }
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}
