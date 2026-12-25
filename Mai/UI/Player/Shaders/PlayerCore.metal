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

fragment float4 playerPlain(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]]) {
    float3 n = normalize(in.normal), v = normalize(f.eye.xyz - in.world);
    return lit(piece.color.rgb * in.light + shine(f, in.world, n, v, piece.color.w, 0.045, 0.25 + 0.75 * in.ao), piece.look.x);
}

/// The label carries the song's cover.
fragment float4 playerLabel(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]],
                            texture2d<float> art [[texture(0)]], texture2d<float> old [[texture(1)]]) {
    float3 n = normalize(in.normal), v = normalize(f.eye.xyz - in.world);
    float2 q = in.local.xy / 0.395, at = float2(q.x, -q.y) * 0.5 + 0.5;
    float r = length(q), px = fwidth(r);
    float ring = smoothstep(px * 1.5, 0.0, abs(r - 0.86) - 0.004) * 0.35;
    float3 plain = piece.color.rgb * (1 - ring * 0.5);
    float3 before = piece.look.z > 0 ? old.sample(smooth, at).rgb : plain;
    float3 paper = mix(before, art.sample(smooth, at).rgb, piece.look.y);
    // A pressed ring and a sliver of paper round the hole.
    float press = smoothstep(0.012 + px, 0.0, abs(r - 0.90)) * 0.5;
    paper = mix(paper, float3(0.82), smoothstep(0.075 + px, 0.075 - px, r) * 0.9);
    float3 light = f.sky.rgb + lamplight(f, in.world, n);
    float3 c = paper * light * (1 - press * 0.12) * (0.6 + 0.4 * in.ao) + shine(f, in.world, n, v, 0.42, 0.04, 0.8);
    return lit(c, piece.look.x);
}

// ------------------------------------------------------------------ developing

struct Sheet { float4 position [[position]]; };

vertex Sheet playerSheet(uint id [[vertex_id]]) {
    return { float4(float2(id == 1 ? 3 : -1, id == 2 ? 3 : -1), 0, 1) };
}

/// Linear light in, the app's colours out. Where nothing solid is drawn the app
/// shows through, so work out what light and shade should do to it (paper by day,
/// night blue by night is close enough) and hand over only the difference.
fragment float4 playerDevelop(Sheet in [[stage_in]], texture2d<float> film [[texture(0)]], constant float &night [[buffer(0)]]) {
    float4 c = film.read(uint2(in.position.xy));
    if (all(c == 0)) return 0;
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
