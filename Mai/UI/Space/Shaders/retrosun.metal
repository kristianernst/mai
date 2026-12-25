// name: Retro Sun
// for: 80s, synth pop, synthwave, city pop
// colours: #0B0326 #5A22D6 #FF2E93 #1FE0FF #FFC98A
// ground: none
// echoes: 0.3
#include "Space.h"

// A night ride, and one real place. The eye is at the origin and looks along z, and a ray is (x, y, 1), so a place in the
// view is also a direction. The dancer stands at z = 1. The floor lies EYE below and can curl up into a tunnel. The water and
// the chrome look into the same far() that the eye does, so every reflection is the real one.
// Everything on the road moves with one clock, road(), so lines, posts and gates never slip and all of them pass on the beat.
namespace space { namespace retrosun {

constant float EYE = 0.17;                 // height of the eye over the floor
constant float TUNNEL = 0.34;              // radius of the tunnel, just wide enough for raised arms
constant float CELL = 0.133518;            // 16 squares fit round the tunnel exactly
constant float ROUND = 0.205;              // the sun
constant float POST = 0.46;                // how far from the middle of the road the posts stand

inline float sq(float x) { return x * x; }

// MARK: - The ride

/// Beats since the drop. After eight it's over.
inline float since(constant Frame &f) { return (1 - f.mood.z) * 8; }
/// How far the floor has curled up: 0 flat, 1 a tunnel.
inline float lift(constant Frame &f) {
    float s = 1 - f.mood.z;
    if (f.mood.z <= 0) return 0;
    float up = 1 - exp(-s * 20) * (cos(s * 24) + 0.8 * sin(s * 24)), down = 1 - smoothstep(0.62, 1.0, s);
    return up * down;
}
/// Two squares a beat in a quiet song, four in a loud one.
inline float gear(constant Frame &f) { return f.mood.x > 0.30 ? 4 : 2; }
/// Lights fade while the gear changes, so nobody sees the jump.
inline float geared(constant Frame &f) { return smoothstep(0.0, 0.03, abs(f.mood.x - 0.30)); }
/// Squares that went by. Every beat gives a push, and the drop a big one that ends on a whole number.
inline float road(constant Frame &f) { return gear(f) * (f.beat.y + 0.045 * sin(f.beat.x * 6.2832)) + 16 * (1 - sq(f.mood.z)); }
/// Squares a second.
inline float speed(constant Frame &f) { return f.beat.w * (gear(f) + 4 * f.mood.z); }

/// 0 in a quiet song, 1 in any other. It says nothing about how loud, so large things that hang on it stay calm when the energy jumps.
inline float awake(constant Frame &f) { return smoothstep(0.24, 0.34, f.mood.x); }

/// The curve ahead: how far to the side and up the road has gone in the distance. Long curves on the road, and in the tunnel one to
/// the left and one to the right, a bar each.
inline float2 curve(constant Frame &f) {
    float b = since(f), on = f.mood.z > 0 ? smoothstep(0.0, 1.0, b) : 0;
    return float2(0.075 * awake(f) * sin(f.beat.y * 0.19635), 0) + on * float2(-0.135 * sin(b * 0.7854), 0.055 * sin(b * 0.3927) * lift(f));
}
inline float bends(float z) { return 1 - exp(-0.11 * sq(max(0.0, z - 0.7))); }
/// We lean into it, and the sky goes the other way.
inline float2 ray(float2 p, constant Frame &f) { return turn(f.eye.z + curve(f).x * 0.48) * p - float2(0, f.veil.z); }
inline float pan(constant Frame &f) { return 0.016 * cos(f.beat.y * 0.19635) * awake(f) + (f.mood.z > 0 ? 0.030 * (1 - cos(since(f) * 0.7854)) : 0); }

// MARK: - Hues

/// Seven hues in a circle, all made of the world's own five colours: cyan, azure, violet, magenta, orange, gold, and mint as the surprise.
/// Every light has its place on it. x runs in whole numbers.
inline float3 hue(constant Frame &f, float x) {
    float3 cyan = f.colours[3].rgb, violet = f.colours[1].rgb * 1.7, rose = f.colours[2].rgb, gold = f.colours[4].rgb;
    float4x3 cold = float4x3(cyan, mix(cyan, violet, 0.55) * float3(0.8, 0.8, 1.25), violet, rose);
    float3x3 warm = float3x3(mix(rose, gold, 0.55) * float3(1, 0.85, 0.40), gold * float3(1, 1.04, 0.50), cyan * float3(1, 1, 0.42) + gold * float3(0.10, 0.22, 0));
    x = fract(x) * 7; float4 a = abs(x - float4(0, 1, 2, 3)); a.x = min(a.x, 7 - x); a = saturate(1 - a); float3 b = saturate(1 - abs(x - float3(4, 5, 6)));
    return cold * (a * a * (3 - 2 * a)) + warm * (b * b * (3 - 2 * b));
}
/// From cyan at 0 through blue, violet, magenta and orange to gold at 1.
inline float3 sunset(constant Frame &f, float x) { return hue(f, saturate(x) * 0.7142); }
/// The key of colour. A loud song has another one than a quiet song, so after the drop the picture stays changed. Every eight bars the director turns all five.
inline float key(constant Frame &f) { return 0.14 * smoothstep(0.45, 0.9, f.mood.x); }

// MARK: - Lines

/// A line on every whole number, `thick` its half width and w the size of a pixel, both in squares. Thinner than a pixel it
/// gets fainter instead of thinner, and far away it becomes the average, so nothing shimmers.
inline float line(float v, float w, float thick) {
    float d = abs(fract(v + 0.5) - 0.5), wide = max(thick, w * 0.75), l = smoothstep(wide + w * 0.75, max(0.0, wide - w * 0.75), d) * thick / wide;
    return mix(l, 2 * thick, smoothstep(0.30, 0.7, w));
}
inline float halo(float v, float w, float k) {
    float d = abs(fract(v + 0.5) - 0.5);
    return mix(exp(-d * k), 2 / k, smoothstep(0.2, 0.6, w));
}

// MARK: - The sun

/// Bars since this world appeared, with a little step on every bar.
inline float bars(constant Frame &f) { return max(0.0, f.time.y * f.beat.w * 0.25 - 0.13 * sin((f.beat.z + 0.08) * 6.2832)); }
/// Half set in a quiet song, higher in any other. It's far too big to hop, so only the drop lifts it: over two beats, a touch too high, back to its
/// place by the fourth, and slowly down again while the road unrolls. With every bar it sinks a little, so no two moments of a clip look the same.
inline float2 at_sun(constant Frame &f) {
    float b = since(f), rise = f.mood.z > 0 ? (1.04 * smoothstep(0.1, 2.0, b) - 0.04 * smoothstep(2.0, 4.0, b)) * (1 - smoothstep(4.0, 8.0, b)) : 0;
    return float2(pan(f), mix(0.022, 0.138, awake(f)) + 0.066 * rise - 0.080 * (1 - exp(-bars(f) / 9)) - 0.06 * exp(-f.time.y * 1.6)); }
/// 0 with the sun up … 1 when it's gone.
inline float night(constant Frame &f) { return 1 - smoothstep(-0.04, 0.15, at_sun(f).y); }
inline float power(constant Frame &f) { return (0.58 + 0.20 * f.mood.x + 0.16 * f.sound.x) * (1 - 0.62 * f.mood.w) * (1 + 0.25 * f.mood.z); }

/// q is a place in radii of the sun, w how blurred it is. Premultiplied.
inline float4 sun(float2 q, float w, constant Frame &f) {
    float d = length(q), disc = smoothstep(1 + w, 1 - w, d);
    if (disc <= 0) return 0;
    // Bars that get thinner on the way down and sink slowly. They stay where the sky is, so the sun dips into them.
    float low = saturate((0.46 - q.y) / 1.46), s = low * 9 - f.time.z * 0.25, ws = w * 6.2 + 1e-3;
    float gap = 0.80 * pow(low, 0.8) * (1 + 0.22 * f.mood.w), g = smoothstep(gap * 0.5 + ws, gap * 0.5 - ws, abs(fract(s + 0.5) - 0.5));
    g = mix(g, gap, smoothstep(0.2, 0.6, ws)) * smoothstep(0.0, 0.03, low);
    float h = q.y * 0.5 + 0.5 - 0.22 * night(f);
    float3 c = h > 0.45 ? blend(f.colours[2].rgb, f.colours[4].rgb, smoothstep(0.45, 1.0, h)) : blend(f.colours[1].rgb, f.colours[2].rgb, smoothstep(-0.30, 0.45, h));
    c *= (1.05 + 0.45 * h) * mix(0.42, 1.0, smoothstep(-0.75, 0.35, q.y));  // dark enough below that whoever stands there stands out
    // Film spills red round bright edges, so the gaps are never quite empty.
    float3 spill = f.colours[2].rgb * float3(1, 0.4, 0.55) * (0.07 + 0.16 * exp(-abs(0.5 - abs(fract(s + 0.5) - 0.5) - (0.5 - gap * 0.5)) * 14));
    return float4(mix(c, spill + f.colours[0].rgb * 0.7, g), 1) * disc;
}

/// The sky in a direction over the horizon, without stars.
inline float3 sky(float2 v, float w, constant Frame &f) {
    float y = max(0.0, v.y), dark = 1 - 0.45 * night(f);
    // From gold on the horizon through rose and violet to a blue night.
    float3 c = f.colours[0].rgb * 0.34 + mix(f.colours[3].rgb, f.colours[1].rgb, 0.62) * 0.030 + (f.colours[1].rgb * 0.24 * exp(-y * 4.6) + f.colours[2].rgb * 0.30 * exp(-y * 13) + hue(f, 0.58) * 0.34 * exp(-y * 38)) * dark;
    float2 q = (v - at_sun(f)) / ROUND; float d = max(0.0, length(q) - 1), p = power(f);
    c += (blend(f.colours[1].rgb, f.colours[2].rgb, 0.6) * 0.24 * exp(-d * 2.4) + f.colours[2].rgb * float3(1, 0.5, 0.7) * 0.40 * exp(-d * 13)) * p;
    float4 s = sun(q, w / ROUND, f);
    return c * (1 - s.a) + s.rgb * p;
}

// MARK: - The lamp that passes right now

/// Which post goes by, 1 on its way out. xyz its hue, w its side.
inline float4 lamp(constant Frame &f, float back = 0) {
    float n = floor(road(f) / 4) - back;
    return float4(hue(f, n * 0.1875 + key(f)), fract(n * 0.5) < 0.25 ? 1.0 : -1.0);
}

// MARK: - The city

/// Two rows of towers on the horizon, thousands of windows in all hues that blink with the treble, and signs on the roofs.
inline float3 city(float2 v, float3 c, float w, constant Frame &f) {
    if (v.y > 0.12) return c;
    float beat = floor(f.beat.y * 2), left = 1; float3 sum = 0;
    for (int k = 1; k >= (f.view.w > 0.6 ? 0 : 1) && left > 0.02; k--) {
        float slots = k ? 27 : 41, s = (v.x + pan(f) * 0.6 + f.eye.x / (k ? 13 : 19)) * slots + k * 7.3, i = floor(s), at = s - i - 0.5; float3 h = hash23(float2(i, k + 11));
        float tall = (k ? 0.050 : 0.076) * (0.30 + 0.95 * h.x * h.x) * (0.75 + 0.55 * exp(-sq(v.x * 5))) + 0.004, wide = 0.31 + 0.17 * h.y;
        // Some towers step back near the top, some carry a mast.
        if (v.y > tall * 1.45 + 0.004) continue;
        float roof = tall * (abs(at) > wide * 0.55 && h.z > 0.45 ? 0.80 : 1.0);
        float in = saturate(0.5 + (wide - abs(at)) / (w * slots)) * saturate(0.5 + (roof - v.y) / w);
        if (h.z > 0.80) in = max(in, saturate(1.2 - abs(at) / slots / max(0.0006, w * 0.7)) * step(v.y, tall * 1.45) * 0.8);
        float3 sign = hue(f, h.z * 3.1 + key(f)), wall = f.colours[0].rgb * (k ? 0.30 : 0.55) + mix(sign, f.colours[2].rgb, 0.5) * (k ? 0.035 : 0.08) * exp(-v.y * 34);
        float2 cell = float2(at / slots / 0.0045, v.y / 0.0056), id = floor(cell), q = fract(cell) - 0.5; float3 own = hash23(id + float2(i * 17.0, k * 91.0));
        float blink = 0.55 + 1.9 * f.sound.z * step(0.62, hash21(id * 1.7 + float2(beat, i))), lit = step(0.46, own.x) * blink * smoothstep(0.0024, 0.0012, w), far_ = smoothstep(0.0012, 0.0024, w);
        float pane = smoothstep(0.42, 0.24, abs(q.x)) * smoothstep(0.42, 0.22, abs(q.y)) * step(abs(at) + 0.05, wide) * step(v.y + 0.003, roof);
        wall += (mix(hue(f, own.y), f.colours[4].rgb, step(0.72, own.z)) * pane * lit * (0.7 + 1.3 * own.z) + sign * 0.20 * far_ * (0.7 + 0.8 * f.sound.z)) * (k ? 1.5 : 0.9);
        wall += sign * exp(-abs(v.y - roof + 0.0015) / max(0.0011, w)) * step(0.45, h.y) * (0.7 + 1.1 * f.sound.y) * (k ? 1.1 : 0.6);
        sum += wall * in * left; left *= 1 - in;
    }
    return sum + c * left;
}

/// Beams of coloured light over the city that swing with the bars.
inline float3 beams(float2 v, constant Frame &f) {
    float3 c = 0;
    for (int i = 0; i < 3; i++) {
        float a = 0.52 * sin(f.beat.y * 0.3927 + i * 2.1) + (i - 1) * 0.30; float2 o = v - float2((i - 1) * 0.135 + pan(f), 0.012), to = float2(sin(a), cos(a));
        float along = dot(o, to), off = o.x * to.y - o.y * to.x, wide = 0.0035 + 0.055 * max(0.0, along);
        c += hue(f, key(f) + 0.02 + i * 0.29) * exp(-sq(off / wide)) * exp(-along * 4.2) * smoothstep(0.0, 0.03, along) * (0.35 + 0.65 * pulse(f, 3));
    }
    return c * 0.42 * smoothstep(0.15, 0.7, f.mood.x + 0.1) * (1 - f.mood.w);
}

// MARK: - Chrome mountains

/// What a mirror sees in any direction. Ahead is our sky. Behind us is a cold evening that only the chrome gets to see:
/// a white line of light on the horizon with blue over it, which is what makes chrome look like chrome.
inline float3 mirrored(float3 r, constant Frame &f) {
    r = normalize(r);
    float ahead = smoothstep(-0.30, 0.65, dot(r, normalize(float3(0, 0.16, 1)))), y = r.y;
    float3 cold = f.colours[3].rgb, warm = f.colours[2].rgb;
    float3 behind = f.colours[0].rgb * 0.22 + hue(f, 0.27 - 0.22 * smoothstep(0.7, 0.05, y)) * 0.46 * exp(-max(0.0, y) * 3.2) + mix(cold, float3(1), 0.30) * 1.05 * exp(-sq((y - 0.05) * 13)) + hue(f, 0.89) * 0.40 * exp(-sq((y - 0.20) * 9));
    float3 front = f.colours[0].rgb * 0.35 + (mix(warm, hue(f, 0.30), smoothstep(0.15, 0.6, y)) * 0.70 * exp(-max(0.0, y) * 2.8) + hue(f, 0.60) * 1.3 * exp(-sq((y - 0.13) * 9)) + hue(f, 0.71) * 1.0 * exp(-sq((y - 0.06) * 16))) * mix(0.55, 1.0, power(f));
    float3 c = mix(behind, front, ahead);
    // Under the horizon lies the dark floor.
    return mix(c, f.colours[0].rgb * 0.3 + mix(cold, warm, ahead) * 0.10, smoothstep(0.03, -0.03, y));
}

/// A fold: x its height 0…1, y its slope, round on the ridge and a little less round in the valley.
inline float2 fold(float x, float soft) {
    float a = fract(x) - 0.5, r = sqrt(a * a + soft * soft), b = 0.5 - abs(a);
    return float2(1 - 2 * r, -2 * a / r * b / sqrt(b * b + soft * soft * 0.3));
}

/// Light on a mountain. u runs across it, 0.5 is under the tip, deep is how far under the ridge.
inline float3 chrome(float2 v, float u, float deep, float seed, constant Frame &f) {
    bool hi = f.view.w > 0.6;
    float y = u + 0.10 * sin(deep * 3.3 + seed * 6) * smoothstep(0.0, 0.5, deep);
    float2 spur = fold(clamp(y, 0.02, 0.98), 0.09), gully = fold(y * 2.3 + deep * 0.7 + seed, 0.16);
    float2 crease = hi ? fold(y * 1.1 - deep * 2.1 + seed * 3, 0.14) : float2(0.5, 0.0);
    float some = smoothstep(0.0, 0.30, deep);
    float3 n = normalize(float3(-(0.46 * spur.y + some * (0.20 * gully.y + 0.10 * crease.y)), -0.05 + 0.50 * smoothstep(-0.05, 1.3, deep) + some * (0.16 * gully.x + 0.12 * crease.x - 0.10), -0.80));
    float3 look = normalize(float3(v, 1)), r = reflect(look, n), c = mirrored(r, f); float part = fract(road(f) / 4), graze = 1 + dot(look, n);
    // Oil on chrome, and every lamp that rushes past runs over it.
    float3 sheen = hi ? mix(float3(1), 1.9 * film(1 - graze, 0.30 + 0.35 * deep + 0.1 * sin(seed + f.beat.y * 0.3927)), 0.16 + 0.42 * smoothstep(0.25, 0.75, graze)) : float3(1.12);
    c *= mix(0.45, 1.0, smoothstep(0.2, 0.6, f.mood.x)) * sheen;
    if (hi) { float4 l = lamp(f); float t = part; c += l.rgb * pow(saturate(dot(r, normalize(float3(l.w * 1.1, 0.22, 0.9 - 1.5 * t)))), 14.0) * 1.3 * exp(-t * 1.6) * f.mood.x * geared(f) * (1 - f.mood.w); }
    return c;
}

/// The mountains over what's behind them: three peaks on each side that are the equaliser.
/// Bass outside and tallest, then the middle, then treble. Kept under a quarter of the screen height with natural alpine shoulders.
inline float3 mountains(float2 v, float3 c, float w, constant Frame &f) {
    if (v.y > 0.32) return c;
    bool hi = f.view.w > 0.6;
    float3 air = blend(f.colours[1].rgb, f.colours[2].rgb, 0.55) * 0.42 * (1 - 0.4 * night(f));
    float x = v.x + pan(f) * 0.5;
    float half_ = clamp(f.view.x * 0.5, 0.22, 0.36), side = x < 0 ? -1 : 1, beat = round(f.beat.y - f.beat.x), snare = fract(beat * 0.5) * 2;
    float3 band = float3(f.sound.z, f.sound.y * (0.55 + 0.95 * snare * pulse(f, 4)), f.sound.x), rest = float3(0.36 * f.sound.w, f.sound.y * 0.55, 0.36 * f.sound.w), glow = 0;
    const float3 where = float3(0.33, 0.57, 0.87) * half_, tall = float3(0.086, 0.128, 0.160), wide = float3(0.045, 0.068, 0.102), away = float3(15, 11, 8);
    for (int k = 0; k < 3; k++) {
        if (abs(x * side - where[k]) > wide[k] * 1.55 + 0.035 || v.y > tall[k] * 1.35 + 0.05) continue;
        float own = hash21(float2(k * 7 + side, 5)), s = (x + f.eye.x / away[k]) * side - where[k] * (0.97 + 0.06 * own), W = wide[k] * (0.94 + 0.14 * own);
        // Up in 60 ms from where it stood, a little too high, the inner ones first.
        float now = (k == 0 ? fract(f.beat.x * 2) * 0.5 : f.beat.x) / max(0.5, f.beat.w) - 0.0125 * k, up60 = smoothstep(0.0, 0.06, now), over = 1 + 0.08 * up60 * (1 - smoothstep(0.06, 0.20, now));
        float loud = pow(saturate(mix(min(rest[k], band[k]), band[k], up60)), 1.25) * over * (0.88 + 0.24 * mix(hash21(float2(beat - 1, k * 3 + side)), hash21(float2(beat, k * 3 + side)), up60)) * mix(0.33, 1.0, awake(f));
        float up = min(0.225, tall[k] * (0.28 + 0.82 * loud + 0.14 * f.mood.z * smoothstep(0.0, 0.3, since(f))) * (1 - 0.5 * f.mood.w));
        // The tip leans a little, and the flanks have broad natural mountain shoulders.
        float lean = (own - 0.5) * 0.42 * W, u = s < lean ? 0.5 * (s + W) / (W + lean) : 0.5 + 0.5 * (s - lean) / (W - lean);
        if (hi && abs(s) < W * 1.35 + 0.025) glow += (k == 1 ? hue(f, 0.40) : k == 0 ? hue(f, 0.0) : hue(f, 0.62)) * sq(loud) * exp(-length(float2(s - lean, (v.y - up * 0.97) * 0.8)) * 60) * 0.50;
        if (u <= 0 || u >= 1) continue;
        // A main summit and broad shoulders on each side, each with facets of its own.
        float mainly = 1 - abs(u - 0.5) / 0.36, left = 0.62 * (1 - abs(u - 0.24 - 0.04 * own) / 0.26), right = 0.48 * (1 - abs(u - 0.78 + 0.05 * own) / 0.23), ridge = max(mainly, max(left, right));
        u = ridge == mainly ? 0.5 + (u - 0.5) / 0.72 : ridge == left ? 0.5 + (u - 0.24 - 0.04 * own) / 0.52 : 0.5 + (u - 0.78 + 0.05 * own) / 0.46; ridge = max(0.0, ridge);
        float top = up * (ridge + 0.045 * (fold(u * 5.3 + own, 0.06).x - 0.5) * smoothstep(0.0, 0.2, ridge) * smoothstep(1.0, 0.75, ridge)), q = top - v.y;
        float steep = 1.45 * up / W, cover = saturate(0.5 + q / (w * sqrt(1 + steep * steep)));
        if (cover <= 0) continue;
        c = mix(c, mix(chrome(v, u, max(0.0, q) / (up * 0.8 + 0.01), own * 4 + k, f), air, saturate(0.03 + 0.05 * (2 - k) + 0.55 * exp(-max(0.0, v.y) * 50))), cover);
    }
    return c + glow * smoothstep(0.1, 0.6, f.mood.x);
}

/// Everything beyond the floor.
inline float3 far(float2 v, float w, constant Frame &f, float rocks = 1) {
    bool hi = f.view.w > 0.6;
    float3 c = sky(v + f.eye.xy / 40, w, f);
    return rocks > 0 ? mix(c, mountains(v, (w >= 0.0025 && !hi) ? c : city(v, (w < 0.0025 && hi) ? c + beams(v, f) : c, w, f), w, f), rocks) : c;
}

// MARK: - Lights along the road

/// Posts of neon, one a beat, left and right in turn. They stand on the grid, smear as they rush by, and leave the picture on the beat.
/// Below their foot is their reflection.
inline float3 posts(float2 v, float ripple, constant Frame &f) {
    float edge = POST / clamp(f.view.x * 0.5, 0.20, 0.40), q = road(f) / 4, part = fract(q), bent = curve(f).x, ours = v.x < bent * 0.42 ? 0.0 : 1.0; float3 c = 0;
    // Left and right in turn, so on our side only every second one.
    for (int j = int(fract((floor(q) + ours) * 0.5) * 2 + 0.5); j < (f.view.w > 0.6 ? 6 : 2); j += 2) {
        float z = edge + (j + 1 - part) * 4 * CELL - 0.10, side = fract((floor(q) + j) * 0.5) < 0.25 ? -1.0 : 1.0;
        float x = v.x - bent * bends(z) - side * POST / z, up = v.y * z, foot = -EYE, mirror = step(up, foot);
        float smear = POST / (z * z) * speed(f) * CELL / 26, thin = 0.0030 / z, wide = thin + smear;
        if (abs(x) * z > 0.24 + wide * z * 3) continue;
        float high = mix(smoothstep(0.31, 0.27, up), smoothstep(-0.66, -0.40, up) * 0.42, mirror);
        if (high <= 0) continue;
        if (mirror > 0) { wide = wide * 2.0 + 0.006 / z; high *= 0.75 + 0.25 * sin(ripple * 260); }
        float body = smoothstep(wide * 1.35, wide * 0.35, abs(x)) * thin / wide * (1 + mirror * 1.2), shine = exp(-abs(x) * z * 26) * 0.10 + exp(-length(float2(x * z, up - foot)) * 13) * 0.16;
        float3 glass = hue(f, (floor(q) + j) * 0.1875 + key(f));
        c += (mix(glass, float3(1), 0.45) * body * 3.4 + glass * shine) * high * smoothstep(6.0, 4.5, j + 1 - part) * (0.55 + 0.6 * smoothstep(3.4, 1.8, z));
    }
    return c * mix(0.10, 1.05, smoothstep(0.2, 0.8, f.mood.x)) * geared(f) * (1 - f.mood.w);
}

/// The pool of light each post throws on the wet road. at is a place on the road.
inline float3 pools(float2 at, constant Frame &f) {
    float edge = POST / clamp(f.view.x * 0.5, 0.20, 0.40), q = road(f) / 4, first = fract((floor(q) + (at.x < 0 ? 0 : 1)) * 0.5) * 2;
    // The nearest post on our side of the road.
    float n = clamp(first + 2 * round(((at.y - edge + 0.10) / (4 * CELL) + fract(q) - 1 - first) * 0.5), -2.0, 5.0), z = edge + (n + 1 - fract(q)) * 4 * CELL - 0.10;
    float light = max(0.0, exp(-length(float2(abs(at.x) - POST, (at.y - z) * 0.8)) * 6.0) - 0.075) * 1.1;
    return hue(f, (floor(q) + n) * 0.1875 + key(f)) * light * mix(0.10, 1.0, smoothstep(0.2, 0.8, f.mood.x)) * geared(f) * (1 - f.mood.w);
}

/// Once every four bars a ring of the tunnel stands on the road, and we ride through it on the first beat. x how far away, y how bright.
inline float2 gate(constant Frame &f) {
    float t = fract(f.beat.y / 16 + 0.5) * 16, left = t > 8 ? 16 - t : -t;
    return float2(1 + left * gear(f) * CELL, smoothstep(8.0, 6.0, left) * smoothstep(-1.2, -0.2, left) * geared(f) * smoothstep(0.3, 0.5, f.mood.x) * (1 - f.mood.w) * (f.mood.z > 0 ? 0.0 : 1.0));
}
inline float3 ring(float2 v, float2 g, bool inFront, constant Frame &f) {
    if (g.y <= 0 || g.x < 0.35) return 0;
    float2 o = v - float2(curve(f).x * bends(g.x), (TUNNEL - EYE) / g.x); float r = length(o), d = abs(r - TUNNEL / g.x), thin = 0.0055 / g.x + 0.006 * max(0.0, 1 / g.x - 1);
    float3 glass = sunset(f, 0.32 + 0.34 * o.x / max(1e-4, r));
    // Only the back gets bloom, so its glow goes before the ring passes the dancer, and the front brings a wide one of its own.
    float before = smoothstep(1.0, 1.6, g.x);
    if (inFront) return (mix(glass, float3(1), 0.25) * exp(-sq(d / thin)) * (g.x < 1 ? 1.0 : 0.0) + glass * exp(-d * 9) * 0.2 * (1 - before)) * g.y;
    return (mix(glass, float3(1), 0.25) * exp(-sq(d / thin)) * mix(1.0, 2.6, before) + glass * exp(-d * g.x * 18) * 0.30 * before) * g.y;
}

// MARK: - Mist

/// Low mist between the grid and the eye, `up` over the floor, carried along by the road. x how thick, y how far away.
inline float2 mist(float2 v, float up, float size, constant Frame &f, texture2d<float> noise) {
    float z = min(24.0, (EYE - up) / max(0.004, -v.y)), x = (v.x - curve(f).x * bends(z)) * z + f.eye.x;
    float n = noise.sample(smooth_repeat, float2(x / CELL + up * 90, z / CELL + road(f)) * size, level(0)).r;
    return float2(mix(smoothstep(0.42, 0.88, n), 0.32, smoothstep(5.0, 12.0, z)), z);
}

// MARK: - Faces

/// How close the nearest face is, in sizes of a head. Nobody in the picture is far away.
inline float face(float2 p, constant Frame &f) {
    float2 q = (p - f.head.xy) / max(0.01, f.head.z * float2(0.95, 1.05));
    float near2 = f.dancer.w > 0.01 ? dot(q, q) : 81.0;
    int all = min(4, int(f.people.x + 0.5));
    for (int i = 1; i < all; i++) {
        if (f.heads[i].w < 0.05) continue;
        float2 qi = (p - f.heads[i].xy) / max(0.01, f.heads[i].z * float2(0.95, 1.05));
        near2 = min(near2, dot(qi, qi));
    }
    return sqrt(near2);
}

// MARK: - The dancer in the wet floor

inline float limb(float2 p, float2 a, float2 b, float r) { float2 d = b - a; return length(p - a - d * saturate(dot(p - a, d) / max(1e-5, dot(d, d)))) - r; }

/// How far a place is from a simple figure of the dancer.
inline float figure(float2 p, constant Frame &f) {
    float tall = f.dancer.z; float2 mid = f.dancer.xy, hip = mid - float2(0, 0.10 * tall), neck = mid + float2(0, 0.13 * tall);
    float d = min(limb(p, f.feet.xy, hip + float2(-0.03, 0) * tall, 0.042 * tall), limb(p, f.feet.zw, hip + float2(0.03, 0) * tall, 0.042 * tall));
    d = min(d, limb(p, hip, neck, 0.085 * tall));
    d = min(d, length(p - f.head.xy) - f.head.z);
    return min(d, min(limb(p, neck, f.hands[0].xy, 0.035 * tall), limb(p, neck, f.hands[1].xy, 0.035 * tall)));
}

// MARK: - Everything behind the dancer

float4 back(float2 p, constant Frame &f, texture2d<float> noise) {
    bool hi = f.view.w > 0.6;
    float px = max(f.view.y, abs(dfdy(p.y))), t = f.time.x;
    float2 v = ray(p, f), ahead = curve(f);
    float curl = lift(f), bend = curl / TUNNEL, along = road(f);

    // Where the ray meets the floor. One formula for the flat floor and the tunnel. The curve pushes the distance aside, so look again.
    float2 u = v; float z = 1;
    int times = v.y > 0 && curl <= 0.10 ? 0 : bend > 0 ? (hi ? 4 : 2) : 1;
    for (int i = 0; i <= times; i++) {
        if (i == 1 && times == 1) break;
        float A = bend * dot(u, u), B = u.y * (1 - EYE * bend), C = EYE * (2 - EYE * bend), hit = min(200.0, C / max(1e-4, sqrt(max(0.0, B * B + A * C)) - B));
        z = i == 0 ? hit : mix(z, hit, 0.8);
        if (i < times) u = v - ahead * bends(z);
    }
    float2 P = u * z, n = float2(-bend * P.x, 1 - bend * (EYE + P.y));
    float rho = max(1e-4, length(u)), facing = max(1e-3, abs(dot(u / rho, n)));
    float around = bend < 1e-3 ? P.x : atan2(-n.x, n.y) / bend;
    float3 c = 0;

    if (v.y > -0.001) {
        c = far(v, px, f);
        float open = smoothstep(ROUND * 1.02, ROUND * 1.5, length(v + f.eye.xy / 40 - at_sun(f))) * smoothstep(0.06, 0.34, v.y);
        if (open > 0) {
            float2 a = stars(v + 3, 16, hi ? 0.30 : 0.42, px * 1.1, t);
            if (hi) {
                float2 b = stars(v * 1.3 + 9, 60, 0.60, px, t);
                float gas = cloud((v + f.eye.xy / 30) * float2(0.55, 1.0) + float2(0.31 + f.time.w, 0.1 + t / 512), noise, 3);
                // Gas that's azure on one side, violet above and rose on the other, lit from below.
                c += hue(f, 0.30 + 0.34 * smoothstep(-0.30, 0.30, v.x + 0.5 * (gas - 0.5)) - 0.12 * smoothstep(0.2, 0.55, v.y)) * pow(smoothstep(0.32, 0.92, gas), 1.7) * 0.46 * open;
                // A comet every other bar.
                float two = f.beat.y / 8, which = floor(two), life = (two - which) * 5; float3 h = hash23(float2(which, 5));
                if (life < 1) {
                    float2 way = normalize(float2(h.x > 0.5 ? 1 : -1, -0.28 - 0.3 * h.y)), o = v - float2((h.z - 0.5) * 0.2, 0.50) - way * (life - 0.45) * 0.5; float behind = -dot(o, way), off = abs(dot(o, float2(-way.y, way.x)));
                    c += mix(f.colours[3].rgb, float3(1), 0.5) * smoothstep(-0.002, 0.004, behind) * exp(-behind * 16) * exp(-sq(off / (px * 1.1))) * sin(life * 3.1416) * 1.6 * open;
                }
                c += (a.x * 2.2 * mix(starlight(a.y), hue(f, a.y * 3), 0.5) + b.x * 1.6 * starlight(b.y)) * open * (0.8 + 0.5 * f.sound.z + 0.5 * night(f));
            } else {
                // Lean sky gas and hero stars at quality 0.4.
                c += hue(f, 0.30 + 0.28 * smoothstep(-0.30, 0.30, v.x) - 0.12 * smoothstep(0.2, 0.55, v.y)) * 0.12 * open;
                c += a.x * 2.6 * mix(starlight(a.y), hue(f, a.y * 3), 0.5) * open * (0.8 + 0.5 * f.sound.z + 0.5 * night(f));
            }
        }
    }
    float3 pool = 0;
    float on = v.y < 0 ? 1 : smoothstep(0.10, 0.70, curl), wave = 0, bright = mix(0.035, 0.95, smoothstep(0.22, 0.80, f.mood.x)) * (1 - 0.85 * f.mood.w) * (1 + 0.5 * f.mood.z), wobble = 0;
    if (on > 0) {
        // How much of a square one pixel covers, more where the road bends away. Close to the lens it's out of focus.
        float k = max(0.0, z - 0.7), more = 1 + length(ahead) * 0.22 * k * exp(-0.11 * k * k) * min(z, 12.0) / (rho * facing), w = px * more / CELL, gu = z / facing * w, gv = z / (rho * facing) * w;
        float blur = 1 + 0.010 * max(0.0, 1 / z - 0.95) / px, U = (around + f.eye.x) / CELL, V = z / CELL + along;
        float3 wet = f.colours[0].rgb * 0.3;
        float mirror = 0.18;
        if (v.y < 0) {
            float2 r = u - 2 * dot(u, n) * n + (v - u);
            // Shallow water on asphalt. Waves too small to see turn into blur.
            float finest = max(gu, gv), see = smoothstep(0.9, 0.15, finest), close = hi ? smoothstep(0.12, 0.03, finest) : 0, S = z / CELL + f.time.z * 2;
            float a1 = S * 2.7489 + U * 0.9;
            float puddle = hi ? noise.sample(smooth_repeat, float2(U, S) * 0.125, level(0)).r : 0.5;
            float2 ripple = float2(0.0030, 0.008) * cos(a1) * see;
            if (hi && see > 0.001) {
                float a2 = S * 4.9087 - U * 1.7 + 1.0, a3 = S * 10.2102 + U * 3.1;
                float c2 = cos(a2), c3 = cos(a3);
                ripple = (float2(0.0028, 0.008) * cos(a1) + float2(-0.0024, 0.006) * c2 + float2(0.0016, 0.005) * c3) * see * (0.35 + 1.3 * puddle);
                if (close > 0.001) {
                    float a4 = S * 25.9181 + U * 5.3 + 3 * c2, a5 = S * 43.9823 - U * 9.7 + 2 * c3;
                    ripple += (float2(0.0035, 0.011) * cos(a4) + float2(-0.0022, 0.009) * cos(a5)) * close * (0.3 + 1.2 * puddle);
                }
            }
            ripple *= 1 - 0.85 * saturate(curl); wobble = ripple.x * 1.6;
            float rough = px * 2 + 0.010 * (1 - see) + 0.012 * smoothstep(0.35, 0.75, puddle) + 0.006 * close;
            float2 look = r + ripple;
            float rocks = 1 - smoothstep(0.0, 0.45, curl);
            wet = look.y > 0 ? far(look, rough, f, hi ? rocks : 0.0) : f.colours[0].rgb * 0.3;
            // Asphalt under the water drinks some of the green, so gold turns to rose down here.
            wet *= mix(mix(float3(0.95, 0.62, 0.90), float3(0.85, 0.20, 1.05), saturate(curl)), float3(1), smoothstep(0.35, 0.0, r.y));
            mirror = 0.18 + 0.80 * pow(1 - saturate(facing * rho / length(float3(u, 1))), 4.0);
            // The dancer and Juju stand in it.
            if (hi) {
                float under = f.veil.w + 0.01 - p.y;
                if (f.dancer.w > 0 && curl < 0.9 && under > -0.02 && abs(p.x - f.dancer.x) < 0.4) {
                    float d = figure(float2(p.x + ripple.x * 0.9, f.veil.w + 0.01 + under + ripple.y), f), soft = 0.004 + 0.05 * max(0.0, under), here = smoothstep(-0.012, 0.012, under) * f.dancer.w * (1 - curl);
                    wet = mix(wet, f.colours[0].rgb * 0.35, smoothstep(soft, -soft, d) * here * 0.85);
                    wet += mix(f.colours[3].rgb, f.colours[2].rgb, smoothstep(-0.05, 0.05, p.x - f.dancer.x)) * exp(-abs(d - 0.010) / (0.004 + 0.030 * max(0.0, under))) * here * 0.7 * exp(-max(0.0, under) * 5);
                }
                float2 o = float2(p.x + ripple.x - f.juju.x, p.y + ripple.y * 0.6 - f.juju.y + 1.10 * f.juju.z) / (f.juju.z * float2(0.62, 0.56));
                wet = mix(wet, f.colours[0].rgb * 0.35, smoothstep(1.12, 0.72, length(o)) * 0.75 * (1 - curl));
            }
            // Lamps throw pools of light on the water, small waves glitter in all hues.
            if (curl < 0.34) pool = pools(float2(P.x + f.eye.x + ripple.x * 6, z), f);
            wet += pool * 0.9 * (0.5 + puddle) * (1 - saturate(curl * 3)) / mirror;
            if (close > 0) {
                float2 q = float2(U, S) * 8, i = floor(q); float3 h = hash23(i + 3.1);
                if (h.z < 0.16) {
                    float2 o = (q - i - 0.5 - (h.xy - 0.5) * 0.5) / max(float2(0.05), float2(gu, gv) * 9.6); float shine = 0.5 + 0.5 * sin(t * (1.5 + 3 * h.x) + h.y * 40); shine *= shine; shine *= shine;
                    wet += hue(f, h.y * 7) * exp(-dot(o, o)) * shine * close * (1 - curl) * (0.8 + 2.4 * f.sound.z) / mirror * 0.9;
                }
            }
        }
        float fog = exp(-max(0.0, z - 1) * mix(0.17, 0.50, curl));
        // Close lines are wide and soft, far ones fine. Cross lines also smear with their speed, as on film.
        float thick = 0.0050 + 0.0105 * min(1 / (z * z), 3.2), fast = speed(f) / 95, gm = sqrt(sq(gv * blur) + fast * fast);
        float cross = geared(f) * (1 - 0.45 * smoothstep(0.0, 0.5, f.mood.z));
        float2 lines = float2(line(U, gu * blur, thick), line(V, gm, thick) * cross), soft = float2(halo(U, gu, 15), mix(halo(V, gv, 15), 0.13, smoothstep(0.0, 0.07, fast)) * cross);
        // Every second line fades softly so neither the floor nor the tunnel ever looks like an even net.
        float2 second = float2(mix(1.0, 0.24, step(0.25, fract(round(U) * 0.5))), mix(1.0, 0.28, step(0.25, fract(round(V) * 0.5)))); lines *= second; soft *= second;
        lines.y *= 1 - lines.x; soft.y *= 1 - soft.x;
        // A quiet song lights one line a beat, and it rolls towards us as it fades.
        float quiet = smoothstep(0.30, 0.25, f.mood.x) * (1 - f.mood.w), nth = round(V), age = (11 - (nth - along)) * 0.5, lit = 0;
        if (quiet > 0 && age > 0 && fract(nth * 0.5) > 0.25) lit = smoothstep(0.0, 0.12, age) * exp(-age * 1.5) * quiet * (line(V, gv * blur, thick * 1.7) * 2.8 + halo(V, gv, 7) * 0.60);
        wave = exp(-sq((log2(z) - mix(2.6, -1.4, f.beat.x)) * 1.6)) * f.sound.w * (1 - 0.9 * quiet);
        // Cyan close to us, then blue, violet, magenta, and orange far away. On every bar a wave of colour runs along the lines towards us.
        // In the tunnel each ring has the next hue, so one flies through a whole sunset.
        float deep = saturate(log2(max(z, 0.5) / 0.75) / 3.4), run = exp(-sq((log2(z) - mix(3.4, -1.6, f.beat.z)) * 1.15)), own = round(V), rings = abs(fract(V / 16 + key(f)) * 2 - 1), tube_ = smoothstep(0.05, 0.6, curl), fourth = step(fract(own * 0.25), 0.1) * tube_;
        float3 neon = mix(sunset(f, deep * 0.86 + 0.30 * run), sunset(f, rings), tube_), other = mix(neon, hue(f, 0.86 + own / 64), fourth);
        float calm = tube_ > 0.01 ? 1 - 0.85 * tube_ * smoothstep(2.8, 1.2, face(p, f)) : 1.0;
        float glowing = bright + (0.9 * wave + 0.55 * run * f.sound.w * (1 - 0.8 * quiet)) * (1 - 0.8 * f.mood.w);
        float3 ground = wet * mirror * mix(0.82, 0.16, saturate(curl)) + ((neon * soft.x + other * soft.y) * 0.17 + (mix(neon, float3(1), mix(0.30, 0.10 + 0.25 * smoothstep(1.2, 4.0, z), tube_)) * lines.x + mix(other, float3(1), 0.12) * lines.y * (1 + 0.8 * fourth)) * (1.8 + 1.6 * tube_ * smoothstep(1.0, 3.0, z)) * calm * glowing + mix(hue(f, nth * 0.0625 + key(f)), float3(1), 0.25) * lit) * fog;
        if (v.y < 0) c = ground; else c = mix(c, ground, on * 0.62 * fog) + ground * on * fog * 0.38;
    }
    float flat = 1 - smoothstep(0.0, 0.4, curl);
    // The drop sends a wave through all the hues over the sky.
    if (f.mood.z > 0.3 && v.y > 0) { float r = length(v - at_sun(f)), front_ = 0.30 + since(f) * 0.22; c += hue(f, r * 1.5 - since(f) * 0.2) * exp(-sq((r - front_) / 0.055)) * 0.9 * exp(-since(f) * 0.5); }
    // Light in the air where the floor meets the sky.
    c += (blend(f.colours[2].rgb, f.colours[4].rgb, 0.35) * 0.36 * exp(-abs(v.y) * 130) + f.colours[2].rgb * 0.06 * exp(-abs(v.y) * 22)) * (0.6 + 0.5 * f.sound.x) * (1 - 0.6 * f.mood.w) * (1 - 0.35 * night(f));
    if (flat > 0) {
        if (v.y < 0.24) c += posts(v, v.y < 0 ? wobble : 0, f) * flat;
        if (gate(f).x >= 1) c += ring(v, gate(f), false, f);
        // Two sheets of mist over the road, with the light of the grid in them.
        if (v.y < 0 && hi) {
            float3 sunMist = f.colours[2].rgb * 0.30 * exp(-abs(v.x - at_sun(f).x) * 9) * power(f);
            float3 roadMist = sunset(f, saturate(log2(max(z, 0.5) / 0.75) / 3.0) * 0.8) * (0.13 + 0.34 * bright + 0.55 * wave) + pool * 0.8;
            for (int i = 0; i < 2; i++) {
                float2 m = mist(v, 0.030 + 0.045 * i, i == 0 ? 0.125 : 0.0625, f, noise);
                float a = m.x * (1 - exp(-m.y * 0.9)) * 0.30 * smoothstep(0.30, 0.75, m.y) * flat;
                c = c * (1 - a) + (roadMist + sunMist * smoothstep(0.4, 2.0, m.y)) * a;
            }
        }
    }
    // Calm darker night-sky pocket behind every face so the sun, horizon and equaliser never blow out or haze faces.
    c *= mix(float3(1), float3(0.42, 0.34, 0.54), exp(-sq(face(p, f)) * 0.16));
    // Film.
    c = clamp(c, 0.0, 8.0) * (1 + (hash21(floor(p / px) + fract(t * 7.31) * 97) - 0.5) * 0.09);
    return float4(c, 1);
}

// MARK: - What hugs the body

/// Distance squared from p to segment a->b, updating bestD2 / bestZW / bestHand if closer and moving.
inline void seg_check(float2 p, float4 a, float4 b, int hand, thread float &bestD2, thread float2 &bestZW, thread int &bestHand) {
    if (a.z < 0 || b.z < 0) return;
    float2 v = b.xy - a.xy, o = p - a.xy;
    float t = saturate(dot(o, v) / max(1e-9, dot(v, v)));
    o -= v * t;
    float far = dot(o, o);
    if (far < bestD2) {
        float2 zw = mix(a.zw, b.zw, t);
        if (zw.y > 0.22) { bestD2 = far; bestZW = zw; bestHand = hand; }
    }
}

float4 aura(float d, float2 edge, float2 p, constant Frame &f, texture2d<float> noise) {
    if (d < -0.02) return 0;  // under the body nobody sees it
    bool hi = f.view.w > 0.6;
    float3 c = 0; float shade = 0;
    // Hands draw living neon plasma ribbons: find the nearest moving hand trail across all dancers (4-compare f.reach early-out),
    // then shade the torn neon plasma and synth sparks once.
    int count = hands(f);
    float limit = hi ? 0.044 : 0.032;
    float bestD2 = limit * limit;
    float2 bestZW = 0;
    int bestHand = -1;
    for (int i = 0; i < count; i++) {
        float4 box = f.reach[i];
        if (any(box != 0) && (box.z < box.x || any(p < box.xy - limit) || any(p > box.zw + limit))) continue;
        constant float4 *at = f.trail + i * 16;
        float4 a = at[0], b = at[1], c2 = at[2];
        seg_check(p, a, b, i, bestD2, bestZW, bestHand);
        seg_check(p, b, c2, i, bestD2, bestZW, bestHand);
        if (hi) {
            float4 c4 = at[4], c6 = at[6], c9 = at[9];
            seg_check(p, c2, c4, i, bestD2, bestZW, bestHand);
            seg_check(p, c4, c6, i, bestD2, bestZW, bestHand);
            seg_check(p, c6, c9, i, bestD2, bestZW, bestHand);
        } else {
            float4 c5 = at[5], c8 = at[8];
            seg_check(p, c2, c5, i, bestD2, bestZW, bestHand);
            seg_check(p, c5, c8, i, bestD2, bestZW, bestHand);
        }
    }
    if (bestHand >= 0) {
        float wx = sqrt(bestD2);
        float age = saturate(bestZW.x * 0.92), fast = smoothstep(0.22, 1.15, bestZW.y), left = 1 - age;
        if (fast * left > 0.002) {
            float2 q = p + float2(0.012 * sin(bestZW.x * 5.2 + p.y * 28.0), -0.026 * bestZW.x) * age;
            float4 n4 = noise.sample(smooth_repeat, q * 5.2 + float2(bestHand * 0.37, f.time.w), level(0));
            float grain = n4.r * 0.48 + n4.g * 0.30 + n4.a * 0.22;
            float torn = smoothstep(age * 1.12 - 0.20, age * 1.12 + 0.16, grain + 0.06);
            float ageCurve = age * (1.35 - 0.35 * age);
            float width = (0.0020 + 0.0135 * ageCurve) * (0.65 + 0.55 * fast) * (0.45 + 1.10 * n4.r);
            float x = wx / max(width, f.view.y * 1.1);
            float body = exp(-x * x) * torn * (0.50 + 1.50 * exp(-age * 2.4));
            float hot = exp(-sq(wx / 0.0018)) * exp(-age * 5.5) * 2.5;
            float haze = exp(-wx * mix(135.0, 55.0, age)) * 0.20 * left * (0.4 + 0.6 * torn);
            float3 glass = hue(f, ((bestHand & 1) == 0 ? 0.72 - 0.58 * age : 0.94 + 0.56 * age) + 0.13 * (bestHand / 2));
            float env = fast * smoothstep(0.0, 0.35, left) * smoothstep(limit, limit * 0.55, wx);
            c += (mix(glass, float3(1.0, 0.96, 0.88), 0.75) * hot + glass * (body + haze)) * env;
            if (hi && wx < 0.032) {
                float2 g = glint(q, 85, 0.38, f.time.x * 0.7 + age * 2.6, f);
                c += g.x * hue(f, g.y * 3 + key(f)) * exp(-sq(wx / (0.007 + 0.025 * age))) * smoothstep(0.03, 0.22, age) * left * fast * 3.8;
            }
        }
    }
    float reach = hi ? 0.095 : 0.065;
    if (d < reach) {
        float2 star = at_sun(f) + float2(0, f.veil.z);
        float out = max(0.0, d);
        float2 outDir = (p - edge) * (d < 0 ? -1.0 : 1.0);
        float2 nEdge = outDir / max(3e-4, abs(d));
        float2 toSun = star - edge;
        float distSun = length(toSun);
        // Single rim line directly on the body edge: bright where the sun hits, fading to zero on the shadow side.
        float toward = smoothstep(-0.08, 0.85, dot(nEdge, toSun / max(0.04, distSun)));
        float backRim = smoothstep(ROUND * 1.25, ROUND * 0.45, distSun) * smoothstep(-0.40, 0.55, nEdge.y + 0.25 * (star.y - edge.y));
        float sunny = max(toward, backRim * 0.85);
        float near = smoothstep(0.40, 0.10, distSun) * smoothstep(0.0, 0.8, power(f));
        float2 on = (edge - f.dancer.xy) / max(0.2, f.dancer.z);
        float flow = f.beat.y * 0.7854, runs = on.y * 5 + on.x * 3;
        float lives = hi ? (0.45 + 0.9 * noise.sample(smooth_repeat, on * 0.7 + f.time.x * 0.02, level(0)).r) : (0.75 + 0.25 * sin(runs * 1.3 + flow * 0.3));
        float burns = sunny * sunny * (0.28 + 0.72 * near) * lives * (1 + 0.45 * pulse(f, 4) * f.sound.x) * (1 - 0.5 * f.mood.w);
        // One crisp rim directly on the body edge (d ~ 0.0006), zero offset, gone on the shadow side.
        if (burns > 0.004) {
            float3 rimC = hue(f, 0.57 + 0.10 * sin(runs - flow));
            c += (mix(rimC, float3(1), 0.38) * exp(-sq((d - 0.0006) / 0.0017)) * 2.0 + rimC * exp(-out * 90) * 0.55) * burns;
        }
        // Everything else is soft atmospheric neon haze in the air — no drawn outline.
        float side = smoothstep(-0.35, 0.35, nEdge.x + 0.15 * sin(runs * 0.7 + flow)), wide = 1 + 0.32 * pulse(f, 4) * f.sound.x;
        float airFade = smoothstep(reach, reach * 0.35, out);
        c += hue(f, mix(0.04, 0.46, side) + 0.10 * sin(runs * 0.8 + flow)) * (exp(-out * 24 / wide) * 0.24 + exp(-out * 13 / wide) * 0.08) * (0.45 + 0.55 * lives) * mix(0.5, 1.0, awake(f)) * airFade;
        // Away from the sun, a very soft iridescent breath on the air.
        if (hi) c += film(0.5 + 0.5 * sin(runs * 1.7 + flow * 0.5), 0.35 + 0.25 * sin(runs + flow * 0.25)) * exp(-out * 45) * (1 - sunny) * 0.14 * airFade;
        // Switched on from the floor up, with a flicker.
        float rises = f.veil.x * 1.9 - 0.10 - (p.y - f.feet.y); c *= smoothstep(0.0, 0.08, rises) * (f.veil.x < 0.75 ? 0.45 + 0.55 * step(0.4, hash11(floor(f.time.x * 15))) : 1.0);
        shade = 0.48 * exp(-out * 26) * (0.30 + 0.70 * near) * smoothstep(-0.002, 0.004, d);
    }
    // Calm pocket round every face so no glow spills over or hazes any face.
    if (c.r + c.g + c.b > 0) c *= mix(0.10, 1.0, smoothstep(1.35, 3.4, face(p, f)));
    return float4(c, shade) * f.dancer.w;
}

// MARK: - What flies past the lens

float4 front(float2 p, constant Frame &f, texture2d<float> noise) {
    bool hi = f.view.w > 0.6;
    float2 v = ray(p, f); float3 c = 0; float half_ = f.view.x * 0.5, flat = 1 - smoothstep(0.0, 0.4, lift(f)), rho = length(v);
    float juju = smoothstep(1.02, 1.38, length((p - f.juju.xy) / max(0.01, f.juju.z * float2(0.68, 0.68))));
    // In front of a body only clean atmospheric light passes — no scanline bars on shirts, never anything over a face or Juju.
    float clear = smoothstep(1.35, 2.3, face(p, f));
    float4 passing = lamp(f); float part = fract(road(f) / 4), rides = geared(f) * (1 - f.mood.w) * (0.25 + 0.75 * f.mood.x);
    if (flat > 0) {
        // Shreds of mist that shoot under the lens.
        if (v.y < -0.12 && hi) {
            float2 m = mist(v, 0.105, 0.09375, f, noise); float k = m.x * smoothstep(-0.12, -0.36, v.y) * 0.30 * flat * mix(0.25, 1.0, juju);
            c += mix(hue(f, 0.10 + 0.25 * m.x), passing.rgb, 0.45 * exp(-part * 2)) * (0.12 + 0.32 * f.mood.x + 0.30 * pulse(f, 4) * f.sound.x) * k;
        }
        // A post goes by, much too close to be sharp: left, right, left, right.
        float away = half_ + 0.02 + part * 0.35 - p.x * passing.w, wide = 0.028 + part * 0.16;
        c += passing.rgb * exp(-sq(away / wide)) * smoothstep(0.0, 0.06, part) * exp(-part * 5) * exp(-sq((p.y + 0.06) / 0.30)) * 0.8 * rides * flat * mix(0.4, 1.0, juju);
        float2 g = gate(f);
        if (g.x < 1.6) c += ring(v, g, true, f) * juju;
    }
    // Dust in the neon light. It comes along with the grid and is far out of focus when it passes.
    for (int i = 0; i < (hi ? 4 : 2); i++) {
        float way = f.time.z * 0.25 + i * 0.618, life = fract(way);
        if (life < 0.35) continue;
        float3 h = hash23(float2(i, floor(way)));
        float z = mix(1.0, 0.22, life), r = (0.006 + 0.012 * life * life / z) * (0.7 + 0.8 * h.z);
        float2 o = float2((h.x < 0.5 ? -1 : 1) * (0.13 + 0.12 * fract(h.x * 2)), mix(-0.10, 0.26, h.y)) / z - f.eye.xy * float2(1, 0) / z;
        float d = length(v - o);
        if (d > r * 1.1) continue;
        c += hue(f, h.z * 3 + key(f)) * (smoothstep(r, r * 0.45, d) * 0.45 + smoothstep(r * 0.22, 0.0, abs(d - r * 0.80)) * 0.35) * smoothstep(0.35, 0.75, life) * smoothstep(1.0, 0.85, life) * 0.20 * (0.6 + 0.6 * f.sound.z) * juju;
    }
    // Streaks at the edges while we shoot through the tunnel.
    if (f.mood.z > 0.35 && rho > (hi ? 0.36 : 0.44)) {
        float turn_ = atan2(v.x, v.y) * 11.459, cell = floor(turn_), h = hash11(cell + 40), k = log2(rho) * 0.8 - f.time.z * 1.5 + h * 7, run = fract(k), other = hash21(float2(cell, floor(k)));
        float thin = abs(fract(turn_) - 0.5) * rho / 11.459, fat = 0.0009 + 0.0022 * smoothstep(0.4, 0.7, rho) * h;
        c += mix(sunset(f, abs(fract(cell * 0.11 + road(f) / 16) * 2 - 1)), float3(1), 0.35) * step(0.62, other) * smoothstep(0.0, 0.5, run) * smoothstep(1.0, 0.92, run) * exp(-sq(thin / fat)) * smoothstep(0.38, 0.60, rho) * smoothstep(0.35, 0.7, f.mood.z) * 0.8 * juju;
    }
    return float4(c * clear, 0);
}

} }
SPACE_WORLD(retrosun)
