"""Generates the app icon: original artwork (dusk skyline, palms, overpass).
No third-party characters, logos or marks."""
import math, random, sys
import cairocffi as cairo

S = 1024
surf = cairo.ImageSurface(cairo.FORMAT_RGB24, S, S)
c = cairo.Context(surf)
rnd = random.Random(7)

# sky: warm sepia dusk
g = cairo.LinearGradient(0, 0, 0, S)
g.add_color_stop_rgb(0.0, 0.98, 0.80, 0.52)
g.add_color_stop_rgb(0.55, 0.96, 0.58, 0.28)
g.add_color_stop_rgb(1.0, 0.55, 0.24, 0.12)
c.set_source(g); c.paint()

# sun with soft halo
for r, a in ((330, 0.10), (250, 0.16), (190, 0.25)):
    c.set_source_rgba(1.0, 0.92, 0.70, a); c.arc(S * 0.62, S * 0.50, r, 0, 2 * math.pi); c.fill()
c.set_source_rgb(1.0, 0.93, 0.74); c.arc(S * 0.62, S * 0.50, 140, 0, 2 * math.pi); c.fill()

# far skyline (hazy)
def skyline(base, hmin, hmax, wmin, wmax, color, seed):
    r = random.Random(seed); x = -20
    c.set_source_rgba(*color)
    while x < S + 20:
        w = r.uniform(wmin, wmax); h = r.uniform(hmin, hmax)
        c.rectangle(x, base - h, w, h + S)
        if r.random() < 0.25:
            c.rectangle(x + w * 0.35, base - h - h * 0.25, w * 0.3, h * 0.25)
        x += w + r.uniform(2, 14)
    c.fill()
skyline(S * 0.66, 60, 230, 40, 90, (0.74, 0.40, 0.22, 0.55), 3)
skyline(S * 0.70, 40, 150, 50, 110, (0.52, 0.24, 0.14, 0.85), 11)

# overpass
c.set_source_rgb(0.30, 0.13, 0.08)
c.rectangle(0, S * 0.705, S, 34); c.fill()
for x in range(60, S, 190):
    c.rectangle(x, S * 0.705, 30, S * 0.3); c.fill()
c.set_source_rgb(0.42, 0.19, 0.11)
c.rectangle(0, S * 0.700, S, 8); c.fill()

# ground
c.set_source_rgb(0.20, 0.08, 0.05)
c.rectangle(0, S * 0.80, S, S); c.fill()

# palm silhouettes
def palm(x, base, h, lean, scale):
    c.set_source_rgb(0.16, 0.06, 0.04)
    top = (x + lean, base - h)
    c.move_to(x - 9 * scale, base)
    c.curve_to(x - 6 * scale, base - h * 0.5, top[0] - 8 * scale, top[1] + h * 0.3, top[0] - 4 * scale, top[1])
    c.line_to(top[0] + 4 * scale, top[1])
    c.curve_to(top[0] + 2 * scale, top[1] + h * 0.3, x + 6 * scale, base - h * 0.5, x + 9 * scale, base)
    c.close_path(); c.fill()
    c.set_line_cap(cairo.LINE_CAP_ROUND)
    for ang, length in ((-175, 1.0), (-150, 1.1), (-120, 0.9), (-90, 0.7), (-60, 0.9), (-30, 1.1), (-5, 1.0), (160, 0.8), (20, 0.8)):
        a = math.radians(ang)
        L = 135 * scale * length
        # frond rises then droops: control point above, end below the crown
        cx1, cy1 = top[0] + math.cos(a) * L * 0.55, top[1] + math.sin(a) * L * 0.55 - 35 * scale
        ex, ey = top[0] + math.cos(a) * L, top[1] + abs(math.sin(a)) * L * 0.15 + 55 * scale
        for k in range(14):
            t = k / 13
            px = (1 - t) ** 2 * top[0] + 2 * (1 - t) * t * cx1 + t * t * ex
            py = (1 - t) ** 2 * top[1] + 2 * (1 - t) * t * cy1 + t * t * ey
            dx = 2 * (1 - t) * (cx1 - top[0]) + 2 * t * (ex - cx1)
            dy = 2 * (1 - t) * (cy1 - top[1]) + 2 * t * (ey - cy1)
            n = math.hypot(dx, dy) or 1
            nx, ny = -dy / n, dx / n
            leaf = (1 - t) * 26 * scale + 4
            c.set_line_width(2.6 * scale + 2)
            c.move_to(px, py); c.line_to(px + nx * leaf + dx / n * leaf * 0.6, py + ny * leaf + dy / n * leaf * 0.6 + leaf * 0.5)
            c.move_to(px, py); c.line_to(px - nx * leaf + dx / n * leaf * 0.6, py - ny * leaf + dy / n * leaf * 0.6 + leaf * 0.5)
            c.stroke()
        c.set_line_width(7 * scale)
        c.move_to(*top); c.curve_to(cx1, cy1, cx1, cy1, ex, ey); c.stroke()
    c.arc(top[0], top[1] + 6 * scale, 14 * scale, 0, 2 * math.pi); c.fill()
palm(170, S * 0.86, 560, 40, 1.25)
palm(300, S * 0.88, 420, -30, 0.95)
palm(880, S * 0.90, 470, -50, 1.05)

# road with dashes
c.set_source_rgb(0.13, 0.06, 0.05)
c.move_to(S * 0.30, S); c.line_to(S * 0.50, S * 0.80); c.line_to(S * 0.56, S * 0.80); c.line_to(S * 0.86, S); c.close_path(); c.fill()
c.set_source_rgb(1.0, 0.80, 0.42)
for i in range(4):
    t0 = 0.10 + i * 0.24; t1 = t0 + 0.11
    def y(t): return S * 0.80 + S * 0.20 * t * t
    def xm(t): return S * 0.53 + (S * 0.58 - S * 0.53) * t
    def w(t): return 3 + 12 * t
    c.move_to(xm(t0) - w(t0), y(t0)); c.line_to(xm(t0) + w(t0), y(t0)); c.line_to(xm(t1) + w(t1), y(t1)); c.line_to(xm(t1) - w(t1), y(t1)); c.close_path(); c.fill()

# film grain + vignette for a warm printed feel
v = cairo.RadialGradient(S / 2, S / 2, S * 0.35, S / 2, S / 2, S * 0.75)
v.add_color_stop_rgba(0, 0, 0, 0, 0); v.add_color_stop_rgba(1, 0.12, 0.03, 0.0, 0.45)
c.set_source(v); c.paint()
for _ in range(9000):
    c.set_source_rgba(1, 0.9, 0.7, rnd.uniform(0.02, 0.06))
    c.rectangle(rnd.uniform(0, S), rnd.uniform(0, S), 1.5, 1.5); c.fill()
surf.write_to_png(sys.argv[1])
