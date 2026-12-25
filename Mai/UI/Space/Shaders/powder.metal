// name: Colour Burst
// for: Bollywood, bhangra, desi pop, festival songs
// colours: #0A0618 #E3116E #FF7E0C #FFC25A #FFF0D2
// ground: none
// echoes: 0
//
// Coloured powder without gravity. It bursts on the claps, slows down, unfolds and hangs. One low golden light on the left shines
// through it, and turns from white gold through rose to violet on its way. Every cloud has one pure hue. Saffron leads, emerald
// surprises, two colours lead and two answer, and every eight bars one of the leaders hands over to the next.
#include "Space.h"

namespace space { namespace powder {

// MARK: - Shared

inline float4 look(float2 p, texture2d<float> noise) { return noise.sample(smooth_repeat, p, level(0)); }

/// The light: low, on the left, just outside the picture.
inline float2 lamp(constant Frame &f) { return layer(float2(-f.view.x * 0.5 + 0.004, -0.040), 200, f); }
constant float3 gold = float3(1.0, 0.70, 0.34);
/// Its colour after some way through the dust: white gold, then rose, then violet.
inline float3 sunlight(float d) { return mix(mix(float3(1.0, 0.82, 0.55), float3(1.0, 0.60, 0.58), smoothstep(0.08, 0.38, d)), float3(0.74, 0.60, 1.0), smoothstep(0.35, 0.85, d)) * 1.60 / (1 + d * d * 4.2); }
/// A powder in the shade: magenta goes to wine, orange to crimson, emerald to petrol, turquoise to deep blue. Never brown or olive.
inline float3 shade(float3 c) { return float3(c.r * c.r * 0.34, c.g * c.g * 0.24, c.b * 0.28 + 0.045); }

/// Everything lifts a little on the beat and lands on the next one.
inline float lift(constant Frame &f) { float x = f.beat.x; return 0.011 * 4 * x * (1 - x) * (0.25 + 0.75 * f.mood.x) * (1 - f.mood.w); }

/// How far something has flown that starts fast and gets slower and slower, 1 after four seconds. A third of it in the first 80 ms.
inline float flown(float s) { return log(1 + max(0.0, s) / 0.012) / 5.812; }

/// The powders, in the order they hand over: magenta, saffron, emerald, marigold, violet, turquoise, deep blue, saffron.
constant float3 powders[8] = { 0, 0, float3(0.015, 0.56, 0.30), float3(0.95, 0.52, 0.02), float3(0.27, 0.030, 0.86), float3(0.000, 0.47, 0.52), float3(0.015, 0.075, 0.80), 0 };
/// The first two are the world's own, so the cover of the song tints them.
inline float3 pigment(int i, constant Frame &f) { i &= 7; return i == 0 ? f.colours[1].rgb : i == 1 || i == 7 ? f.colours[2].rgb : powders[i]; }
/// The colours at a certain beat: a and b lead, c and d answer. When one of the leaders changes, the other one stays, and each keeps its side.
struct Key { half3 a, b, c, d; };  // half precision, as every pixel carries two of them along
inline Key key(float beats, constant Frame &f) {
    int s = int(floor((beats + 12) / 32)) & 31;
    return { half3(pigment(((s + 1) / 2) * 2, f)), half3(pigment((s / 2) * 2 + 1, f)), half3(pigment(s + 2, f)), half3(pigment(s + 4, f)) };
}
/// How far the newest colour has come, 0…1 over six beats. Until then the old key is still there: key(beats - 6).
inline float handed(constant Frame &f) { return saturate(fract((f.beat.y + 12) / 32) * 32 / 6); }
inline Key pick(Key a, Key b, bool second) { return second ? b : a; }
/// With several people everybody has one powder of their own.
inline float3 owns(Key k, int person) { return float3(person == 0 ? k.b : person == 1 ? k.a : person == 2 ? k.c : k.d); }
/// Seconds since the drop, below 0 without one.
inline float dropped(constant Frame &f) { return f.mood.z > 0 ? (1 - f.mood.z) * 8 / max(0.5, f.beat.w) : -1; }
/// Distance to the nearest active head in head radii, so bright powder leaves a gentle clear pocket around every face.
inline float headDist(float2 p, constant Frame &f) {
    if (f.dancer.w < 0.01) return 9.0;
    float best = length((p - f.head.xy) / max(0.02, f.head.z));
    if (f.people.x > 1.5) {
        int all = min(4, int(f.people.x + 0.5));
        for (int i = 1; i < all; i++) if (f.heads[i].w > 0.05) best = min(best, length((p - f.heads[i].xy) / max(0.02, f.heads[i].z)));
    }
    return best;
}
/// The wave of the drop: a ring of light that runs outwards through saffron, gold, magenta, emerald and violet.
inline float3 wave(float d, float since, constant Frame &f) {
    float s = since - 0.10; if (s < 0 || s > 2.4) return 0;
    float at = 0.10 + 0.52 * log(1 + s / 0.16), x = (at - d) / (0.06 + 0.05 * s); if (x < 0 || x > 5) return 0;
    float3 hue = x < 1 ? mix(float3(1.0, 0.78, 0.42), pigment(1, f), x) : x < 2 ? mix(pigment(1, f), pigment(3, f), x - 1) : x < 3 ? mix(pigment(3, f), pigment(0, f), x - 2) : x < 4 ? mix(pigment(0, f), pigment(2, f), x - 3) : pigment(2, f) * (5 - x);
    return hue * smoothstep(0.0, 1.0, x) * exp(-s * 1.7) * smoothstep(0.0, 0.08, s) * smoothstep(2.4, 2.0, s);
}

// MARK: - A cloud

/// Every size of billows is turned a little further, 1.15 radians, so they never line up.
constant float2x2 turned_by[4] = { float2x2(1, 0, 0, 1), float2x2(0.40849, 0.91276, -0.91276, 0.40849), float2x2(-0.66628, 0.74571, -0.74571, -0.66628), float2x2(-0.95282, -0.30354, 0.30354, -0.95282) };
inline float square(float x) { return x * x; }
inline float smax(float a, float b, float k) { float h = max(k - abs(a - b), 0.0) / k; return max(a, b) + h * h * k * 0.25; }

struct Cloud {
    float2 at; float size;   // its middle and its radius
    float seed;
    float open;              // how far it has unfolded: more makes finer billows
    float old;               // 0 dense with crisp edges … 1 only a veil
    float rays;              // how much it still shoots outwards, 0…1
    float tilt;
    half3 one, two; float2 seam;  // its two colours, and the way from one to the other. The flower changes from the middle to its tips
    float heart;             // light from inside
    half3 other;             // the light that comes back from the other side
    float seep;              // how far the second colour has drifted in, 0 half and half
    float2 wind;             // where its veil is blown to
    bool fine;               // small billows as well
};

/// The flower has a version of its own (FLOWER: six petals and a golden ring inside them), because its sums would slow down every other cloud.
/// Powder at p: a dense heart, a few large billows with smaller ones on their crests, lit from one side, grain at the edge, and a veil that blows off.
template <bool FLOWER> float4 cloud(float2 p, Cloud k, float2 sun, constant Frame &f, texture2d<float> noise) {
    float2 q = (p - k.at) / k.size, blown = q - k.wind * 0.30; float rr = dot(q, q);
    float out = dot(blown, blown); if (out > 1.45 && rr > 1.75) return 0;
    float fade = smoothstep(1.0, 0.82, k.old); if (fade <= 0) return 0;
    float r = sqrt(rr) + 1e-4; float2 to = sun - k.at, L = normalize(to), o = hash22(float2(k.seed, 3.7));
    float2x2 roll = turn(k.tilt); q = roll * q; L = roll * L; float2 way = q / r, side = float2(-L.y, L.x);

    // Its outline: fingers for a cloud, petals for the flower, whose angle is taken once and then moved in small steps.
    float fingers = look(way * 0.13 + o, noise).r, reach = 0.56 + (0.62 + 0.25 * k.rays) * fingers, angle = FLOWER ? atan2(q.y, q.x) * 6 + (fingers - 0.5) * 1.6 : 0, ring = 1;
    auto dome = [&](float2 step) {
        float w = reach; float2 s = q + step;
        if (FLOWER) { float c = 0.5 + 0.5 * ring * cos(angle + 6 * (q.x * step.y - q.y * step.x) / (rr + 0.02)); w = (0.48 + 0.54 * sqrt(c) * (1.4 - 0.4 * c) + 0.42 * (fingers - 0.5)) * (ring > 0 ? 1.0 : 0.58); }
        return 1 - dot(s, s) / (w * w);
    };
    float H0 = dome(0), inner = 0;
    float airy = FLOWER ? 1 - rr / 0.80 : 1 - dot(q - roll * k.wind * 0.45, q - roll * k.wind * 0.45) / 0.80;

    // Tight early-out; bodyBound smoothly hits 0 at this exact H0 threshold so switching veil/body never pops.
    float air = smoothstep(0.80, 0.40, k.old), eaten = 0.95 * k.old * k.old + 0.35 * k.old;
    float cutH = eaten - (FLOWER ? 1.35 : 0.95);
    if (air <= 0 || out > 1.45 ? H0 < cutH : max(H0, airy) < -1.9) return 0;

    // Billows. Drawn out along the way they fly, and bent by slow air.
    float4 bent = look(q * 0.10 + o + float2(0, k.open * 0.010), noise); float2 w = bent.rg - float2(0.5, 0.62);
    float grow = (0.85 + 0.12 * k.open) * sqrt(k.size / 0.16 + 0.15) * (FLOWER ? 1.35 : 1.0);
    float2 v = q * mix(1.0, 0.62 / (0.42 + r * 0.75), 0.5 * k.rays) * grow + w * 0.70;
    float high = 0, high0 = 0, fine = bent.a; float2 slope = 0;
    const float3 scale = float3(0.085, 0.27, 0.86), much = float3(1.55, 0.62, 0.24), firm = float3(1.0, 0.85, 0.42);
    // Where there's only veil (bodyBound == 0), the large billow is enough.
    bool thin = air > 0 && H0 < cutH && (!FLOWER || r > 0.82); int octaves = thin ? 1 : k.fine ? 3 : 2;
    for (int i = 0; i < octaves; i++) {
        float2x2 m = turned_by[i]; float2 at = m * v * scale[i] + o + i * 0.31; const float e = 0.014;
        // Small ones sit on the crests of the large ones. What lies between stays smooth and dark, so no two places look the same.
        float4 n = look(at, noise); float a = n.b * n.b * 0.62 + (1 - n.r) * 0.38, busy = much[i] * (FLOWER ? (i == 0 ? 0.75 : 1.45) : 0.25 + 1.35 * n.g * n.g) * (i == 0 ? 1.0 : FLOWER ? 0.6 + 0.6 * n.r : 0.25 + 1.05 * smoothstep(-0.35, 0.30, high));
        high += busy * (0.375 - a);
        if (i == 0) high0 = high;
        fine = n.a;
        if (thin) break;
        if (i == 0 && f.view.w > 0.55) {
            float4 b = look(at + m * L * e, noise);
            slope.x += busy * firm[0] * (b.b * b.b * 0.62 + (1 - b.r) * 0.38 - a) * scale[0] * grow / e;
        }
    }
    if (FLOWER) {
        high = high * 0.85 + 0.10;
        high0 = high0 * 0.85 + 0.10;
        if (r < 0.82) {
            ring = -1; float H1 = dome(0);
            inner = smoothstep(0.14 + 1.2 * k.old * k.old, 0.30 + 1.2 * k.old * k.old, H1 + high * 1.45 + (fine - 0.5) * 0.45) * smoothstep(0.82, 0.58, r);
            H0 = mix(H0, H1, inner);
            ring = inner > 0.5 ? -1 : 1;
        }
    }
    float H = H0 + high;
    float mixes = FLOWER ? smoothstep(0.56, 0.94, r + w.x * 0.5 + (fine - 0.5) * 0.30) : smoothstep(-0.07, 0.07, dot(roll * k.seam, q) + w.x * 1.1 + high * 0.2 + k.seep + (fine - 0.5) * 0.12);
    half3 colour = mix(k.one, k.two, half(mixes));
    if (inner > 0) colour = mix(colour, mix(half3(1.0h, 0.62h, 0.08h), half3(1.0h, 0.34h, 0.04h), half(smoothstep(0.32, 0.66, r + (fine - 0.5) * 0.2))), half(inner));
    const half3 warm = half3(1.0h, 0.70h, 0.34h); half3 light = half3(sunlight(length(to))), rose = colour * half3(1.0h, 0.58h, 0.62h) + half3(0.10h, 0.02h, 0.03h);

    // The veil lets the light through. Uses high0 and bent.a consistently so the thin/thick boundary is 100% continuous.
    float inside = k.heart * exp(-rr * 2.6);
    float veil = 0;
    if (air > 0 && out < 1.45) {
        float combed = bent.b;
        if (f.view.w > 0.55) {
            float2 drift = FLOWER ? way : normalize(roll * k.wind);
            combed = look(float2(dot(q, drift) * 0.10, dot(q, float2(-drift.y, drift.x)) * 0.42) + o, noise).r;
        }
        veil = 0.36 * smoothstep(-1.3, 0.6, airy + 0.5 * high0 + (combed - 0.5) * 2.4 + (bent.a - 0.5) * 0.7) * smoothstep(-1.9, -0.9, airy) * smoothstep(1.45, 0.90, out) * air;
    }
    half3 dust = rose * light * half(0.10 + 0.50 * square(saturate(0.5 + 0.5 * dot(q, L)))) + colour * k.other * 0.08h + mix(colour, warm, 0.3h) * half(inside * 0.7);
    if (thin) return float4(float3(dust), 1) * (veil * fade);
    if (inner > 0) k.other = mix(k.other, k.other * half3(0.8h, 0.35h, 0.25h) + half3(0.12h, 0.03h, 0.03h), half(inner));

    // Which way the powder faces, and what stands in the way of the light. Relief softens inside the heart so clouds feel airy, not clay.
    float rimSoft = mix(0.28, 0.42, smoothstep(0.25, 0.95, r));
    slope += (H0 - float2(dome(L * 0.04), dome(side * 0.04))) * 22; slope *= rimSoft / sqrt(max(H, 0.0) + 0.22);
    float up = 1 / sqrt(1 + dot(slope, slope)), lit = saturate(((slope.x * 0.85 + 0.44) * up + 0.26) / 1.26); lit *= lit;
    float shadow = 0.65;
    if (f.view.w > 0.55) { float a = look((v + L * 0.42 * grow) * scale.x + o, noise).b; shadow = smoothstep(0.85, -0.65, dome(L * 0.50) + much.x * (0.30 - a * a) - H); }
    float crease = smoothstep(-0.65, 0.55, high), back = square(saturate((0.20 - slope.x * 0.80 + slope.y * 0.35) * up));

    // Powder is grain. It frays the edge as the cloud thins out, on the side the wind blows to, and at the tips of the petals.
    float frays = saturate(k.old + (FLOWER ? (inner > 0.5 ? 0.22 * smoothstep(0.36, 0.64, r) : 0.36 * smoothstep(0.62, 1.0, r)) : 0.30 * saturate(dot(q, roll * k.wind))));
    float bodyBound = smoothstep(cutH, cutH + 0.28, H0) * smoothstep(1.75, 1.32, rr);
    float body = smoothstep(0.0, mix(0.16, 1.0, frays), H - 0.95 * frays * frays - 0.35 * frays + (fine - 0.5) * mix(0.16, 0.55, frays)) * bodyBound;
    half3 c = half3(shade(float3(colour))) * half(0.18 + 0.34 * crease) + colour * light * half(lit * mix(0.28, 1.0, shadow) * mix(0.62, 1.0, crease));
    // Golden sun grazing every left edge, plus a second coloured light answering from the other side.
    float sunSide = square(saturate(0.52 + 0.55 * dot(way, L))), rimGlow = exp(-max(0.0, H) * 2.2);
    c += (mix(colour, warm, 0.55h) * half(0.46 * sunSide) + rose * half(0.06 + 0.32 * sunSide)) * light * half(rimGlow);
    c += (0.70h * colour + 0.08h) * k.other * half(back * (0.25 + 0.65 * crease));
    // Light from inside comes out of the cracks, and where two colours meet they glow.
    c += mix(colour, warm, 0.3h) * half(inside * (0.35 + 1.4 * (1 - crease)));
    c += (k.one + k.two + warm * 0.3h) * light * half(mixes * (1 - mixes) * 0.55 * step(0.001, dot(k.seam, k.seam)));
    c *= half(0.84 + 0.32 * fine);
    // Mica in the powder (smooth fade at both body and k.old bounds so glints never pop).
    if (body > 0.05 && k.old < 0.45 && f.view.w > 0.55) {
        float gFade = smoothstep(0.05, 0.25, body) * smoothstep(0.45, 0.34, k.old);
        float2 g = glint(q * k.size, 95, 0.16, k.open * 3 + k.tilt * 5 + f.time.x * 0.35 + slope.x * 0.25, f);
        c += half(g.x * 2.6 * gFade) * mix(colour, half3(1.0h, 0.86h, 0.62h), 0.6h) * (light * half(lit) + half(inside + 0.10));
    }
    return float4(max(0.0, float3(c * half(body) + dust * half(veil * (1 - body)))), saturate(body + veil * (1 - body))) * fade;
}

/// Dust that flies too fast to see: streaks from one side of the picture, all from one place. They're there for a quarter of a second, then the flower opens.
float4 streaks(float2 p, float left, float s, float side, float3 colour, float2 sun, texture2d<float> noise) {
    float2 d = p - float2(left * (side + 0.13), -0.01); d.x *= -left; if (d.x < 0.02) return 0;
    float far = length(d), a = d.y / d.x - 0.16; if (abs(a) > 0.62) return 0;
    float lines = look(float2(a * 0.62 + left * 0.21, far * 0.05), noise).r * 0.55 + look(float2(a * 2.3 + 0.4, far * 0.16 + left * 0.3), noise).r * 0.45, fine = look(float2(a * 9, far * 1.6), noise).a;
    float front = 0.66 * smoothstep(0.0, 0.26, s) * (0.45 + 1.10 * lines), tail = 0.75 * smoothstep(0.10, 0.36, s);
    float dense = smoothstep(front, front * 0.52, far) * smoothstep(tail - 0.20, tail + 0.06, far) * smoothstep(0.62, 0.15, abs(a)) * smoothstep(0.36, 0.62, lines + (fine - 0.5) * 0.22);
    float3 light = sunlight(length(p - sun));
    return float4(max(0.0, (shade(colour) * 0.4 + colour * light * (0.45 + 0.75 * smoothstep(0.4, 0.75, lines))) * (0.8 + 0.4 * fine)), 1) * dense * smoothstep(0.0, 0.09, s) * smoothstep(0.42, 0.24, s);
}

/// Single grains that fly ahead of a cloud, in streams. Some are mica and flash as they tumble.
float3 grains(float2 p, Cloud k, float s, float2 sun, constant Frame &f, texture2d<float> noise) {
    float2 q = (p - k.at) / k.size; float rr = dot(q, q);
    if (rr > 3.0 || rr < 0.35) return 0;
    float r = sqrt(rr); float2 way = q / r; float3 c = 0; float px = 2 * f.view.y, fast = 4 * exp(-s * 9);
    float stream = look(way * 0.30 + k.seed * 0.137, noise).r, share = smoothstep(0.30, 0.75, stream) * smoothstep(1.72, 0.8, r); if (share <= 0) return 0;
    for (int n = f.view.w > 0.55 ? 0 : 1; n < 2; n++) {
        float cells = n == 0 ? 7 : 15; float2 g = turn(0.5 + n) * q * cells; g.x += hash11(floor(g.y) + k.seed) * 7; float2 i = floor(g); float3 h = hash23(i + k.seed * 17 + n * 31);  // every row starts somewhere else
        if (h.z > share * (n == 0 ? 0.35 : 0.62)) continue;
        float2 d = (g - i - 0.5 - (h.xy - 0.5) * 0.6) * turn(0.5 + n) / cells * k.size; float along = dot(d, way) / (1 + fast), off = d.x * way.y - d.y * way.x;
        float size = px * (n == 0 ? 0.7 + 0.9 * h.x * h.x * h.x : 0.55), tumble = h.y > 0.62 ? pow(0.5 + 0.5 * sin(f.time.x * (3 + 5 * h.x) + h.y * 60), 8.0) : 0;
        c += (mix(float3(k.one), float3(k.two), step(0.0, dot(k.seam, q) + (h.y - 0.5) * 0.4)) * (0.35 + 0.9 * h.y * h.y) + tumble * float3(1.0, 0.85, 0.6) * 2.2) * exp(-(along * along + off * off) / (size * size)) * smoothstep(0.5, 0.38, max(abs(g.x - i.x - 0.5), abs(g.y - i.y - 0.5)));
    }
    float2 to = sun - k.at;
    return max(0.0, c * smoothstep(1.7, 1.0, s) * (sunlight(length(to)) * (0.5 + 0.6 * saturate(0.5 + 0.5 * dot(way, normalize(to)))) + k.heart * gold * 0.5));
}

// MARK: - Petals

/// A marigold petal, turning. Narrow where it was held, wide and ruffled at the other end. blur is how far out of focus it is.
float4 petal(float2 p, float2 at, float size, float3 turnsBy, float seed, float blur, float2 sun, constant Frame &f) {
    float2 q = (p - at) / size;
    if (dot(q, q) > 2.2) return 0;
    q = turn(turnsBy.x) * q;
    float c1 = cos(turnsBy.y), s1 = sin(turnsBy.y), thin = max(0.10, abs(c1));
    float curl = 0.35 * s1 + 0.12 * sin(seed * 9);
    q.x += curl * (q.y * q.y - 0.2); q.x /= thin;
    float y = q.y * 0.5 + 0.5, ruffle = (0.050 * sin(clamp(q.x, -1.0, 1.0) * 5 + seed * 20) + 0.016 * sin(q.x * 11 + seed * 7)) * thin;
    float width = 0.80 * pow(saturate(y * 1.05), 0.60) * sqrt(saturate((1.0 + ruffle - y) * 3.0)) + 0.03;
    float d = (width - abs(q.x)) * thin, tip = min(d, min(1.0 + ruffle - y, y + 0.02) * 1.4), soft = max(blur, 2.2 * f.view.y / size);
    float a = smoothstep(-soft, soft, tip);
    if (a <= 0) return 0;
    float2 L = normalize(sun - at); L = turn(turnsBy.x) * L;
    // Folds along the petal, and smooth two-sided translucency as it tumbles through edge-on (no sign(c1) flip jump).
    float smoothSide = c1 / sqrt(c1 * c1 + 0.08);
    float fold = 0.5 + 0.5 * sin(q.x * 9 + 1.5 * sin(q.y * 2 + seed * 5)), face = saturate(0.45 + 0.55 * (L.x * s1 * smoothSide + 0.5 * abs(c1)) + 0.35 * q.x * L.x);
    float bright = (0.30 + 0.58 * face) * (0.80 + 0.28 * fold * (1 - saturate(blur * 3))) * mix(0.55, 1.0, smoothstep(0.0, 0.6, y));
    // In the shadow orange turns red, not brown.
    float3 c = mix(float3(0.95, 0.13, 0.010), mix(float3(1.0, 0.33, 0.012), float3(1.0, 0.56, 0.05), y), smoothstep(0.12, 0.55, bright)) * bright * 1.10;
    return float4(max(0.0, c), 1) * a;
}
/// How far petals have turned: a push on every clap, then they glide.
inline float pushed(constant Frame &f) { float x = (f.beat.y - 1) * 0.5, n = floor(x); x -= n; return (n + (1 - exp(-2.6 * x)) / (1 - exp(-2.6))) * 0.3926991; }

// MARK: - Behind the dancer

/// Small warm lights, far away, that drift and breathe. Every beat a smooth wave of light goes through them.
float3 lights(float2 p, float2 middle, float3 colA, float3 colC, constant Frame &f) {
    float3 c = 0;
    for (int n = 0; n < (f.view.w > 0.55 ? 2 : 1); n++) {
        float2 q = layer(p, 12 + n * 22, f) - float2(0.004, 0.0075 / (1 + n)) * f.time.z; float cells = 8.0 + n * 7.0; float2 g = q * cells + n * 7.3, i = floor(g); float3 h = hash23(i + n * 19 + 3), e = hash23(i + 71);
        if (h.z > 0.40) continue;
        float2 o = g - i - 0.5 - (h.xy - 0.5) * 0.5; float d = length(o) / cells, r = (0.0030 - 0.0007 * n) * (0.5 + 1.0 * e.x * e.x);
        float away = length((i + 0.5 - n * 7.3) / cells - middle), phase = fract(f.beat.x - away * 0.9);
        // C1-smooth beat ripple across the wrap so off-beat lights never jump between frames.
        float sw = sin(3.14159265 * phase), ripple = sw * sw * exp(-phase * 2.8) * 3.2;
        float shine = (0.55 + 0.30 * sin(f.time.x * (0.6 + e.y) + e.z * 40) + 0.8 * ripple * f.mood.x) * (1 - 0.5 * f.mood.w);
        float3 hue = e.y < 0.70 ? mix(float3(1.0, 0.50, 0.14), float3(1.0, 0.72, 0.36), e.z) : e.y < 0.85 ? colC * 1.4 + 0.05 : colA * 1.2 + 0.05;
        c += hue * shine * (exp(-d * d / (r * r)) * 1.9 + exp(-d / r * 0.75) * 0.16) * smoothstep(0.5, 0.25, length(o));
    }
    return c;
}

float4 back(float2 p, constant Frame &f, texture2d<float> noise) {
    float side = f.view.x * 0.5, tempo = max(0.5, f.beat.w), t = f.time.x, up = lift(f), energy = f.mood.x, hush = f.mood.w, since = dropped(f);
    // The same as layer(p, depth, f), with the turning done once.
    float2x2 rolls = turn(f.eye.z); float2 here = rolls * p, eye = rolls * f.eye.xy; auto at = [&](float depth) { return here + eye / depth; };
    float2 sun = lamp(f); bool full = f.view.w > 0.55;
    float3 c = 0; float open = 1;
    Key now = key(f.beat.y, f), before = key(f.beat.y - 6, f); float turned = handed(f);
    // In the middle of everybody.
    float2 middle = float2(f.dancer.x, f.dancer.y + 0.05); if (f.people.x > 1.5) { float2 sum = 0; for (int i = 0; i < 4; i++) sum += float2(f.heads[i].x, 1) * f.heads[i].w; middle.x = sum.x / max(0.01, sum.y); }
    float3 answer = mix(float3(before.d), float3(now.d), turned) * (0.75 + 0.35 * f.sound.y);
    // Soft, wide framing pocket around every active head so bright powder never washes out faces while staying rich and natural (no muddy brown).
    float skull = headDist(p, f);
    float faceCalm = mix(mix(0.46, 0.26, f.view.z), 1.0, smoothstep(0.60, 3.3, skull));
    float burstCalm = mix(mix(0.58, 0.34, f.view.z), 1.0, smoothstep(0.65, 3.3, skull));

    // Petals between the clouds.
    float push = pushed(f);
    for (int i = 0; i < (full ? 5 : 2); i++) {
        float3 h = hash23(float2(i * 7 + 3, 41)); float deep = 1.6 + 3.5 * h.z, size = 0.040 / deep;
        float2 place = (fract(h.xy + float2(0.0045, 0.0032) * f.time.z * (1.4 - h.z) * (i & 1 ? 1.0 : -1.0)) * 2 - 1) * float2(side + 0.09, 0.62), q = at(deep) - float2(0, up * 2 / deep), o = q - place;
        if (dot(o, o) > 2.2 * size * size) continue;
        float3 g = hash23(float2(i, 77));
        float4 k = petal(q, place, size, float3(g.z * 6.28 + push * (g.x - 0.5) * 2 + 0.05 * t, g.x * 6.28 + push * (0.6 + g.y) + 0.12 * t, 0), g.y, 0.03 + 0.05 * g.x, sun, f);
        c += k.rgb * open; open *= 1 - k.a;
    }

    // The drop: dust shoots in from both sides.
    if (since >= 0 && since < 0.42) {
        Key born = key(f.beat.y - since * tempo, f); float2 q = at(4);
        for (int i = 0; i < 2; i++) { float4 m = streaks(q, i == 0 ? -1 : 1, since, side, i == 0 ? float3(born.b) : float3(born.a), sun, noise); c += m.rgb * open * burstCalm; open *= 1 - m.a * burstCalm; }
    }

    // All the clouds, front to back, until nothing shows behind them: the bursts, the flower of the drop, and two great ones far away.
    float3 spray = 0; float latest = floor((f.beat.y - 1) * 0.5), beats_since = since * tempo; int many = full ? 3 : 2, all = many + (full ? 2 : 1);
    for (int i = 0; i < all && open > 0.04; i++) {
        if (i == many && since > 0.12 && f.mood.z > 0) {
            // A cloud from each side has met behind the shoulders. Saffron leads the flower with magenta & emerald at its tips.
            float late = since - 0.12; Cloud k; k.at = middle - float2(0, 0.050); k.size = 0.43 * (0.42 * flown(late) + 0.62 * (1 - exp(-late * 5.5)));
            float2 q = at(4) - float2(0, up), o = q - k.at;
            if (beats_since < 5.8 && dot(o, o) < 3.0 * k.size * k.size) {
                Key born = key(f.beat.y - beats_since, f); float dim = smoothstep(5.8, 4.4, beats_since);
                k.old = 0.95 * smoothstep(1.8, 5.6, beats_since); k.seed = 90 + floor(f.time.w * 50); k.open = 2.2 + flown(late); k.rays = 0.3 + 0.7 * exp(-late * 2); k.tilt = 0.10 * flown(late);
                k.one = half3(float3(born.b)); k.two = half3(mix(float3(born.a), float3(born.c), 0.35));
                k.seam = 0; k.seep = 0; k.wind = 0; k.fine = full; k.other = half3(float3(born.c) * 0.85);
                k.heart = (0.95 * smoothstep(0.0, 0.07, late) * exp(-late * 1.8) + 0.18 * exp(-late * 0.4) * (0.6 + 0.4 * f.sound.x)) * burstCalm;
                if (full && late < 1.7) spray += grains(q, k, late, sun, f, noise) * open * dim * burstCalm;
                float4 m = cloud<true>(q, k, sun, f, noise) * dim; m.rgb *= burstCalm;
                c += m.rgb * open; open *= 1 - m.a; if (open < 0.04) break;
            }
        }
        Cloud k; k.seep = 0; k.seam = 0; k.other = half3(answer); float2 q; float s = 0, dim = 1; int n = i;
        if (n < many) {
            // Bursts on beats two and four. Each is lit from inside when it goes off.
            float born = latest - n, beats = f.beat.y - 1 - 2 * born, id = born < 0 ? born + 512 : born; bool isLeft = fract(id * 0.5) < 0.25; s = beats / tempo;
            // The drop blows away what was there before.
            float gone = since >= 0 && s > since ? smoothstep(0.0, 0.32, since) : 0; k.old = saturate(beats / (many * 2)) + 0.9 * gone; if (k.old >= 1) continue;
            float3 h = hash23(float2(id, 5.1)), g = hash23(float2(id, 23.7)); float left = isLeft ? -1 : 1, deep = 2.2 + 2.2 * h.z, far = flown(s);
            float strong = (0.45 + 0.70 * energy) * (0.75 + 0.45 * g.x) * mix(isLeft ? 0.6 : 1.0, 1.0, smoothstep(0.2, 0.6, energy)) * (1 + 0.35 * gone) * (1 - hush * (0.10 + 0.9 * smoothstep(1.2, 0.2, s)));
            k.size = 0.165 * strong * max(0.03, far); if (k.size < 0.004) continue;
            k.at = float2(left * (0.150 + 0.075 * h.x + 0.07 * gone) * side / 0.28, (left > 0 ? 0.06 : -0.04) + 0.36 * h.y) + float2(left * 0.020, 0.016) * far + float2(0, up * 3 / deep);
            q = at(deep); float2 o = q - k.at; float reach = 3.0 * k.size * k.size + 0.004, off = dot(o, o); if (off > reach) continue;
            k.seed = id; k.open = far * 1.6; k.rays = exp(-s * 2.2); k.tilt = (g.y - 0.5) * 0.7 * far; k.fine = false; k.wind = float2(0.85, 0.52) * (0.4 + 0.6 * smoothstep(0.1, 1.5, s));
            // Two leaders (saffron + magenta), and every third or fourth burst is emerald/answer.
            Key then = key(f.beat.y - beats, f); float turn_ = fract(id * 0.2857143 + 0.1);
            k.one = half3(turn_ < 0.28 ? (isLeft ? float3(then.c) : float3(then.d)) : isLeft ? float3(then.b) : float3(then.a)); k.two = half3(g.z > 0.62 ? (isLeft ? float3(then.a) : float3(then.b)) : float3(k.one)); if (g.z > 0.62) k.seam = turn(g.y * 6.28) * float2(0.9, 0);
            k.heart = (0.15 + 1.25 * energy) * smoothstep(0.0, 0.06, s) * exp(-s * 2.6) + 0.10 * f.sound.x * energy;
            dim = smoothstep(0.0, 0.035, s) * burstCalm;
            // Its light falls on the dust around it.
            float halo = 1 - off / reach; spray += mix(float3(k.one), gold, 0.25) * k.heart * 0.12 * halo * halo * (0.3 + 0.7 * open) * dim;
        } else {
            // They hang there all the time, larger when the song is. They're far, so there's dark air in front of them, and the next colour drifts into them.
            // The drop blows them away too, and they unfold again when the flower has gone.
            float away = since >= 0 ? smoothstep(0.0, 0.40, since) * smoothstep(6.9, 5.1, beats_since) : 0; k.old = mix(0.62, 0.36, energy) + 0.7 * away; if (k.old >= 1) continue;
            int j = n - many; float left = j == 0 ? -1 : 1;
            q = at(9 + 4 * j); k.seed = 40 + j * 3 + floor(f.time.w * 20); k.size = (j == 0 ? 0.24 : 0.21) * (0.70 + 0.42 * energy + 0.02 * f.sound.x) * (1 - 0.12 * hush);
            k.at = float2(left * (side - 0.03), j == 0 ? 0.33 : 0.20) + float2(0, up * 0.35); k.open = 1; k.rays = 0; k.tilt = 0.10 * sin(f.time.z * 0.05 + j * 2); k.wind = float2(0.70, 0.40); k.fine = false;
            k.one = half3(j == 0 ? float3(before.d) : float3(before.c)); k.two = half3(j == 0 ? float3(now.d) : float3(now.c)); k.seam = float2(-0.8 * left, 0.3); k.seep = turned * 4 - 2; k.other = half3(j == 0 ? mix(float3(before.c), float3(now.c), turned) : mix(float3(before.b), float3(now.b), turned)); k.heart = 0.10 + 0.25 * f.sound.x * energy; dim = 0.60 * burstCalm;
        }
        if (full && n == 0 && s < 1.7) spray += grains(q, k, s, sun, f, noise) * open * burstCalm;
        float4 m = cloud<false>(q, k, sun, f, noise); m.rgb *= dim;
        c += m.rgb * open; open *= 1 - m.a;
    }

    // Dunes of powder below, as if everything that ever flew had come to rest there. Four of them, from near to far, each with one hue, a crest, a side in the light and a side in the shade.
    float hz = f.veil.z - 0.012; float3 ring = wave(length((p - middle) * float2(1, here.y < hz ? 1.6 : 1.0)), since, f);
    if (here.y < hz + 0.05 && open > 0.02) {
        const float4 deeps = float4(1.7, 2.8, 5.0, 9.0), lows = float4(0.235, 0.115, 0.045, 0.006), highs = float4(0.046, 0.030, 0.014, 0.007), waves = float4(4.2, 6.1, 10.5, 19.0);
        // Everybody's shadow falls away from the light.
        float stands = 1; int feet = f.dancer.w > 0 ? clamp(int(f.people.x + 0.5), 1, 4) : 0;
        for (int i = 0; i < feet; i++) {
            float4 two = i == 0 ? f.feet : f.steps[i]; float2 foot = p - float2((two.x + two.z) * 0.5, i == 0 ? f.veil.w : min(two.y, two.w) - 0.02); float along = clamp(foot.x, 0.0, 0.22); foot.x -= along;
            stands *= 1 - 0.75 * exp(-dot(foot * float2(1, 3.0), foot * float2(1, 3.0)) / square(0.045 + along * 0.12)) * (1 - along * 3.5);
        }
        int duneCount = full ? 4 : 3;
        for (int i = 0; i < duneCount; i++) {
            float2 g = at(deeps[i]); float phase = f.time.w * 40 + i * 2.4, x = g.x * waves[i] + phase, base = hz - lows[i];
            float crest = base + highs[i] * (sin(x) + 0.35 * sin(x * 2.3 + 1.0)), down = crest - g.y; if (down < -f.view.y) continue;
            float cover = smoothstep(-f.view.y, f.view.y, down); down = max(0.0, down);
            // The line between light and shade starts at the crest and winds smoothly down the slope (no vertical edges on far dunes).
            float4 n = look(float2(g.x * 0.9 * deeps[i] * 0.35 + 0.3 * i, g.y * 2.2) + f.time.w, noise);
            float fine = (full || i < 2) ? look(g * (5.5 + i * 2) + i * 0.3, noise).a : n.a;
            float y = x - down * (waves[i] * 1.15 + 6.5) + (n.r - 0.5) * 1.4, slope = cos(y) + 0.75 * cos(y * 2.3 + 1.0), lit = smoothstep(-0.90, 1.25, slope + (n.g - 0.62) * 1.35);
            float far = g.x - sun.x, d = length(float2(far, (hz - g.y) * 0.8)); float3 light = sunlight(d);
            // The new colour blows over it from the light, grain by grain, and a little of the other powders was sprinkled on.
            Key own = pick(before, now, turned * 1.75 > d * 0.9 + n.r * 0.35 + fine * 0.30);
            float3 tone = i == 0 ? float3(own.b) : i == 1 ? float3(own.a) : i == 2 ? float3(own.c) : float3(own.d), other = i == 0 ? float3(own.a) : i == 1 ? float3(own.d) : i == 2 ? float3(own.b) : float3(own.a);
            tone = mix(tone, other, smoothstep(0.66, 0.74, n.r + (fine - 0.5) * 0.35));
            float3 sand = (shade(tone) * 0.20 + tone * light * lit * 0.62 + tone * answer * 0.10 * (1 - lit)) * (0.66 + 0.68 * fine);
            sand += tone * light * exp(-down * 90) * (0.10 + 0.5 * lit);
            if (full) sand += glint(g * float2(1, 1.7), 58, 0.10, f.eye.x * 9 + t * 0.30, f).x * float3(1.0, 0.85, 0.6) * (light * lit + 0.08) * 1.4;
            sand += (tone * 1.2 + 0.04) * ring * (0.25 + lit) * (i == 0 ? 0.15 : 0.30); sand *= smoothstep(0.55, 0.08, down);
            sand *= stands;
            // Air between them, thicker the further away.
            float3 mist = mix(float3(0.034, 0.008, 0.066), float3(1.0, 0.34, 0.14) * 0.40, exp(-far * 4.6));
            c += mix(sand, mist, saturate(0.14 * i + (i > 0 ? 0.40 * smoothstep(0.0, 0.16 / (i + 1), down) : 0.0))) * open * cover; open *= 1 - cover;
            if (open < 0.02) break;
        }
    }

    // The sky: deep blue above, violet, and rose where the light is.
    if (open > 0.02) {
        float2 q = at(300), to = q - sun; float d = length(to), high = q.y - hz;
        float4 n = look(q * float2(0.42, 0.50) + float2(t * 0.0011, 0.3) + f.time.w, noise), m = full ? look(turned_by[1] * q * 1.05 + n.r * 0.25 + 0.5, noise) : n;
        float haze = smoothstep(0.38, 0.95, n.r * 0.65 + m.r * 0.35);
        float3 sky = mix(float3(0.020, 0.005, 0.046), float3(0.0025, 0.004, 0.022), smoothstep(0.0, 0.55, high)) * (0.7 + 0.6 * haze) + mix(mix(float3(before.d), float3(now.d), turned), mix(float3(before.b), float3(now.b), turned), exp(-d * 2.5)) * haze * (0.016 + 0.13 * exp(-d * 4.0));
        float2 star = hash23(floor(q * 58) + 17.0).z < 0.41 ? stars(q, 58, 0.12, f.view.y, t) : float2(0); sky += star.x * starlight(star.y) * 1.8 * (1 - 0.8 * haze) * smoothstep(0.05, 0.5, d);
        sky += float3(1.0, 0.62, 0.24) * 5.0 * exp(-d * d * 1500) + float3(1.0, 0.36, 0.07) * (1.10 * exp(-d * 15)) + float3(1.0, 0.22, 0.20) * 0.10 * exp(-d * 5.0) + float3(0.35, 0.06, 0.60) * 0.045 * exp(-d * 2.2);
        sky += lights(p, middle, mix(float3(before.b), float3(now.b), turned), mix(float3(before.c), float3(now.c), turned), f) * (1 - 0.3 * haze) + ring * 0.14 * faceCalm;
        c += sky * open;
    }
    c += (c * ring * 1.35 + spray) * faceCalm;
    // The low light stands in the dust as beams, and changes its colour on the way.
    float2 e = p - sun; float d = length(e), a = atan2(e.y, e.x);
    float beam = look(float2(a * 0.42 + 0.03 * sin(t * 0.13), t * 0.006 + 0.2), noise).r * (full ? look(float2(a * 1.1 - t * 0.004, 0.7), noise).r : 0.5);
    c += mix(mix(float3(1.0, 0.42, 0.10), float3(1.0, 0.14, 0.24), smoothstep(0.05, 0.30, d)), float3(0.30, 0.10, 0.95), smoothstep(0.25, 0.65, d)) * (0.09 * exp(-d * 8) + beam * beam * 0.42 * exp(-d * 3.4)) * (0.6 + 0.5 * energy + 0.35 * f.sound.x) * faceCalm;
    c *= (1 - 0.55 * hush) * mix(mix(0.84, 0.52, f.view.z), 1.0, smoothstep(0.55, 2.7, skull));
    return float4(max(0.0, c), 1);
}

// MARK: - Around the dancer

/// Ultra-lean 1-load AABB bitmask per hand using precomputed f.reach (with 2-load fallback if unset), rejecting distant hands before any texture fetch or segment math.
inline uint nearHands(float2 p, constant Frame &f) {
    uint mask = 0; int total = hands(f);
    for (int h = 0; h < total; h++) {
        float4 box = f.reach[h];
        if (any(box != 0)) {
            if (box.z < box.x || any(p < box.xy - 0.115) || any(p > box.zw + 0.115)) continue;
            mask |= (1u << h);
            continue;
        }
        constant float4 *at = f.trail + h * 16;
        float4 s0 = at[0]; if (s0.z < 0) continue;
        float4 s10 = at[10];
        bool has10 = s10.z >= 0;
        float2 end = has10 ? s10.xy : s0.xy;
        float2 mid = (s0.xy + end) * 0.5, ext = abs(s0.xy - end) * 0.5 + (has10 ? 0.115 : 0.145);
        if (all(abs(p - mid) <= ext)) mask |= (1u << h);
    }
    return mask;
}

/// Powder that hangs where hands have been: thin & hot at the hand, billowing softer and tearing as it ages.
/// Uses carry-forward segment loads (3 segments for 1-2 people, 2 segments for 3-4 people or low quality) and zero exp/log.
float3 written(float2 p, uint mask, constant Frame &f) {
    if (mask == 0) return float3(-9, 0, 0);
    float bestAll = -9, share = 0, old = 0, best = 0, which = 0, grain = -1;
    int total = hands(f);
    bool coarse = (f.view.w <= 0.55 || total > 4);
    int step = coarse ? 5 : 4, limit = coarse ? 10 : 12;
    for (int hand = 0; hand < total; hand++) {
        if ((mask & (1u << hand)) == 0) continue;
        constant float4 *at = f.trail + hand * 16;
        float own = 0, handThick = -9;
        float4 a = at[0];
        for (int i = 0; i < limit; i += step) {
            float4 b = at[i + step];
            if (a.z >= 0 && b.z >= 0 && max(a.w, b.w) >= 0.16) {
                float2 v = b.xy - a.xy, o = p - a.xy;
                float t = saturate(dot(o, v) / max(1e-7, dot(v, v))); o -= v * t;
                float far = dot(o, o);
                if (far < 0.0034) {
                    float ago = mix(a.z, b.z, t), fast = smoothstep(0.16, 0.85, mix(a.w, b.w, t)), u = saturate(ago / 1.20);
                    float spread = u / (0.28 + 0.72 * u);
                    float wide = (0.0115 + 0.032 * spread) * (0.50 + 0.50 * fast);
                    float thick = 1.08 - far / (wide * wide) - 1.05 * u * u - 2.0 * (1 - fast);
                    if (thick > -1.55) {
                        handThick = smax(handThick, thick, 0.24);
                        float w = thick + 1.55; w *= w;
                        share += w; own += w; old += w * ago;
                    }
                }
            }
            a = b;
        }
        if (own <= 0) continue;
        bestAll = bestAll < -8 ? handThick : smax(bestAll, handThick, 0.28);
        if (grain < 0) grain = hash21(floor(p * 180));
        own *= (hand & 1 ? 0.55 + 0.90 * grain : 1.45 - 0.90 * grain) * (hand & 2 ? 0.65 + 0.70 * fract(grain * 7.3) : 1.35 - 0.70 * fract(grain * 7.3));
        if (own > best) { best = own; which = hand; }
    }
    return share > 0 ? float3(bestAll, old / share, which) : float3(-9, 0, 0);
}

float4 aura(float d, float2 edge, float2 p, constant Frame &f, texture2d<float> noise) {
    bool full = f.view.w > 0.55;
    float maxD = full ? 0.56 : 0.36;
    if (f.dancer.w < 0.01 || d < -0.012 || d > maxD) return 0;
    float bodyReach = full ? 0.105 : 0.080;
    bool nearBody = d < bodyReach;
    uint mask = nearHands(p, f);
    if (!nearBody && mask == 0) return 0;

    // Slow air bends what hangs in it (skipped at q 0.4 for hot-phone savings).
    float4 airSample = full ? look(p * 0.8 + float2(0.1, 0.012 * f.time.x), noise) : float4(0.5, 0.62, 0.5, 0.5);
    float2 air = airSample.rg - float2(0.5, 0.62);
    float3 w = written(p + air * 0.032, mask, f);
    if (w.x < -1.55 && !nearBody) return 0;

    // Clear air around every head so neither body puff nor hand trails wash out a face.
    float skull = headDist(p, f);
    float clear = smoothstep(1.35, 2.75, skull);
    float2 sun = lamp(f), L = normalize(sun - f.dancer.xy);
    float far = max(0.0, d), px = 2 * f.view.y, tempo = max(0.5, f.beat.w);

    // Powder that shakes off the body on every beat, most from the shoulders, then slower and slower.
    float shoulders = smoothstep(0.0, 0.10, edge.y - f.dancer.y) * (0.45 + 0.4 * f.mood.y), where = max(shoulders, 0.20) * mix(0.05, 1.0, clear);
    float s = f.beat.x / tempo, puff = log(1 + s / 0.025) / 3.2, thick = where * (0.023 + 0.035 * puff * (0.4 + 0.6 * f.mood.x));
    float close = 0.50 - far / max(0.002, thick) - 2.2 * (1 - clear);
    // Keep hand trails gentle over faces and airy during the flower's opening so they dance with the flower instead of forming solid columns.
    float trailCalm = mix(0.16, 1.0, clear) * (1.0 - 0.22 * smoothstep(0.15, 0.75, f.mood.z));
    float trailBase = w.x - 1.6 * (1 - clear);
    float base = max(close, trailBase); if (base < -1.55) return 0;
    float ribbon = smoothstep(-0.85, 0.15, trailBase - close), u = saturate(w.y / 1.20);

    // Billows: 3 fetches at full quality, 1 fetch at quality 0.4.
    float2 v = p + air * 0.095 - float2(0, f.time.z * 0.004);
    float2 at0 = v * 1.15 + 0.2;
    float4 n0 = look(at0, noise);
    float busy0 = 1.25 * (0.20 + 1.45 * n0.r);
    float high = busy0 * (0.30 - n0.b * n0.b);
    float rough = n0.r, fine = n0.a, slope = busy0 * (n0.g - 0.5) * 0.45;
    if (full) {
        float a0 = look(at0 + L * 0.014, noise).b;
        slope = busy0 * (a0 * a0 - n0.b * n0.b);
        float2 at1 = turned_by[1] * v * 3.1 + 0.57;
        float4 n1 = look(at1, noise);
        float busy1 = 0.62 * (0.20 + 1.45 * n1.r);
        high += busy1 * (0.30 - n1.b * n1.b);
        slope += busy1 * (n1.g - 0.5) * 0.35;
        fine = n1.a;
    }

    // Tear the tail of the hand trail cleanly into grains as it ages.
    float tear = u * 0.70 * (1.0 - rough * 0.85);
    float H = mix(base, base * 0.82 - 0.04 - tear, ribbon) + high * mix(0.95, 1.38 - 0.35 * u, ribbon) + (fine - 0.5) * mix(0.32, 0.38 + 0.65 * u, ribbon);
    float fades = mix((1 - 0.55 * f.beat.x) * smoothstep(bodyReach, bodyReach * 0.60, d), smoothstep(1.0, 0.48, u) * trailCalm, ribbon);
    float body = smoothstep(0.0, mix(0.55, mix(0.22, 0.95, u), ribbon), H) * fades;
    float veil = 0.36 * smoothstep(-1.55, 0.55, H) * smoothstep(-1.55, -0.55, base) * fades * mix(where, 1.0, ribbon);
    float sunny = facing(d, edge, p, sun, f), lit = saturate(0.48 + 2.5 * slope) * mix(0.24 + 0.76 * sunny, 1.0, ribbon);

    // A trail starts hot in its hand's colour and walks through the world's hues as it ages. Around the body saffron, magenta & emerald take turns.
    Key now = pick(key(f.beat.y - 6, f), key(f.beat.y, f), handed(f) > fine * 0.98); int hand = int(w.z + 0.5), person = hand / 2; bool alone = f.people.x < 1.5;
    float x = u * 2.5 + (rough - 0.5) * 0.7 + (fine - 0.5) * 0.35, z = p.x - f.dancer.x + (rough - 0.5) * 0.10;
    float flows = smoothstep(0.38, 0.62, airSample.r * 0.7 + airSample.g * 0.3);
    float3 then, around;
    if (alone) {
        bool isLeft = (hand == 0);
        then = mix(mix(isLeft ? float3(now.b) : float3(now.a), float3(now.c), smoothstep(0.72, 0.92, x)), float3(now.d), smoothstep(1.60, 1.82, x));
        around = mix(mix(float3(now.b), float3(now.a), smoothstep(-0.03, 0.03, z)), z < 0 ? float3(now.d) : float3(now.c), flows);
    } else {
        float3 mine = owns(now, person); then = mix(mine, mine * 0.7 + gold * 0.35, 0.6 * smoothstep(1.2, 1.9, x));
        mine = ribbon < 0.95 ? owns(now, whose(edge, f)) : mine; around = mix(mine, mine * 0.55 + gold * 0.40, 0.7 * flows);
    }
    float3 colour = mix(around, then, ribbon); float2 to = sun - p; float3 light = sunlight(length(to));
    float3 c = colour * (mix(0.06, 0.24, ribbon) + light * lit * smoothstep(-0.65, 0.40, high) + float3(now.c) * 0.26 * (1 - lit) * mix(1 - sunny, 0.55, ribbon)) * (0.86 + 0.28 * fine);
    // Hot golden core right at the moving hand, and soft glow between billows.
    float hotTip = ribbon * exp(-w.y * 4.5) * smoothstep(0.28, 0.95, base);
    float ember = mix(0.42 * exp(-f.beat.x * 5) * where, (0.62 * exp(-w.y * 2.8) + 0.14) * (1.20 - 0.70 * smoothstep(-0.5, 0.3, high)), ribbon);
    c += mix(colour, gold, 0.30) * ember + float3(1.0, 0.90, 0.66) * hotTip * 0.95;
    float cover = body * mix(0.88, 0.78, ribbon);
    float4 all = float4(max(0.0, c * cover + mix(colour, gold, 0.20) * (light * 0.56 + ember * 0.45) * veil * (1 - cover)), saturate(cover + veil * (1 - cover)));

    // Grains that fly further, and mica that flashes (at full quality).
    if (full) {
        float there = smoothstep(-1.55, 0.2, base) * fades * mix(where, 1.0, ribbon);
        if (there > 0.04) {
            float gFade = smoothstep(0.04, 0.14, there);
            float2 g = v * 70, i = floor(g); float3 h = hash23(i + 3.0);
            float grainVis = smoothstep(0.55 * there, 0.42 * there, h.z);
            if (grainVis > 0) { float r2 = length(g - i - 0.5 - (h.xy - 0.5) * 0.7) / 70 / (px * (0.50 + 0.5 * h.x)); all.rgb += colour * light * exp(-r2 * r2) * (1 - body) * grainVis * gFade; }
            float2 mica = glint(p - float2(0, f.time.z * 0.004), 135, 0.50 * smoothstep(0.35, 0.75, rough), f.time.x * 0.8 + rough * 2, f);
            all.rgb += mica.x * mix(colour, float3(1.0, 0.88, 0.66), 0.65) * there * gFade * (0.6 + 4.5 * mica.y * mica.y * mica.y);
        }
    }
    float edgeFade = smoothstep(-0.012, 0.0, d) * smoothstep(maxD, maxD - 0.10, d);
    return max(0.0, all) * edgeFade * f.dancer.w * (1 - 0.6 * f.mood.w);
}

// MARK: - In front of the lens

float4 front(float2 p, constant Frame &f, texture2d<float> noise) {
    float side = f.view.x * 0.5, t = f.time.x, push = pushed(f), up = lift(f); float2 sun = lamp(f);
    float4 all = 0; float juju = f.juju.w > 0 ? smoothstep(0.42, 0.62, length(p - f.juju.xy) / f.juju.w) : 1.0;
    float clearFace = smoothstep(1.3, 2.3, headDist(p, f));
    // Petals close to the lens, out of focus.
    int count = f.view.w > 0.55 ? 3 : 2;
    for (int i = 0; i < count; i++) {
        float3 h = hash23(float2(i * 5 + 2, 91)), g = hash23(float2(i, 57));
        float2 at = (fract(h.xy + float2(0.011, 0.008) * f.time.z * (i == 1 ? -1.0 : 1.0)) * 2 - 1) * float2(side + 0.16, 0.66), q = p + f.eye.xy * 1.8 - float2(0, up * 1.6);
        float4 k = petal(q, at, 0.042 + 0.022 * h.z, float3(g.x * 6.28 + push * 0.5, g.y * 6.28 + push + 0.15 * t, 0), g.z, 0.16 + 0.14 * h.z, sun, f);
        all = all + k * (1 - all.a);
    }
    all *= juju * clearFace;
    // Mica right in front of the lens, out of focus: soft discs that flash as they tumble.
    float2 q = p + f.eye.xy * 2.2 - float2(0.020, 0.012) * f.time.z - float2(0, up * 2), g = q * 5.2, i = floor(g); float3 h = hash23(i + 9);
    if (h.z < 0.20 + 0.30 * f.mood.x) {
        float r = 0.0045 + 0.0085 * h.x * h.x, d = length(g - i - 0.5 - (h.xy - 0.5) * 0.6) / 5.2; Key now = key(f.beat.y, f);
        float flash = pow(0.5 + 0.5 * sin(t * (0.8 + 1.6 * h.y) + h.x * 40), 6.0), disc = exp(-d * d * d * d / (r * r * r * r));
        float3 hue = h.y < 0.35 ? float3(now.b) : h.y < 0.6 ? float3(now.a) : h.y < 0.8 ? float3(now.c) : gold; float clear = f.dancer.w * smoothstep(0.02, 0.0, length((p - f.dancer.xy) * float2(1.6, 1)) - f.dancer.z * 0.42);
        all += float4(mix(hue, gold, 0.30) * disc * flash * 0.42 * juju * clearFace * smoothstep(0.5, 0.95, f.veil.x) * (1 - 0.9 * clear) * (1 - all.a), 0);
    }
    return max(0.0, all);
}

} }
SPACE_WORLD(powder)
