#include "nd_module.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "rx_runtime.h"
#include "neondrift_exports.h"

struct NDModule {
    RxCtx ctx;
    uint32_t state_size;
    char fault[160];
};

static int call0(NDModule *m, RxFn fn, const uint32_t *a, int n, uint32_t *r) {
    if (rx_call(&m->ctx, fn, a, n, r) != 0) {
        snprintf(m->fault, sizeof m->fault, "guest fault at 0x%08X (addr 0x%08X): %s",
                 m->ctx.fault_pc, m->ctx.fault_addr, m->ctx.fault_msg ? m->ctx.fault_msg : "unknown");
        return -1;
    }
    return 0;
}

NDModule *nd_module_create(uint32_t seed) {
    NDModule *m = (NDModule *)calloc(1, sizeof *m);
    if (!m) return NULL;
    if (rx_ctx_init(&m->ctx, neondrift_sections, neondrift_section_count, neondrift_image_base) != 0) {
        free(m);
        return NULL;
    }
    if (call0(m, neondrift_nd_state_size, NULL, 0, &m->state_size) != 0 || nd_module_reset(m, seed) != 0) {
        /* keep the module so the caller can read the fault text */
    }
    return m;
}

void nd_module_destroy(NDModule *m) {
    if (!m) return;
    rx_ctx_free(&m->ctx);
    free(m);
}

int nd_module_reset(NDModule *m, uint32_t seed) {
    uint32_t r;
    return call0(m, neondrift_nd_init, &seed, 1, &r);
}

int nd_module_tick(NDModule *m, int32_t sx, int32_t sy, uint32_t buttons, uint32_t *events) {
    uint32_t a[3] = {(uint32_t)sx, (uint32_t)sy, buttons}, r = 0;
    int rc = call0(m, neondrift_nd_tick, a, 3, &r);
    if (events) *events = rc == 0 ? r : 0;
    return rc;
}

int nd_module_render(NDModule *m, NDQuad *out, int32_t max_quads) {
    uint32_t addr;
    if (call0(m, neondrift_nd_render, NULL, 0, &addr) != 0) return -1;
    const int32_t *count = (const int32_t *)rx_guest_ptr(&m->ctx, addr, 4);
    if (!count || *count < 0 || *count > ND_MAX_QUADS) {
        snprintf(m->fault, sizeof m->fault, "invalid draw list at 0x%08X", addr);
        return -1;
    }
    int32_t n = *count < max_quads ? *count : max_quads;
    const void *q = rx_guest_ptr(&m->ctx, addr + 4, (uint32_t)n * (uint32_t)sizeof(NDQuad));
    if (!q) return -1;
    memcpy(out, q, (size_t)n * sizeof(NDQuad));
    return n;
}

int nd_module_stats(NDModule *m, NDStats *out) {
    uint32_t v[4];
    RxFn fns[4] = {neondrift_nd_score, neondrift_nd_best, neondrift_nd_lives, neondrift_nd_over};
    for (int i = 0; i < 4; i++)
        if (call0(m, fns[i], NULL, 0, &v[i]) != 0) return -1;
    out->score = (int32_t)v[0]; out->best = (int32_t)v[1]; out->lives = (int32_t)v[2]; out->over = (int32_t)v[3];
    return 0;
}

uint32_t nd_module_state_size(NDModule *m) { return m->state_size; }

int nd_module_save(NDModule *m, void *buf, uint32_t cap, uint32_t *written) {
    uint32_t addr;
    if (cap < m->state_size || call0(m, neondrift_nd_state, NULL, 0, &addr) != 0) return -1;
    const void *p = rx_guest_ptr(&m->ctx, addr, m->state_size);
    if (!p) return -1;
    memcpy(buf, p, m->state_size);
    *written = m->state_size;
    return 0;
}

int nd_module_load(NDModule *m, const void *buf, uint32_t size) {
    uint32_t addr;
    if (size != m->state_size || call0(m, neondrift_nd_state, NULL, 0, &addr) != 0) return -1;
    uint32_t magic;
    memcpy(&magic, buf, 4);
    if (magic != 0x4E445231u) {
        snprintf(m->fault, sizeof m->fault, "save rejected: bad magic");
        return -1;
    }
    void *p = rx_guest_ptr(&m->ctx, addr, m->state_size);
    if (!p) return -1;
    memcpy(p, buf, size);
    return 0;
}

const char *nd_module_fault(NDModule *m) { return m->fault[0] ? m->fault : NULL; }
uint32_t nd_module_fault_pc(NDModule *m) { return m->ctx.fault_pc; }

const char *nd_module_build_info(void) {
    return "neondrift.dll (i686 PE) -> x86lift AOT C -> clang " __clang_version__;
}
