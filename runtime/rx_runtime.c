#include "rx_runtime.h"
#include <stdlib.h>

int rx_ctx_init(RxCtx *c, const RxSection *secs, uint32_t nsecs, uint32_t image_base) {
    memset(c, 0, sizeof(*c));
    c->mem = (uint8_t *)calloc(1, RX_MEM_SIZE);
    if (!c->mem) return -1;
    c->mem_size = RX_MEM_SIZE;
    for (uint32_t i = 0; i < nsecs; i++) {
        uint64_t at = (uint64_t)image_base + secs[i].rva;
        if (at + secs[i].virtual_size > RX_STACK_TOP - 0x100000u) { rx_ctx_free(c); return -2; }
        memcpy(c->mem + at, secs[i].bytes, secs[i].raw_size);
    }
    c->esp = RX_STACK_TOP;
    c->ebp = 0;
    return 0;
}

void rx_ctx_free(RxCtx *c) {
    free(c->mem);
    c->mem = NULL;
}

void rx_fault(RxCtx *c, uint32_t pc, uint32_t addr, const char *msg) {
    c->fault_pc = pc;
    c->fault_addr = addr;
    c->fault_msg = msg;
    longjmp(c->jb, 1);
}

void *rx_guest_ptr(RxCtx *c, uint32_t addr, uint32_t size) {
    if (!c->mem || size > c->mem_size || addr > c->mem_size - size) return NULL;
    return c->mem + addr;
}

int rx_call(RxCtx *c, RxFn fn, const uint32_t *args, int nargs, uint32_t *ret) {
    volatile uint32_t sp0 = c->esp;
    if (setjmp(c->jb)) {
        c->esp = sp0;
        return -1;
    }
    c->fault_msg = NULL;
    uint32_t sp = sp0;
    for (int i = nargs - 1; i >= 0; i--) {
        sp -= 4;
        memcpy(c->mem + sp, &args[i], 4);
    }
    sp -= 4;
    uint32_t sentinel = RX_RET_SENTINEL;
    memcpy(c->mem + sp, &sentinel, 4);
    c->esp = sp;
    fn(c);
    if (c->esp != sp + 4) {
        c->esp = sp0;
        c->fault_msg = "stack imbalance after translated call";
        return -1;
    }
    c->esp = sp0;
    if (ret) *ret = c->eax;
    return 0;
}
