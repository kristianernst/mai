// name: Campfire Sky
// for: folk, country, singer-songwriters
// colours: #071428 #2A5C96 #FF9A48 #FF6F86 #9FF0D8
// ground: none
// echoes: 0.2
//
// The most magical night of somebody's childhood. The Milky Way over a line of pines, a campfire just outside the lower left corner, fireflies
// all over the meadow. On every bar a few sparks leave the fire, turn from gold through coral and violet, go out, and come back on as stars.
#include "Space.h"

namespace space { namespace campfire {

// MARK: - Shared

/// Where the fire burns: just outside the lower left corner. Only the tips of its flames look in.
inline float2 hearth(constant Frame &f) { return float2(-f.view.x * 0.5 + 0.030, -0.520); }

/// How many dance here, and how surely number i is one of them.
inline int friends(constant Frame &f) { return hands(f) / 2; }
inline float sure(constant Frame &f, int i) { return i == 0 ? f.dancer.w : f.heads[i].w; }

/// Seconds since the drop.
inline float since_drop(constant Frame &f) { return (1 - f.mood.z) * 8 / max(0.5, f.beat.w); }

/// How much music is playing: 1 in calm/groove/drop, 0 in a silent song so the night settles down.
inline float heard(constant Frame &f) { return smoothstep(0.0, 0.35, f.sound.w + f.mood.x * 0.5); }

/// The beat as something soft feels it: late and round. About 0…1.
inline float lean(constant Frame &f) { return 2.4 * smoothstep(0.0, 0.35, f.beat.x) * exp(-2.5 * f.beat.x) * f.sound.w; }

/// The fire's light, about 1. Flickers like wood, sinks to embers when the song holds its breath, and flares first of all at the drop.
inline float fire(constant Frame &f) {
    float t = f.time.x, h = heard(f);
    float flicker = 0.5 * sin(t * 5.1 + 1.7 * sin(t * 2.3)) + 0.3 * sin(t * 8.7 + 2.1 * sin(t * 1.7)) + 0.2 * sin(t * 13.1 + sin(t * 3.9));
    return (mix(0.68, 0.80, h) + (0.025 + 0.085 * h) * flicker + 0.12 * lean(f) + 0.22 * f.mood.x) * (1 - 0.68 * f.mood.w) + 0.9 * f.mood.z * f.mood.z * smoothstep(0.0, 0.06, since_drop(f));
}

/// Faster 2-wave fire flicker for the aura rim (matches fire()'s mood/hush/drop envelope).
inline float fire_rim(constant Frame &f) {
    float t = f.time.x, h = heard(f);
    float flicker = 0.6 * sin(t * 5.1 + 1.4 * sin(t * 2.3)) + 0.4 * sin(t * 9.3);
    return (mix(0.68, 0.80, h) + (0.025 + 0.085 * h) * flicker + 0.12 * lean(f) + 0.22 * f.mood.x) * (1 - 0.68 * f.mood.w) + 0.9 * f.mood.z * f.mood.z * smoothstep(0.0, 0.06, since_drop(f));
}
inline float3 ember(constant Frame &f) { float3 c = f.colours[2].rgb; return mix(float3(1.0, 0.325, 0.066), c / max(0.05, max(c.r, max(c.g, c.b))), 0.25); }

inline float4 look(float2 p, texture2d<float> noise) { return noise.sample(smooth_repeat, p, level(0)); }

/// From a cool ember of a star to a hot blue one.
inline float3 heat(float k) { return k < 0.45 ? mix(float3(1.0, 0.50, 0.24), float3(1.0, 0.90, 0.78), k / 0.45) : mix(float3(1.0, 0.92, 0.86), float3(0.46, 0.66, 1.0), (k - 0.45) / 0.55); }

/// A colour at full strength.
inline float3 pure(float3 c) { return c / max(0.05, max(c.r, max(c.g, c.b))); }

/// The six hues of this night, precomputed once per pixel so every lookup costs one mix.
struct Palette { float3 gold, coral, rose, violet, sea, mint; };
inline Palette make_palette(constant Frame &f) {
    float3 rose = pure(f.colours[3].rgb), blue = pure(f.colours[1].rgb);
    return {
        float3(1.0, 0.64, 0.22),
        mix(float3(1.0, 0.30, 0.14), pure(f.colours[2].rgb), 0.3),
        rose,
        pure(rose * 0.5 + blue),
        blue + float3(0.12, 0.22, 0.0),
        pure(f.colours[4].rgb) * float3(0.55, 1.0, 0.75)
    };
}
inline float3 pick(Palette pal, float k) {
    k = fract(k * (1.0 / 6.0)) * 6.0;
    float t = fract(k); t = t * t * (3.0 - 2.0 * t);
    int i = int(k);
    float3 a = i == 0 ? pal.gold : i == 1 ? pal.coral : i == 2 ? pal.rose : i == 3 ? pal.violet : i == 4 ? pal.sea : pal.mint;
    float3 b = i == 0 ? pal.coral : i == 1 ? pal.rose : i == 2 ? pal.violet : i == 3 ? pal.sea : i == 4 ? pal.mint : pal.gold;
    return mix(a, b, t);
}

/// How far the drop's wave has travelled from the meteor radiant.
inline float drop_reach(constant Frame &f) {
    if (f.mood.z <= 0) return -9.0;
    float t = since_drop(f);
    return 0.35 * t + 0.28 * (1 - exp(-t * 1.25));
}

/// What the drop's light does here: 0 before the wave has passed, then 1, and gone with the drop.
inline float woken_b(float b, constant Frame &f) { return f.mood.z <= 0 ? 0 : f.mood.z * f.mood.z * smoothstep(-0.02, 0.12, b); }
inline float woken(float2 p, constant Frame &f) { return f.mood.z <= 0 ? 0 : woken_b(drop_reach(f) - length(p - float2(0.030, 0.445)), f); }

/// The wave of colour itself: x how strong it is here, y which colour it has. A thin edge of teal, then gold, orange and coral.
inline float2 surge_b(float k, constant Frame &f) {
    if (f.mood.z <= 0) return 0;
    return float2((k > 0 ? exp(-k * 5.0) : exp(-k * k * 900)) * smoothstep(0.0, 0.35, f.mood.z) * smoothstep(0.0, 0.10, since_drop(f)), 4.6 + 1.9 * smoothstep(-0.045, 0.045, k) + 0.75 * smoothstep(0.05, 0.40, k));
}

/// The point the sky turns around.
constant float2 pole = float2(-0.115, 0.385);

/// How far the sky has turned. It goes with the flight, so it hurries after the drop, and swings back after a long while.
inline float turned(constant Frame &f) { return 0.17 * asin(0.97 * sin(f.time.z * 0.0736311)); }

/// Dense static stars on rings around the pole (no arc math, squared distance early-out).
inline float3 field_static(float r, float round, float rings, float longs, float share, float grain, constant Frame &f, float restless, float h_audio) {
    float k = floor(r * rings), n = max(3.0, floor(6.2831853 * (k + 0.5) / rings * longs)), g = fract(round + hash11(k + rings)) * n, i = floor(g);
    float3 h = hash23(float2(i + 7, k + rings));
    float m = h.z / max(share, 1e-4);
    if (m > 1) return 0;
    m = 0.10 + 0.90 * m;
    float cell = 6.2831853 * r / n, behind = 0.80 + 0.12 * h.y - (g - i);
    float2 to = float2(behind * cell, (r * rings - k - 0.5 - (h.x - 0.5) * 0.56) / rings);
    float size = grain * (0.60 + 0.034 / (m + 0.05));
    float d2 = dot(to, to) / (size * size);
    if (d2 > 7.84) return 0;
    float kind = fract(h.x * 17.3 + h.y * 9.1), t = f.time.x;
    float flux = 0.034 / (m + 0.026) * smoothstep(1.0, 0.7, m);
    flux *= 1.0 + restless * sin(t * (2.0 + 4.5 * h.x) + h.y * 40.0);
    float since = fract((f.beat.y - floor(h.x * 97) - 0.25 * h.y) / 8) * 8;
    flux *= 1.0 + 2.0 * h_audio * smoothstep(0.0, 0.16 * f.beat.w, since) * exp(-since * 1.7);
    return heat(kind) * flux * exp(-d2);
}

/// Bright stars that draw long concentric arcs for a bar after the drop.
inline float3 field_arc(float r, float round, float rings, float longs, float share, float grain, float arc, constant Frame &f, Palette pal, float restless, float h_audio) {
    float k = floor(r * rings), n = max(3.0, floor(6.2831853 * (k + 0.5) / rings * longs)), g = fract(round + hash11(k + rings)) * n, i = floor(g);
    float3 h = hash23(float2(i + 7, k + rings));
    float m = h.z / max(share, 1e-4);
    if (m > 1) return 0;
    float cell = 6.2831853 * r / n, kind = fract(h.x * 17.3 + h.y * 9.1), trail = arc * (0.16 + 0.62 * kind * kind), behind = 0.80 + 0.12 * h.y - (g - i);
    float2 to = float2((behind < 0 ? behind : max(0.0, behind - trail)) * cell, (r * rings - k - 0.5 - (h.x - 0.5) * 0.56) / rings);
    float along = saturate(behind / max(1e-3, trail)) * step(1e-3, trail), drawn = saturate(trail * cell / (grain * 5));
    float size = grain * (0.60 + 0.034 / (m + 0.05)) * mix(1.0, 0.62 - 0.22 * along, drawn);
    float d2 = dot(to, to) / (size * size);
    if (d2 > 7.84) return 0;
    float t = f.time.x, flux = 0.034 / (m + 0.026) * smoothstep(1.0, 0.7, m);
    flux *= (1.0 + restless * sin(t * (2.0 + 4.5 * h.x) + h.y * 40.0)) * mix(1.0, (1 - along) * (0.30 + 0.45 * h.x), drawn);
    float since = fract((f.beat.y - floor(h.x * 97) - 0.25 * h.y) / 8) * 8;
    flux *= 1.0 + 2.0 * h_audio * smoothstep(0.0, 0.16 * f.beat.w, since) * exp(-since * 1.7);
    float3 c = heat(kind);
    if (drawn > 0) c = mix(c, pick(pal, h.y < 0.72 ? 1.5 * h.y + 0.9 * along : 4.3 + 0.8 * along), drawn * (0.25 + 0.55 * along));
    return c * flux * exp(-d2);
}

// MARK: - The sky

float3 heaven(float2 p, constant Frame &f, texture2d<float> noise, Palette pal, float grain, float over, float dropReach, float b_drop, float h_audio, bool fine) {
    float t = f.time.x;
    // The sky wheels around its pole, stars, dust and all.
    float2 q = turn(-turned(f)) * (layer(p, 900, f) - pole); float away = length(q), round = fract(atan2(q.y, q.x) / 6.2831853 + 1);
    // For one bar after the drop the stars draw long, thin arcs. They grow, and then their ends catch up with them.
    float arc = f.mood.z <= 0 ? 0 : smoothstep(0.0, 0.34, 0.06 + dropReach - away) * smoothstep(0.04, 0.55, f.mood.z);
    q += pole;

    // Along the band and across it. It passes the dancer's head on the right, so the face has calm sky behind it.
    float2 r = q - float2(0.128, 0.205), way = float2(0.300, 0.954);
    float u = r.x * way.x + r.y * way.y, v = r.x * way.y - r.y * way.x;
    float2 b = float2(u, v);

    float4 bend = look(b * float2(0.34, 0.50) + 0.21, noise);
    float2 w = fine ? float2(bend.r, look(b * 0.55 + float2(0.63, 0.12), noise).r) - 0.5 : (bend.rg - 0.5);
    float4 n1 = look(b * float2(0.62, 1.00) + w * 0.20 + float2(0.11, 0.47), noise);
    float4 n2 = look(turn(0.6) * b * 1.75 + w * 0.40 + float2(0.71, 0.08), noise);
    float4 n3 = (fine && abs(v) < 0.38) ? look(turn(1.9) * b * 4.1 + w * 0.85 + float2(0.35, 0.92), noise) : float4(n2.g, n2.r, n2.b, 0.5);

    // Light of the stars nobody can tell apart, with the grain of all of them.
    float heart = exp(-(u * u * 17 + v * v * 70)), bulge = exp(-u * u * 6);
    float wide = 0.050 + 0.045 * bulge + 0.03 * w.x;
    float band = exp(-v * v / (wide * wide)), skirt = exp(-abs(v) / (wide * 1.2));
    float lumps = n1.r * 0.44 + n2.r * 0.32 + n3.r * 0.24;
    float dusty = (fine && abs(v) < 0.38) ? look(q * 1.55, noise).a : 0.5;
    float light = band * (0.10 + 1.50 * lumps * lumps) * (0.42 + 0.75 * bulge) + skirt * 0.085 + heart * (0.25 + 1.5 * lumps * lumps);
    light *= 0.74 + 0.52 * dusty;

    // Dust in front of it: one great rift that forks, and threads that leave it at an angle.
    float bow = 0.17 * w.y + 0.050 * (n1.r - 0.5) + 0.030 * (n2.r - 0.5), lane = v - 0.004 - bow, fork = v + 0.030 + 0.10 * u - 0.6 * bow + 0.05 * w.x;
    float soft = n1.r * 0.36 + n2.r * 0.34 + n3.r * 0.30, strand = n1.g * 0.30 + n2.g * 0.34 + n3.g * 0.36;
    float rift = exp(-lane * lane / 0.00042) + 0.55 * exp(-lane * lane / 0.0030) + 0.60 * exp(-fork * fork / 0.00026) * smoothstep(-0.30, 0.10, u);
    float dust = rift * smoothstep(0.40, 0.62, soft * 0.45 + strand * 0.50) * 2.7 + (band + 0.25 * skirt) * smoothstep(0.62, 0.84, strand) * 2.2;
    dust *= mix(0.12, 1.0, smoothstep(-0.27, -0.09, u)); // the air near the ground swallows it
    float3 through = exp(-dust * float3(1.00, 1.24, 1.58));

    float3 warm = mix(float3(1.0, 0.68, 0.34), pure(f.colours[2].rgb), 0.2), cool = mix(float3(0.40, 0.50, 1.0), pure(f.colours[1].rgb), 0.3), pink = mix(float3(1.0, 0.13, 0.36), pal.rose, 0.4);
    float3 c = mix(cool, warm, saturate(0.20 + 1.0 * bulge * band)) * light * 0.66 * through;
    c += float3(0.40, 0.21, 0.13) * band * 0.040 * (1 - through.g) * (0.4 + bulge);
    // Rose clouds of hydrogen where the dust is torn, a breath of mint in the middle of them, and blue swarms of young stars.
    float torn = n2.r * 0.52 + n3.r * 0.36 + n3.g * 0.12, rose = smoothstep(0.53, 0.74, torn) * smoothstep(0.42, 0.70, n1.r * 0.5 + (1 - n1.b) * 0.5) * band * (0.35 + 0.8 * bulge);
    float young = smoothstep(0.46, 0.80, n1.r * 0.6 + n3.b * 0.4) * (0.55 * skirt + 0.45 * band) * (1 - 0.7 * bulge * band);
    c = mix(c, pink * (0.20 + 0.62 * lumps), 0.80 * rose) + float3(0.10, 0.60, 0.50) * rose * smoothstep(0.70, 0.88, torn) * 0.35;
    c += float3(0.13, 0.32, 1.0) * young * 0.42 * mix(0.4, 1.0, through.g) + float3(0.46, 0.17, 0.12) * band * (1 - through.g) * 0.030;

    // Stars. On a hot phone, drop the faintest dense star field while keeping bright stars & drop trails.
    float thick = saturate(light * 0.95) * (0.2 + 0.8 * through.g), near = smoothstep(0.30, 0.0, over);
    float rest = (0.10 + 0.30 * near) * (1 - f.mood.w) * (0.25 + 0.75 * h_audio);
    float3 s = fine ? field_static(away, round, 236, 150, 0.40 + 0.60 * thick, grain, f, rest, h_audio) * 1.35 * (1 - 0.72 * arc) : float3(0);
    s += field_arc(away, round, 104, 6.8, 0.82 + 0.18 * arc, grain * 1.12, arc, f, pal, rest, h_audio) * (1.5 + 3.2 * arc);
    c += s * (1.00 + 0.12 * f.sound.z + 0.75 * f.mood.w) * mix(0.30, 1.0, smoothstep(0.0, 0.16, over));

    // The night itself, and the air that glows green just above the hills.
    float woke = woken_b(b_drop, f);
    c *= (1 - 0.15 * f.mood.w) * (1.04 + 0.68 * woke) * mix(float3(1), float3(1.25, 0.98, 0.70), woke);
    float up = max(0.0, over);
    float3 night = mix(f.colours[0].rgb * 1.10, f.colours[1].rgb * float3(0.42, 0.30, 0.16), exp(-up * 4.6));
    // The air glows in two bands, in slow ripples: teal and green above the hills, amber over it, and rose where the amber ends.
    float waves_r = (fine && up < 0.45) ? look(float2(q.x * 0.35 + t * 0.002, over * 1.7), noise).r : 0.5;
    float tall = (fine && up < 0.45) ? look(float2(p.x * 0.8 + t * 0.004, over * 0.12 + 0.6), noise).r : 0.5;
    float3 green = mix(float3(0.08, 1.0, 0.46), pal.mint * float3(0.45, 1.0, 0.96), 0.45), red = mix(float3(1.0, 0.34, 0.10), pal.rose, 0.25);
    float lively = 0.80 + 0.35 * f.mood.x + 0.5 * woke, rise = up - 0.17 - 0.05 * tall;
    float2 wave = surge_b(b_drop, f); night *= 1 - 0.75 * wave.x;
    c += night + (green * exp(-up * 9.5) * (0.35 + 0.80 * waves_r) * 0.185 + mix(red, pick(pal, 1.9), smoothstep(-0.02, 0.10, rise)) * exp(-rise * rise / 0.0070) * (0.35 + 1.1 * tall * tall) * 0.125) * lively;
    // The drop's wave colours the gas and lights the stars it passes, kept gentle right behind the face.
    if (wave.x > 0.008) {
        float2 dh = p - f.head.xy;
        float headCalm = f.dancer.w > 0.05 ? mix(0.62, 1.0, smoothstep(f.head.z * f.head.z * 1.44, f.head.z * f.head.z * 6.25, dot(dh, dh))) : 1.0;
        c += pick(pal, wave.y) * wave.x * headCalm * (0.068 + 0.92 * dot(c, float3(0.33)) + 0.85 * dot(s, float3(0.33)));
    }
    return c;
}

// MARK: - Things that fall and things that rise

/// A needle of light from a to b, brightest at b. The tail is warm, the head almost green, as meteors are.
inline float3 needle(float2 p, float2 a, float2 b, float thin) {
    float2 ab = b - a, ap = p - a;
    float k = saturate(dot(ap, ab) / max(1e-6, dot(ab, ab)));
    float2 diff = ap - ab * k;
    float w = thin * (0.34 + 0.62 * smoothstep(0.76, 1.0, k));
    float d2 = dot(diff, diff) / (w * w);
    if (d2 > 12.0) return 0;
    float k2 = k * k, k6 = k2 * k2 * k2;
    return exp(-d2) * k2 * (1 - k6 * k6 * k6) * 1.25 * mix(float3(1.0, 0.55, 0.42), float3(0.84, 1.0, 0.92), k);
}

/// A great one. q runs along its way, x from where it began. It burns for 0.6 seconds, and its trail hangs in the air for more than one.
inline float3 fireball(float2 q, float s, float run, float grain, float seed) {
    float k = s / 0.62;
    if (k < 0 || s > 2.0 || abs(q.y) > 0.05 || q.x < -0.03 || q.x > run * 1.15) return 0;
    float go = min(k, 1.0), head = run * go * (1.25 - 0.25 * go), along = saturate(q.x / max(1e-3, head)); float3 c = 0;
    c += needle(q, float2(max(0.0, head - 0.20), 0), float2(head, 0), grain * 2.3) * smoothstep(1.30, 0.85, k) * smoothstep(0.0, 0.1, k) * 3.6;
    float2 dh = q - float2(head, 0);
    float x2 = dot(dh, dh) / (grain * grain);
    if (x2 < 1600.0) {
        float x = sqrt(x2);
        c += float3(0.62, 1.0, 0.82) * (1.3 * exp(-x2 * 0.09) + 0.13 * exp(-x * 0.08)) * smoothstep(1.12, 0.8, k) * smoothstep(0.0, 0.15, k);
    }
    // The wind up there pulls the trail out of shape.
    if (q.x >= 0.0 && q.x <= head + 0.004) {
        float old = max(0.0, s - q.x / run * 0.5), bent = old * old * (0.010 * sin(q.x * 21 + seed) + 0.006 * sin(q.x * 47 + seed * 3)), w = grain * (0.60 + 2.8 * old), y = (q.y - bent) / w;
        if (abs(y) < 7.0) {
            c += (along < 0.5 ? mix(float3(0.62, 0.30, 1.0), float3(1.0, 0.36, 0.52), along * 2) : mix(float3(1.0, 0.36, 0.52), float3(0.40, 1.0, 0.72), along * 2 - 1)) * (0.62 + 0.38 * sin(q.x * 61 + seed) * sin(q.x * 143 + seed * 2)) * (exp(-y * y) * 0.80 / (1 + 1.3 * old) + 0.05 * exp(-abs(y) * 0.5)) * smoothstep(0.0, 0.12, along) * smoothstep(head + 0.004, head - 0.01, q.x) * (0.35 + 0.65 * along) * smoothstep(1.55, 0.25, old);
        }
    }
    return c;
}

float3 falling(float2 p, constant Frame &f, float grain, float h_audio, bool fine) {
    float3 c = 0; float beat = max(0.5, f.beat.w);
    // Now and then a single one, once in two bars at most. Thin, quick, gone. Smooth energy gate prevents off-beat pops.
    if (p.y > 0.05 && h_audio > 0.01) {
        float a = f.beat.y / 8, n = floor(a); float3 h = hash23(float2(n, 3)), g = hash23(float2(n + 40, 9));
        float k = ((a - n) * 8 - floor(1 + h.z * 6)) / beat / (0.40 + 0.25 * g.x);
        float show = smoothstep(g.y - 0.02, g.y + 0.08, 0.40 + 0.45 * f.mood.x) * h_audio;
        if (k > 0 && k < 2.4 && show > 0.001) {
            float2 from = float2((h.x - 0.5) * f.view.x * 1.1, 0.30 + 0.18 * h.y), to = from + float2(from.x > 0 ? 1 : -1, -0.35 - 0.4 * g.z) * (0.15 + 0.10 * g.x);
            c += needle(p, mix(from, to, max(0.0, k - 0.55)), mix(from, to, min(k, 1.0)), grain) * (k < 1 ? smoothstep(0.0, 0.25, k) : exp(-(k - 1) * 4)) * smoothstep(2.4, 1.9, k) * show * 1.6;
        }
    }
    // In a song with some life in it, a great one on every fourth bar, always from another side.
    if (f.mood.x > 0.45 && f.mood.z < 0.02) {
        float a = f.beat.y / 16, n = floor(a), s = ((a - n) * 16 - 8) / beat;
        if (s > 0 && s < 2.0) {
            float3 h = hash23(float2(n + 5, 71));
            float to = h.x < 0.5 ? -1 : 1; float2 from = float2(-to * f.view.x * (0.05 + 0.25 * h.y), 0.47), way = normalize(float2(to, -0.25 - 0.45 * h.z)), d = p - from;
            c += fireball(float2(dot(d, way), d.x * way.y - d.y * way.x), s, 0.30, grain * 0.85, n) * smoothstep(0.45, 0.6, f.mood.x);
        }
    }
    // The one that greets you when the room has gone.
    float hello = (f.time.y - 2.7) / 0.75;
    if (hello > 0 && hello < 2.4 && p.y > 0.24) {
        float2 from = float2(f.view.x * 0.46, 0.48), to = float2(-f.view.x * 0.40, 0.31);
        c += needle(p, mix(from, to, max(0.0, hello - 0.5)), mix(from, to, min(hello, 1.0)), grain * 1.2) * (hello < 1 ? smoothstep(0.0, 0.2, hello) : exp(-(hello - 1) * 4)) * smoothstep(2.4, 1.9, hello) * 2.4;
    }
    // The shower at the drop. All of them come from one point, high above the dancer.
    if (f.mood.z > 0) {
        float2 from = float2(0.030, 0.445), d = p - from; float r = length(d), age = (1 - f.mood.z) * 8 / beat;
        if (r < 0.62) {
            float round = atan2(d.y, d.x) / 6.2831853 + 0.5;
            for (int j = 0; j < (fine ? 2 : 1); j++) {
                // Many small ones: thin, short, faint.
                float many = 19 + j * 8, g = round * many, i = floor(g), wait = pow(max(1e-5, hash21(float2(i, j * 5 + 2))), 1.6) * 0.95, a = age / 1.15 - wait, n = floor(a);
                if (n < 0) continue;
                float3 h = hash23(float2(i + many * 3, n + j * 9)); float left = 1 - (n + wait) * 1.15 * beat / 8, k = (a - n) * 1.15 / (0.26 + 0.22 * h.x);
                if (k > 2.2 || left < 0 || h.z > 0.20 + 0.80 * left) continue;
                float start = 0.03 + 0.34 * h.y * h.y, end = start + 0.07 + 0.17 * h.x;
                if (r < start - 0.015 || r > end + 0.015) continue;
                float angle = ((i + 0.5 + (h.y - 0.5) * 0.5) / many - 0.5) * 6.2831853;
                float2 way = float2(cos(angle), sin(angle)), q = float2(dot(d, way), d.x * way.y - d.y * way.x);
                if (abs(q.y) > grain * 4.5) continue;
                // None of them crosses a face.
                bool crosses = false;
                for (int o = 0; o < friends(f); o++) { float2 face = f.heads[o].xy - from; float clear = max(0.05, f.heads[o].z * 1.7) * sure(f, o), past = dot(face, way); crosses = crosses || (abs(face.x * way.y - face.y * way.x) < clear && end > past - clear); }
                if (crosses) continue;
                c += needle(q, float2(mix(start, end, max(0.0, k - 0.6)), 0), float2(mix(start, end, min(k, 1.0)), 0), grain * (0.70 + 0.25 * h.x)) * (k < 1 ? smoothstep(0.0, 0.15, k) : exp(-(k - 1) * 4)) * (0.55 + 1.1 * h.x * h.x);
            }
        }
        // Three great ones: on the drop, two beats later, and on the next bar.
        const float2 ways[3] = { float2(-0.755, -0.656), float2(0.545, -0.838), float2(-0.940, -0.341) };
        int bigN = fine ? 3 : 2;
        for (int i = 0; i < bigN; i++) {
            float2 q = float2(dot(d, ways[i]), d.x * ways[i].y - d.y * ways[i].x) - float2(0.055, 0);
            c += fireball(q, age - (i == 2 ? 4 : i * 2) / beat - 0.03, i == 0 ? 0.40 : i == 1 ? 0.34 : 0.30, grain * (i == 0 ? 1.15 : 0.9), i * 2.1);
        }
    }
    return c;
}

/// One spark of a bar: when it leaves in beats, how long it flies in beats, and where its star will be. Some bars have none, some five.
struct Spark { float start, flight, big, seed; float2 star; bool is; };
inline Spark spark_of_n(float n, bool falls, float barChance, float xOff, float i, constant Frame &f) {
    float3 h = hash23(float2(i + 3, n * 1.7 + 5)), g = hash23(float2(i + 31, n * 2.3 + 1)); Spark s;
    s.is = falls || g.x < barChance;
    s.start = falls ? 0.45 * h.x : 3.1 * h.x; s.flight = 3.0 * (0.80 + 0.45 * h.y); s.big = 0.80 + 0.75 * g.y * g.y; s.seed = h.z * 6.28 + i;
    s.star = float2(-f.view.x * 0.41 + (i + 0.36 * (g.z - 0.5)) * f.view.x * 0.175 + xOff, 0.300 + 0.165 * fract(h.y * 7 + i * 0.41));
    return s;
}

/// The one idea of this world. Sparks leave the fire on curls of warm air, slow down and go out, and a moment later they come back on as stars.
float3 rising(float2 p, constant Frame &f, Palette pal, float grain, float h_audio, bool fine) {
    float3 c = 0, flame = ember(f); float2 hot = hearth(f) + float2(0, 0.030); float t = f.time.x, bar = floor(f.beat.y / 4), now = f.beat.y - bar * 4;
    int lasting = fine ? 4 : 2; float wide = f.view.x * 0.175;
    // Every star has a column to itself, so a pixel only looks at one of each bar.
    if (p.y > 0.265) for (int b = 0; b < lasting; b++) {
        float n = fmod(bar - b + 256, 256.0);
        float xOff = 0.040 * (hash11(n + 0.7) - 0.5);
        float i = round((p.x + f.view.x * 0.41 - xOff) / wide); if (i < 0 || i > 4 || (!fine && fmod(i, 2.0) == 1)) continue;
        bool falls = fmod(n, 8.0) == 5;
        Spark s = spark_of_n(n, falls, 0.30 + 0.52 * hash11(n + 0.3), xOff, i, f);
        float age = now + b * 4, life = (age - s.start - s.flight * 1.22) / max(0.5, f.beat.w); if (!s.is || life < 0) continue;
        float2 dr = p - s.star; float r2 = dot(dr, dr); if (r2 > 0.001089) continue;
        float r = sqrt(r2), d = r / (grain * s.big), spark = life * 2.6 * exp(1 - life * 2.6), shine = 0.76 + 0.24 * (0.3 + 0.7 * h_audio) * sin(t * (4 + fract(s.seed) * 3) + s.seed), lasts = smoothstep(lasting * 4 - 0.2, lasting * 4 - 5.0, age);
        c += smoothstep(0.0, 0.22, life) * lasts * (float3(0.80, 0.91, 1.0) * exp(-d * d * 0.30) * (1.6 * shine + 3.0 * spark) + mix(float3(0.55, 0.75, 1.0), pick(pal, 3.4), 0.6 * saturate(spark)) * exp(-d * 0.20) * (0.06 + 0.38 * spark) * smoothstep(0.033, 0.012, r));
    }
    // On their way. Hoist per-bar constants outside the 10-spark loop.
    float calmSpark = 0.22 + 0.78 * h_audio;
    if (p.x < f.view.x * 0.36 && p.y > hot.y - 0.01) {
        float nb[2] = { fmod(bar + 256, 256.0), fmod(bar - 1 + 256, 256.0) };
        bool fb[2] = { fmod(nb[0], 8.0) == 5, fmod(nb[1], 8.0) == 5 };
        float cb[2] = { 0.30 + 0.52 * hash11(nb[0] + 0.3), 0.30 + 0.52 * hash11(nb[1] + 0.3) };
        float xb[2] = { 0.040 * (hash11(nb[0] + 0.7) - 0.5), 0.040 * (hash11(nb[1] + 0.7) - 0.5) };
        float wb[2] = { 0.30 * (hash11(nb[0] + 0.9) - 0.42), 0.30 * (hash11(nb[1] + 0.9) - 0.42) };
        for (int j = 0; j < 10; j++) {
            if (!fine && (j & 1)) continue; // a hot phone flies every second one
            int b = j / 5; float i = j - b * 5;
            float n = nb[b];
            float3 h = hash23(float2(i + 3, n * 1.7 + 5));
            float startT = fb[b] ? 0.45 * h.x : 3.1 * h.x, flight = 3.0 * (0.80 + 0.45 * h.y);
            float age = now + b * 4 - startT, k = age / flight;
            if (age < 0 || k > 1.25) continue;
            float3 g = hash23(float2(i + 31, n * 2.3 + 1));
            if (!fb[b] && g.x >= cb[b]) continue;
            float starY = 0.300 + 0.165 * fract(h.y * 7 + i * 0.41);
            float from = hot.y, head = min(k, 1.0), high = mix(from, starY, 1 - (1 - head) * (1 - head)), behind = high - p.y;
            if (behind > 0.17 || behind < -0.05) continue;
            float seed = h.z * 6.28 + i, big = 0.80 + 0.75 * g.y * g.y;
            float starX = -f.view.x * 0.41 + (i + 0.36 * (g.z - 0.5)) * wide + xb[b];
            float wind = wb[b], start = hot.x + 0.045 + 0.050 * (fract(seed * 0.37) - 0.5);
            float bend = 0.021 * sin(head * 12 + seed) + 0.008 * sin(head * 27 + seed * 2) + wind * head;
            float2 end = float2(mix(start, starX, head * (1.35 - 0.35 * head)) + bend * smoothstep(0.0, 0.12, head) * (1 - head), high);
            if (abs(p.x - end.x) > 0.10) continue;
            float when = 1 - sqrt(max(0.0, 1 - saturate((p.y - from) / (starY - from)))), curl = 0.021 * sin(when * 12 + seed) + 0.008 * sin(when * 27 + seed * 2) + wind * when;
            float x = mix(start, starX, when * (1.35 - 0.35 * when)) + curl * smoothstep(0.0, 0.12, when) * (1 - when);
            float side = abs(p.x - x) / (grain * big * (0.35 + 0.65 * exp(-max(0.0, behind) * 22)));
            float hot_ = smoothstep(0.75, 0.10, k), out = smoothstep(1.12, 0.86, k);
            float hueK = 3.6 * smoothstep(0.18, 1.08, k);
            float3 glow_ = pick(pal, hueK);
            float tail = smoothstep(-0.004, 0.006, behind) * exp(-max(0.0, behind) * mix(26.0, 48.0, k));
            c += mix(glow_, pick(pal, hueK + 1.1), saturate(behind * 13)) * tail * smoothstep(0.17, 0.12, behind) * (0.75 + 0.25 * sin(when * 70 + seed)) * (exp(-side * side * 0.8) * 1.5 + exp(-side * 0.35) * 0.05) * (0.35 + 0.65 * out) * smoothstep(1.25, 0.95, k) * calmSpark;
            float d = length(p - end) / (grain * big * 1.25);
            c += mix(glow_, float3(1.0, 0.86, 0.62), 0.5 * hot_) * (exp(-d * d * 0.5) * 4.0 + exp(-d * 0.22) * 0.34 * smoothstep(0.05, 0.03, abs(behind))) * out * (0.88 + 0.12 * sin(t * 11 + seed)) * calmSpark;
        }
    }
    // Small ones by the dozen, close to the fire. They fly with the song, so they hang in the air while it holds its breath.
    float2 near = p - hearth(f); float climb = near.y;
    if (climb > 0 && climb < 0.42 && abs(near.x - climb * 0.10) < 0.05 + climb * 0.35) {
        float2 q = float2((near.x + 0.016 * sin(p.y * 21 + t * 1.1) * saturate(climb * 9)) / (0.35 + climb * 2.2), climb * 1.0 - f.time.z * 0.15625); float cells = 24; float2 g = q * float2(9, cells), i = floor(g); float3 h = hash23(i + 9.0);
        // Once in eight bars a log falls, and a whole fountain goes up.
        float falls = fmod(bar + 256, 8.0) == 5 ? smoothstep(0.0, 0.25, now) * smoothstep(4.0, 1.5, now) : 0, many = smoothstep(0.0, 0.12, 0.36 + 0.25 * f.mood.x + 0.55 * falls - h.z);
        if (many > 0) {
            float2 o = (g - i - 0.5 - (h.xy - 0.5) * float2(0.7, 0.5)); o.x *= (0.35 + climb * 2.2) / 9; o.y /= cells * (1 + 2.0 * f.mood.z * f.mood.z);
            float sz = grain * (0.75 + 0.45 * h.x), d2 = dot(o, o) / (sz * sz);
            if (d2 < 10.0) c += mix(flame, float3(1.0, 0.68, 0.35), h.y) * exp(-d2) * many * 2.4 * smoothstep(0.42 * (0.35 + 0.65 * h.x), 0.05, climb) * smoothstep(0.0, 0.03, climb) * (0.75 + 0.25 * h_audio * sin(t * 9 + h.x * 40)) * calmSpark;
        }
    }
    return c;
}

/// The tips of large flames, close to us. q in heights of the flames, from the middle of the fire. rgb light, a how much they hide.
/// White at the foot, torn into tongues further up, with gaps you can see the dark through.
inline float4 flames(float2 q, float blaze, constant Frame &f, texture2d<float> noise, float h_audio) {
    if (q.x > 1.15 || q.y > 1.55) return 0;
    float t = f.time.x, y = max(0.0, q.y), calm = 0.32 + 0.68 * h_audio;
    float swing = (look(float2(q.x * 0.07 + 0.2, y * 0.08 - t * 0.10), noise).r - 0.5) * calm;
    // Hot air drags the tongues up and lets them swing, more the higher they are.
    float x = q.x + (swing * 0.95 - 0.13 * lean(f)) * smoothstep(0.1, 1.0, y);
    float big = (look(float2(x * 0.46 + 0.1, y * 0.075 - t * 0.17), noise).r - 0.5) * calm;
    float4 small = look(float2(x * 0.95 + 0.5 + big * 0.12, y * 0.21 - t * 0.44), noise);
    float body = 1.02 - y / (0.50 + 0.26 * min(1.8, blaze)) - x * x * 1.5 + big * 3.1 * smoothstep(0.0, 0.40, y) + (small.r - 0.5) * 2.3 * calm * smoothstep(0.05, 0.60, y) - smoothstep(0.50, 0.90, mix(0.5, small.b, calm)) * 0.70 * smoothstep(0.10, 0.45, y);
    body = min(body, min((0.96 - q.x) * 2.2, (1.30 - y) * 1.6) + 0.5 * big);
    float skin = smoothstep(0.0, 0.30, body); if (skin <= 0) return 0;
    float heat_ = body * (1.10 - 0.70 * y) + 0.55 * exp(-y * y * 9.0 - x * x * 1.6);
    // Deep red where a flame ends, orange inside, gold further in, nearly white where it burns.
    float3 c = mix(float3(1.0, 0.16, 0.03) * 0.45, float3(1.0, 0.30, 0.025) * 1.05, smoothstep(0.02, 0.26, heat_));
    c = mix(c, float3(1.0, 0.56, 0.09) * 1.60, smoothstep(0.28, 0.85, heat_)); c = mix(c, float3(1.0, 0.86, 0.50) * 2.7, smoothstep(0.85, 1.55, heat_));
    return float4(c * skin * min(1.25, 0.62 + 0.38 * blaze), skin * 0.95);
}

// MARK: - The land

inline float ridge(float x, float seed) { return sin(x * 3.1 + seed * 6.3) * 0.5 + sin(x * 7.3 + seed * 11 + 1.3) * 0.28 + sin(x * 16.7 + seed * 5) * 0.12; }

/// One pine, nearly black and out of focus. q from its foot. Along the trunk a line of noise says how far each branch reaches,
/// so no two are alike, no two have the same distance, and here and there the sky looks through. Branches sink the lower they are.
inline float pine(float2 q, float tall, float seed, float soft, texture2d<float> noise, bool fine) {
    float h = q.y / tall, x = abs(q.x) / tall;
    if (h < -0.02 || h > 1.02 || x > 0.20) return 0;
    float low = 1 - saturate(h), side = q.x < 0 ? 0.0 : 0.41, y = h + x * (0.42 + 0.80 * low);
    y += 0.036 * (look(float2(y * 0.8 + side, seed), noise).r - 0.5);
    float limb = look(float2(y * 0.100 + side, (floor(seed * 400) + 0.5) / 512), noise).a;
    float other = look(float2((y + x * 0.35) * 0.073 + side * 2, (floor(seed * 900) + 0.5) / 512), noise).a;
    float twig = fine ? look(float2(y * 0.43 + side, x * 1.7 + seed), noise).a - 0.5 : 0.0;
    limb = max(limb * limb, 0.85 * other * other);
    float reach = 0.158 * pow(max(1e-4, low), 0.90) * smoothstep(0.0, 0.14, h) * (0.07 + 0.93 * limb + 0.20 * twig * sqrt(max(0.0, limb))) + 0.0042 * (0.25 + low);
    return smoothstep(soft / tall, -soft / tall, x - reach);
}

/// The upper edge of a forest, 0…1. Random heights at two distances from each other, in clumps and clearings, so nobody can count the trees.
inline float canopy(float x, float cells, float seed, texture2d<float> noise) {
    float a = look(float2(x * cells + seed, 0.13770), noise).a, b = look(float2(x * cells * 1.43 + seed * 3, 0.61426), noise).a, clump = look(float2(x * cells * 0.42 + seed, 0.29), noise).r;
    return (0.16 + 1.05 * clump * clump) * (0.34 + 0.66 * max(a * a, 0.80 * b * b)) + 0.10 * clump;
}

/// The wind: one wave a bar runs through the grass from the fire to the woods. 1 where it is right now.
inline float gust(float x, float down, constant Frame &f) {
    float w = (x + down * 0.55 + 0.42 - f.beat.z * 1.45) / 0.100;
    return exp(-w * w) * (0.45 + 0.50 * f.sound.w) * smoothstep(0.0, 0.2, f.sound.w);
}

/// One tuft of grass: a dozen blades that fan out from one root and bend in the wind. q in heights of the tuft, from its root. x light, more
/// towards the tips, y cover. All blades cost one look, because the place in the fan says which one it is.
inline float2 tuft(float2 q, float bend, float seed, float soft) {
    if (q.y <= 0 || q.y > 1) return 0;
    float fan = 0.050 + 0.27 * q.y, k = (q.x - bend * q.y * q.y) / fan; if (abs(k) > 1) return 0;
    float b = k * 8, i = floor(b), own = hash11(i + 9 + seed * 77), other = fract(own * 17.3), h = q.y / ((0.45 + 0.55 * own) * (1 - 0.40 * k * k)); if (h > 1) return 0;
    float wide = 0.0105 * (1 - h * h), least = max(wide, soft * 0.75), cover = smoothstep(least + soft, least - soft, abs(b - i - 0.5 - (other - 0.5) * 0.5) * fan / 8) * min(1.0, (wide + soft * 0.35) / least);
    return float2(cover * h * (0.25 + 0.75 * h) * (0.30 + 0.70 * other), cover);
}

/// Tufts in rows that overlap, with gaps between them. down is how far below the far edge of the meadow we are. x light, y cover.
inline float2 grass(float x, float down, float px, float blow, constant Frame &f, bool fine) {
    const float a = 0.050, grow = 1.17; int sets = fine ? 3 : 2, rows = fine ? 3 : 2;
    float row = floor(log(max(down, 0.0) / a + 1) / log(grow)), light = 0, left = 1, t = f.time.x;
    for (int n = rows; n >= 1 && left > 0.03; n--) {
        float j = row + n, size = a * pow(grow, j), tall = size * 0.40, y = (size - a - down) / tall; if (y > 1) continue;
        for (int s = 0; s < sets; s++) {
            // Short ones close together, taller ones here and there.
            float apart = s == 0 ? 0.44 : s == 1 ? 0.71 : 1.13, g = x / (tall * apart) + hash11(j * 3 + s + 3) * 9, i = floor(g); float3 r = hash23(float2(i + s * 31, j)); if (r.z > (s == 0 ? 0.95 : 0.62)) continue;
            float high = (s == 0 ? 0.26 : s == 1 ? 0.44 : 0.62) + 0.38 * r.x * r.x;
            float2 c = tuft(float2((g - i - 0.5 - (r.y - 0.5) * 0.30) * apart, y) / high, (r.y - 0.5) * 0.55 + 0.05 * sin(t * 1.1 + x * 9 + r.x * 6) + 0.34 * blow, r.x + r.y * 3, px / (tall * high) * 0.8);
            light += c.x * left * (0.45 + 0.55 * r.y); left *= 1 - c.y * 0.94;
        }
    }
    return float2(light, 1 - left);
}

/// Fireflies, one in some cells of a grid. They drift, and they glow in soft waves that run over the meadow with the beat.
/// Warm green and gold, whiter in the middle and greener outside. big is the size of the light, soft its halo.
inline float3 flies(float2 q, float cells, float share, float big, float soft, float seed, float woke, constant Frame &f, float h_audio) {
    float2 g = q * cells, i = floor(g); float3 h = hash23(i + seed);
    if (h.z > share) return 0;
    // Most of a cell is out of reach for the one that lives in it.
    float2 to = g - i - 0.5 - (h.xy - 0.5) * 0.32; if (dot(to, to) > 0.1024) return 0;
    float t = f.time.x; float3 k = hash23(i * 1.7 + seed + 40);
    float driftAmp = 0.085 * (0.28 + 0.72 * h_audio);
    to -= float2(sin(t * (0.23 + 0.25 * h.x) + h.y * 6.28) + 0.5 * sin(t * (0.71 + 0.4 * k.x) + k.y * 6.28), sin(t * (0.29 + 0.25 * h.y) + h.x * 6.28) + 0.5 * sin(t * (0.63 + 0.4 * k.y) + k.x * 6.28)) * driftAmp;
    float r2 = dot(to, to); if (r2 > 0.0361) return 0; // 0.19^2
    float r = sqrt(r2), d = r / cells, round = smoothstep(0.19, 0.0, r);
    float since = fract(f.beat.y * 0.25 - q.x * 0.9 - q.y * 0.4 - 0.22 * k.z), wavePulse = smoothstep(0.0, 0.09, since) * exp(-since * 3.0) * 1.7;
    float pulse = mix(0.32, max(0.13, wavePulse), 0.15 + 0.85 * h_audio);
    pulse = mix(pulse, 1.45, woke) * (1 - 0.75 * f.mood.w);
    float3 green = float3(0.62, 1.0, 0.14), gold = float3(1.0, 0.62, 0.14), tone = h.x < 0.12 ? float3(0.16, 1.0, 0.74) : mix(green, gold, smoothstep(0.10, 0.52, h.y));
    float core = exp(-d * d / (big * big));
    return (mix(tone, float3(1.0, 0.95, 0.70), 0.45 * core) * core * 3.0 + tone * float3(0.75, 1.0, 0.8) * exp(-d / soft) * 0.42) * pulse * round * (0.55 + 0.45 * k.x);
}

/// How still a hand is held: 1 at rest, 0 in the air. Fireflies come to a hand like that.
inline float still(constant Frame &f, int hand, float w0) {
    float sum = w0;
    for (int i = 3; i <= 6; i += 3) { float4 a = f.trail[hand * 16 + i]; sum += a.z < 0 ? 1 : a.w; }
    return smoothstep(0.30, 0.10, sum * (1.0 / 3.0)) * sure(f, hand / 2);
}

/// A small tent with the lamp still on. q in heights of the tent, from the middle of its front.
inline float4 tent(float2 q, float px, float lamp, float3 warm) {
    if (q.y < -0.4 || q.y > 1.5 || abs(q.x - 0.4) > 2.2) return 0;
    float face = min(q.y, (0.66 * (1 - q.y) - abs(q.x)) * 0.83), flank = min(min(q.y - 0.10 * (q.x - 0.6), 1 - 0.10 * q.x - q.y), min((q.x - 0.66 * (1 - q.y)) * 0.83, (1.72 - 0.58 * q.y - q.x) * 0.86));
    float a = smoothstep(-px, px, face), b = smoothstep(-px, px, flank), in = exp(-dot(q - float2(0.15, 0.22), q - float2(0.15, 0.22)) * 1.5);
    float3 c = warm * lamp * (a * (0.35 + 1.0 * in) * (1 - 0.6 * smoothstep(0.05, 0.0, abs(q.x) - 0.01)) + b * (1 - a) * (0.10 + 0.42 * in));
    return float4(c, max(a, b));
}

// MARK: - Behind the dancer

float4 back(float2 p, constant Frame &f, texture2d<float> noise) {
    bool fine = f.view.w > 0.55;
    float grain = f.view.y / mix(0.36, 0.5, saturate((f.view.w - 0.4) / 0.3)), side = f.view.x * 0.5, hz = f.veil.z - 0.035, blaze = fire(f), t = f.time.x, h_audio = heard(f);
    float3 flame = ember(f), blue = f.colours[1].rgb * float3(0.62, 0.50, 0.30); float2 hot = hearth(f);
    Palette pal = make_palette(f);
    float dReach = drop_reach(f);
    float b_drop = f.mood.z > 0 ? dReach - length(p - float2(0.030, 0.445)) : -9.0;

    // The land, from near to far, so the sky is only painted where it shows.
    float3 c = 0; float open = 1;

    // Pines at the edges frame the picture, close to us, out of focus and nearly black.
    float2 q = layer(p, 3.0, f); float tree = 0;
    if (abs(p.x) > side - 0.17) {
        tree = p.x < 0 ? pine(q - float2(-side + 0.002, hz - 0.095), 0.62, 0.3135, grain * 3.2, noise, fine)
                       : max(pine(q - float2(side - 0.004, hz - 0.075), 0.46, 0.7715, grain * 3.0, noise, fine), pine(q - float2(side - 0.092, hz - 0.045), 0.20, 0.5372, grain * 2.2, noise, fine));
        float2 to = q - hot; float dd = dot(to, to);
        c = (blue * 0.065 + float3(0.0016, 0.0028, 0.0044) + flame * blaze * 0.00022 / (0.02 + dd * dd)) * tree; open = 1 - tree;
    }

    // The meadow: dark, with a breath of teal mist at its far end. Grass only shows where the fire reaches it.
    float2 g = layer(p, 1.6, f); float edge = hz - 0.045 + 0.006 * ridge(g.x * 1.6, f.time.w + 2);
    if (open > 0.004 && g.y < edge + 0.006) {
        edge += 0.0055 * look(float2(g.x * 0.9, 0.29395), noise).a; float down = max(0.0, edge - g.y), over_ = smoothstep(-grain * 1.5, grain, edge - g.y);
        float4 turf = look(float2(g.x * 0.16 / (down + 0.06), 0.05 / (down + 0.06)) + 0.4, noise);
        float straw = fine ? look(float2(g.x * 0.150 / (down + 0.07), log(down / 0.05 + 1) * 0.085), noise).a : turf.a;
        float blow = gust(g.x, down, f), woke = woken_b(b_drop, f);
        float2 to = (g - float2(hot.x, -0.50)) / float2(0.150, 0.095); float away_ = length(to), lit = blaze * 3.4 * exp(-away_ * 1.25), patch = smoothstep(0.25, 0.75, turf.r);
        float3 warm = mix(mix(flame, float3(1.0, 0.68, 0.35), 0.25), pick(pal, 1.6), smoothstep(1.2, 3.2, away_)), grassy = float3(0.0018, 0.0042, 0.0050) * (0.25 + 0.8 * patch) * (0.50 + 0.7 * straw * straw);
        // The wave of wind turns the pale side of the grass up. Mist holds the light of the sky.
        grassy += float3(0.022, 0.038, 0.034) * blow * straw * straw * (0.25 + patch) + pure(f.colours[4].rgb) * float3(0.006, 0.026, 0.024) * exp(-down * 34) * (0.35 + turf.g);
        grassy += warm * lit * (0.004 + 0.022 * straw * patch) + float3(1.0, 0.55, 0.17) * (0.004 + 0.10 * straw) * exp(-length((g - float2(-side * 0.55, hz - 0.060)) * float2(1, 2.2)) * 42);
        // Fireflies light the grass below them, wave after wave.
        float since = fract(f.beat.y * 0.25 - g.x * 0.9 - g.y * 0.4 - 0.11), sweep = smoothstep(0.0, 0.10, since) * exp(-since * 3.6) * (1 - 0.75 * f.mood.w) * (0.20 + 0.80 * h_audio) + woke * 0.6;
        grassy += float3(0.022, 0.026, 0.005) * sweep * straw * smoothstep(0.42, 0.62, turf.g);
        float2 wave = surge_b(b_drop, f); if (wave.x > 0.01) grassy += pick(pal, wave.y) * wave.x * (0.008 + 0.060 * straw);
        float near = smoothstep(2.9, 1.7, away_);
        if (near > 0) {
            float2 blade = grass(g.x, down, grain, blow, f, fine);
            grassy = mix(grassy, warm * lit * (0.004 + (2.1 + 1.8 * blow) * blade.x), blade.y * near);
            // Dew holds a grain of every colour.
            if (fine) {
                float2 dew = g * float2(210, 150); float3 drop = hash23(floor(dew) + 3.0);
                if (drop.z < 0.020) { float2 z = fract(dew) - 0.5; float sp = 0.5 + 0.5 * sin(t * (1.2 + drop.y) + drop.x * 40); float sp2 = sp * sp; grassy += pick(pal, drop.x * 6 + t * 0.5 + g.x * 9) * exp(-dot(z, z) * 14) * lit * 0.55 * near * sp2 * sp2; }
            }
        }
        // Everybody's shadow falls away from the fire.
        if (p.y > f.veil.w - 0.07 && p.y < f.veil.w + 0.15) {
            float2 away = normalize(float2(0.30, 0.13)); float shade = 0;
            for (int i = 0; i < hands(f); i++) {
                float4 both = f.steps[i / 2]; float2 foot = i & 1 ? both.zw : both.xy, s = p - float2(foot.x, min(both.y, both.w) - 0.02); if (s.x < -0.05 || s.x > 0.28 || s.y < -0.05 || s.y > 0.14) continue;
                float k = clamp(dot(s, away), 0.0, 0.26), w = 0.016 + k * 0.10; float2 off = (s - away * k) * float2(1, 1.7);
                shade = max(shade, exp(-dot(off, off) / (w * w)) * (1 - k * 3.2) * sure(f, i / 2));
            }
            grassy *= 1 - 0.80 * shade;
        }
        c += grassy * over_ * open; open *= 1 - over_;
    }

    if (open > 0.004) {
        float2 s = layer(p, 2.4, f) - float2(-side * 0.60, hz - 0.048);
        float4 camp = tent(s / 0.030, grain / 0.030, 0.80 + 0.12 * (0.25 + 0.75 * h_audio) * sin(t * 0.9) + 0.10 * f.sound.y, float3(1.0, 0.55, 0.17));
        c += camp.rgb * open; open *= 1 - camp.a;
    }

    // Two wooded hills, and mist that lies between them.
    float2 k = layer(p, 7, f), m = layer(p, 14, f);
    float high1 = hz - 0.040 + 0.030 * ridge(k.x * 1.7, f.time.w), high2 = hz + 0.018 + 0.050 * ridge(m.x * 1.15 + 2, f.time.w * 1.7 + 0.4);
    if (open > 0.004 && min(k.y - high1 - 0.080, m.y - high2 - 0.024) < 0) {
        // Mist creeps through the valley and takes its colour from the air above it.
        float4 creep = look(float2(k.x * 0.42 + t * 0.0035, k.y * 1.5 + 0.3), noise); float3 haze = mix(pure(f.colours[4].rgb) * float3(0.016, 0.080, 0.086), pick(pal, 4.1) * 0.085, saturate(0.40 + 0.9 * (creep.g - 0.5)));
        float a = smoothstep(grain * 2.2, -grain * 1.2, k.y - high1 - 0.070 * canopy(k.x, 0.30, f.time.w, noise)), mist = exp(-max(0.0, k.y - (hz - 0.050)) * 44) * (0.35 + 1.3 * creep.r);
        c += (blue * 0.055 + float3(0.0014, 0.0026, 0.0040) + haze * 0.75 * mist * mist) * a * open; open *= 1 - a;
        if (open > 0.004) {
            a = smoothstep(grain * 1.6, -grain, m.y - high2 - 0.020 * canopy(m.x, 0.95, f.time.w + 0.37, noise));
            float down = high2 + 0.006 - m.y, slope = fine ? look(float2(m.x * 1.1, m.y * 0.6 + m.x * 0.2) + 0.6, noise).a * look(m * 1.7, noise).r : 0.28; mist = exp(-max(0.0, m.y - (hz - 0.010)) * 36) * (0.20 + 1.7 * creep.r * creep.r);
            c += (blue * (0.050 + 0.16 * slope * smoothstep(0.0, 0.014, down)) + haze * 1.25 * mist) * a * open; open *= 1 - a;
        }
    }

    if (open > 0.004) c += (heaven(p, f, noise, pal, grain, p.y - hz, dReach, b_drop, h_audio, fine) + falling(p, f, grain, h_audio, fine)) * open;
    if (p.y < -0.20 && p.x < -0.05) { float4 burn = flames((p + f.eye.xy * 0.8 - hot) / float2(0.155, 0.180), blaze, f, noise, h_audio); c = c * (1 - burn.a) + burn.rgb; }
    c += rising(p, f, pal, grain, h_audio, fine);
    if (p.y < 0.03) {
        float below = smoothstep(0.02, -0.07, p.y), woke = woken_b(b_drop, f);
        c += flies(layer(p, 2.2, f) + 0.37, 9.5, 0.66, grain * 1.7, 0.0120, 17, woke, f, h_audio) * below;
        if (fine) {
            if (p.y > hz - 0.10) c += flies(layer(p, 5, f), 22, 0.50, grain * 0.85, 0.0040, 3, woke, f, h_audio) * smoothstep(hz - 0.10, hz - 0.03, p.y) * below * 0.8;
            c += flies(turn(0.4) * layer(p, 3.2, f) + 0.71, 15, 0.50, grain * 1.2, 0.0070, 29, woke, f, h_audio) * below * 0.9;
        }
    }
    return float4(max(float3(0.0), c), 1);
}

// MARK: - Around the dancer

/// Fast 2-segment spark ribbon for hot phones (q <= 0.55) and 3–4 person parties: 1-load f.reach reject, 3 loads, zero sqrt/pow/sin/texture.
inline float3 spark_ink_fast(float2 p, constant Frame &f, int hand, float3 warmC, float3 midC, float3 coolC) {
    float4 box = f.reach[clamp(hand, 0, 7)];
    if (any(box != 0) && (box.z < box.x || any(p < box.xy - 0.044) || any(p > box.zw + 0.044))) return 0;
    constant float4 *at = f.trail + hand * 16;
    float4 a = at[0], b = at[6], d = at[12];
    if (a.z < 0 && b.z < 0) return 0;

    float least = 1e9, sum = 0; float2 old = 0;
    if (a.z >= 0 && b.z >= 0) {
        float2 v = b.xy - a.xy, o = p - a.xy;
        float t_ = saturate(dot(o, v) / max(1e-9, dot(v, v))); o -= v * t_;
        float far = dot(o, o);
        if (far < 0.0025) { float w = 1.0 / ((far + 2e-6) * (far + 2e-6)); sum += w; old += w * mix(a.zw, b.zw, t_); least = far; }
    }
    if (b.z >= 0 && d.z >= 0) {
        float2 v = d.xy - b.xy, o = p - b.xy;
        float t_ = saturate(dot(o, v) / max(1e-9, dot(v, v))); o -= v * t_;
        float far = dot(o, o);
        if (far < 0.0025) { float w = 1.0 / ((far + 2e-6) * (far + 2e-6)); sum += w; old += w * mix(b.zw, d.zw, t_); least = min(least, far); }
    }
    if (least > 0.0014 || sum <= 0.0) return 0;

    float2 os = old / sum;
    float age = saturate(os.x / 1.45), fast = smoothstep(0.10, 0.85, os.y), left = 1 - age;
    if (fast * left <= 0.001) return 0;

    float width = max(f.view.y * 0.9, (0.0024 + 0.0130 * age) * (0.65 + 0.55 * fast));
    float body = exp(-least / (width * width)) * (0.55 + 1.7 * exp(-age * 2.4));
    float core = exp(-least * 195000.0) * exp(-age * 3.5);
    float light = (body + core * 3.2) * fast * smoothstep(0.0, 0.35, left);
    float3 tone = age < 0.5 ? mix(warmC, midC, age * 2.0) : mix(midC, coolC, age * 2.0 - 1.0);
    return tone * light * 0.052;
}

/// Deluxe campfire spark hand writing for 1–2 people at full quality: 1-load f.reach reject, 5 coarse spans, 16-point Hermite refinement on ribbon, noise tearing and crisp cell sparks.
inline float3 spark_ink_full(float2 p, constant Frame &f, int hand, texture2d<float> noise, thread bool &hasPal, thread Palette &pal, float hueShift) {
    float4 box = f.reach[clamp(hand, 0, 7)];
    if (any(box != 0) && (box.z < box.x || any(p < box.xy - 0.052) || any(p > box.zw + 0.052))) return 0;
    constant float4 *at = f.trail + hand * 16;
    float4 a = at[0];
    if (a.z < 0 && at[9].z < 0) return 0;

    float least = 1e9; int nearG = -1;
    for (int g = 0; g < 15; g += 3) {
        float4 b = at[g + 3];
        if (a.z >= 0 && b.z >= 0) {
            float2 v = b.xy - a.xy, o = p - a.xy;
            float t_ = saturate(dot(o, v) / max(1e-9, dot(v, v)));
            o -= v * t_;
            float far = dot(o, o);
            if (far < least) { least = far; nearG = g; }
        }
        a = b;
    }
    if (nearG < 0 || least > 0.0049) return 0;

    // Refine only the 3 sub-segments of the nearest coarse span (~2% of pixels).
    float best2 = 1e9, sum = 0, rAlong = 0; float2 old = 0; int rNear = nearG;
    float4 one = at[nearG];
    for (int s = 0; s < 3; s++) {
        float4 two = at[nearG + s + 1];
        if (one.z >= 0 && two.z >= 0) {
            float2 v = two.xy - one.xy, o = p - one.xy;
            float t_ = saturate(dot(o, v) / max(1e-9, dot(v, v)));
            o -= v * t_;
            float far = dot(o, o);
            float w = 1.0 / ((far + 2e-6) * (far + 2e-6));
            sum += w; old += w * mix(one.zw, two.zw, t_);
            if (far < best2) { best2 = far; rNear = nearG + s; rAlong = t_; }
        }
        one = two;
    }
    if (best2 > 0.002025 || sum <= 0.0) return 0;

    float wx = sqrt(best2);
    if (best2 < 0.0009 && rNear < 15) {
        float2 pA = at[rNear].xy, v = at[rNear + 1].xy - pA;
        float2 m = (rNear > 0 && at[rNear - 1].z >= 0) ? (at[rNear + 1].xy - at[rNear - 1].xy) * 0.5 : v;
        float2 n_ = (rNear < 14 && at[rNear + 2].z >= 0) ? (at[rNear + 2].xy - pA) * 0.5 : v;
        float2 q3 = m + n_ - 2 * v, q2 = 3 * v - 2 * m - n_;
        float t_ = rAlong;
        float2 r_ = pA + t_ * (m + t_ * (q2 + t_ * q3)) - p, d_ = m + t_ * (2 * q2 + 3 * t_ * q3);
        t_ = saturate(t_ - dot(r_, d_) / max(1e-9, dot(d_, d_)));
        wx = min(wx, length(pA + t_ * (m + t_ * (q2 + t_ * q3)) - p));
    }

    float2 os = old / sum;
    float age = saturate(os.x / 1.55), fast = smoothstep(0.10, 0.85, os.y), left = 1 - age;
    if (fast * left <= 0.001) return 0;

    float2 q = p + float2(0.010 * sin(os.x * 3 + p.y * 30), -0.035 * os.x) * age;
    float4 ns = look(q * 2.2 + hand * 0.37 + f.time.w * 2.1, noise);
    float large = ns.r, torn = ns.r * 0.62 + ns.g * 0.38;
    float width = (0.0024 + 0.0145 * pow(max(1e-5, age), 0.75)) * (0.65 + 0.55 * fast) * (0.50 + 1.0 * large);
    float x = wx / max(width, f.view.y * 0.9);
    float body = exp(-x * x) * smoothstep(age * 0.92 - 0.24, age * 0.92 + 0.14, torn + 0.12);
    float cw = wx / 0.0022;
    float core = exp(-cw * cw) * exp(-age * 3.5);
    float light = (body * (0.45 + 1.9 * exp(-age * 2.4)) + core * 3.2) * fast * smoothstep(0.0, 0.35, left) + exp(-wx * mix(150.0, 60.0, age)) * 0.22 * fast * left * left;

    float2 cell = floor(q * 210), o = fract(q * 210) - 0.5; float3 h3 = hash23(cell + hand * 7.3 + f.time.w * 40);
    float rw = wx / (0.007 + 0.030 * age);
    float2 so = o - (h3.xy - 0.5) * 0.5;
    float spark = step(0.78, h3.z) * smoothstep(0.42, 0.05, length(so)) * (0.5 + 0.5 * sin(os.x * (9 + 14 * h3.x) + h3.y * 6.28)) * exp(-rw * rw) * fast * smoothstep(0.03, 0.25, age) * smoothstep(0.0, 0.4, left);

    if (!hasPal) { pal = make_palette(f); hasPal = true; }
    float3 tone = pick(pal, 0.1 + 3.9 * age * age + hueShift);
    return tone * light * 0.045 + mix(tone, float3(1.0, 0.90, 0.70), 0.55 * (1 - age)) * spark * 7.0;
}

/// What a quick hand leaves in the air: a trail of sparks that tears. Gold at the hand, then coral and rose, and blue when they're nearly out.
inline float3 written(float2 p, constant Frame &f, texture2d<float> noise, bool fine) {
    if (f.dancer.w < 0.01) return 0;
    float3 c = 0; int all_ = friends(f);
    if (!fine || all_ > 2) {
        float3 warmC = float3(1.0, 0.68, 0.24), midC = pure(f.colours[3].rgb), coolC = pure(f.colours[1].rgb) + float3(0.10, 0.20, 0.0);
        for (int n = 0; n < all_; n++) {
            float4 head = f.heads[n]; if (n > 0 && head.w < 0.01) continue;
            float feet = min(f.steps[n].y, f.steps[n].w), size = max(0.1, head.y - feet);
            if (abs(p.x - head.x) > size * 0.65 + 0.04 || p.y < feet + size * 0.12 || p.y > head.y + size * 0.50) continue;
            float3 wC = n == 0 ? warmC : (n == 1 ? mix(warmC, midC, 0.4) : n == 2 ? mix(midC, coolC, 0.35) : mix(warmC, coolC, 0.35));
            float3 hw = spark_ink_fast(p, f, n * 2, wC, midC, coolC) + spark_ink_fast(p, f, n * 2 + 1, wC, midC, coolC);
            if (hw.x + hw.y + hw.z > 0.0) {
                float2 dh = p - head.xy;
                float faceClear = smoothstep(head.z * head.z * 0.75, head.z * head.z * 3.0, dot(dh, dh));
                c += hw * (0.25 + 0.75 * faceClear);
            }
        }
        return c * f.dancer.w;
    }
    bool hasPal = false; Palette pal = {};
    for (int n = 0; n < all_; n++) {
        float4 head = f.heads[n]; if (n > 0 && head.w < 0.01) continue;
        float feet = min(f.steps[n].y, f.steps[n].w), size = max(0.1, head.y - feet);
        if (abs(p.x - head.x) > size * 0.65 + 0.04 || p.y < feet + size * 0.12 || p.y > head.y + size * 0.50) continue;
        float hueShift = 0.45 * n;
        float3 hw = spark_ink_full(p, f, n * 2, noise, hasPal, pal, hueShift)
                  + spark_ink_full(p, f, n * 2 + 1, noise, hasPal, pal, hueShift);
        if (hw.x + hw.y + hw.z > 0.0) {
            float2 dh = p - head.xy;
            float faceClear = smoothstep(head.z * head.z * 0.75, head.z * head.z * 3.0, dot(dh, dh));
            c += hw * (0.25 + 0.75 * faceClear);
        }
    }
    return c * f.dancer.w;
}

float4 aura(float d, float2 edge, float2 p, constant Frame &f, texture2d<float> noise) {
    bool fine = f.view.w > 0.55;
    float3 light = d > -0.004 ? written(p, f, noise, fine) : 0;
    if (d < -0.012 || d > 0.10) return float4(max(float3(0.0), light), 0);
    float far = max(0.0, d); float2 hot = hearth(f); float away = length(hot - edge);
    if (!fine) {
        // Lean hot-phone body rim: zero texture fetches, zero palette divisions, zero sin().
        float feet_ = min(f.steps[0].y, f.steps[0].w), looks = facing(d, edge, p, hot, f), near = exp(-max(0.0, away - 0.32) * 4.4);
        float stands = smoothstep(feet_ - 0.016, feet_ + 0.03, p.y);
        float2 dh = p - f.head.xy; float headCalm = mix(0.24, 1.0, smoothstep(f.head.z * f.head.z * 1.3, f.head.z * f.head.z * 5.5, dot(dh, dh)));
        float blaze_ = (0.78 + 0.22 * f.mood.x) * (1 - 0.68 * f.mood.w) + 0.85 * f.mood.z * f.mood.z;
        float lit = looks * looks * near * stands * headCalm * min(1.6, blaze_) * 0.85 * smoothstep(-0.012, 0.0, d);
        float line = exp(-far * 260), veil = exp(-far / (0.005 + 0.012 * near)) * saturate(1 - far / 0.034);
        float3 warm = mix(float3(1.0, 0.56, 0.18), f.colours[3].rgb, smoothstep(0.32, 0.95, away));
        float3 c = (warm * line * 1.6 + warm * veil * 0.55) * lit * (1 + 1.3 * smoothstep(0.30, 0.70, away));
        float skyFace = smoothstep(-0.25, 0.35, (edge.y - f.dancer.y) + (edge.x - f.head.x)) * (1 - looks);
        c += f.colours[4].rgb * (exp(-far * 300) * 0.28 + exp(-far * 70) * 0.04) * skyFace * 0.55 * headCalm * smoothstep(-0.012, 0.0, d);
        return float4(max(float3(0.0), c * f.dancer.w + light), saturate(veil * lit * 0.6) * f.dancer.w);
    }
    float t = f.time.x, h_audio = heard(f);
    Palette pal = make_palette(f);
    // Firelight: only on what looks at the fire, strong at the shin, less at the hip and under the arm, next to nothing at the head.
    int who = 0, allP = friends(f);
    if (allP > 1) {
        float bestX = abs(edge.x - f.heads[0].x);
        for (int i = 1; i < allP; i++) {
            if (f.heads[i].w < 0.05) continue;
            float dx = abs(edge.x - f.heads[i].x);
            if (dx < bestX) { bestX = dx; who = i; }
        }
    }
    float feet_ = min(f.steps[who].y, f.steps[who].w), looks = facing(d, edge, p, hot, f), near = exp(-max(0.0, away - 0.32) * 4.4), low_ = feet_ - 0.02, stands = smoothstep(low_ + 0.004, low_ + 0.05, p.y);
    float4 head = f.heads[who];
    float2 dh = p - head.xy;
    float headCalm = mix(0.24, 1.0, smoothstep(head.z * head.z * 1.3, head.z * head.z * 5.7, dot(dh, dh)));
    float4 flick4 = look(float2(edge.x * 0.8 + edge.y * 0.6, edge.y * 0.7 - t * 0.33), noise);
    float flick = mix(0.55, flick4.r, 0.22 + 0.78 * h_audio);
    float fine_n = mix(0.50, flick4.g, 0.22 + 0.78 * h_audio);
    float lit = looks * looks * near * stands * headCalm * min(1.6, fire_rim(f)) * (0.05 + 2.6 * flick * flick * flick + 0.7 * fine_n * flick) * smoothstep(-0.012, 0.0, d);
    float line = exp(-far * 260), k = saturate(1 - far / 0.034), veil = exp(-far / (0.005 + 0.020 * near * flick * (0.7 + 0.6 * f.mood.y))) * k;
    // Gold where the fire is near, then coral, rose and violet the further the light has come.
    float3 flame = ember(f), hotter = float3(1.0, 0.68, 0.35); float hue = 2.3 * smoothstep(0.32, 0.95, away) + far * 24 + (fine_n - 0.5) * 1.3;
    float3 c = (mix(pick(pal, hue), hotter, 0.35) * line * 1.6 + pick(pal, hue + 0.7) * veil * 0.62) * lit * (1 + 1.3 * smoothstep(0.30, 0.70, away));
    // The sky's light on the other side: thin, cold and teal, calmed around the face.
    float shimmer = smoothstep(0.35, 0.75, look(float2(edge.x * 1.1 - t * 0.05, edge.y * 1.3 + t * 0.09) + 0.2, noise).r);
    float skyFace = smoothstep(-0.25, 0.35, (edge.y - f.dancer.y) + (edge.x - head.x)) * (1 - looks);
    c += pick(pal, 4.2 + 0.8 * shimmer + 0.25 * sin(edge.y * 14 - t * 0.7)) * (exp(-far * 300) * 0.34 + exp(-far * 70) * 0.05) * skyFace * (0.12 + shimmer) * headCalm * smoothstep(-0.012, 0.0, d);

    // Sparks that come off that side and climb.
    if (d > 0.0) {
        float2 s = p + float2(0.012 * sin(p.y * 23 + t * 1.3), -f.time.z * 0.125); float cells = 26; float2 g = s * cells, i = floor(g); float3 h = hash23(i + 5);
        if (h.z < 0.14 + 0.22 * f.mood.y + 0.25 * f.mood.z) {
            float2 o = (g - i - 0.5 - (h.xy - 0.5) * 0.6) / cells; o.y *= 0.62;
            float sz = 2.0 * f.view.y * (0.75 + 0.5 * h.x), x2 = dot(o, o) / (sz * sz);
            if (x2 < 10.0) c += mix(flame, hotter, h.y) * exp(-x2) * 2.6 * smoothstep(0.0, 0.012, d) * smoothstep(0.10, 0.03, d) * (0.65 + 0.35 * h_audio * sin(t * 9 + h.x * 40)) * looks * (0.15 + 0.85 * near) * (0.25 + 0.75 * h_audio);
        }
    }
    return float4(max(float3(0.0), c * f.dancer.w + light), saturate(veil * lit * 0.6) * f.dancer.w);
}

// MARK: - In front of the lens

float4 front(float2 p, constant Frame &f, texture2d<float> noise) {
    bool fine = f.view.w > 0.55;
    float t = f.time.x, h_audio = heard(f), there = smoothstep(0.25, 0.85, f.veil.x);
    float2 hot = hearth(f), to = p - hot; float dd = dot(to, to);
    float3 flame = ember(f), c = 0;
    float blaze = -1.0;

    // The air around the fire glows.
    if (dd < 0.65) {
        blaze = fire(f);
        c = mix(flame, float3(1.0, 0.68, 0.35), 0.15) * float3(1, 0.92, 0.7) * blaze * 0.055 * exp(-dd * 13);
    }

    // Unified per-person pass: firelight on shins/hips AND fireflies settling on still hands, gated by person reach.
    if (there > 0.001) {
        float on = 0, fireFall = -1.0;
        int all_ = friends(f), nOrb = !fine ? 3 : (all_ > 2 ? 3 : 6);
        for (int n = 0; n < all_; n++) {
            float4 head = f.heads[n]; float s_n = sure(f, n);
            if (s_n < 0.01) continue;
            float dxH = abs(p.x - head.x);
            if (dxH > 0.34 || p.y > head.y + 0.36) continue;
            float4 both = f.steps[n]; float minY = min(both.y, both.w);
            if (p.y < minY - 0.08) continue;

            // Firelight on shins, hip and belly on the side of the fire.
            if (p.y < head.y - 0.10 && p.y > minY - 0.03 && dxH < 0.20) {
                float minX = min(both.x, both.z), maxX = max(both.x, both.z);
                float size = max(0.1, head.y - minY) / 0.42;
                float2 mid = float2((both.x + both.z) * 0.5, minY);
                float2 hip = float2(mix(mid.x, head.x, 0.6), mix(mid.y, head.y, 0.50));
                if (p.y <= hip.y + 0.19 * size && p.x >= min(minX, hip.x - 0.045 * size) - 0.060 * size && p.x <= max(maxX, hip.x) + 0.050 * size) {
                    if (fireFall < 0.0) fireFall = exp(-max(0.0, sqrt(dd) - 0.32) * 3.4);
                    float invLeg = 1.0 / (0.018 * size), invLeg2 = invLeg * invLeg, own = 0;
                    for (int i = 0; i < 2; i++) {
                        float2 foot = i == 0 ? both.xy : both.zw, a = foot + float2(-0.017, 0.02) * size, b = hip + float2(foot.x < hip.x ? -0.040 : 0.006, 0) * size - a, q = p - a;
                        float k = saturate(dot(q, b) / max(1e-4, dot(b, b))); float2 df = q - b * k;
                        float e2 = dot(df, df) * invLeg2;
                        if (e2 < 5.5) own = max(own, exp(-e2) * fireFall);
                    }
                    float2 from = hip + float2(-0.032, 0.015) * size, q = p - from, b = float2(-0.013, 0.12) * size;
                    float k = saturate(dot(q, b) / max(1e-4, dot(b, b))); float2 df = q - b * k;
                    float invHip = 1.0 / (0.030 * size), he2 = dot(df, df) * invHip * invHip;
                    float hipGlow = he2 < 5.5 ? exp(-he2) * 0.34 * (1 - 0.55 * k) : 0.0;
                    on = max(on, max(own, hipGlow) * s_n);
                }
            }

            // Fireflies settling around hands that keep still.
            if (there > 0.01) {
                for (int side_ = 0; side_ < 2; side_++) {
                    int j = n * 2 + side_;
                    float4 h0 = f.trail[j * 16]; if (h0.z < 0 || h0.w > 0.50) continue;
                    float2 z = p - h0.xy; if (abs(z.x) > 0.072 || abs(z.y) > 0.072 || dot(z, z) > 0.0052) continue;
                    float near = still(f, j, h0.w); if (near < 0.01) continue;
                    for (int i = 0; i < nOrb; i++) {
                        float3 h = hash23(float2(i + 80, j * 7 + 2));
                        float round = t * (0.7 + 0.8 * h.x) * (h.z < 0.5 ? -1 : 1) + h.y * 6.28;
                        float far = 0.030 + 0.030 * h.z + 0.008 * sin(t * 1.7 + i);
                        float2 off = z - float2(cos(round), 0.62 * sin(round) + 0.25 * sin(round * 0.5 + i)) * far;
                        float d2 = dot(off, off); if (d2 > 0.00055) continue;
                        float b = 0.5 + 0.5 * cos((f.beat.y * 0.5 - i / 6.0) * 6.2831853);
                        float beat = mix(0.70, 0.45 + 0.55 * b * b, h_audio);
                        c += mix(float3(0.42, 1.0, 0.16), float3(1.0, 0.70, 0.18), h.x) * (exp(-d2 * 260000) * 2.2 + exp(-d2 * 16000) * 0.30) * near * beat * there;
                    }
                }
            }
        }
        if (on > 0.002) {
            if (blaze < 0.0) blaze = fire(f);
            // It dances like the flames do, a little differently at every height, and never lands on Juju.
            float licks = fine ? mix(0.62, look(float2(p.y * 0.7 - t * 0.36, t * 0.11), noise).r, 0.22 + 0.78 * h_audio) : 0.65;
            float free = f.juju.w > 0 ? smoothstep(0.42, 0.62, length((p - f.juju.xy) / max(0.05, f.juju.z))) : 1.0;
            c += flame * float3(1, 0.95, 0.8) * on * free * min(1.7, blaze) * (0.35 + 1.3 * licks) * 0.20 * there;
        }
    }

    // Embers, close and out of focus.
    if (p.y < 0.06 && p.x < 0.20) {
        int nEmb = fine ? 5 : 3; float calmE = 0.25 + 0.75 * h_audio;
        for (int i = 0; i < nEmb; i++) {
            float a = f.time.z / 16 + i * 0.217, n = floor(a), k = (a - n) * 2.2; if (k > 1) continue;
            float3 h = hash23(float2(i + 60, n)); float2 at = hot + float2(0.02 + 0.40 * h.x * k + 0.03 * sin(k * 8 + h.y * 6), 0.03 + 1.05 * k) - f.eye.xy * 1.6;
            float2 de = p - at; float d2 = dot(de, de); if (d2 > 0.0049) continue;
            float d = sqrt(d2), r = 0.004 + 0.008 * h.y;
            c += mix(flame, float3(1.0, 0.68, 0.35), 0.3) * (smoothstep(r, r * 0.6, d) * 0.22 + 0.05 * max(0.0, exp(-d * 60) - 0.015)) * sin(k * 3.14) * smoothstep(0.02, -0.16, at.y) * calmE;
        }
    }

    // Fireflies close by, out of focus.
    if (fine && p.y < 0.10) c += flies(p + f.eye.xy * 1.4 + float2(0.13, 0.05), 4.6, 0.34, 0.0058, 0.020, 51, woken(p, f), f, h_audio) * smoothstep(0.08, -0.10, p.y) * 0.42 * there;

    return float4(max(float3(0.0), c), 0);
}

} }
SPACE_WORLD(campfire)
