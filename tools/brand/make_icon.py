"""Generates the app icon (original artwork, no third-party marks)."""
import math, sys
import cairocffi as cairo

S = 1024
surf = cairo.ImageSurface(cairo.FORMAT_RGB24, S, S)
c = cairo.Context(surf)
g = cairo.LinearGradient(0, 0, 0, S)
g.add_color_stop_rgb(0, 0.055, 0.06, 0.09)
g.add_color_stop_rgb(1, 0.10, 0.075, 0.07)
c.set_source(g); c.paint()
# sun: setting disc with horizontal cut bands
cx, cy, r = S / 2, S * 0.50, S * 0.27
sun = cairo.LinearGradient(0, cy - r, 0, cy + r)
sun.add_color_stop_rgb(0, 0.99, 0.78, 0.40)
sun.add_color_stop_rgb(1, 0.93, 0.42, 0.22)
c.save()
c.rectangle(0, 0, S, cy + S * 0.02); c.clip()
c.arc(cx, cy, r, 0, 2 * math.pi); c.set_source(sun); c.fill()
c.restore()
c.set_source_rgb(0.055, 0.06, 0.09)
for i, h in enumerate([10, 14, 19, 25]):
    y = cy - r * 0.55 + i * r * 0.17
    c.rectangle(cx - r, y, 2 * r, h * 1.0); c.fill()
# road converging to the horizon
c.set_source_rgb(0.16, 0.15, 0.17)
c.move_to(S * 0.12, S); c.line_to(cx - S * 0.02, cy + S * 0.02); c.line_to(cx + S * 0.02, cy + S * 0.02); c.line_to(S * 0.88, S); c.close_path(); c.fill()
c.set_source_rgb(0.99, 0.80, 0.45)
for i in range(5):
    t0 = 0.08 + i * 0.19; t1 = t0 + 0.09
    def pt(t): return cy + S * 0.02 + (S - cy) * t * t
    def w(t): return S * 0.004 + S * 0.016 * t
    y0, y1 = pt(t0), pt(t1)
    c.move_to(cx - w(t0), y0); c.line_to(cx + w(t0), y0); c.line_to(cx + w(t1), y1); c.line_to(cx - w(t1), y1); c.close_path(); c.fill()
surf.write_to_png(sys.argv[1])
