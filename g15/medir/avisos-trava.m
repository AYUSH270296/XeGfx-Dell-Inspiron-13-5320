// The app's handlers and the commit that waits for the GPU (issue 33, Roblox): an app may hold a lock around -commit that its own scheduled or
// completed handler takes, so commit must not wait for handlers. waitUntilScheduled and waitUntilCompleted do, as Apple documents. And what commit
// waits for stays: an IOSurface drawn by the GPU is whole when it is read with the CPU right after commit. NVMTL_READER_WAITS=0 is the plain wait.
//   clang -fobjc-arc -O2 -framework Foundation -framework Metal -framework IOSurface g15/medir/avisos-trava.m -o out/avisos-trava
//   NVMTL_PROCESS_ENV=1 NVMTL_READER_WAITS=0 out/avisos-trava        another plugin: PLUGIN=<binary> DYLD_INSERT_LIBRARIES=out/usa-plugin.dylib
#import <Foundation/Foundation.h>
#import <IOSurface/IOSurface.h>
#import <Metal/Metal.h>
#include <dlfcn.h>
#include <pthread.h>
#include <signal.h>
#include <unistd.h>
static const char *now = "?"; static int bad;
static void late(int s) { (void)s; dprintf(1, "STUCK: %s\n", now); _exit(3); }
static void ok(const char *what, int good) { printf("%s %s\n", good ? "ok   " : "WRONG", what); bad += !good; }
enum { W = 1920, H = 1080, N = 40 };
static id<MTLCommandBuffer> pass(id<MTLCommandQueue> q, id<MTLTexture> t, double v) { id<MTLCommandBuffer> c = [q commandBuffer]; MTLRenderPassDescriptor *d = [MTLRenderPassDescriptor renderPassDescriptor];
	d.colorAttachments[0].texture = t; d.colorAttachments[0].loadAction = MTLLoadActionClear; d.colorAttachments[0].storeAction = MTLStoreActionStore; d.colorAttachments[0].clearColor = MTLClearColorMake(v, v, v, 1);
	[[c renderCommandEncoderWithDescriptor:d] endEncoding]; return c; }
int main(void) { @autoreleasepool { id<MTLDevice> d = MTLCreateSystemDefaultDevice(); if (!d) return puts("no device"), 1;
	Dl_info i; dladdr((__bridge void *)[d class], &i); printf("%s, %s\n", d.name.UTF8String, i.dli_fname); id<MTLCommandQueue> q = [d newCommandQueue]; signal(SIGALRM, late);
	MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:W height:H mipmapped:NO]; td.usage = MTLTextureUsageRenderTarget; td.storageMode = MTLStorageModePrivate;
	id<MTLTexture> t = [d newTextureWithDescriptor:td]; IOSurfaceRef s = IOSurfaceCreate((__bridge CFDictionaryRef)@{ (id)kIOSurfaceWidth: @(W), (id)kIOSurfaceHeight: @(H), (id)kIOSurfaceBytesPerElement: @4, (id)kIOSurfacePixelFormat: @((uint32_t)'BGRA') });
	td.storageMode = MTLStorageModeShared; id<MTLTexture> ts = [d newTextureWithDescriptor:td iosurface:s plane:0];
	__block pthread_mutex_t m = PTHREAD_MUTEX_INITIALIZER; pthread_mutex_t *l = &m; __block _Atomic int ran = 0;
	for (int k = 0; k < 4; k++) { static const char *w[] = { "commit with a lock the scheduled handler takes", "commit with a lock the completed handler takes", "the same, drawing on an IOSurface: scheduled", "the same, drawing on an IOSurface: completed" };
		now = w[k]; alarm(5); ran = 0; id<MTLCommandBuffer> c = nil; for (int n = 0; n < N; n++) { c = pass(q, k & 2 ? ts : t, .5); MTLCommandBufferHandler h = ^(id<MTLCommandBuffer> b) { (void)b; pthread_mutex_lock(l); ran++; pthread_mutex_unlock(l); };
			if (k & 1) [c addCompletedHandler:h]; else [c addScheduledHandler:h]; pthread_mutex_lock(l); [c commit]; pthread_mutex_unlock(l); }
		[c waitUntilCompleted]; if (!(k & 1)) [c waitUntilScheduled]; alarm(0); ok(w[k], ran == N); }
	now = "the waits"; alarm(20); int e[3] = { 0 };
	for (int n = 0; n < N; n++) { __block _Atomic int a = 0, b = 0; id<MTLCommandBuffer> c = pass(q, t, 0); [c addScheduledHandler:^(id<MTLCommandBuffer> x) { (void)x; usleep(3000); a = 1; }]; [c addCompletedHandler:^(id<MTLCommandBuffer> x) { (void)x; usleep(3000); b = 1; }];
		[c commit]; [c waitUntilScheduled]; e[0] += !a; [c waitUntilCompleted]; e[1] += !b;
		const int v = 40 + n * 5; c = pass(q, ts, v / 255.); [c commit]; IOSurfaceLock(s, kIOSurfaceLockReadOnly, NULL); const uint8_t *p = IOSurfaceGetBaseAddress(s); const size_t r = IOSurfaceGetBytesPerRow(s); int w = 0;
		for (int y = H - 1; y >= 0; y -= 7) for (int x = 0; x < W; x += 13) w += p[(size_t)y * r + (size_t)x * 4] != v; e[2] += w > 0; IOSurfaceUnlock(s, kIOSurfaceLockReadOnly, NULL); }
	alarm(0); ok("waitUntilScheduled comes after the scheduled handler", !e[0]); ok("waitUntilCompleted comes after the completed handler", !e[1]); ok("an IOSurface read right after commit is whole", !e[2]);
	return bad != 0; } }
