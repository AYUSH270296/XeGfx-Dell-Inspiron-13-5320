// CPU de um envio com poucos ou muitos desenhos, cada um com a sua textura (cada um pede um conjunto de descritores novo): instrucoes
// e ciclos do processo por envio, e a cor de cada desenho conferida em todos os envios. Os contadores variam bem menos que os ms.
//   clang -fobjc-arc -O2 -framework Metal -framework Foundation g15/medir/envio-desenhos.m -o out/envio-desenhos
//   NVMTL_PROCESS_ENV=1 PLUGIN=<binario> DYLD_INSERT_LIBRARIES=out/usa-plugin.dylib out/envio-desenhos [envios=600] [desenhos ...]
#import <Metal/Metal.h>
#include <libproc.h>
static void conta(double *i, double *c) { struct rusage_info_v4 r = {0}; proc_pid_rusage(getpid(), RUSAGE_INFO_V4, (rusage_info_t *)&r); *i = (double)r.ri_instructions; *c = (double)r.ri_cycles; }
static NSString *src = @"#include <metal_stdlib>\nusing namespace metal;\n"
 "struct V { float4 p [[position]]; };\n"
 "vertex V v(uint i [[vertex_id]], constant uint2 &k [[buffer(0)]]) { float2 q = float2(i & 1, i >> 1); float x = (k.x % 16 + q.x) / 16, y = (k.x / 16 + q.y) / 16; return { float4(x * 2 - 1, 1 - y * 2, 0, 1) }; }\n"
 "fragment float4 f(V in [[stage_in]], texture2d<float> t [[texture(0)]]) { return t.read(uint2(1, 1)); }\n";
int main(int ac, char **av) { @autoreleasepool {
    const int n = ac > 1 ? atoi(av[1]) : 600; int ds[8] = {1, 3, 6, 12, 30, 60}, nd = 6;
    if (ac > 2) { nd = 0; for (int i = 2; i < ac && nd < 8; i++) ds[nd++] = MIN(MAX(atoi(av[i]), 1), 256); }
    id<MTLDevice> d = nil; for (id<MTLDevice> x in MTLCopyAllDevices()) if ([x.name containsString:@"Intel"]) d = x;
    NSError *e = nil; id<MTLLibrary> l = [d newLibraryWithSource:src options:nil error:&e]; if (!l) { printf("biblioteca: %s\n", e.description.UTF8String); return 1; }
    MTLRenderPipelineDescriptor *pd = [MTLRenderPipelineDescriptor new]; pd.vertexFunction = [l newFunctionWithName:@"v"]; pd.fragmentFunction = [l newFunctionWithName:@"f"]; pd.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm;
    id<MTLRenderPipelineState> p = [d newRenderPipelineStateWithDescriptor:pd error:&e]; if (!p) { printf("pipeline: %s\n", e.description.UTF8String); return 1; }
    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:4 height:4 mipmapped:NO];
    id<MTLTexture> t[256]; uint32_t cor[256];
    for (unsigned i = 0; i < 256; i++) { cor[i] = 0xff000000u | (i * 2654435761u >> 8); uint32_t px[16]; for (int k = 0; k < 16; k++) px[k] = cor[i]; t[i] = [d newTextureWithDescriptor:td]; [t[i] replaceRegion:MTLRegionMake2D(0, 0, 4, 4) mipmapLevel:0 withBytes:px bytesPerRow:16]; }
    td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:64 height:64 mipmapped:NO]; td.usage = MTLTextureUsageRenderTarget; td.storageMode = MTLStorageModeShared;
    id<MTLTexture> alvo = [d newTextureWithDescriptor:td]; id<MTLCommandQueue> q = [d newCommandQueue]; long erros = 0;
    for (int j = 0; j < nd; j++) for (int volta = 0; volta < 2; volta++) { const int m = volta ? n : 60; double i0, c0, i1, c1, lei = 0, lec = 0; conta(&i0, &c0);   // a primeira volta aquece
        for (int i = 0; i < m; i++) @autoreleasepool {
            MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor new]; rp.colorAttachments[0].texture = alvo; rp.colorAttachments[0].loadAction = MTLLoadActionClear; rp.colorAttachments[0].storeAction = MTLStoreActionStore;
            id<MTLCommandBuffer> cb = [q commandBuffer]; id<MTLRenderCommandEncoder> r = [cb renderCommandEncoderWithDescriptor:rp]; [r setRenderPipelineState:p];
            for (uint32_t k = 0; k < (uint32_t)ds[j]; k++) { const uint32_t a[2] = {k, 0}; [r setVertexBytes:a length:8 atIndex:0]; [r setFragmentTexture:t[(i * 7 + k) & 255] atIndex:0]; [r drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4]; }
            [r endEncoding]; [cb commit]; [cb waitUntilCompleted];
            double x0, y0_, x1, y1_; conta(&x0, &y0_); uint32_t px[64 * 64]; [alvo getBytes:px bytesPerRow:256 fromRegion:MTLRegionMake2D(0, 0, 64, 64) mipmapLevel:0];
            for (int k = 0; k < 256; k++) { const uint32_t v = px[(k / 16 * 4 + 1) * 64 + k % 16 * 4 + 1]; if (v != (k < ds[j] ? cor[(i * 7 + k) & 255] : 0xff000000u)) erros++; }
            conta(&x1, &y1_); lei += x1 - x0; lec += y1_ - y0_; }
        conta(&i1, &c1); if (volta) printf("%3d desenhos: %.1f mil instrucoes, %.1f mil ciclos por envio\n", ds[j], (i1 - i0 - lei) / m / 1e3, (c1 - c0 - lec) / m / 1e3); }
    printf("cores erradas %ld\n", erros); return erros != 0; } }
