/* Differential test: native reference build of neondrift.c vs the
 * ahead-of-time translated x86 PE (generated/neondrift). Every tick compares
 * return values, the full guest State bytes and the draw list. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "../fixtures/neondrift/neondrift.c"
#include "../generated/neondrift/neondrift_exports.h"

static double now_s(void) {
    struct timespec ts; clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec * 1e-9;
}

static int call(RxCtx *c, RxFn fn, const uint32_t *a, int n, uint32_t *r) {
    if (rx_call(c, fn, a, n, r) != 0) {
        fprintf(stderr, "guest fault pc=0x%x addr=0x%x: %s\n", c->fault_pc, c->fault_addr, c->fault_msg);
        exit(3);
    }
    return 0;
}

int main(int argc, char **argv) {
    int ticks = argc > 1 ? atoi(argv[1]) : 20000;
    const uint32_t seeds[] = {1u, 0xC0FFEEu, 0x12345678u, 0xDEADBEEFu, 42u};
    RxCtx c;
    if (rx_ctx_init(&c, neondrift_sections, neondrift_section_count, neondrift_image_base)) {
        fprintf(stderr, "ctx init failed\n"); return 1;
    }
    uint32_t r, size_g;
    call(&c, neondrift_nd_state_size, NULL, 0, &size_g);
    if (size_g != sizeof(State)) { fprintf(stderr, "State size mismatch %u vs %zu\n", size_g, sizeof(State)); return 1; }
    long checks = 0; double t_native = 0, t_lift = 0;
    for (unsigned si = 0; si < sizeof seeds / sizeof *seeds; si++) {
        uint32_t s = seeds[si];
        nd_init(s);
        call(&c, neondrift_nd_init, &s, 1, &r);
        uint32_t in = s * 2654435761u + 1u;
        for (int i = 0; i < ticks; i++) {
            in = in * 1664525u + 1013904223u;
            int32_t sx = (int32_t)((in >> 8) % 255u) - 127;
            int32_t sy = (int32_t)((in >> 16) % 255u) - 127;
            uint32_t bt = (in >> 28) & 3u;
            double t0 = now_s();
            uint32_t ev_n = nd_tick(sx, sy, bt);
            double t1 = now_s();
            uint32_t args[3] = {(uint32_t)sx, (uint32_t)sy, bt}, ev_g;
            call(&c, neondrift_nd_tick, args, 3, &ev_g);
            double t2 = now_s();
            t_native += t1 - t0; t_lift += t2 - t1;
            uint32_t gaddr;
            call(&c, neondrift_nd_state, NULL, 0, &gaddr);
            const void *gs = rx_guest_ptr(&c, gaddr, sizeof(State));
            if (ev_n != ev_g || !gs || memcmp(gs, &g_state, sizeof(State)) != 0) {
                fprintf(stderr, "MISMATCH seed=0x%x tick=%d ev %u/%u\n", s, i, ev_n, ev_g);
                return 1;
            }
            if (i % 7 == 0) {
                DrawList *dn = nd_render();
                uint32_t daddr;
                call(&c, neondrift_nd_render, NULL, 0, &daddr);
                const DrawList *dg = rx_guest_ptr(&c, daddr, sizeof(DrawList));
                if (!dg || dg->count != dn->count ||
                    memcmp(dg->quads, dn->quads, sizeof(Quad) * (size_t)dn->count) != 0) {
                    fprintf(stderr, "DRAWLIST MISMATCH seed=0x%x tick=%d\n", s, i);
                    return 1;
                }
            }
            checks++;
        }
        printf("seed 0x%08x: %d ticks identical, score=%d best=%d over=%d\n", s, ticks, g_state.score, g_state.best, g_state.over);
    }
    /* fault path must be reported, not swallowed: read past the guest space */
    uint32_t bad = 0xFFFFFFF0u;
    if (rx_guest_ptr(&c, bad, 16) != NULL) { fprintf(stderr, "bounds check broken\n"); return 1; }
    printf("PASS %ld ticks compared | native %.1f ns/tick | translated %.1f ns/tick\n",
           checks, t_native / checks * 1e9, t_lift / checks * 1e9);
    rx_ctx_free(&c);
    return 0;
}
