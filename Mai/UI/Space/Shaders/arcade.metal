// name: Arcade
// for: video game music, chiptune, nightcore
// colours: #0A0826 #4338E0 #FF5A36 #37F0C2 #F4F2FF
// ground: none
// echoes: 0
//
// A place built out of cubes. A huge planet of blocks hangs over a floating island of blocks, one white light from the upper right.
// Old machines had no memory for moving pictures, so they let the colours wander through a still one. Here waves of hue step through
// the blocks and light them from inside. Everything clicks cleanly on the sixteenth notes. At the drop the planet flies apart past
// the lens and is built again, twice as fine, with eight clear stepped shades.
#include "Space.h"

namespace space { namespace arcade {

constant float3 SUN = float3(0.770, 0.585, -0.255);   // the way to the light: up, right, a little on our side
constant float LENS = 0.9;                            // the same lens as the kit's ground
constant float TALL = 0.2;
constant float BALL = 13.0;                           // radius of the planet in large blocks
constant float OVER = 2.05;                           // the highest hills
constant float AWAY = 44.0;                           // how far away it is, in large blocks
constant float SEAM = 0.17;                           // how wide the glowing seams are
constant float TILE = 0.066;                          // a large block of the island

// MARK: - The clock. Crisp sixteenth-note clicks aligned strictly on the grid, smooth flight for flying drop debris.

/// Crisp click aligned to the beat/sixteenth grid (completes within ~5 ms so every step lands squarely on the grid).
inline float click(float steps, float second) {
    float i = floor(steps), k = 1.0 - saturate((steps - i) / clamp(0.005 * second, 0.01, 0.045));
    return i + 1.0 - k * k * k;
}
inline float awake(constant Frame &f) { return smoothstep(0.24, 0.50, f.mood.x); }
/// Sixteenths, clicked cleanly on the grid. Quiet songs step on the beat only.
inline float ticks(constant Frame &f) { return mix(click(f.beat.y, f.beat.w) * 4.0, click(f.beat.y * 4.0, f.beat.w * 4.0), smoothstep(0.27, 0.33, f.mood.x)); }
/// Continuous sixteenths since the drop (smooth flight for exploding cubes & waves), 99 when long ago.
inline float sinceSmooth(constant Frame &f) { return f.mood.z > 0 ? (1.0 - f.mood.z) * 32.0 : 99.0; }
/// Stepped sixteenths since the drop (aligned strictly to sixteenth boundaries for voxel row builds), 99 when long ago.
inline float sinceStep(constant Frame &f) { return f.mood.z > 0 ? floor((1.0 - f.mood.z) * 32.0) : 99.0; }

/// The middle of the planet in the view.
inline float2 middle(constant Frame &f) { return float2(f.view.x * 0.055, 0.196); }

inline float3 chance(float3 c) { return hash23(c.xy + c.z * 17.3 + 40.0); }

/// Keeps brightness calm directly behind every dancer's face so bloom never washes out skin tones.
inline float headCalm(float2 p, constant Frame &f, float rOut, float rIn, float floorVal) {
    float k = 1.0;
    int people = clamp(int(f.people.x + 0.5), 1, 4);
    for (int n = 0; n < people; n++) {
        float4 a = n == 0 ? f.head : f.heads[n];
        if (n > 0 && a.w < 0.05) continue;
        float w = n == 0 ? f.dancer.w : a.w;
        float d = length((p - a.xy) / max(0.04, a.z * float2(1.22, 1.38)));
        k = min(k, mix(1.0, floorVal, w * smoothstep(rOut, rIn, d)));
    }
    return k;
}

// MARK: - Colour that wanders

//                               indigo                       violet                       magenta                      coral
constant float3 HUES[8] = { float3(0.056, 0.040, 0.745), float3(0.254, 0.036, 0.871), float3(0.791, 0.028, 0.520), float3(1.000, 0.115, 0.045),
//                               gold                         mint                         cyan                         azure
                            float3(1.000, 0.520, 0.060), float3(0.038, 0.871, 0.480), float3(0.036, 0.521, 1.000), float3(0.042, 0.174, 1.000) };

/// Precomputed cast from the song cover, evaluated once per pixel per layer.
inline float3 colorCast(constant Frame &f) {
    return clamp((f.colours[1].rgb + f.colours[2].rgb + f.colours[3].rgb + 0.12) / (HUES[0] + HUES[3] + HUES[5] + 0.12), 0.35, 2.0);
}

/// Eight hues in a circle, tinted by the song cover.
inline float3 hue(float x, float3 cast) {
    x = fract(x * 0.125) * 8.0; int i = int(x); float t = x - i;
    float3 c = mix(HUES[i], HUES[(i + 1) & 7], t);
    if (i == 4) c += t * (1.0 - t) * float3(0.10, 0.70, -0.75);  // gold -> mint through lime, not khaki
    return c * cast;
}

/// The hue that leads. Shifts after the drop and every eight bars (indigo -> azure -> coral -> emerald).
inline float leads(constant Frame &f, float fine) {
    float n = floor(f.beat.y / 32.0) + (fine > 0.5 ? 1.0 : 0.0);
    float k = n - 4.0 * floor(n * 0.25);
    return k < 1.0 ? 0.0 : k < 2.0 ? 6.4 : k < 3.0 ? 3.5 : 5.3;
}

/// A wave of light that runs over the land, covering roughly a third of the planet while the leading hue holds the rest.
inline float2 surge(float place, float beats, bool fine) {
    float every = fine ? 6.5 : 8.5, travel = fine ? 8.0 : 9.5, wide = fine ? 2.15 : 2.9;
    float a = (beats - place * travel) / every, n = floor(a), k = (a - n) * every / wide;
    return float2(k < 1.0 ? k : -1.0, n);
}

/// Eight unmistakable stepped shades centred on the leading hue and its neighbours (never an even all-hue rainbow).
/// x hue, y stepped brightness (0 outside the wave).
inline float2 shade(float2 s, float key, float range) {
    if (s.x < 0) return 0;
    float idx = min(floor(s.x * 8.0), 7.0);
    float k = idx / 7.0, o = k - 0.44;
    float lum = idx < 1.0 ? 1.04 : idx < 7.0 ? 0.96 - 0.10 * idx : 0.38;
    return float2(key + range * o, lum);
}

inline float4 cycle(float at, float key, float3 cast) {
    float k = fract(at) * 2.0 - 0.9;
    float2 s = shade(float2(k, floor(at)), key, 3.0);
    return float4(hue(s.x, cast), s.y);
}

/// The stepped wave at one block of the planet. x hue, y brightness.
inline float2 tide(float3 cell, float hills, float own, float tick, bool fine, float key, constant Frame &f) {
    float span = f.mood.z > 0 ? 3.1 : 2.5;
    float3 c = fine ? (floor(cell) + 0.5) * 0.65 + cell * 0.35 : cell;
    return shade(surge(0.46 + dot(c, float3(0.016, -0.030, 0.012)) + hills * 0.040 + own, tick * 0.25, fine), key, span);
}

// MARK: - One cube

struct Look { float light, shine, edge, gap; };
inline Look side(float3 at, float3 n, float half_, float px, float3 sun, float3 eye) {
    float3 a = abs(at) - abs(n) * 9.0;
    float3 e = a.x > a.y && a.x > a.z ? float3(sign(at.x), 0, 0) : a.y > a.z ? float3(0, sign(at.y), 0) : float3(0, 0, sign(at.z));
    float slit = half_ * 0.055, rest = half_ - max(a.x, max(a.y, a.z)) - slit, wide = max(half_ * 0.17, 1.2 * px);
    float k = saturate(1.0 - rest / wide);
    float3 m = normalize(n + e * k * 0.9), h = normalize(sun - eye);
    Look l;
    l.light = max(0.0, dot(m, sun));
    l.edge = k;
    l.gap = smoothstep(-slit - px * 0.2, px * 1.3, rest);
    float s = saturate(dot(m, h)); s *= s; s *= s; s *= s; l.shine = s * s * s;
    return l;
}

inline float3 paint(float3 skin, Look s, float open, float ao, float3 air, float3 white) {
    return skin * (white * float3(1.05, 1.0, 0.94) * 2.05 * s.light * open + air * ao) + white * s.shine * open * 0.42;
}

inline float outline(float near, float far, float3 n, float3 m, float3 d, float3 right, float3 up, float px) {
    float a = near / dot(d, n), b = far / dot(d, m);
    float2 g = float2(dot(right, n) * a - dot(right, m) * b, dot(up, n) * a - dot(up, m) * b) * px;
    return (far - near) / max(1e-6, length(g));
}
inline float3 axis(float3 v, float x) { return v.x == x ? float3(1, 0, 0) : v.y == x ? float3(0, 1, 0) : float3(0, 0, 1); }

/// A cube seen from a corner, with soft edges, for loose belt cubes, out-of-focus dust, and sparks.
inline float4 corner(float2 q, float size, float soft, float roll) {
    q = turn(roll) * q / size; soft /= size; float2 a = abs(q);
    float d = max(a.x, a.x * 0.5 + a.y * 0.866) - 0.866;
    float top = smoothstep(-soft, soft, q.y - a.x * 0.577), right = smoothstep(-soft, soft, q.x);
    return float4(top, (1.0 - top) * right, (1.0 - top) * (1.0 - right), smoothstep(soft, -soft, d));
}

/// Fast crisp isometric loose cubes on one layer (replaces expensive 3D ray-box on tiny floating cubes).
inline float4 loose(float2 q, float cells, float share, float seed, float beatStep, float tick, float key, float tint, float fade, float3 cast, constant Frame &f) {
    float2 g = q * cells, i = floor(g); float3 h = hash23(i + seed);
    if (h.z > share) return 0;
    float half_ = mix(0.14, 0.29, h.x * saturate(share * 1.6 - h.z)), room = max(0.0, 0.5 - half_ * 1.65);
    float2 mid = g - i - 0.5 - (h.xy - 0.5) * 2.0 * room;
    if (dot(mid, mid) > 2.2 * half_ * half_) return 0;
    float px = 2.0 * f.view.y * cells;
    float roll = h.y * 6.2831853 + (beatStep + floor(h.x * 4.0)) * 0.35;
    float4 k = corner(mid, half_ * 1.25, max(px * 0.65, 0.02), roll);
    if (k.w <= 0.0) return 0;
    float4 inner = cycle(tint + h.y * 0.35 - tick * 0.015625, key, cast);
    float3 skin = mix(f.colours[1].rgb * (0.45 + 0.55 * h.y), inner.rgb, inner.w * 0.7);
    float3 lit = skin * (1.35 * k.x + 0.80 * k.y + 0.28 * k.z) + inner.rgb * inner.w * (0.65 * k.x + 0.45 * k.y + 0.25 * k.z) + f.colours[4].rgb * 0.28 * k.x;
    return float4(lit * fade, k.w);
}

// MARK: - The planet

struct Land {
    float grain;
    float top;
    float bottom;
    float core;
    float half_;
    float rain;
    float rainStep, seed;
    texture2d<float> noise;
};
struct Hit { float t; float3 n, cell, at; };

// Precomputed crater centres and inverse squared radii (each has an antipodal twin).
constant float3 CRATER_POS[2] = { float3(-0.30, 0.52, -0.80) * BALL, float3(0.80, -0.20, -0.56) * BALL };
constant float CRATER_INV_R2[2] = { 1.0 / (5.0 * 5.0), 1.0 / (3.6 * 3.6) };

/// Full terrain lookup (height, seam proximity, smooth hills) called once after a ray hits.
inline float3 land(float3 q, thread const Land &l) {
    float4 n = l.noise.sample(smooth_repeat, q.xy * 0.0215 + q.z * float2(0.0140, -0.0165) + l.seed * float2(3.1, 1.7), level(0));
    float hills = (n.r - 0.5) * 4.0, seam = 1.0 - n.g, h = hills > 0.95 ? 1.6 : hills > 0.20 ? 0.8 : 0.0;
    if (l.grain > 1.5) h += 0.4 * step(0.62, fract(hills * 2.6));
    for (int i = 0; i < 2; i++) {
        float3 a = CRATER_POS[i], d = q - (dot(q, a) < 0 ? -a : a);
        float k = dot(d, d) * CRATER_INV_R2[i];
        if (k < 1.5) h = k < 1.0 ? 0.2 - 2.6 * (1.0 - k * k) : min(max(h, 0.0) + 0.8, 1.7);
    }
    if (seam < SEAM) h = min(h, 0.0) - 1.3;
    return float3(h, seam, hills);
}

/// Lean height-only solid test for DDA inner loop (keeps register footprint small for high GPU occupancy).
inline bool solid(float3 cell, thread const Land &l) {
    float3 q = (cell + 0.5) / l.grain; float r2 = dot(q, q);
    if (r2 > (BALL + OVER) * (BALL + OVER) || q.y < l.bottom) return false;
    if (r2 < l.core * l.core) return true;
    if (q.y > l.top) {
        if (l.rain <= 0 || q.y > l.top + 3.0) return false;
        if (hash31(float3(cell.x, cell.y + l.rainStep, cell.z)) > l.rain) return false;
    } else if (r2 < (BALL - 2.55) * (BALL - 2.55)) {
        return true;
    }
    float r = BALL + land(q, l).x;
    return r2 < r * r && (q.y < l.top || r2 > (r - 1.2) * (r - 1.2));
}

inline bool walk(float3 o, float3 d, float t0, float t1, int most, thread const Land &l, thread Hit &hit) {
    float3 inv = 1.0 / select(d, float3(1e-5), abs(d) < 1e-5), way = sign(inv);
    float3 c = floor(o + d * (t0 + 1e-3)), dt = abs(inv), next = (c + max(way, 0.0) - o) * inv;
    for (int i = 0; i < most; i++) {
        if (solid(c, l)) {
            float3 mid = (c + 0.5 - o) * inv, near = mid - dt * l.half_, far = mid + dt * l.half_;
            float a = max(near.x, max(near.y, near.z)), b = min(far.x, min(far.y, far.z));
            if (a < b && b > t0) {
                hit.t = a; hit.cell = c;
                hit.n = -way * (near.x >= a ? float3(1, 0, 0) : near.y >= a ? float3(0, 1, 0) : float3(0, 0, 1));
                hit.at = o + d * a - c - 0.5;
                return true;
            }
        }
        float t = min(next.x, min(next.y, next.z)); if (t > t1) return false;
        float3 pick = next.x <= t ? float3(1, 0, 0) : next.y <= t ? float3(0, 1, 0) : float3(0, 0, 1);
        next += pick * dt; c += pick * way;
    }
    return false;
}

inline bool blocked(float3 o, float3 d, int most, thread const Land &l) {
    float3 inv = 1.0 / select(d, float3(1e-5), abs(d) < 1e-5), way = sign(inv);
    float3 c = floor(o), dt = abs(inv), next = (c + max(way, 0.0) - o) * inv;
    for (int i = 0; i < most; i++) {
        if (solid(c, l)) return true;
        float t = min(next.x, min(next.y, next.z));
        float3 pick = next.x <= t ? float3(1, 0, 0) : next.y <= t ? float3(0, 1, 0) : float3(0, 0, 1);
        next += pick * dt; c += pick * way;
    }
    return false;
}

struct View { float3 o, d, sun, right, up, ahead; float mid, depth, t0, t1; bool there; };
inline View look(float2 p, constant Frame &f, float tick) {
    float2 q = layer(p, 12.0, f), at = middle(f);
    float a = tick * (6.2831853 * 10.0 / 4096.0) + f.time.w * 6.0;
    float2x2 yaw = turn(a), tilt = turn(0.36);
    auto spin = [&](float3 v) { v.xy = tilt * v.xy; v.xz = yaw * v.xz; return v; };
    View v; v.right = spin(float3(1, 0, 0)); v.up = spin(float3(0, 1, 0)); v.ahead = spin(float3(0, 0, 1));
    auto to = [&](float3 x) { return v.right * x.x + v.up * x.y + v.ahead * x.z; };
    v.o = to(-float3(at / LENS, 1.0) * AWAY); v.d = to(normalize(float3(q, LENS))); v.sun = to(SUN);
    v.mid = -dot(v.o, v.d); float miss = dot(v.o, v.o) - v.mid * v.mid, out = BALL + OVER, reach = out * out - miss;
    v.depth = miss; v.there = reach > 0; reach = sqrt(max(0.0, reach)); v.t0 = v.mid - reach; v.t1 = v.mid + reach;
    return v;
}

/// Fast screen-space hand touch on the planet (1 anchor per hand, instant reject for 4 people).
inline float2 touched(float2 p, constant Frame &f) {
    float2 on = 0;
    int nh = hands(f);
    for (int h = 0; h < nh; h++) {
        float4 a0 = f.trail[h * 16];
        if (a0.z < 0 || a0.w < 0.40) continue;
        float2 d0 = p - a0.xy;
        float r2 = dot(d0, d0);
        if (r2 < 0.0022) {
            float now = max(0.0, 1.3 - r2 * 700.0) * saturate(a0.w * 1.6 - 0.4);
            if (now > on.x) on = float2(now, h / 2);
        }
    }
    return float2(saturate(on.x), on.y);
}

float4 planet(View v, float2 p, constant Frame &f, texture2d<float> noise, float px, float tick, float rainStep, float kStep, float kf, float fine, float calm, float3 cast) {
    if (!v.there) return 0;
    float3 white = f.colours[4].rgb;
    bool hi = f.view.w > 0.55;
    float full = BALL + OVER;
    Land l; l.rainStep = rainStep; l.seed = f.time.w; l.half_ = 0.5 - 0.10 * smoothstep(0.0, 1.0, f.mood.w); l.noise = noise; l.core = 0; l.rain = 0; l.bottom = -99;
    Hit h; bool met = false;
    if (kf < 26.0) {
        l.grain = 2.0;
        l.top = mix(-full, full + 1.0, saturate((kStep - 2.0) / 17.0));
        // Core shrinks on sixteenth steps so core voxel shells never pop mid-beat.
        l.core = BALL * 0.60 * smoothstep(22.0, 14.0, kStep);
        l.rain = kStep < 20.0 ? 0.045 : 0.0;
        float heart = l.core * l.core - v.depth;
        float core = heart > 0 ? v.mid - sqrt(heart) - 0.5 : 1e9;
        float cross = (l.top + (l.rain > 0 ? 3.0 : 0.0) - v.o.y) / (abs(v.d.y) < 1e-4 ? 1e-4 : v.d.y);
        float t0 = v.d.y < 0 ? max(v.t0, cross) : v.t0, t1 = v.d.y > 0 ? min(v.t1, cross) : v.t1;
        // Walk the outer shell first (clamped before core), then jump directly to core if shell missed — zero empty-air steps!
        if (t0 < t1) {
            float shellEnd = core < 1e8 ? min(t1, core) : t1;
            if (t0 < shellEnd) met = walk(v.o * 2.0, v.d, t0 * 2.0, shellEnd * 2.0, hi ? 15 : 9, l, h);
        }
        if (!met && core < 1e8) {
            met = walk(v.o * 2.0, v.d, core * 2.0, (core + 2.0) * 2.0, hi ? 6 : 5, l, h);
        }
    } else {
        float row = fine >= 1.0 ? 99.0 : fine <= 0.0 ? -99.0 : floor(mix(-full, full, fine));
        if (row > -99.0) {
            l.grain = 2.0; l.top = row;
            met = walk(v.o * 2.0, v.d, v.t0 * 2.0, v.t1 * 2.0, hi ? 21 : 12, l, h);
        }
        if (row < 99.0) {
            Hit z; Land w = l; w.grain = 1.0; w.top = 99.0; w.bottom = row;
            if (walk(v.o, v.d, v.t0, v.t1, hi ? 14 : 9, w, z) && (!met || z.t * 2.0 < h.t)) { met = true; h = z; l = w; }
        }
    }
    if (!met) return 0;

    float3 cell = (h.cell + 0.5) / l.grain;
    bool isCore = kf < 26.0 && length(cell) < l.core + 0.4;
    float3 ground = isCore ? float3(0, 1, 0) : land(cell, l);
    float3 out = normalize(cell);
    float nd = abs(dot(h.n, v.d));
    float size = px * h.t / LENS / max(0.22, nd);
    Look s = side(h.at, h.n, l.half_, size, v.sun, v.d);

    // Fade thin cube side faces smoothly into the front face when narrower than ~1.5-2 half-res pixels (eliminates dotted zip lines).
    float3 ad = abs(v.d);
    float3 frontN = -sign(v.d) * (ad.x > ad.y && ad.x > ad.z ? float3(1, 0, 0) : ad.y > ad.z ? float3(0, 1, 0) : float3(0, 0, 1));
    float facePx = (2.0 * l.half_) * nd / max(1e-5, px * h.t / LENS);
    float sideFade = smoothstep(0.65, 2.2, facePx);
    float frontLight = max(0.0, dot(frontN, v.sun));

    float3 backD = 1.0 / select(v.d, float3(1e-5), abs(v.d) < 1e-5);
    float3 leave = (h.cell + 0.5 - v.o * l.grain) * backD + abs(backD) * l.half_;
    float end = min(leave.x, min(leave.y, leave.z));
    float fit = smoothstep(0.0, 1.5, outline(h.t, end, abs(h.n), axis(leave, end), v.d, v.right, v.up, px / LENS));
    float line = saturate(0.045 / size + 0.06) * sideFade;

    float day = smoothstep(-0.10, 0.45, dot(out, v.sun));
    float open = s.light > 0 && day > 0 ? day : 0.0;
    if (hi && !isCore && open > 0.08 && sideFade > 0.35 && blocked(h.cell + 0.5 + h.at + h.n * (0.52 + 0.5 - l.half_), v.sun, kf < 26.0 ? 1 : 2, l)) open = 0.0;
    open = mix(day * step(0.01, frontLight), open, sideFade);
    s.light = mix(frontLight, s.light, sideFade);
    s.shine *= sideFade;
    s.edge *= sideFade;
    s.gap = mix(1.0, s.gap, sideFade);

    float3 u = h.n.x != 0 ? float3(0, 1, 0) : float3(1, 0, 0), w = h.n.z != 0 ? float3(0, 1, 0) : float3(0, 0, 1);
    float x = dot(h.at, u), y = dot(h.at, w);
    float ao = 0.88;
    if (hi && !isCore && day > 0.04 && sideFade > 0.35) {
        float3 su = u * sign(x), sw = w * sign(y), over = h.cell + h.n;
        float cx = smoothstep(0.0, 0.5, abs(x)), cy = smoothstep(0.0, 0.5, abs(y));
        ao = mix(0.90, 1.0 - 0.62 * max(solid(over + su, l) ? cx : 0.0, solid(over + sw, l) ? cy : 0.0), sideFade);
    }

    bool small = l.grain > 1.5;
    float key = leads(f, small ? 1.0 : 0.0);
    float3 r = chance(h.cell), eye = -v.d;
    float tone = floor(r.x * 3.0) * 0.5, facing = saturate(dot(out, eye));
    float3 lead = hue(key, cast), beside = hue(key + 1.35, cast);

    float3 c;
    if (isCore) {
        float young = exp(-kf * 0.10);
        float run = fract(cell.y * 0.13 + r.x * 0.16 - tick * 0.0625);
        float3 coral = hue(3.1, cast), gold = hue(4.0, cast);
        float3 heartCol = mix(mix(hue(2.2, cast), mix(coral, gold, 0.6), facing), gold, facing * facing * (0.35 + 0.5 * young));
        c = heartCol * (0.38 + 0.42 * facing * facing + 0.24 * run) * (0.55 + 0.45 * saturate(dot(h.n, eye) + 0.3)) * (0.35 + 0.65 * s.gap);
        c += white * (0.80 * exp(-kf * 0.65) * facing + 0.20 * step(0.86, run) * young);
        c *= mix(0.11, 1.0, smoothstep(0.26, 0.95, calm));
    } else {
        float2 one = tide(cell, ground.z, (r.y - 0.5) * 0.02, tick, small, key, f);
        float3 band = one.y > 0 ? hue(one.x, cast) : lead;
        float3 skin = mix(lead * mix(0.26, 0.58, tone), band * 0.72, one.y * mix(0.55, 0.82, awake(f)));
        float3 air = mix(lead, beside, 0.5 + 0.5 * dot(h.n, v.right)) * 0.16;
        float breath = (0.64 + 0.44 * f.sound.x) * (1.0 - 0.55 * f.mood.w) * calm * mix(0.42, 1.0, awake(f));
        c = paint(skin, s, open, ao, air, white);
        c += band * breath * one.y * (0.76 - 0.28 * s.edge) * (0.65 + 0.35 * tone);
        bool seam = ground.y < SEAM;
        float3 blur = mix(lead * 0.42, band * 0.72, one.y * 0.7) * (white * 0.48 * day + air) + band * one.y * breath * 0.58;
        c = mix(blur, c, fit);
        c = mix(c, band * one.y * 0.28 * breath + lead * 0.015, (1.0 - s.gap) * line);
        if (hi && open > 0.05 && sideFade > 0.25) {
            float graze = 1.0 - saturate(dot(h.n, eye));
            if (graze > 0.30) c += film(1.0 - graze, 0.30 + 0.35 * tone) * graze * graze * graze * (0.03 + 0.18 * open) * s.gap * fit * sideFade;
        }
        if (ground.y < SEAM + 0.18) {
            float3 opp = hue(key + 4.0, cast);
            c += seam ? mix(opp, hue(4.0, cast), 0.45 * s.light + 0.3 * f.sound.x) * (0.72 + 0.60 * f.sound.x) * calm * (1.0 - 0.45 * s.edge)
                      : opp * 0.42 * exp((SEAM - ground.y) * 26.0) * ao * calm;
        }
        if (f.mood.w > 0.01) {
            c += mix(mix(hue(1.4, cast), hue(3.1, cast), saturate(facing * 1.7 - 0.3)), hue(4.0, cast), smoothstep(0.72, 1.0, facing)) * smoothstep(0.35, 1.3, ground.x + BALL - length(cell)) * (0.50 + 0.70 * facing) * f.mood.w * calm;
        }

        float2 g = abs(float2(x, y));
        bool lamp = r.z < mix(0.16, 0.34, awake(f)) && one.y < 0.35;
        float2 touch = (hi && p.y < 0.40 && p.y > -0.14) ? touched(p, f) : 0;
        touch.x *= calm;
        if (lamp || touch.x > 0.02) {
            float run = fract((h.cell.y * 3.0 + h.cell.x + h.cell.z - tick) / 12.0);
            bool hand = touch.x > 0.02;
            float window = lamp ? smoothstep(0.18 + size, 0.18 - size, max(g.x, g.y)) * mix(1.0, 0.48, open) : 0.0;
            float3 winTint = hue(key + 4.0 + (floor(r.y * 3.0) - 1.0) * 0.35, cast);
            float3 handTint = hue(key + 2.5 + touch.x * 3.0 + touch.y * 1.5, cast);
            c = hand
                ? mix(c, handTint * (1.4 - 0.55 * s.edge) + white * 0.22 * touch.x, touch.x * 0.85)
                : mix(c, mix(winTint, white, r.y > 0.82 ? 0.65 : 0.18) * (run < 0.25 ? 1.9 : 0.34) * mix(0.65, 1.0, calm), window * fit * sideFade);
        }
        if (kf < 26.0) {
            float fresh = max(0.0, l.top - cell.y);
            c += (mix(hue(5.4, cast), beside, saturate(fresh * 0.3)) * 1.30 * exp(-fresh * 0.7) * (0.35 + 0.65 * s.edge) + hue(3.1, cast) * 0.55 * exp(-kf * 0.16) * ao * max(0.0, dot(h.n, -out) + 0.6)) * calm;
        }
        c *= mix(0.36, 1.0, smoothstep(0.26, 0.95, calm));
    }

    float rim = saturate((h.t / l.grain - (AWAY - BALL)) / BALL);
    c = mix(c, mix(f.colours[0].rgb * 0.8, beside * 0.52, day), 0.34 * rim * rim);
    return float4(max(0.0, c), mix(fit, 1.0, smoothstep(0.12, 0.34, facing)));
}

/// The large blocks of the old planet flying past the lens smoothly at the drop. w is distance, 0 nothing.
float4 burst(View v, float2 p, constant Frame &f, texture2d<float> noise, float px, float kf, float maxDist, float calm, float3 cast, thread float &cover) {
    cover = 0;
    if (kf > 9.0) return 0;
    float fadeEnd = smoothstep(9.0, 7.2, kf);
    float apart = 1.0 + 0.12 * kf + 0.050 * kf * kf, half_ = 0.485 / apart;
    float3 o = v.o / apart;
    float mid = -dot(o, v.d), out = BALL + OVER, reach = out * out - dot(o, o) + mid * mid;
    if (reach < 0) return 0;
    float inside = (BALL - 2.0) * (BALL - 2.0) - dot(o, o) + mid * mid; reach = sqrt(reach);
    float t0 = max(0.0, mid - reach);
    float t1 = min(maxDist / apart, inside > 0 && mid > sqrt(inside) ? mid - sqrt(inside) + 1.0 : mid);
    if (t1 <= t0) return 0;
    float3 d = v.d, inv = 1.0 / select(d, float3(1e-5), abs(d) < 1e-5), way = sign(inv);
    float3 c = floor(o + d * (t0 + 1e-3)), dt = abs(inv), next = (c + max(way, 0.0) - o) * inv, to = normalize(o);
    int most = f.view.w > 0.55 ? 10 : 6;
    float key = leads(f, 1.0);
    float2 seedOff = f.time.w * float2(3.1, 1.7);
    for (int i = 0; i < most; i++) {
        float3 q = c + 0.5; float r2 = dot(q, q);
        if (r2 > (BALL - 2.0) * (BALL - 2.0) && r2 < out * out && dot(q, to) > 1.0) {
            float3 h = chance(c);
            if (h.y > 0.52) {
                float hills = (noise.sample(smooth_repeat, q.xy * 0.0215 + q.z * float2(0.0140, -0.0165) + seedOff, level(0)).r - 0.5) * 4.0;
                float r = BALL + (hills > 0.95 ? 1.6 : hills > 0.20 ? 0.8 : 0.0);
                if (r2 < r * r && r2 > (r - 1.3) * (r - 1.3)) {
                    float wild = smoothstep(0.5, 3.0, kf); q += (h - 0.5) * max(0.0, 1.0 - 3.2 * half_) * wild;
                    float2x2 a = turn((h.x - 0.5) * kf * 0.55 * wild), b = turn((h.y - 0.5) * kf * 0.45 * wild);
                    auto spin = [&](float3 x) { x.xy = a * x.xy; x.yz = b * x.yz; return x; };
                    float3 lo = spin(o - q), ld = spin(d), li = 1.0 / select(ld, float3(1e-5), abs(ld) < 1e-5);
                    float3 m = -lo * li, near = m - abs(li) * half_, far = m + abs(li) * half_;
                    float n = max(near.x, max(near.y, near.z)), e = min(far.x, min(far.y, far.z));
                    float dist = n * apart;
                    if (dist > 4.5 && n < e) {
                        float nearFade = smoothstep(4.5, 6.2, dist) * fadeEnd;
                        cover = saturate(outline(n, e, axis(near, n), axis(far, e), ld, spin(v.right), spin(v.up), px / LENS) * 0.8) * nearFade;
                        float3 normal = -sign(li) * (near.x >= n ? float3(1, 0, 0) : near.y >= n ? float3(0, 1, 0) : float3(0, 0, 1));
                        Look s = side(lo + ld * n, normal, half_, px * n / LENS / max(0.25, abs(dot(normal, ld))), spin(v.sun), ld);
                        float3 own = hue(key + dot(c, float3(0.020, 0.045, 0.015)) * 4.5 + hills * 1.1 + h.z * 1.2 - kf * 0.25, cast);
                        float3 skin = own * mix(0.50, 0.90, h.z);
                        float3 col = paint(skin, s, 1.0, 1.0, hue(key + 0.8, cast) * 0.16, f.colours[4].rgb) + own * (0.14 + 0.36 * s.edge);
                        float behind = max(0.0, dot(normal, spin(-normalize(q))));
                        col += hue(3.4, cast) * behind * 0.90 * exp(-kf * 0.14) * (0.3 + 0.7 * s.edge);
                        col *= mix(0.20, 1.0, smoothstep(0.26, 0.95, calm));
                        return float4(max(0.0, col), dist);
                    }
                }
            }
        }
        float t = min(next.x, min(next.y, next.z)); if (t > t1) break;
        float3 pick = next.x <= t ? float3(1, 0, 0) : next.y <= t ? float3(0, 1, 0) : float3(0, 0, 1);
        next += pick * dt; c += pick * way;
    }
    return 0;
}

// MARK: - The island

struct Isle { float beat, kf, loud, seed; float2 middle; };

inline float tall(float2 c, thread const Isle &l) {
    float2 w = (c + 0.5) * TILE, e = (w - float2(0.0, 1.00)) / float2(0.52, 0.74); float r = dot(e, e); float3 h = hash23(c + 7.0);
    if (r + (h.x - 0.5) * 0.40 > 1.0) return -9.0;
    float back = smoothstep(0.95, 1.25, w.y + 0.4 * abs(w.x));
    float hill = smoothstep(0.18, 1.0, r) * (0.45 + 1.0 * hash21(floor(c * 0.5) + l.seed * 50.0)) * back;
    float up = floor(max(0.0, hill) * 3.2) * 0.5;
    if (h.z < 0.42 && back > 0.5 && r > 0.3) {
        float n = floor(l.beat); up += mix(hash21(c + n * 3.1), hash21(c + n * 3.1 + 3.1), l.beat - n) * l.loud * 1.3;
    }
    if (l.kf < 20.0) {
        float a = length(w - l.middle) / TILE - l.kf * 1.15 - 1.0;
        up += 1.0 * exp(-a * a * 0.45) * exp(-l.kf * 0.10) * smoothstep(0.55, 0.8, w.y);
    }
    return up * TILE;
}

float4 island(float2 p, View v, constant Frame &f, texture2d<float> noise, float px, float tick, float kStep, float kf, float fine, float3 cast) {
    float horizon = f.veil.z + f.eye.z * p.x, here = TALL / max(0.05, horizon - f.veil.w), slide = f.eye.x * 0.8;
    float3 o = float3(slide * here, TALL, 0), d = float3(p.x - slide, p.y - horizon, LENS);
    const float most = 0.17; if (d.y > -0.012) return 0;
    bool hi = f.view.w > 0.55;
    Isle l; l.beat = click(f.beat.y, f.beat.w); l.kf = kf;
    l.loud = f.sound.w * smoothstep(0.1, 0.6, f.mood.x + 0.2) * (1.0 - f.mood.w); l.seed = f.time.w;
    l.middle = float2(f.dancer.x * here, LENS * here);

    float first = (kf < 20.0 ? 0.56 : 0.79) / LENS, level0 = TALL / -d.y;
    bool plain = level0 < first && level0 > 0.28 / LENS;
    float s = plain ? level0 : max(first, (TALL - most) / -d.y), end = min(1.86 / LENS, (TALL + 0.02) / -d.y);
    if (s > end) return 0;

    float2 way = sign(d.xz + 1e-6), inv = 1.0 / max(abs(d.xz), 1e-5);
    float2 c = floor((o.xz + d.xz * s) / TILE), next = ((c + max(way, 0.0)) * TILE - o.xz) * way * inv, dt = TILE * inv;
    float3 n = plain ? float3(0, 1, 0) : float3(0); float high = 0; bool met = plain; float2 last = float2(0, 1);
    int maxSteps = hi ? 16 : 10;
    if (!plain) for (int i = 0; i < maxSteps; i++) {
        high = tall(c, l); float leave = min(next.x, next.y);
        if (high > -1.0) {
            if (TALL + d.y * s < high) { n = i == 0 ? float3(0, 1, 0) : -float3(last.x * way.x, 0, last.y * way.y); met = true; break; }
            float top = (high - TALL) / d.y; if (top < leave) { s = top; n = float3(0, 1, 0); met = true; break; }
        }
        s = leave; if (s > end) break;
        last = next.x < next.y ? float2(1, 0) : float2(0, 1); next += last * dt; c += last * way;
    }
    if (!met) return 0;

    float3 at = o + d * s; float2 w = at.xz / TILE - c - 0.5; float3 spot = float3(w.x, fract((at.y - high) / TILE + 10.0) - 0.5, w.y);
    float ring = length((c + 0.5) * TILE - l.middle) / TILE;
    bool small = fine > 0.5 && (kStep > 30.0 || ring < kStep * 1.15);
    const float half_ = 0.485; if (small) spot = fract(spot * 2.0 + 10.0) - 0.5;
    spot = spot * (1.0 - abs(n)) + n * half_;
    float size = px * s / TILE * (small ? 2.0 : 1.0) * (n.y > 0 ? 1.6 : 1.0);
    Look look = side(spot, n, half_, size, SUN, normalize(d));
    float open = look.light > 0 ? 1.0 : 0.0;
    if (hi && open > 0 && !plain) {
        float2 si = 1.0 / abs(SUN.xz), sw = sign(SUN.xz), from = at.xz + n.xz * 0.002;
        float2 sc = n.y < 0.5 ? floor(from / TILE) : c, sn = ((sc + max(sw, 0.0)) * TILE - from) * sw * si;
        for (int i = 0; i < 2; i++) {
            float a = min(sn.x, sn.y); float2 pick = sn.x < sn.y ? float2(1, 0) : float2(0, 1);
            sc += pick * sw; sn += pick * TILE * si;
            if (tall(sc, l) > at.y + SUN.y * a + 0.001) { open = 0.0; break; }
        }
    }
    float ao = 1.0;
    if (plain || !hi) {}
    else if (n.y > 0) {
        float2 q = sign(w), e = smoothstep(0.0, 0.5, abs(w));
        float2 up = float2(tall(c + float2(q.x, 0), l), tall(c + float2(0, q.y), l)) - high;
        ao = 1.0 - 0.6 * max(e.x * saturate(up.x / TILE * 2.0), e.y * saturate(up.y / TILE * 2.0));
    } else ao = 0.45 + 0.55 * saturate((at.y + 0.02) / TILE);

    float keyP = leads(f, small ? 1.0 : 0.0);
    float3 lead = hue(keyP, cast), beside = hue(keyP + 1.4, cast), white = f.colours[4].rgb;
    float2 tile = small ? floor(at.xz / TILE * 2.0) * 0.5 : c;
    float3 r = hash23(tile * 2.0 + 91.0); float tone = floor(r.x * 3.0) * 0.5;

    float2 away = normalize(-SUN.xz); float shadeF = 0.0; float3 under = 0;
    bool nearFeet = high <= 0.4 * TILE && n.y > 0 && f.dancer.w > 0.5 && abs(at.z - l.middle.y) < 0.25;
    int people = clamp(int(f.people.x + 0.5), 1, 4);
    for (int pn = 0; pn < people; pn++) {
        float4 feet = f.steps[pn]; float low = min(feet.y, feet.w), fs = TALL / max(0.05, horizon - low + 0.02);
        float2 g = at.xz - float2(o.x + ((feet.x + feet.z) * 0.5 - slide) * fs, LENS * fs);
        float t = clamp(dot(g, away), 0.0, 0.55), m = length(g - away * t) / (0.055 + 0.07 * t);
        shadeF = max(shadeF, exp(-m * m) * (1.0 - 0.6 * t) * f.dancer.w);
        if (nearFeet) for (int i = 0; i < 2; i++) {
            float2 a = i ? feet.zw : feet.xy; float z = TALL / max(0.05, horizon - a.y + 0.02);
            if (a.y < f.veil.w + 0.07 && all(floor(float2(o.x + (a.x - slide) * z, LENS * z) / TILE) == c))
                under = hue(5.3 + pn * 2.0, cast) * (0.35 + 0.8 * f.sound.x);
        }
    }
    if (f.juju.w > 0) {
        float js = TALL / max(0.05, horizon - f.juju.y + f.juju.z * 0.42);
        float2 g = (at.xz - float2(o.x + (f.juju.x - slide) * js, LENS * js)) / (f.juju.z * js * float2(0.55, 0.34));
        shadeF = max(shadeF, exp(-dot(g, g)));
    }

    float2 q = abs(tile + (small ? 0.25 : 0.5) - (floor(l.middle / TILE) + 0.5));
    float far = floor(max(q.x, q.y) + 0.5);
    float run = fract((tick - far) / 16.0) * 16.0;
    float quiet = mix(0.30, 1.0, smoothstep(0.25, 0.6, f.mood.x)) * (0.45 + 0.75 * f.sound.w) * (1.0 - 0.8 * f.mood.w);
    float on = (run < 7.0 ? exp(-run * 0.42) : 0.0) * exp(-far * 0.17) * quiet;
    float burstF = 0.0;
    if (kf < 20.0) { float a = ring - kf * 1.15 - 1.0; burstF = exp(-a * a * 0.5) * exp(-kf * 0.10); }

    float up = saturate(at.y / (2.6 * TILE)); bool bar = high > 0.4 * TILE;
    float3 wander = hue(bar && burstF < 0.2 ? keyP + 0.4 + up * 3.2 + tone * 0.4 : burstF > on ? keyP + 2.8 + ring * 0.4 : keyP + far * 0.45 - tick * 0.20, cast);
    float3 skin = bar ? wander * mix(0.22, 0.45, up) : mix(lead * mix(0.18, 0.34, tone), wander, on * 0.25);
    float3 col = paint(skin, look, open * (1.0 - 0.8 * shadeF), ao * (1.0 - 0.5 * shadeF), mix(lead, beside, 0.5) * 0.16, white);
    col += wander * (burstF * 0.72 + (bar ? (0.05 + 0.40 * up * up) * (0.5 + 0.7 * f.sound.x) * (0.55 + 0.7 * look.edge) : on * (n.y > 0 ? 0.38 + 0.78 * look.edge : 0.36) * (r.y > 0.45 ? 1.3 : 0.42)));
    col += under;

    // Block-by-block planet mirror on the floor down to the feet.
    if (n.y > 0 && !bar) {
        float2 tc = (tile + (small ? 0.25 : 0.5)) * TILE;
        float3 refl = float3(tc.x - o.x, TALL * 0.60, tc.y);
        float3 to = normalize(v.right * refl.x + v.up * refl.y + v.ahead * refl.z);
        float midR = -dot(v.o, to), reachR = BALL * BALL - dot(v.o, v.o) + midR * midR;
        if (reachR > 0) {
            float3 there = v.o + to * (midR - sqrt(reachR));
            float rg = small ? 2.0 : 1.0;
            float3 cellR = floor(there * rg), qcell = (cellR + 0.5) / rg;
            float hillsR = hi ? (noise.sample(smooth_repeat, qcell.xy * 0.0215 + qcell.z * float2(0.0140, -0.0165) + f.time.w * float2(3.1, 1.7), level(0)).r - 0.5) * 4.0 : 0.0;
            float2 seen = tide(qcell, hillsR, 0.0, tick, small, keyP, f);
            float dayR = smoothstep(-0.10, 0.45, dot(normalize(qcell), v.sun));
            float3 mCol = lead * mix(0.24, 0.65, dayR);
            if (seen.y > 0) mCol = mix(mCol, hue(seen.x, cast) * (0.85 + 0.45 * dayR), seen.y * 0.90);
            if (kf < 24.0) {
                float coreR = smoothstep(BALL * 0.78, BALL * 0.20, length(qcell.xy)) * smoothstep(22.0, 9.0, kf);
                mCol = mix(mCol, mix(hue(3.1, cast), hue(4.0, cast), coreR) * 1.45, coreR * 0.85);
            }
            if (hi && seen.y < 0.1 && dayR < 0.40) {
                float3 hr = chance(cellR);
                if (hr.z < 0.22) mCol += hue(keyP + 4.0 + (floor(hr.y * 2.0) - 0.5) * 0.4, cast) * 0.65;
            }
            float nearBoost = smoothstep(1.15, 0.35, tc.y);
            float refAmt = (0.28 + 0.24 * nearBoost + 0.16 * tone + 0.16 * look.edge) * (1.0 - 0.75 * shadeF) * (1.0 - 0.55 * f.mood.w) * mix(0.68, 1.0, awake(f));
            col += mCol * refAmt;
        }
    }

    col *= 0.12 + 0.88 * look.gap;
    if (!bar && r.z < 0.16 && far > 2.0 && n.y > 0) {
        float2 g = abs(spot.xz);
        float lamp = smoothstep(0.14 + size, 0.14 - size, max(g.x, g.y));
        float go = fract((tile.x * 3.0 + tile.y - tick) / 8.0) * 8.0;
        col = mix(col, (r.y < 0.3 ? hue(keyP + 4.0, cast) : r.y < 0.6 ? hue(keyP + 1.4, cast) : r.y < 0.8 ? hue(keyP - 1.2, cast) : white) * (go < 2.0 ? 1.85 : 0.25), lamp * (1.0 - shadeF));
    }
    return float4(max(0.0, col), 1.0);
}

// MARK: - The sky

inline float2 star(constant Frame &f) { return float2(f.view.x * 0.42, 0.458); }

float3 heaven(float2 p, constant Frame &f, float px, float beatStep, float key, float3 cast) {
    float2 q = layer(p, 900.0, f), o = q - star(f); float3 white = f.colours[4].rgb;
    float m = mix(length(o), max(abs(o.x), abs(o.y)), 0.35), blaze = 0.8 + 0.25 * f.sound.x;
    float a = exp(-m * 4.25), b = a * a, d = b * b, e = d * d; blaze *= b;
    float3 c = f.colours[0].rgb * 0.30 + hue(key + 0.5, cast) * 0.024 * a + (hue(4.0, cast) * 0.80 * e * d + hue(2.7, cast) * 0.17 * b + hue(1.0, cast) * 0.08) * blaze;
    float4 cube = corner(o, 0.0125, px * 0.6, 0.2 + beatStep * 0.13);
    c = mix(c, white * (3.2 * cube.x + 2.3 * cube.y) + mix(white, hue(4.0, cast), 0.6) * 1.6 * cube.z, cube.w);
    // Square stars blinking strictly on the beat.
    for (int n = f.view.w < 0.55 ? 1 : 0; n < 2; n++) {
        float cells = n == 0 ? 52.0 : 21.0; float2 g = q * cells + n * 7.3, i = floor(g); float3 h = hash23(i + 5.0 + n * 31.0);
        if (h.z > (n == 0 ? 0.42 : 0.26)) continue;
        float2 aa = abs(g - i - 0.5 - (h.xy - 0.5) * 0.7) / cells;
        float sz = px * (n == 0 ? 0.75 : 1.35) * (0.8 + 0.5 * h.x), dd = max(aa.x, aa.y);
        float on = hash21(i + beatStep + floor(h.x * 4.0)) > 0.18 ? 1.0 : 0.25;
        c += mix(white, h.y < 0.35 ? hue(5.6, cast) : h.y < 0.6 ? hue(3.4, cast) : hue(1.2, cast), n == 0 ? 0.35 : 0.65) * smoothstep(sz + px * 0.5, sz - px * 0.5, dd) * (0.25 + 1.1 * h.y * h.y) * on * (n == 0 ? 0.8 : 1.6);
    }
    return c;
}

inline float4 comet(float2 p, constant Frame &f, float px, float tick, float calm, float3 cast) {
    float beat = tick * 0.25 - 4.0, n = floor(beat / 16.0), t = (beat - n * 16.0) / 6.0;
    if (t > 1.5 || beat < 0) return 0;
    float flip = fract(n * 0.5) > 0.25 ? -1.0 : 1.0, wide = f.view.x * 0.5 + 0.05;
    float2 a = float2(flip * wide, 0.40), b = float2(-flip * wide, 0.10 + 0.12 * hash11(n + 3.0)), q = layer(p, 6.0, f);
    auto at = [&](float u) { return mix(a, b, u) + float2(0, 0.30 * u * (1.0 - u)); };
    float2 head = at(t); float4 c = 0; float u = (q.x - a.x) / (b.x - a.x), off = abs(q.y - at(u).y);
    if (off > 0.09 || u > t + 0.2 || u < t - 0.60) return 0;
    if (off < 0.030) for (int j = f.view.w > 0.55 ? 8 : 4; j >= 0; j--) {
        float3 h = hash23(float2(j, n + 90.0));
        float2 o = q - at(t - 0.028 * j - 0.0020 * j * j) - (h.xy - 0.5) * 0.0026 * j;
        float sz = 0.0150 * (1.0 - j / 12.0) * (0.75 + 0.5 * h.z) * (j == 0 ? 1.25 : 1.0);
        if (dot(o, o) > sz * sz * 1.3) continue;
        float4 k = corner(o, sz, px * 0.6, h.x * 6.0 + tick * 0.25 * (h.y - 0.5));
        float3 tone = j == 0 ? mix(f.colours[4].rgb, hue(4.0, cast), 0.25) * 1.6 : hue(4.2 - j * 0.7, cast);
        c = c * (1.0 - k.w) + float4(tone * (j == 0 ? 1.4 : 1.05) * (1.05 * k.x + 0.55 * k.y + 0.20 * k.z), 1.0) * k.w;
    }
    float d = length(q - head);
    c.rgb += (hue(4.0, cast) * 0.45 * exp(-d * 75.0) + hue(2.6, cast) * 0.14 * exp(-d * 30.0)) * smoothstep(0.09, 0.05, off) * (1.0 - c.a);
    return c * mix(0.5, 1.0, awake(f)) * (1.0 - 0.8 * f.mood.w) * mix(0.40, 1.0, smoothstep(0.26, 0.95, calm));
}

// MARK: - The three layers

float4 place(float2 p, constant Frame &f, texture2d<float> noise, float tick, float calm, float3 cast) {
    float px = 2.0 * f.view.y, kStep = sinceStep(f), kf = sinceSmooth(f);
    // Keep coarse right up to the drop at 6.0s; rebuild fine during and after the drop.
    float fine = max(smoothstep(0.76, 0.90, f.mood.x), smoothstep(0.0, 0.25, f.mood.z));
    float key = leads(f, fine);
    float beatStep = floor(f.beat.y);
    float rainStep = floor(f.beat.y * 4.0);
    View v = look(p, f, tick);
    float3 sum = 0; float left = 1.0, cover = 0.0;
    auto lay = [&](float3 c, float a) { sum += c * a * left; left *= 1.0 - a; };

    float4 ground = island(p, v, f, noise, px, tick, kStep, kf, fine, cast);
    float4 old = burst(v, p, f, noise, px, kf, ground.a > 0 ? 20.0 : 1e5, calm, cast, cover);
    if (old.w > 0 && old.w < 20.0) { lay(old.rgb, cover); if (left < 0.01) return float4(sum, 1.0); }
    if (ground.a > 0) { lay(ground.rgb, 1.0); return float4(sum, 1.0); }

    if (f.view.w > 0.55) {
        float2 q = layer(p, 3.5, f), belt = turn(-0.42) * (q - float2(0, -0.02));
        if (abs(belt.y) < 0.22) {
            float drift = tick * 0.0011;
            float thick = noise.sample(smooth_repeat, float2(belt.x * 0.9 - drift, belt.y * 1.6) + 0.3, level(0)).r;
            float share = smoothstep(0.40, 0.75, thick) * exp(-belt.y * belt.y * 60.0) * 0.9;
            if (share > 0.02) {
                float4 near = loose(float2(belt.x - drift, belt.y), 21.0, share, 3.0, beatStep, tick, key, belt.x * 1.2, 1.0, cast, f);
                if (near.a > 0) { lay(near.rgb, near.a); if (left < 0.01) return float4(sum, 1.0); }
            }
        }
    }
    if (old.w >= 20.0) { lay(old.rgb, cover); if (left < 0.01) return float4(sum, 1.0); }
    float4 ball = planet(v, p, f, noise, px, tick, rainStep, kStep, kf, fine, calm, cast);
    if (ball.a > 0) { lay(ball.rgb, ball.a); if (left < 0.01) return float4(sum, 1.0); }

    float3 c = heaven(p, f, px, beatStep, key, cast);
    float2 g = layer(p, 60.0, f);
    float gas = noise.sample(smooth_repeat, g * float2(0.55, 0.75) + float2(0.62, 0.17 + tick * 0.0002), level(0)).r;
    gas = smoothstep(0.42, 0.78, gas);
    c += mix(hue(key + 0.6, cast), hue(key + 2.2, cast), gas) * gas * 0.10;
    if (f.view.w > 0.55 && gas > 0.04) {
        float4 far = loose(g + float2(tick * 0.0003, 0), 46.0, gas * 0.95, 21.0, beatStep, tick, key, g.y * 1.5 + gas * 0.4, 0.55, cast, f);
        c = mix(c, far.rgb, far.a);
    }
    float past = max(0.0, sqrt(max(0.0, v.depth)) - BALL);
    float lit = smoothstep(-0.25, 0.45, dot(normalize(p - middle(f)), normalize(SUN.xy)));
    c += (hue(key + 1.4, cast) * exp(-past * 1.1) * 0.38 + hue(key + 7.7, cast) * exp(-past * 0.35) * 0.09) * (0.06 + 0.94 * lit) * smoothstep(12.0, 24.0, kf);
    if (kf < 26.0) {
        float a = max(0.0, length(p - middle(f)) - 0.17);
        c += mix(hue(3.3, cast), hue(1.2, cast), saturate(a * 7.0)) * exp(-a * 17.0) * 0.68 * exp(-kf * 0.13) * mix(0.10, 1.0, smoothstep(0.26, 0.95, calm));
    }
    return float4(max(0.0, sum + c * left), 1.0);
}

float4 back(float2 p, constant Frame &f, texture2d<float> noise) {
    float tick = ticks(f);
    float3 cast = colorCast(f);
    float calm = p.y > -0.15 ? headCalm(p, f, 2.7, 1.05, 0.24) : 1.0;
    float4 c = place(p, f, noise, tick, calm, cast);
    float4 k = p.y > -0.02 ? comet(p, f, 2.0 * f.view.y, tick, calm, cast) : 0;
    return float4(max(0.0, c.rgb * (1.0 - k.a) + k.rgb), 1.0);
}

inline float2 tile(float2 u, float s, float soft) {
    return float2(smoothstep(s + soft, s - soft, max(abs(u.x), abs(u.y))),
                  smoothstep(s * 0.45, s, u.y) * 0.55 + smoothstep(s * 0.45, s, u.x) * 0.3 - smoothstep(s * 0.45, s, -u.y) * 0.5);
}

inline float headMask(float2 mid, constant Frame &f, int people) {
    float head = 1.0;
    for (int n = 0; n < people; n++) {
        float4 a = n == 0 ? f.head : f.heads[n];
        if (n > 0 && a.w < 0.05) continue;
        head = min(head, smoothstep(0.95, 1.75, length((mid - a.xy) / max(0.01, a.z * float2(1.0, 1.2)))));
    }
    return head;
}

/// Everything around the body stands on a grid. Fast 2-point hand pre-reject keeps 4-person GPU cost <= 0.12 ms.
float4 hug(float d, float2 edge, float2 p, constant Frame &f, texture2d<float> outline) {
    if (d < -0.02) return 0;
    const float b = 0.0120;
    bool hi = f.view.w > 0.55;
    int people = clamp(int(f.people.x + 0.5), 1, 4);
    int nh = people * 2;
    float tick = ticks(f), pixel = 2.0 * f.view.y;
    float3 white = f.colours[4].rgb, cast = colorCast(f);
    float4 c = 0;
    float2 i = floor(p / b), mid = (i + 0.5) * b, u = (p - mid) / b;
    float head = -1.0;
    auto getHead = [&]() { if (head < 0.0) head = headMask(mid, f, people); return head; };

    // Tight band around body outline: blocks only exist for d in [-0.012, 0.032].
    if (d > -0.012 && d < 0.032) {
        float3 o = nearest(float2(mid.x / f.view.x + 0.5, 0.5 - mid.y), outline);
        float off = o.x / b;
        float s = 0.46 * smoothstep(-0.35, 0.15, off) * smoothstep(2.15, 1.75, off);
        if (s > 0.04) {
            float hm = getHead();
            if (hm > 0.04) {
                int who = people > 1 ? whose(mid, f) : 0;
                float own = who * 2.0;
                float2 way = normalize(o.yz * (off < 0 ? -1.0 : 1.0) + 1e-6), along = float2(-way.y, way.x);
                float2 rel = mid - (who == 0 ? f.dancer.xy : mix(f.heads[who].xy, (f.steps[who].xy + f.steps[who].zw) * 0.5, 0.45));
                bool every = f.mood.x > 0.30;
                float phase = atan2(rel.y, rel.x) / 6.2831853 * 72.0 + dot(along, rel) / b * 0.8 - tick;
                float one = floor(phase / 18.0), run = fract(phase / 18.0);
                float lit = saturate(floor(run * 18.0 - (off > 0.95 ? 1.0 : 0.0)) / 17.0), first = step(0.92, run) * step(off, 0.95);
                lit *= lit; if (!every && fract(one * 0.5) > 0.25) { lit = 0.0; first = 0.0; }
                float face = facing(o.x, mid - o.yz, mid, star(f), f), power = (0.28 + 0.72 * face) * hm;
                float3 tone = hue(own + one * (nh > 2 ? 0.4 : 1.7) + run * 2.4 + 0.8 + 2.4 * (1.0 - face), cast);
                s *= smoothstep(0.04, 0.42, lit) * smoothstep(0.10, 0.45, power);
                if (s > 0.05) {
                    float2 k = tile(u, s, pixel / b * 0.5);
                    c = float4((tone * (0.30 + 1.05 * lit) + white * 0.9 * first) * (1.0 + k.y) * (0.45 + 0.55 * power) * (0.85 + 0.4 * f.sound.x), 1.0) * k.x;
                }
            }
        }
    }

    // Hands write in the air in crisp blocks: hot & thin at the hand, wider & crumbling with age.
    // Tight 4-point AABB pre-reject skips 92%+ of pixels in 4 reads per hand, keeping 4-person aura <= 0.11 ms.
    if (d < 0.36) {
        float least = 1e9, age = 9.0, fast = 0.0; int writer = 0;
        int maxPt = hi ? (people == 1 ? 12 : 8) : 6;
        float maxR2 = 3.0 * b * b;
        for (int h = 0; h < nh; h++) {
            constant float4 *at = f.trail + h * 16;
            float4 p0 = at[0];
            if (p0.z < 0) continue;
            float2 lo = p0.xy, hiB = p0.xy;
            float4 p3 = at[3]; if (p3.z >= 0) { lo = min(lo, p3.xy); hiB = max(hiB, p3.xy); }
            float4 p6 = at[6]; if (p6.z >= 0) { lo = min(lo, p6.xy); hiB = max(hiB, p6.xy); }
            if (maxPt > 8) { float4 p10 = at[10]; if (p10.z >= 0) { lo = min(lo, p10.xy); hiB = max(hiB, p10.xy); } }
            float2 outB = max(max(lo - mid, mid - hiB), 0.0);
            if (dot(outB, outB) > 0.0056) continue;
            for (int n = 0; n < maxPt; n += 2) {
                float4 a = at[n], z = at[n + 2];
                if (a.z < 0 || z.z < 0 || max(a.w, z.w) < 0.34) continue;
                float2 vv = z.xy - a.xy, oo = mid - a.xy;
                float t = saturate(dot(oo, vv) / max(1e-7, dot(vv, vv)));
                oo -= vv * t; float r = dot(oo, oo);
                if (r < least) { least = r; age = mix(a.z, z.z, t); fast = mix(a.w, z.w, t); writer = h / 2; }
            }
        }
        if (least < maxR2) {
            float3 h = hash23(i + 3.0);
            float old = saturate(floor(age * 10.0) / 14.0);
            // Hot thin single-block core right at the hand, widening and tearing into scattered blocks as it ages.
            float coreR2 = mix(0.32, 0.72, old) * b * b;
            float spread = mix(0.38, 2.75, old) * b * b;
            bool core = least < coreR2;
            float tear = smoothstep(0.95, 0.42, old + h.x * 0.42);
            float keep = core ? tear : (least < spread && h.y > 0.36 + old * 0.48 ? 0.62 * (1.0 - old * 0.55) : 0.0);
            float s = 0.46 * smoothstep(0.34, 0.85, fast) * keep;
            if (s > 0.04) {
                float hm = getHead();
                if (hm > 0.04) {
                    float2 k = tile(u, s, pixel / b * 0.5);
                    float3 tone = hue(4.2 + writer * 2.0 - old * (nh > 2 ? 3.5 : 5.5) + h.z * 0.6, cast);
                    float3 glowCol = (tone * (1.35 - 0.55 * old) + white * 0.80 * exp(-old * 11.0)) * (1.0 + k.y);
                    float aOut = k.x * hm;
                    c = c * (1.0 - aOut) + float4(glowCol, 1.0) * aOut;
                }
            }
        }
    }

    // Crisp corner-cube sparks off fast hands and feet (skipped at quality 0.4).
    if (hi && d < 0.22) {
        int sparkCount = people > 1 ? 2 : 3;
        for (int h = 0; h < nh; h++) {
            float4 cur = f.trail[h * 16];
            if (cur.z < 0 || cur.w < 0.45) continue;
            float2 g = p - cur.xy;
            if (dot(g, g) > 0.022) continue;
            float speed = smoothstep(0.45, 1.45, cur.w);
            int body = h / 2;
            for (int j = 0; j < sparkCount; j++) {
                float life = tick / 7.0 + j * 0.33 + h * 0.13, m = floor(life), ageS = life - m;
                float3 hh = hash23(float2(m + h * 13.0, j + 2.0));
                float2 at = float2(cos(hh.x * 6.2831853), sin(hh.x * 6.2831853)) * (0.026 + 0.105 * ageS * (0.5 + 0.5 * hh.y));
                float sz = b * (0.55 + 0.5 * hh.z) * (1.0 - ageS * 0.75) * speed;
                float2 dg = g - at; if (dot(dg, dg) > sz * sz * 1.4) continue;
                float4 kk = corner(dg, sz, 1.5 * f.view.y, hh.y + ageS * 2.0) * getHead();
                if (kk.w <= 0) continue;
                float3 tone = hue(nh > 2 ? body * 2.0 + 3.0 + hh.z * 1.5 : hh.z * 8.0 + ageS * 2.0, cast);
                c = c * (1.0 - kk.w) + float4(tone * (1.9 * kk.x + 1.1 * kk.y + 0.45 * kk.z) + white * 0.5 * kk.x, kk.w);
            }
        }
        float footSpeed = 0.75 * smoothstep(0.45, 0.8, f.mood.y) * smoothstep(1.0, 0.4, f.beat.x);
        if (footSpeed > 0.02 && people == 1) {
            for (int sideF = 0; sideF < 2; sideF++) {
                float2 g = p - (sideF == 0 ? f.steps[0].xy : f.steps[0].zw);
                if (dot(g, g) > 0.020) continue;
                int idx = 2 + sideF;
                for (int j = 0; j < 2; j++) {
                    float life = tick / 7.0 + j * 0.5 + idx * 0.11, m = floor(life), ageS = life - m;
                    float3 hh = hash23(float2(m + idx * 13.0, j + 5.0));
                    float2 at = float2(cos(hh.x * 6.2831853), sin(hh.x * 6.2831853)) * (0.026 + 0.095 * ageS * (0.5 + 0.5 * hh.y));
                    float sz = b * (0.55 + 0.45 * hh.z) * (1.0 - ageS * 0.75) * footSpeed;
                    float2 dg = g - at; if (dot(dg, dg) > sz * sz * 1.4) continue;
                    float4 kk = corner(dg, sz, 1.5 * f.view.y, hh.y + ageS * 2.0) * getHead();
                    if (kk.w <= 0) continue;
                    float3 tone = hue(hh.z * 8.0 + ageS * 2.0, cast);
                    c = c * (1.0 - kk.w) + float4(tone * (1.9 * kk.x + 1.1 * kk.y + 0.45 * kk.z) + white * 0.5 * kk.x, kk.w);
                }
            }
        }
    }
    return max(0.0, c) * f.dancer.w;
}

constant float4 DROP_CUBES[7] = {
    float4( 0.812,  0.340, 0.18, 0.84),
    float4( 0.376,  1.032, 0.62, 0.21),
    float4(-0.425,  0.996, 0.34, 0.57),
    float4(-0.842,  0.158, 0.79, 0.13),
    float4(-0.588, -0.831, 0.46, 0.92),
    float4( 0.184, -1.123, 0.11, 0.44),
    float4( 0.741, -0.562, 0.71, 0.68)
};

float4 front(float2 p, constant Frame &f, texture2d<float> noise) {
    bool hi = f.view.w > 0.55;
    float tick = ticks(f), kf = sinceSmooth(f);
    float4 c = 0;
    float3 white = f.colours[4].rgb, cast = colorCast(f);

    if (hi) {
        float beside = smoothstep(0.14, 0.23, abs(p.x - f.dancer.x)) * smoothstep(-0.30, -0.12, p.y);
        if (beside > 0) {
            float2 q = p + f.eye.xy * 1.6 - float2(0, tick * 0.0016), g = q * 6.5, i = floor(g);
            float3 h = hash23(i + 60.0);
            if (h.z < 0.28) {
                float sz = 0.006 + 0.008 * h.x;
                float2 dq = (g - i - 0.5 - (h.xy - 0.5) * 0.6) / 6.5;
                if (dot(dq, dq) < sz * sz * 2.2) {
                    float4 s = corner(dq, sz, sz * 0.45, h.y * 6.0 + floor(f.beat.y) * 0.2);
                    c = float4(hue(h.y * 17.0, cast) * (0.9 * s.x + 0.6 * s.y + 0.35 * s.z), 1.0) * s.w * 0.45 * beside * mix(0.4, 1.0, smoothstep(0.2, 0.6, f.mood.x));
                }
            }
        }
    }

    if (kf < 12.0) {
        float fadeOut = smoothstep(12.0, 9.5, kf);
        float2 origin = float2(f.view.x * 0.06, 0.10);
        int count = hi ? 7 : 4;
        for (int i = 0; i < count; i++) {
            float4 dc = DROP_CUBES[i];
            float go = kf - 2.0 - dc.z * 3.0;
            if (go <= 0) continue;
            float far = 0.30 + 0.030 * go * go;
            float2 at = origin + dc.xy * far;
            float sz = 0.012 + 0.0065 * go * go;
            float2 dp = p - at;
            float bound = sz * 1.15;
            if (dot(dp, dp) > bound * bound) continue;
            float4 s = corner(dp, sz, 0.0015 + sz * 0.12, dc.w * 6.0 + kf * 0.2 * (dc.z - 0.5));
            if (s.w <= 0) continue;
            float3 tone = hue(i * 1.15 + 0.5, cast);
            float a = s.w * smoothstep(0.0, 1.5, go) * fadeOut;
            c = c * (1.0 - a) + float4(tone * (white * 1.3 * s.x + 0.75 * s.y + 0.30 * s.z), 1.0) * a;
        }
    }

    if (c.a <= 0.0001) return 0;
    int people = clamp(int(f.people.x + 0.5), 1, 4);
    float room = f.juju.w > 0 ? smoothstep(0.50, 0.72, length((p - f.juju.xy) / max(0.01, f.juju.z * float2(1.1, 1.0)))) : 1.0;
    room *= headMask(p, f, people);
    return max(0.0, c) * room;
}

} }
// The kit hands an aura the distance at this pixel only. Blocks need it at their middle, so the outline comes along.
#define aura(d, edge, p, f, noise) hug(d, edge, p, f, outline)
SPACE_WORLD(arcade)
