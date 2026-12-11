/* RecompiOS guest runtime — support code for ahead-of-time translated x86-32.
 *
 * Guest memory is an ordinary heap allocation that is never executable.
 * Every load/store is bounds-checked; an out-of-range access, an
 * untranslated instruction or an unknown indirect branch raises a fault that
 * returns control to the host with the guest PC and a reason. There is no
 * fallback interpreter and no code generation at run time.
 */
#pragma once
#include <setjmp.h>
#include <stdint.h>
#include <string.h>

#ifdef __cplusplus
extern "C" {
#endif

#define RX_MEM_SIZE 0x01000000u   /* 16 MiB guest address space */
#define RX_STACK_TOP 0x00FF0000u
#define RX_RET_SENTINEL 0xFFFFFFF0u

typedef struct RxCtx {
    uint32_t eax, ecx, edx, ebx, esp, ebp, esi, edi;
    uint8_t *mem;
    uint32_t mem_size;
    uint32_t fault_pc;
    const char *fault_msg;
    uint32_t fault_addr;
    jmp_buf jb;
} RxCtx;

typedef struct RxSection {
    const char *name;
    uint32_t rva;
    const uint8_t *bytes;
    uint32_t raw_size;
    uint32_t virtual_size;
} RxSection;

typedef void (*RxFn)(RxCtx *c);

/* Host API */
int rx_ctx_init(RxCtx *c, const RxSection *secs, uint32_t nsecs, uint32_t image_base);
void rx_ctx_free(RxCtx *c);
/* Calls a translated cdecl function. Returns 0 on success, -1 on guest fault. */
int rx_call(RxCtx *c, RxFn fn, const uint32_t *args, int nargs, uint32_t *ret);
/* Checked host view of guest memory; NULL when the range is invalid. */
void *rx_guest_ptr(RxCtx *c, uint32_t addr, uint32_t size);

__attribute__((noreturn)) void rx_fault(RxCtx *c, uint32_t pc, uint32_t addr, const char *msg);

/* ---- helpers used by generated code ---- */
static inline int rx_parity(uint8_t v) { return !__builtin_parity(v); }

#define RX_CHECK(addr, n) \
    do { if (__builtin_expect((uint32_t)(addr) > RX_MEM_SIZE - (n), 0)) rx_fault(c, 0, (addr), "guest memory access out of range"); } while (0)

static inline uint32_t rx_ld32(RxCtx *c, uint8_t *M, uint32_t a) { uint32_t v; RX_CHECK(a, 4u); memcpy(&v, M + a, 4); return v; }
static inline uint32_t rx_ld16(RxCtx *c, uint8_t *M, uint32_t a) { uint16_t v; RX_CHECK(a, 2u); memcpy(&v, M + a, 2); return v; }
static inline uint32_t rx_ld8(RxCtx *c, uint8_t *M, uint32_t a) { RX_CHECK(a, 1u); return M[a]; }
static inline void rx_st32(RxCtx *c, uint8_t *M, uint32_t a, uint32_t v) { RX_CHECK(a, 4u); memcpy(M + a, &v, 4); }
static inline void rx_st16(RxCtx *c, uint8_t *M, uint32_t a, uint32_t v) { uint16_t x = (uint16_t)v; RX_CHECK(a, 2u); memcpy(M + a, &x, 2); }
static inline void rx_st8(RxCtx *c, uint8_t *M, uint32_t a, uint32_t v) { RX_CHECK(a, 1u); M[a] = (uint8_t)v; }

#define RX_LD32(a) rx_ld32(c, M, (a))
#define RX_LD16(a) rx_ld16(c, M, (a))
#define RX_LD8(a) rx_ld8(c, M, (a))
#define RX_ST32(a, v) rx_st32(c, M, (a), (uint32_t)(v))
#define RX_ST16(a, v) rx_st16(c, M, (a), (uint32_t)(v))
#define RX_ST8(a, v) rx_st8(c, M, (a), (uint32_t)(v))
#define RX_FAULT(pc, msg) rx_fault(c, (pc), 0, (msg))
#define RX_UNREACHABLE() rx_fault(c, 0, 0, "translated function ended without ret")

#define RX_LOCALS() \
    uint8_t *const M = c->mem; \
    uint32_t eax, ecx, edx, ebx, esp, ebp, esi, edi; \
    uint32_t a = 0, b = 0, r = 0, t = 0, n = 0; uint64_t w = 0; int64_t sw = 0; \
    int cf = 0, zf = 0, sf = 0, of = 0, pf = 0; \
    (void)M; (void)a; (void)b; (void)r; (void)t; (void)n; (void)w; (void)sw; \
    (void)cf; (void)zf; (void)sf; (void)of; (void)pf

#define RX_LOAD() do { eax = c->eax; ecx = c->ecx; edx = c->edx; ebx = c->ebx; \
    esp = c->esp; ebp = c->ebp; esi = c->esi; edi = c->edi; } while (0)
#define RX_SAVE() do { c->eax = eax; c->ecx = ecx; c->edx = edx; c->ebx = ebx; \
    c->esp = esp; c->ebp = ebp; c->esi = esi; c->edi = edi; } while (0)

#ifdef __cplusplus
}
#endif
