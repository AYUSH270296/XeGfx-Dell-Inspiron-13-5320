// Dois defeitos que o NullMoth achou nos icones, procurados aqui: (1) textura com niveis menores feita de um buffer
// (newTiledTextureWithDescriptor:), que o WindowServer usa nos icones; (2) barreira no proprio alvo e leitura dele no mesmo passe,
// como o desenhista de icones do macOS 26 (RenderBox). Cada linha diz o que saiu errado. 0 = tudo certo.
//   clang -fobjc-arc -O2 -Wno-deprecated-declarations -framework Metal -framework Foundation g15/medir/icones.m -o out/icones
#import <Metal/Metal.h>
@interface NSObject (T) - (id<MTLTexture>)newTiledTextureWithDescriptor:(MTLTextureDescriptor *)d offset:(NSUInteger)o bytesPerRow:(NSUInteger)b; @end
static id<MTLDevice> D; static id<MTLCommandQueue> Q; static id<MTLLibrary> L; static int ruins;
static NSString *S = @"#include <metal_stdlib>\nusing namespace metal; struct O { float4 p [[position]]; };\n"
"kernel void lod(texture2d<float> t [[texture(0)]], device float4 *o [[buffer(0)]], constant uint &n [[buffer(1)]], uint i [[thread_position_in_grid]]) { constexpr sampler s(mip_filter::nearest, filter::nearest); o[i] = i < n ? t.sample(s, float2(0.5), level(float(i))) : 0; }\n"
"kernel void lodi(texture2d<float> t [[texture(0)]], device float4 *o [[buffer(0)]], constant uint &n [[buffer(1)]], uint i [[thread_position_in_grid]]) { o[i] = float4(t.get_num_mip_levels()); }\n"
"vertex O v(uint i [[vertex_id]]) { O o; o.p = float4(i == 1 ? 3 : -1, i == 2 ? 3 : -1, 0, 1); return o; }\n"
"struct F1 { float4 a [[color(0)]]; }; struct F2 { float4 a [[color(0)]]; float4 b [[color(1)]]; };\n"
"fragment F1 cor1(constant float4 *c [[buffer(0)]]) { return { c[0] }; }\nfragment F2 cor2(constant float4 *c [[buffer(0)]]) { return { c[0], c[1] }; }\n"
"fragment F1 le1(O o [[stage_in]], texture2d<float> t [[texture(0)]]) { return { t.read(uint2(o.p.xy)) + float4(0.25, 0, 0, 0) }; }\n"
"fragment F2 le2(O o [[stage_in]], texture2d<float> t [[texture(0)]], texture2d<float> u [[texture(1)]]) { return { t.read(uint2(o.p.xy)) + float4(0.25, 0, 0, 0), u.read(uint2(o.p.xy)) + float4(0, 0.25, 0, 0) }; }\n";
static uint16_t half1(float f) { __fp16 h = f; uint16_t r; memcpy(&r, &h, 2); return r; }
static void niveis(void) {
    struct { const char *n; MTLPixelFormat f; unsigned bpp; } F[] = { { "RGBA8", MTLPixelFormatRGBA8Unorm, 4 }, { "BGRA8", MTLPixelFormatBGRA8Unorm, 4 }, { "RGBA16F", MTLPixelFormatRGBA16Float, 8 }, { "RGB10A2", MTLPixelFormatRGB10A2Unorm, 4 },
        { "BGR10A2", MTLPixelFormatBGR10A2Unorm, 4 }, { "R16F", MTLPixelFormatR16Float, 2 }, { "R8", MTLPixelFormatR8Unorm, 1 } };
    struct { const char *n; MTLTextureUsage u; } U[] = { { "sem uso dito", 0 }, { "leitura", MTLTextureUsageShaderRead }, { "leitura+vista", MTLTextureUsageShaderRead | MTLTextureUsagePixelFormatView }, { "leitura+escrita", MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite }, { "leitura+alvo", MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget } };
    id<MTLComputePipelineState> P = [D newComputePipelineStateWithFunction:[L newFunctionWithName:@"lod"] error:nil];
    for (int f = 0; f < 7; f++) for (int u = 0; u < 5; u++) {
        const unsigned w = 128, m = 8, row = w * F[f].bpp; id<MTLBuffer> b = [D newBufferWithLength:row * w * 2 options:0]; uint8_t *p = b.contents;
        for (unsigned i = 0; i < w * w; i++) switch (F[f].bpp) { case 8: for (int c = 0; c < 4; c++) ((uint16_t *)p)[i * 4 + c] = half1(1); break; case 2: ((uint16_t *)p)[i] = half1(1); break; case 1: p[i] = 255; break; default: ((uint32_t *)p)[i] = ~0u; }
        MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:F[f].f width:w height:w mipmapped:YES]; d.usage = U[u].u; d.storageMode = b.storageMode; d.mipmapLevelCount = m;
        id<MTLTexture> t = [(NSObject *)b newTiledTextureWithDescriptor:d offset:0 bytesPerRow:row]; if (!t) { printf("  niveis %-8s %-16s SEM TEXTURA\n", F[f].n, U[u].n); ruins++; continue; }
        id<MTLBuffer> o = [D newBufferWithLength:16 * m options:0]; id<MTLCommandBuffer> cb = [Q commandBuffer]; id<MTLComputeCommandEncoder> e = [cb computeCommandEncoder]; uint32_t n = m;
        [e setComputePipelineState:P]; [e setTexture:t atIndex:0]; [e setBuffer:o offset:0 atIndex:0]; [e setBytes:&n length:4 atIndex:1]; [e dispatchThreads:MTLSizeMake(m, 1, 1) threadsPerThreadgroup:MTLSizeMake(1, 1, 1)]; [e endEncoding]; [cb commit]; [cb waitUntilCompleted];
        char s[64] = ""; int mau = 0; for (unsigned i = 0; i < m; i++) { const float r = ((float *)o.contents)[i * 4]; if (r < 0.99f || r > 1.01f) { mau++; sprintf(s + strlen(s), " %u", i); } }
        if (mau) { printf("  niveis %-8s %-16s vazios:%s (de 0 a %u; a textura diz %lu)\n", F[f].n, U[u].n, s, m - 1, (unsigned long)t.mipmapLevelCount); ruins++; } } }
static void barreiras(void) {
    const char *BN[] = { "memoryBarrierWithScope", "textureBarrier", "memoryBarrierWithResources" }, *LN[] = { "clear", "load", "dontcare" }, *TN[] = { "ligada antes", "ligada depois" }; const float sujo = 0.75f;
    for (int alvos = 1; alvos <= 2; alvos++) for (int fmt = 0; fmt < 2; fmt++) {
        const MTLPixelFormat pf = fmt ? MTLPixelFormatRGBA16Float : MTLPixelFormatBGRA8Unorm; id<MTLRenderPipelineState> P[2];
        for (int k = 0; k < 2; k++) { MTLRenderPipelineDescriptor *r = [MTLRenderPipelineDescriptor new]; r.vertexFunction = [L newFunctionWithName:@"v"]; r.fragmentFunction = [L newFunctionWithName:[NSString stringWithFormat:@"%s%d", k ? "le" : "cor", alvos]];
            for (int a = 0; a < alvos; a++) r.colorAttachments[a].pixelFormat = pf; NSError *er = nil; P[k] = [D newRenderPipelineStateWithDescriptor:r error:&er]; if (!P[k]) { puts(er.description.UTF8String); exit(2); } }
        for (int bar = 0; bar < 3; bar++) for (int ld = 0; ld < 3; ld++) for (int tarde = 0; tarde < 2; tarde++) for (int priv = 0; priv < 2; priv++) {
            MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:pf width:192 height:192 mipmapped:NO]; d.usage = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget; d.storageMode = priv ? MTLStorageModePrivate : MTLStorageModeManaged;
            id<MTLTexture> T[2] = { [D newTextureWithDescriptor:d], [D newTextureWithDescriptor:d] }; id<MTLBuffer> out[2] = { [D newBufferWithLength:192 * 192 * 8 options:0], [D newBufferWithLength:192 * 192 * 8 options:0] };
            { id<MTLCommandBuffer> cb = [Q commandBuffer]; for (int a = 0; a < alvos; a++) { MTLRenderPassDescriptor *r = [MTLRenderPassDescriptor new]; r.colorAttachments[0].texture = T[a]; r.colorAttachments[0].loadAction = MTLLoadActionClear; r.colorAttachments[0].storeAction = MTLStoreActionStore; r.colorAttachments[0].clearColor = MTLClearColorMake(sujo, sujo, sujo, 1); [[cb renderCommandEncoderWithDescriptor:r] endEncoding]; } [cb commit]; [cb waitUntilCompleted]; }
            id<MTLCommandBuffer> cb = [Q commandBuffer]; MTLRenderPassDescriptor *r = [MTLRenderPassDescriptor new];
            for (int a = 0; a < alvos; a++) { r.colorAttachments[a].texture = T[a]; r.colorAttachments[a].loadAction = ld == 0 ? MTLLoadActionClear : ld == 1 ? MTLLoadActionLoad : MTLLoadActionDontCare; r.colorAttachments[a].storeAction = MTLStoreActionStore; }
            id<MTLRenderCommandEncoder> e = [cb renderCommandEncoderWithDescriptor:r]; const float c[8] = { 0.25, 0.5, 0, 1, 0, 0.25, 0.5, 1 };
            [e setRenderPipelineState:P[0]]; [e setFragmentBytes:c length:sizeof c atIndex:0];
            if (!tarde) for (int a = 0; a < alvos; a++) [e setFragmentTexture:T[a] atIndex:a];
            [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
            for (int vez = 0; vez < 2; vez++) {                      // duas leituras seguidas: a 2a tem de ver a 1a
                if (bar == 0) [e memoryBarrierWithScope:MTLBarrierScopeRenderTargets afterStages:MTLRenderStageFragment beforeStages:MTLRenderStageFragment];
                else if (bar == 1) [e textureBarrier]; else { const id<MTLResource> rs[2] = { T[0], T[1] }; [e memoryBarrierWithResources:rs count:alvos afterStages:MTLRenderStageFragment beforeStages:MTLRenderStageFragment]; }
                [e setRenderPipelineState:P[1]]; if (tarde || vez) for (int a = 0; a < alvos; a++) [e setFragmentTexture:T[a] atIndex:a];
                [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3]; }
            [e endEncoding]; id<MTLBlitCommandEncoder> bl = [cb blitCommandEncoder];
            for (int a = 0; a < alvos; a++) [bl copyFromTexture:T[a] sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0, 0, 0) sourceSize:MTLSizeMake(192, 192, 1) toBuffer:out[a] destinationOffset:0 destinationBytesPerRow:192 * (fmt ? 8 : 4) destinationBytesPerImage:0];
            [bl endEncoding]; [cb commit]; [cb waitUntilCompleted];
            unsigned mau = 0; float viu[4] = { 0 }; for (int a = 0; a < alvos; a++) { const float q[4] = { a ? 0 : 0.75f, a ? 0.75f : 0.5f, a ? 0.5f : 0, 1 };
                for (unsigned i = 0; i < 192 * 192; i++) { float g[4]; if (fmt) for (int k = 0; k < 4; k++) { __fp16 h; memcpy(&h, (uint16_t *)out[a].contents + i * 4 + k, 2); g[k] = h; } else { const uint8_t *b = (uint8_t *)out[a].contents + i * 4; g[0] = b[2] / 255.f; g[1] = b[1] / 255.f; g[2] = b[0] / 255.f; }
                    if (fabsf(g[0] - q[0]) > 0.02f || fabsf(g[1] - q[1]) > 0.02f || fabsf(g[2] - q[2]) > 0.02f) { if (!mau) memcpy(viu, g, sizeof g); mau++; } } }
            if (mau) { ruins++; printf("  barreira %-26s %d alvo(s) %s %-8s %s %s: %u pontos errados (ex.: %.2f %.2f %.2f)\n", BN[bar], alvos, fmt ? "16F" : "8  ", LN[ld], TN[tarde], priv ? "privada" : "comum  ", mau, viu[0], viu[1], viu[2]); } } } }
int main(void) { @autoreleasepool { for (id<MTLDevice> x in MTLCopyAllDevices()) if ([x.name containsString:@"Intel"]) D = x; if (!D) D = MTLCreateSystemDefaultDevice(); Q = [D newCommandQueue]; NSError *e = nil; L = [D newLibraryWithSource:S options:nil error:&e]; if (!L) { puts(e.description.UTF8String); return 2; }
    printf("%s\n", D.name.UTF8String); niveis(); const int n = ruins; printf("niveis: %d de 35 casos com defeito\n", n); barreiras(); printf("barreiras: %d de 144 casos com defeito\n", ruins - n); return ruins != 0; } }
