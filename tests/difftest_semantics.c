/* Per-function differential test for x86lift instruction semantics. */
#include <stdio.h>
#include <stdlib.h>
#include "../fixtures/semantics/semantics.c"
#include "../generated/semantics/semantics_exports.h"

typedef uint32_t (*NativeFn)(uint32_t, uint32_t);
struct Case { const char *name; NativeFn native; RxFn lifted; };

int main(void) {
    const struct Case cases[] = {
        {"add64", s_add64, semantics_s_add64}, {"sub64", s_sub64, semantics_s_sub64},
        {"mul64", s_mul64, semantics_s_mul64}, {"smul64", s_smul64, semantics_s_smul64},
        {"udiv", s_udiv, semantics_s_udiv}, {"sdiv", s_sdiv, semantics_s_sdiv},
        {"shifts", s_shifts, semantics_s_shifts}, {"rot", s_rot, semantics_s_rot},
        {"cmp", s_cmp, semantics_s_cmp}, {"bytes", s_bytes, semantics_s_bytes},
        {"abs_minmax", s_abs_minmax, semantics_s_abs_minmax}, {"memloop", s_memloop, semantics_s_memloop},
        {"shift64", s_shift64, semantics_s_shift64},
    };
    const uint32_t edge[] = {0u, 1u, 2u, 31u, 32u, 63u, 0x7FFFFFFFu, 0x80000000u, 0x80000001u, 0xFFFFFFFFu, 0xFFFFFFFEu, 0x8000u, 0xFFu, 0x100u};
    RxCtx c;
    if (rx_ctx_init(&c, semantics_sections, semantics_section_count, semantics_image_base)) return 1;
    int failed = 0;
    for (size_t k = 0; k < sizeof cases / sizeof *cases; k++) {
        uint32_t x = 0x9E3779B9u ^ (uint32_t)k, n = 0;
        for (int i = 0; i < 20000 + 196; i++) {
            uint32_t a, b;
            if (i < 196) { a = edge[i % 14]; b = edge[i / 14]; }
            else { x ^= x << 13; x ^= x >> 17; x ^= x << 5; a = x; x ^= x << 13; x ^= x >> 17; x ^= x << 5; b = x; }
            uint32_t args[2] = {a, b}, got;
            if (rx_call(&c, cases[k].lifted, args, 2, &got)) { printf("FAULT %s: %s\n", cases[k].name, c.fault_msg); failed = 1; break; }
            uint32_t want = cases[k].native(a, b);
            if (got != want) { printf("FAIL %-10s a=0x%08x b=0x%08x native=0x%08x lifted=0x%08x\n", cases[k].name, a, b, want, got); failed = 1; break; }
            n++;
        }
        if (n == 20196) printf("ok   %-10s %u inputs\n", cases[k].name, n);
    }
    rx_ctx_free(&c);
    puts(failed ? "SEMANTICS FAIL" : "SEMANTICS PASS");
    return failed;
}
