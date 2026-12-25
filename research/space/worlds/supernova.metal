// name: Supernova
// for: rock, metal, punk, grunge
// colours: #0B3A4E #5B1A8C #FF5210 #FF7E62 #FFEFE8
// ground: glass
// echoes: 0
//
// You stand in front of a dying star. Its crust is black iron with white heat in the cracks. As we fly, it
// throws off shells of gas, torn like old cloth: the hems that face the star glow, and behind them there is soot. Every ray of
// the eye goes through a shell twice, so the far wall shows its lit inside and the near wall stands dark against the light.
#include "Space.h"

namespace space { namespace supernova {

constant float2 HEART = float2(0.135, 0.265);    // where the star is, high behind the dancer's left shoulder
constant float2 PLANET = float2(-0.285, 0.105);  // from the star, in the upper-left sky
constant float ROCK = 0.026;
constant int SHELLS = 2, ROUNDS = 64;            // SHELLS * ROUNDS shells leave the star in 1024 steps of flying, so the wrap can't be seen

/// Every gas has its own hue: the accent of the world, turned on the colour wheel. Sulphur gold, hydrogen crimson and
/// magenta, cold gas violet and blue, oxygen teal. If a cover tints the world, all of them turn with it.
constant float GOLD = 0.70, CRIMSON = -0.30, MAGENTA = -0.80, VIOLET = -1.55, BLUE = -2.25, TEAL = -3.35;
inline float2 hue(float a) { return float2(cos(a), sin(a)); }
/// Glowing gas. key is the accent in Lab, kind a hue(), shorter than 1 where gases mix. It turns towards violet as it fades, and white as it gets hot.
inline float3 gas(float2 key, float heat, float2 kind) {
    if (heat <= 1e-4) return 0;
    float s = sqrt(heat), light = 1.02 * s * sqrt(s);
    float a = -0.60 * exp(-heat * 3.0); float2 k = kind * (1 - a * a * 0.5) + float2(-kind.y, kind.x) * a, ab = float2(key.x * k.x - key.y * k.y, key.x * k.y + key.y * k.x);
    return max(0.0, from_lab(float3(light, ab * min(1.0, light * 1.5) * (1 - 0.78 * smoothstep(0.75, 1.6, heat)))));
}

/// Red that gets too bright turns gold, then white, the way hot things do. Otherwise the screen bleaches it to pink. Cold colours stay themselves.
inline float3 hotter(constant Frame &f, float2 key, float3 c) {
    c = max(0.0, c);
    float peak = max(c.r, max(c.g, c.b)), over = peak - 0.78;
    if (over <= 0) return c;
    float3 own = mix(c / peak, gas(key, 0.80, hue(0.62)), smoothstep(0.35, 0.85, (c.r - c.b) / peak));
    c = max(0.0, c * (0.78 / peak) + mix(own, f.colours[4].rgb, saturate(over * 0.55 - 0.45)) * over * 0.66);
    float p2 = max(c.r, max(c.g, c.b));
    if (p2 > 1.30) c *= (1.30 + (p2 - 1.30) / (1.0 + 0.55 * (p2 - 1.30))) / p2;   // keep bloom rich without inflating stage lamps
    return c;
}

/// What the drop does. x seconds since it, y how far the shock has come, z its white light, w how much of it is left.
inline float4 burst(constant Frame &f) {
    float left = f.mood.z; if (left <= 0) return float4(99, 9, 0, 0);
    float age = (1 - left) * 8 / max(0.5, f.beat.w);
    float flash = (0.65 + 0.35 * smoothstep(0.0, 0.05, age)) * exp(-age * 3.3);
    return float4(age, 1.22 * (1 - exp(-age * 1.12)) + 0.08 * age, flash, left);
}

/// A push that began `since` beats ago: it swells and dies away, it never jumps. The one before it is still dying, so nothing breaks when a beat begins.
inline float push(float since, float every = 1) {
    float a = max(0.0, since), b = max(0.0, since + every);
    return smoothstep(0.0, 0.18, a) * exp(-3 * a) + smoothstep(0.0, 0.18, b) * exp(-3 * b);
}
/// Damps single-beat swings above ~130 BPM so fast songs (>180 BPM) never flash >= 3/s.
inline float tempo_calm(constant Frame &f) { return mix(1.0, 0.28, smoothstep(2.05, 2.75, f.beat.w)); }
/// The beat as light and movement on the spot, 0…1.
inline float breath(constant Frame &f) { return f.sound.w * (0.35 + 0.72 * tempo_calm(f) * push(f.beat.x)); }

/// A line where a cloud has exactly this height, never thinner than a pixel can show.
inline float line(float height, float thin, float px) { float w = max(thin, px); return exp(-abs(height) / w) * thin / w; }

/// Torn, glowing gas on a surface. q is the place on it, much how much of it is left. x light in the threads, y soot, which lies in the lee of them.
inline float2 threads(float2 q, float2 seed, float much, bool fine, texture2d<float> noise) {
    float4 a = noise.sample(smooth_repeat, turn(0.5) * q * 0.33 + seed, level(0));
    float2 w = (a.rg - 0.5) * 0.30;
    float4 b = noise.sample(smooth_repeat, turn(1.1) * q * 0.75 + w + seed.yx, level(0));
    float4 c = fine ? noise.sample(smooth_repeat, turn(0.4) * q * 1.9 + w * 2 + (b.rg - 0.5) * 0.12, level(0)) : float4(0.5, 0.6, 0.5, 0.5);
    float sharp = fine ? smoothstep(3.6, 1.4, length(fwidth(q)) * 973) : 0.0, detail = (c.r - 0.5) * sharp, ridge = mix(0.6, c.g, sharp);   // finer than a pixel is only shimmer
    float one = b.r - 0.50 + detail * 0.10, two = b.g - 0.62 + detail * 0.12, three = c.r - 0.5;
    float torn = smoothstep(0.62 - 0.18 * much, 0.88 - 0.18 * much, a.r * 0.70 + b.r * 0.30);
    float light = line(one, 0.032, fwidth(one) * 0.7) + line(two, 0.040, fwidth(two) * 0.7) * 0.6 * ridge + line(three, 0.045, fwidth(three) * 0.7) * 0.35 * b.g * sharp;
    float soot = exp(-abs(one - 0.045) * 15) * 0.8 + exp(-abs(two - 0.05) * 16) * 0.5 + 0.35 * c.r;
    return float2(light * (0.05 + torn) * (0.5 + 0.8 * ridge) + 0.08 * torn, soot * (0.05 + 0.95 * torn));
}

/// Clouds without any crumbs in them, for folds. x how high, yz which way is up.
inline float3 swell(float2 p) {
    float2 i = floor(p), k = fract(p), s = k * k * (3 - 2 * k), ds = 6 * k * (1 - k);
    float a = hash21(i), b = hash21(i + float2(1, 0)), c = hash21(i + float2(0, 1)), d = hash21(i + 1), e = a - b - c + d;
    return float3(a + (b - a) * s.x + (c - a) * s.y + e * s.x * s.y, ds * (float2(b - a, c - a) + e * s.yx));
}

/// A night sky: very many faint stars, few bright ones. crowd 0…1 is how full it is here. x light, y a number of its own.
inline float2 night(float2 p, float cells, float crowd, float px, float t) {
    float2 q = p * cells, i = floor(q); float3 h = hash23(i + 11.0);
    if (h.z > crowd) return 0;
    float own = fract(h.z * 91.7 + h.x * 7), big = own * own * own; big *= big;
    float d = length(q - i - 0.5 - (h.xy - 0.5) * 0.7) / cells, size = px * (0.62 + 0.75 * big);
    return float2(exp(-d * d / (size * size)) * (0.03 + 0.26 * own * own + 2.2 * big) * (0.8 + 0.2 * sin(t * (1 + h.x * 3) + h.y * 6.28)), h.y);
}

struct Cloth { float3 hems; float soot, mist, grain; float2 up; };
/// Gas like torn cloth. q is the place on the shell, star the way to the star on it, much how much cloth is left, grain what one pixel covers.
/// Its hems lie behind each other, each of another gas, bright where they face the star. Then soot, thin mist, and which way the cloth leans.
inline Cloth cloth(float2 q, float2 seed, float2 star, float much, float grain, bool fine, bool rich, texture2d<float> noise) {
    float4 a = noise.sample(smooth_repeat, turn(0.5) * q * 0.13 + seed, level(0));
    float2x2 one = turn(0.9) * 1.7, two = turn(1.1) * 2.4;
    float2 w = (a.rg - float2(0.5, 0.6)) * 1.7, u = one * q + w + seed * 23;
    float3 big = swell(u), mid = rich ? swell(two * u + w * 1.2 + 5.2) : float3(a.b * 0.6 + a.g * 0.4, 0, 0);
    float4 c = fine ? noise.sample(smooth_repeat, turn(0.4) * q * 0.9 + w * 0.22, level(0)) : float4(0.5, 0.6, 0.5, 0.5);
    float high = big.x * 0.78 + mid.x * 0.22 + (c.r - 0.5) * 0.20 + (c.a - 0.5) * 0.08, in = high - (0.74 - 0.18 * much);
    Cloth o; o.hems = 0; o.soot = 0; o.mist = 0; o.grain = 0; o.up = 0;
    if (in < -0.22) return o;
    float2 up = (big.yz * 0.76 + (mid.yz * two) * 0.24) * one; float steep = length(up), soft = max(mix(0.006, 0.075, smoothstep(0.35, 0.75, a.b * 0.6 + mid.x * 0.4)), steep * grain);
    o.up = up / (steep + 0.15);
    float wide = mix(0.008, 0.085, smoothstep(0.30, 0.75, mid.x * 0.6 + a.b * 0.4));
    for (int k = 0; k < 3; k++) {
        float x = in - k * (0.070 + 0.045 * a.r) + (c.g - 0.6) * 0.06;
        o.hems[k] = smoothstep(-soft, soft, x) * exp(-max(0.0, x) / (wide * (1 + 0.6 * k)));
    }
    o.grain = 0.16 + 1.5 * smoothstep(0.40, 0.84, c.g * 0.55 + c.a * 0.45);
    o.hems *= o.grain * float3(1.0, 0.75, 0.60) * (0.06 + 0.94 * smoothstep(-0.30, 0.80, dot(o.up, -star)));
    o.soot = smoothstep(-0.01, 0.05, in) * (0.65 + 0.35 * c.r); o.mist = exp(-abs(in) * 9) * (0.3 + 0.7 * c.r);
    return o;
}
/// What the three hems look like together.
inline float3 dye(float2 key, float3 hems, float heat, float most, float2 a, float2 b, float2 c) {
    float all = hems.x + hems.y + hems.z; if (all * heat <= 1e-4) return 0;
    return gas(key, min(all * heat, most), (hems.x * a + hems.y * b + hems.z * c) / max(1e-4, all));
}

/// Sparks that fly away from the star and towards us: a hot head and a tail that points home. They keep their pace in the
/// logarithm of the distance, which is what flying past looks like. x light, y a number of its own.
inline float2 embers(float2 way, float r, float turns, float cells, float share, float flown, float steps, float speed, float px) {
    float2 q = float2(atan2(way.y, way.x) * 0.159155 * cells, log2(max(r, 1e-3)) * turns - flown * steps / 1024);
    float2 i = floor(q), k = fract(q); i = fmod(i + float2(cells, steps * 2), float2(cells, steps));
    float3 h = hash23(i + 3.0);
    if (h.z > share) return 0;
    float big = h.z / share; big = 0.35 + 1.1 * big * big * big;
    float2 cell = float2(6.2832 * r / cells, r * 0.6931 / turns), d = (k - float2(0.25 + 0.5 * h.x, 0.80)) * cell;
    float w = max(px * 0.7, 0.0017 * big * (0.35 + r * 2.0)), tail = min(cell.y * 0.30, w * (2 + 9 * speed * (0.4 + h.y)));
    float along = d.y > 0 ? d.y / w : -d.y / tail, thin = d.x / (w * (d.y > 0 ? 1 : max(0.25, 1 - along * 0.4)));
    return float2(exp(-thin * thin - (d.y > 0 ? along * along : along * 1.6)) * smoothstep(0.0, 0.12, k.y), h.y);
}

float4 back(float2 p, constant Frame &f, texture2d<float> noise) {
    float t = f.time.x, slow = t * 6.283185 / 1024, px = f.view.y * 2, calmT = tempo_calm(f), bass = breath(f), shoves = f.sound.w * smoothstep(0.25, 0.55, f.mood.x) * calmT;
    float4 b = burst(f); bool bursts = b.w > 0, fine = f.view.w > 0.45;
    float hush = bursts ? 0 : f.mood.w, sound = 1 - hush;                                  // the burst ends the silence at once
    float2 far = layer(p, 14, f) - HEART, key = to_lab(f.colours[2].rgb).yz;
    float r = length(far); float2 way = far / max(r, 1e-4);

    // One look around the star tells how lumpy the shells are and where light gets out.
    float4 around = noise.sample(smooth_repeat, way * 0.21 + f.time.w * 3 + 0.04 * float2(sin(slow * 5), cos(slow * 5)), level(0));
    float lump = (around.r - 0.5) * 0.30 + (around.g - 0.6) * 0.16;

    // The shock bends the light that passes through it. Before it there is silence, behind it everything burns.
    float leans = f.time.w * 6.283185, shock = b.y * (1 + 0.022 * dot(way, hue(leans)) + 0.014 * dot(float2(way.x * way.x - way.y * way.y, 2 * way.x * way.y), hue(leans * 3))), x = (r - shock) / 0.06, lens = -x * exp(-x * x) * 0.075 * smoothstep(0.0, 0.5, b.w);
    float2 bent = way * lens;
    float inside = bursts ? smoothstep(-0.01, 0.05, shock - r) : 1.0, passed = bursts ? inside * exp(-max(0.0, shock - r) * 6) * smoothstep(0.0, 0.8, b.w) : 0.0;
    float heard = mix(0.05, 1.0, inside);

    // On every beat a wave of light leaves the star and reaches the edge 0.6 beats later. A great slow one runs every four bars.
    float bars = fract(f.beat.y / 16) * 16, wave = (r + 0.06 - 1.27 * f.beat.x) / 0.095, great = (r - 0.05 - 0.13 * bars) / 0.13;
    float ripple = exp(-wave * wave) * (1 - f.beat.x) * f.sound.w * (0.30 + 0.70 * f.mood.x) * sound * calmT;
    float echo = ripple * mix(0.88, 0.35, smoothstep(2.15, 2.75, f.beat.w)) + exp(-great * great) * smoothstep(9.0, 3.0, bars) * (0.35 + 0.55 * f.mood.x);
    // Every eight bars that great wave brings a new key of colour with it. A loud song is played in a richer one, so the drop changes it too.
    float played = fract((f.beat.y - (r - 0.05) / 0.13) / 1024 + 1) * 32, phrase = fract(played), verse = floor(played) * 2.5525;
    float tune = 0.26 * mix(sin(verse - 2.5525), sin(verse), smoothstep(0.0, 0.05, phrase)) - 0.32 * smoothstep(0.4, 0.9, f.mood.x);

    // Two coloured lamps in the gas, one oxygen, one violet. They swing with the bar and take turns on the beats.
    float swing = f.beat.z * 6.283185, odd = fmod(f.beat.y, 2.0), pump = f.sound.w * (0.5 + 0.7 * f.mood.x);
    float2 lamp1 = 0.40 * hue(2.55 + 0.16 * sin(swing) + 0.5 * sin(slow * 11)), lamp2 = 0.44 * hue(-0.62 - 0.14 * sin(swing + 1.0) + 0.4 * sin(slow * 13));
    float2 to1 = lamp1 - far, to2 = lamp2 - far; float d1 = length(to1), d2 = length(to2);
    float4 haze = noise.sample(smooth_repeat, turn(0.3) * layer(p, 9, f) * 0.42 + f.time.w + float2(9, -5) / 1024 * t, level(0)); float thick = smoothstep(0.30, 0.78, haze.r * 0.65 + haze.g * 0.35);
    float shine1 = exp(-d1 * 6.5) * (0.55 + 1.35 * pump * push(odd - 0.36, 2)), shine2 = exp(-d2 * 6.2) * (0.55 + 1.35 * pump * push(fmod(odd + 1, 2.0) - 0.39, 2));
    float2 oxygen = hue(TEAL + 0.20 - 0.35 * tune), dusk = hue(VIOLET + tune);
    float3 cOxy = gas(key, 0.82, oxygen), cDusk = gas(key, 0.82, dusk);

    // Darkness has a colour as well, and stars have many, on two layers.
    float3 c = gas(key, 0.022 + 0.12 * thick * around.r * smoothstep(0.2, 0.8, r), hue(mix(VIOLET, BLUE, smoothstep(0.1, 0.8, r + 0.4 * around.g - 0.2))));
    float2 s1 = night(layer(p + bent, 90, f) * 1.3 + 3.1, 58, 0.04 + 0.70 * smoothstep(0.42, 0.78, haze.r * 0.7 + around.r * 0.3), px, t);
    float2 s2 = fine ? night(layer(p + bent, 30, f) + 9.7, 17, 0.11, px * 1.25, t) : float2(0);
    float sLight = s1.x + s2.x;
    if (sLight > 1e-4) {
        float pick = fract(s1.y + s2.y);
        c += sLight * mix(f.colours[4].rgb, gas(key, 0.95, hue(pick < 0.4 ? BLUE : pick < 0.55 ? TEAL : pick < 0.7 ? MAGENTA : GOLD)), 0.45) * (0.8 + 0.6 * f.sound.z);
    }
    // Tiny lights in the gas, where it's thick. They catch the light as the eye moves.
    if (fine) {
        float2 spark = glint(layer(p + bent, 7, f), 34, 0.05 + 0.30 * thick * thick, f.eye.x * 9 + t * 0.17 + r * 2, f);
        if (spark.x > 1e-4) c += gas(key, 0.95 * spark.x * (0.6 + 0.6 * f.sound.z), hue(mix(GOLD, TEAL, fract(spark.y * 3)))) * smoothstep(0.12, 0.25, r) * 1.6;
    }

    // The star.
    float grown = smoothstep(0.50, 0.0, b.w), size = 0.104 * (1.012 + 0.028 * shoves * push(f.beat.x - 0.04)) * mix(1.0, 0.30, hush) * mix(0.10, 1.0, grown);
    float star = smoothstep(size, min(size * mix(0.45, 1.0, grown), size - px * 1.5), r), rise = max(0.0, r - size);
    float power = 0.42 + 0.72 * smoothstep(0.0, 0.8, f.mood.x) + 0.10 * f.sound.w + 0.08 * bass;

    // Light in the hollow around the star, cut into shafts by whatever is in its way. White gold, then rose, violet and blue as it gets lost.
    // A burnt planet hangs in that light and throws its shadow through it.
    float shaft = smoothstep(0.36, 0.84, around.g * 0.55 + around.r * 0.5);
    float2 rock = PLANET + f.eye.xy * 0.05 + 0.004 * float2(sin(slow * 9), cos(slow * 9)), to = rock / length(rock);
    float along = dot(far, to) - length(rock), beside = abs(dot(far, float2(to.y, -to.x))) / (ROCK * (1 + max(0.0, along) * 1.6));
    float shade = 1 - 0.85 * smoothstep(1.15, 0.80, beside) * smoothstep(0.0, 0.02, along) * exp(-max(0.0, along) * 2.5); shaft *= shade;
    float warm = power * exp(-rise * 7.8) * (0.04 + 0.54 * shaft * shaft);
    float2 fades = hue(mix(0.26, BLUE, smoothstep(0.02, 0.50, rise + (around.g - 0.6) * 0.22)) + tune);
    c += gas(key, warm * 0.60, fades) + mix(f.colours[2].rgb, f.colours[4].rgb, 0.20) * exp(-rise * 26) * (0.11 + 0.38 * shaft) * power;
    // The wave shows in the haze: white gold at the star, violet at the edge.
    float ripHaze = ripple * (0.02 + 0.14 * thick * thick + 0.34 * shaft * shaft) * smoothstep(size, size + 0.03, r) * (1 - 0.45 * f.mood.z) * mix(1.2, 0.78, smoothstep(0.1, 0.5, r));
    if (ripHaze > 1e-4) c += gas(key, ripHaze, hue(mix(GOLD, VIOLET, smoothstep(0.10, 0.40, r))));
    c += (cOxy * shine1 * 0.46 + cDusk * shine2 * 0.50) * thick;
    c *= heard;
    float4 finger = 0.5;
    if (bursts) {
        finger = noise.sample(smooth_repeat, way * 0.62 + f.time.w * 5, level(0));
        // Unequal shafts broken by the gas they pass: three or four broad rays, the rest faint, turning slowly.
        float4 ray = fine ? noise.sample(smooth_repeat, turn(0.105 * (1 - b.w)) * way * 0.16 + f.time.w * 3 + 0.04 * float2(sin(slow * 5), cos(slow * 5)), level(0)) : around;
        float major = smoothstep(0.46, 0.86, ray.r) * (0.35 + 0.65 * smoothstep(0.32, 0.78, ray.g));
        float beam = major * major * (0.32 + 0.85 * thick) * shade;
        float reach = 1 + 0.25 * smoothstep(0.10, 0.50, b.x) * sin(6.283185 * (b.x / mix(0.6, 1.4, smoothstep(0.3, 0.7, finger.r)) + finger.g * 3));
        float still = smoothstep(0.0, 0.6, b.w), burns = b.z + 0.28 * exp(-b.x * mix(0.75, 1.55, smoothstep(0.15, 0.85, beam))) * still;
        // Small white-hot heart -> sulphur gold -> red-gold -> crimson/violet along the broken shafts.
        float rayH = (exp(-r * 4.8 / reach) * (0.008 + 0.92 * beam) + exp(-r * 15) * 0.80) * burns;
        if (rayH > 0.003) c += gas(key, rayH, hue(mix(0.45, -1.55, smoothstep(0.04, 0.58, r + (ray.g - 0.6) * 0.45 + 0.12 * b.x))));
        if (r < 0.42) c += f.colours[4].rgb * exp(-r * 38) * 2.1 * (b.z + 0.24 * exp(-b.x * 0.85) * still) + gas(key, exp(-r * 13) * 0.88 * (b.z + 0.28 * exp(-b.x * 0.65) * still), hue(mix(GOLD, CRIMSON, smoothstep(0.02, 0.22, r)) - 0.55 * smoothstep(0.30, 1.0, b.x)));
    }

    // The shells, far wall first, then the near one. Hung along a sweeping torn arc from upper-left around the dancer, open at lower-right for Juju.
    float arc = exp(-pow(-way.x * 0.55 + way.y * 0.55 + 0.08, 2.0) * 1.6);
    float much = 0.28 + 0.58 * smoothstep(0.1, 0.65, f.mood.x) + mix(-0.38, 0.40, smoothstep(0.75, -0.55, -way.x + 0.25 * way.y)) + 0.16 * (arc - 0.45);
    float flown = f.time.z * (float(ROUNDS) / 1024) * SHELLS, part = fract(flown); int count = int(floor(flown));
    float3 near_light = 0; float near_dark = 1;
    for (int k = SHELLS - 1; k >= 0; k--) {
        float life = (k + part) / SHELLS; int id = (count - k + ROUNDS * SHELLS) % (ROUNDS * SHELLS);
        float2 seed = fract(float2(id) * float2(0.618034, 0.754878) + f.time.w);
        float R = (0.19 + 0.66 * life * life) * (1 + lump * (id & 1 ? 1 : -1)) * (1 + 0.040 * shoves * push(f.beat.x - 0.10 - 0.25 * life) * 1.6 * (1 - life));
        float rr = (r - lens) / R;
        if (rr >= 0.9995) continue;
        float there = smoothstep(0.10, 0.32, life) * smoothstep(1.0, 0.74, life) * saturate((1 - rr) * R / (px * 2.5)) * smoothstep(0.17, 0.29, r) * smoothstep(0.20, 0.66, rr);
        if (there < 0.004) continue;   // hollow inside, so it stays dark around the dancer
        float limb = min(3.0, 1 / sqrt(1 - rr * rr)), spread = 0.80 + 0.40 * life, grain = px / R * spread * sqrt(limb); float2 at = way * asin(rr) * spread, drift = float2(0.26, 0.10) * life;
        float heat = mix(1.08, 0.48, smoothstep(0.25, 0.85, life)) * power * (1 + 0.72 * echo) + 0.12 * echo + 0.40 * passed, most = mix(1.02, 0.72, smoothstep(0.25, 0.75, life)) + 0.15 * passed;
        // Sulphur gold inside, hydrogen red-gold in the middle, oxygen blue and teal outside.
        float cools = mix(GOLD, TEAL + 0.25, smoothstep(0.20, 0.56, r + (around.g - 0.6) * 0.25)) + tune * 0.6;
        float2 first = hue(cools), second = hue(cools - 0.80), third = hue(mix(TEAL, CRIMSON, smoothstep(-1.0, -2.6, cools)));
        if (star < 1) {
            Cloth w = cloth(at + drift, seed, -way, much, grain, fine, fine, noise);
            float3 lit = dye(key, w.hems * (0.45 + 0.40 * limb) + float3(0, 0.16 * w.mist, 0), heat * there, most * there, first, second, third);
            if (fine) lit += w.soot * w.grain * there * (cOxy * shine1 * 1.45 * saturate(dot(w.up, -to1) / (d1 + 0.05)) + cDusk * shine2 * 1.45 * saturate(dot(w.up, -to2) / (d2 + 0.05)));
            c = c * (1 - 0.80 * w.soot * there) + lit * heard;
        }
        float open = smoothstep(0.35, 0.90, rr); if (open <= 0 || !fine) continue;   // a hot phone shows the far walls only
        Cloth w = cloth(at - drift + 5.3, seed.yx, -way, much, grain, false, false, noise); float seen = there * open;
        float3 lit = dye(key, w.hems * (0.20 + 0.42 * limb), heat * seen, most * seen, second, first, third);
        lit += w.soot * w.grain * seen * (cOxy * shine1 * 1.20 * saturate(dot(w.up, -to1) / (d1 + 0.05)) + cDusk * shine2 * 1.20 * saturate(dot(w.up, -to2) / (d2 + 0.05)));
        float soot = saturate(w.soot * (0.55 + 0.35 * limb)) * seen;
        near_light = near_light * (1 - soot) + lit * heard;
        near_dark *= 1 - soot * 0.96;
    }

    // Its crust.
    if (star > 0) {
        float rr = min(0.999, r / size); float2 at = way * asin(rr) * 1.05 + float2(0.30 * sin(slow * 7), 0);
        float2 crack = threads(at, float2(0.13, 0.57), 1, fine, noise);
        float heat = crack.x * (1.0 + 0.65 * bass + 1.2 * (1 - grown)) + 0.13 + 0.35 * pow(rr, 5.0) - 0.10 * crack.y + 1.5 * pow(1 - grown, 5.0);
        float3 crustCol = mix(gas(key, heat * 0.92, hue(0.38 - 0.9 * smoothstep(0.55, 0.1, heat))), f.colours[4].rgb * 1.1, smoothstep(0.70, 1.45, heat) * 0.42);
        c = mix(c, crustCol, star);
        c += star * pow(rr, 3.0) * (0.3 + crack.y) * (cOxy * 0.42 * saturate(dot(way, lamp1) * 2.6) + cDusk * 0.42 * saturate(dot(way, lamp2) * 2.6));
    }
    float rim = exp(-abs(r - size) * (r < size ? 200 : 110)) * (0.05 + 1.1 * around.g * around.g * around.r) * power;
    if (rim > 1e-4) c += mix(gas(key, 0.60 + 0.22 * bass, hue(0.52)), f.colours[4].rgb, 0.30) * rim;

    // The planet: black, with the light of the star on one side of it (including the drop's instant flash) and its air blown away.
    float2 at = (far - rock) / ROCK; float m = length(at);
    if (m < 5) {
        float disc = smoothstep(1.0, 1.0 - px * 1.5 / ROCK, m), high = sqrt(max(0.0, 1 - m * m));
        float day = saturate(dot(float3(at, high), normalize(float3(-to, -0.35))));
        float rough = disc > 0 ? noise.sample(smooth_repeat, at * 0.11 + 0.3 + 0.05 * sin(slow * 3), level(0)).g : 0;
        float flashRim = b.z * 1.55 * pow(day, 1.4);
        c = mix(c, gas(key, (day * (0.45 + 1.3 * rough) + 0.10 * rough * rough) * (0.75 * power * heard + 1.8 * passed) + flashRim, hue(0.35 - 1.1 * smoothstep(0.7, 0.1, day))), disc);
        float air = exp(-max(0.0, m - 1) * 3.2) * saturate(0.45 - dot(at, to) / max(m, 0.1) * 0.6);
        c += gas(key, 0.60 * air * (0.55 * power * heard + 1.5 * passed + 1.1 * b.z), hue(0.2 - 0.55 * (m - 1))) * (1 - disc);
    }
    c = c * near_dark + near_light;

    if (bursts) {
        // What was the star: a ball of fire under broken crust that comes at us, cools and tears.
        float ball = 0.05 + 0.95 * b.y, reach = 1 + lump * 0.9 + (finger.r - 0.5) * 0.75 + (finger.g - 0.6) * 0.30, rr = r / ball;
        reach = min(reach, 0.97 * shock / ball);
        float dies = exp(-b.x * 1.7) * smoothstep(0.0, 0.35, b.w);
        if (rr < reach && dies > 0.025) {
            float young = exp(-b.x * 7.5), tip = smoothstep(reach, reach * 0.72, rr), hollow = mix(1.0, smoothstep(0.10, 0.75, rr), smoothstep(0.10, 0.70, b.x));
            float ray = finger.g * finger.g * (0.5 + 0.9 * finger.r), lives = saturate(dies * 2.2) * tip, outH = 0.45 - 1.35 * smoothstep(0.15, 0.95, rr);
            float4 fb = fine ? noise.sample(smooth_repeat, way * (rr * (0.42 + 0.16 * rr)) + float2(0.71, 0.23) + f.time.w + float2(0.05 * b.x, -0.07 * b.x), level(0)) : finger;
            float soot = smoothstep(0.34, 0.78, fb.r * 0.62 + finger.r * 0.38);
            float ridge = smoothstep(0.42, 0.86, fb.g * 0.65 + fb.b * 0.35);
            float crust = saturate(1.45 * exp(-b.x * 1.8)) * (0.42 + 0.58 * soot) * tip * hollow;
            float heat = max(0.0, (0.85 * ray * dies + 0.95 * ridge * dies - 0.22 * soot * dies) * hollow + young * (1.45 - 1.2 * rr) + 0.68 * exp(-b.x * 3.0) * exp(-rr * rr * 11));
            c = c * (1 - crust) + gas(key, heat * lives, hue(outH + 0.25 * ridge)) + cOxy * (0.28 * ridge * soot * hollow * lives * smoothstep(0.35, 0.85, rr));
        }
        // The ring leaves its colours behind in the gas: teal closest to it, then violet and rose, gold where it began.
        float wake = shock - r;
        if (wake > 0 && (fine || thick > 0.25)) {
            float wakeH = 0.58 * thick * smoothstep(0.0, 0.10, wake) * exp(-wake * 1.6) * smoothstep(0.0, 0.5, b.w) * exp(-b.x * 0.45);
            if (wakeH > 0.005) {
                float wt = smoothstep(0.02, 0.75, wake + (finger.g - 0.6) * 0.3);
                float3 wCol = mix(mix(cOxy, cDusk, smoothstep(0.0, 0.55, wt)), f.colours[2].rgb * 0.85, smoothstep(0.45, 1.0, wt));
                c += wCol * wakeH;
            }
        }
        // The shock itself: one clean white line. It is a prism too, so the further it gets, the wider its colours come apart behind it.
        float edge = r - shock, live = smoothstep(0.0, 0.55, b.w) * (0.30 + 2.3 * around.r * around.r * around.g), thin = 0.0022 + 0.003 * b.x, wide = 0.010 + 0.085 * b.x;
        if (abs(edge) < thin * 12) c += f.colours[4].rgb * exp(-abs(edge) / thin) * live;
        // Teal and blue run ahead of the line, violet, crimson and gold stay behind, and no two places of the ring show the same.
        float band = (edge + wide * 0.55) / wide + (finger.r - 0.5) * 0.5;
        if (abs(band) < 1.55) c += gas(key, 0.62 * exp(-band * band * 2.2) * (0.25 + 1.3 * smoothstep(0.35, 0.80, finger.g * 0.6 + around.r * 0.4)) * smoothstep(0.0, 0.55, b.w) * exp(-b.x * 0.55), hue(mix(GOLD, TEAL, smoothstep(-1.1, 1.0, band + (finger.g - 0.6) * 0.9))));
    }

    // Embers of every temperature, from blue white to deep red.
    if (fine) {
        float speed = 0.25 + 0.5 * f.mood.x + 0.8 * f.mood.z;
        float2 e = embers(way, r, 1.6, 54, 0.10 + 0.16 * f.mood.x, f.time.z, 819, speed, px);
        if (e.x > 1e-4) c += gas(key, (0.70 + 0.7 * fract(e.y * 7)) * e.x, hue(e.y < 0.18 ? TEAL + 0.4 : e.y < 0.34 ? MAGENTA : mix(CRIMSON, GOLD, fract(e.y * 3)))) * smoothstep(0.10, 0.2, r) * (0.30 + 1.1 * f.mood.x) * heard;
    }

    // Gentle calm pocket around every detected head: dark right behind the head (hidden) and soft peak compression just outside so faces stay clear without a visible dark halo.
    if (p.y > -0.08 && p.y < 0.48) {
        int all = clamp(int(f.people.x + 0.5), 1, 4);
        float inner = 0.0, outer = 0.0;
        for (int n = 0; n < all; n++) {
            float sure = n == 0 ? f.dancer.w : f.heads[n].w;
            if (sure < 0.05) continue;
            float2 hp = (p - f.heads[n].xy) / max(0.01, f.heads[n].z * float2(1.05, 1.18));
            float d2 = dot(hp, hp);
            inner = max(inner, sure * smoothstep(2.6, 0.72, d2));
            outer = max(outer, sure * smoothstep(6.2, 1.0, d2));
        }
        if (outer > 1e-4) {
            float peak = max(c.r, max(c.g, c.b));
            c /= 1.0 + peak * (1.8 * outer * outer + 3.5 * inner);
            c *= mix(1.0, 0.28, inner * inner);
        }
    }

    // The breath before the drop takes everything away but the smallest rest of the star.
    if (hush > 1e-4) c = c * sound * sound + (f.colours[4].rgb * exp(-r * r / 0.00003) * 1.6 + gas(key, 0.60 * exp(-r * 60), hue(CRIMSON))) * hush;
    return float4(hotter(f, key, c), 1);
}

/// A fountain of plasma. Every drop flies its own way from the foot, up, over and down again, as things do when they're thrown.
/// q is the place seen from the foot with x away from the body, age seconds since it broke out, high how far up it gets.
/// Dense at the foot, where the drops are still together, torn at the top, rain on the way down. x heat, y seconds in the air.
inline float2 fountain(float2 q, float age, float high, float seed, bool fine, texture2d<float> noise) {
    const float pull = 0.30; float fast = 2 * pull * high * 1.25, k = pull / (2 * fast), first = sqrt(fast), span = min(age, 1.9);
    float yMin = min(0.0, first * 0.29 * span - 0.15 * span * span) - 0.04;
    if (q.x < -0.02 || q.x > first * span + 0.02 || q.y > high * 1.4 || q.y < yMin) return 0;
    float2 low = float2(max(0.0, q.x), q.y) - float2(0.08 * length(q)); if (1 - 4 * k * (low.y + k * low.x * abs(low.x)) < 0) return 0;
    float4 wn = noise.sample(smooth_repeat, q * 1.4 + seed * 7, level(0));
    q += (wn.rg - float2(0.5, 0.6)) * length(q) * 0.16;
    if (q.x < 0.0004 || q.y > high * 1.25) return 0;
    float root = 1 - 4 * k * (q.y + k * q.x * q.x); if (root < 0) return 0;
    root = sqrt(root); float2 sum = 0; int branches = fine ? 2 : 1;
    for (int i = 0; i < branches; i++) {
        // Two throws reach every place: rising heavy drops + sheet (i==0) and falling fine rain (i==1).
        float slope = (1 + (i == 0 ? -root : root)) / (2 * k * q.x), invL = rsqrt(1 + slope * slope), flown = q.x / (first * invL), left = age - flown;
        if (left < 0 || left > 2.4 || flown > 1.9) continue;
        float angle = atan(slope), sine = slope * invL;
        float cone = smoothstep(0.30, 0.75, angle) * smoothstep(1.50, 1.25, angle);
        if (cone <= 1e-4) continue;
        float up = first * sine - pull * flown, now = sqrt(max(1e-6, fast * (1 - sine * sine) + up * up));
        float light = 0;
        int j = i == 0 ? 1 : 0;   // heavy rising blobs on i==0, fine falling rain on i==1
        float2 many = j == 0 ? float2(24, 14) : float2(11, 6), cell = float2(angle, left) * many + seed * 13; cell.y += 7.3 * hash11(floor(cell.x) + seed * 19 + j); float2 at = floor(cell); float3 h = hash23(at + j * 7.0);
        if (h.z <= exp(-left * 1.5) * (j == 0 ? 0.68 : 0.54)) {
            float2 d = (cell - at - 0.5 - (h.xy - 0.5) * 0.7) * float2(first * flown, now) / many; float size = (j == 0 ? 0.0012 : 0.0022) * (0.6 + 0.9 * h.x);
            d /= float2(size, size * (2.0 + now * 9)); light = exp(-dot(d, d)) * (j == 0 ? 0.90 : 1.15);
        }
        float foot = i == 0 ? exp(-flown * 3.4) * smoothstep(1.5, 0.4, left) : 0.0;
        float sheet = foot < 0.02 ? 0.0 : foot * (0.28 + 1.05 * smoothstep(0.35, 0.80, wn.g * 0.7 + wn.b * 0.3));
        float heat = cone * smoothstep(0.0, 0.10, left) * (light * smoothstep(1.9, 1.0, flown) * (0.45 + 0.75 * exp(-flown * 1.2)) + sheet);
        sum += float2(heat, heat * flown);
    }
    return float2(sum.x, sum.y / max(1e-4, sum.x));
}

float4 aura(float d, float2 edge, float2 p, constant Frame &f, texture2d<float> noise) {
    bool fine = f.view.w > 0.45;
    float ends = fine ? 0.19 : 0.11; if (d < -0.012 || d > ends) return 0;
    float t = f.time.x, bass = breath(f); float4 b = burst(f); float hush = b.w > 0 ? 0 : f.mood.w;
    float2 out = p - edge, sun = HEART - f.eye.xy / 14;
    float2 key = to_lab(f.colours[2].rgb).yz; float3 c = 0; float cover = 0; int all = clamp(int(f.people.x + 0.5), 1, 4);

    // Plasma that boils on the outline. Threads stand up from it because the way out is stretched.
    float lights = exp(-f.time.y * 1.6) * smoothstep(0.0, 0.25, f.time.y);   // it catches fire when the world begins
    float reach = (0.012 + 0.022 * f.mood.y + 0.016 * bass) * (1 - 0.8 * hush) + 0.012 * b.z + 0.030 * lights;
    if (d < (fine ? 0.080 : 0.055)) {
        float far = max(0.0, d), lit = facing(d, edge, p, sun, f);
        float4 one = noise.sample(smooth_repeat, edge * 1.9 + out * 0.7 + float2(21, -35) / 1024 * t, level(0));
        float face2 = 81; for (int n = 0; n < all; n++) if (f.heads[n].w >= 0.05 || n == 0) { float2 df = (edge - f.heads[n].xy) / max(0.01, f.heads[n].z); face2 = min(face2, dot(df, df)); }
        float face = sqrt(face2);
        float calm = mix(0.06, 1.0, smoothstep(1.3, 2.6, face));   // calm around every face
        float2 curl = (one.rg - float2(0.5, 0.6)) * far * 9 - float2(0, far * 3.4);
        float4 two = fine ? noise.sample(smooth_repeat, turn(0.6) * (edge * 3.6 + out * 1.2 + curl) + float2(-46, 18) / 1024 * t + 0.37, level(0)) : one.grba;
        float tall = calm * reach * (0.12 + 3.6 * pow(one.r * 0.5 + two.r * 0.5, 2.6)) * (0.25 + 0.95 * lit), body = saturate(1 - far / max(1e-4, tall));
        float strand = smoothstep(0.50, 0.85, two.g * 0.65 + one.g * 0.35);
        float heat = body * body * (0.26 + 0.70 * strand) * (0.35 + 0.80 * lit) * (0.9 + 0.3 * bass) * (1 - 0.6 * hush);
        if (body > 0.002 || abs(d) < 0.010) {
            float flows = one.r * 5.0 + dot(edge, float2(3.0, 5.0)) - t * 0.35, away = 1 - lit;
            if (body > 0.002) {
                float bodyHue = fine ? (0.45 - 1.5 * smoothstep(0.7, 0.0, body) - 0.35 * sin(flows)) : mix(TEAL, 0.45 - 1.2 * smoothstep(0.7, 0.0, body), lit);
                c += gas(key, heat, hue(bodyHue)) * saturate(body * 3);
                if (fine && away > 0.05) c += gas(key, (0.34 + 0.22 * sin(flows * 1.3)) * pow(body, 1.5) * away * (1 - hush), hue(mix(TEAL, VIOLET, 0.5 + 0.5 * sin(flows * 0.7))));
                cover = smoothstep(0.08, 0.60, mix(heat, body, 0.45 * f.veil.x)) * 0.75;
            }
            if (abs(d) < 0.010) {
                float rimCalm = mix(0.06, 1.0, smoothstep(1.2, 2.4, face));
                c += gas(key, (0.40 + 0.95 * lit * two.r) * (0.35 + 0.75 * lit), hue(mix(TEAL + 0.5, 0.55, smoothstep(0.1, 0.5, lit)))) * exp(-abs(d) * 620) * (0.16 + 0.60 * two.g * two.g) * (1 - 0.35 * hush) * rimCalm;
            }
        }
    }

    // Hands write in the air: fast 3-point AABB reject per hand, find nearest active trail, then render thread + embers once.
    if (hush < 1 && f.view.w > 0.25) {
        float3 bestW = float3(0.045 * 0.045, 0, 0); int bestI = -1;
        int nHands = hands(f), stride = all > 2 ? 5 : 3;
        float2 waveOff = 0; bool haveWave = false;
        for (int i = 0; i < nHands; i++) {
            constant float4 *been = f.trail + i * 16;
            if (been[0].z < 0) continue;
            float2 lo = been[0].xy, hi = lo; float maxSpd = been[0].w;
            bool ok8 = been[8].z >= 0, ok15 = been[15].z >= 0;
            lo = select(lo, min(lo, been[8].xy), ok8); hi = select(hi, max(hi, been[8].xy), ok8); maxSpd = select(maxSpd, max(maxSpd, been[8].w), ok8);
            lo = select(lo, min(lo, been[15].xy), ok15); hi = select(hi, max(hi, been[15].xy), ok15); maxSpd = select(maxSpd, max(maxSpd, been[15].w), ok15);
            if (maxSpd < 0.08) continue;
            float2 outside = max(max(lo - p, p - hi), 0.0);
            if (dot(outside, outside) > 0.068 * 0.068) continue;

            if (!haveWave) { waveOff = 0.011 * float2(sin(p.y * 21 + t * 0.601320), sin(p.x * 17 - t * 0.503146 + 2)); haveWave = true; }
            float2 dp0 = p - been[0].xy;
            float2 bow = p + waveOff * smoothstep(0.0004, 0.048, dot(dp0, dp0));
            for (int j = 0; j < 15 && been[j + 1].z >= 0; j += stride) {
                int jn = min(15, j + stride); if (been[jn].z < 0) jn = min(15, j + 1);
                float2 v = been[jn].xy - been[j].xy, o = bow - been[j].xy; float u = saturate(dot(o, v) / max(1e-9, dot(v, v))); o -= v * u;
                float d2 = dot(o, o);
                if (d2 < bestW.x) { bestW = float3(d2, mix(been[j].zw, been[jn].zw, u)); bestI = i; }
            }
            if (bestW.x < 0.004 * 0.004) break;
        }
        if (bestI >= 0) {
            bestW.x = sqrt(bestW.x);
            float old = saturate(bestW.y / 1.5), wide = 0.006 + 0.026 * old, x = bestW.x / wide;
            float there = smoothstep(0.08, 0.55, bestW.z) * (1 - old) * smoothstep(0.045, 0.028, bestW.x) * (1 - hush);
            if (there > 1e-4) {
                float airG = fine ? noise.sample(smooth_repeat, p * 0.55 + float2(0.3, -9.0 / 1024 * t), level(0)).g : 0.55;
                float thin = 0.0032 * exp(-bestW.y * 5), heat = exp(-bestW.x * bestW.x / (thin * thin)) * exp(-bestW.y * 16) * 1.2 + exp(-x * 1.3) * (0.05 + 0.24 * airG * airG) * (1 - old);
                float ember = 0, hx = 0.5;
                if (fine) {
                    float2 q = (p + float2(0, 0.05 * bestW.y * bestW.y)) * 74, cell = floor(q); float3 h = hash23(cell + bestI * 17.0); hx = h.x;
                    float2 o = (q - cell - 0.5 - (h.xy - 0.5) * 0.7) / 74; float size = 0.0008 + 0.0014 * h.z * h.z, endsE = 0.30 + 1.2 * fract(h.z * 7.3);
                    ember = exp(-dot(o, o) / (size * size)) * smoothstep(0.0, 0.12, 0.95 * exp(-x * x * 0.6) - h.y) * saturate(1.3 * (1 - bestW.y / endsE)) / max(0.25, 1 - old);
                }
                float amt = (heat + 1.4 * ember) * there;
                if (amt > 0.003) {
                    c += gas(key, amt, hue(-0.55 * (bestI / 2) + mix(GOLD, VIOLET, saturate(old * 1.2 + (hx * 0.5 - 0.2) * saturate(ember * 4)))));
                    cover = max(cover, heat * there * 0.4);
                }
            }
        }
    }

    // Prominences on the closest dancer's matching shoulder side, plus hands at the drop (shoulders only on a hot phone).
    int who = 0;
    if (all > 1) {
        float bestD2 = 1e9;
        for (int n = 0; n < all; n++) {
            if (n > 0 && f.heads[n].w < 0.05) continue;
            float2 dp = p - float2(f.heads[n].x, f.heads[n].y - 2.0 * f.heads[n].z);
            float d2 = dp.x * dp.x * 2.5 + dp.y * dp.y;
            if (d2 < bestD2) { bestD2 = d2; who = n; }
        }
    }
    float z = f.heads[who].z;
    if (z >= 0.005 && (who == 0 || f.heads[who].w >= 0.05)) {
        float beat = 1 / max(0.5, f.beat.w);
        int sideIdx = p.x >= f.heads[who].x ? 1 : 0;   // left shoulder sprays left, right shoulder sprays right
        int nProm = (b.w > 0 && fine && all == 1) ? 3 : 1;
        for (int k = 0; k < nProm; k++) {
            int i = k == 0 ? sideIdx : (k + 1);   // 0/1 shoulder, 2/3 hands at drop
            float side = i & 1 ? 1 : -1;
            float2 foot = i > 1 ? f.hands[i - 2].xy : f.heads[who].xy + float2(side * 1.55, -2.15) * z;
            if (i > 1 && side * (foot.x - f.dancer.x) < 0.5 * z) continue;
            float2 q = float2((p.x - foot.x) * side, p.y - foot.y);
            if (q.x < -0.02 - 0.45 * z || q.x > 0.22 || q.y < -0.20 || q.y > 0.16) continue;
            float turns = f.beat.y / 8 + float4(0.0, 0.5, 0.25, 0.75)[i] + 0.25 * who, age = fract(turns) * 8 * beat, luck = hash21(float2(fmod(floor(turns), 128.0), i + 2.0 + who * 5));
            float high = z * (0.8 + 0.8 * luck) * (0.45 + 0.75 * f.mood.y) * (i > 1 ? 0.55 : 1.0);
            if (b.w > 0 && b.x < 3.2) { age = b.x - float4(0.02, 0.42, 0.62, 0.20)[i] - 0.13 * who; high = z * float4(2.1, 1.2, 0.6, 1.0)[i]; }
            if (age < 0 || age > 2.4 || (!fine && age > 3.5 * beat)) continue;
            float2 jet = fountain(q + float2(0.45, 0.40) * z * (i > 1 ? 0.5 : 1.0), age, high, luck + i * 0.21, fine && all == 1, noise);
            float r2 = dot(q, q), root = r2 < 4.5 * z * z ? exp(-r2 / (0.50 * z * z)) * smoothstep(0.0, 0.08, age) * exp(-age * 1.3) * (i > 1 ? 0.6 : 1.0) : 0.0;
            float heat = (jet.x * 0.95 + root * 0.60) * (0.85 + 0.35 * f.mood.x) * (1 - hush);
            if (heat > 0.003) {
                c += gas(key, heat, hue(mix(0.55, VIOLET, smoothstep(0.1, 1.9, jet.y)) + (i & 1 ? 0.0 : -0.25) - 0.55 * who));
                cover = max(cover, saturate(jet.x * 0.5 + root * 0.4));
            }
        }
    }
    if (c.r + c.g + c.b > 1e-4) c = hotter(f, key, c);
    return float4(max(0.0, c), saturate(cover)) * f.dancer.w * smoothstep(ends, ends * 0.8, d);
}

float4 front(float2 p, constant Frame &f, texture2d<float> noise) {
    float fade = smoothstep(0.35, 0.9, f.veil.x); if (fade <= 0) return 0;
    bool fine = f.view.w > 0.45;
    float speed = 0.3 + 0.5 * f.mood.x + f.mood.z, sound = f.mood.z > 0 ? 1.0 : 1 - f.mood.w;
    float2 q = p + f.eye.xy * 1.6 - HEART; float r = length(q); float2 way = q / max(r, 1e-4);
    float2 e = embers(way, r, 0.9, fine ? 15 : 11, (0.05 + 0.08 * f.mood.x + 0.20 * f.mood.z) * (fine ? 1.0 : 0.72), f.time.z, 1331, speed, f.view.y * 2);
    float3 c = 0; float2 key = 0; bool haveKey = false;
    if (e.x > 1e-4) {
        key = to_lab(f.colours[2].rgb).yz; haveKey = true;
        c += gas(key, (0.8 + 0.6 * fract(e.y * 5)) * e.x, hue(e.y < 0.2 ? TEAL + 0.4 : mix(MAGENTA, GOLD, fract(e.y * 3)))) * smoothstep(0.12, 0.3, r) * sound;
    }

    // The drop throws a few big ones right past the lens, so near that they're only soft light. None goes by the face or Juju.
    if (f.mood.z > 0) {
        float age = burst(f).x; int count = fine ? 6 : 3;
        for (int i = 0; i < count; i++) {
            float3 h = hash23(float2(i, 7.7 + floor(f.time.w * 97))); float when = age - 0.10 - 0.17 * i - 0.1 * h.z; if (when < 0 || when > 0.8) continue;
            float a = float(i) * 2.4 + h.x * 0.6 + 2.2; a = a - 6.28319 * floor(a / 6.28319);
            float2 dir = float2(cos(a), sin(a)); if (dir.x > 0.2 && dir.y < 0.75) dir = float2(-dir.x, dir.y);
            float far = 0.05 * exp(when * (4.2 + 1.6 * h.y)); float2 to = p - (HEART + dir * far);
            float size = 0.010 + far * (0.055 + 0.05 * h.z), l = dot(to, dir), lx = l > 0 ? l : l * 0.45, ly = dot(to, float2(-dir.y, dir.x));
            float s2 = (lx * lx + ly * ly) / (size * size);
            if (s2 > 6.5) continue;
            if (!haveKey) { key = to_lab(f.colours[2].rgb).yz; haveKey = true; }
            c += gas(key, (0.90 - 0.30 * h.y) * exp(-s2 * 1.6), hue(float4(0.45, -0.75, 0.1, -1.4)[i & 3])) * 0.75 * smoothstep(0.16, 0.28, far) * smoothstep(0.8, 0.55, when);
        }
    }
    return float4(max(0.0, c), 0) * fade;
}

} }
SPACE_WORLD(supernova)
