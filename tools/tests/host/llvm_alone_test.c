// Opens libraries in the order given and counts the pointers of one LLVM that end in the other.
//   llvm_alone_test <our libLLVM> <Apple's> <1: Apple's first, 0: ours first>       says "<ours to Apple's> <Apple's to ours>"
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
extern const struct mach_header *dyld_image_header_containing_address(const void *);
static const struct mach_header_64 *find(const char *path, intptr_t *slide) {
    for (uint32_t i = 0; i < _dyld_image_count(); i++) if (!strcmp(_dyld_get_image_name(i), path)) { *slide = _dyld_get_image_vmaddr_slide(i); return (const void *)_dyld_get_image_header(i); }
    fprintf(stderr, "%s is not loaded\n", path); exit(2);
}
static long into(const struct mach_header_64 *h, intptr_t slide, const void *other) {
    const struct load_command *c = (const void *)(h + 1); long n = 0;
    for (uint32_t i = 0; i < h->ncmds; i++, c = (const void *)((const char *)c + c->cmdsize)) {
        if (c->cmd != LC_SEGMENT_64) continue;
        const struct segment_command_64 *s = (const void *)c; const struct section_64 *x = (const void *)(s + 1);
        for (uint32_t j = 0; j < s->nsects; j++) {
            const char *q = x[j].sectname;
            if (strcmp(q, "__got") && strcmp(q, "__la_symbol_ptr") && strcmp(q, "__const") && strcmp(q, "__data")) continue;
            if (!strcmp(x[j].segname, "__TEXT")) continue;
            for (uint64_t a = x[j].addr + slide; a + 8 <= x[j].addr + slide + x[j].size; a += 8) {
                const void *p = *(void *const *)a;
                if ((uintptr_t)p < 0x100000000ull || (uintptr_t)p >> 47 || dyld_image_header_containing_address(p) != other) continue;
                Dl_info d; n += dladdr(p, &d) && d.dli_saddr == p; } } }   // the start of a symbol: LLVM's instruction tables hold numbers that look like addresses
    return n;
}
int main(int argc, char **argv) {
    if (argc < 4) return 2;
    for (int i = 0; i < 2; i++) if (!dlopen(argv[(i ^ atoi(argv[3])) ? 2 : 1], RTLD_NOW | RTLD_LOCAL)) { fprintf(stderr, "%s\n", dlerror()); return 2; }
    intptr_t so, sa; const struct mach_header_64 *o = find(argv[1], &so), *a = find(argv[2], &sa);
    printf("%ld %ld\n", into(o, so, a), into(a, sa, o)); return 0;
}
