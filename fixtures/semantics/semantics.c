/* Instruction-semantics fixture for x86lift. Plain C, compiled to an i686 PE
 * and natively; each export is compared on many random inputs. */
#include <stdint.h>
#ifdef _WIN32
#define EXPORT __declspec(dllexport)
#else
#define EXPORT
#endif

EXPORT uint32_t s_add64(uint32_t a, uint32_t b) { uint64_t x = ((uint64_t)a << 32 | b) + ((uint64_t)b << 32 | a); return (uint32_t)(x >> 32) ^ (uint32_t)x; }
EXPORT uint32_t s_sub64(uint32_t a, uint32_t b) { uint64_t x = ((uint64_t)a << 32 | b) - ((uint64_t)b << 32 | a); return (uint32_t)(x >> 32) + (uint32_t)x * 3u; }
EXPORT uint32_t s_mul64(uint32_t a, uint32_t b) { uint64_t x = (uint64_t)a * b; return (uint32_t)(x >> 32) ^ (uint32_t)x; }
EXPORT uint32_t s_smul64(uint32_t a, uint32_t b) { int64_t x = (int64_t)(int32_t)a * (int32_t)b; return (uint32_t)((uint64_t)x >> 32) - (uint32_t)x; }
EXPORT uint32_t s_udiv(uint32_t a, uint32_t b) { b |= 1u; return a / b + (a % b) * 7u; }
EXPORT uint32_t s_sdiv(uint32_t a, uint32_t b) { int32_t x = (int32_t)a, y = (int32_t)(b | 1u); if (x == INT32_MIN) x++; return (uint32_t)(x / y) ^ (uint32_t)(x % y); }
EXPORT uint32_t s_shifts(uint32_t a, uint32_t b) { uint32_t n = b & 31u; return (a << n) ^ (a >> n) ^ (uint32_t)((int32_t)a >> n); }
EXPORT uint32_t s_rot(uint32_t a, uint32_t b) { uint32_t n = b & 31u; return ((a << n) | (a >> ((32u - n) & 31u))) + ((a >> n) | (a << ((32u - n) & 31u))); }
EXPORT uint32_t s_cmp(uint32_t a, uint32_t b) {
    int32_t x = (int32_t)a, y = (int32_t)b; uint32_t r = 0;
    r |= (a < b) << 0; r |= (a <= b) << 1; r |= (a > b) << 2; r |= (a >= b) << 3;
    r |= (x < y) << 4; r |= (x <= y) << 5; r |= (x > y) << 6; r |= (x >= y) << 7;
    r |= (a == b) << 8; r |= (a != b) << 9; r |= ((int32_t)(a - b) < 0) << 10;
    return r;
}
EXPORT uint32_t s_bytes(uint32_t a, uint32_t b) {
    uint8_t x = (uint8_t)a, y = (uint8_t)(a >> 8), z = (uint8_t)b;
    int8_t sx = (int8_t)b; int16_t h = (int16_t)(a >> 16);
    uint16_t u = (uint16_t)(b >> 7);
    return ((uint32_t)(uint8_t)(x + y) | (uint32_t)(uint8_t)(y * z) << 8) ^ ((uint32_t)(int32_t)sx * 3u) ^ (uint32_t)(int32_t)h ^ (uint32_t)(uint16_t)(u * 3u + h);
}
EXPORT uint32_t s_abs_minmax(uint32_t a, uint32_t b) {
    int32_t x = (int32_t)a, y = (int32_t)b;
    int32_t ax = x < 0 ? -x : x; int32_t mn = x < y ? x : y; int32_t mx = x > y ? x : y;
    return (uint32_t)ax ^ (uint32_t)mn * 5u ^ (uint32_t)mx * 11u;
}
static volatile uint8_t g_buf[256];
EXPORT uint32_t s_memloop(uint32_t a, uint32_t b) {
    uint32_t i, h = 2166136261u;
    for (i = 0; i < 256; i++) g_buf[i] = (uint8_t)(a + i * b);
    for (i = 0; i < 256; i++) h = (h ^ g_buf[(i * 7u) & 255u]) * 16777619u;
    return h;
}
EXPORT uint32_t s_shift64(uint32_t a, uint32_t b) { uint64_t x = (uint64_t)a << 32 | b; uint32_t n = b & 63u; return (uint32_t)(x << n) ^ (uint32_t)((x >> n) >> 1) ^ (uint32_t)((int64_t)x >> (n & 31u)); }
