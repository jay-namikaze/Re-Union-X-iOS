#import "../Native/UnionXLWF.h"

static void require(BOOL result, NSString *message) {
    if (!result) {
        fprintf(stderr, "%s\n", message.UTF8String);
        exit(1);
    }
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        require(argc == 3, @"expected uncompressed and compressed fixture paths");
        for (int i = 1; i < argc; ++i) {
            NSString *path = [NSString stringWithUTF8String:argv[i]];
            NSData *bytes = [NSData dataWithContentsOfFile:path];
            CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
            unsigned char source[] = {100, 0, 0, 128};
            CGContextRef pixel = CGBitmapContextCreate(source, 1, 1, 8, 4, space,
                kCGBitmapByteOrder32Big | kCGImageAlphaPremultipliedLast);
            CGImageRef texture = CGBitmapContextCreateImage(pixel);
            __block NSUInteger bindings = 0;
            UnionXLWF *clip = [[UnionXLWF alloc] initWithData:bytes textureLoader:^UnionXTexture *(NSString *name) {
                if (![name isEqualToString:@"pixel.png"]) return nil;
                bindings++;
                return [[UnionXTexture alloc] initWithImage:texture];
            }];
            require(clip != nil && clip.canvasSize.width == 4, @"LWF fixture failed validation");
            unsigned char output[32] = {0};
            CGContextRef outputContext = CGBitmapContextCreate(output, 4, 2, 8, 16, space,
                kCGBitmapByteOrder32Big | kCGImageAlphaPremultipliedLast);
            [clip drawInContext:outputContext delta:0];
            require(bindings == 1 && clip.unresolvedTextures == 0, @"LWF texture binding failed");
            int first = output[3] + output[19];
            int firstShifted = output[11] + output[27];
            memset(output, 0, sizeof(output));
            [clip drawInContext:outputContext delta:1.0 / 30.0];
            int second = output[3] + output[19];
            int secondShifted = output[11] + output[27];
            require((first == 128 && firstShifted == 0 && second == 0 && secondShifted == 128) ||
                    (first == 0 && firstShifted == 128 && second == 128 && secondShifted == 0),
                    @"LWF timeline did not move and draw the alpha bitmap");
            NSData *truncated = [bytes subdataWithRange:NSMakeRange(0, 16)];
            require([[UnionXLWF alloc] initWithData:truncated textureLoader:^UnionXTexture *(NSString *name) {
                return nil;
            }] == nil, @"truncated LWF accepted");
            CGContextRelease(outputContext);
            CGImageRelease(texture);
            CGContextRelease(pixel);
            CGColorSpaceRelease(space);
        }
        puts("Synthetic LWF raw/LZMA, texture binding, affine translation and alpha passed.");
    }
}
