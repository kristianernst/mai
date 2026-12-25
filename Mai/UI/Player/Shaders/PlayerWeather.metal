#include "PlayerCommon.h"
using namespace player;

// Southerly and Raked: weather over open sea, and a garden of sand.

// ------------------------------------------------------------------ storm

constant float floorZ = 0.029, ceiling = 0.112;    // Bottom of the air, and how tall the tallest cloud is

/// Height of the cloud over a point.
inline float cloudTop(texture2d<float> map, float2 p, float lod) {
    return saturate(map.sample(smooth, float2(p.x, -p.y) * 0.5 + 0.5, level(lod)).r) * ceiling;
}

fragment float4 playerCloud(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]],
                            texture2d<float> map [[texture(2)]]) {
    float3x3 turn = float3x3(normalize(piece.model[0].xyz), normalize(piece.model[1].xyz), normalize(piece.model[2].xyz));
    float3 d = -normalize(f.eye.xyz - in.world) * turn, p = in.local;
    float3 sun = normalize(f.lights[0].at.xyz - in.world) * turn;
    float3 key = f.lights[0].color.rgb * matte(f.lights[0], in.world, turn[2]);
    float3 fill = f.sky.rgb + f.lights[1].color.rgb * matte(f.lights[1], in.world, turn[2]) + f.lights[2].color.rgb * matte(f.lights[2], in.world, turn[2]);
    float reach = min((floorZ - p.z) / min(d.z, -0.05), 0.40);
    const int steps = 30;
    float dt = reach / steps, lod = max(log2(1024 / (f.eye.w * 5.2)), 0.0);
    float3 sum = 0;
    float left = 1;
    p += d * dt * 0.5;
    for (int i = 0; i < steps && left > 0.02; i++, p += d * dt) {
        if (length_squared(p.xy) > 0.99) continue;
        float top = cloudTop(map, p.xy, lod), inside = floorZ + top - p.z;
        if (inside <= -0.004 || top < 0.003) continue;
        float thick = smoothstep(-0.005, 0.016, inside);
        // How much cloud lies between here and the sun.
        float3 a = p + sun * 0.018, b = p + sun * 0.050;
        float over = max(floorZ + cloudTop(map, a.xy, lod) - a.z, 0.0) * 1.1 + max(floorZ + cloudTop(map, b.xy, lod + 1) - b.z, 0.0) * 0.9 + inside * 0.25;
        float lit_ = 0.86 * exp(-over * 52) + 0.14 * exp(-over * 12);
        float high = saturate((p.z - floorZ) / ceiling);
        float3 c = key * lit_ * float3(1.0, 0.985, 0.96) * 0.70 + fill * mix(float3(0.24, 0.32, 0.47), float3(0.72, 0.77, 0.86), high * high) * 0.74;
        // By night it is moonlight on top and nearly nothing underneath.
        c = mix(c, key * lit_ * float3(0.86, 0.96, 1.18) * 0.98 + fill * mix(float3(0.05, 0.08, 0.16), float3(0.34, 0.42, 0.58), high * high) * 0.8, f.night);
        float take = 1 - exp(-thick * dt * 190);
        sum += c * take * left;
        left *= 1 - take;
    }
    float a = 1 - left;
    if (a < 0.003) return 0;
    sum /= a;
    return lit(sum, a * piece.look.x);
}

/// The sea under it: dark, creased by the wind, bright where the sun finds a gap.
fragment float4 playerSea(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]],
                          texture2d<float> map [[texture(2)]]) {
    float3 v = normalize(f.eye.xyz - in.world), n = normalize(in.normal);
    float3x3 turn = float3x3(normalize(piece.model[0].xyz), normalize(piece.model[1].xyz), normalize(piece.model[2].xyz));
    float2 p = in.local.xy;
    float top = smoothstep(0.9, 0.99, n.z);
    float3 m = map.sample(smooth, float2(p.x, -p.y) * 0.5 + 0.5).rgb;
    float2 e = float2(dfdx(m.b), dfdy(m.b));
    float3 wave = normalize(n + turn * float3((m.b - 0.5) * 0.10, (hash(floor(p * 90)) - 0.5) * 0.02, 0) * top);
    float3 sun = normalize(f.lights[0].at.xyz - in.world) * turn;
    float cover = cloudTop(map, p + sun.xy / sun.z * 0.030, 1) + cloudTop(map, p + sun.xy / sun.z * 0.075, 2);
    float shade = exp(-cover * 26);
    float r = length(p);
    float3 water = mix(float3(0.004, 0.030, 0.075), float3(0.010, 0.115, 0.165), saturate(m.b * 0.9 + 0.35 * smoothstep(0.55, 1.0, r)));
    water = mix(water, float3(0.02, 0.17, 0.21), smoothstep(0.93, 1.0, r) * 0.7);
    // Foam torn off in lines.
    water += float3(0.34, 0.40, 0.44) * smoothstep(0.70, 0.98, m.b) * 0.35 * top * smoothstep(0.45, 0.55, r);
    float3 key = f.lights[0].color.rgb * matte(f.lights[0], in.world, n) * shade;
    float3 light = f.sky.rgb * mix(1.0, 0.45, top * (1 - shade)) + key + f.lights[1].color.rgb * matte(f.lights[1], in.world, n) * 0.6 + f.lights[2].color.rgb * matte(f.lights[2], in.world, n);
    float3 c = water * light;
    float k = fresnel(0.021, saturate(dot(wave, v)));
    c += studio(f, in.world, reflect(-v, wave), 0.10 + 0.4 * length(e)) * k * mix(1.0, 0.3 + 0.7 * shade, top);
    return lit(c, piece.look.x);
}

// ------------------------------------------------------------------ sand

/// What the rake has left: rings round the middle, and ripples round the stones.
struct Bed { float height; float2 slope; float raked; };

inline Bed bed(float2 p, constant float4 *stones, float px) {
    const float start = 0.62, pitch = 0.0300, k = 2 * pi / pitch, deep = 0.0052;
    float r = length(p), keep = smoothstep(0.98, 0.42, px / pitch * 1.6);
    Bed b;
    // Somebody began here and raked outwards, then did the rest.
    float done = max(smoothstep(start - 0.006, start + 0.006, r), smoothstep(0.612, 0.600, r));
    // Rings bend out of the way of a stone and then belong to it.
    float near = 1e3; float2 out = p / max(r, 1e-3);
    for (int i = 0; i < 3; i++) {
        float2 d = p - stones[i].xy, q = spin(d, -stones[i].w) / float2(1.0, 0.76);
        float s = length(q), gap = s - stones[i].z;
        if (gap < near) { near = gap; out = spin(q / float2(1.0, 0.76) / max(s, 1e-3), stones[i].w); }
    }
    // A stone's own ripples end where the garden's begin.
    float own = smoothstep(0.0875 + px, 0.0875 - px, near);
    float phase = (own > 0.5 ? near + 0.0025 : r) * k;
    float2 way = own > 0.5 ? out : p / max(r, 1e-3);
    done = max(done, own) * smoothstep(0.0, 0.006, abs(near - 0.0875));
    // Sharp crests and round troughs, as a rake leaves them.
    float s = sin(phase), c = cos(phase);
    float shape = 1 - pow(abs(0.5 - 0.5 * c), 0.75) * 2;
    b.height = shape * deep * done * keep;
    float steep = -pow(abs(0.5 - 0.5 * c) + 0.02, -0.25) * 0.75 * s * k * deep;
    b.slope = way * steep * done * keep;
    b.raked = done;
    // The first furrow, with what it pushed aside.
    float e = (r - start) / 0.012;
    b.height += 0.0034 * exp(-square(e + 1.4)) * keep;
    b.slope += p / max(r, 1e-3) * (-2 * (e + 1.4) / 0.012) * 0.0034 * exp(-square(e + 1.4)) * keep;
    return b;
}

fragment float4 playerSand(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]],
                           constant float4 *stones [[buffer(3)]], texture2d<float> grit [[texture(3)]]) {
    float3 v = normalize(f.eye.xyz - in.world);
    float2 p = in.local.xy;
    float r = length(p), px = max(length(fwidth(p)) * 0.7, 1e-5);
    Bed b = bed(p, stones, px);
    float3 g = grit.sample(tiled, p * 1.9).rgb, g2 = grit.sample(tiled, spin(p, 0.7) * 0.63).rgb;
    float2 lean = (g.xy - 0.5) * 0.62 + (g2.xy - 0.5) * 0.30;
    float2 dunes = float2(cos(p.x * 9 + 2 * sin(p.y * 7)), cos(p.y * 8 + 2 * sin(p.x * 6))) * 0.022 * (1 - b.raked);
    float3 n = normalize(piece.model[0].xyz * -(b.slope.x + dunes.x + lean.x) + piece.model[1].xyz * -(b.slope.y + dunes.y + lean.y) + piece.model[2].xyz);
    float3 sand = mix(float3(0.62, 0.53, 0.40), float3(0.83, 0.76, 0.63), g.z * 0.75 + g2.z * 0.35 - 0.05);
    sand *= 1 - 0.10 * b.raked + 6 * b.height;
    // Shade gathers in the troughs, by the walls and round the stones.
    float open = saturate(1 + b.height * 46) * smoothstep(-0.02, 0.05, 0.960 - r) * (0.55 + 0.45 * smoothstep(0.0, 0.05, r - 0.411));
    float3 sun = normalize(f.lights[0].at.xyz - in.world);
    float2 toSun = float2(dot(sun, normalize(piece.model[0].xyz)), dot(sun, normalize(piece.model[1].xyz)));
    float cast = 1;
    for (int i = 0; i < 3; i++) {
        float2 d = p - stones[i].xy;
        float s = length(spin(d, -stones[i].w) / float2(1.0, 0.76)) - stones[i].z;
        open *= 0.45 + 0.55 * smoothstep(-0.01, 0.05, s);
        float2 reach = d + toSun * stones[i].z * 0.75;
        cast *= 1 - 0.80 * smoothstep(stones[i].z * 1.05, stones[i].z * 0.55, length(reach));
    }
    cast *= 1 - 0.75 * smoothstep(0.446, 0.408, length(p + toSun * 0.034));
    float3 light = f.sky.rgb * open;
    for (int i = 0; i < 4; i++) light += f.lights[i].color.rgb * matte(f.lights[i], in.world, n) * (i == 0 ? cast * (0.5 + 0.5 * open) : open);
    float glitter = pow(saturate(dot(normalize(v + sun), n)), 60.0) * step(0.80, g.z) * 0.5;
    float3 all = sand * light + glitter * f.lights[0].color.rgb * 0.02;
    return lit(all, piece.look.x);
}

/// Oiled walnut, turned, so the grain runs round.
fragment float4 playerWood(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]],
                           texture2d<float> grit [[texture(3)]]) {
    float3 n = normalize(in.normal), v = normalize(f.eye.xyz - in.world);
    float2 p = in.local.xy;
    // A plank's grain, straight, curving a little.
    float along = p.y + 0.10 * sin(p.x * 2.1 + 0.6), g = grit.sample(tiled, float2(along * 6.0, p.x * 0.22 + in.local.z)).b;
    float ring = 0.5 + 0.5 * sin(along * 58 + 3 * g + 1.6 * sin(p.x * 3.3));
    float pore = smoothstep(0.62, 0.86, grit.sample(tiled, float2(along * 11, p.x * 0.5)).b);
    float3 wood = mix(float3(0.085, 0.038, 0.016), float3(0.190, 0.092, 0.040), ring * 0.7 + g * 0.45) * (1 - 0.40 * pore);
    float3 light = onDisc(f, in.world, n);
    float3 t = normalize(piece.model[0].xyz + n * 0.001);
    t = normalize(t - n * dot(t, n));
    float3 sheen = brushed(f, in.world, n, t, v, 0.16, 0.12 + curl(n), 0.045, 5);
    return lit(wood * light + sheen * 0.85, piece.look.x);
}

/// Dark stone with moss where the rain would sit.
fragment float4 playerStone(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]],
                            texture2d<float> grit [[texture(3)]]) {
    float3 n = normalize(in.normal), v = normalize(f.eye.xyz - in.world), q = in.local;
    float g = grit.sample(tiled, q.xy * 1.7 + q.z * 0.9).b, h = grit.sample(tiled, q.xz * 0.55 + q.y).b, l = grit.sample(tiled, q.yz * 0.42 + 0.3).b;
    float3 lump = float3(g, h, l) - 0.5;
    n = normalize(n + lump * 0.42);
    float3 rock = mix(float3(0.075, 0.080, 0.088), float3(0.20, 0.20, 0.195), saturate(h * 0.9 + g * 0.35 - 0.2));
    float moss = 0.88 * smoothstep(0.50, 0.72, h * 0.62 + l * 0.30 + 0.34 * n.z - 0.10) * smoothstep(0.02, 0.35, n.z + 0.25);
    rock = mix(rock, mix(float3(0.040, 0.062, 0.016), float3(0.120, 0.150, 0.042), g), moss);
    float ground = smoothstep(0.050, 0.100, q.z);
    float3 light = (f.sky.rgb * (0.6 + 0.4 * n.z) + lamplight(f, in.world, n)) * (0.45 + 0.55 * ground);
    float3 c = rock * light + studio(f, in.world, reflect(-v, n), 0.45, false) * 0.03 * (1 - moss) * ground;
    return lit(c, piece.look.x);
}
