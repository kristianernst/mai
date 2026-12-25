// name: Candy Galaxy
// for: K-pop, hyperpop, bubblegum pop, kids' songs
// colours: #120B3E #FF6BAE #6FE8D2 #FFD56E #FFF3E6
// ground: none
// echoes: 0
#include "Space.h"

// One idea: a gum bubble behind the dancer. It's blown up a little with every beat, shimmers like soap while the song holds
// its breath, and pops at the drop into bubbles and sprinkles. Then the next one starts, small. Around it a candy land at
// night that's lit from inside: a lollipop with a jelly ring and two small sweets, all of them lamps, waves of whipped cream
// with sweets glowing under them and fairy lights in the folds, and a milky way of sugar.
namespace space { namespace bubblegum {

constant float3 KEY = float3(-0.545, 0.640, 0.541), HALF = float3(-0.3104, 0.3645, 0.8779);   // one big soft lamp, up on the left. HALF lies between it and us
constant float TAU = 6.2831853, ROUND = 6.2831853 / 1024;                                     // ROUND: whole turns until the clock wraps, so no loop ever shows

// MARK: - Time

inline float sway(constant Frame &f, float rounds, float start) { return sin(f.time.x * rounds * ROUND + start); }
/// Seconds since the drop.
inline float since_drop(constant Frame &f) { return (1 - f.mood.z) * 8 / max(0.5, f.beat.w); }
/// A spring that every beat pushes, `late` seconds after it. Starts from rest, overshoots, settles. Remembers two beats.
inline float spring(constant Frame &f, float late, float hertz, float damp) {
    float beat = 1 / max(0.5, f.beat.w), age = f.beat.x * beat - late, index = floor(f.beat.y) + 1024, sum = 0;
    if (age < 0) { age += beat; index -= 1; } else if (age >= beat) { age -= beat; index += 1; }
    for (int i = 0; i < 2; i++) {
        float push = fmod(index, 4.0) < 0.5 ? 1.35 : fmod(index, 2.0) < 0.5 ? 1.0 : 0.78;
        sum += push * exp(-damp * age) * sin(TAU * hertz * age) * smoothstep(0.0, 0.09, age);
        age += beat; index -= 1;
    }
    return sum * (0.10 + 0.90 * f.mood.x) * smoothstep(0.02, 0.6, f.sound.w) * (1 - 0.85 * f.mood.w);
}
/// The same for the one big push of the drop.
inline float kick(constant Frame &f, float late, float hertz, float damp) {
    float age = since_drop(f) - late;
    return f.mood.z <= 0 || age < 0 ? 0 : exp(-damp * age) * sin(TAU * hertz * age);
}
/// Flat when above 0, tall when below. Held breath presses everything down like a spring.
inline float squash(constant Frame &f, float late, float much) {
    return clamp(much * (spring(f, late - 0.05, 2.5, 5.0) - 1.6 * kick(f, late, 2.1, 2.8) + 0.6 * f.mood.w), -0.34, 0.34);
}
/// 1 in a song that hardly moves, 0 in all others.
inline float quiet(constant Frame &f) { return 1 - smoothstep(0.23, 0.34, f.mood.x); }
/// How far the gum bubble is blown up, 0…1: a breath with every beat since the last drop, each a bit smaller than the one before.
inline float blown(constant Frame &f) {
    float beats = f.head.w > 0 ? f.head.w : f.mood.z > 0 ? (1 - f.mood.z) * 8 : 999, slow = f.head.w > 0 ? 18 : 3, t = fract(beats);
    return 1 - exp(-(floor(beats) + 1 - exp(-5 * t) * cos(8 * t)) / slow);
}
/// How many more than one dance, softly, 0…1.5, and the middle of the gum bubble behind them.
inline float crowd(constant Frame &f) { return f.people.x < 1.5 ? 0 : f.heads[1].w + 0.25 * f.heads[2].w * step(2.5, f.people.x) + 0.25 * f.heads[3].w * step(3.5, f.people.x); }
inline float2 middle(constant Frame &f) {
    float2 one = float2(f.eye.x * 1.3, 0.035); if (f.people.x < 1.5) return one;
    float all = 0, sum = 0; for (int i = 0; i < min(4, int(f.people.x + 0.5)); i++) { all += f.heads[i].w; sum += f.heads[i].x * f.heads[i].w; }
    return float2(mix(one.x, 0.75 * sum / max(1e-3, all), saturate(crowd(f))), 0.035);
}
/// Smooth two-beat light wave (<= 1.5 Hz even at 180 BPM) with gentle rise and >= 300 ms falloff.
inline float passing(constant Frame &f, float late) {
    float t = fract(f.beat.y * 0.5 - late * 0.5 + 16);
    return smoothstep(0.0, 0.24, t) * exp(-2.4 * max(0.0, t - 0.10)) * f.mood.x * (1 - 0.8 * f.mood.w);
}
/// Calm zone around every face so bright light behind or beside a head never spills haze over skin.
inline float head_clear(float2 p, constant Frame &f, float inner, float outer, float floor_val) {
    int n = clamp(int(f.people.x + 0.5), 1, 4);
    float keep = 1;
    for (int i = 0; i < n; i++) {
        float4 hd = f.heads[i];
        if (hd.w < 0.05) continue;
        float r = max(0.03, hd.z);
        keep *= mix(floor_val, 1.0, smoothstep(r * inner, r * outer, length(p - hd.xy)));
    }
    return keep;
}
/// Keeps its volume.
inline float2 squeezed(float s) { return float2(1 / sqrt(1 - s), 1 - s); }
/// Pops in with a little too much, as the room gives way.
inline float arrive(constant Frame &f, float late) { float k = saturate((f.veil.x - late) / 0.45) - 1; return max(0.0, 1 + 2.9 * k * k * k + 1.9 * k * k); }

// MARK: - Material

inline float3 lilac(constant Frame &f) { float3 d = f.colours[0].rgb; return mix(d / max(1e-3, max(d.r, max(d.g, d.b))), f.colours[4].rgb, 0.36); }
/// Six flavours: strawberry, peach, lemon, mint, sky, lilac.
inline float3 sweetie_lil(constant Frame &f, float3 lil, int i) {
    float3 pink = f.colours[1].rgb, mint = f.colours[2].rgb, lemon = f.colours[3].rgb;
    return i == 0 ? pink : i == 1 ? mix(pink, lemon, 0.45) : i == 2 ? lemon : i == 3 ? mint : i == 4 ? mix(mint, lil, 0.5) * float3(0.45, 0.90, 1.25) : lil * float3(0.95, 0.62, 1.10);
}
inline float3 sweetie(constant Frame &f, int i) { return sweetie_lil(f, lilac(f), i); }
/// The same as a circle. Neighbours melt into each other.
inline float3 candy_lil(constant Frame &f, float3 lil, float x) {
    x = fract(x) * 6; int i = min(5, int(x));
    return mix(sweetie_lil(f, lil, i), sweetie_lil(f, lil, (i + 1) % 6), smoothstep(0.0, 1.0, x - i));
}
inline float3 candy(constant Frame &f, float x) { return candy_lil(f, lilac(f), x); }
inline float3 flavour(constant Frame &f, float h) { return h > 0.88 ? f.colours[4].rgb : sweetie(f, min(5, int(h * 6.8))); }
inline float3 over(float3 c, float4 top) { return c * (1 - top.a) + top.rgb; }
/// Puts something behind everything that's already there.
inline void under(thread float4 &top, float4 next) { top += (1 - top.a) * next; }
inline float3 mirrored(float3 n) { return float3(2 * n.z * n.xy, 2 * n.z * n.z - 1); }
/// What something glossy mirrors when it turns away from us: lilac above, pink cream below, a thin strip on the right.
inline float3 studio(constant Frame &f, float3 r) {
    float3 lil = lilac(f);
    return mix(f.colours[1].rgb * 0.14, lil * 0.24, smoothstep(-0.7, 0.8, r.y)) + smoothstep(0.35, 0.95, dot(r, float3(0.88, 0.05, -0.47))) * 0.9 * lil;
}
/// The lamp in the mirror: a softbox with round corners, brighter at its top.
inline float lamp(float3 r, float size) {
    constexpr float3 S = float3(-0.5013, 0.6217, 0.6016), U = float3(0.7682, 0.0, 0.6402), V = float3(0.3980, 0.7831, -0.4776);
    float w = dot(r, S); if (w < 0.1) return 0;
    float2 q = float2(dot(r, U), dot(r, V)) / (w * size);
    return smoothstep(0.035, -0.035, length(max(abs(q) - float2(0.15, 0.07), 0.0)) - 0.13) * (0.85 + 1.0 * q.y);
}
/// A sweet: colour with light that seeps in, so the shadow starts late and turns warm. sun: what the lamp still gives here.
inline float3 sweet(constant Frame &f, float3 n, float3 skin, float3 inside, float3 sun, float open, float wet, float3 coat) {
    float k = dot(n, KEY);
    float3 seep = 0.02 + 0.34 * inside, day = saturate((k + seep) / (1 + seep));
    day *= day * (1.6 - 0.6 * day);
    float3 around = mix(f.colours[1].rgb * 0.20, lilac(f) * 0.13, smoothstep(-0.9, 0.7, n.y)) * open;
    float3 c = skin * (day * sun * 0.70 + around), r = mirrored(coat);
    c += inside * inside * pow(1 - n.z, 1.6) * saturate(0.30 - k) * 0.34 * open;
    return c + wet * (studio(f, r) * (0.04 + 0.70 * pow(1 - coat.z, 3.5)) + lamp(r, 1) * f.colours[4].rgb * (2.4 - 1.1 * quiet(f)) * sun);
}

// MARK: - Things that fly

/// One sprinkle: a little rod with round ends. Safe for arbitrarily small sizes.
inline float4 sprinkle(float2 q, float angle, float lean, float size, float3 colour, float blur) {
    if (size < blur * 0.20) return 0;
    float2 axis = float2(cos(angle), sin(angle)); float half_long = size * 4.6 * abs(cos(lean));
    float2 o = q - axis * clamp(dot(q, axis), -half_long, half_long);
    float dist = length(o), d = dist / size;
    if (d > 1 + blur / size) return 0;
    float2 u = dist > size ? o / max(1e-6, dist) : o / size;
    float3 n = float3(u, sqrt(max(0.0, 1 - dot(u, u))));
    float k = dot(n, KEY);
    float3 c = colour * (0.42 + 0.20 * colour + 0.70 * saturate(k * 0.72 + 0.28)) + pow(saturate(dot(n, HALF)), 70.0) * 1.4;
    return float4(c, 1) * smoothstep(1 + blur / size, 1 - blur / size, d) * smoothstep(blur * 0.20, blur * 0.70, size);
}
/// One soap bubble. Its skin flows, safe for tiny radii so spawning/popping bubbles never flash.
inline float4 soap(constant Frame &f, float2 q, float r, float px, float own) {
    if (r < px * 0.30) return 0;
    float dist = length(q), d = dist / r;
    if (d > 1 + px / r) return 0;
    float dc = min(d, 1.0), z = sqrt(max(0.0, 1 - dc * dc)), rim = (1 - z) * (1 - z);
    float2 u = dist > r ? q / max(1e-6, dist) : q / r;
    float flow = 0.42 - 0.16 * u.y + 0.12 * sin(u.x * 3.1 + u.y * 2.1 + f.time.x * 73 * ROUND + own * 20) + 0.16 * own;
    float3 skin = film(z, flow);
    float shine = smoothstep(0.972, 0.982, dot(float3(u, z), float3(-0.40, 0.52, 0.755))) * 2.0 + smoothstep(0.93, 0.99, dot(float3(u, z), float3(0.48, -0.56, 0.675))) * 0.32;
    float fade = smoothstep(1 + px / r, 1 - px / r, d) * smoothstep(px * 0.30, px * 0.90, r);
    return float4(skin * skin * (rim * 2.0 + 0.05 + 0.18 * dc * dc) + shine * f.colours[4].rgb, rim * 0.45 + 0.04) * fade;
}

// MARK: - The lollipop and its jelly ring

float3 lollipop(float3 c, float2 q, constant Frame &f, float px) {
    if (dot(q, q) > 0.23) return c;
    float r = 0.130 * arrive(f, 0.05); if (r < 0.004) return c;
    bool hi = f.view.w > 0.55;
    float2 z = squeezed(squash(f, 0.11, 0.12));
    constexpr float3 A = float3(-0.3090, 0.8748, 0.3730), E = float3(0.9429, 0.3331, 0.0);
    constexpr float R = 1.62, a = 0.180;
    q /= r; px /= r;
    float wide2 = dot(q, q), beat = passing(f, 0.05), lamps = 1 - 0.35 * quiet(f);
    float dist_q = sqrt(wide2);
    c += (f.colours[1].rgb * exp(-max(0.0, dist_q - 1) * 3.2) * 0.12 + f.colours[2].rgb * exp(-abs(dist_q - R) * 2.6) * 0.032) * (0.82 + 0.35 * beat) * lamps * smoothstep(3.6, 1.8, dist_q);
    if (wide2 > (R + a + 0.25) * (R + a + 0.25)) return c;
    float2 u = q / z; float d = length(u), h = sqrt(max(0.0, 1 - d * d)), ball = smoothstep(1 + px, 1 - px, d);

    // The ring first: how light gets through (letin), what it adds (jelly), and whether it's in front.
    float3 letin = 1, jelly = 0; float cover = 0; bool before = false;
    float meet = -dot(q, A.xy) / A.z;
    if (abs(length(float3(q, meet)) - R) * A.z < a + 0.16) {
        float flop = 0.19 * (spring(f, 0.08, 2.0, 3.2) + 1.3 * kick(f, 0.06, 1.8, 2.0)) + 0.02 * sway(f, 37, 0);
        float deep = meet + (1.25 * a + abs(flop)) / A.z, gap = 1, least = 9; float3 x = 0, n = 0;
        int steps = hi ? 6 : 4;
        for (int i = 0; i < steps; i++) {
            x = float3(q, deep); float up = dot(x, A); float3 out = x - A * up; float l = length(out), e = dot(out, E) / l;
            up -= flop * (2 * e * e - 1);
            gap = length(float2(l - R, up)) - a; least = min(least, abs(gap));
            n = (out / l * (l - R) + A * up) / (gap + a);
            if (abs(gap) < 0.004) break;
            deep -= gap / clamp(n.z, 0.45, 1.0);
        }
        cover = smoothstep(px * 1.5, 0.0, least); before = deep > (d < 1 ? h : 0);
        if (cover > 0 && (before || ball < 1)) {
            n = normalize(float3(n.xy, max(n.z, 0.02)));
            float3 way = normalize(cross(A, x)), mint = f.colours[2].rgb, cream = f.colours[4].rgb, m = mirrored(n);
            float thick = 2 * n.z / max(0.25, 1 - way.z * way.z), on = dot(x, KEY), k = dot(n, KEY);
            float shade = on < 0 ? smoothstep(0.72, 1.18, length(x - KEY * on)) : 1, gather = pow(saturate(0.60 - 0.55 * k), 1.7);
            letin = exp(-(1.03 - mint) * thick * 1.1) * 0.6;
            jelly = mint * (0.15 + 1.15 * gather) * (0.30 + 0.70 * shade) + cream * pow(gather, 3.0) * 0.42 * shade;
            if (hi) {
                float round = atan2(dot(cross(A, E), x), dot(E, x)) / TAU, runs = fract(round - f.beat.y * 0.5 + 16);
                float3 hue = candy(f, 0.50 + 0.16 * sin(round * TAU + 1)); jelly = mix(jelly, jelly * hue / max(0.05, max(hue.r, max(hue.g, hue.b))) * 1.25, 0.6);
                jelly += mix(hue, cream, 0.30) * (0.14 + (0.18 + 0.65 * f.mood.x) * exp(-4.0 * (1 - runs)) * smoothstep(1.0, 0.82, runs) * (1 - f.mood.w)) * n.z * lamps;
            }
            jelly *= 1 - 0.75 * exp(-thick * 1.6);
            jelly += studio(f, m) * (0.05 + 0.6 * pow(1 - n.z, 3.0)) + (hi ? cream * shade * (lamp(m, 1.3) * 1.85 + smoothstep(0.972, 0.992, dot(n, float3(-0.10, 0.745, 0.660))) * 0.45) : cream * shade * 0.35 * pow(saturate(dot(n, HALF)), 32.0));
        } else cover = 0;
    }
    if (!before) c = mix(c, c * letin + jelly, cover);
    if (ball > 0) {
        float3 n = normalize(float3(u / z, h)), x = float3(q, h), o = float3(u, h);
        constexpr float3 P = float3(0.4243, 0.3000, 0.8544), P1 = float3(0.8958, -0.1421, -0.3950), P2 = float3(0.0029, 0.9433, -0.3327);
        float high = dot(o, P), flat = sqrt(max(1e-4, 1 - high * high)), spin = f.time.x * 131.0 / 1024 + 0.08 * spring(f, 0.05, 1.6, 3.0) + (f.mood.z > 0 ? 3 * (1 - exp(-since_drop(f) * 2.0)) : 0);
        float turns = atan2(dot(o, P2), dot(o, P1)) / TAU * 6 + acos(clamp(high, -1.0, 1.0)) * 1.15 - spin, at = fract(turns), w = min(0.35, px * 6 / (TAU * flat * max(0.15, h)) + 0.012);
        float wide = smoothstep(0.0, w, at) * smoothstep(0.50 + w, 0.50, at), thin = smoothstep(0.60, 0.60 + w, at) * smoothstep(0.68 + w, 0.68, at);
        float bump = smoothstep(0.07, 0.0, abs(at - 0.03)) - smoothstep(0.07, 0.0, abs(at - 0.49));
        float3 coat = n; n = normalize(n - normalize(cross(P, o)) * bump * 0.15 * smoothstep(0.10, 0.45, flat));
        float3 pink = f.colours[1].rgb, cream = f.colours[4].rgb, skin = mix(mix(cream * 0.95, pink * 0.95, wide), candy(f, (floor(turns) + 0.5) / 6 + 0.42) * 0.95, thin);
        float along = -dot(x, A) / dot(KEY, A), dark = along > 0 ? smoothstep(a * 1.35, a * 0.45, abs(length(x + KEY * along) - R)) : 0;
        c = mix(c, sweet(f, n, skin, mix(pink, cream, 0.20), mix(float3(1), f.colours[2].rgb * 0.62, dark * 0.85), 1, 1, coat) + skin * skin * (0.10 + 0.28 * n.z * n.z) * (0.85 + 0.35 * beat) * lamps, ball);
    }
    if (before) c = mix(c, c * letin + jelly, cover);
    return c;
}

// MARK: - Small sweets

/// Clear blueberry jelly with air in it: dark under the shine, bright where the light gathers on the other side.
float3 berry(float3 c, float2 q, constant Frame &f, float px) {
    if (dot(q, q) > 0.045) return c;
    float r = 0.050 * arrive(f, 0.25) * (1 - quiet(f)); if (r < 0.004) return c;
    float2 z = squeezed(squash(f, 0.09, 0.18)); q /= r * z; px /= r;
    float d = length(q), beat = passing(f, 0.16); float3 lil = lilac(f);
    float3 jelly = mix(sweetie_lil(f, lil, 4), sweetie_lil(f, lil, 5), 0.5 + 0.4 * sin(q.y * 2.2 + q.x + f.time.x * 43 * ROUND));
    c += jelly * exp(-max(0.0, d - 1) * 2.1) * (0.11 + 0.08 * beat) * smoothstep(3.4, 1.4, d); if (d > 1 + px) return c;
    float h = sqrt(max(0.0, 1 - d * d)); float3 n = normalize(float3(q / z, h)), m = mirrored(n);
    float gather = pow(saturate(0.5 - 0.55 * dot(n, KEY)), 1.6);
    float3 body = jelly * (0.24 + 1.05 * gather + (0.40 + 0.38 * beat) * h * h) + f.colours[4].rgb * (pow(gather, 5.0) * 0.55 + pow(h, 6.0) * 0.20 * (0.7 + 0.4 * beat));
    if (f.view.w > 0.55) {
        float2 g = q * 2.3 + float2(0.3, -f.time.x * 47 / 1024), cell = floor(g); float3 e = hash23(float2(cell.x, fmod(cell.y + 64, 64)) + 5);
        float2 o = fract(g) - 0.5 - (e.xy - 0.5) * 0.55; float b = length(o), w = 0.05 + 0.13 * e.z * e.z;
        body += jelly * smoothstep(w, w * 0.6, b) * step(0.35, e.z) * (0.10 + 0.8 * saturate(-o.y / w)) * h + smoothstep(w * 0.32, w * 0.15, length(o - float2(-0.3, 0.35) * w)) * step(0.35, e.z) * h * 0.5;
    }
    float3 ball = c * exp(-(1.05 - jelly) * h * 2.2) * 0.4 + body + studio(f, m) * (0.06 + 0.7 * pow(1 - n.z, 3.5)) + smoothstep(0.965, 0.978, dot(n, normalize(float3(-0.36, 0.44, 0.82)))) * 1.8 * f.colours[4].rgb;
    return mix(c, ball, smoothstep(1 + px, 1 - px, d));
}

/// A lemon drop rolled in sugar. The grains are the cells of the noise, wrapped around it.
float3 sugared(float3 c, float2 q, constant Frame &f, texture2d<float> noise, float px) {
    if (dot(q, q) > 0.034) return c;
    float r = 0.037 * arrive(f, 0.38) * (1 - quiet(f)); if (r < 0.004) return c;
    float2 z = squeezed(squash(f, 0.14, 0.18)); q /= r * z; px /= r;
    float d = length(q), beat = passing(f, 0.28); if (quiet(f) > 0.9) return c;
    c += sweetie(f, 1) * exp(-max(0.0, d - 1) * 1.5) * (0.12 + 0.09 * beat) * smoothstep(4.0, 1.4, d); if (d > 1.12) return c;
    float h = sqrt(max(0.0, 1 - d * d)); float2 g = q * (0.66 + 0.30 * d * d) + float2(f.time.x * 11 / 1024, 0.13);
    float here = noise.sample(smooth_repeat, g, level(0)).b;
    float2 bend = 0;
    if (f.view.w > 0.55) {
        constexpr float e = 0.010;
        float right = noise.sample(smooth_repeat, g + float2(e, 0), level(0)).b, above = noise.sample(smooth_repeat, g + float2(0, e), level(0)).b;
        bend = float2(right - here, above - here) * 1.7;
    }
    float grain = smoothstep(0.75, 0.10, here), id = hash21(floor(g * 48));
    float3 n = normalize(float3(q + bend, h + 0.10)), lemon = f.colours[3].rgb, cream = f.colours[4].rgb;
    float k = dot(float3(q, h), KEY);
    float3 ball = sweet(f, n, mix(lemon, cream, 0.25 + 0.45 * grain), lemon, 1, 1, 0, n) + lemon * float3(1, 0.55, 0.35) * pow(saturate(0.45 - 0.55 * k), 1.5) * 0.72;
    ball += mix(lemon, sweetie(f, 1), d) * h * (0.34 + 0.38 * beat) + cream * pow(saturate(dot(n, HALF)), 30.0) * 0.48;
    ball += pow(0.5 + 0.5 * sin(f.time.x * (53 + 47 * floor(id * 4)) * ROUND + id * 40), 18.0) * grain * step(0.72, id) * 2.1 * saturate(k + 0.35);
    return mix(c, ball, smoothstep(1 + px, 1 - px, d - 0.04 * grain));
}

// MARK: - The cream

/// Whipped cream, seen from above: round where it rises, folded where two waves meet. x its height, y how open it lies, 0 deep in a fold.
inline float2 cream(float2 w, float fine, float calm) {
    w *= 1.75; float2 bend = sin(w.yx * float2(0.71, 0.53) + float2(0.4, 1.9)), q = w + 0.55 * bend;
    float4 s = sin(float4(q.y * 1.05 + 0.55 * bend.y, q.x * 0.92 - 0.8 * bend.x, dot(q, float2(1.9, 1.35)) + 0.7, dot(q, float2(-1.45, 2.2)) + 2.0));
    float4 round = sqrt(s * s + float4(0.012, 0.03, 0.02, 0.03));
    float puff = round.z * round.w, high = 0.25 * round.x * (0.5 + 0.5 * round.y) + 0.21 * puff, open = min(round.x, 0.25 + puff);
    if (fine > 0.01) {
        float2 g = q * 2.9 + 0.7 * s.zw, t = sin(float2(dot(g, float2(1.0, 0.45)), dot(g, float2(-0.52, 1.1)) + 1.0)); t = sqrt(t * t + 0.03);
        high += 0.130 * fine * (t.x * t.y - 0.4); open = min(open, 1 - fine * (0.75 - t.x * t.y));
    }
    return float2(high * calm + 0.18 * (1 - calm) + 0.12 * sin(w.x * 0.29 + w.y * 0.17 + 0.8), open);
}
/// The mist on the horizon, where the light of all the sweets gathers.
inline float3 misty(float x, constant Frame &f, float3 lil) { return mix(f.colours[0].rgb, mix(candy_lil(f, lil, 0.80 + 0.55 * x), f.colours[1].rgb, 0.45), 0.40) * (0.45 + 0.20 * f.mood.x); }
/// The land of cream from the horizon to our feet, at night: a little light from the lamp, glowing sweets under deep berry shadows.
float4 land(float2 p, constant Frame &f, texture2d<float> noise, float px, float2 bubble, float size, float3 lil) {
    float2 q = turn(f.eye.z) * p; float slope = q.y - (f.veil.z - 0.045);
    constexpr float eye = 0.80, most = 0.56, far = 20;
    if (slope > -0.024) return 0;
    bool hi = f.view.w > 0.55;
    float2 from = float2(f.eye.x * 1.3 + 0.35 * sway(f, 13, 0.4), f.time.z * 0.30 + f.time.w * 40), way = float2(q.x, 1);
    float z = max(1.0, (eye - most) / -slope), gap = 1, last = 9, brush = 9;
    int steps = hi ? 10 : 6;
    for (int i = 0; i < steps; i++) {
        gap = eye + slope * z - cream(from + way * z, 0, saturate(1.75 - z * 0.10)).x;
        float close = gap / z; if (last > 0 && close > last * 1.02) brush = min(brush, last); last = close;
        z += gap / (0.58 - slope); if (abs(gap) < 0.0028 * z || z > far) break;
    }
    float gone = max(smoothstep(far * 0.32, far * 0.95, z), smoothstep(-0.050, -0.026, slope)); if (gone > 0.99) return 0;
    float3 deep = f.colours[0].rgb, white = f.colours[4].rgb, pink = f.colours[1].rgb;
    float2 at = from + way * z; float e = 0.008 + 0.010 * z, fine = hi ? saturate(1.5 - z * 0.16) : 0.0, calm = saturate(1.75 - z * 0.10);
    float2 here = cream(at, fine, calm);
    float3 n = normalize(float3(here.x - cream(at + float2(e, 0), fine, calm).x, e, here.x - cream(at + float2(0, e), fine, calm).x));
    float3 l = normalize(float3(-0.72, 0.50, 0.16)), v = normalize(float3(-q.x, -slope, -1));
    float shade = 0.85;
    if (hi) { constexpr float s = 0.38; shade = smoothstep(0.0, 1.0, 0.62 + 1.7 * (here.x + l.y * s - cream(at + l.xz * s, 0, calm).x) / s); }
    float open = smoothstep(0.10, 0.80, here.y), k = dot(n, l), thin = pow(1 - saturate(dot(n, v)), 3.0) * saturate(1.5 - z * 0.12);
    float3 seep = mix(white, pink, 0.45) * 0.28, day = saturate((k + seep) / (1 + seep)); day *= day * (1.6 - 0.6 * day) * shade;
    float3 hue = candy_lil(f, lil, 0.17 * at.x + 0.10 * at.y + 0.10 * sin(at.x * 0.9 - at.y * 0.5) + f.time.x * 7 * ROUND);
    float fibre = hi && z < 6.0 ? 1 + 0.50 * (noise.sample(smooth_repeat, float2(at.x + 0.3 * at.y, at.y * 0.35 - 0.1 * at.x) * 0.55, level(0)).r - 0.5) * saturate(1.75 - z * 0.29) : 1;
    float3 skin = mix(mix(hue, white, 0.38), mix(white, hue, 0.18), open) * fibre, night = mix(deep * 2.2, mix(lil, hue, 0.55) * 0.13, 0.25 + 0.75 * n.y);
    float3 c = skin * (day * mix(white, hue, 0.40) * (0.22 + 0.10 * f.mood.x) + night * (0.35 + 0.65 * open));
    // Sweets glow under the cream: smooth two-beat travelling wave, phase-staggered so nothing strobes or jumps off-beat.
    float2 g = at * 0.62; float lamps = 0, cores = 0;
    float base_ph = f.beat.y * 0.5 - length(at - from - float2(0, 4.6)) * 0.08 + 16;
    float wave_amp = (0.14 + 0.18 * f.mood.x) * (1 - 0.75 * f.mood.w);
    if (hi) {
        float2 cell = floor(g - 0.5);
        for (int i = 0; i < 4; i++) {
            float2 own = cell + float2(i & 1, i >> 1); float3 h = hash23(own + 7); if (h.z < 0.24) continue;
            float2 o = g - own - 0.28 - 0.44 * h.xy; float r = dot(o, o);
            float beat = 0.72 + wave_amp * (0.5 - 0.5 * cos(TAU * (base_ph + h.x * 0.25)));
            float ex = exp(-r * 4.6);
            lamps += ex * beat * (0.55 + 0.55 * h.z);
            float e2 = ex * ex; cores += e2 * e2 * e2 * beat;
        }
    } else {
        float2 own = floor(g); float3 h = hash23(own + 7);
        if (h.z >= 0.20) {
            float2 o = fract(g) - 0.28 - 0.44 * h.xy;
            float beat = 0.72 + wave_amp * (0.5 - 0.5 * cos(TAU * (base_ph + h.x * 0.25)));
            lamps = exp(-dot(o, o) * 4.6) * beat * (0.75 + 0.55 * h.z);
        }
    }
    c += skin * hue * lamps * (0.32 + 0.58 * open + 0.95 * thin) * 1.15 + mix(hue, white, 0.45) * cores * 0.42;
    c += mix(pink, f.colours[3].rgb, 0.35) * thin * 0.22 * (0.35 + 0.65 * shade);
    float3 to = float3(bubble.x * 5 - way.x * z, 1.0, 5.0 - z); float near = dot(to, to);
    c += pink * skin * (saturate(dot(n, to / sqrt(near)) * 0.7 + 0.3) * size * 0.46 / (1 + near * 0.45));
    c *= mix(0.42, 0.95, smoothstep(-0.50, -0.22, p.y));
    float2 foot = (q - float2((f.feet.x + f.feet.z) * 0.5, f.veil.w + 0.012)) * float2(1, 3.4); c *= 1 - 0.48 * exp(-dot(foot, foot) * 95) * f.dancer.w;
    if (hi && z < 4.5) { float2 s = glint(at * 0.5, 34, 0.28, n.x * 3 + n.z * 4 + f.eye.x * 9 + f.time.x * 0.10, f); c += s.x * mix(white, flavour(f, s.y), 0.5) * saturate(2.0 - z * 0.45) * 0.65; }
    // One crisp layer of fairy lights in the folds (full quality only; each breathes smoothly on its own phase).
    if (hi && z < 9.5) {
        constexpr float dense = 3.1;
        float2 a = at * dense + 3.7, own = floor(a), fcell = fract(a) - 0.5; float3 h = hash23(own + 21);
        float room = h.z <= 0.42 ? 1 - smoothstep(0.32, 0.48, max(abs(fcell.x), abs(fcell.y))) : 0;
        if (room > 0) {
            float2 step2 = (fcell - (h.xy - 0.5) * 0.50) / dense, o = step2; o = float2(o.x - q.x * o.y, (o.y * -slope) - (n.x * o.x + n.z * o.y) / max(0.2, n.y)) / z;
            float r = max(px * 0.9, (0.0052 + 0.0032 * h.y) / z), d = max(dot(o, o), dot(step2, step2) / (z * z * 7)) / (r * r);
            float tw = 0.5 + 0.5 * sin(TAU * (f.beat.y * 0.5 + h.x * 1.7 + h.y * 0.63) + f.time.x * 31 * ROUND);
            float on = (0.45 + 0.55 * tw * tw) * (0.42 + 0.58 * f.mood.x) * smoothstep(9.5, 2.0, z) * room;
            c += mix(f.colours[3].rgb, white, 0.35 + 0.4 * h.y) * on * (exp(-d) * 2.6 + 0.16 / (1 + d * 0.35) * saturate(1 - d * 0.016));
        }
    }
    c = mix(c, mix(hue, white, 0.35) * (0.40 + 0.30 * f.mood.x + 0.42 * lamps), exp(-max(0.0, brush) * 260) * 0.70 * saturate(1.4 - z * 0.10));
    float haze = 1 - exp(-max(0.0, z - 3.2) * 0.15);
    return float4(mix(c, misty(q.x, f, lil), haze), 1) * (1 - gone);
}

// MARK: - The gum bubble

/// A stroke of light along the rim: how far from it, in radii.
inline float stroke(float d, float turned, float r, float middle, float half_long, float thick) {
    float away = abs(turned - middle), t = saturate(away / half_long);
    return length(float2(d - r, max(0.0, away - half_long) * r)) - thick * (1 - 0.45 * t * t);
}
float3 gum(float3 c, float2 q, float calm_h, constant Frame &f, texture2d<float> noise, float px, float3 lil) {
    if (dot(q, q) > 0.15) return c;
    float age = since_drop(f), z = f.mood.z, torn = z > 0 ? age / 0.42 : 0;
    bool tearing = z > 0 && torn < 1, hi = f.view.w > 0.55;
    float full = tearing ? mix(1.0, 0.62, smoothstep(0.0, 0.5, torn)) : blown(f), size = mix((0.205 + 0.02 * f.mood.x) * full, 0.27, f.mood.w) + 0.007 * quiet(f) * sway(f, 59, 0);
    float r = (tearing ? 0.27 * (1 + 0.16 * torn * (2 - torn)) : size) * arrive(f, 0.30) * (1 + 0.22 * crowd(f));
    if (r < 0.01) return c;
    q /= r * squeezed(squash(f, 0.02, 0.11)); px /= r;
    float d = length(q); if (d > 1.10) return c;
    float turned = atan2(q.y, q.x);
    d /= 1 + 0.012 * sin(f.time.x * 139 * ROUND + turned * 2) + 0.020 * spring(f, 0.04, 3.4, 4.0) * sin(turned * 3 + 0.6) + 0.006 * f.mood.w * sin(turned * 5 + f.time.x * 389 * ROUND);
    if (d > 1 + px) return c;
    float h = sqrt(max(0.0, 1 - d * d)), k = dot(float3(q, h), KEY);
    float hush_glow = tearing ? f.mood.w * (1 - smoothstep(0.0, 0.08, torn)) : f.mood.w;
    float skin = (1 - exp(-(0.056 - 0.025 * hush_glow + 0.55 * (1 - full) * (1 - full)) / max(0.11, h))) * mix(0.55, 1.0, smoothstep(0.42, 0.85, d));
    float3 pink = f.colours[1].rgb, cream = f.colours[4].rgb, body = mix(pink, cream, 0.10) * (0.34 + 0.28 * saturate(k + 0.3) + 0.32 * saturate(-k) * saturate(-k)) * mix(0.52, 1.0, calm_h);
    float3 shine = studio(f, mirrored(float3(q, h))) * (0.02 + 0.40 * (1 - h) * (1 - h) * (1 - h));
    shine += cream * 1.35 * smoothstep(px, -px, stroke(d, turned, 0.83, 2.28, 0.30, 0.032)) + cream * 1.35 * smoothstep(px, -px, stroke(d, turned, 0.83, 1.78, 0.025, 0.024));
    if (hi) shine += mix(pink, cream, 0.4) * 0.28 * smoothstep(0.05, -0.02, stroke(d, turned, 0.86, -0.80, 0.50, 0.025));
    // Incommensurate prime-ratio frequencies (periods 60.2s, 35.3s, 19.3s, 11.5s, 7.4s) so the soap film never loops.
    float late = f.time.x * ROUND, old = saturate(0.55 * full + 0.55 * hush_glow); float2 g = q;
    g += 0.20 * sin(g.yx * 2.3 + float2(late * 17, 1.3 - late * 29));
    if (hi) {
        g += 0.11 * sin(g.yx * float2(4.9, 4.1) + float2(2.0 + late * 53, late * 89));
        g += 0.05 * sin(g.yx * 10.7 + float2(late * 139, 4.0));
    }
    float sunk = 0.5 - 0.5 * g.y, thickness = 0.06 + 0.80 * pow(saturate(sunk), 1.25) - 0.06 * old + 0.030 * spring(f, 0.05, 3.0, 3.5) + 0.05 * sin(g.x * 2.1 + 0.5 - late * 23);
    float3 bands = film(h, saturate(thickness)); bands *= bands * 1.18;
    float clear = smoothstep(0.02, mix(0.12, 0.45, old), sunk);
    shine *= 1 - 0.45 * quiet(f);
    shine += bands * clear * (1 - 0.35 * quiet(f)) * (0.45 + 0.55 * full) * (0.72 + 0.28 * f.mood.x + 0.58 * hush_glow) * (0.015 + 0.12 * d * d * d + 0.96 * (1 - h) * (1 - h));
    shine *= calm_h;
    float cover = smoothstep(1 + px, 1 - px, d);
    if (tearing) {
        constexpr float3 first = float3(0.42, 0.52, 0.744);
        float3 at = float3(q, h); float away = acos(clamp(dot(at, first), -1.0, 1.0)), round = atan2(q.y - 0.52, q.x - 0.42);
        float open = torn * 2.75 + 0.10 * sin(round * 7 + 1) * saturate(torn * 3) + 0.06 * sin(round * 17 + 3) * saturate(torn * 3), left = away - open;
        float3 whole = c * (1 - skin) + body * skin + shine, roll = (mix(pink, cream, 0.22) * 0.52 + bands * 0.78) * calm_h;
        whole = mix(whole, roll, exp(-left * left * 420) * 0.78); if (left > 0) return mix(c, whole, cover * smoothstep(0.0, 0.045, left));
        float gone = saturate(-left * 0.62), hole = noise.sample(smooth_repeat, q * 0.30 + f.time.w, level(0)).b, own = noise.sample(smooth_repeat, q * 0.24 + f.time.w + 0.4, level(0)).r;
        float edge = (0.14 + 0.52 * own) * (1 - gone * 1.25) * smoothstep(1.02, 0.80, d);
        float drops = smoothstep(edge + 0.02, edge - 0.03, hole) * smoothstep(0.0, 0.03, edge);
        if (drops <= 0.002) return c;
        float t = saturate(hole / max(0.03, edge));
        float3 n;
        if (hi) {
            constexpr float e = 0.006;
            float2 out = float2(noise.sample(smooth_repeat, q * 0.30 + f.time.w + float2(e, 0), level(0)).b, noise.sample(smooth_repeat, q * 0.30 + f.time.w + float2(0, e), level(0)).b) - hole;
            n = normalize(float3(out / max(1e-4, length(out)) * t, sqrt(1 - t * t) + 0.05));
        } else {
            n = normalize(float3(q * t, sqrt(1 - t * t) + 0.15));
        }
        float3 drop = (mix(pink, candy_lil(f, lil, 0.9 + 1.5 * own), 0.62) * (0.35 + 0.65 * saturate(dot(n, KEY) + 0.3)) + film(n.z, 0.3 + 0.6 * own) * pow(1 - n.z, 1.3) * 1.05 + cream * 1.45 * smoothstep(0.93, 0.965, dot(n, HALF))) * calm_h;
        return mix(c, drop, drops * cover);
    }
    return mix(c, c * (1 - skin) + body * skin + shine, cover);
}

// MARK: - Bubbles and sprinkles

/// The drop. Every ring is cut into slices with radial + angular culling so 80% of trig/soap calls are skipped.
void burst(thread float4 &top, float2 q, float calm_h, constant Frame &f, float px) {
    float age = since_drop(f), leaves = smoothstep(0.0, 0.25, f.mood.z);
    bool hi = f.view.w > 0.55;
    int rings = hi ? 3 : 2;
    float max_out = 0.10 + (0.12 + 0.12 * (rings - 1)) * (1 - exp(-age * 4.2)) + 0.02 * age;
    float2 qmid = q - float2(0, 0.045 * age * 1.25);
    if (dot(qmid, qmid) > (max_out * 1.28 + 0.10) * (max_out * 1.28 + 0.10)) return;
    for (int i = 0; i < rings; i++) {
        float many = 14 + 4 * i, big = 1.45 - 0.22 * i, out = 0.10 + (0.12 + 0.12 * i) * (1 - exp(-age * (5.2 - 0.5 * i))) + 0.02 * age;
        float2 o = q - float2(0.012 * sin(age * 1.7 + i * 2), 0.045 * age * (1 + 0.25 * i));
        float away = length(o), most = 0.042 * big;
        if (away < out * 0.75 - most || away > out * 1.25 + most) continue;
        float a = atan2(o.y, o.x) / TAU * many + i * 0.37, cell = floor(a), fa = fract(a), other = fa > 0.5 ? 1 : -1;
        int sides = !hi || (min(fa, 1 - fa) + 0.25) / many * TAU * min(away, out * 0.75) > most ? 1 : 2;
        for (int side = 0; side < sides; side++) {
            float id = cell + side * other;
            float wid = id - many * floor(id / many);
            float3 h = hash23(float2(wid, 3.1 + i * 7));
            // Reject by radius before computing cos/sin/soap/sprinkle (~80% rejected immediately!)
            float target_r = out * (0.75 + 0.5 * h.y);
            if (abs(away - target_r) > most) continue;
            float turned = (id + 0.5 + (h.x - 0.5) * 0.46 - i * 0.37) / many * TAU;
            float2 w = o - float2(cos(turned), sin(turned)) * target_r;
            if (dot(w, w) > most * most) continue;
            if (h.z > 0.65) {
                float gone = smoothstep(0.0, 0.08, f.mood.z - 0.5 * h.x);
                if (gone > 0.01) under(top, soap(f, w, (0.012 + 0.020 * h.x) * big * (1.20 - 0.20 * gone), px, h.y) * gone * calm_h);
            } else {
                under(top, sprinkle(w, h.x * TAU + 5 * (1 - exp(-age * (1 + h.y))) + age * 0.4, h.y * 3 + age * 1.6, (0.0025 + 0.0012 * h.y) * big, flavour(f, fract(h.x * 7.7)), px) * leaves * calm_h);
            }
        }
    }
}
/// A few always rise through the picture, more when the song has more in it.
float3 rising(float3 c, float2 p, constant Frame &f, float px) {
    constexpr float cells = 7;
    float2 g = p * cells; g.x += 0.5; float lane = floor(g.x); g.y -= f.time.x * (211 + 59 * fmod(abs(lane), 3.0)) / 1024;
    float2 cell = float2(lane, fmod(floor(g.y) + 1024 * 8, 64)); float3 h = hash23(cell + 11);
    float bar4 = fmod(f.beat.y, 16.0), front = p.y + 0.75 - 0.20 * bar4, swarm = exp(-front * front * 16) * (1 - quiet(f));
    float there = smoothstep(h.z, h.z + 0.12, 0.04 + 0.40 * f.mood.x + 0.55 * swarm) * smoothstep(0.6, 0.4, f.mood.z); if (there <= 0.01) return c;
    float2 o = (fract(g) - 0.5 - (h.xy - 0.5) * 0.34 - float2(0.07 * sway(f, 127 + 31 * floor(h.x * 5), h.y * 6), 0)) / cells;
    if (h.x < 0.5) return over(c, soap(f, o, (0.009 + 0.015 * h.y) * (0.4 + 0.6 * there), px, h.x * 2) * there);
    return over(c, sprinkle(o, h.y * 9 + f.time.x * 113 * ROUND, h.x * 7 + f.time.x * 89 * ROUND, 0.0025 * (0.4 + 0.6 * there), flavour(f, fract(h.y * 7.7)), px) * 0.9 * there);
}

// MARK: - The three layers

/// One layer of sugar grains, far out of focus: small soft discs of every size and flavour.
inline float3 grains(float2 q, float cells, float share, float size, constant Frame &f) {
    q *= cells; float3 h = hash23(floor(q) + cells); if (h.z > share) return 0;
    float r = size * (0.45 + 1.1 * h.x * h.x), d = length(fract(q) - 0.5 - (h.xy - 0.5) * 0.55) / cells; if (d > r) return 0;
    float tw = 0.5 + 0.5 * sin(TAU * (f.beat.y * 0.5 + h.y * 2.3 + h.x) + f.time.x * 29 * ROUND);
    float on = (0.25 + h.y * h.y * 1.15) * (0.80 + 0.30 * tw * f.mood.x);
    return mix(f.colours[4].rgb, flavour(f, fract(h.y * 7.3)), 0.62) * smoothstep(r, r * 0.35, d) * on;
}
/// The sky: deep midnight and berry, with a milky way of sugar and a dark lane so the bubble glows against true night.
float3 sky(float2 p, constant Frame &f, texture2d<float> noise, float3 lil) {
    bool hi = f.view.w > 0.55;
    float3 deep = f.colours[0].rgb, pink = f.colours[1].rgb, white = f.colours[4].rgb;
    float2 q = layer(p, 50, f); constexpr float2 along = float2(0.600, 0.800), across = float2(0.800, -0.600);
    float2 b = float2(dot(q, along), dot(q - float2(0.03, 0.20), across));
    float soft = noise.sample(smooth_repeat, float2(b.x * 0.42, b.y * 0.75) + f.time.w, level(0)).r;
    float fold = hi ? noise.sample(smooth_repeat, float2(b.x * 0.9, b.y * 1.9) + 0.4 + f.time.w, level(0)).r : soft;
    float v = b.y + (soft - 0.5) * 0.17, band = exp(-v * v * 52), core = exp(-v * v * 260);
    float lane = smoothstep(0.42, 0.66, fold + 0.16 * core) * exp(-(v - 0.018) * (v - 0.018) * 700);
    float night_pocket = mix(0.42, 1.0, smoothstep(0.02, -0.22, p.x - p.y * 0.55));
    float3 c = mix(deep * 0.10, mix(deep, lil, 0.03) * 0.62, smoothstep(0.45, -0.15, p.y)) * night_pocket;
    float light = (0.65 + 0.55 * f.mood.x) * mix(0.60, 1.0, night_pocket);
    float3 gas = candy_lil(f, lil, 0.93 - 3.0 * abs(v) + 0.35 * b.x + 0.25 * (fold - 0.5));
    c += (gas * band * (0.028 + 0.28 * soft * soft) + mix(mix(f.colours[3].rgb, pink, 0.4), white, 0.4) * core * soft * soft * 0.26) * (1 - 0.85 * lane) * light;
    float share = (0.05 + 0.78 * band * (0.35 + soft)) * (1 - 0.72 * lane);
    c += grains(q + 3.1, 58, share, 0.0030, f) * 0.72 * light;
    if (hi) {
        c += grains(turn(0.6) * layer(p, 26, f) + 1.7, 25, share * 0.50, 0.0066, f) * 0.40 * light;
        c += white * pow(noise.sample(smooth_repeat, q * 1.15, level(0)).a, 9.0) * band * (1 - 0.8 * lane) * 0.10 * light;
    }
    return c;
}
/// Cotton candy on the horizon, lit from inside, in the mist: rows of round puffs, piled up, each a little nearer.
float3 banks(float3 c, float2 p, constant Frame &f, float px, float3 lil) {
    float base = f.veil.z - 0.085; if (p.y > base + 0.19) return c;
    float3 deep = f.colours[0].rgb, white = f.colours[4].rgb; int rows = f.view.w > 0.55 ? 4 : 2;
    for (int i = 0; i < rows; i++) {
        float near = float(i) / max(1, rows - 1), x = layer(p, mix(24.0, 9.0, near), f).x * (1 + 0.25 * near) + 2.7 * i + f.time.w * 5, y = p.y - base, big = 0.5 + 0.5 * sin(x * 5.1 + 1.7 * sin(x * 1.9) + i);
        float2 s = sin(float2(x * 11 + 2.3 * sin(x * 4.7 + i), x * 27 + 2.6 * sin(x * 9.1) + i)); s = sqrt(s * s + 0.01);
        float high = mix(0.085, 0.022, near) + 0.055 * big * mix(1.0, 0.45, near) + (0.012 + 0.024 * big) * s.x + 0.009 * s.y * s.x, in = high - y; if (in < -0.03) continue;
        float puff = s.x * (0.5 + 0.5 * s.y), t = max(0.0, in);
        float3 hue = candy_lil(f, lil, 0.72 + 0.17 * sin(x * 2.1 + i * 0.5) + 0.05 * i); float beat = 0.65 + 0.35 * passing(f, 0.50 - 0.05 * i);
        float3 own = mix(deep, hue, 0.10) * 0.55 + hue * (0.32 * puff * exp(-t * 26) + 0.24 * beat * big * exp(-t * t * 420)) + mix(hue, white, 0.5) * 0.09 * puff * exp(-t * 70);
        c = mix(c, own, smoothstep(-0.0055, 0.0065, in) * mix(0.50, 0.85, near));
    }
    return mix(c, misty(p.x, f, lil), smoothstep(0.085, 0.022, p.y - base) * 0.92);
}

float4 back(float2 p, constant Frame &f, texture2d<float> noise) {
    float px = 2 * f.view.y, wide = f.view.x;
    float3 deep = f.colours[0].rgb, pink = f.colours[1].rgb, lil = lilac(f);
    float2 heart = middle(f);
    float age = f.mood.z > 0 ? since_drop(f) : 99;
    float4 ground = land(p, f, noise, px, heart, blown(f) * (1 - smoothstep(0.5, 1.0, f.mood.z)) + 1.05 * f.mood.z * f.mood.z, lil);
    float calm_h = head_clear(p, f, 1.0, 3.1, 0.24);
    float3 c = 0;
    if (ground.a < 0.995) {
        c = sky(p, f, noise, lil);
        c += mix(deep, candy_lil(f, lil, 0.10 * p.x + 0.05), 0.35) * exp(-abs(p.y - f.veil.z + 0.03) * 11) * (0.09 + 0.12 * f.mood.x);
        float drop_glow = f.mood.z > 0 ? 0.14 * f.mood.z * f.mood.z * smoothstep(0.0, 0.14, age) : 0;
        c += mix(deep, pink, 0.22) * glow(length((p - heart) * float2(1, 0.8)), 0.44) * (0.08 + drop_glow) * calm_h;
        float push = 0.05 * kick(f, 0.03, 1.1, 2.6);
        c = sugared(c, layer(p, 14, f) - float2(0.29 * wide, 0.395 + 0.004 * sway(f, 43, 2) - 0.010 * spring(f, 0.10, 2.0, 4)) * (1 + push), f, noise, px);
        c = lollipop(c, layer(p, 9, f) - float2(-0.29 * wide, 0.315 + 0.005 * sway(f, 29, 0) - 0.008 * spring(f, -0.03, 2.0, 4)) * (1 + push), f, px);
        c = berry(c, layer(p, 6, f) - float2(0.36 * wide, 0.175 + 0.006 * sway(f, 37, 1) - 0.012 * spring(f, 0.04, 2.0, 4)) * (1 + 1.5 * push), f, px);
        c = banks(c, p, f, px, lil);
    }
    c = over(c, ground);
    c *= 1 - 0.34 * quiet(f);
    if (f.view.w > 0.55 && f.mood.z < 0.6) c = rising(c, layer(p, 4.5, f), f, px);
    c = gum(c, p - heart, calm_h, f, noise, px, lil);
    float4 top = 0;
    if (f.mood.z > 0) {
        // The pop sends one travelling wave of colour outwards from the rim (smooth onset over 140 ms).
        float away = length((p - heart) * float2(1, 1.15)), wave = away - 0.26 - 0.62 * age;
        float ring = exp(-wave * wave * (wave > 0 ? 900 : 90)) * smoothstep(0.0, 0.14, age) * exp(-age * 1.5) * calm_h;
        c += candy_lil(f, lil, away * 1.9 - age * 0.6) * ring * (0.14 + 0.60 * dot(c, float3(0.33)));
        burst(top, p - heart, calm_h, f, px);
    }
    return float4(max(0.0, over(c, top)), 1);
}

/// Helper: squared distance from p to segment (a, b) plus parameter u.
inline float2 seg_dist(float2 a, float2 b) {
    float2 v = b - a;
    float u = saturate(-dot(a, v) / max(1e-9, dot(v, v)));
    float2 o = a + v * u;
    return float2(dot(o, o), u);
}

/// Jelly hugging the body: lit from the lamp's side, calm near faces, and fast hands write iridescent sugar-soap ink.
float4 aura(float d, float2 edge, float2 p, constant Frame &f, texture2d<float> noise) {
    if (d < -0.014) return 0;
    bool hi = f.view.w > 0.55;
    float px = 2 * f.view.y, t = f.time.x * ROUND;
    float3 white = f.colours[4].rgb, lil = lilac(f);
    float4 c = 0;
    if (d < 0.042) {
        float calm_h = head_clear(p, f, 1.0, 2.8, 0.14);
        float2 way = (p - edge) * (d < 0 ? -1 : 1); way /= max(1e-4, length(way));
        float shake = 0.16 * f.mood.y * f.mood.y;
        if (hi) {
            int nh_s = min(hands(f), 2);
            for (int i = 0; i < nh_s; i++) {
                float2 o = edge - f.trail[i * 16].xy; float d2 = dot(o, o); if (d2 > 0.045) continue;
                float fast = max(f.trail[i * 16].w, f.trail[i * 16 + 2].z >= 0 ? f.trail[i * 16 + 2].w * 0.6 : 0.0);
                shake += min(1.5, fast) * exp(-d2 * 48);
            }
        }
        float wave = hi ? sin(dot(p, float2(41, 33)) - t * 149) * 0.6 + sin(dot(p, float2(-27, 52)) + t * 211) * 0.4 : 0;
        float lump = hi ? 0.5 + 0.30 * sin(dot(p, float2(13, 9)) + 1) + 0.20 * sin(dot(p, float2(-17, 23)) + t * 37) : 0.5 + 0.30 * sin(dot(p, float2(13, 9)) + 1);
        float thick = 0.0046 + 0.0054 * lump + 0.0024 * saturate(-way.y) + 0.0026 * wave * shake + 0.0020 * spring(f, 0.0, 3.0, 4.5) + 0.005 * kick(f, 0.0, 2.4, 2.6);
        float side = facing(d, edge, p, float2(-0.62, 0.70), f); thick *= 0.48 + 0.52 * side;
        float x = (d + 0.0022) / (thick + 0.0022), a = smoothstep(1 + px / thick, 1 - px / thick, x);
        float flow = hi ? 0.10 * sin(dot(p, float2(7, 5)) - t * 53) + 0.07 * sin(dot(p, float2(-5, 11)) + t * 89) : 0.12 * sin(dot(p, float2(7, 5)) - t * 53);
        float own = 0.21 * whose(p, f); flow += own;
        float3 near = candy_lil(f, lil, 0.05 + flow), other = candy_lil(f, lil, 0.62 + own + 1.4 * (flow - own));
        if (a > 0) {
            float u = saturate(x) * 2 - 1, h = sqrt(max(0.0, 1 - u * u)), rim = pow(1 - h, 2.0) * step(0, u);
            float3 body = mix(near * 0.78, candy_lil(f, lil, 0.20 + flow) * 1.10, smoothstep(0.3, -0.9, u)) * (0.04 + 1.02 * side) + other * (1 - side) * (0.02 + 0.18 * rim);
            body += candy_lil(f, lil, 0.88 + flow) * rim * 0.45 * side;
            if (hi) {
                float dash = smoothstep(-0.35, 0.45, sin(dot(p, float2(17, 12)) + t * 47) + 0.6 * sin(dot(p, float2(-10, 25)) - t * 73 + 1.3)), wide = 0.18 * dash;
                body += white * 1.45 * smoothstep(wide + 0.10, wide - 0.08, abs(u - 0.25)) * smoothstep(0.02, 0.10, wide) * smoothstep(0.45, 0.85, side);
            }
            c = float4(body * calm_h, (0.02 + 0.46 * side + 0.04 * rim) * mix(0.30, 1.0, calm_h)) * a;
        }
        if (hi) {
            float soft = glow(max(0.0, d - thick), 0.032);
            c.rgb += mix(other * 0.45, near, side) * soft * soft * (0.04 + 0.13 * side) * (0.7 + 0.45 * f.mood.x) * (1 - c.a) * calm_h;
        }
    }
    // Hand light: fast AABB + coarse-chord rejection before calling ink(p, f, h) so 4 people (8 hands) stays under budget.
    if (d > -0.012) {
        int nh = hands(f);
        bool use_ink = hi && nh <= 2;
        if (use_ink) {
            constexpr float pad = 0.056, gate2 = 0.0022;
            for (int i = 0; i < nh; i++) {
                constant float4 *at = f.trail + i * 16;
                float4 t0 = at[0]; if (t0.z < 0 || at[1].z < 0) continue;
                float4 t5 = at[5], t10 = at[10], t15 = at[15];
                float2 p0 = t0.xy;
                float2 p5 = select(p0, t5.xy, t5.z >= 0);
                float2 p10 = select(p5, t10.xy, t10.z >= 0);
                float2 p15 = select(p10, t15.xy, t15.z >= 0);
                float2 lo = min(min(p0, p5), min(p10, p15)) - pad;
                float2 hb = max(max(p0, p5), max(p10, p15)) + pad;
                if (any(p < lo) || any(p > hb)) continue;
                float mv = max(t0.w, max(select(0.0f, t5.w, t5.z >= 0), max(select(0.0f, t10.w, t10.z >= 0), select(0.0f, t15.w, t15.z >= 0))));
                if (mv < 0.14) continue;
                float least = seg_dist(p0 - p, p5 - p).x;
                if (t5.z >= 0 && t10.z >= 0) {
                    least = min(least, seg_dist(p5 - p, p10 - p).x);
                    if (t15.z >= 0) least = min(least, seg_dist(p10 - p, p15 - p).x);
                }
                if (least > gate2) continue;
                float3 k = space::ink(p, f, i);
                if (k.x + k.z > 0.001) {
                    float calm_h = head_clear(p, f, 1.0, 2.6, 0.20);
                    float edge_fade = smoothstep(gate2, gate2 * 0.45, least);
                    float shift = 0.05 + 0.72 * k.y + 0.38 * (i & 1);
                    float3 h1 = candy_lil(f, lil, shift), h2 = candy_lil(f, lil, shift + 0.28);
                    float3 col = mix(h1, h2, smoothstep(0.10, 0.85, k.y));
                    c.rgb += (col * k.x * 0.62 + mix(white, h2, 0.35) * k.z * 1.45) * edge_fade * calm_h;
                }
            }
        } else {
            // Fast tapering sugar-soap ribbon for hot phones and 3-4 person crowds
            constexpr float pad = 0.030, gate2 = 0.0009;
            for (int i = 0; i < nh; i++) {
                constant float4 *at = f.trail + i * 16;
                float4 t0 = at[0]; if (t0.z < 0 || at[1].z < 0) continue;
                float4 t5 = at[5];
                float2 p0 = t0.xy, p5 = select(p0, t5.xy, t5.z >= 0);
                float mv = max(t0.w, select(0.0f, t5.w, t5.z >= 0));
                if (mv < 0.16 || any(p < min(p0, p5) - pad) || any(p > max(p0, p5) + pad)) continue;
                float2 s0 = seg_dist(p0 - p, p5 - p);
                if (s0.x > gate2) continue;
                float age = saturate(mix(t0.z, t5.z >= 0 ? t5.z : t0.z, s0.y) / 0.70);
                float fast = smoothstep(0.14, 0.85, mix(t0.w, t5.z >= 0 ? t5.w : t0.w, s0.y)), left = 1 - age;
                if (fast * left > 0) {
                    float wide = (0.0030 + 0.010 * sqrt(age)) * (0.7 + 0.4 * fast);
                    float3 hue = candy_lil(f, lil, 0.05 + 0.72 * age + 0.38 * (i & 1) + 0.21 * (i / 2));
                    float body = exp(-s0.x / max(wide * wide, px * px * 0.25));
                    float core = exp(-s0.x * 160000) * left * left;
                    c.rgb += (hue * body * (0.6 + 1.2 * left) + white * core * 1.2) * left * fast * smoothstep(gate2, gate2 * 0.4, s0.x);
                }
            }
        }
    }
    return max(0.0, c * f.dancer.w);
}

/// Right at the lens: a few large, soft bubbles and sprinkles near the edges. At the drop some fly past.
float4 front(float2 p, constant Frame &f, texture2d<float> noise) {
    float4 c = 0; float2 q = p + f.eye.xy * 2.2; float half_wide = f.view.x * 0.5;
    constexpr float4 things[3] = { float4(-0.94, 0.10, 29, 0.034), float4(0.95, 0.40, 37, 0.046), float4(-0.88, 0.72, 43, 0.024) };
    float juju = smoothstep(0.66, 0.82, length(p - f.juju.xy) / max(0.05, f.juju.z));
    if (juju <= 0) return 0;
    int ambient = f.view.w > 0.55 ? 3 : 2;
    for (int i = 0; i < ambient; i++) {
        float4 h = things[i]; float2 o = q - float2(h.x * half_wide + 0.02 * sway(f, h.z * 3, h.y * 9), fract(h.y + f.time.x * h.z / 1024) * 1.4 - 0.7);
        if (abs(o.x) + abs(o.y) > 0.075) continue;
        under(c, soap(f, o, h.w, 0.004, h.y) * 0.9);
    }
    float age = since_drop(f);
    int drops = f.view.w > 0.55 ? 6 : 3;
    if (f.mood.z > 0 && age < 1.8) for (int i = 0; i < drops; i++) {
        float3 h = hash23(float2(i, 9.4)); float a = (i + 0.3 + 0.4 * h.x) / 6 * TAU, far = 0.16 + 0.62 * (1 - exp(-age * (1.5 + h.y))), size = 0.4 + 1.2 * far;
        float2 o = q - float2(cos(a) * 0.72, sin(a)) * far - float2(0, 0.05 * age);
        if (dot(o, o) > 0.007) continue;
        float there = smoothstep(0.0, 0.10, age) * smoothstep(1.8, 1.3, age);
        if (h.z > 0.55) under(c, soap(f, o, 0.040 * size, 0.003, h.x) * there); else under(c, sprinkle(o, h.x * 9 + age * 3, h.y * 5 + age * 4, 0.0056 * size, flavour(f, fract(h.x * 5.1)), 0.003) * there);
    }
    return max(0.0, c * juju * (1 - quiet(f)));
}

} }
SPACE_WORLD(bubblegum)
