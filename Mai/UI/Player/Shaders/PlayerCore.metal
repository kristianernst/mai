#include "PlayerCommon.h"
using namespace player;

// What every disc shares: the way a mesh is lit, the label, and developing the film.

vertex Surface playerVertex(uint id [[vertex_id]], const device Vertex *mesh [[buffer(0)]],
                            constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]]) {
    const device Vertex &v = mesh[id];
    float4 at = float4(v.at) / 65535.0;
    Surface out;
    out.local = piece.low.xyz + at.xyz * piece.span.xyz;
    float4 world = piece.model * float4(out.local, 1);
    out.world = world.xyz;
    out.normal = normalize((piece.model * float4(unpackNormal(v.normal), 0)).xyz);
    out.uv = piece.uv.xy + float2(v.uv) / 65535.0 * piece.uv.zw;
    out.ao = at.w;
    out.position = f.view * world;
    // Big soft lamps vary slowly, so a vertex is often enough.
    float3 light = mix(f.paper.rgb * 0.55, f.sky.rgb, out.normal.z * 0.5 + 0.5) * out.ao;
    float open = 0.35 + 0.65 * out.ao;
    for (int i = 0; i < 4; i++) light += f.lights[i].color.rgb * matte(f.lights[i], out.world, out.normal) * open;
    out.light = light;
    return out;
}

// a: colour, roughness. b: reflectance head on, opacity, reveal
fragment float4 playerPlain(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]]) {
    float3 n = normalize(in.normal), v = normalize(f.eye.xyz - in.world);
    float3 c = piece.a.rgb * in.light + shine(f, in.world, n, v, piece.a.w, piece.b.x, 0.25 + 0.75 * in.ao);
    if (piece.b.z < 1) c = mix(plaster(f, in.world, n, 0.95, 1e3), c, smoothstep(0.25, 0.6, piece.b.z));
    return lit(c, piece.b.y);
}

/// The label carries the song's cover. While it turns, each frame gathers the
/// little arc the eye would.
// a: tint, arc. b: how far the new cover is in, whether there is an old one, reveal. c: radius, -, -, opacity
fragment float4 playerLabel(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]],
                            texture2d<float> art [[texture(0)]], texture2d<float> old [[texture(1)]]) {
    float3 n = normalize(in.normal), v = normalize(f.eye.xyz - in.world);
    float2 q = in.local.xy / piece.c.x;
    float r = length(q), px = fwidth(r);
    float3 cover = 0;
    for (int i = 0; i < 4; i++) {
        float2 u = spin(q, piece.a.w * (i - 1.5) / 4);
        cover += art.sample(smooth, float2(u.x, -u.y) * 0.5 + 0.5).rgb;
    }
    cover *= 0.25;
    float ring = smoothstep(px * 1.5, 0.0, abs(r - 0.86) - 0.004) * 0.35;
    float3 plain = piece.a.rgb * (1 - ring * 0.5);
    float3 before = piece.b.y > 0 ? old.sample(smooth, float2(q.x, -q.y) * 0.5 + 0.5).rgb : plain;
    float3 paper = mix(before, cover, piece.b.x);
    // A pressed ring and a sliver of paper round the hole.
    float press = smoothstep(0.012 + px, 0.0, abs(r - 0.90)) * 0.5;
    paper = mix(paper, float3(0.82), smoothstep(0.075 + px, 0.075 - px, r) * 0.9);
    float3 light = f.sky.rgb * armAmbient(f, in.world);
    for (int i = 0; i < 4; i++) {
        float shade = i == 3 ? 1.0 : armShade(f, in.world, f.lights[i]);
        light += f.lights[i].color.rgb * matte(f.lights[i], in.world, n) * shade * discShade(f, in.world, f.lights[i], piece.model[3].xyz);
    }
    float3 c = paper * light * (1 - press * 0.12) * (0.6 + 0.4 * in.ao) + shine(f, in.world, n, v, 0.42, 0.04, 0.8);
    c = unveil(c, f, in.world, n, in.local.xy, 1 - 0.12 * press, piece.b.z, piece.model[3].xyz);
    return lit(c, piece.c.w);
}

// ------------------------------------------------------------------ developing

struct Sheet { float4 position [[position]]; };

vertex Sheet playerSheet(uint id [[vertex_id]]) {
    return { float4(float2(id == 1 ? 3 : -1, id == 2 ? 3 : -1), 0, 1) };
}

/// Linear light in, the app's colours out. Where nothing solid is drawn the app
/// shows through, so work out what light and shade should do to it (paper by day,
/// night blue by night is close enough) and hand over only the difference.
// how: night, soft edge in pixels
fragment float4 playerDevelop(Sheet in [[stage_in]], texture2d<float> film [[texture(0)]], constant float4 &how [[buffer(0)]]) {
    float4 c = film.read(uint2(in.position.xy));
    if (all(c == 0)) return 0;
    float night = how.x;
    // A record on its way out dissolves at the edge instead of being cut by it.
    float2 size = float2(film.get_width(), film.get_height()), side = min(in.position.xy, size - in.position.xy);
    c *= smoothstep(0.0, max(how.y, 1.0), side.x) * smoothstep(0.0, max(how.y, 1.0), side.y);
    float bare = 1 - c.a;
    float3 wall = mix(float3(0.975, 0.955, 0.93), float3(0.075, 0.085, 0.12), night);
    float3 wallLight = decoded(wall);
    // The film's dark end is for the picture. The app's own black stays as it is.
    float3 all = c.rgb + wallLight * bare;
    float3 want = encoded(mix(shoulder(all), neutral(all), c.a));
    want *= mix(1.0, wall / encoded(shoulder(wallLight)), bare);
    float3 mine = want - wall * bare;
    return float4(max(mine, 0.0) + grain(in.position.xy) * step(0.004, c.a + luma(c.rgb)), c.a);
}
