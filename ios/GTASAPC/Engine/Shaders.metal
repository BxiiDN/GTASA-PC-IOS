#include <metal_stdlib>
using namespace metal;

// One instance per quad from the translated module's draw list.
struct QuadInstance {
    float4 rect;   // x, y, w, h in world units
    float4 color;  // linear-ish sRGB, premultiplied in the fragment stage
};

struct Uniforms {
    float2 worldSize;   // 640 x 360
    float2 viewport;    // drawable size in pixels
    float4 letterbox;   // x, y, w, h of the world inside the drawable (pixels)
    float time;
};

struct VOut {
    float4 position [[position]];
    float4 color;
    float2 local;  // 0..1 across the quad
};

vertex VOut quad_vertex(uint vid [[vertex_id]],
                        uint iid [[instance_id]],
                        const device QuadInstance *quads [[buffer(0)]],
                        constant Uniforms &u [[buffer(1)]]) {
    const float2 corners[6] = { {0,0}, {1,0}, {0,1}, {1,0}, {1,1}, {0,1} };
    QuadInstance q = quads[iid];
    float2 c = corners[vid];
    float2 world = q.rect.xy + c * q.rect.zw;
    float2 px = u.letterbox.xy + world / u.worldSize * u.letterbox.zw;
    float2 ndc = float2(px.x / u.viewport.x * 2.0 - 1.0, 1.0 - px.y / u.viewport.y * 2.0);
    VOut o;
    o.position = float4(ndc, 0, 1);
    o.color = q.color;
    o.local = c;
    return o;
}

fragment float4 quad_fragment(VOut in [[stage_in]]) {
    // soft inner edge so solid quads read as lit panels instead of flat boxes
    float2 d = min(in.local, 1.0 - in.local);
    float edge = smoothstep(0.0, 0.18, min(d.x, d.y));
    float3 rgb = in.color.rgb * (0.72 + 0.28 * edge);
    return float4(rgb * in.color.a, in.color.a);
}

// Full-screen backdrop: vertical gradient and a faint grid that scrolls.
struct BOut { float4 position [[position]]; float2 uv; };

vertex BOut backdrop_vertex(uint vid [[vertex_id]]) {
    const float2 p[3] = { {-1,-1}, {3,-1}, {-1,3} };
    BOut o;
    o.position = float4(p[vid], 0, 1);
    o.uv = p[vid] * 0.5 + 0.5;
    return o;
}

fragment float4 backdrop_fragment(BOut in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
    float2 px = float2(in.uv.x * u.viewport.x, (1.0 - in.uv.y) * u.viewport.y);
    float2 w = (px - u.letterbox.xy) / u.letterbox.zw;
    bool inside = all(w >= 0.0) && all(w <= 1.0);
    float3 top = float3(0.010, 0.013, 0.026), bottom = float3(0.026, 0.018, 0.042);
    float3 col = mix(top, bottom, saturate(w.y));
    if (inside) {
        float2 g = w * u.worldSize + float2(u.time * 90.0, 0);
        float2 cell = abs(fract(g / 40.0) - 0.5);
        float line = 1.0 - smoothstep(0.47, 0.5, max(cell.x, cell.y));
        col += (1.0 - line) * 0.0045;
    } else {
        col = float3(0.0);
    }
    return float4(col, 1);
}
