#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface UnionXTexture : NSObject
- (instancetype)initWithImage:(CGImageRef)image NS_SWIFT_NAME(init(image:));
@property(nonatomic, readonly) CGImageRef image;
@end

typedef UnionXTexture * _Nullable (^UnionXTextureLoader)(NSString *filename);

@interface UnionXLWF : NSObject
@property(nonatomic, readonly) CGSize canvasSize;
@property(nonatomic, readonly) NSInteger unresolvedTextures;
- (nullable instancetype)initWithData:(NSData *)data textureLoader:(UnionXTextureLoader)loader;
- (void)drawInContext:(CGContextRef)context delta:(double)seconds
    NS_SWIFT_NAME(draw(in:delta:));
@end

NS_ASSUME_NONNULL_END
