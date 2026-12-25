// name: Velvet
// for: soul, R&B, gospel, neo soul
// ground: none
// echoes: 0.18
// colours: #12050F #541634 #D9607E #FFAE6B #FFEAD2
#include "Space.h"

namespace space { namespace velvet {

constant float SLOW = 2 * M_PI_F / 1024;   // a turn of this times a whole number has no seam when time wraps

// MARK: - The beat

/// One sway. It rests at the sides and falls through the middle, as something heavy does.
inline float swing(float a) { float c, s = sincos(a, c), d = 0.44 * s * c; return c * (1 - 0.5 * d * d) + s * d; }   // cos(a - 0.22 sin 2a), for the price of one
/// How wide the sways are: every fourth goes further, the one after it less far. n counts them.
inline float wide(float n) {
    float i = floor(n), now = i - 4 * floor(i / 4), next = now > 2.5 ? 0 : now + 1;
    return mix(now > 2.5 ? 1.35 : now < 0.5 ? 0.75 : 1.0, next > 2.5 ? 1.35 : next < 0.5 ? 0.75 : 1.0, smoothstep(0.0, 1.0, n - i));
}
/// Precomputed frame-invariant hip sway weights so `hips()` costs two swings instead of repeating `wide()` per call.
struct Sway { float a0, a1, w0, w1; };
inline Sway make_sway(constant Frame &f) {
    float n = f.beat.y - 0.08, full = smoothstep(0.20, 0.34, f.mood.x), amp = (0.45 + 0.55 * f.mood.x) * (1 - f.mood.w);
    return { M_PI_F * 0.5 * n, M_PI_F * n, wide(0.5 * n) * (1 - full) * amp, wide(n) * full * amp };
}
inline float hips(thread const Sway &s, float lag) { return swing(s.a0 - lag * 0.7) * s.w0 + swing(s.a1 - lag) * s.w1; }

/// Seconds since the drop.
inline float after(constant Frame &f) { return (1 - f.mood.z) * 8 / max(0.5, f.beat.w); }
/// How far small things are from their place, seen from the dancer: drawn in while the song holds its breath, thrown a little too far by the drop, near ones first.
inline float thrown(constant Frame &f, float late) {
    float x = max(0.0, after(f) - late) / 0.22;
    return (f.mood.z > 0 ? 0.10 * x * exp(1 - x) : 0) - 0.06 * smoothstep(0.80, 1.0, f.mood.w);
}

/// The star stands behind the upper back and draws the edge of the body. At the drop it rises quickly over the shoulder.
struct Light { float2 star; float up, power, ring, breeze, wave, behind, hush; };
inline Light light(float2 p, constant Frame &f) {
    float drop = f.mood.z, since = 1 - drop, time = after(f); Light l;
    l.up = drop > 0 ? smoothstep(0.0, 0.14, since) * smoothstep(1.0, 0.40, since) : 0;
    l.star = p - float2(0.052 + 1.1 * f.eye.x + 0.058 * l.up, 0.085 + 0.155 * l.up);
    // The drop's light leaves the star and travels outwards, 0.9 heights a second. Where it hasn't been yet the breath goes on, behind it the cloth stays bright.
    float far = length(l.star), front = time * 0.9 + 0.03 - far, come = drop > 0 ? smoothstep(-0.02, 0.10, front) : 1, waits = drop > 0 ? smoothstep(0.0, 0.3, time) : 0;
    l.hush = drop > 0 ? max(saturate(f.mood.w + waits) * (1 - come), f.mood.w * smoothstep(0.6, 1.0, time)) : f.mood.w;
    l.power = (0.90 + 0.30 * f.mood.x * (1 - waits * (1 - come))) * (1 - 0.60 * l.hush) + 0.30 * drop * drop * come;
    float ring = (front - 0.04) * 7; l.ring = drop * exp(-ring * ring);
    // Every two bars a breeze goes through the cloth, once out of the light, once from left to right.
    float age = fract((f.beat.y + 4) / 8) * 8, turnOf = fract((f.beat.y + 4) / 16), at = turnOf < 0.5 ? far : p.x + 0.35 + 0.3 * p.y;
    float gust = (at - age * 0.26) * 6.5; l.breeze = exp(-gust * gust) * smoothstep(4.2, 2.2, age) * smoothstep(0.0, 0.5, age) * (0.45 + 0.55 * f.mood.x) * (1 - l.hush);
    // When the light has reached the lowest fold, every hue climbs through the cloth to the highest.
    l.behind = (time - 0.58) * 1.15 - (p.y + 0.5) - 0.05 * sin(p.x * 9); l.wave = drop > 0 ? smoothstep(0.0, 0.10, l.behind) * smoothstep(0.95, 0.55, l.behind) : 0;
    return l;
}

/// Lean star query for `aura` and `front` (skips breeze, wave, and ring).
struct StarLight { float2 star; float power; };
inline StarLight star_light(float2 p, constant Frame &f) {
    float drop = f.mood.z, since = 1 - drop, time = after(f);
    float up = drop > 0 ? smoothstep(0.0, 0.14, since) * smoothstep(1.0, 0.40, since) : 0;
    float2 star = p - float2(0.052 + 1.1 * f.eye.x + 0.058 * up, 0.085 + 0.155 * up);
    float far = length(star), come = drop > 0 ? smoothstep(-0.02, 0.10, time * 0.9 + 0.03 - far) : 1, waits = drop > 0 ? smoothstep(0.0, 0.3, time) : 0;
    float hush = drop > 0 ? max(saturate(f.mood.w + waits) * (1 - come), f.mood.w * smoothstep(0.6, 1.0, time)) : f.mood.w;
    float power = (0.90 + 0.30 * f.mood.x * (1 - waits * (1 - come))) * (1 - 0.60 * hush) + 0.30 * drop * drop * come;
    return { star, power };
}

/// Gentle calm factor around all active faces (1 away from heads, drops smoothly near each face so bloom and colour spill stay clean).
inline float face_calm(float2 p, constant Frame &f, float dip, float radius = 2.8) {
    int count = clamp(int(f.people.x + 0.5), 1, 4);
    float m = 1.0, invR2 = 1.0 / (radius * radius);
    for (int i = 0; i < count; i++) {
        float4 hd = f.heads[i];
        if (hd.w < 0.05 || hd.z < 1e-4) continue;
        float2 o = (p - hd.xy) / hd.z;
        float r2 = dot(o, o);
        if (r2 < radius * radius) {
            float t = saturate(1.0 - r2 * invR2);
            m *= 1.0 - dip * hd.w * t * t;
        }
    }
    return m;
}

/// Where a fast hand has just been the cloth swells within a tenth of a second, catches the light, lets go of its dust and sinks back in half a second.
inline float stirred(float2 p, constant Frame &f) {
    if (f.dancer.w < 0.01) return 0;
    float sum = 0;
    int all = hands(f);
    if (all > 4) {
        // One peak-age sample per hand for 3–4 people: zero reach loads, zero exp(), flat cost.
        const float r2 = 0.0576, invR2 = 1.0 / 0.0576;
        for (int h = 0; h < all; h++) {
            float4 at = f.trail[h * 16 + 2];
            if (at.z <= 0 || at.z >= 0.62 || at.w <= 0.5) continue;
            float2 q = p - at.xy; float d2 = dot(q, q);
            if (d2 >= r2) continue;
            float k = 1.0 - d2 * invR2; k *= k; k *= k;
            sum += saturate((at.w - 0.5) * 0.59) * k * saturate((0.62 - at.z) * 2.38);
        }
        return min(1.0, sum * 1.15) * f.dancer.w;
    }
    float pad = all > 2 ? 0.24 : 0.20, r2 = pad * pad, invR2 = 1.0 / r2;
    for (int h = 0; h < all; h++) {
        float4 box = f.reach[h];
        if (any(box != 0) && (any(p < box.xy - pad) || any(p > box.zw + pad) || box.z < box.x)) continue;
        for (int i = 1; i < 5; i += 2) {
            float4 at = f.trail[h * 16 + i];
            if (at.z <= 0 || at.z >= 0.62 || at.w <= 0.5) continue;
            float2 q = p - at.xy; float d2 = dot(q, q);
            if (d2 >= r2) continue;
            float k = 1.0 - d2 * invR2; k *= k; k *= k;
            sum += smoothstep(0.5, 2.2, at.w) * k * smoothstep(0.0, 0.13, at.z) * smoothstep(0.62, 0.20, at.z);
        }
    }
    return min(1.0, sum) * f.dancer.w;
}

// MARK: - Cloth

/// One hanging cloth at one place. n faces us, h is how far a fold comes forward, -1…1, q runs across and along the fall.
struct Silk { float3 n; float h; float2 q; };

/// Folds. q is a place on the cloth and gx, gy how it changes over the picture, so light needs no second look.
inline Silk pleat(float2 q, float2 gx, float2 gy, float folds, float relief, float seed, float t, bool rich, bool grand = false) {
    float a = 3.1 * q.y + seed * 5.1 + t * SLOW * 9;
    q.x += 0.035 * sin(a); gx += 0.035 * 3.1 * cos(a) * gy;
    if (rich) {
        a = 7.3 * q.x + seed * 2.7 + t * SLOW * 11;
        q.y += 0.07 * sin(a); gy += 0.07 * 7.3 * cos(a) * gx;
        a = 7.7 * q.y + seed * 9.4 - t * SLOW * 21;
        q.x += 0.013 * sin(a); gx += 0.013 * 7.7 * cos(a) * gy;
    }
    // Wide and narrow folds, each round on one side and steep on the other, as heavy cloth falls.
    float u = q.x * folds, b = u * 0.37 + q.y * 2.3 + seed, w = u + 0.9 * sin(u * 0.23 + seed * 3) + 0.7 * sin(b), dw = 1 + 0.207 * cos(u * 0.23 + seed * 3) + 0.259 * cos(b);
    float k = w + 0.8 * cos(w), h = sin(k), dh = cos(k) * (1 - 0.8 * sin(w));
    if (grand) {
        // Calm half of the heavy drape's folds so three or four grand ones carry its weight.
        float env = 0.36 + 0.78 * smoothstep(-0.35, 0.75, sin(u * 0.27 + q.y * 0.8 + 0.9));
        h *= env; dh *= env;
    }
    if (rich) { float m = 2.6 * w + 1.8 * sin(q.y * 3.6 + seed), small = (grand ? 0.12 : 0.20) * smoothstep(-0.5, 0.8, sin(q.y * 4.1 + w * 0.7 + seed * 7)); h += small * sin(m); dh += small * 2.6 * cos(m); }
    float2 slope = dh * dw * relief * gx / max(0.5, length(gx));
    return { normalize(float3(-slope, 1)), h / 1.2, q };
}

/// Folds so far away that they are hardly more than stripes in the mist.
inline Silk faint(float2 q, float2 gx, float folds, float relief, float t) {
    float a = q.x * folds + 1.6 * sin(q.x * folds * 0.31 + q.y * 3.0 + t * SLOW * 14), c = cos(a);
    return { normalize(float3(-c * relief * gx / max(0.5, length(gx)), 1)), sin(a), q };
}

/// A colour turned around the wheel. c and s are the cosine and sine of the angle.
inline float3 turned(float3 v, float c, float s) { return max(0.0, v * c + 0.57735 * s * (v.zxy - v.yzx) + dot(v, float3(1.0 / 3)) * (1 - c)); }

/// Every hue of the cloth, all of them turned out of the world's own rose, so that the cover of a song tints them together.
struct Hues { float3 blue, violet, magenta, ruby, rose, coral, amber, cream, teal, peacock; };
inline Hues hues(constant Frame &f) {
    float3 rose = f.colours[2].rgb, clean = rose - 0.72 * min(rose.r, min(rose.g, rose.b)); Hues h;
    h.blue = turned(clean, -0.616, -0.788) * 0.55; h.violet = turned(clean, -0.174, -0.985) * 0.75; h.magenta = turned(clean, 0.921, -0.391);
    h.ruby = clean * float3(0.80); h.rose = rose; h.coral = mix(turned(rose, 0.966, 0.259), f.colours[3].rgb, 0.35);
    h.amber = f.colours[3].rgb; h.cream = f.colours[4].rgb; h.teal = turned(clean, -0.999, 0.035); h.peacock = turned(clean, -0.891, -0.454);
    return h;
}

/// How much light comes through, as a colour: midnight, violet, ruby, rose, coral, amber, cream.
/// Shot silk has two threads. Which one you see depends on how the cloth is turned: 0 the cool one, 1 the warm one.
inline float3 dye(float x, float turn, thread const Hues &h) {
    float y = x * mix(0.74, 1.18, turn);
    float3 c = mix(h.blue * 0.6, h.violet, smoothstep(0.0, 0.08, y));
    c = mix(c, mix(h.magenta, h.ruby, smoothstep(0.0, 0.55, turn)), smoothstep(0.04, 0.17, y));
    c = mix(c, mix(h.magenta, h.rose, smoothstep(-0.2, 0.5, turn)), smoothstep(0.24, 0.48, y));
    c = mix(c, h.coral, smoothstep(0.46, 0.76, y));
    c = mix(c, h.amber, smoothstep(0.70, 1.10, y));
    return mix(c, h.cream * 1.5, smoothstep(1.0, 2.0, y));
}

/// What happens to light on its way out: gold, coral, rose, violet. x 0…1.
inline float3 leaving(float x, thread const Hues &h) {
    float3 c = mix(mix(h.amber, h.cream, 0.45), h.coral, smoothstep(0.10, 0.34, x)); c = mix(c, mix(h.rose, h.magenta, 0.4) * 1.1, smoothstep(0.30, 0.58, x)); return mix(c, h.violet * 1.7, smoothstep(0.56, 0.95, x));
}

/// The way of the drop through the hues: teal first, then midnight, violet, magenta, ruby, coral and gold.
inline float3 procession(float u, thread const Hues &h) {
    float3 c = mix(h.teal, h.blue * 1.7, smoothstep(0.06, 0.20, u)); c = mix(c, h.violet * 1.25, smoothstep(0.18, 0.32, u)); c = mix(c, h.magenta, smoothstep(0.30, 0.44, u));
    c = mix(c, h.ruby * 1.2, smoothstep(0.42, 0.56, u)); c = mix(c, h.coral, smoothstep(0.54, 0.70, u)); return mix(c, h.amber, smoothstep(0.68, 0.85, u));
}

/// Small golden lights that float between the cloths, sway with the hips and glow up on the beat, one half on each side of it.
inline float3 lanterns(float2 p, float cells, float share, float size, float seed, float more, float hush, constant Frame &f, thread const Hues &h) {
    float2 q = p * cells + seed * 3.7, i = floor(q), g = fract(q) - 0.5; float3 r = hash23(i + seed * 17);
    if (r.z > share) return 0;
    float t = f.time.x * SLOW, away = length(g - (r.xy - 0.5) * 0.40 - 0.09 * float2(sin(t * floor(50 + 70 * r.x) + r.y * 40), cos(t * floor(40 + 60 * r.y) + r.x * 40))), d = away / cells;
    float mine = fract(f.beat.y * 0.5 + (r.x < 0.5 ? 0.0 : 0.5)) * 2, rare = fract(r.y * 7.3 + r.x * 3.1), big = 0.42 + 0.28 * rare + 0.75 * pow(rare, 7.0), s = size * big;
    float glows = (0.50 + 1.10 * smoothstep(0.0, 0.10, mine) * exp(-mine * 2.4) * (0.35 + 0.65 * f.mood.x) + more) * (1 - 0.65 * hush);
    float light = 2.6 * exp(-d * d / (s * s)) + 0.34 * exp(-d / (s * 3.2)) * smoothstep(0.21, 0.07, away);
    return light * glows * (0.35 + 0.65 * rare) * (r.y > 0.95 ? h.peacock * 1.3 : r.y > 0.86 ? h.coral : mix(h.amber, h.cream, r.x * 0.6));
}

/// Down the wall and out over the floor towards us. Gives the place on the cloth and its slope.
inline float2 lay(float2 p, float turnsAt, thread float2 &gx, thread float2 &gy) {
    float below = turnsAt - p.y, soft = sqrt(below * below + 0.0030), g = 0.5 * (below + soft), dg = -0.5 * (1 + below / soft), k = 1 / (1 + g * 4.2);
    gx = float2(k, -p.x * k * k * 4.2 * dg); gy = float2(0, 1 + dg - dg * 0.35 * k * k);
    return float2(p.x * k, p.y + g - 0.35 * g * k);
}

/// Takes the grey out of dark colours, so that wine stays wine.
inline float3 pure(float3 c) { float low = min(c.r, min(c.g, c.b)); return max(0.0, c - (low < 0.08 ? low - 6.25 * low * low : 0.04) * 0.85); }

// MARK: - Far away

/// Stars as they are: a great many faint ones and a few that are bright, each a sharp point.
inline float3 night(float2 p, float cells, float share, float px, float t, float3 warm, float3 cool) {
    float2 q = turn(0.62) * p * cells, i = floor(q), g = fract(q) - 0.5; float3 h = hash23(i + 41.0);
    if (h.z > share) return 0;
    float rare = 1 - h.z / share, big = pow(rare, 7), d = length(g - (h.xy - 0.5) * 0.8) / cells, size = max(px * 0.95, 0.00055 + 0.0007 * big);
    float light = exp(-d * d / (size * size)) * (0.14 + 0.7 * rare * rare + 5.0 * big) + big * 0.22 * exp(-d * 230) * smoothstep(0.5, 0.25, max(abs(g.x), abs(g.y)));
    return light * mix(cool, warm, h.x) * (0.85 + 0.15 * sin(t * (0.8 + 2 * h.x) + h.y * 6.28));
}

/// A galaxy, so far away that it's no larger than a coin: a warm heart, a tilted haze and a broken blue edge.
inline float3 island(float2 p, float3 warm, float3 cool, bool rich) {
    p = turn(0.55) * p; p.y *= 2.7; float r = length(p);
    if (r > 0.12) return 0;
    float2 q = turn(-2.6 * log(r + 0.012)) * p;
    float torn = rich ? noise2(q * 62 + 3) * 0.6 + noise2(q * 140 + 9) * 0.4 : noise2(q * 62 + 3);
    torn = smoothstep(0.30, 0.85, torn);
    float edge = (r - 0.042) * 34, fades = smoothstep(0.12, 0.05, r);
    return 0.55 * (warm * (exp(-r * 62) * 0.75 + 0.9 * exp(-r * r * 7000)) + mix(cool, warm, 0.35) * exp(-r * 34) * (0.22 + 0.42 * torn) + cool * exp(-edge * edge) * torn * torn * 0.34) * fades;
}

float4 back(float2 p, constant Frame &f, texture2d<float> noise) {
    float t = f.time.x, px = f.view.y, flown = f.time.z / 1024; bool rich = f.view.w > 0.6;
    float3 deep = f.colours[0].rgb, plum = f.colours[1].rgb; Hues h = hues(f);
    Sway sw = make_sway(f);
    Light l = light(p, f);
    float far = length(l.star), shine = l.power * ((0.95 - 0.25 * l.up) / (1 + far * far * 24) + 0.30 / (1 + far * far * 3)) + 0.30 * l.ring + 0.26 * l.breeze + 0.50 * l.wave * exp(-max(0.0, l.behind) * 3.0);
    float2 to = -l.star / max(far, 1e-3); float stir = rich ? stirred(p, f) : 0;
    shine += 0.34 * stir * l.power;
    // The light wanders over the cloth with the hips, from one side of the folds to the other.
    float wander = hips(sw, p.x * 5.0 - p.y * 2.4);
    // And once a bar a broad light walks through the folds, from right to left.
    float walk = (p.x + 0.22 * p.y - mix(0.46, -0.46, f.beat.z)) * 6.5; walk = exp(-walk * walk) * sin(M_PI_F * f.beat.z);
    shine *= 0.84 + 0.80 * walk * (0.45 + 0.55 * f.mood.x) * (1 - l.hush);
    float whole = shine;

    // Two coloured lights stand low behind the cloth, a violet one on the left and a teal one on the right. The hips pass the glow from one to the other.
    float2 one = p - float2(-0.25 + 0.05 * hips(sw, 0.0), -0.17 + 0.05 * sin(t * SLOW * 50)), two = p - float2(0.23 + 0.05 * hips(sw, 1.6), -0.12 + 0.06 * sin(t * SLOW * 37 + 2));
    float leans = 0.40 * hips(sw, 0.7), both = 1 - 0.6 * l.hush, left = both * (0.95 - leans) / (1 + dot(one, one) * 34), right = both * (0.95 + leans) / (1 + dot(two, two) * 40);
    float drifts = 0.022 * hips(sw, 1.2 + p.y * 2.0); float2 from = p - f.dancer.xy;

    // From near to far, so that nothing hidden costs anything: a heavy one on the left, a finer one behind the dancer, and mist.
    float open = 1, clear = 1;
    float3 c = lanterns(layer(p - from * thrown(f, 0.02), 1.7, f) - float2(drifts * 1.5, flown * 20), 9, 0.42, 0.0024, 1, 2.5 * stir, l.hush, f, h);
    int lastLayer = rich ? 0 : 1;
    for (int i = 2; i >= lastLayer && open > 0.012; i--) {
        float seed = 1.3 + i * 2.17, e, folds, relief, thick; float2 at = layer(p, i == 2 ? 2.2 : i == 1 ? 7 : 20, f), q, gx, gy;
        float sway = (i == 2 ? 0.040 : 0.026) * (i == 0 ? wander : hips(sw, 0.8 + at.y * 2.4 - i * 0.5)) * (0.62 - at.y) + 0.016 * (l.ring + l.breeze + stir);
        float bottomHem = 1.0, hemGlow = 0.0;
        if (i == 2) {
            q = lay(at, -0.30, gx, gy);
            float bent = 1 / (1 + exp((q.y - 0.20) * 9)), hem = -0.03 + 0.205 * bent + 0.014 * sin(q.y * 6 + 1), dhem = -9 * bent * (1 - bent) * 0.205 + 0.084 * cos(q.y * 6 + 1);
            float x = sway - q.x, w = 0.62 - hem, u = (0.62 - x) / w; e = x - hem;
            gx = 0.6 * (gx / w + u * dhem / w * gy); q = float2(u * 0.6, q.y);
            // A lower hem sweeps free around 80% of the height, softly backlit, letting dark velvet floor breathe beneath.
            float lowEdge = at.y + 0.305 - 0.11 * max(0.0, at.x + 0.35) + 0.028 * sin(at.x * 7.5 + sway * 11.0 + 0.6);
            bottomHem = smoothstep(-0.024, 0.028, lowEdge);
            float hg = saturate(1.0 - lowEdge * lowEdge * 320.0);
            hemGlow = hg * hg * smoothstep(-0.04, 0.04, e);
            folds = 26; relief = 1.85; thick = 1.5;
        } else {
            q = lay(at, -0.215, gx, gy);
            float lift = max(0.0, q.y + 0.10), s = i == 1 ? 0.62 : 0.95;
            e = 0.285 - 0.95 * (at.x + 0.05) + 1.5 * (at.x + 0.05) * (at.x + 0.05) - at.y + (i == 0 ? 0.13 + 0.12 * l.up : 0.0);
            q.x += s * lift * lift - sway; gx += 2 * s * lift * gy;
            folds = i == 1 ? 82 : 190; relief = i == 1 ? 1.35 : 0.45; thick = i == 1 ? 0.95 : 0.5;
        }
        if (e < -0.24 || (i == 2 && bottomHem < 0.004)) continue;
        shine = whole * (1 + 0.28 * (i == 0 ? wander : hips(sw, 1.3 - p.x * 8.0 + p.y * 3.0 + (2 - i) * 0.6)));   // brightest in the folds that lean towards the star just now
        float2 away = from * thrown(f, 0.04 + 0.05 * (2 - i));
        Silk k = i == 0 ? faint(q, gx, folds, relief, t) : pleat(q, gx, gy, folds, relief, seed, t, rich, i == 2);
        // The gas it is made of: fine along the fall, torn, thick in places and nearly gone in others. It streams through the folds.
        float dust = noise.sample(smooth_repeat, k.q * float2(1.4, 0.8) + seed * 3 + float2(0, flown * 20), level(0)).r, grain = dust, torn = 0.55;
        if (rich) {
            grain = noise.sample(smooth_repeat, float2(k.q.x * 6.0, k.q.y * 0.45 + flown * 14) + seed, level(0)).r;
            torn = noise.sample(smooth_repeat, float2(k.q.x * 3.1 + dust * 0.22, k.q.y * 1.3 - grain * 0.12 + flown * 34) + seed * 5, level(0)).g;
        }
        float gasy = 0.45 + 1.1 * smoothstep(0.25, 0.85, torn * 0.6 + dust * 0.5);
        // Where it ends it falls to dust.
        float eaten = i == 2 ? e + k.h * 0.012 + (grain - 0.5) * 0.030 : e + (noise.sample(smooth_repeat, at * 1.9 + seed + float2(0, -flown * 9), level(0)).r - 0.5) * 0.17 + (grain - 0.5) * 0.06 + k.h * 0.012;
        float cover = i == 2 ? smoothstep(-0.006, 0.016, eaten) * bottomHem : i == 1 ? smoothstep(-0.05, 0.15, eaten) : 0.80 * smoothstep(-0.10, 0.22, eaten);
        // Light from behind reaches the flanks that lean away from the star, and dies in the depth of a fold.
        float lean = saturate(0.42 * k.n.z - 0.70 * dot(k.n.xy, to) + 0.42 * k.n.x * wander), thin = exp(-(0.35 + 0.9 * dust + 0.55 * grain) * thick / max(0.35, k.n.z));
        float valley = smoothstep(-1.0, 0.6, k.h), lit = shine * lean * thin * 3.8 * (0.12 + 0.88 * valley) * gasy;
        float steep = saturate(1 - k.n.z), x = lit * (i == 2 ? 0.8 : 1.0) + steep * steep * (i == 2 ? steep * 4.0 : 1.0) * saturate(dot(k.n.xy, to)) * shine;
        // And a little plum from the upper left, so that no shadow is ever black.
        float fill = saturate(dot(k.n, float3(-0.50, 0.40, 0.77))) * (0.35 + 0.65 * valley) * gasy;
        x += shine * (i == 2 ? 0.03 : 0.11) * gasy * k.n.z;   // so close to a light no shadow is black
        if (i < 2) x = mix(min(0.95, shine * 0.60) * gasy * (0.55 + 0.45 * valley), x, smoothstep(0.35, 1.0, cover));   // what is thin glows
        x = x / (1 + (i == 2 ? 0.42 : 0.24) * x);   // the cloth never burns, only the star does
        float slides = cos(k.q.x * 10 + k.q.y * 2.5 - M_PI_F * 0.25 * f.beat.y);   // a hue wanders through the cloth in two bars
        float turn = saturate(0.58 + 0.62 * k.n.x + 0.24 * wander + 0.34 * slides);
        float3 shade = mix(mix(h.blue * 0.30, h.violet * 0.26, smoothstep(0.08, 0.34, valley)), mix(plum, h.ruby, 0.22), smoothstep(0.24, 0.55, valley));
        float3 cloth = dye(x * (1 + 0.24 * slides), turn, h) * (0.04 + x / (1 + 0.38 * x)) + (shade * (0.25 + fill) * (i == 2 ? 0.17 : 0.26) + deep * 0.3) * (1 - 0.45 * l.hush);
        if (i == 0) cloth = mix(cloth, dye(shine * 0.42, 0.7, h) * shine * 0.30 * (0.35 + 0.65 * valley), 0.30) * (0.76 - 0.26 * l.up) * (0.62 + 0.38 * valley);
        else {
            cloth += (h.violet * 0.62 * left * saturate(0.45 * k.n.z + 0.75 * k.n.x) + h.teal * 0.42 * right * saturate(0.45 * k.n.z - 0.75 * k.n.x)) * (0.15 + 0.85 * valley) * (0.35 + 0.65 * gasy) * (i == 2 ? 0.55 : 0.75);
            // Velvet has a nap: seen from the side it shines in another colour, violet and then peacock blue, whatever the light does.
            // Only where no warm light comes through, since gold and blue together are grey.
            float side = smoothstep(0.26, 0.62, steep + 0.07 * wander + 0.10 * (dust - 0.5)), cool = 1 - smoothstep(0.10, 0.42, x);
            float3 nap = mix(h.violet * 0.40, h.peacock * 0.34, smoothstep(0.40, 0.66, steep + 0.08 * wander - 0.10 * slides)) * (0.10 + 0.90 * valley * valley) * (0.35 + 0.85 * grain) * (0.55 + 0.65 * min(1.0, shine));
            cloth = mix(cloth, nap, side * cool * (i == 2 ? 0.72 : 0.60));
            if (i == 2 && hemGlow > 0.005) cloth += mix(h.coral, h.amber, 0.45) * hemGlow * (0.16 + 0.30 * shine) * (0.4 + 0.6 * valley);
        }
        c += open * cover * cloth;
        if (i > 0) {
            float loose = smoothstep(i == 2 ? -0.06 : -0.20, 0.0, eaten) * (1 - cover) * (i == 2 ? bottomHem : 1.0);
            if (loose > 0.01) {
                float3 gold = leaving(far * 1.9 + 0.12 * (dust - 0.5), h);
                c += open * loose * loose * dust * (i == 2 ? 0.05 : 0.30) * shine * gold;
                if (i == 1 || rich) {
                    float3 fine = night(at - away + 0.004 * wander, 330, 0.62 * loose * (i == 2 ? smoothstep(-0.55, 0.0, p.y) : 1.0), px * 0.8, t, gold * 1.1, mix(gold, h.cream, 0.4)) * (0.42 + 0.5 * l.breeze + 1.3 * stir);
                    if (rich) fine += night(at - away + 3.0 + 0.006 * wander, 150, 0.26 * loose, px * 0.8, t, mix(h.peacock, gold, 0.5 - 0.5 * slides), h.peacock) * (0.7 + stir);
                    c += open * fine * sqrt(loose) * (0.25 + 1.5 * shine);
                }
            }
            // Between this cloth and the next one more lights float.
            if (rich) c += open * (1 - cover) * lanterns(at - away - float2(drifts, flown * (i == 2 ? 14 : 9)), i == 2 ? 17 : 29, i == 2 ? 0.62 : 0.66, i == 2 ? 0.0019 : 0.0014, 2 + i, 2.5 * stir, l.hush, f, h);
        }
        open *= 1 - cover; if (i > 0) clear = open;
    }
    // The drop leads every hue of the cloth through the folds once.
    if (l.wave > 0.004) { float light = dot(c, float3(0.42, 0.33, 0.25)); c = mix(c, procession(l.behind, h) * light * 2.3 + h.cream * max(0.0, light - 0.75) * 0.7, l.wave * 0.88); }
    if (open > 0.012) {
        // One gap, and behind it everything there is.
        float2 sky = layer(p, 300, f), galPos = sky - float2(0.165, 0.375);
        float noStarOnGal = smoothstep(0.025, 0.085, length(galPos));
        float3 ice = mix(h.blue * 1.6, float3(0.70, 0.82, 1.0), 0.7);
        float3 night_ = deep * float3(0.30, 0.35, 0.75) + night(sky, 19, 0.30, px, t, h.cream, ice) * 1.5 * noStarOnGal;
        if (rich) {
            night_ += night(sky + 5.3, 64, 0.50, px, t, h.cream, ice) * 1.0 * noStarOnGal;
            float gas = cloud(layer(p, 60, f) * 0.8 + f.time.w, noise, 4);
            night_ += mix(h.blue, h.violet, smoothstep(0.35, 0.65, gas)) * gas * gas * gas * 0.42;
        } else {
            // Soft plum mist wash on a hot phone in place of the distant `i == 0` cloth pass.
            float mist = smoothstep(-0.32, 0.16, 0.26 - p.x - p.y * 0.85);
            night_ += mix(h.blue * 0.12, plum * 0.35 + h.rose * 0.14 * whole, mist) * (1 - 0.45 * l.hush);
        }
        night_ += island(galPos, h.cream, mix(h.peacock, float3(0.5, 0.65, 1), 0.5), rich);
        c += open * night_;
    }
    // The star itself, a small crisp white-gold disc with a warm rose-violet glow. Mist only dims it.
    if (clear > 0.012 && far < 0.4) {
        float3 whiteStar = mix(h.cream, float3(1.0, 0.985, 0.96), 0.72 + 0.22 * l.up);
        c += clear * l.power * ((0.58 + 0.42 * open) * mix(whiteStar * (4.0 + 4.4 * l.up), h.cream * 2.4, l.hush) * (exp(-far * far * 3600) + 0.19 * exp(-far * 38)) + (0.4 + 0.6 * open) * mix(mix(h.violet, h.rose, smoothstep(0.28, 0.12, far)), mix(h.amber, h.cream, 0.35), smoothstep(0.14, 0.03, far)) * 0.46 * exp(-far * 15.0) * smoothstep(0.40, 0.16, far));
    }
    // The feet touch the cloth.
    if (p.y < -0.10 && f.dancer.w > 0.01) {
        int all = hands(f);
        float shadow = 0;
        for (int i = 0; i < all; i++) {
            float2 foot = p - (i & 1 ? f.steps[i / 2].zw : f.steps[i / 2].xy) + float2(0, 0.028);
            float2 sf = foot * float2(1.0, 3.2);
            float d2 = dot(sf, sf);
            if (d2 < 0.008) {
                float k = 1.0 - d2 * 125.0; k *= k; k *= k;
                shadow += k;
            }
        }
        if (shadow > 0) c *= 1.0 - 0.60 * f.dancer.w * min(1.0, shadow);
    }
    return float4(pure(c), 1);
}

// MARK: - What hugs the body

float4 aura(float d, float2 edge, float2 p, constant Frame &f, texture2d<float> noise) {
    if (d < -0.03 || f.dancer.w < 0.01) return 0;
    bool rich = f.view.w > 0.6;
    bool nearBody = d < 0.22;
    int all = hands(f);
    float pad = rich ? 0.062 : 0.042;
    // Stage 1: fast bounding-box check via f.reach[h] and single-pass closest silk stroke (scales cleanly to 4 people).
    int places = all > 4 ? 6 : all > 2 ? 8 : (rich ? 14 : 8);
    int stride = all > 4 ? 2 : 1;
    float life = places * 0.1;
    float bestScore = pad * pad, bestD2 = 1e9, bestAge = 0, bestSpd = 0;
    int bestHand = -1;
    for (int hand = 0; hand < all; hand++) {
        float4 box = f.reach[hand];
        if (any(box != 0) && (any(p < box.xy - pad) || any(p > box.zw + pad) || box.z < box.x)) continue;
        constant float4 *at = f.trail + hand * 16;
        for (int i = 0; i < places; i += stride) {
            float4 a = at[i], b = at[min(places, i + stride)];
            if (a.z < 0 || b.z < 0 || max(a.w, b.w) < 0.12) continue;
            float2 v = b.xy - a.xy, o = p - a.xy;
            float t = saturate(dot(o, v) / max(1e-8, dot(v, v)));
            o -= v * t;
            float age = saturate(mix(a.z, b.z, t) / life);
            if (rich) o.x += age * 0.015 * sin(p.y * 21.0 + hand * 2.1);   // silk ribbon waves as it drifts
            float d2 = dot(o, o);
            float score = d2 + 0.00018 * age;   // newer stroke gently lies over older ones
            if (score < bestScore && d2 < pad * pad) {
                bestScore = score; bestD2 = d2; bestAge = age; bestSpd = mix(a.w, b.w, t); bestHand = hand;
            }
        }
    }
    if (!nearBody && bestHand < 0) return 0;

    Hues h = hues(f);
    float3 c = 0;
    float calm = face_calm(p, f, 0.38, 2.5);

    if (nearBody) {
        StarLight l = star_light(p, f);
        float out = max(0.0, d), wide = smoothstep(0.22, 0.07, out);
        float hip = 0.9 + 0.3 * hips(make_sway(f), 1.0);
        // The star draws the edge of the body on its own side. On the other side violet and teal flow along it.
        if (abs(d) < 0.042) {
            float lit = facing(d, edge, p, p - l.star, f), line = exp(-abs(d) * 150);
            float2 gap = edge - (p - l.star);
            float reach = 1 / (1 + dot(gap, gap) * 26), flows = 0.5 + 0.5 * sin(edge.y * 15 - edge.x * 8 - f.time.x * SLOW * 220);
            c += (mix(h.coral, h.cream, 0.25 + 0.75 * reach) * 0.85 * lit * lit * reach * l.power + mix(h.teal, h.violet, flows) * 0.26 * (1 - lit) * hip) * line;
        }
        // The wide glow asks the star and not the outline, which jumps between arm and head.
        float warm = 1 / (1 + dot(l.star, l.star) * 60);
        c += mix(h.rose, mix(h.amber, h.cream, 0.35), warm) * exp(-out * 24) * wide * warm * warm * 0.62 * l.power;
        if (rich) {
            float shifts = 0.5 + 0.5 * sin(p.y * 11 - p.x * 6 - f.time.x * SLOW * 150);
            c += mix(h.teal, h.violet, shifts) * exp(-out * 30) * wide * (1 - warm) * 0.13 * (hip + 0.05);
        }
        c *= calm;
    }

    // Stage 2: evaluate Velvet silk ribbon & sparkling gold dust ONCE per pixel for the winning hand.
    if (bestHand >= 0) {
        float fast = smoothstep(0.12, 0.85, bestSpd), left = 1.0 - bestAge;
        if (fast * left > 1e-4) {
            float dist = sqrt(bestD2);
            float own = 0.18 * (bestHand / 2);
            float tone = own + (1.0 - own) * bestAge;
            float3 silkCol = leaving(tone, h);
            float fadeOut = smoothstep(0.55, 0.42, d) * smoothstep(pad, pad * 0.52, dist) * calm;
            if (rich) {
                float2 q = p + float2(0.010 * sin(bestAge * 5.0 + p.y * 28.0 + bestHand * 2.1), -0.032 * bestAge) * bestAge;
                float4 n = noise.sample(smooth_repeat, q * float2(3.8, 2.2) + float2(bestHand * 0.19, f.time.z / 1024 * 24), level(0));
                float torn = n.r * 0.62 + n.g * 0.38;
                float width = (0.0024 + 0.0140 * pow(bestAge, 0.75)) * (0.65 + 0.55 * fast) * (0.55 + 0.90 * n.r);
                float x = dist / max(width, f.view.y * 0.9);
                float body = exp(-x * x) * smoothstep(bestAge * 0.90 - 0.24, bestAge * 0.90 + 0.14, torn + 0.12);
                float core = exp(-bestD2 * 210000.0) * exp(-bestAge * 3.5);
                float veil = (body * (0.42 + 1.65 * exp(-bestAge * 2.4)) + exp(-dist * mix(140.0, 58.0, bestAge)) * 0.16 * left * left) * fast * smoothstep(0.0, 0.35, left);
                // Sparks come off where the silk tears, in warm cream and peacock blue.
                float2 cell = floor(q * 200.0), o = fract(q * 200.0) - 0.5;
                float3 h3 = hash23(cell + bestHand * 7.3 + f.time.w * 40.0);
                float sw = 0.007 + 0.028 * bestAge;
                float spark = step(0.76, h3.z) * smoothstep(0.42, 0.05, length(o - (h3.xy - 0.5) * 0.5))
                    * exp(-bestD2 / (sw * sw)) * fast * smoothstep(0.03, 0.24, bestAge) * smoothstep(0.0, 0.4, left);
                float3 sparkCol = mix(h.cream, h.peacock, (bestHand & 1) ? 0.30 : 0.0);
                c += (silkCol * veil * 0.38 + mix(silkCol, h.cream, 0.82) * core * 1.05 * fast + sparkCol * spark * 1.35) * fadeOut;
            } else {
                float width = 0.003 + 0.012 * bestAge;
                float g = exp(-bestD2 / (width * width)) * fast * left * left;
                c += mix(silkCol, h.cream, 0.45 * (1.0 - bestAge)) * g * 0.85 * fadeOut;
            }
        }
    }
    return float4(max(0.0, c), 0) * f.dancer.w;
}

// MARK: - In front of the lens

float4 front(float2 p, constant Frame &f, texture2d<float> noise) {
    if (f.view.w <= 0.6) return 0;
    float3 amber = f.colours[3].rgb, cream = f.colours[4].rgb;
    StarLight l = star_light(p, f);
    float3 c = 0; float t = f.time.x;
    // Dust that floats in the light to the left and right of the dancer, some of it right in front of the lens.
    float swing = 0.02 * hips(make_sway(f), 0), falls = l.power * (0.25 + 1.0 / (1 + dot(l.star, l.star) * 20));
    for (int i = 0; i < 5; i++) {
        float3 h = hash23(float2(i, 8.3)); float near = h.y * h.y, life = fract(h.z + f.time.z / 1024 * floor(22 + 30 * h.x));
        float2 q = float2((i & 1 ? 1 : -1) * f.view.x * (0.27 + 0.26 * h.x) + 0.03 * sin(t * SLOW * (40 + 9 * i) + i) + swing, life * 1.2 - 0.6) - f.eye.xy * (0.6 + 2 * near); q += (q - f.dancer.xy) * thrown(f, 0);
        float size = 0.0018 + 0.0050 * near, d = length(p - q);
        c += mix(amber, cream, h.z) * smoothstep(size, size * mix(0.1, 0.75, near), d) * mix(0.9, 0.16, saturate(near * 3)) * sin(life * M_PI_F) * falls;
    }
    if (dot(c, c) > 1e-6) c *= face_calm(p, f, 0.85);
    return float4(max(0.0, c), 0) * smoothstep(0.45, 0.95, f.veil.x);
}

} }
SPACE_WORLD(velvet)
