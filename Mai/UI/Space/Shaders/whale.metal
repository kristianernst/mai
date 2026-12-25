// name: Deep Blue
// for: indie, alternative, dream pop, shoegaze, post-rock
// colours: #020A16 #0A3F73 #2C93D2 #A6E1F2 #FFC2AB
// ground: none
// echoes: 0.10
//
// Deep water that is space at the same time. One light, far above. A humpback comes out of the dark, passes behind the dancer
// with one stroke of the tail every two bars, and is gone. At the drop it rises from below, with light between the folds of its throat.
#include "Space.h"

namespace space { namespace whale {

// MARK: - The animal
//
// Whale space: the whale is 1 long, +x is ahead, +y is its back, z its side. A curved spine with analytic cross-sections, and blades for
// the fins. A ray only looks for it inside tight per-part boxes.

constant float NOSE = 0.42;     // where the snout is
constant float EYE = 1.25;      // from the lens to the dancer, in heights of the view

inline float sq(float x) { return x * x; }
inline half sqh(half x) { return x * x; }

/// Cross-sections from the snout to the tail: height above the spine, depth below it, half the width.
/// Degree-5 polynomial in s = sqrt(u) matching the 13 humpback ribs within 0.005, with zero dynamic array indexing.
inline float3 ribs(float u) {
    float s = sqrt(max(0.0, u));
    float3 r = float3(2.76705, 2.08402, 3.53723);
    r = r * s + float3(-6.00666, -3.97079, -7.99586);
    r = r * s + float3(3.82362, 2.18676, 6.11321);
    r = r * s + float3(-0.72496, -0.70653, -2.24370);
    r = r * s + float3(0.15791, 0.42536, 0.60064);
    return max(r * s, float3(0.0));
}
inline float3 ribs_slope(float u) {
    float s = sqrt(max(1e-6, u));
    float3 dr = float3(13.83525, 10.42010, 17.68615);
    dr = dr * s + float3(-24.02664, -15.88316, -31.98344);
    dr = dr * s + float3(11.47086, 6.56028, 18.33963);
    dr = dr * s + float3(-1.44992, -1.41306, -4.48740);
    dr = dr * s + float3(0.15791, 0.42536, 0.60064);
    return dr / (2.0 * s);
}

/// How high the line of the mouth is. It turns down before the eye.
inline float mouth(float u) { float k = clamp(u - 0.125, 0.0, 0.105); return 0.003 - 7.5 * k * k; }

/// Compact whale pose (half precision for unit vectors & small scalars) so both whales stay inside uniform registers.
struct Whale {
    float3 eye; float size;
    half3 x, y;
    float stroke;
    half power, arch, turn, droop, flex;
    half2 lift, lift2;
    half3 chord, chord2;
    half3 tail;
    half clear, belly, seed;
    float3 middle; half2 window;
};
inline float3 arm(half2 lift) { return float3(-0.46 * float(lift.y), float(lift.x), 0.72 * float(lift.y)); }

inline Whale pose(float3 at, float size, float3 ahead, float3 back, float stroke, float power, float arch, float turning, float2 flap, float2 window) {
    Whale w; w.size = size; float scale = EYE / (EYE - at.z);
    float3 x = normalize(ahead), z = normalize(cross(x, back)), y = cross(z, x);
    w.x = half3(x); w.y = half3(y);
    float3 e = float3(0, 0, EYE) - at; w.eye = float3(dot(e, x), dot(e, y), dot(e, z)) / size;
    w.middle = float3(at.xy * scale, scale); w.window = half2(window * size * scale * 1.10);
    w.stroke = stroke; w.power = half(power); w.arch = half(arch); w.turn = half(turning);
    float2 h = -0.52 + flap, l = 1 / sqrt(0.73 + h * h); w.lift = half2(h.x * l.x, l.x); w.lift2 = half2(h.y * l.y, l.y);
    const float3 front = float3(0.97, 0.10, 0.10); float3 a1 = arm(w.lift), a2 = arm(w.lift2);
    w.chord = half3(normalize(front - a1 * dot(a1, front))); w.chord2 = half3(normalize(front - a2 * dot(a2, front)));
    w.droop = half(0.035 * sin(stroke - 0.7));
    const float u = 0.955, a = (u - 0.20) * 1.25, m = u - NOSE; float s = sin(stroke - 3.4 * u), k = cos(stroke - 3.4 * u);
    float slope = -(power * (2 * a * 1.25 * s - 3.4 * a * a * k) + 2 * arch * m), angle = atan(slope) + 2.6 * power * k;
    w.tail = half3(cos(angle), sin(angle), power * a * a * s + arch * m * m); w.flex = half(0.35 * power * k);
    return w;
}
inline float spine(float u, thread const Whale &w) {
    float m = u - NOSE, bend = float(w.arch) * m * m;
    if (u <= 0.20) return bend;
    float a = (u - 0.20) * 1.25;
    return float(w.power) * a * a * sin(w.stroke - 3.4 * u) + bend;
}

inline float join(float a, float b, float k) { float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k * 0.25; }
inline float blade(float2 q, float2 r, float beyond) {
    float2 inv = 1.0 / r, qr = q * inv;
    float a = length(qr), d = a * (a - 1.0) * rsqrt(max(1e-8, dot(qr * inv, qr * inv)));
    // Never ask for exactly 0 here: a rounding error would turn the inside out, right at the skin.
    return abs(beyond) < 1e-5 ? d : length(float2(max(d, 0.0), beyond));
}

/// Distance-only SDF for the raymarch loop (zero Spot struct registers kept live across steps).
inline float dist(float3 p, thread const Whale &w, bool3 reach, bool fineFin) {
    float u = NOSE - p.x, c = clamp(u, 0.0, 0.962), m = c - NOSE;
    float3 q = float3(p.x, p.y - spine(c, w), p.z - float(w.turn) * m * m), r = ribs(c) + 0.0015;
    if (c < 0.24) r.z *= 1 - 0.13 * smoothstep(-0.006, 0.006, q.y - mouth(c)) * smoothstep(0.20, 0.08, c);
    float2 br = float2(q.y > 0 ? r.x : r.y, r.z);
    float d;
    if (c < 0.16) {
        d = blade(q.yz, br, u - c) * mix(0.75, 0.98, smoothstep(0.0, 0.12, c));
    } else {
        float bd = (length(q.yz / br) - 1.0) * min(br.x, br.y);
        d = abs(u - c) < 1e-5 ? bd : length(float2(max(bd, 0.0), u - c));
    }
    if (reach.x) {
        bool other = q.z < 0; float3 way_ = arm(other ? w.lift2 : w.lift), v = float3(q.x, q.y, abs(q.z)) - float3(NOSE - 0.285, -0.052, 0.078);
        float along = clamp(dot(v, way_), 0.0, 0.30);
        float3 perp = v - way_ * along;
        if (dot(perp, perp) < sq(max(0.0, d + 0.118))) {
            float3 chord = float3(other ? w.chord2 : w.chord);
            float a = dot(v, way_) / 0.345, k = saturate(a), k2 = k * k, ahead = dot(v, chord) + 0.100 * k2 - 0.030 * k, through = dot(v, cross(way_, chord)) + (float(w.droop) + 0.02) * k2;
            float wide = 0.034 * (0.80 + 0.62 * k - 0.92 * k2) * sqrt(max(0.0, 1.01 - k2 * k2 * k2)) + 0.0015;
            if (fineFin && ahead > 0 && d < 0.035) wide *= 1 + (0.055 * sin(k * 37 + 1) + 0.040 * sin(k * 61 + 2.4)) * smoothstep(0.10, 0.35, k);
            float e = blade(float2(ahead, through), float2(wide, 0.0120 * (1 - 0.72 * k) + 0.0012), (a - k) * 0.345) * 0.88;
            d = join(d, e, 0.024);
        }
    }
    if (reach.y && p.x < -0.36) {
        float2 t = float2(p.x - (NOSE - 0.955), p.y - float(w.tail.z)); float3 z = float3(-(t.x * float(w.tail.x) + t.y * float(w.tail.y)), t.y * float(w.tail.x) - t.x * float(w.tail.y), abs(q.z));
        if (abs(z.y) - 0.075 < d && length(z - float3(0.055, 0, 0)) - 0.247 < d) {
            float k = min(1.0, z.z / 0.185), k2 = k * k, lead = -0.050 + 0.070 * k + 0.098 * k2;
            float notch = k < 0.45 ? 0.026 * exp(-k * 13) : 0.0;
            float trail = 0.056 + 0.150 * k - 0.050 * k2 - 0.038 * k2 * k - notch;
            if (fineFin && d < 0.025) trail += (0.0022 * sin(k * 31 + 0.6)) * k * (1 - k) * 4;
            float dy = z.y + float(w.flex) * k * k;
            float e = blade(float2(z.x - (lead + trail) * 0.5, dy), float2((trail - lead) * 0.5 + 0.0015, 0.0125 * (1 - 0.82 * k) + 0.0012), max(0.0, z.z - 0.185)) * 0.86;
            d = join(d, e, 0.022);
        }
    }
    if (reach.z && length(float3(u - 0.665, q.y - 0.075, q.z)) - 0.092 < d) {
        float h = (q.y - r.x + 0.014) / 0.046, k = saturate(h);
        float e = blade(float2(u - mix(0.638, 0.700, k * (0.55 + 0.45 * k)), q.z), float2(0.052 * (1 - k) * (1 - 0.25 * k) + 0.004, 0.011 * (1 - 0.8 * k) + 0.001), (h - k) * 0.046) * 0.75;
        d = join(d, e, 0.030);
    }
    return d;
}

struct Spot { float3 q; float u; float3 r; int part; float2 on; half side; bool soft; half seam; };

/// Unified whale SDF using exact blade() for clean chin/snout convergence and tight per-part spatial rejects.
inline float map(float3 p, thread const Whale &w, thread Spot &s, bool3 reach, bool fineFin) {
    float u = NOSE - p.x, c = clamp(u, 0.0, 0.962), m = c - NOSE;
    float3 q = float3(p.x, p.y - spine(c, w), p.z - float(w.turn) * m * m), r = ribs(c) + 0.0015;
    if (c < 0.24) r.z *= 1 - 0.13 * smoothstep(-0.006, 0.006, q.y - mouth(c)) * smoothstep(0.20, 0.08, c);
    float2 br = float2(q.y > 0 ? r.x : r.y, r.z);
    float d;
    if (c < 0.16) {
        d = blade(q.yz, br, u - c) * mix(0.75, 0.98, smoothstep(0.0, 0.12, c));
    } else {
        float bd = (length(q.yz / br) - 1.0) * min(br.x, br.y);
        d = abs(u - c) < 1e-5 ? bd : length(float2(max(bd, 0.0), u - c));
    }
    s = { q, c, r, 0, 0, 1.0h, false, 1.0h };

    if (reach.x) {
        bool other = q.z < 0; float3 way_ = arm(other ? w.lift2 : w.lift), v = float3(q.x, q.y, abs(q.z)) - float3(NOSE - 0.285, -0.052, 0.078);
        float along = clamp(dot(v, way_), 0.0, 0.30);
        float3 perp = v - way_ * along;
        if (dot(perp, perp) < sq(max(0.0, d + 0.118))) {
            float3 chord = float3(other ? w.chord2 : w.chord);
            float a = dot(v, way_) / 0.345, k = saturate(a), k2 = k * k, ahead = dot(v, chord) + 0.100 * k2 - 0.030 * k, through = dot(v, cross(way_, chord)) + (float(w.droop) + 0.02) * k2;
            float wide = 0.034 * (0.80 + 0.62 * k - 0.92 * k2) * sqrt(max(0.0, 1.01 - k2 * k2 * k2)) + 0.0015;
            if (fineFin && ahead > 0 && d < 0.035) wide *= 1 + (0.055 * sin(k * 37 + 1) + 0.040 * sin(k * 61 + 2.4)) * smoothstep(0.10, 0.35, k);
            float e = blade(float2(ahead, through), float2(wide, 0.0120 * (1 - 0.72 * k) + 0.0012), (a - k) * 0.345) * 0.88;
            if (e < d) { s.part = 1; s.on = float2(k, ahead / wide); s.side = half(through >= 0 ? 1.0 : -1.0); }
            s.soft = abs(e - d) < 0.024; s.seam = half(smoothstep(0.0, 0.045, abs(e - d))); d = join(d, e, 0.024);
        }
    }
    if (reach.y && p.x < -0.36) {
        float2 t = float2(p.x - (NOSE - 0.955), p.y - float(w.tail.z)); float3 z = float3(-(t.x * float(w.tail.x) + t.y * float(w.tail.y)), t.y * float(w.tail.x) - t.x * float(w.tail.y), abs(q.z));
        if (abs(z.y) - 0.075 < d && length(z - float3(0.055, 0, 0)) - 0.247 < d) {
            float k = min(1.0, z.z / 0.185), k2 = k * k, lead = -0.050 + 0.070 * k + 0.098 * k2;
            float notch = k < 0.45 ? 0.026 * exp(-k * 13) : 0.0;
            float trail = 0.056 + 0.150 * k - 0.050 * k2 - 0.038 * k2 * k - notch;
            if (fineFin && d < 0.025) trail += (0.0022 * sin(k * 31 + 0.6)) * k * (1 - k) * 4;
            float dy = z.y + float(w.flex) * k * k;
            float e = blade(float2(z.x - (lead + trail) * 0.5, dy), float2((trail - lead) * 0.5 + 0.0015, 0.0125 * (1 - 0.82 * k) + 0.0012), max(0.0, z.z - 0.185)) * 0.86;
            if (e < d) { s.part = 2; s.on = float2(k, (z.x - lead) / max(1e-3, trail - lead)); s.side = half(dy >= 0 ? 1.0 : -1.0); }
            s.soft = s.soft || abs(e - d) < 0.022; s.seam = min(s.seam, half(smoothstep(0.0, 0.050, abs(e - d)))); d = join(d, e, 0.022);
        }
    }
    if (reach.z && length(float3(u - 0.665, q.y - 0.075, q.z)) - 0.092 < d) {
        float h = (q.y - r.x + 0.014) / 0.046, k = saturate(h);
        float e = blade(float2(u - mix(0.638, 0.700, k * (0.55 + 0.45 * k)), q.z), float2(0.052 * (1 - k) * (1 - 0.25 * k) + 0.004, 0.011 * (1 - 0.8 * k) + 0.001), (h - k) * 0.046) * 0.75;
        if (e < d) { s.part = 3; s.side = half(q.z >= 0 ? 1.0 : -1.0); }
        s.soft = s.soft || abs(e - d) < 0.030; d = join(d, e, 0.030);
    }
    return d;
}

struct Hit { float3 p; float t, cover; Spot s; };

inline float2 box(float3 o, float3 over, float3 low, float3 high) { float3 l = (low - o) * over, h = (high - o) * over, a = min(l, h), b = max(l, h); return float2(max(max(a.x, a.y), max(a.z, 0.02)), min(b.x, min(b.y, b.z))); }

/// Tight per-part ray intervals: left/right arms are separate boxes with dynamic pose-fitted Y bounds, so belly rays start right at the belly.
inline bool meet(float3 d, thread const Whale &w, float foot, int steps, bool fineFin, thread Hit &h) {
    float3 o = w.eye, over = 1 / select(d, float3(1e-5), abs(d) < 1e-5);
    float bend = abs(float(w.arch)) * 0.06, swing = float(w.power) * 0.35 + bend, side = abs(float(w.turn));
    float reach = float(w.power) * 1.15 + abs(float(w.arch)) * 0.36 + 0.055;
    float armMinY = -0.052 + min(0.0, 0.36 * min(float(w.lift.x), float(w.lift2.x))) - 0.095 - bend;
    float armMaxY = -0.052 + max(0.0, 0.36 * max(float(w.lift.x), float(w.lift2.x))) + 0.095 + bend;
    float2 outer = box(o, over, float3(-0.71, min(armMinY, -max(0.15 + swing, reach)), -0.44 - side * 0.30), float3(NOSE + 0.01, max(armMaxY, max(reach + 0.02, 0.18 + swing)), 0.44 + side * 0.30));
    if (outer.x > outer.y) return false;

    float2 bodyT = box(o, over, float3(-0.40, -0.15 - swing, -0.13 - side * 0.08), float3(NOSE + 0.01, 0.16 + swing, 0.13 + side * 0.08));
    float2 t = bodyT.x < bodyT.y ? bodyT : float2(1e3, -1e3);
    float2 armR = box(o, over, float3(-0.31, armMinY, 0.045), float3(0.21, armMaxY, 0.44));
    float2 armL = box(o, over, float3(-0.31, armMinY, -0.44), float3(0.21, armMaxY, -0.045));
    float2 armT = float2(1e3, -1e3);
    if (armR.x < armR.y) armT = armR;
    if (armL.x < armL.y) armT = armT.x < armT.y ? float2(min(armT.x, armL.x), max(armT.y, armL.y)) : armL;
    if (armT.x < armT.y) t = float2(min(t.x, armT.x), max(t.y, armT.y));
    float2 flukeT = box(o, over, float3(-0.71, -reach, -0.21 - side * 0.30), float3(-0.38, reach + 0.02, 0.21 + side * 0.30));
    if (flukeT.x < flukeT.y) t = float2(min(t.x, flukeT.x), max(t.y, flukeT.y));
    float2 backT = (w.belly > 0.15h || !fineFin) ? float2(1e3, -1e3) : box(o, over, float3(NOSE - 0.77, -swing, -0.11 - side * 0.06), float3(NOSE - 0.56, 0.18 + swing, 0.11 + side * 0.06));
    if (t.x > t.y) return false;
    bool3 hitReach = bool3(armT.x < armT.y, flukeT.x < flukeT.y, backT.x < backT.y);
    float x = t.x, best = 1e6, prev = 1e6; h.t = x;
    for (int i = 0; i < steps && x < t.y; i++) {
        float near = dist(o + d * x, w, hitReach, fineFin); float k = near / (foot * x);
        if (k < best) { best = k; h.t = x; }
        if (k < 0.90) break;
        float mul = near > prev ? 1.45 : (near > 0.035 ? 1.15 : 1.05);
        float floorStep = near > prev ? foot * x * 4.0 : foot * x * 1.25;
        prev = near;
        x += max(near * mul, floorStep);
    }
    h.cover = smoothstep(1.55, 0.90, best); if (h.cover <= 0) return false;
    if (best < 0.90) h.t += best * foot * h.t;
    h.p = o + d * h.t;
    map(h.p, w, h.s, hitReach, fineFin);
    return true;
}

/// 100% analytic surface normals: skips body rib/spine gradient completely on non-seam fin pixels.
inline float3 normal(thread const Whale &w, thread const Spot &at) {
    float3 nb = float3(0, 1, 0);
    if (at.part == 0 || at.soft) {
        float u = clamp(at.u, 0.0005, 0.96); float3 slope = ribs_slope(u);
        float y = at.q.y, z = at.q.z, tall = y > 0 ? at.r.x : at.r.y, rise = y > 0 ? slope.x : slope.y, wide = at.r.z, lip = 0;
        if (u < 0.20) { float b = saturate((y - mouth(u) + 0.006) / 0.012), shut = 0.13 * smoothstep(0.20, 0.08, u); lip = -wide * shut * 6 * b * (1 - b) / 0.012; slope.z *= 1 - shut * b * b * (3 - 2 * b); }
        float gy = y / (tall * tall), side = z * z / (wide * wide * wide), gz = z / (wide * wide), gu = -(y * y * rise / (tall * tall * tall) + side * slope.z); gy -= side * lip;
        float m = u - NOSE, bow = 2 * float(w.arch) * m;
        if (u > 0.20) { float a = (u - 0.20) * 1.25, turn_ = w.stroke - 3.4 * u; bow += float(w.power) * (2.5 * a * sin(turn_) - 3.4 * a * a * cos(turn_)); }
        nb = normalize(float3(gy * bow + gz * 2 * float(w.turn) * m - gu, gy, gz));
        if (at.part == 0) return nb;
    }
    float3 nf;
    if (at.part == 1) {
        bool other = at.q.z < 0; float3 armW = arm(other ? w.lift2 : w.lift), ch = float3(other ? w.chord2 : w.chord);
        float3 fl = cross(armW, ch) * float(at.side) + ch * clamp(at.on.y, -1.0, 1.0) * 0.45;
        if (other) fl.z = -fl.z;
        nf = normalize(fl);
    } else if (at.part == 2) {
        float3 fl = float3(-float(w.tail.y), float(w.tail.x), 0.0) * float(at.side) + float3(-float(w.tail.x), -float(w.tail.y), 0.0) * (clamp(at.on.y, 0.0, 1.0) - 0.5) * 0.7;
        nf = normalize(fl);
    } else {
        nf = normalize(float3(-0.25, 0.35, float(at.side) * 0.90));
    }
    return at.soft ? normalize(mix(nb, nf, float(at.seam))) : nf;
}

// MARK: - Water and light

inline float2 lamp(constant Frame &f) { return float2(-0.30 + 0.02 * sin(f.time.x * 0.07), 0.66); }
inline float4 look(float2 p, texture2d<float> noise) { return noise.sample(smooth_repeat, p, level(0)); }

/// 0 turquoise   0.22 blue   0.5 violet   0.75 rose   0.95 coral
struct Hues { half3 first, b, c, d, e; };
inline half3 knot(float start, float x) { float a = start + mix(-0.80, 2.65, x), strong = 0.155 + 0.02 * x; return half3(max(0.0, from_lab(float3(0.74 - 0.05 * sin(x * 6.0), cos(a) * strong, sin(a) * strong)))); }
inline Hues hues(constant Frame &f) {
    float3 l = to_lab(f.colours[2].rgb); float s = atan2(l.z, l.y); half3 a = knot(s, 0), b = knot(s, 0.25), c = knot(s, 0.5), d = knot(s, 0.75), e = knot(s, 1);
    return { a, b - a, c - b, d - c, e - d };
}
inline half3 tone(Hues h, float x) { half k = half(saturate(x)) * 4.0h; return h.first + h.b * min(k, 1.0h) + h.c * saturate(k - 1.0h) + h.d * saturate(k - 2.0h) + h.e * saturate(k - 3.0h); }
inline half3 living(Hues h, float u) {
    u = saturate(u);
    if (u < 0.5) {
        half3 a = tone(h, 0.96), c = h.first;
        half pearl = sqh(half(max(0.0, 1.0 - abs(u - 0.27) / 0.17)));
        return mix(mix(a, c, half(smoothstep(0.17, 0.37, u))), half3(1.0h, 0.90h, 0.80h), 0.80h * pearl);
    }
    return mix(mix(h.first, tone(h, 0.20), half(smoothstep(0.5, 0.78, u))), tone(h, 0.42), half(smoothstep(0.80, 1.0, u)));
}
inline half3 spark(Hues h, float y) { return tone(h, y < 0.87 ? y * y * 0.62 : 0.80 + 0.16 * (y - 0.87) / 0.13); }
inline float key(constant Frame &f) { float x = f.beat.y / 32, n = floor(x); return 0.06 * sin((n + smoothstep(0.82, 1.0, x - n)) * 1.5708) + 0.05 * smoothstep(0.4, 0.95, f.mood.x); }

inline float since(constant Frame &f) { return f.mood.z > 0 ? (1 - f.mood.z) * 8 / max(0.5, f.beat.w) : 99; }
inline float day(float y, constant Frame &f) {
    float risen = smoothstep(0.0, 0.35, since(f) * 1.35 - (y + 0.5)), q = smoothstep(0.0, 0.25, f.sound.w);
    return (0.70 + 0.14 * q + 0.34 * smoothstep(0.4, 0.95, f.mood.x) * risen) * (1 - 0.72 * f.mood.w) + 0.75 * f.mood.z * f.mood.z * risen;
}
inline float swell(float fan, constant Frame &f) {
    float all = 1 / max(0.5, f.beat.w), late = 0.22 * saturate(fan * 0.6 + 0.3), x = fract(f.beat.x - late * f.beat.w) * all, up = smoothstep(0.0, 0.25, x);
    return (up * exp(-max(0.0, x - 0.25) * 4) + (1 - up) * exp(-max(0.0, all - 0.25) * 4)) * f.sound.w;
}

inline half3 sea(float2 p, constant Frame &f) {
    float2 to = (p - lamp(f)) * float2(0.95, 0.80); float r = length(to), deep = smoothstep(0.42, -0.42, p.y);
    half3 c = half3(f.colours[1].rgb) * half(0.62 * exp(-r * 2.3)) + half3(f.colours[2].rgb) * half(0.62 * exp(-r * 6.2)) + half3(f.colours[3].rgb) * half(0.95 * exp(-r * r * 26));
    return c * half(day(p.y, f) * (1 - 0.70 * deep * deep)) + half3(f.colours[0].rgb) * half(mix(1.4, 0.35, deep));
}

inline float shafts(float2 p, float scale, float move, bool fineDetail, constant Frame &f, texture2d<float> noise) {
    float2 to = p - lamp(f); float down = max(0.02, -to.y + 0.10), a = atan2(to.x, down) * 1.15; down = length(float2(to.x * 0.8, down));
    float2 wide = float2(a * 0.30 * scale + move, 0.13 + move * 0.7 + down * 0.03);
    float4 n = look(wide, noise);
    float fine = fineDetail ? look(float2(a * 0.95 * scale - move * 1.7, 0.61 + move + down * 0.05), noise).r : n.a;
    float k = smoothstep(0.46, 0.92, n.r * 0.68 + fine * 0.42);
    return k * exp(-down * 1.9) * smoothstep(0.0, 0.25, down) * smoothstep(1.45, 0.75, abs(a));
}

inline float2 motes_dot(float2 q, float cells, float share, float size) {
    float2 g = q * cells, i = floor(g); float3 h = hash23(i + 9.0 + cells); float m = h.z / max(share, 1e-4); if (m > 1.0) return 0;
    float2 o = (g - i - 0.5 - (h.xy - 0.5) * 0.62) / cells; float r = size * (0.62 + 0.045 / (m + 0.06)), k2 = dot(o, o) / (r * r);
    if (k2 > 7.5) return 0;
    return float2(exp(-k2) * 0.045 / (m + 0.035) * smoothstep(1.0, 0.7, m), fract(h.x * 13.7 + h.y * 5.1));
}
inline float2 motes_soft(float2 q, float cells, float share, float size, float soft) {
    float2 g = q * cells, i = floor(g); float3 h = hash23(i + 9.0 + cells); float m = h.z / max(share, 1e-4); if (m > 1.0) return 0;
    float2 o = (g - i - 0.5 - (h.xy - 0.5) * 0.62) / cells; float r = size * (0.62 + 0.045 / (m + 0.06)), k2 = dot(o, o) / (r * r);
    if (k2 > 3.2) return 0;
    float k = sqrt(k2), light = mix(exp(-k2), smoothstep(1.25, 0.70, k) * (0.7 + 0.3 * smoothstep(0.4, 1.0, k)), soft);
    return float2(light * 0.045 / (m + 0.035) * smoothstep(1.0, 0.7, m), fract(h.x * 13.7 + h.y * 5.1));
}

// MARK: - Its skin

struct Place { Spot s; half3 n, ray, up, sun; float3 at; float grain, stroke; half seed, belly; };
inline bool place_on(float2 p, thread const Whale &w, int steps, bool fineFin, constant Frame &f, thread Place &at, thread float &cover) {
    float2 q = turn(f.eye.z) * (p + f.eye.xy * w.middle.z); if (any(abs(q - w.middle.xy) > float2(w.window))) return false;
    float3 wx = float3(w.x), wy = float3(w.y), z = cross(wx, wy), d = normalize(float3(q, -EYE));
    float3x3 axes = float3x3(wx, wy, z); float3 ray = d * axes; float foot = (f.view.w > 0.55 ? 2.0 : 3.2) * f.view.y / EYE; Hit h;
    if (!meet(ray, w, foot, steps, fineFin, h)) return false;
    const float3 sun = normalize(float3(-0.52, 0.80, 0.24)); float grain = foot * h.t; cover = h.cover;
    at = { h.s, half3(normal(w, h.s)), half3(ray), half3(wx.y, wy.y, z.y), half3(sun * axes), float3(0, 0, EYE) + d * h.t * w.size, grain, w.stroke, w.seed, w.belly };
    return true;
}

half3 skin(thread const Place &w, float bright, Hues hue, float shift, constant Frame &f, texture2d<float> noise) {
    bool full = f.view.w > 0.55;
    bool isDrop = w.belly > 0.25h;
    Spot s = w.s; bool body = s.part == 0; float grain = w.grain; float3 n = float3(w.n), ray = float3(w.ray);
    float around = atan2(s.q.z / s.r.z, -s.q.y / (s.q.y > 0 ? s.r.x : s.r.y)) / M_PI_F, off = abs(around);
    float2 on = body || s.part == 3 ? float2(s.u, around * 0.34) : float2(s.on.x * 0.34, s.on.y * 0.05) + 0.37 * s.part;
    half4 rough = (full || !isDrop) ? half4(look(on * float2(1.3, 2.1) + float(w.seed), noise)) : half4(0.5h + 0.22h * half(sin(s.u * 17.0 + around * 11.0)));
    half4 fine = (full && !isDrop) ? half4(look(on * float2(4.1, 6.3) + float(w.seed) + 0.3, noise)) : half4(rough.a, rough.g, rough.b, rough.r);

    // Throat pleats (~12 broad soft folds from chin to navel, bright along ridges).
    float fold = 0, groove = 0, own_fold = 0, ridge = 1;
    if (body && off < 0.55 && s.u > 0.015 && s.u < 0.64) {
        if (full) {
            const float many = 23; float x = around * many + (float(rough.r) - 0.5) * 0.55 + 0.55 * sin(around * 15 + 1), id = floor(x), y = x - id - 0.5; float2 r = hash22(float2(id, 40));
            float ends = 0.51 + 0.10 * r.x - 0.5 * off * off, starts = 0.02 + 0.07 * r.y * r.y, wide = 6.2832 * s.r.y / many, straight = abs(dot(n, ray)); own_fold = r.y;
            fold = smoothstep(0.52, 0.44, off + 0.6 * max(0.0, 0.09 - s.u)) * smoothstep(starts, starts + 0.05, s.u) * smoothstep(ends, ends - 0.09, s.u) * smoothstep(5.0, 11.0, wide * straight / grain) * smoothstep(0.14, 0.50, straight);
            if (s.u < 0.26) fold *= mix(smoothstep(0.002, -0.012, s.q.y - mouth(s.u)), 1.0, smoothstep(0.17, 0.25, s.u));
            if (fold > 0.002) {
                float cutting = clamp(1.6 * grain / (wide * straight), 0.12, 0.5);
                float gt = saturate(1 - (0.5 - abs(y)) / cutting);
                groove = gt * sqrt(gt) * min(1.0, 0.14 / cutting + 0.15) * fold * (0.55 + 0.6 * r.x);
                float cy, sy = sincos(y * 6.2832, cy);
                ridge = mix(1.0, 0.5 + 0.5 * cy, fold);
                float2 yz = float2(-s.q.z, s.q.y); float2 ac = yz * rsqrt(max(1e-10, dot(yz, yz)));
                float tilt = sy * 0.34 * fold;
                n = (n - float3(0.0, ac.x, ac.y) * tilt) * rsqrt(1.0 + tilt * tilt);
            }
        } else {
            float y = fract(around * 22.0) - 0.5;
            fold = smoothstep(0.52, 0.42, off) * smoothstep(0.03, 0.08, s.u) * smoothstep(0.55, 0.44, s.u);
            own_fold = 0.5;
            groove = sq(saturate(1.0 - (0.5 - abs(y)) * 4.5)) * fold * 0.7;
            ridge = mix(1.0, 0.5 + 0.5 * cos(y * 6.2832), fold);
        }
    } else if (full && !isDrop && body && s.u < 0.17 && off > 0.5) {
        float2 yz = float2(-s.q.z, s.q.y); float2 ac = yz * rsqrt(max(1e-10, dot(yz, yz)));
        float2 g = float2(s.u * 44 + 0.3 * around, off * 11), i = floor(g); float3 r = hash23(i + (around > 0 ? 3 : 50)); float2 k = (g - i - 0.5 - (r.xy - 0.5) * 0.5) * float2(1, 1.1); float e = length(k);
        float knob = smoothstep(0.34, 0.12, e) * step(r.z, 0.62) * smoothstep(0.17, 0.13, s.u);
        n = normalize(n + (float3(-k.x, 0, 0) - float3(0, ac.x, ac.y) * (k.y * (around > 0 ? 1.0 : -1.0))) * (-4.0 * knob * (1 - knob)));
    }
    float up = dot(n, float3(w.up));

    float pale = body ? smoothstep(0.50, 0.24, off + (float(rough.r) - 0.5) * 0.42 + 0.10 * smoothstep(0.5, 0.8, s.u)) * smoothstep(0.86, 0.55, s.u)
               : s.part == 1 ? smoothstep(0.0, 0.6, -n.y + (float(rough.r) - 0.5) * 1.5) * 0.60 : s.part == 2 ? smoothstep(0.1, 0.5, -n.y) * smoothstep(0.35, 0.65, float(rough.r)) * 0.6 : 0;
    pale = mix(0.12, pale, float(s.seam)); rough = mix(half4(0.5h), rough, s.seam); fine = mix(half4(0.5h), fine, s.seam);
    half3 blue = half3(f.colours[1].rgb), sky = half3(f.colours[2].rgb), white = half3(f.colours[3].rgb);
    half3 coat = mix(blue * 0.20h + 0.008h, mix(white, half3(0.9h), 0.35h) * 0.52h, half(pale)) * half((0.60 + 0.80 * float(fine.r)) * (1 - 0.84 * min(1.0, float(w.belly))));
    coat *= half(1 + 0.60 * smoothstep(0.80, 0.98, float(fine.g)) * (1 - pale));
    coat *= half(1 - 0.80 * groove);

    float t = f.time.x, sun = sq(saturate(0.30 + 0.70 * dot(n, float3(w.sun)))), look_ = saturate(-dot(n, ray)), graze = 1 - look_, top = saturate(up * 0.75 + 0.42);
    half3 c = coat * (mix(sky, white, 0.55h) * half(sun * 1.7 * bright) + blue * half((0.35 + 0.65 * saturate(0.5 + 0.5 * up)) * 0.70 * bright));
    if (full && !isDrop && top > 0.10) {
        float3 at = w.at; float2 net = at.xz * 0.115 + at.y * float2(0.05, 0.02);
        float4 cn = look(net * 1.55 + (float2(rough.rg) - 0.5) * 0.16 + float2(t * 0.011, t * 0.009), noise);
        float web = cn.g * cn.b, thread_ = smoothstep(0.34, 0.68, web); web = smoothstep(0.22, 0.48, web);
        c += (tone(hue, 0.02 + shift + 0.5 * float(rough.r)) * half(web * 0.14) + mix(tone(hue, 0.10 + 0.4 * float(rough.r)), white, 0.45h) * half(thread_ * 0.78)) * half(top * top * bright * (0.35 + 0.65 * smoothstep(0.1, 0.7, float(rough.r) + 0.2)));
    }
    if (full && (!isDrop || off > 0.45)) {
        half3 pearl = tone(hue, 0.13 + shift + 0.17 * sin(look_ * 7.5 + float(rough.r) * 4.2 + s.u * 5 + t * 0.21));
        c += pearl * half(graze * graze * sqrt(graze) * smoothstep(-0.65, 0.6, up) * 0.62 * bright);
    }

    float quiet_ = smoothstep(0.0, 0.25, f.sound.w), dark = 1 - 0.70 * smoothstep(0.15, 0.75, sun), live = (0.46 + 0.25 * f.mood.x) * (1 - 0.6 * f.mood.w);
    half3 own = 0;
    if (full && !isDrop) {
        float beat = s.u * 1.25 - fract(w.stroke / 6.2831853 * 2) * 1.9 + 0.25, wave = exp(-beat * beat * 22) * quiet_;
        float where_ = body ? smoothstep(0.20, 0.42, off) * smoothstep(0.98, 0.72, off) * smoothstep(0.23, 0.36, s.u) : 0.32;
        if (where_ > 0.005) {
            float2 z = on * float2(1, 2.94);
            float level_ = 0.5 + 0.18 * sin(z.x * 8.5 + z.y * 3.0 + float(rough.g) * 4.5) + 0.15 * sin(z.y * 13 - z.x * 5.5 + float(rough.b) * 4.0) + (float(rough.r) - 0.5) * 0.50;
            float line = abs(fract(level_ * 4.2 - t * 0.022) - 0.5), thin = clamp(grain * 62, 0.07, 0.34);
            float flow = (1 - smoothstep(0.0, thin, line)) * 0.055 / thin + 0.16 * exp(-line * 8);
            float chain = sq(0.5 + 0.5 * sin(z.x * 110 + z.y * 35 + float(rough.g) * 9.0)) * smoothstep(0.25, 0.75, float(rough.b));
            flow *= mix(0.15, 1.85, chain);
            own += tone(hue, 0.02 + shift + 0.34 * fract(level_ * 1.9 + 0.25 * s.u + 0.02 * t)) * half(flow * where_ * smoothstep(0.30, 0.62, float(rough.b) * 0.4 + float(rough.r) * 0.6) * (live * 0.75 + 2.3 * wave));
        }
        if (pale < 0.85) {
            float2 inside = on + ray.xy * 0.025;
            float milky = exp(-sq((off - 0.62 + 0.10 * sin(s.u * 7 + float(w.seed) * 9)) * 4.2)), many = 0.10 + 0.50 * milky * float(rough.r), size = max(grain * 0.85, 0.0011);
            float2 a = motes_dot(inside, 64, many, size), b = motes_dot(float2x2(0.6967, 0.7174, -0.7174, 0.6967) * inside + 0.7, 27, 0.30 + 0.3 * milky, size * 1.2);
            half3 sc = (a.x > 0 ? mix(spark(hue, a.y), half3(1.0h), 0.45h) * half(a.x) : half3(0)) + (b.x > 0 ? mix(spark(hue, b.y), half3(1.0h), 0.35h) * half(b.x * 1.5) : half3(0));
            c += sc * half((1 - 0.75 * pale) * (0.4 + 0.6 * dark) * (0.95 + 1.6 * wave));
        }
    }
    if ((full || !isDrop) && body && s.u > 0.24 && s.u < 0.95 && off > (isDrop ? 0.38 : 0.28) && off < 0.78) {
        float beat = s.u * 1.25 - fract(w.stroke / 6.2831853 * 2) * 1.9 + 0.25, wave = exp(-beat * beat * 22) * quiet_;
        float bow = 0.47 + 0.055 * sin(s.u * 7.0 + 0.6) - 0.10 * smoothstep(0.6, 1.0, s.u), row = (off - bow) / 0.115, i = clamp(round(row), 0.0, 1.0), cells = i > 0.5 ? 47 : 34, x = s.u * cells + i * 0.4, n0 = floor(x); float3 q = hash23(float2(n0, i + 8));
        float2 o = float2((x - n0 - 0.5 - (q.x - 0.5) * 0.6) / cells, (row - i) * 0.115 * 3.14 * s.r.z + (q.y - 0.5) * 0.013); float strong = q.z * q.z * q.z, size = max(grain * 0.9, 0.0011 + 0.0030 * strong), e = length(o) / size;
        if (e < 6.0) own += (q.y > 0.84 ? tone(hue, 0.94) : tone(hue, 0.01 + shift + 0.36 * s.u + 0.10 * i)) * half((exp(-e * e) * 1.7 + exp(-e * 0.55) * 0.13) * (0.16 + 1.25 * strong) * smoothstep(0.2, 0.3, fract(q.x * 7.1 + q.y)) * (live * 0.9 + 2.6 * wave) * smoothstep(0.24, 0.32, s.u) * smoothstep(0.95, 0.85, s.u));
    } else if (s.part == 1) {
        own += tone(hue, 0.02 + shift + 0.30 * s.on.x) * half((smoothstep(0.45, 1.0, s.on.y) + 0.25 * smoothstep(-0.2, -1.0, s.on.y)) * (live * 0.34 + 0.9 * quiet_ * exp(-sq((s.on.x - fract(w.stroke / 6.2831853 * 2) * 1.6 + 0.2) * 3.2))));
    } else if (s.part == 2) {
        float beat = s.u * 1.25 - fract(w.stroke / 6.2831853 * 2) * 1.9 + 0.25, wave = exp(-beat * beat * 22) * quiet_;
        own += tone(hue, 0.30 - 0.28 * s.on.x) * half(smoothstep(0.55, 1.0, s.on.y) * (live * 0.30 + 0.9 * wave));
    }
    if (s.part == 1) c *= half(mix(0.30, 1.0, smoothstep(0.02, 0.20, s.on.x)));
    c += own * s.seam * half(dark * (1 - 0.55 * pale) * (body ? 1 - 0.6 * min(1.0, float(w.belly)) * smoothstep(0.7, 0.4, off) : 1.0));

    // Mouth line on both sides, and eye at the corner.
    if (full && body && s.u < 0.26) {
        float m = s.q.y - mouth(s.u), line = smoothstep(0.232, 0.215, s.u) * smoothstep(0.0, 0.02, s.u);
        c *= half(1 - 0.80 * line * exp(-sq(m / max(0.0026, grain))));
        c += mix(sky, white, 0.6h) * half(line * exp(-sq((m + 0.0062) / max(0.0030, grain))) * (0.14 * bright + 0.30 * float(w.belly)));
        if (off > 0.3) {
            float2 e = float2(s.u - 0.214, s.q.y + 0.026 - 0.25 * (s.u - 0.214)); float r = length(e * float2(1, 1.35));
            if (r < 0.03) {
                c *= half(1 - 0.35 * exp(-sq((r - 0.0125) / 0.0022)) - 0.25 * exp(-sq((r - 0.018) / 0.002)) * step(0, e.y));
                c += mix(sky, white, 0.5h) * half((0.10 * bright + 0.14 * float(w.belly)) * exp(-sq((r - 0.0112) / max(0.0016, grain))));
                half ball = half(smoothstep(0.0088, 0.0088 - max(0.0012, grain), r));
                c = mix(c, half3(0.002h, 0.005h, 0.010h) + sky * half(0.05 * saturate(0.5 - e.y * 90)), ball);
                c += half3(0.9h, 0.97h, 1.0h) * half(exp(-dot(e - float2(-0.0018, 0.0026), e - float2(-0.0018, 0.0026)) / sq(max(0.0012, grain * 0.7))) * (2.2 * bright + 1.2 * float(w.belly)));
            }
        }
    }

    // Glowing belly at the drop: coral concentrated in the chest, bright along pleat ridges, smooth dark belly below navel.
    if (w.belly > 0.0h && s.part != 2 && (body ? (off < 0.60 && s.u < 0.62) : s.on.x < 0.75)) {
        float heart = exp(-sq((s.u - 0.30) * 4.4)), veins = smoothstep(0.35, 0.95, float(rough.g)), across_ = body ? saturate(1 - off / 0.60) : 0;
        float under = body ? across_ * across_ * (3 - 2 * across_) * smoothstep(-0.01, 0.17, s.u) * smoothstep(0.62, 0.33, s.u) : 0.40 * smoothstep(0.75, 0.15, s.on.x) * smoothstep(0.0, 0.16, s.on.x);
        float runs = 0;
        if (full) { float rs = 0.5 + 0.5 * sin(s.u * 21 + own_fold * 6.28 + f.beat.y * 3.14159); float rs2 = rs * rs; runs = rs2 * rs2 * rs2 * fold; }
        float x = body ? 1.55 * off + 1.55 * abs(s.u - 0.29) - 0.05 : 0.50 + 0.3 * s.on.x;
        half3 fire = living(hue, x + (full ? 0.05 * sin(s.u * 12 - t * 1.3) : 0.0) + 0.07 * (own_fold - 0.5));
        float r2 = ridge * ridge;
        float power = under * float(w.belly) * (0.20 + 0.16 * under + 0.90 * heart * (0.60 + 0.40 * veins)) * (0.10 + 0.90 * r2) * (1 - 0.70 * groove) * (0.80 + 0.40 * own_fold) * (0.80 + 0.4 * float(fine.r));
        c += fire * mix(fire, half3(0.62h), 0.22h) * half(power * 1.34 * (1 + 1.30 * runs * own_fold)) + mix(fire, half3(1.0h, 0.80h, 0.62h), 0.45h) * half(under * under * under * heart * heart * float(w.belly) * r2 * 0.38 * (1 - groove));
    }
    return c;
}

// MARK: - When and where they swim

inline float stroke(constant Frame &f) { return f.beat.y * 0.78539816; }

inline float3 course(float k, float way) {
    float a = -0.72 + 1.45 * k + 2.36 * smoothstep(0.36, 0.98, k), depth = -10.4 + 3.4 * cos(a);
    return float3(way * (0.24 + 3.0 * sin(a)), (0.285 + 0.075 * smoothstep(0.4, 1.0, k)) * (EYE - depth) / EYE, depth);
}

inline float rise(constant Frame &f) { float a = 1 - f.mood.z, q = 1 - saturate(since(f) / 0.7); return -1.06 + 0.92 * (1 - q * q * sqrt(q)) + 2.45 * pow(max(0.0, a - 0.05), 1.35); }

struct Tour {
    float k, gap, way, hidden, stroke; float3 h;
    float4 line; float shade;
};
inline Tour tour(constant Frame &f) {
    Tour o; float clock_ = f.time.y * 0.40 + f.time.z * 0.88;
    float x = (clock_ + 4.8) / 34, n = floor(x), all = (x - n) * 34; o.k = all / 20; o.gap = (all - 20) / 14; o.stroke = stroke(f);
    o.h = hash23(float2(n, 7 + floor(f.time.w * 64))); o.way = fmod(n, 2.0) < 0.5 ? 1 : -1; o.hidden = f.mood.z > 0 ? max(smoothstep(0.14, 0.0, f.mood.z), smoothstep(0.36, 0.04, since(f))) : 1;
    o.line = 0; o.shade = 0;
    if (o.k < 1 && o.hidden > 0) {
        float3 a = course(o.k, o.way), b = course(o.k + 0.03, o.way); float scale = EYE / (EYE - a.z);
        o.line = float4(a.xy * scale, normalize(b - a).xy * 4 * scale);
        o.shade = 0.92 * smoothstep(0.0, 0.18, o.k) * smoothstep(1.0, 0.88, o.k) * o.hidden * (1 - 0.45 * smoothstep(0.52, 0.62, o.k) * smoothstep(0.76, 0.66, o.k));
    }
    return o;
}

inline bool member(int who, thread const Tour &o, float dropRise, constant Frame &f, thread Whale &w) {
    float calm_ = 0.30 + 0.70 * smoothstep(0.0, 0.30, f.sound.w);
    float k = o.k, s = o.stroke, size = 4, power = 0.075 * calm_, arch = -0.12, turning = 0, clear, belly = 0, seed; float3 at, ahead, back = float3(0, 1, 0.12); float2 flap = 0.1, window = float2(0.66, 0.36);
    if (who == 1 && f.mood.z > 0.12) {
        float z = f.mood.z, a = 1 - z, depth = mix(-3.7, -1.7, a), scale = EYE / (EYE - depth);
        at = float3((0.045 + 0.03 * sin(a * 4)) / scale, dropRise / scale, depth); size = 5; ahead = float3(0.12 + 0.08 * a, 1, mix(0.42, 0.80, a * a)); back = float3(0.72 - 0.35 * a, 0, -1);
        s += 2.2; power = 0.085; arch = 0.10 - 0.55 * a; turning = 0.12; flap = 0.34 + 0.20 * float2(sin(a * 8), sin(a * 8 - 0.4)); window = float2(0.46, 0.72);
        belly = 1.02 * (1.15 - 0.45 * a); clear = 0.95 * smoothstep(0.12, 0.2, z); seed = f.time.w;
    } else if (k < 1) {
        bool calf = who == 0 && f.mood.z <= 0.12; float later = calf ? k - 0.030 : k, away = smoothstep(0.62, 0.80, k); at = course(later, o.way); ahead = course(k + (calf ? 0.025 : 0.03), o.way) - at;
        if (calf) {
            at += float3(o.way * (-1.0 + 0.20 * sin(k * 7)), -0.72 + 0.14 * sin(k * 11), -0.7) * mix(1.0, 0.8, k); ahead.y += 0.12 * sin(k * 11 + 1.5); back.z += 0.55 * away; size = 1.55; s = s * 2 + 1; turning = -o.way * 0.2; window = float2(0.68, 0.42);
            clear = 0.86 * smoothstep(0.04, 0.22, k) * smoothstep(1.0, 0.88, k) * o.hidden * (1 - 0.75 * f.mood.w); seed = o.h.z;
        } else {
            ahead.y += 0.05 * sin(k * 9); back += float3(-0.10 * o.way, 0, -0.42) * smoothstep(0.38, 0.55, k) * smoothstep(0.76, 0.60, k) + float3(0, 0, 0.60 * away);
            power = 0.070 * calm_; turning = -o.way * 0.38 * smoothstep(0.25, 0.6, k) * smoothstep(1.05, 0.8, k); flap = 0.10 + 0.10 * calm_ * float2(sin(s * 0.5), sin(s * 0.5 + 0.6)); clear = o.shade; seed = o.h.y;
        }
    } else {
        if (who == 1) return false;
        float g = o.gap, scale = EYE / (EYE + 14); at = float3(-o.way * mix(-0.42, 0.42, g) / scale, (0.10 + 0.16 * o.h.z + 0.08 * g) / scale, -14); ahead = float3(-o.way, 0.10, 0.35); s += 2;
        clear = 0.42 * smoothstep(0.0, 0.25, g) * smoothstep(1.0, 0.75, g) * o.hidden; seed = o.h.x;
    }
    if (clear < 0.004) return false;
    w = pose(at, size, ahead, back, s, power, arch, turning, flap, window); w.clear = half(clear); w.belly = half(belly); w.seed = half(seed);
    return true;
}

struct Seen { half3 skin; half cover, clear; };

inline Seen seen(float2 p, thread const Tour &o, float dropRise, Hues hue, float shift, constant Frame &f, texture2d<float> noise) {
    Seen r = { half3(0), 0, 0 }; bool found = false; Place at; float cover = 0; half clear = 0;
    bool full = f.view.w > 0.55;
    int s1 = full ? (f.mood.z > 0.12 ? 9 : 13) : (f.mood.z > 0.12 ? 6 : 8), s2 = full ? 9 : 6;
    Whale one, two; bool first = member(1, o, dropRise, f, one), second = member(0, o, dropRise, f, two);
    if (first && place_on(p, one, s1, full, f, at, cover)) { found = true; clear = one.clear; }
    if (!found && second && place_on(p, two, s2, false, f, at, cover)) { found = true; clear = two.clear; }
    if (found) { r.skin = skin(at, day(p.y, f), hue, shift, f, noise); r.cover = half(cover * smoothstep(0.0, 0.35, float(clear))); r.clear = clear; }
    return r;
}

// MARK: - Hero jellyfish + distant cellular tiny jellyfish

inline half3 hero_jelly(float2 q, float squeeze, float t, float soft, Hues hue, bool full) {
    if (abs(q.x) > 1.35 || q.y > 1.02 || q.y < -4.8) return 0;
    float wide = 1 - 0.16 * squeeze, tall = 0.80 + 0.14 * squeeze;
    half3 light = tone(hue, 0.0475), other = tone(hue, 0.3675);
    half3 c = 0;
    float2 b = float2(q.x / wide, q.y / (q.y > 0 ? tall : 0.34)); float r = length(b), in = smoothstep(1 + soft, 1 - soft, r);
    if (in > 0) {
        float r2 = min(r, 1.0); float r4 = r2 * r2 * r2 * r2;
        float2 m = (q - float2(0, 0.16)) * float2(2.3, 3.4);
        half3 core = mix(other, tone(hue, 0.94), 0.50h);
        if (full) {
            float lon = asin(clamp(b.x / sqrt(max(0.02, 1 - b.y * b.y)), -1.0, 1.0));
            float hem = smoothstep(0.02, -0.30, q.y + 0.03 * sin(lon * 14));
            float rb = 0.5 + 0.5 * cos(lon * 16); float rb2 = rb * rb; float ribs_ = rb2 * rb2 * rb * smoothstep(0.75, 0.1, b.y);
            c += (mix(light, other, half(saturate(0.5 - b.y * 0.6))) * half(0.10 + 0.72 * r4 * r2 + 0.22 * ribs_ + 0.45 * hem) + core * half(exp(-dot(m, m)) * (1.05 + 0.35 * cos(lon * 4)))) * half(in * (0.64 + 0.44 * squeeze));
        } else {
            c += (mix(light, other, half(saturate(0.5 - b.y * 0.6))) * half(0.14 + 0.75 * r4) + core * half(exp(-dot(m, m)) * 1.05)) * half(in * (0.64 + 0.44 * squeeze));
        }
    }
    float down = max(0.0, -q.y - 0.02);
    if (down > 0) {
        float begins = smoothstep(0.0, 0.42, down);
        float swing = 0.20 * sin(down * 1.25 - t * 1.1 + 1.86) * saturate(down * 0.6);
        float w0 = 0.018 + soft * 0.75, far = smoothstep(4.8, 2.8, down);
        if (full && down < 3.0) {
            float frill = 0.085 * sin(down * 7 + 2.8 - t * 0.8) * (0.4 + 0.6 * sin(down * 3.1 + 1.2));
            float fade3 = begins * exp(-down * 0.85) * smoothstep(3.0, 2.0, down) * 0.34, invW = 1.0 / (0.13 * exp(-down * 0.35) + soft * 0.7);
            for (int i = -1; i <= 1; i++) {
                float x0 = (0.22 * i) * wide + swing * (1 + 0.25 * i) + frill * (1 - 0.6 * i), k = (q.x - x0) * invW;
                if (abs(k) < 2.5) c += mix(other, light, 0.4h) * half(fade3 * exp(-k * k) * (0.6 + 0.4 * sin(down * 15 + i * 2 + 1.5)));
            }
        }
        if (full) {
            for (int i = 0; i < 5; i++) {
                float h = hash11(i * 7.3 + 28.2), x0 = (-0.88 + 0.44 * i) * wide * (1 - 0.10 * down) + swing * (0.8 + 0.6 * h) + 0.07 * sin(down * (2.2 + h) - t * (0.9 + 0.4 * h) + h * 9) * down, k = (q.x - x0) / w0;
                if (abs(k) < 2.4) c += light * half(begins * exp(-k * k) * exp(-down * (0.32 + 0.4 * h)) * far * 0.42 * (0.018 / w0 + 0.12));
            }
        } else {
            float sx = wide * (1 - 0.10 * down) * 0.52;
            float k1 = (q.x + sx - swing) / w0, k2 = (q.x - sx - swing * 1.15) / w0;
            float fade = begins * exp(-down * 0.50) * far * 0.42 * (0.018 / w0 + 0.12);
            if (abs(k1) < 2.4) c += light * half(exp(-k1 * k1) * fade);
            if (abs(k2) < 2.4) c += light * half(exp(-k2 * k2) * fade);
        }
    }
    return c;
}

inline half3 far_jellies(float2 p, float squeeze, float t, float grain, Hues hue, constant Frame &f) {
    float2 q = layer(p, 11.0, f) - float2(0.0, f.time.z * 0.014);
    float2 cells = float2(3.4, 2.3), g = q * cells, id = floor(g);
    float3 h = hash23(id + 23.7 + floor(f.time.w * 32));
    if (h.z > 0.42) return 0;
    float size = 0.010 + 0.008 * h.y;
    float2 center = (id + 0.5 + (h.xy - 0.5) * 0.48) / cells;
    float2 o = (q - center) / size;
    if (abs(o.x) > 1.8 || o.y > 1.4 || o.y < -3.2) return 0;
    half3 col = tone(hue, fract(h.x * 3.7 + 0.18));
    float d2 = dot(o, o);
    half3 c = col * half(exp(-d2 * 0.55) * 0.12);
    float wide = 1 - 0.14 * squeeze, tall = 0.80 + 0.12 * squeeze;
    float2 b = float2(o.x / wide, o.y / (o.y > 0 ? tall : 0.35)); float r = length(b);
    float soft = grain / size, in = smoothstep(1 + soft, 1 - soft, r);
    if (in > 0) {
        float r2 = min(r, 1.0);
        c += col * half((0.25 + 0.70 * r2 * r2 * r2 * r2 + exp(-dot(o - float2(0, 0.15), o - float2(0, 0.15)) * 7.0) * 0.9) * in);
    }
    float down = max(0.0, -o.y - 0.02);
    if (down > 0 && down < 2.8) {
        float swing = 0.22 * sin(down * 1.4 - t * 1.0 + h.x * 6) * saturate(down * 0.7);
        float w0 = 0.08 + soft * 0.7;
        float k1 = (o.x + 0.32 * wide - swing) / w0, k2 = (o.x - 0.32 * wide - swing * 1.15) / w0;
        c += col * half(smoothstep(0.0, 0.4, down) * exp(-down * 0.65) * (exp(-k1 * k1) + exp(-k2 * k2)) * 0.32);
    }
    return c * half((0.42 + 0.28 * f.sound.y + 0.25 * f.mood.z) * (1 - 0.55 * f.mood.w));
}

struct Lantern { float2 way, to; float lit, size; };
inline Lantern hero_lantern(float quiet_, constant Frame &f) {
    float t = f.time.z * 0.95 + f.time.x * 0.20;
    float beatStep = (1.0 - exp(-f.beat.x * 2.5)) / 0.917915;
    float x = f.time.z / 52.0 + 0.30, n = floor(x), k = x - n + beatStep * 0.004 * quiet_;
    float3 h = hash23(float2(1, fmod(n, 8.0) + 2 + floor(f.time.w * 32)));
    float size = 0.080;
    float2 at = float2((-0.40 + 0.05 * h.x) * f.view.x + 0.012 * sin(t * 0.13), -0.62 + 0.90 * k);
    float lit = smoothstep(0.0, 0.14, k) * smoothstep(1.0, 0.75, k) * (0.60 + 0.34 * f.sound.y + 0.28 * f.mood.z) * (1 - 0.55 * f.mood.w) * 1.35;
    float lean = 0.20 * sin(t * 0.11) + 0.20 * (h.x - 0.5), all = lean + f.eye.z;
    return { float2(cos(all), sin(all)) / size, (turn(all) * (f.eye.xy / 2.2) - turn(lean) * at) / size, lit, size };
}

// MARK: - Behind the dancer

float4 back(float2 p, constant Frame &f, texture2d<float> noise) {
    // Keep pure functions of uniform Frame f unconditional at top so Metal hoists them into the per-draw preamble.
    Hues hue = hues(f); float shift = key(f);
    float quiet_ = smoothstep(0.0, 0.25, f.sound.w);
    float squeeze = smoothstep(0.0, 0.24, f.beat.x) * exp(-max(0.0, f.beat.x - 0.14) * 3.0) * 1.15 * quiet_;
    float dropRise = rise(f);
    Lantern hero = hero_lantern(quiet_, f);
    Tour o = tour(f);

    Seen whale = seen(p, o, dropRise, hue, shift, f, noise);
    float t = f.time.x, tz = f.time.z, grain = 2 * f.view.y, bright = day(p.y, f); float2 light = lamp(f); bool full = f.view.w > 0.55;
    half3 blue = half3(f.colours[1].rgb), sky = half3(f.colours[2].rgb), white = half3(f.colours[3].rgb);

    float below = smoothstep(0.42, -0.10, p.y);
    float rays = 0, fan = 0;
    half3 space = half3(f.colours[0].rgb);
    bool opaqueClose = whale.cover >= 0.99h && whale.clear > 0.80h;
    if (!opaqueClose) {
        half3 water = sea(p, f);
        float2 far = layer(p, 12, f);
        rays = shafts(far, 1.0, tz * 0.0052 + 0.2, full, f, noise);
        fan = atan2(far.x - light.x, max(0.05, light.y - far.y + 0.10));
        half3 split = tone(hue, 0.01 + shift + 0.40 * saturate(fan) + 0.08 * sin(fan * 9 + tz * 0.11));
        water += tone(hue, 0.06 + shift + 0.20 * far.x) * half(0.042 * smoothstep(0.34, -0.08, p.y) * smoothstep(-0.52, -0.12, p.y) * bright);
        water += mix(mix(sky, blue, 0.35h), split * 0.85h, 0.80h) * half(rays * bright * (0.92 + 0.42 * swell(fan, f)));
        space = water;
        if (whale.cover < 0.99h) {
            float cloud = 0.35;
            if (full || f.mood.z <= 0.12) {
                float2 q = layer(p, 900, f);
                float4 mist = look(q * float2(0.55, 0.85) + float2(tz * 0.0010, 0.3), noise);
                float4 mist2 = full ? look(float2x2(0.8776, 0.4794, -0.4794, 0.8776) * q * 1.6 + (mist.rg - 0.5) * 0.35, noise) : mist.grba;
                cloud = smoothstep(0.40, 0.95, mist.r * 0.62 + mist2.r * 0.42); float drift = 0.5 * mist2.r + 0.5 * mist.b;
                space += tone(hue, 0.02 + shift + 0.50 * drift * drift) * half(cloud * cloud * (0.175 + 0.065 * f.mood.x) * (0.25 + 0.75 * below) * (0.45 + 0.55 * bright));
                float2 s1 = motes_dot(q, 118, 0.05 + 0.55 * cloud + 0.10 * mist2.r, grain * 0.95);
                half3 stars_ = s1.x > 0 ? mix(spark(hue, s1.y), half3(1.0h), 0.35h) * half(s1.x) : half3(0);
                if (full && f.mood.z < 0.35) {
                    float2 s2 = motes_dot(float2x2(0.6216, 0.7833, -0.7833, 0.6216) * q + 3, 33, 0.08 + 0.45 * mist.r * mist.r, grain * 1.2);
                    if (s2.x > 0) stars_ += mix(spark(hue, s2.y), half3(1.0h), 0.15h) * half(s2.x * 1.8 * (1.0 - (0.35 * quiet_) * (0.5 - 0.5 * sin(t * (1 + s2.y * 2) + s2.y * 60))));
                }
                space += stars_ * half((0.10 + 0.90 * below) * (0.95 + 0.4 * f.mood.w));
            }

            if (p.y <= 0.42) {
                float jt = tz * 0.95 + t * 0.20;
                float2 to = float2(hero.way.x * p.x - hero.way.y * p.y, hero.way.y * p.x + hero.way.x * p.y) + hero.to;
                float d2 = dot(to, to);
                if (d2 < 7.0) space += tone(hue, 0.0475) * half(exp(-d2 * 0.70) * hero.lit * 0.13 * (0.82 + 0.55 * squeeze));
                if (hero.lit > 0.01 && abs(to.x) < 1.38 && to.y < 1.05 && to.y > -4.85) space += hero_jelly(to, squeeze, jt, grain / hero.size, hue, full) * half(hero.lit);
                if (full && f.mood.z < 0.25) space += far_jellies(p, squeeze, jt, grain, hue, f);
            }

            if (f.mood.z > 0) {
                float wake = 1 - f.mood.z, r = length((p - float2(0.03, -0.42)) * float2(1.0, 0.85)), front_ = 1.75 * (1 - exp(-wake * 3.2)), b = front_ - r;
                if (b > 0 && b < 1.2) space += living(hue, b * 1.9) * half(smoothstep(0.0, 0.16, b) * exp(-b * 3.8) * (0.25 + 1.1 * cloud + 0.9 * rays) * 0.42 * smoothstep(0.05, 0.6, f.mood.z));
            }
        }
        space = mix(space, mix(water, whale.skin, whale.clear), whale.cover);
    } else {
        space = mix(space, whale.skin, whale.clear);
    }
    half3 c = space;

    float shade = 0;
    if (o.shade > 0) {
        float2 along = o.line.zw, a = o.line.xy + along * NOSE, e = -along, r = light - p, g = a - p;
        float den = r.x * e.y - r.y * e.x; den = abs(den) < 1e-5 ? 1e-5 : den; float s = (g.x * e.y - g.y * e.x) / den, u = (g.x * r.y - g.y * r.x) / den;
        shade = smoothstep(0.02, 0.12, s) * step(s, 1.0) * smoothstep(-0.04, 0.12, u) * smoothstep(1.0, 0.70, u) * exp(-max(0.0, s) * 1.4) * o.shade;
    }
    float near = (full && p.y > -0.28 && !(opaqueClose && f.mood.z > 0.12)) ? shafts(layer(p, 3, f), 0.62, 0.55 - tz * 0.0072, false, f, noise) * (1 - 0.80 * shade) : rays * 0.45 * (1 - 0.80 * shade);
    if (shade > 0) c *= half(1 - 0.30 * shade);
    if (near > 0.005) c += mix(mix(sky, white, 0.25h), tone(hue, 0.24 + shift - 0.20 * saturate(fan)), 0.55h) * half(near * bright * (0.40 + 0.20 * swell(fan + 0.2, f)));

    // Clustered plankton in front of the whales (skipped on the glowing drop whale belly and at q0.4 drop where front wake carries the foreground).
    if ((!opaqueClose && (full || f.mood.z <= 0.12)) || (full && f.mood.z <= 0.12)) {
        float seen_ = 0.30 + 2.2 * (near + 0.6 * rays) + 0.15 * below; half3 dust = 0;
        float2 aside = 0;
        if (f.mood.z > 0) {
            float a = 1 - f.mood.z, x = (p.x - 0.03 - 0.05 * sin(p.y * 5 + a * 3)) / 0.20, tail = dropRise - 0.75;
            seen_ += 9 * exp(-x * x) * smoothstep(0.25, -0.10, p.y - tail) * smoothstep(0.0, 0.45, f.mood.z + 0.12) * smoothstep(0.05, 0.3, a);
            float2 o_ = p - float2(0.05, dropRise + 0.56); float d2 = dot(o_ * float2(1, 0.8), o_ * float2(1, 0.8)), bow = exp(-d2 * 30) * smoothstep(1.6, 0.5, since(f)); aside = o_ * bow * 0.75; seen_ += 5 * bow;
        }
        float sway = 0.015 * sin(tz * 0.22 + t * 0.03 + p.y * 3.0);
        float2 m3 = layer(p - aside * 1.2, 1.4, f) + float2(sway, 0.0110 * tz);
        float2 d3 = motes_soft(float2x2(-0.1288, 0.9917, -0.9917, -0.1288) * m3, 8.5, 0.32, grain * 3.2, 0.8);
        if (d3.x > 0) dust += mix(spark(hue, d3.y), white, 0.15h) * half(d3.x * 0.42);
        if (full) {
            float2 m1 = layer(p - aside * 0.8, 3.2, f) + float2(sway * 0.8, -0.0055 * tz);
            float crowd = 0.16 + 1.65 * sq(0.5 + 0.5 * sin(m1.x * 5.8 + sin(m1.y * 4.7 + 0.9)));
            float2 d1 = motes_dot(m1, 30, 0.44 * crowd, grain * 1.55);
            if (d1.x > 0) dust += mix(spark(hue, d1.y), white, 0.14h) * half(d1.x * (0.72 + 0.36 * quiet_ * sin(t * (0.7 + 1.3 * d1.y) + d1.y * 90)) * 1.25);
        }
        c += dust * half(seen_ * (0.65 + 0.35 * bright));
    }

    if (f.mood.w > 0.001) {
        float2 b = (p - float2(0.02, -0.62)) * float2(1.0, 1.25);
        c += (tone(hue, 0.92) * half(exp(-dot(b, b) * 30) * 0.55) + tone(hue, 0.08) * half(exp(-dot(b, b) * 9) * 0.12)) * half(f.mood.w);
    }
    return float4(float3(max(half3(0), c)), 1);
}

// MARK: - Around the dancer

inline bool near_chord(float2 p, float2 a, float2 b, float pad) {
    float2 v = b - a, o = p - a; float vv = dot(v, v);
    o -= v * saturate(dot(o, v) / max(1e-9, vv));
    return dot(o, o) < pad + 0.050 * vv;
}

float4 aura(float d, float2 edge, float2 p, constant Frame &f, texture2d<float> noise) {
    Hues hue = hues(f); float shift = key(f);
    if (d < -0.02) return 0;
    float t = f.time.x, tz = f.time.z, grain = 2 * f.view.y, far = max(0.0, d);
    bool full = f.view.w > 0.55;
    int nh = hands(f);
    bool crowd = nh > 2;
    bool bigCrowd = f.people.x > 2.5;

    // Pre-test CPU-computed hand reach boxes into a bitmask so empty water exits immediately and curl is sampled once outside the loop.
    uint mask = 0;
    float reachPad = bigCrowd ? 0.062 : 0.082;
    for (int i = 0; i < nh; i++) {
        float4 bx = f.reach[i];
        bool hit = (bx.x == 0 && bx.z == 0) || (bx.x <= bx.z && all(p >= bx.xy - reachPad) && all(p <= bx.zw + reachPad));
        if (hit) mask |= (1u << i);
    }
    if (mask == 0 && far > 0.14) return 0;

    float2 qp = p;
    if ((mask != 0 || far <= 0.14) && !bigCrowd) {
        float2 curl = look(p * 1.15 + float2(tz * 0.015, -tz * 0.024), noise).rg - 0.5;
        qp = p + curl * 0.055 * smoothstep(0.0, 0.06, far);
    }

    float stirred = 0, fresh = 0, core = 0, age = 0, sum = 0;
    int step = full ? (bigCrowd ? 4 : (crowd ? 3 : 2)) : 4;
    int limit = bigCrowd ? 8 : 15;
    while (mask != 0) {
        int i = ctz(mask);
        mask &= mask - 1;
        constant float4 *tr = f.trail + i * 16;
        float4 a = tr[0];
        if (a.z < 0) continue;
        float left = 1;
        for (int n = 0; n < limit; n += step) {
            int n2 = min(limit, n + step);
            float4 b = tr[n2];
            if (b.z < 0) break;
            if (a.w >= 0.25 || b.w >= 0.25) {
                float pad = 0.042 + 0.045 * b.z;
                if (all(p >= min(a.xy, b.xy) - pad) && all(p <= max(a.xy, b.xy) + pad)) {
                    float2 v = b.xy - a.xy, o = qp - a.xy;
                    float m = saturate(dot(o, v) / max(1e-8, dot(v, v))); o -= v * m;
                    float d2 = dot(o, o), then = mix(a.z, b.z, m), wide = 0.0045 + 0.034 * then, w2 = wide * wide;
                    if (d2 <= 5.0 * w2) {
                        float spd = smoothstep(0.25, 1.6, mix(a.w, b.w, m));
                        float w = exp(-d2 / w2) * spd * smoothstep(1.55, 0.2, then);
                        left *= 1 - 0.85 * w; age += w * then; sum += w; fresh = max(fresh, w * exp(-then * 5));
                        if (!bigCrowd && then < 0.55) {
                            float2 o_ = p - a.xy - v * m; float c2 = dot(o_, o_);
                            if (c2 < 8.5e-5) core = max(core, exp(-c2 * 71428.5) * spd * smoothstep(0.55, 0.0, then));
                        }
                    }
                }
            }
            a = b;
        }
        stirred += 1 - left;
        if (bigCrowd && stirred > 0.75) break;
    }
    if (far > 0.14 && stirred < 0.002) return 0;

    age /= max(1e-4, sum) * 1.2;
    if (stirred >= 0.002) {
        float4 rn = look(qp * 2.6 + float2(0.3, tz * 0.022), noise);
        float rag = rn.r * 0.65 + (full ? rn.a : rn.g) * 0.35;
        stirred *= smoothstep(age * 0.62 - 0.06, age * 0.62 + 0.20, rag);
        age /= max(1e-4, stirred) * 1.3;
    }

    float quiet_ = smoothstep(0.0, 0.25, f.sound.w);
    float lit = 0, patch = 0.5, close = 0, face = 1;
    if (far <= 0.14) {
        lit = facing(d, edge, p, lamp(f), f);
        patch = look(mix(edge, p, 0.65) * 1.5 + float2(tz * 0.024, -tz * 0.038), noise).r;
        float dance = (0.22 + 0.85 * f.mood.y + 0.5 * f.mood.z) * (0.45 + 0.55 * quiet_);
        int all = clamp(int(f.people.x + 0.5), 1, 4);
        for (int i = 0; i < all; i++) {
            float hr = max(0.01, f.heads[i].z); float2 hv = (p - f.heads[i].xy) / hr; float h2 = dot(hv, hv);
            if (h2 < 6.25) face *= mix(1.0, smoothstep(1.05, 2.5, sqrt(h2)), f.heads[i].w);
        }
        close = exp(-far * 34) * smoothstep(0.26, 0.72, patch * 0.8 + 0.25 * lit) * dance * 1.15 * (0.80 + 0.35 * f.sound.x) * mix(0.22, 1.0, face);
    }
    float alive = saturate(close * 0.75 + stirred);
    if (alive < 0.002 && far > 0.035) return 0;

    half3 white = half3(f.colours[3].rgb);
    int who = (full && !bigCrowd && far <= 0.14) ? whose(p, f) : 0;
    float flowTex = (full && !bigCrowd) ? look(mix(edge, p, 0.5) * 0.8 + float2(-tz * 0.02, tz * 0.03), noise).r : patch;
    float flowing = 0.01 + shift + 0.12 * who + 0.42 * smoothstep(0.26, 0.74, flowTex), old = saturate(age);
    half3 lightly = mix(tone(hue, flowing), living(hue, 0.04 + 0.86 * sqrt(old)), half(saturate(stirred * 1.6)));
    half3 c = living(hue, 0.20 + 0.25 * old) * half(core * 0.55) + lightly * half(alive * alive * 0.38 + stirred * 0.16) + mix(lightly, white, 0.5h) * half(fresh * 0.22);
    if (far < 0.035) c += mix(tone(hue, flowing - 0.10), white, half(0.45 * lit)) * half(exp(-far * 190) * (0.05 + 0.60 * lit * lit) * (0.35 + 0.9 * patch) * 0.56 * mix(0.28, 1.0, face));
    if (full && alive > 0.015 && d > -0.002) {
        float2 g = qp + float2(0.004 * sin(t * 0.7 + p.y * 30), -tz * 0.010);
        half3 mc = 0;
        if (!bigCrowd) {
            float2 a = motes_dot(g, 84, 0.75, grain * 1.25);
            if (a.x > 0) mc += mix(lightly, spark(hue, a.y), 0.6h) * half(a.x * 1.6);
        }
        float2 b = motes_dot(float2x2(0.7648, 0.6442, -0.6442, 0.7648) * g + 0.5, 41, 0.60, grain * 1.55);
        if (b.x > 0) {
            float wink = 0.70 + 0.30 * quiet_ * sin(t * 5 + b.y * 40);
            mc += mix(lightly, spark(hue, b.y), 0.7h) * half(b.x * wink * 2.4);
        }
        c += mc * half(alive * (0.55 + alive) * smoothstep(-0.002, 0.004, d));
    }
    return float4(float3(max(half3(0), c)), saturate(alive * 0.25)) * f.dancer.w;
}

// MARK: - In front of the lens

float4 front(float2 p, constant Frame &f, texture2d<float> noise) {
    float tz = f.time.z, grain = 2 * f.view.y; half3 white = half3(f.colours[3].rgb), c = 0;
    bool full = f.view.w > 0.55;
    float a = 1 - f.mood.z;
    bool hasWake = f.mood.z > 0 && a > 0.05;
    float2 q = p + f.eye.xy * 2.2 + float2(0.03 * sin(tz * 0.16 + p.y * 2), 0.012 * tz);
    float2 m = motes_soft(q, 3.1, 0.55, 0.0075, 1.0);
    if (m.x <= 0 && !hasWake) return 0;
    Hues hue = hues(f);
    if (m.x > 0) c += spark(hue, m.y) * half(min(m.x, 1.0) * 0.075 * (0.4 + 0.6 * day(p.y, f)));

    if (hasWake) {
        float run = 1.9 * pow(a, 1.2), here = smoothstep(0.08, 0.30, a) * smoothstep(1.0, 0.55, a);
        int layers = full ? 3 : 2;
        for (int i = 0; i < layers; i++) {
            float speed = 1 + 0.55 * i, y = p.y - run * speed, bend = 0.045 * sin(p.y * 3.2 + i * 2.1 - a * 5) + 0.02 * sin(p.y * 8 + i);
            float2 cells = float2(9 - 2 * i, 3.2 - 0.6 * i), g = float2(p.x + bend + i * 0.37, y) * cells, n = floor(g); float3 h = hash23(n + i * 31);
            if (h.z > 0.52) continue;
            float2 o = (g - n - 0.5 - (h.xy - 0.5) * float2(0.6, 0.4)) / cells; float thin = grain * (0.9 + 1.3 * h.x * h.x + 0.8 * i), tail = 0.045 * speed * (1 - 0.7 * a) + 0.004;
            float along = saturate(-o.y / tail), x = o.x / (thin * (1 - 0.65 * along)), over = max(0.0, o.y) / thin;
            float d2 = x * x + over * over;
            if (d2 > 8.0) continue;
            float light = exp(-d2) * (1 - along) * (1 - along) * (0.35 + 1.5 * h.x * h.x);
            c += mix(spark(hue, h.y), white, half(0.45 * (1 - along))) * half(light * here * (1.7 - 0.35 * i));
        }
    }
    if (c.r + c.g + c.b < 1e-4h) return 0;
    float2 them = (p - f.juju.xy) / max(0.05, f.juju.z * 0.72); if (f.juju.w > 0) c *= half(smoothstep(0.80, 1.20, length(them)));
    int all = clamp(int(f.people.x + 0.5), 1, 4);
    for (int i = 0; i < all; i++) {
        float2 up = f.heads[i].xy, feet = (f.steps[i].xy + f.steps[i].zw) * 0.5, us = (p - (up + feet) * 0.5) / float2(0.13, 0.62 * max(0.3, up.y - feet.y));
        c *= half(mix(1.0, smoothstep(0.75, 1.25, length(us)), f.heads[i].w));
    }
    return float4(float3(max(half3(0), c)), 0);
}

} }
SPACE_WORLD(whale)
