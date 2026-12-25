// What every world gets, what it gives back, and tools they share. Included by every .metal file in Space.
//
// p is a place in the view, in heights of the view: (0, 0) is the centre, y goes up, so y runs from -0.5 to 0.5
// and x from -aspect / 2 to aspect / 2. Colours are linear and may be brighter than 1, the stage adds bloom and
// maps them to the screen. Everything returned is premultiplied by its alpha.
#ifndef SPACE_H
#define SPACE_H
#include <metal_stdlib>
using namespace metal;

namespace space {

/// The same for every pixel of one picture. Mirrors SpaceFrame in Swift, field by field.
struct Frame {
    float4 view;       // x width / height   y size of a pixel   z how dark the room is, 0…1   w quality, 1 full … 0 a hot phone
    float4 time;       // x seconds, wraps at 1024   y seconds since this world appeared   z how far we have flown, wraps at 1024   w seed of the song, 0…1
    float4 beat;       // x phase of the beat, 0 on the beat   y beats so far, wraps at 1024   z phase of a bar of four   w beats per second
    float4 sound;      // x bass   y middle   z treble   w loudness, all 0…1 and already smooth
    float4 mood;       // x energy of the song, 0…1, slow   y how hard both dance, 0…1   z drop: 1 at the drop, gone after two bars   w hush: 1 while the song holds its breath
    float4 veil;       // x how much of the room has given way to space, 0…1   y how far into a change of worlds, 0…1   z height of the horizon   w height of the floor under the feet
    float4 eye;        // xy where the viewer's eye is, follows the dancer and drifts, about ±0.1   z roll in radians   w the ground: 0 none, 1 glass, 2 water, 3 dust, 4 grid
    float4 colours[5]; // deep, body, accent, glow, spark: the world's own, tinted by the cover of the song
    float4 dancer;     // xy middle of the body   z its height   w how surely somebody is there, 0…1
    float4 head;       // xy   z radius   w beats since the last drop, 999 if there was none
    float4 hands[2];   // xy   z speed in heights a second
    float4 feet;       // xy left   zw right
    float4 juju;       // xy middle   z its size   w side of the square its picture covers, 0 without one
    float4 trail[128]; // the way of up to 8 hands, 16 places each: hands 0 and 1 belong to the dancer Juju dances with, 2 and 3 to the second person, and so on.
                       // Newest first, about 0.1 s apart. xy place   z seconds ago, below 0 for “no place”   w speed in heights a second
    float4 people;     // x how many are in the picture, 0…4   y how many hands are up, 0…1 of all   z how much they move together, 0…1   w free
    float4 heads[4];   // xy   z radius   w how surely, 0…1. heads[0] is the same as head
    float4 steps[4];   // the feet of each of them, xy left, zw right. steps[0] is the same as feet
    float4 touch;      // where hands of two people met: xy the place   z seconds ago, below 0 for never   w how hard, 0…1
    float4 reach[8];   // a box around the whole trail of each hand: xy the lowest corner, zw the highest. 1, 1, -1, -1 without a trail, all 0 if nobody worked it out
};

constexpr sampler smooth_repeat(coord::normalized, address::repeat, filter::linear, mip_filter::linear);

// MARK: - Chance and noise

inline float hash11(float x) { x = fract(x * 0.1031); x *= x + 33.33; x *= x + x; return fract(x); }
inline float hash21(float2 p) { float3 q = fract(float3(p.xyx) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
inline float2 hash22(float2 p) { float3 q = fract(float3(p.xyx) * float3(0.1031, 0.1030, 0.0973)); q += dot(q, q.yzx + 33.33); return fract((q.xx + q.yz) * q.zy); }
inline float3 hash23(float2 p) { float3 q = fract(float3(p.xyx) * float3(0.1031, 0.1030, 0.0973)); q += dot(q, q.yxz + 33.33); return fract((q.xxy + q.yzz) * q.zyx); }
inline float hash31(float3 p) { p = fract(p * 0.1031); p += dot(p, p.zyx + 31.32); return fract((p.x + p.y) * p.z); }

/// Still noise that hides banding and the steps of a ray. Interleaved gradient noise.
inline float dither(float2 pixel) { return fract(52.9829189 * fract(dot(pixel, float2(0.06711056, 0.00583715)))); }

inline float noise2(float2 p) {
    float2 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f);
    return mix(mix(hash21(i), hash21(i + float2(1, 0)), f.x), mix(hash21(i + float2(0, 1)), hash21(i + 1), f.x), f.y);
}
inline float noise3(float3 p) {
    float3 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f);
    float4 a = mix(float4(hash31(i), hash31(i + float3(0, 1, 0)), hash31(i + float3(0, 0, 1)), hash31(i + float3(0, 1, 1))),
                   float4(hash31(i + float3(1, 0, 0)), hash31(i + float3(1, 1, 0)), hash31(i + float3(1, 0, 1)), hash31(i + 1)), f.x);
    float2 b = mix(a.xz, a.yw, f.y);
    return mix(b.x, b.y, f.z);
}
inline float2x2 turn(float a) { float s = sin(a), c = cos(a); return float2x2(c, s, -s, c); }

/// Clouds. The texture holds four different tiling noises (r soft, g ridged, b cells, a fine), so an octave costs one look.
inline float cloud(float2 p, texture2d<float> noise, int octaves) {
    float sum = 0, amount = 0.5, all = 0;
    for (int i = 0; i < octaves; i++) {
        sum += amount * noise.sample(smooth_repeat, p, level(0)).r;
        all += amount; amount *= 0.5; p = turn(0.7) * p * 2.03 + 0.17;
    }
    return sum / all;
}

// MARK: - Colour

inline float3 to_lab(float3 c) {
    float3 lms = float3(dot(c, float3(0.4122214708, 0.5363325363, 0.0514459929)), dot(c, float3(0.2119034982, 0.6806995451, 0.1073969566)), dot(c, float3(0.0883024619, 0.2817188376, 0.6299787005)));
    lms = sign(lms) * pow(abs(lms), 1.0 / 3);
    return float3(dot(lms, float3(0.2104542553, 0.7936177850, -0.0040720468)), dot(lms, float3(1.9779984951, -2.4285922050, 0.4505937099)), dot(lms, float3(0.0259040371, 0.7827717662, -0.8086757660)));
}
inline float3 from_lab(float3 c) {
    float3 lms = float3(c.x + 0.3963377774 * c.y + 0.2158037573 * c.z, c.x - 0.1055613458 * c.y - 0.0638541728 * c.z, c.x - 0.0894841775 * c.y - 1.2914855480 * c.z);
    lms = lms * lms * lms;
    return float3(dot(lms, float3(4.0767416621, -3.3077115913, 0.2309699292)), dot(lms, float3(-1.2684380046, 2.6097574011, -0.3413193965)), dot(lms, float3(-0.0041960863, -0.7034186147, 1.7076147010)));
}
/// Two colours that meet without turning grey on the way.
inline float3 blend(float3 a, float3 b, float t) { return max(0.0, from_lab(mix(to_lab(a), to_lab(b), t))); }
/// The five colours of the world as one ramp, from its deep to its spark.
inline float3 ramp(constant Frame &f, float t) {
    t = saturate(t) * 4; int i = min(3, int(t));
    return blend(f.colours[i].rgb, f.colours[i + 1].rgb, smoothstep(0.0, 1.0, t - i));
}

/// The world's five colours and the hues between and beside them, all the way round. x runs in a circle, whole numbers are the same place.
/// It never goes grey: where two opposite colours meet, the hue takes the short way round the wheel and stays strong.
///     c += shades(f, 0.3 + 0.2 * noise + 0.05 * f.beat.y) * light;
inline float3 shades(constant Frame &f, float x) {
    x = fract(x) * 5; int i = min(4, int(x)), j = (i + 1) % 5; float t = smoothstep(0.0, 1.0, x - i);
    float3 a = to_lab(f.colours[i].rgb), b = to_lab(f.colours[j].rgb); float m = length(a.yz), n = length(b.yz);
    // Dark and pale colours have little hue of their own, they borrow it from the other one.
    float2 u = m > 0.015 ? a.yz / m : b.yz / max(n, 1e-3), v = n > 0.015 ? b.yz / n : u;
    float from = atan2(u.y, u.x), way = atan2(u.x * v.y - u.y * v.x, dot(u, v));
    // Halfway it swings a little past the straight line, so neighbours of both show up on the way.
    float hue = from + way * t + 0.42 * sin(t * 6.28318) * (i & 1 ? -1.0 : 1.0), strong = max(mix(m, n, t), 0.10 + 0.05 * sin(t * 3.14159));
    float3 c = float3(max(0.42, mix(a.x, b.x, t)), cos(hue) * strong, sin(hue) * strong);
    return max(0.0, from_lab(c));
}
/// The colours of a soap film. angle is how straight we look at it: 1 head on, 0 grazing (dot of the normal and the view). thickness 0…1 is thin to thick,
/// let it flow with noise and time. Around 0.5 in the middle, so multiply it with your light.
///     c += light * film(n.z, 0.35 + 0.3 * cloud(p * 2 + f.time.x * 0.03, noise, 2)) * pow(1 - n.z, 2.0);
inline float3 film(float angle, float thickness) {
    // Light goes through, comes back and meets itself. Water bends it by 1.33, and each colour has its own wavelength, in micrometres.
    float inside = sqrt(1 - (1 - angle * angle) / 1.77), path = 2 * 1.33 * mix(0.12, 0.72, thickness) * inside;
    float3 wave = 0.5 - 0.5 * cos(6.28318 * path / float3(0.650, 0.532, 0.450));
    // Thick films mix towards pearl.
    return mix(wave, float3(0.5), 0.35 * smoothstep(0.55, 1.0, thickness)) * float3(1.0, 0.96, 1.06);
}

// MARK: - Depth and light

/// Where a point lies on a layer this far away: 0 is right in front of the lens, 1 the room, 10 a planet, 1000 the stars.
/// Near layers slide against far ones when the dancer moves, which is what makes it deep.
inline float2 layer(float2 p, float depth, constant Frame &f) { return turn(f.eye.z) * (p + f.eye.xy / max(0.35, depth)); }

/// A soft light of radius r, 1 in the middle.
inline float glow(float distance, float r) { float k = saturate(1 - distance / max(1e-4, r)); return k * k * (3 - 2 * k); }
/// How far a pulse has come since the beat: 1 on the beat, falling. A larger k falls faster.
inline float pulse(constant Frame &f, float k = 5) { return exp(-f.beat.x * k); }

/// For auras: how much this place near the outline faces a light at `sun`, 0…1, soft and steady. Same d, edge and p as your aura gets.
///     line *= 0.12 + 0.88 * facing(d, edge, p, sun, f);     only the side towards the light shines
inline float facing(float d, float2 edge, float2 p, float2 sun, constant Frame &f) {
    float2 way = (p - edge) * (d < 0 ? -1.0 : 1.0), body = (edge - f.dancer.xy) * float2(2.4, 1.0) / max(0.2, f.dancer.z), to = sun - edge;
    // Mostly where the edge itself looks, a little which side of the body it's on. Between two limbs the way is short, so only the body counts.
    float2 n = way / max(3e-4, abs(d)) * 0.8 + body / max(0.3, length(body)) * 0.35;
    float turned = smoothstep(-0.35, 0.95, dot(n, to / (length(to) + 0.05)));
    return max(turned, 0.85 * exp(-dot(to, to) * 45));  // right behind the body it shines on both sides
}

/// How many hands there are: 2 for one person, 8 for four.
inline int hands(constant Frame &f) { return 2 * clamp(int(f.people.x + 0.5), 1, 4); }

/// The person closest to a place, 0…3. 0 is the one Juju dances with. Gives everybody a hue of their own: shades(f, x + 0.13 * whose(p, f))
inline int whose(float2 p, constant Frame &f) {
    int best = 0, all = clamp(int(f.people.x + 0.5), 1, 4); if (all == 1) return 0;
    float least = 1e9;
    for (int i = 0; i < all; i++) {
        if (f.heads[i].w < 0.05) continue;
        float2 a = f.heads[i].xy, v = (f.steps[i].xy + f.steps[i].zw) * 0.5 - a, o = p - a; o -= v * saturate(dot(o, v) / max(1e-6, dot(v, v)));
        float far = dot(o, o) / max(0.01, dot(v, v)); if (far < least) { least = far; best = i; }
    }
    return best;
}

/// The way a hand has taken in the last 1.6 seconds, as one smooth curve: x the distance to it, y how many seconds ago the hand was there, z how fast it was.
/// x is 9 without one, and when it's further away than `reach`. A small reach costs next to nothing, so ask only for as much as your light is wide:
///     for (int h = 0; h < hands(f); h++) { float3 w = way(p, f, h, 0.03); ink += exp(-pow(w.x / 0.004, 2.0)) * (1 - w.y / 1.6) * smoothstep(0.2, 1.2, w.z); }
inline float3 way(float2 p, constant Frame &f, int hand, float reach = 0.25) {
    constant float4 *at = f.trail + clamp(hand, 0, 7) * 16; float least = 1e9, sum = 0, along = 0; float2 old = 0; int near = -1;
    // Four comparisons for a hand that's somewhere else.
    float4 box = f.reach[clamp(hand, 0, 7)]; if (any(box != 0) && (any(p < box.xy - reach) || any(p > box.zw + reach) || box.z < box.x)) return float3(9, 0, 0);
    float4 a = at[0];
    for (int i = 0; i < 15; i++) {
        float4 b = at[i + 1]; if (a.z < 0 || b.z < 0) { a = b; continue; }  // a gap ends one curve, the next one begins behind it
        float2 v = b.xy - a.xy, o = p - a.xy; float t = saturate(dot(o, v) / max(1e-9, dot(v, v))); o -= v * t;
        // How long ago and how fast is a mix, mostly of what's nearest, so light around the curve has no hard borders.
        float far = dot(o, o), w = 1 / ((far + 2e-6) * (far + 2e-6)); sum += w; old += w * mix(a.zw, b.zw, t);
        if (far < least) { least = far; near = i; along = t; }
        a = b;
    }
    if (near < 0 || least > reach * reach) return float3(9, 0, 0);
    // The nearest piece and the one it meets there, as a curve through all places.
    float best = 9;
    for (int k = 0; k < 2; k++) {
        int i = k == 0 ? near : along < 0.5 ? near - 1 : near + 1; if (i < 0 || i > 14 || at[i].z < 0 || at[i + 1].z < 0) continue;
        float2 a = at[i].xy, v = at[i + 1].xy - a, m = i > 0 && at[i - 1].z >= 0 ? (at[i + 1].xy - at[i - 1].xy) * 0.5 : v, n = i < 14 && at[i + 2].z >= 0 ? (at[i + 2].xy - a) * 0.5 : v, q3 = m + n - 2 * v, q2 = 3 * v - 2 * m - n;
        float t = k == 0 ? along : along < 0.5 ? 1 : 0;
        for (int j = 0; j < 2; j++) { float2 r = a + t * (m + t * (q2 + t * q3)) - p, d = m + t * (2 * q2 + 3 * t * q3); t = saturate(t - dot(r, d) / max(1e-9, dot(d, d))); }
        best = min(best, length(a + t * (m + t * (q2 + t * q3)) - p));
    }
    return float3(best, old / sum);
}

/// The light a hand writes with: hot and thin at the hand, wider and dimmer with age, torn and crumbling before it ends, stronger where the hand
/// was fast. A hand that rests writes nothing. x how much light, 0…about 5   y how old, 0…1, for the hue   z a grain for sparks and dust, 0…1
///     for (int h = 0; h < hands(f); h++) { float3 k = ink(p, f, h); c += k.x * shades(f, 0.55 - 0.4 * k.y) + k.z * f.colours[4].rgb * 2; }
inline float3 ink(float2 p, constant Frame &f, int hand) {
    const float reach = 0.055; float3 w = way(p, f, hand, reach); if (w.x > reach) return 0;
    float age = saturate(w.y / 1.55), fast = smoothstep(0.10, 0.85, w.z), left = 1 - age; if (fast * left <= 0) return 0;
    // Matter that hangs in the air: it drifts up a little and falls apart in larger flakes the older it gets.
    float2 q = p + float2(0.010 * sin(w.y * 3 + p.y * 30), -0.035 * w.y) * age; float own = hand * 7.3 + f.time.w * 40;
    float large = noise2(q * 34 + own), fine = noise2(q * 120 + own * 3), torn = large * 0.62 + fine * 0.38;
    float width = (0.0024 + 0.0150 * pow(age, 0.75)) * (0.65 + 0.55 * fast) * (0.50 + 1.0 * large), x = w.x / max(width, f.view.y * 0.9);
    float body = exp(-x * x) * smoothstep(age * 0.92 - 0.24, age * 0.92 + 0.14, torn + 0.12), core = exp(-pow(w.x / 0.0022, 2.0)) * exp(-age * 3.5);
    float light = (body * (0.45 + 1.9 * exp(-age * 2.4)) + core * 3.2) * fast * smoothstep(0.0, 0.35, left) + exp(-w.x * mix(150.0, 60.0, age)) * 0.22 * fast * left * left;
    // Sparks come off where it tears, and further out the older it is.
    float2 cell = floor(q * 210), o = fract(q * 210) - 0.5; float3 h3 = hash23(cell + own);
    float wide = exp(-pow(w.x / (0.007 + 0.030 * age), 2.0)), spark = step(0.78, h3.z) * smoothstep(0.42, 0.05, length(o - (h3.xy - 0.5) * 0.5)) * (0.5 + 0.5 * sin(w.y * (9 + 14 * h3.x) + h3.y * 6.28));
    light *= smoothstep(reach, reach * 0.55, w.x);
    return float3(light, age, spark * wide * fast * smoothstep(0.03, 0.25, age) * smoothstep(0.0, 0.4, left));
}

/// How high a hand has been lately, 0…1, with the weight of something big. from and to are heights in the view. For curtains, skies and
/// everything else that's larger than a hand and hangs on it, so it neither jumps nor shivers:
///     float lift = lately(f, 0, -0.1, 0.3);
inline float lately(constant Frame &f, int hand, float from, float to) {
    float sum = 0, all = 0.05;
    for (int i = 0; i < 16; i++) {
        float4 a = f.trail[clamp(hand, 0, 7) * 16 + i]; if (a.z < 0) continue;
        float w = sin(M_PI_F * saturate(a.z / 1.6)); w *= w; all += w; sum += w * smoothstep(from, to, a.y);
    }
    return sum / all;
}

/// Stars on a grid, like the real sky: a hundred faint ones for every bright one, in clusters with empty places between them.
/// x light, y a number of its own for its colour (starlight(y) makes it cold or warm). share is how many cells have one, on average.
inline float2 stars(float2 p, float cells, float share, float px, float t) {
    float2 q = p * cells, i = floor(q), f = q - i - 0.5;
    float3 h = hash23(i + 17.0);
    // Where the sky is dense and where it's empty.
    float crowd = noise2(i * 0.11 + 3.7) * 0.65 + noise2(i * 0.31 + 9.1) * 0.35; crowd = smoothstep(0.22, 0.80, crowd);
    if (h.z > share * crowd * crowd * 3.4) return 0;
    float own = hash21(i + 71.3), bright = 0.05 + 0.20 * own * own + 0.75 * pow(own, 24.0);
    float size = max(px * 0.75, 0.0007 + 0.0010 * bright), d = length(f - (h.xy - 0.5) * 0.7) / cells;
    // Whole turns in the 1024 seconds after which time starts again. Faint stars twinkle more.
    float twinkle = 1 - (0.42 - 0.22 * bright) * (0.5 + 0.5 * sin(t * floor((1 + h.x * 3) * 163) * 0.0061359232 + h.y * 6.2831853));
    return float2(exp(-d * d / (size * size)) * bright * twinkle * 1.6, h.x);
}
/// The colour of a star: most of them nearly white, some a warm orange, a few ice blue. y comes from stars().
inline float3 starlight(float y) {
    float3 warm = float3(1.0, 0.62, 0.36), white = float3(1.0, 0.95, 0.88), cold = float3(0.62, 0.77, 1.0);
    return y < 0.5 ? mix(warm, white, smoothstep(0.0, 0.34, y)) : mix(white, cold, smoothstep(0.58, 1.0, y));
}

/// Tiny lights that sparkle: on snow, sequins, dust, water. x light, y a number of its own for its hue. p is a place on the thing itself, in heights, so
/// the lights stick to it. `turn` is what makes them catch the light: the angle of a surface, the eye, slow time. Every light swells and fades,
/// it never pops, and it's never smaller than a pixel, so it doesn't flicker when the picture moves.
///     float2 g = glint(p, 60, 0.3, f.eye.x * 9 + f.time.x * 0.15, f); c += g.x * shades(f, g.y) * 3;
inline float2 glint(float2 p, float cells, float share, float turn, constant Frame &f) {
    float2 q = p * cells, i = floor(q); float3 h = hash23(i + 5.3); float own = hash21(i + 41.7);
    if (own > share) return 0;
    // Each one is a little mirror with its own angle. It shines while that angle comes past.
    float shine = 0.5 + 0.5 * cos(6.28318 * (turn * (0.6 + 0.8 * h.z) + h.x * 7.1)); shine *= shine; shine *= shine; shine *= shine;
    float2 o = (q - i - 0.5 - (h.xy - 0.5) * 0.4) / cells; float px = f.view.y * 2, size = max(px * 0.8, 0.0009), d = dot(o, o) / (size * size);
    // A round core and a small soft cross.
    float cross = exp(-abs(o.x) / (size * 0.45) - abs(o.y) / (size * 3.2)) + exp(-abs(o.y) / (size * 0.45) - abs(o.x) / (size * 3.2));
    float room = 1 - smoothstep(0.30, 0.48, max(abs(q.x - i.x - 0.5), abs(q.y - i.y - 0.5)));  // gone before the cell ends
    return float2((exp(-d) + 0.35 * cross * shine) * shine * min(1.0, 0.0011 / size) * room, h.z);
}

// MARK: - What a world is

/// Put this at the end of a world's file. It needs, in namespace space::NAME:
///   float4 back(float2 p, constant Frame &f, texture2d<float> noise)      sky, planets, everything behind the dancer
///   float4 aura(float d, float2 edge, float2 p, constant Frame &f, texture2d<float> noise)
///                                                                          what hugs the body. d is the distance from its outline in heights,
///                                                                          negative inside, and edge the nearest place on the outline
///   float4 front(float2 p, constant Frame &f, texture2d<float> noise)     what flies past in front of everybody, mostly empty
#define SPACE_WORLD(NAME) \
    fragment float4 NAME##_back(space::Quad in [[stage_in]], constant space::Frame &f [[buffer(0)]], texture2d<float> noise [[texture(0)]]) { return space::NAME::back(in.p, f, noise); } \
    fragment float4 NAME##_front(space::Quad in [[stage_in]], constant space::Frame &f [[buffer(0)]], texture2d<float> noise [[texture(0)]]) { return space::NAME::front(in.p, f, noise); } \
    fragment float4 NAME##_aura(space::Quad in [[stage_in]], constant space::Frame &f [[buffer(0)]], texture2d<float> noise [[texture(0)]], texture2d<float> outline [[texture(1)]]) { \
        float3 o = space::nearest(in.uv, outline); return o.x > 0.6 ? float4(0) : space::NAME::aura(o.x, in.p - space::steady(in.uv, o, f, outline), in.p, f, noise); }

/// For a world whose front knows the dancers, so that light runs over arms and snow lies on shoulders. One more line at the end of the file, below
/// SPACE_WORLD(NAME), and one more function in space::NAME. d and edge are what the aura gets, d is 9 far away from everybody:
///   float4 front(float d, float2 edge, float2 p, constant Frame &f, texture2d<float> noise)
/// The plain front stays, for a stage that doesn't know this one. If it's the same but for the light on the bodies, let it call the other with d = 9.
#define SPACE_FRONT_ON(NAME) \
    fragment float4 NAME##_front_on(space::Quad in [[stage_in]], constant space::Frame &f [[buffer(0)]], texture2d<float> noise [[texture(0)]], texture2d<float> outline [[texture(1)]]) { \
        float3 o = space::nearest(in.uv, outline); bool far = o.x > 0.6; \
        return space::NAME::front(far ? 9.0 : o.x, far ? float2(99) : in.p - space::steady(in.uv, o, f, outline), in.p, f, noise); }

struct Quad { float4 position [[position]]; float2 uv; float2 p; };

/// The distance from the outline of the person, and the way back to it.
inline float3 nearest(float2 uv, texture2d<float> outline) {
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    return outline.sample(s, uv).xyz;
}

/// The way back to the outline, looking the same in the neighbourhood, so nothing that follows the edge flickers or breaks into dots.
inline float2 steady(float2 uv, float3 o, constant Frame &f, texture2d<float> outline) {
    float2 sum = 0; float all = 1e-5;
    for (int i = 0; i < 8; i++) {
        float a = i * 2.39996 + 0.5, r = (0.007 + 0.45 * min(abs(o.x), 0.08)) * (i < 3 ? 0.6 : 1.0); float3 q = nearest(uv + float2(cos(a) / f.view.x, sin(a)) * r, outline);
        if (abs(q.x) < 0.7) { sum += q.yz * (q.x < 0 ? -1.0 : 1.0); all += abs(q.x); }
    }
    return sum / all * (abs(o.x) < 3e-4 ? (o.x < 0 ? -3e-4 : 3e-4) : o.x);
}

}
#endif
