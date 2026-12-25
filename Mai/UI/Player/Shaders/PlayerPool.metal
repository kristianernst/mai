#include "PlayerCommon.h"
using namespace player;

// Deep End. A wave simulation on a square over the disc, and a pool that is
// found by following each ray into the water.

constant float wallR = 0.952, coreR = 0.428, waterZ = 0.080;

struct WaterStep {
    float4 needle;  // On the disc: x, y, push, reach
    float4 duck;    // x, y, push, reach
    float4 beat;    // kick, slosh, seconds, time
};

inline bool wet(float2 p) { float r = length(p); return r > coreR && r < wallR; }

/// rgba: height, speed, slope x, slope y
kernel void playerWaterStep(texture2d<float, access::read> from [[texture(0)]], texture2d<float, access::write> to [[texture(1)]],
                            constant WaterStep &s [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    int n = from.get_width();
    float dx = 2.0 / n, dt = s.beat.z;
    float2 p = (float2(id) + 0.5) * dx - 1;
    if (!wet(p)) { to.write(float4(0), id); return; }
    float4 here = from.read(id);
    float h[4];
    const int2 way[4] = { int2(1, 0), int2(-1, 0), int2(0, 1), int2(0, -1) };
    for (int i = 0; i < 4; i++) {
        int2 q = clamp(int2(id) + way[i], 0, n - 1);
        // A wall sends the wave back.
        h[i] = wet((float2(q) + 0.5) * dx - 1) ? from.read(uint2(q)).x : here.x;
    }
    float bend = (h[0] + h[1] + h[2] + h[3] - 4 * here.x) / (dx * dx);
    float r = length(p), a = atan2(p.y, p.x), v = here.y;
    v += (1.35 * bend - 1.5 * v - 6 * here.x) * dt;
    v -= s.needle.z * exp(-length_squared(p - s.needle.xy) / square(s.needle.w)) * dt;
    v -= s.duck.z * exp(-length_squared(p - s.duck.xy) / square(s.duck.w)) * dt;
    // The beat shakes the whole dish, and water in a shaken dish makes a star.
    float ring = cos((r - 0.69) * 26);
    v += s.beat.x * 3.4 * (ring * (0.35 + 0.65 * cos(a * 8)) + 0.4 * exp(-square((r - wallR) / 0.05))) * dt;
    v += s.beat.y * p.x * 6 * dt;
    float y = here.x + v * dt;
    to.write(float4(clamp(y, -0.04, 0.04), clamp(v, -3.0, 3.0), float2(h[0] - h[1], h[2] - h[3]) / (2 * dx)), id);
}

vertex Surface playerWaterVertex(uint id [[vertex_id]], const device Vertex *mesh [[buffer(0)]], constant Piece &piece [[buffer(1)]],
                                 constant Frame &f [[buffer(2)]], texture2d<float> waves [[texture(4)]]) {
    const device Vertex &v = mesh[id];
    Surface out;
    out.local = piece.low.xyz + float3(v.at.xyz) / 65535.0 * piece.span.xyz;
    out.local.z = waterZ + waves.sample(smooth, out.local.xy * 0.5 + 0.5, level(0)).x;
    float4 world = piece.model * float4(out.local, 1);
    out.world = world.xyz;
    out.normal = piece.model[2].xyz;
    out.uv = out.local.xy; out.light = 0; out.ao = 1;
    out.position = f.view * world;
    return out;
}

/// Two frames of the traced light, one fading into the next.
inline float sunWeb(texture2d<float> web, float2 p, float time) {
    float t = fract(time / 2.4) * 24, k = floor(t);
    float2 q = fract(p);
    float2 cell = float2(6, 4), gutter = float2(196.0), inner = float2(192.0), size = float2(1176, 784);
    auto at = [&](float i) {
        float2 c = float2(fmod(i, 6.0), floor(i / 6));
        return web.sample(smooth, (c * gutter + 2 + q * inner) / size, level(0)).r;
    };
    (void)cell;
    float l = mix(at(k), at(fmod(k + 1, 24.0)), t - k);
    return l * l * 5;
}

/// Little square tiles. x: shade of this tile, y: how much is grout.
inline float2 tiles(float2 q, float size, float px) {
    float2 c = q / size, i = floor(c), g = abs(fract(c) - 0.5) * size;
    float line = smoothstep(size * 0.5 - 0.0022 - px, size * 0.5 - 0.0022 + px, max(g.x, g.y));
    float far = smoothstep(0.35, 0.9, px / size * 2.2);
    return float2(mix(hash(i), 0.5, far), mix(line, 0.14, far));
}

// d: -, -, duck on the disc
fragment float4 playerWater(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]],
                            texture2d<float> web [[texture(2)]], texture2d<float> waves [[texture(4)]]) {
    float3x3 turn = float3x3(normalize(piece.model[0].xyz), normalize(piece.model[1].xyz), normalize(piece.model[2].xyz));
    float3 view = normalize(f.eye.xyz - in.world), v = view * turn;
    float2 p = in.local.xy;
    float t0 = f.sound.x, night = f.sound.w, px = 1 / (f.eye.w * 2.6);
    float4 w = waves.sample(smooth, p * 0.5 + 0.5);
    // Never quite still.
    float2 idle = 0.012 * float2(cos(p.x * 21 + t0 * 1.3 + 2 * sin(p.y * 9)), cos(p.y * 19 - t0 * 1.1 + 2 * sin(p.x * 11)))
                + 0.008 * float2(cos(dot(p, float2(37, 23)) - t0 * 2.1), cos(dot(p, float2(-29, 41)) + t0 * 1.8));
    float3 n = normalize(float3(-w.zw - idle, 1));
    float3 d = refract(-v, n, 1 / 1.333);

    // The nearest of floor, outer wall and island.
    float slope = 0.16, floorT = (-0.29 - slope * p.x) / min(d.z + slope * d.x, -0.05);
    float A = dot(d.xy, d.xy) + 1e-5, B = dot(p, d.xy), C = dot(p, p);
    float wallT = (-B + sqrt(max(B * B - A * (C - wallR * wallR), 0.0))) / A;
    float disc = B * B - A * (C - coreR * coreR), coreT = disc > 0 ? (-B - sqrt(disc)) / A : 1e3;
    if (coreT < 0) coreT = 1e3;
    float t = min3(floorT, wallT, coreT);
    float3 q = in.local + d * t;
    float deep = waterZ - q.z, rq = length(q.xy), aq = atan2(q.y, q.x);

    float3 tile;
    float3 face;
    if (t == floorT) {
        float2 g = tiles(q.xy, 0.036, px);
        tile = mix(float3(0.36, 0.76, 0.80), float3(0.58, 0.88, 0.89), g.x * 0.8 + 0.1);
        tile = mix(tile, float3(0.82, 0.94, 0.93), g.y * 0.8);
        // Lane lines down the middle of four lanes.
        float lane = (rq - coreR) / ((wallR - coreR) / 4), mid = abs(fract(lane) - 0.5) * (wallR - coreR) / 4;
        tile = mix(tile, float3(0.025, 0.09, 0.27), smoothstep(0.0105 + px, 0.0105 - px, mid) * (1 - g.y * 0.35));
        face = normalize(float3(-slope, 0, 1));
    } else {
        bool isWall = t == wallT;
        float2 g = tiles(float2(aq * (isWall ? wallR : coreR), q.z), 0.036, px);
        tile = mix(float3(0.52, 0.84, 0.86), float3(0.74, 0.93, 0.92), g.x);
        // A band of dark tiles along the waterline.
        tile = mix(tile, float3(0.03, 0.12, 0.33), step(deep, 0.036) * (1 - g.y));
        tile = mix(tile, float3(0.85, 0.95, 0.94), g.y * 0.7);
        face = float3(isWall ? -q.xy / rq : q.xy / rq, 0);
    }

    // The sun comes down through the surface and lands somewhere else.
    float3 sun = normalize(f.lights[0].at.xyz - in.world) * turn, down = -refract(-sun, float3(0, 0, 1), 1 / 1.333);
    float2 s = q.xy + down.xy / down.z * deep;
    float open = smoothstep(wallR + 0.015, wallR - 0.03, length(s));
    float2 e = s - q.xy;
    float along = saturate(-dot(q.xy, e) / max(dot(e, e), 1e-5));
    open *= smoothstep(coreR - 0.02, coreR + 0.02, length(q.xy + e * along));
    float3 sw = (piece.model * float4(s, waterZ, 1)).xyz;
    open *= armShade(f, sw, f.lights[0]) * discShade(f, sw, f.lights[0], piece.model[3].xyz);
    open *= 1 - 0.85 * smoothstep(0.115, 0.055, length(s - piece.d.zw));
    float4 above = waves.sample(smooth, s * 0.5 + 0.5), next = waves.sample(smooth, (s + 0.02) * 0.5 + 0.5);
    float bend = dot(next.zw - above.zw, float2(1)) / 0.02;
    float sparkle = sunWeb(web, s * 1.15 + above.zw * 0.10, t0) * clamp(1 - bend * deep * 0.55, 0.25, 3.0);
    float3 day = f.lights[0].color.rgb * matte(f.lights[0], in.world, turn[2]);
    float3 fill = f.sky.rgb * 1.1 + f.lights[1].color.rgb * matte(f.lights[1], in.world, turn[2]) + f.lights[2].color.rgb * matte(f.lights[2], in.world, turn[2]);
    float facing = saturate(dot(face, down)) * 0.75 + 0.25;
    float3 light = fill * (0.62 + 0.38 * exp(-deep * 2.4)) + day * open * facing * mix(0.72, sparkle, 0.80);

    // By night the pool has its own lamps, low on the wall.
    float spot = (fract(aq / (2 * pi) * 6) - 0.5) * 2 * pi / 6 * rq;
    float d2 = spot * spot + square(wallR - rq) + square(deep - 0.10);
    light += night * float3(0.40, 0.95, 0.90) * (0.10 + 0.075 / (d2 + 0.05)) * (0.55 + 0.45 * sparkle);

    float path = t + deep * 0.9;
    float3 clear = exp(-path * float3(2.1, 0.30, 0.20));
    float3 c = tile * light * clear + float3(0.012, 0.21, 0.25) * (day * 0.5 + fill + night * 0.25) * (1 - exp(-path * 1.1));

    // Lane ropes ride the surface. Red and white, five floats at a time.
    float2 bob = p + w.zw * 0.05;
    float rb = length(bob), ab = atan2(bob.y, bob.x);
    for (int i = 1; i < 4; i++) {
        float line = coreR + (wallR - coreR) / 4 * i, off = (rb - line) / 0.0085;
        float beads = round(line * 2 * pi / 0.021 / 10) * 10, bead = ab / (2 * pi) * beads;
        float round_ = sqrt(saturate(1 - square(fract(bead) * 2 - 1) * 0.85));
        float in_ = smoothstep(1.0 + px / 0.0085, 1.0 - px / 0.0085, abs(off) / max(round_, 0.3));
        float3 paint = fmod(floor(bead / 5) + 100, 2.0) < 1 ? float3(0.80, 0.085, 0.055) : float3(0.88);
        float3 lump = normalize(float3(bob / max(rb, 0.01) * off * 0.9, 0.7));
        c = mix(c, paint * (fill + day * (0.35 + 0.65 * saturate(dot(lump, sun)))) * (0.75 + 0.25 * round_), in_);
    }

    // What the surface gives back.
    float3 nw = turn * n;
    float k = fresnel(0.021, saturate(dot(nw, view)));
    c = c * (1 - k) + studio(f, in.world, reflect(-view, nw), 0.014, false) * k * 1.15;
    float lip = smoothstep(0.010, 0.0, min(wallR - length(p), length(p) - coreR));
    c = mix(c, c * 0.72 + 0.05 * fill, lip * 0.7);
    c = unveil(c, f, in.world, normalize(turn * float3(-idle * 3, 1)), p, 0.86 - 0.3 * lip, piece.c.z, piece.model[3].xyz);
    return lit(c, piece.a.w);
}

/// Pale stone slabs round the edge and on the island, damp where the water laps.
fragment float4 playerCoping(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]]) {
    float3 centre = piece.model[3].xyz, n = normalize(in.normal), v = normalize(f.eye.xyz - in.world);
    float r = length(in.local.xy), a = atan2(in.local.y, in.local.x) / (2 * pi), px = fwidth(r) + 1e-5;
    bool isRim = r > 0.7;
    float count = isRim ? 40 : 18, slab = floor(a * count);
    float joint = (0.5 - abs(fract(a * count) - 0.5)) / count * 2 * pi * r;
    float line = smoothstep(0.0032 + px, 0.0032 - px, joint) * (isRim ? 1.0 : step(0.396, r));
    float3 stone = float3(0.86, 0.80, 0.69) * (0.90 + 0.14 * hash(slab + (isRim ? 0.0 : 77.0)));
    float damp = isRim ? smoothstep(0.972, 0.955, r) : smoothstep(0.412, 0.427, r);
    damp = saturate(damp + step(in.local.z, 0.090) * 0.8);
    stone *= 1 - 0.30 * damp;
    stone = mix(stone, float3(0.34, 0.31, 0.27), line * 0.7);
    float3 light = f.sky.rgb * (0.55 + 0.45 * n.z) * armAmbient(f, in.world);
    for (int i = 0; i < 4; i++) light += f.lights[i].color.rgb * matte(f.lights[i], in.world, n) * (i < 2 ? armShade(f, in.world, f.lights[i]) : 1.0) * discShade(f, in.world, f.lights[i], centre);
    light += f.sound.w * float3(0.10, 0.30, 0.29) * smoothstep(0.985, 0.95, r) * smoothstep(0.40, 0.43, r);
    float rough = mix(0.5, 0.16, damp);
    float2 k = brdf(rough, saturate(dot(n, v)));
    float3 c = stone * light + studio(f, in.world, reflect(-v, n), lobe(rough) + curl(n)) * (0.04 * k.x + k.y);
    c = unveil(c, f, in.world, n, in.local.xy, 1 - 0.25 * line, piece.c.z, centre);
    return lit(c, piece.a.w);
}
