// Issue 21: a texture over an IOSurface that is made and freed between two submissions, while an earlier one still runs.
// The import's destruction waits for the GPU; the surface's pages must outlive it, or the next execbuffer (whose list
// names every imported memory) gets EFAULT, the queue is lost and, in WindowServer, the session ends.
//   solta-superficie [rounds] [surfaces per round] [surface|bytes|own] : prints how many rounds failed and the first error
// 30 surfaces a round go past the plugin's keep of 24 (xe-live bit 2097152). "bytes" does the same with
// newBufferWithBytesNoCopy: and a deallocator that unmaps the pages; "own" has no deallocator and unmaps them itself.
#import <Metal/Metal.h>
#import <IOSurface/IOSurface.h>
#include <stdio.h>
#include <sys/mman.h>
static _Atomic int made, back;
static IOSurfaceRef surf(int w, int h) {
    NSDictionary *d = @{ (id)kIOSurfaceWidth: @(w), (id)kIOSurfaceHeight: @(h), (id)kIOSurfaceBytesPerElement: @4,
                         (id)kIOSurfaceBytesPerRow: @(((w * 4) + 255) & ~255), (id)kIOSurfacePixelFormat: @((uint32_t)'BGRA') };
    return IOSurfaceCreate((CFDictionaryRef)d);
}
int main(int argc, char **argv) { @autoreleasepool {
    const int rounds = argc > 1 ? atoi(argv[1]) : 40, per = argc > 2 ? atoi(argv[2]) : 4, own = argc > 3 && argv[3][0] == 'o', bytes = own || (argc > 3 && argv[3][0] == 'b'); int bad = 0, first = -1; NSString *why = nil;
    id<MTLDevice> dev = nil;
    for (id<MTLDevice> d in MTLCopyAllDevices()) if (d.isLowPower || [d.name containsString:@"Intel"] || [d.name containsString:@"UHD"]) dev = d;
    if (!dev) dev = MTLCreateSystemDefaultDevice();
    printf("gpu: %s\n", dev.name.UTF8String);
    id<MTLCommandQueue> q = [dev newCommandQueue];
    NSError *e = nil;
    id<MTLLibrary> lib = [dev newLibraryWithSource:@"#include <metal_stdlib>\nusing namespace metal; kernel void k(device uint *b [[buffer(0)]], uint i [[thread_position_in_grid]]) { uint x = i; for (uint n = 0; n < 6000; n++) x = x * 1664525u + 1013904223u; b[i] = x; }" options:nil error:&e];
    id<MTLComputePipelineState> ps = lib ? [dev newComputePipelineStateWithFunction:[lib newFunctionWithName:@"k"] error:&e] : nil;
    if (!ps) { printf("shader: %s\n", e.description.UTF8String); return 2; }
    id<MTLBuffer> b = [dev newBufferWithLength:1 << 20 options:MTLResourceStorageModePrivate], c = [dev newBufferWithLength:4096 options:MTLResourceStorageModeShared];
    for (int r = 0; r < rounds; r++) @autoreleasepool {
        id<MTLCommandBuffer> a = [q commandBuffer];                      // keeps the GPU busy for some ms
        id<MTLComputeCommandEncoder> k = [a computeCommandEncoder];
        [k setComputePipelineState:ps]; [k setBuffer:b offset:0 atIndex:0];
        [k dispatchThreads:MTLSizeMake(1 << 18, 1, 1) threadsPerThreadgroup:MTLSizeMake(ps.threadExecutionWidth, 1, 1)]; [k endEncoding];
        [a commit]; [a waitUntilScheduled];
        for (int i = 0; i < per; i++) @autoreleasepool {
            if (bytes) {
                const size_t n = (size_t)(64 + 16 * i) << 10; void *p = mmap(NULL, n, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0); memset(p, 1, n);
                id<MTLBuffer> h = [dev newBufferWithBytesNoCopy:p length:n options:MTLResourceStorageModeShared deallocator:own ? nil : ^(void *q2, NSUInteger l) { if (q2 && !munmap(q2, l)) back++; }];
                made++;
                if (!h) printf("no buffer\n");
                h = nil; if (own && !munmap(p, n)) back++;
                continue;
            }
            IOSurfaceRef s = surf(1000 + 16 * i, 700);
            MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:IOSurfaceGetWidth(s) height:IOSurfaceGetHeight(s) mipmapped:NO];
            td.usage = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget;
            id<MTLTexture> t = [dev newTextureWithDescriptor:td iosurface:s plane:0];
            if (!t) printf("no texture\n");
            t = nil; CFRelease(s);
        }
        id<MTLCommandBuffer> z = [q commandBuffer];
        id<MTLBlitCommandEncoder> l = [z blitCommandEncoder]; [l fillBuffer:c range:NSMakeRange(0, 4096) value:r & 0xff]; [l endEncoding];
        [z commit]; [z waitUntilCompleted]; [a waitUntilCompleted];
        const int ok = z.status == MTLCommandBufferStatusCompleted && ((uint8_t *)c.contents)[99] == (r & 0xff);
        if (!ok) { bad++; if (first < 0) { first = r; why = z.error.description ?: @"wrong bytes"; } }
    }
    if (bytes) { usleep(200000); printf("pages given back %d of %d\n", back, made); }
    printf("rounds %d, failed %d, first at %d %s\n", rounds, bad, first, why.UTF8String ?: "");
    return bad != 0;
} }
