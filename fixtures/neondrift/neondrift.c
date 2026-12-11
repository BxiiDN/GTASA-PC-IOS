/*
 * Neon Drift — an original pipeline fixture for RecompiOS.
 *
 * This file is compiled twice:
 *   1. as a 32-bit Windows PE DLL (i686-pc-windows-msvc), which the
 *      x86lift tool translates ahead of time into portable C, and
 *   2. natively, as the reference implementation for differential tests.
 *
 * It is NOT Grand Theft Auto code and contains no third-party assets.
 * Integer/fixed-point only (16.16) so the guest binary uses only the
 * integer x86 subset the lifter supports today.
 */
#include <stdint.h>

#ifdef _WIN32
#define EXPORT __declspec(dllexport)
#else
#define EXPORT
#endif

#define FX(x) ((int32_t)((x) * 65536))
#define WORLD_W 640
#define WORLD_H 360
#define MAX_ROCKS 24
#define MAX_SHOTS 8
#define MAX_QUADS 64

/* Event bits returned by nd_tick (consumed by the host audio backend). */
#define EV_SHOT 1u
#define EV_HIT 2u
#define EV_CRASH 4u
#define EV_GAMEOVER 8u

typedef struct {
    int32_t x, y, vx, vy, size, alive;
} Body;

typedef struct {
    int32_t x, y, w, h;   /* pixels in world space */
    uint32_t rgba;
} Quad;

typedef struct {
    uint32_t magic;
    uint32_t rng;
    uint32_t frame;
    int32_t score;
    int32_t lives;
    int32_t best;
    int32_t cooldown;
    int32_t invuln;
    int32_t spawn_timer;
    int32_t over;
    Body ship;
    Body rocks[MAX_ROCKS];
    Body shots[MAX_SHOTS];
} State;

typedef struct {
    int32_t count;
    Quad quads[MAX_QUADS];
} DrawList;

static State g_state;
static DrawList g_draw;

static uint32_t rng_next(uint32_t *s) {
    uint32_t x = *s;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    *s = x;
    return x;
}

static int32_t clampi(int32_t v, int32_t lo, int32_t hi) {
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

static int32_t absi(int32_t v) { return v < 0 ? -v : v; }

static void zero_bytes(void *p, uint32_t n) {
    volatile uint8_t *b = (volatile uint8_t *)p;
    uint32_t i;
    for (i = 0; i < n; i++) b[i] = 0;
}

static int overlap(const Body *a, const Body *b) {
    int32_t dx = absi((a->x >> 16) - (b->x >> 16));
    int32_t dy = absi((a->y >> 16) - (b->y >> 16));
    int32_t r = (a->size + b->size) / 2;
    return dx < r && dy < r;
}

static void spawn_rock(State *s) {
    int i;
    for (i = 0; i < MAX_ROCKS; i++) {
        Body *r = &s->rocks[i];
        if (!r->alive) {
            uint32_t v = rng_next(&s->rng);
            r->alive = 1;
            r->size = 12 + (int32_t)(v % 28u);
            r->x = FX(WORLD_W + 20);
            r->y = (int32_t)((v >> 8) % (uint32_t)(WORLD_H - 40) + 20u) << 16;
            r->vx = -(FX(2) + (int32_t)((v >> 4) % 0x30000u) + s->score * 64);
            r->vy = (int32_t)((v >> 12) % 0x8000u) - 0x4000;
            return;
        }
    }
}

EXPORT void nd_init(uint32_t seed) {
    int32_t best = g_state.magic == 0x4E445231u ? g_state.best : 0;
    zero_bytes(&g_state, sizeof(g_state));
    g_state.magic = 0x4E445231u; /* 'NDR1' */
    g_state.rng = seed ? seed : 0x9E3779B9u;
    g_state.lives = 3;
    g_state.best = best;
    g_state.ship.alive = 1;
    g_state.ship.size = 18;
    g_state.ship.x = FX(80);
    g_state.ship.y = FX(WORLD_H / 2);
    g_state.spawn_timer = 30;
}

/* stick_x / stick_y: -127..127, buttons: bit0 fire, bit1 restart */
EXPORT uint32_t nd_tick(int32_t stick_x, int32_t stick_y, uint32_t buttons) {
    State *s = &g_state;
    uint32_t ev = 0;
    int i, j;

    if (s->over) {
        if (buttons & 2u) nd_init(s->rng);
        return 0;
    }
    s->frame++;

    stick_x = clampi(stick_x, -127, 127);
    stick_y = clampi(stick_y, -127, 127);
    s->ship.x = clampi(s->ship.x + stick_x * 1536, FX(16), FX(WORLD_W - 16));
    s->ship.y = clampi(s->ship.y + stick_y * 1536, FX(16), FX(WORLD_H - 16));

    if (s->cooldown > 0) s->cooldown--;
    if (s->invuln > 0) s->invuln--;
    if ((buttons & 1u) && s->cooldown == 0) {
        for (i = 0; i < MAX_SHOTS; i++) {
            Body *b = &s->shots[i];
            if (!b->alive) {
                b->alive = 1;
                b->size = 6;
                b->x = s->ship.x + FX(14);
                b->y = s->ship.y;
                b->vx = FX(9);
                b->vy = 0;
                s->cooldown = 8;
                ev |= EV_SHOT;
                break;
            }
        }
    }

    if (--s->spawn_timer <= 0) {
        spawn_rock(s);
        s->spawn_timer = clampi(34 - s->score / 6, 10, 34);
    }

    for (i = 0; i < MAX_SHOTS; i++) {
        Body *b = &s->shots[i];
        if (!b->alive) continue;
        b->x += b->vx;
        if (b->x > FX(WORLD_W + 10)) b->alive = 0;
    }

    for (i = 0; i < MAX_ROCKS; i++) {
        Body *r = &s->rocks[i];
        if (!r->alive) continue;
        r->x += r->vx;
        r->y += r->vy;
        if (r->y < FX(8) || r->y > FX(WORLD_H - 8)) r->vy = -r->vy;
        if (r->x < FX(-40)) { r->alive = 0; continue; }
        for (j = 0; j < MAX_SHOTS; j++) {
            Body *b = &s->shots[j];
            if (b->alive && overlap(r, b)) {
                b->alive = 0;
                r->alive = 0;
                s->score += 1 + r->size / 10;
                ev |= EV_HIT;
                break;
            }
        }
        if (r->alive && s->invuln == 0 && overlap(r, &s->ship)) {
            r->alive = 0;
            s->lives--;
            s->invuln = 90;
            ev |= EV_CRASH;
            if (s->lives <= 0) {
                s->over = 1;
                if (s->score > s->best) s->best = s->score;
                ev |= EV_GAMEOVER;
            }
        }
    }
    return ev;
}

static void push_quad(int32_t x, int32_t y, int32_t w, int32_t h, uint32_t rgba) {
    Quad *q;
    if (g_draw.count >= MAX_QUADS) return;
    q = &g_draw.quads[g_draw.count++];
    q->x = x; q->y = y; q->w = w; q->h = h; q->rgba = rgba;
}

/* Builds the draw list in guest memory and returns its guest address. */
EXPORT DrawList *nd_render(void) {
    State *s = &g_state;
    int i;
    g_draw.count = 0;
    /* lane markers scrolling left */
    for (i = 0; i < 8; i++) {
        int32_t x = (int32_t)((uint32_t)(i * 96) + 640u - (s->frame * 3u) % 640u) % 704 - 64;
        push_quad(x, WORLD_H / 2 - 1, 40, 2, 0x2A3A55FFu);
    }
    for (i = 0; i < MAX_ROCKS; i++) {
        Body *r = &s->rocks[i];
        if (r->alive)
            push_quad((r->x >> 16) - r->size / 2, (r->y >> 16) - r->size / 2,
                      r->size, r->size, 0xE0644BFFu);
    }
    for (i = 0; i < MAX_SHOTS; i++) {
        Body *b = &s->shots[i];
        if (b->alive) push_quad((b->x >> 16) - 6, (b->y >> 16) - 2, 12, 4, 0xF5E6A8FFu);
    }
    if (!s->over && ((s->invuln / 6) & 1) == 0)
        push_quad((s->ship.x >> 16) - 14, (s->ship.y >> 16) - 8, 28, 16, 0x4FD1C5FFu);
    /* lives */
    for (i = 0; i < s->lives; i++) push_quad(12 + i * 16, 12, 10, 10, 0x4FD1C5FFu);
    return &g_draw;
}

EXPORT State *nd_state(void) { return &g_state; }
EXPORT uint32_t nd_state_size(void) { return sizeof(State); }
EXPORT int32_t nd_score(void) { return g_state.score; }
EXPORT int32_t nd_best(void) { return g_state.best; }
EXPORT int32_t nd_lives(void) { return g_state.lives; }
EXPORT int32_t nd_over(void) { return g_state.over; }
