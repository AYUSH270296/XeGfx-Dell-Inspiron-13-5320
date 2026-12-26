// Um sampler escrito no shader (constexpr) ocupa um lugar que o app tambem usa. Sorteia desenhos que misturam os dois, trocam de funcao, de
// textura e de sampler, e soma a imagem: tem de ser a mesma com NVMTL_BIND_QUICK=0 e 1. Compilar e rodar:
//   clang -fobjc-arc -O2 g15/medir/samplers-fixos.m -o out/samplers-fixos -framework Foundation -framework Metal -framework CoreGraphics
//   DYLD_INSERT_LIBRARIES=$PWD/out/usa-plugin.dylib NVMTL_PROCESS_ENV=1 NVMTL_BIND_QUICK=1 PLUGIN=<binario> out/samplers-fixos [semente] [desenhos]
#import <Metal/Metal.h>
#include <dlfcn.h>
#include <libproc.h>
static uint32_t z; static uint32_t r(uint32_t n) { z ^= z << 13; z ^= z >> 17; z ^= z << 5; return z % n; }
int main(int c, char **v) { @autoreleasepool {
    
    z = c > 1 ? (uint32_t)atoi(v[1]) * 2654435761u | 1 : 12345; const int nd = c > 2 ? atoi(v[2]) : 4096, L = 1024, T = 16;
    id<MTLDevice> d = nil; for (id<MTLDevice> x in MTLCopyAllDevices()) if ([x.name containsString:@"Intel"] || [x.name containsString:@"UHD"] || [x.name containsString:@"Iris"]) d = x;
    if (!d) { puts("sem a Intel"); return 1; }
    NSString *src = @"#include <metal_stdlib>\nusing namespace metal; struct O { float4 p [[position]]; float2 t; };\n"
     "vertex O vs(uint i [[vertex_id]], constant float4 &q [[buffer(0)]]) { float2 k = float2(i & 1, i >> 1); O o; o.p = float4(q.xy + k * q.zw, 0, 1); o.t = k * 1.7 - 0.31; return o; }\n"
     "fragment float4 f0(O o [[stage_in]], texture2d<float> a [[texture(0)]]) { constexpr sampler s(filter::nearest, address::clamp_to_edge); return a.sample(s, o.t); }\n"
     "fragment float4 f1(O o [[stage_in]], texture2d<float> a [[texture(0)]], sampler s [[sampler(0)]]) { return a.sample(s, o.t); }\n"
     "fragment float4 f2(O o [[stage_in]], texture2d<float> a [[texture(0)]], texture2d<float> b [[texture(1)]]) { constexpr sampler s(filter::linear, address::repeat); constexpr sampler n(filter::nearest, address::clamp_to_zero); return a.sample(s, o.t) * 0.5 + b.sample(n, o.t.yx) * 0.5; }\n"
     "fragment float4 f3(O o [[stage_in]], texture2d<float> a [[texture(0)]], texture2d<float> b [[texture(1)]], sampler s [[sampler(1)]]) { constexpr sampler n(filter::linear, address::clamp_to_edge); return a.sample(n, o.t) * 0.5 + b.sample(s, o.t) * 0.5; }\n"
     "fragment float4 f4(O o [[stage_in]], sampler s [[sampler(0)]], sampler u [[sampler(1)]], texture2d<float> a [[texture(1)]]) { return a.sample(s, o.t) * 0.5 + a.sample(u, o.t.yx) * 0.5; }\n";
    NSError *e = nil; id<MTLLibrary> lib = [d newLibraryWithSource:src options:nil error:&e]; if (!lib) { puts(e.description.UTF8String); return 1; }
    MTLRenderPipelineDescriptor *pd = [MTLRenderPipelineDescriptor new]; pd.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm; pd.vertexFunction = [lib newFunctionWithName:@"vs"];
    id<MTLRenderPipelineState> ps[5]; for (int i = 0; i < 5; i++) { pd.fragmentFunction = [lib newFunctionWithName:[NSString stringWithFormat:@"f%d", i]]; ps[i] = [d newRenderPipelineStateWithDescriptor:pd error:&e]; if (!ps[i]) { puts(e.description.UTF8String); return 1; } }
    id<MTLTexture> tx[6]; for (int i = 0; i < 6; i++) { MTLTextureDescriptor *t = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:5 + i height:4 + i mipmapped:NO];
        tx[i] = [d newTextureWithDescriptor:t]; uint32_t px[128]; for (int k = 0; k < 128; k++) px[k] = r(~0u) | 0xff000000u; [tx[i] replaceRegion:MTLRegionMake2D(0, 0, 5 + i, 4 + i) mipmapLevel:0 withBytes:px bytesPerRow:(5 + i) * 4]; }
    id<MTLSamplerState> sm[4]; for (int i = 0; i < 4; i++) { MTLSamplerDescriptor *s = [MTLSamplerDescriptor new]; s.minFilter = s.magFilter = i & 1 ? MTLSamplerMinMagFilterLinear : MTLSamplerMinMagFilterNearest;
        s.sAddressMode = s.tAddressMode = i & 2 ? MTLSamplerAddressModeMirrorRepeat : MTLSamplerAddressModeRepeat; sm[i] = [d newSamplerStateWithDescriptor:s]; }
    MTLTextureDescriptor *t = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:L height:L mipmapped:NO]; t.usage = MTLTextureUsageRenderTarget; t.storageMode = MTLStorageModePrivate;
    id<MTLTexture> alvo = [d newTextureWithDescriptor:t]; id<MTLBuffer> fora = [d newBufferWithLength:L * L * 4 options:MTLResourceStorageModeShared]; id<MTLCommandQueue> q = [d newCommandQueue];
    struct rusage_info_v4 a = {0}, b = {0}; unsigned long long soma = 1469598103934665603ull; double ins = 0;
    for (int volta = 0; volta < 4; volta++) {
        proc_pid_rusage(getpid(), RUSAGE_INFO_V4, (rusage_info_t *)&a);
        id<MTLCommandBuffer> cb = [q commandBuffer]; MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor new]; rp.colorAttachments[0].texture = alvo; rp.colorAttachments[0].loadAction = MTLLoadActionClear; rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> en = [cb renderCommandEncoderWithDescriptor:rp];
        [en setRenderPipelineState:ps[0]]; for (int k = 0; k < 2; k++) { [en setFragmentTexture:tx[k] atIndex:k]; [en setFragmentSamplerState:sm[k] atIndex:k]; }
        for (int i = 0; i < nd; i++) {
            for (uint32_t k = r(3); k; k--) switch (r(4)) { case 0: [en setRenderPipelineState:ps[r(5)]]; break; case 1: [en setFragmentTexture:tx[r(6)] atIndex:r(2)]; break; default: [en setFragmentSamplerState:sm[r(4)] atIndex:r(3)]; }
            float n = L / T, x = (i % (int)n) / n * 2 - 1, y = (i / (int)n % (int)n) / n * 2 - 1, qd[4] = { x, y, 2 / n, 2 / n }; [en setVertexBytes:qd length:16 atIndex:0];
            [en drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4]; }
        [en endEncoding]; id<MTLBlitCommandEncoder> bl = [cb blitCommandEncoder]; [bl copyFromTexture:alvo sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0, 0, 0) sourceSize:MTLSizeMake(L, L, 1) toBuffer:fora destinationOffset:0 destinationBytesPerRow:L * 4 destinationBytesPerImage:L * L * 4]; [bl endEncoding];
        [cb commit]; [cb waitUntilCompleted]; if (cb.error) { printf("erro %s\n", cb.error.description.UTF8String); return 1; }
        proc_pid_rusage(getpid(), RUSAGE_INFO_V4, (rusage_info_t *)&b); ins = (double)(b.ri_instructions - a.ri_instructions);
        const uint8_t *p = fora.contents; for (size_t k = 0; k < (size_t)L * L * 4; k++) { soma ^= p[k]; soma *= 1099511628211ull; } }
    printf("%d desenhos x 4: soma %016llx, %.0f instrucoes por desenho na ultima volta\n", nd, soma, ins / nd); return 0; } }
