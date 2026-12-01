#import "UnionXLWF.h"

#include "lwf_core.h"
#include "lwf_data.h"
#include "lwf_renderer.h"
#include "LzmaDec.h"
#include <cstdlib>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <vector>

namespace {
namespace F = LWF::Format;

// Restrict imported inputs to structurally validated flat bitmap clips. The
// upstream parser alone does not validate indirect table references.
struct Reader {
    const unsigned char *bytes;
    size_t size;
    size_t cursor;

    bool take(F::ItemArray table, size_t stride) {
        if (table.length < 0 || table.length > 65536 ||
            static_cast<size_t>(table.length) > (size - cursor) / stride)
            return false;
        if (table.length && (table.offset < 0 || static_cast<size_t>(table.offset) != cursor))
            return false;
        cursor += table.length * stride;
        return true;
    }

    template<class T> bool read(F::ItemArray table, std::vector<T>& out) {
        size_t start = cursor;
        if (!take(table, sizeof(T))) return false;
        out.resize(table.length);
        if (!out.empty()) memcpy(out.data(), bytes + start, out.size() * sizeof(T));
        return true;
    }
};

bool index(int i, size_t count) { return i >= 0 && static_cast<size_t>(i) < count; }
bool span(int start, int count, int total) {
    return start >= 0 && count >= 0 && start <= total && count <= total - start;
}

NSData *uncompressed(NSData *data) {
    if (data.length < 8 || data.length > 8 * 1024 * 1024) return nil;
    auto *bytes = static_cast<const unsigned char *>(data.bytes);
    if (!(bytes[7] & F::OPTION_COMPRESSED)) return data;
    if (memcmp(bytes, "LWF", 3) || bytes[3] != 0 ||
        (bytes[4] != 0x13 && bytes[4] != 0x14) || bytes[5] != 0x12 || bytes[6] != 0x11) return nil;
    size_t header = bytes[4] == 0x14 ? sizeof(F::Header) : sizeof(F::HeaderCompat);
    if (data.length <= header + 13) return nil;
    uint32_t total;
    memcpy(&total, bytes + header - 4, sizeof(total));
    if (total <= header || total > 8 * 1024 * 1024) return nil;
    const unsigned char *properties = bytes + header;
    uint32_t dictionary;
    uint64_t declared;
    memcpy(&dictionary, properties + 1, sizeof(dictionary));
    memcpy(&declared, properties + 5, sizeof(declared));
    if (dictionary > 32 * 1024 * 1024 || declared != total - header) return nil;
    NSMutableData *result = [NSMutableData dataWithLength:total];
    auto *output = static_cast<unsigned char *>(result.mutableBytes);
    memcpy(output, bytes, header);
    output[7] &= ~F::OPTION_COMPRESSED;
    ISzAlloc allocator = {
        [](void *, size_t bytes) -> void * { return malloc(bytes); },
        [](void *, void *address) { free(address); }
    };
    SizeT destination = total - header;
    SizeT source = data.length - header - 13;
    const size_t supplied = source;
    ELzmaStatus status;
    auto code = LzmaDecode(output + header, &destination, properties + 13, &source,
                           properties, 5, LZMA_FINISH_END, &status, &allocator);
    if (code != SZ_OK || destination != total - header || source != supplied ||
        (status != LZMA_STATUS_FINISHED_WITH_MARK && status != LZMA_STATUS_MAYBE_FINISHED_WITHOUT_MARK)) return nil;
    return result;
}

bool supported(NSData *data) {
    if (data.length < sizeof(F::Header) || data.length > 8 * 1024 * 1024) return false;
    const auto *bytes = static_cast<const unsigned char *>(data.bytes);
    if (memcmp(bytes, "LWF", 3) || bytes[3] != 0 ||
        (bytes[4] != 0x13 && bytes[4] != 0x14) || bytes[5] != 0x12 || bytes[6] != 0x11 ||
        (bytes[7] & ~static_cast<int>(F::OPTION_USE_TEXTUREATLAS))) return false;
    const bool modern = bytes[4] == 0x14;
    F::HeaderCompat common;
    F::Header recent;
    memcpy(&common, bytes, sizeof(common));
    memcpy(&recent, bytes, sizeof(recent));
    auto verify = [&](const auto& h) {
        Reader reader{bytes, data.length, modern ? sizeof(recent) : sizeof(common)};
        if (h.lwfLength != data.length || h.width <= 0 || h.width > 4096 ||
            h.height <= 0 || h.height > 4096 || h.frameRate <= 0 || h.frameRate > 120 ||
            h.rootMovieId != 0 || h.movie.length != 1 ||
            h.translate.length < 1 || h.alphaTransform.length < 1 ||
            h.animationBytes.length || h.animation.length || h.bitmapEx.length ||
            h.font.length || h.textProperty.length || h.text.length || h.particleData.length ||
            h.particle.length || h.programObject.length || h.graphicObject.length || h.graphic.length ||
            h.buttonCondition.length || h.button.length || h.eventData.length || h.movieClipEvent.length ||
            h.movieLinkage.length || h.controlMoveM.length || h.controlMoveC.length || h.controlMoveMC.length ||
            (modern && recent.controlMoveMCB.length)) return false;

        std::vector<F::Object> objects;
        std::vector<F::TextureBase> textures;
        std::vector<F::TextureFragmentBase> fragments;
        std::vector<F::TextureFragmentCompat> legacyFragments;
        std::vector<F::Bitmap> bitmaps;
        std::vector<F::PlaceCompat> places;
        std::vector<F::Control> controls;
        std::vector<F::Frame> frames;
        std::vector<F::Movie> movies;
        std::vector<F::String> strings;
        std::vector<LWF::Translate> translations;
        std::vector<LWF::Matrix> matrices;
        std::vector<LWF::AlphaTransform> alpha;
        if (!reader.take(h.stringBytes, 1) || !reader.take(h.animationBytes, 1) ||
            !reader.read(h.translate, translations) || !reader.read(h.matrix, matrices) ||
            !reader.take(h.color, sizeof(LWF::Color)) || !reader.read(h.alphaTransform, alpha) ||
            !reader.take(h.colorTransform, sizeof(LWF::ColorTransform)) ||
            !reader.read(h.objectData, objects) || !reader.read(h.texture, textures)) return false;
        if (modern ? !reader.read(h.textureFragment, fragments) : !reader.read(h.textureFragment, legacyFragments))
            return false;
        for (auto& item : legacyFragments) fragments.push_back(item.Convert());
        if (!reader.read(h.bitmap, bitmaps) || !reader.take(h.label, sizeof(F::Label)) ||
            !reader.take(h.instanceName, sizeof(F::InstanceName)) ||
            !reader.read(h.place, places) || !reader.read(h.control, controls) ||
            !reader.read(h.frame, frames) || !reader.read(h.movie, movies) ||
            !reader.read(h.stringData, strings) || reader.cursor != data.length) return false;

        for (const auto& t : translations)
            if (!std::isfinite(t.translateX) || !std::isfinite(t.translateY)) return false;
        for (const auto& m : matrices)
            if (!std::isfinite(m.scaleX) || !std::isfinite(m.scaleY) ||
                !std::isfinite(m.skew0) || !std::isfinite(m.skew1) ||
                !std::isfinite(m.translateX) || !std::isfinite(m.translateY)) return false;
        for (const auto& a : alpha) if (!std::isfinite(a.alpha)) return false;

        auto matrix = [&](int id) {
            const uint32_t bits = static_cast<uint32_t>(id);
            return (bits & 0x80000000) ? (bits & 0x7fffffff) < matrices.size()
                                       : bits < translations.size();
        };
        if (!index(h.nameStringId, strings.size())) return false;
        for (const auto& s : strings)
            if (!span(s.stringOffset, s.stringLength, h.stringBytes.length) || s.stringLength > 1024) return false;
        for (const auto& t : textures)
            if (!index(t.stringId, strings.size()) || !std::isfinite(t.scale) || t.scale < 0.01 || t.scale > 100)
                return false;
        for (const auto& f : fragments)
            if (!index(f.stringId, strings.size()) || !index(f.textureId, textures.size()) ||
                f.rotated || f.w <= 0 || f.h <= 0 || f.w > 4096 || f.h > 4096 || f.u < 0 || f.v < 0)
                return false;
        for (const auto& b : bitmaps)
            if (!matrix(b.matrixId) || !index(b.textureFragmentId, fragments.size())) return false;
        for (const auto& o : objects)
            if (o.objectType != F::Object::BITMAP || !index(o.objectId, bitmaps.size())) return false;
        const auto& movie = movies[0];
        if (movie.depths < 0 || movie.depths > 1024 || movie.labels || movie.clipEvents ||
            movie.frames <= 0 || !span(movie.frameOffset, movie.frames, h.frame.length)) return false;
        for (const auto& p : places) {
            const unsigned depth = static_cast<unsigned>(p.depth);
            if ((depth & 0xffffff) >= static_cast<unsigned>(movie.depths) || (depth >> 24) > 1 ||
                !index(p.objectId, objects.size()) || !matrix(p.matrixId) ||
                (p.instanceId != -1 && !index(p.instanceId, h.instanceName.length))) return false;
        }
        for (const auto& c : controls)
            if (c.controlType != F::Control::MOVE || !index(c.controlId, places.size())) return false;
        for (const auto& f : frames)
            if (!span(f.controlOffset, f.controls, h.control.length)) return false;
        return true;
    };
    return modern ? verify(recent) : verify(common);
}

class BitmapRenderer final : public LWF::Renderer {
    CGContextRef& context;
    int& blend;
    CGImageRef image;
    CGRect bounds;
public:
    BitmapRenderer(LWF::LWF *runtime, CGContextRef& target, int& mode, CGImageRef crop, CGRect rect)
        : Renderer(runtime), context(target), blend(mode), image(crop), bounds(rect) {}
    ~BitmapRenderer() override { CGImageRelease(image); }
    void Destruct() override {}
    void Update(const LWF::Matrix *, const LWF::ColorTransform *) override {}
    void Render(const LWF::Matrix *m, const LWF::ColorTransform *color, int, int, bool visible) override {
        if (!visible || !context) return;
        CGContextSaveGState(context);
        CGContextConcatCTM(context, CGAffineTransformMake(m->scaleX, m->skew1, m->skew0,
                                                          m->scaleY, m->translateX, m->translateY));
        CGContextSetAlpha(context, std::clamp(color->multi.alpha + color->add.alpha, 0.0f, 1.0f));
        CGContextSetBlendMode(context, blend == F::BLEND_MODE_ADD ? kCGBlendModePlusLighter : kCGBlendModeNormal);
        CGContextTranslateCTM(context, bounds.origin.x, CGRectGetMaxY(bounds));
        CGContextScaleCTM(context, 1, -1);
        CGContextDrawImage(context, CGRectMake(0, 0, bounds.size.width, bounds.size.height), image);
        CGContextRestoreGState(context);
    }
};

class Factory final : public LWF::NullRendererFactory {
    UnionXTextureLoader loader;
    std::map<std::string, CGImageRef> textures;
public:
    CGContextRef context = nullptr;
    int blend = 0;
    NSInteger unresolved = 0;
    explicit Factory(UnionXTextureLoader binding) : loader([binding copy]) {}
    ~Factory() override {
        for (auto& entry : textures) if (entry.second) CGImageRelease(entry.second);
    }
    void SetBlendMode(int mode) override { blend = mode; }
    std::shared_ptr<LWF::Renderer> ConstructBitmap(LWF::LWF *runtime, int id, LWF::Bitmap *) override {
        const auto& b = runtime->data->bitmaps[id];
        const auto& f = runtime->data->textureFragments[b.textureFragmentId];
        const auto& t = runtime->data->textures[f.textureId];
        const std::string& name = t.GetFilename(runtime->data.get());
        auto found = textures.find(name);
        if (found == textures.end()) {
            NSString *key = [[NSString alloc] initWithBytes:name.data() length:name.size() encoding:NSUTF8StringEncoding];
            UnionXTexture *binding = key ? loader(key) : nil;
            CGImageRef texture = binding ? binding.image : nullptr;
            found = textures.emplace(name, texture ? CGImageRetain(texture) : nullptr).first;
            if (!texture) unresolved++;
        }
        CGImageRef texture = found->second;
        if (!texture) return {};
        if (static_cast<size_t>(f.u) + f.w > CGImageGetWidth(texture) ||
            static_cast<size_t>(f.v) + f.h > CGImageGetHeight(texture)) { unresolved++; return {}; }
        CGImageRef image = CGImageCreateWithImageInRect(texture, CGRectMake(f.u, f.v, f.w, f.h));
        if (!image) { unresolved++; return {}; }
        return std::make_shared<BitmapRenderer>(runtime, context, blend, image,
            CGRectMake(f.x / t.scale, f.y / t.scale, f.w / t.scale, f.h / t.scale));
    }
};
}

@implementation UnionXTexture {
    CGImageRef _image;
}
- (instancetype)initWithImage:(CGImageRef)image {
    if ((self = [super init])) _image = CGImageRetain(image);
    return self;
}
- (CGImageRef)image { return _image; }
- (void)dealloc { if (_image) CGImageRelease(_image); }
@end

@implementation UnionXLWF {
    std::shared_ptr<LWF::LWF> _runtime;
    std::shared_ptr<Factory> _factory;
}

- (nullable instancetype)initWithData:(NSData *)data textureLoader:(UnionXTextureLoader)loader {
    if (!(self = [super init])) return nil;
    data = uncompressed(data);
    if (!data || !supported(data)) return nil;
    auto parsed = std::make_shared<LWF::Data>(data.bytes, data.length);
    if (!parsed->Check()) return nil;
    _factory = std::make_shared<Factory>(loader);
    _runtime = std::make_shared<LWF::LWF>(parsed, _factory);
    _runtime->ForceExec();
    return self;
}

- (void)dealloc { if (_runtime) _runtime->Destroy(); }
- (CGSize)canvasSize { return CGSizeMake(_runtime->width, _runtime->height); }
- (NSInteger)unresolvedTextures { return _factory->unresolved; }
- (void)drawInContext:(CGContextRef)context delta:(double)seconds {
    _factory->context = context;
    if (seconds > 0 && std::isfinite(seconds)) _runtime->Exec(std::min(seconds, 0.2));
    _runtime->Render();
    _factory->context = nullptr;
}

@end
