/* Host-side C API for the translated Neon Drift module (x86 PE -> AOT C).
 * Swift talks only to this header; guest faults are returned as errors. */
#pragma once
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct NDModule NDModule;

typedef struct NDQuad {
    int32_t x, y, w, h;
    uint32_t rgba;
} NDQuad;

typedef struct NDStats {
    int32_t score, best, lives, over;
} NDStats;

#define ND_WORLD_W 640
#define ND_WORLD_H 360
#define ND_MAX_QUADS 64

NDModule *nd_module_create(uint32_t seed);
void nd_module_destroy(NDModule *m);
/* 0 on success, -1 on guest fault (see nd_module_fault). */
int nd_module_reset(NDModule *m, uint32_t seed);
int nd_module_tick(NDModule *m, int32_t stick_x, int32_t stick_y, uint32_t buttons, uint32_t *events);
int nd_module_render(NDModule *m, NDQuad *out, int32_t max_quads);
int nd_module_stats(NDModule *m, NDStats *out);
/* Snapshot of the guest game state (not the whole guest memory). */
uint32_t nd_module_state_size(NDModule *m);
int nd_module_save(NDModule *m, void *buf, uint32_t cap, uint32_t *written);
int nd_module_load(NDModule *m, const void *buf, uint32_t size);
const char *nd_module_fault(NDModule *m);
uint32_t nd_module_fault_pc(NDModule *m);
const char *nd_module_build_info(void);

#ifdef __cplusplus
}
#endif
