// Um envio posto na fila (enqueue) e abandonado sem commit nao pode prender o de tras; e, com varios fios enviando na mesma fila e em filas
// diferentes, todos terminam, na ordem, com o conteudo certo. Mede tambem quanto demora soltar um envio ja terminado (o dealloc).
//   clang -fobjc-arc -O2 -framework Metal -framework Foundation g15/medir/fila-solta.m -o out/fila-solta
//   NVMTL_PROCESS_ENV=1 PLUGIN=<binario> DYLD_INSERT_LIBRARIES=out/usa-plugin.dylib out/fila-solta [voltas=300] [fios=6]
#import <Metal/Metal.h>
#include <stdatomic.h>
#include <pthread.h>
static id<MTLDevice> d; static id<MTLCommandQueue> junta; static int N; static _Atomic long presos, trocados, soltos; static _Atomic uint64_t ns, pior;
static void enche(id<MTLCommandBuffer> cb, id<MTLBuffer> b, uint8_t v) { id<MTLBlitCommandEncoder> e = [cb blitCommandEncoder]; [e fillBuffer:b range:NSMakeRange(0, 4096) value:v]; [e endEncoding]; }
static BOOL espera(id<MTLCommandBuffer> cb) { for (int i = 0; i < 40000 && cb.status < MTLCommandBufferStatusCompleted; i++) usleep(50); return cb.status == MTLCommandBufferStatusCompleted; }
static void *fio(void *a) { const int k = (int)(intptr_t)a; id<MTLCommandQueue> minha = [d newCommandQueue]; id<MTLBuffer> b = [d newBufferWithLength:4096 options:MTLResourceStorageModeShared]; const uint8_t *m = b.contents;
    for (int i = 0; i < N; i++) @autoreleasepool { id<MTLCommandQueue> q = i & 1 ? junta : minha; const uint8_t v = (uint8_t)(i * 5 + k + 1);
        id<MTLCommandBuffer> x, y, z; @autoreleasepool { x = [q commandBuffer]; y = [q commandBuffer]; z = [q commandBuffer]; }
        [x enqueue]; [y enqueue]; enche(y, b, (uint8_t)(v ^ 0xff)); enche(z, b, v); if (i % 3 == 0) enche(x, b, 0x55);
        [y commit]; [z commit]; x = nil; atomic_fetch_add(&soltos, 1);   // x nunca foi enviado
        if (!espera(z)) { atomic_fetch_add(&presos, 1); return NULL; }
        if (y.status != MTLCommandBufferStatusCompleted) atomic_fetch_add(&trocados, 1);
        for (int j = 0; j < 4096; j += 511) if (m[j] != v) { atomic_fetch_add(&trocados, 1); break; }
        y = nil; const uint64_t t = clock_gettime_nsec_np(CLOCK_UPTIME_RAW); z = nil; const uint64_t u = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - t; atomic_fetch_add(&ns, u); if (u > pior) pior = u; }
    return NULL; }
int main(int ac, char **av) { @autoreleasepool { N = ac > 1 ? atoi(av[1]) : 300; const int f = ac > 2 ? MIN(atoi(av[2]), 16) : 6;
    for (id<MTLDevice> x in MTLCopyAllDevices()) if ([x.name containsString:@"Intel"]) d = x; junta = [d newCommandQueue]; pthread_t t[16];
    for (int i = 0; i < f; i++) pthread_create(&t[i], NULL, fio, (void *)(intptr_t)i); for (int i = 0; i < f; i++) pthread_join(t[i], NULL);
    printf("%d fios, %d voltas: abandonados %ld, presos %ld, trocados %ld | soltar um envio: %.2f us em media, pior %.0f us\n", f, N, soltos, presos, trocados, (double)ns / 1e3 / MAX(1, f * N), (double)pior / 1e3); return presos || trocados; } }
