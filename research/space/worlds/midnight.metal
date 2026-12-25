// name: Midnight Ring
// for: jazz, swing, blues, bossa nova
// colours: #04060F #33639C #E0A03E #FFD395 #FFF1DA
// ground: none
// echoes: 0
#include "Space.h"

namespace space { namespace midnight {

// The planet is the unit of everything here: its radius is 1, its ring lies in the plane y = 0 and reaches from inner to outer.
constant float away = 3.0, lens = 1.00, flat = 0.93, inner = 1.20, outer = 1.76;

inline float square(float x) { return x * x; }

/// Everything that swings, worked out once a pixel. It comes a little after the beat, like a drummer who leans back.
struct Swing { float rock, ride, open, sun, part, burst, stays, breath; };
/// One tap on the cymbal, t beats ago. Smooth ~50 ms onset so swung hits never jump between frames.
inline float tap(float t) { return t <= 0 ? 0 : smoothstep(0.0, 0.12, t) * exp(-3.4 * t); }
inline Swing swing(constant Frame &f) {
    float late = f.beat.y - 0.16, since = 1 - f.mood.z, live = step(0.0001, f.mood.z);
    Swing s;
    s.rock = sin(3.14159 * late + 0.4 * sin(3.14159 * late)) * (0.35 + 0.65 * f.sound.w) * (1 - f.mood.w);
    // Ding, ding-a-ding: the ride cymbal, with its last note swung.
    float two = fract(late * 0.5) * 2;
    s.ride = (tap(two) + tap(two + 2) + 0.8 * (tap(two - 1) + tap(two + 1)) + 0.6 * (tap(two - 1.667) + tap(two + 0.333))) * f.sound.w * mix(1.0, 0.35, smoothstep(1.9, 2.9, f.beat.w));  // softer in fast songs, so it never flashes
    // The bass, softer in fast songs for the same reason.
    s.breath = mix(f.sound.x, 0.5 * f.sound.w, smoothstep(1.9, 2.9, f.beat.w)) * (1 - 0.8 * f.mood.w);
    // The drop: the sun comes round the planet, stays, and goes back slowly. In a lively song it never goes back all the way.
    float lively = 0.36 * smoothstep(0.50, 0.90, f.mood.x), drop = live * smoothstep(0.0, 0.26, since) * (1 - smoothstep(0.50, 1.0, since));
    s.sun = lively + (1 - lively) * drop;
    s.part = live * smoothstep(0.0, 0.10, since) * (1 - smoothstep(0.35, 1.0, since));
    s.burst = live * (1 - smoothstep(0.0, 0.28, since));
    s.stays = live * smoothstep(0.0, 0.10, since) * (1 - smoothstep(0.15, 0.95, since));
    s.open = 0.150 + 0.006 * s.rock + 0.014 * drop - 0.012 * f.mood.w;
    return s;
}

/// Gold leads here, then rose, then petrol. Every hue has its own place: gold on the ring and whatever comes near it, rose where things turn,
/// petrol in the shade, and violet only in the light at the pole and in a hairline of the ring's spectrum.
/// The neighbours of the world's own colours, so a tint from the cover carries all of them along. mist is smoke in plain light.
struct Hues { float3 violet, rose, teal, mist; };
inline Hues hues(constant Frame &f) {
    float3 blue = to_lab(f.colours[1].rgb), gold = to_lab(f.colours[2].rgb), spark = to_lab(f.colours[4].rgb);
    auto next = [](float3 lab, float angle, float light, float pure) { return max(0.0, from_lab(float3(lab.x * light, turn(angle) * lab.yz * pure))); };
    return { next(blue, 0.86, 1.15, 1.45), next(gold, -1.26, 1.00, 1.12), next(blue, -0.92, 1.38, 1.08), max(0.0, from_lab(mix(blue, spark, 0.42))) };
}
/// Lightweight subset for aura/hands: skips violet and spark to_lab, uses precomputed rotation constants.
/// On a hot phone (q <= 0.5) derives the same rose/petrol/mist tones linearly to save pow() calls.
struct AuraHues { float3 rose, teal, mist; };
inline AuraHues aura_hues(constant Frame &f) {
    float3 b = f.colours[1].rgb, g = f.colours[2].rgb, s = f.colours[4].rgb;
    if (f.view.w <= 0.5) {
        return {
            max(0.0, float3(g.r * 1.02 + b.r * 0.20, g.g * 0.52 + b.g * 0.14, g.b * 0.65 + b.b * 0.58)),
            max(0.0, float3(b.r * 0.45 + g.r * 0.10, b.g * 1.42 + g.g * 0.25, b.b * 1.28)),
            mix(b, s, 0.34)
        };
    }
    float3 blue = to_lab(b), gold = to_lab(g);
    float2 r_yz = float2(0.3058165 * gold.y + 0.9520905 * gold.z, -0.9520905 * gold.y + 0.3058165 * gold.z) * 1.12;
    float2 t_yz = float2(0.6058201 * blue.y + 0.7956018 * blue.z, -0.7956018 * blue.y + 0.6058201 * blue.z) * 1.08;
    return {
        max(0.0, from_lab(float3(gold.x, r_yz))),
        max(0.0, from_lab(float3(blue.x * 1.38, t_yz))),
        mix(b, s, 0.34)
    };
}
/// What a grain of ice flashes in: white, rose, petrol and back to white.
inline float3 frost(float x, thread const Hues &h, float3 white) {
    x = fract(x) * 3; float k = smoothstep(0.15, 0.85, fract(x));
    return x < 1 ? mix(white, h.rose * 1.5, k) : x < 2 ? mix(h.rose * 1.5, h.teal * 1.7, k) : mix(h.teal * 1.7, white, k);
}

/// Mother of pearl: gold, copper, rose, petrol and back to gold.
inline float3 pearl(float x, thread const Hues &h, float3 gold) {
    x = fract(x) * 4; float k = smoothstep(0.0, 1.0, fract(x));
    float3 copper = mix(gold * float3(1, 0.62, 0.40), h.rose, 0.25);
    return x < 1 ? mix(gold, copper, k) : x < 2 ? mix(copper, h.rose, k) : x < 3 ? mix(h.rose, h.teal, k) : mix(h.teal, gold, k);
}

/// How much ice there is, u is 0 at the inner end of the ring and 1 at the outer one. y is how pale it is.
/// foot is how much of u one pixel sees, so grooves that are too fine fade before they shimmer.
inline float2 ice(float u, float foot, int detail, texture2d<float> noise) {
    float e = max(foot * 0.8, 0.0016);
    auto line = [&](float k, float row) { return (noise.sample(smooth_repeat, float2(u * k, row), level(0)).r - 0.5) * saturate(1.9 - foot * k * 9); };
    auto groove = [&](float k, float row) {
        float keep = saturate(1.9 - foot * k * 9), o = foot * 0.3; if (keep <= 0) return 0.0f;
        return keep * (noise.sample(smooth_repeat, float2((u - o) * k, row), level(0)).r + noise.sample(smooth_repeat, float2((u + o) * k, row), level(0)).r - 1);
    };
    auto between = [&](float from, float to) { return smoothstep(from - e, from + e, u) * smoothstep(to + e, to - e, u); };
    auto gap = [&](float at, float half_width) { return 1 - smoothstep(half_width + e, half_width - e, abs(u - at)) * saturate(half_width * 2 / e); };
    float wide = line(2.3, 0.13), mid = line(7.1, 0.37), fine = detail > 0 ? groove(21, 0.61) : 0, finest = detail > 1 ? groove(50, 0.83) : 0;
    // Three broad bands with clear gaps between them, and a thin lonely one outside.
    float bands = 0.75 * mid + 0.55 * fine + 0.45 * finest;
    float dust = between(0.0, 0.215) * (0.05 + 0.24 * smoothstep(0.0, 0.215, u)) * (1 + 2.2 * bands);
    float main = between(0.240, 0.615) * (0.80 + 0.55 * wide) * (1 + 1.1 * bands) * gap(0.335, 0.006);
    float far = between(0.690, 0.930) * (0.52 + 0.30 * wide) * (1 + 1.1 * bands) * gap(0.865, 0.007);
    float lonely = exp(-square((u - 0.985) / max(0.0045, foot * 0.7))) * 0.75 * saturate(0.0045 / max(foot * 0.7, 1e-4) + 0.2);
    return float2(saturate(dust + main + far + lonely), saturate(0.55 + 0.9 * wide + 0.9 * mid + 0.7 * fine - 0.35 * step(u, 0.22)));
}

// MARK: - Smoke

/// A place in the picture that is being pushed about. No push stretches its area, which is why it moves like air.
struct Drift { float2 q, gx, gy; };
/// Slides the picture along itself, first sideways, then up and down.
inline void sway(thread Drift &m, float k, float across, float along, float t, float h) {
    float u = k * (m.q.y - t) + h, w = u * 0.43 + h, s1 = across / k, s2 = along / k;
    m.q.x += s1 * (sin(u) + 0.6 * sin(w)); m.gx += across * (cos(u) + 0.258 * cos(w)) * m.gy;
    float v = k * 1.17 * m.q.x + t * 1.3 + h * 1.7;
    m.q.y += s2 * sin(v); m.gy += along * 1.17 * cos(v) * m.gx;
}
/// Position-only sway for aura and hand smoke (no Jacobian needed).
inline float2 sway_pos(float2 q, float k, float across, float along, float t, float h) {
    float u = k * (q.y - t) + h;
    q.x += (across / k) * (sin(u) + 0.6 * sin(u * 0.43 + h));
    q.y += (along / k) * sin(k * 1.17 * q.x + t * 1.3 + h * 1.7);
    return q;
}
/// Rolls the picture up around points that rise on one side of the thread.
inline void curl(thread Drift &m, float every, float side, float reach, float turns, float t, float h) {
    float y = (m.q.y - t) / every + h, i = floor(y); float2 r = hash22(float2(i, h * 31 + 5));
    float2 to = float2(m.q.x - side * (0.7 + 0.6 * r.x), (y - i - 0.5 - 0.16 * (r.y - 0.5)) * every);
    float room = reach * (0.8 + 0.2 * r.y), k = 1 - dot(to, to) / (room * room);
    if (k <= 0) return;
    // Fast in the middle and slow outside, like water over a drain.
    float strong = sign(side) * turns * (0.35 + 0.65 * r.x), l = 1 / (1 + 6 * (1 - k)), a = strong * k * k * l, s = sin(a), c = cos(a);
    float2 ga = strong * (2 * k * l + 6 * k * k * l * l) * (-2 / (room * room)) * (to.x * m.gx + to.y * m.gy);
    float2 now = float2(c * to.x - s * to.y, s * to.x + c * to.y), gx = c * m.gx - s * m.gy - now.y * ga, gy = s * m.gx + c * m.gy + now.x * ga;
    m.q += now - to; m.gx = gx; m.gy = gy;
}
/// Smoke from one thread. It rises straight, begins to sway, stretches, thins out and tears.
/// at.y is 0 where it starts and grows upwards. x how thick it is, y how much light it catches, z how far it has turned from upright, w a number that runs across it. opens is how far a curl may turn, in radians.
inline float4 smoke(float2 at, float t, float seed, float wide, float2 sun, float px, float wild, float opens, bool full, texture2d<float> noise) {
    float g = smoothstep(0.30, 1.02, at.y), up = t * 0.10, late = smoothstep(0.30, 1.0, at.y);
    Drift m = { at, float2(1, 0), float2(0, 1) };
    // Air is never quite still. This keeps the folds from looking like waves.
    float2 gust = !full ? 0 : float2(noise2(at * float2(4.2, 3.0) + float2(seed * 40, -up * 2.6)), noise2(at * float2(3.6, 4.6) + float2(seed * 40 + 9, 5 - up * 3.4))) - 0.5;
    m.q += gust * float2(0.17, 0.10) * wild * (0.12 + 0.88 * g);
    sway(m, 7.6, wild * mix(0.62, 0.95, g) * smoothstep(0.0, 0.24, at.y), wild * mix(0.20, 0.72, g) * smoothstep(0.0, 0.24, at.y), up, seed * 17);
    // One curl at a time, high up, and it never closes.
    if (full && opens > 0) curl(m, 1.5, 0.075, 0.19, opens * smoothstep(0.76, 1.02, at.y), up * 1.04, seed + 0.21);
    sway(m, 13.0, wild * mix(0.04, 0.34, g), wild * 0.30 * g, up * 1.12, seed * 29);
    float2 q = m.q; float w = wide * (0.115 + 0.13 * smoothstep(0.0, 0.40, at.y) + 1.05 * g), steep = length(m.gx), z = q.x / w, blurs = steep / w * px;
    // A bundle of thin sheets. Each has one edge that is sharp in places and thins out towards the middle, with fine threads between them.
    float4 uneven = noise.sample(smooth_repeat, float2(seed + 0.1 + q.x * 0.5, (q.y - up) * 0.45), level(0));
    float3 strong = float3(smoothstep(0.25, 0.75, uneven.r), smoothstep(0.45, 0.85, uneven.g), smoothstep(0.70, 0.30, uneven.r));
    // Below, it's one dense thread. The edge is sharp on one side only, and only for short pieces.
    float thread_like = 1 - smoothstep(0.22, 0.60, at.y), e = max(mix(0.09, 0.55, smoothstep(0.75, 0.35, uneven.g)) + 0.10 * late, blurs), body = exp(-z * z * 0.7);
    auto sheet = [&](float from, float into) { float d = (z - from) * into; return smoothstep(-e, e, d) * (0.55 * exp(-max(0.0, d) * 6) * min(1.0, 0.09 / e) + 0.40 * exp(-max(0.0, d) * 1.5)); };
    float hollow = sheet(-0.95, 1) * (0.30 + 0.85 * strong.x) + 0.75 * sheet(0.85, -1) * (0.15 + strong.y) * (1 - 0.6 * thread_like) + 0.45 * sheet(1.75, -1) * strong.z;
    float scale = 0.16, x = z * scale + seed, row = seed + (q.y - up) * 0.09;
    float ridge = noise.sample(smooth_repeat, float2(x, row), level(0)).g, beside = full ? noise.sample(smooth_repeat, float2(x + 0.004, row), level(0)).g : ridge;
    float keep = saturate(1.5 - blurs * scale * 60), fibre = mix(0.16, pow(ridge, 8.0) * 1.9, keep);
    float thick = mix(body * 0.80 * fibre + 0.72 * hollow, exp(-z * z * 1.3) * (0.55 + 0.75 * fibre) + 0.25 * hollow, thread_like * 0.8);
    // Older smoke is drawn out into strands with more and more air between them, until nothing is left.
    float2 strand = float2(q.x * 2.6 / (0.4 + wide * 14) + seed * 3, (q.y - up) * 0.24);
    float tear = 0.62 * noise.sample(smooth_repeat, strand, level(0)).r + 0.38 * (full ? noise.sample(smooth_repeat, strand * float2(3.1, 2.3) + 0.4, level(0)).r : 0.5), from = mix(-0.40, 0.46, smoothstep(0.10, 0.85, at.y));
    thick *= smoothstep(from, from + 0.50, tear) * mix(1.0, 1.5, late);
    float lit = saturate(0.5 + 5 * keep * (beside - ridge) * dot(m.gx / max(steep, 1e-4), sun) + 0.3 * hollow);
    return float4(thick * smoothstep(0.0, 0.10, at.y) * smoothstep(1.15, 0.60, at.y), lit, abs(m.gx.y) / max(steep, 1e-4), z * 0.5 + uneven.r);
}

// MARK: - Behind the dancer

/// Stars, a few bright and most of them faint.
inline float sparks(float2 p, float cells, float share, float px, float t) {
    float2 q = p * cells, i = floor(q); float3 h = hash23(i + 17.0);
    if (h.z > share) return 0;
    float d = length(q - i - 0.5 - (h.xy - 0.5) * 0.7) / cells, k = h.z / share, size = max(px * 0.62, 0.0010);
    return exp(-d * d / (size * size)) * (0.05 + 0.95 * k * k * k * k) * (0.8 + 0.2 * sin(t * (0.6 + h.x * 2) + h.y * 6.28));
}

float4 back(float2 p, constant Frame &f, texture2d<float> noise) {
    float px = f.view.y * 2;
    Swing s = swing(f);
    float3 deep = f.colours[0].rgb, blue = f.colours[1].rgb, gold = f.colours[2].rgb, pale = f.colours[3].rgb, spark = f.colours[4].rgb;

    Hues h = hues(f); float live_drop = step(0.0001, f.mood.z);

    // A camera close to the ring, just above it.
    float2 q = turn(-0.25 - 0.007 * s.rock) * (layer(p, 12, f) - float2(0.18, 0.07));
    float sb = s.open, cb = sqrt(1 - sb * sb);
    float3 from = away * float3(0, sb, cb), way = normalize(float3(q.x, q.y * cb - lens * sb, -lens * cb - q.y * sb));
    // The sun stands behind the planet, to the left, and a little below the ring.
    float angle = 0.52 + 0.30 * s.sun - 0.12 * f.mood.w;
    float3 sun = normalize(float3(-sin(angle), -0.24, -cos(angle)));

    // Sky.
    float3 c = deep * 0.35;
    float2 far = layer(p, 300, f);
    float drifts = noise.sample(smooth_repeat, far * float2(0.42, 0.7) + 0.2, level(0)).r; drifts = smoothstep(0.35, 0.80, drifts);
    float place = noise.sample(smooth_repeat, far * float2(0.30, 0.24) + float2(0.63, 0.11), level(0)).r;
    float3 gas = mix(mix(h.teal * 0.35, blue, smoothstep(0.20, 0.42, place)), mix(blue * 0.8, mix(gold * float3(1, 0.5, 0.3), h.rose, 0.45) * 0.55, smoothstep(0.58, 0.80, place)), smoothstep(0.40, 0.62, place));
    c += gas * 0.095 * drifts * drifts + mix(blue, h.teal, 0.45) * 0.008;
    float3 tone = mix(mix(spark, blue * 3, 0.45), mix(h.rose, pale, 0.35) * 1.5, smoothstep(0.52, 0.70, place));
    c += sparks(far + 3.1, 60, 0.10 + 0.45 * drifts, px, f.time.x) * tone * (0.5 + 0.7 * drifts);
    if (f.view.w > 0.5) c += sparks(layer(p, 90, f) + 9.7, 13, 0.12, px, f.time.x) * spark * 1.8;

    // The planet, slightly flat like Saturn.
    float3 o = from / float3(1, flat, 1), d = way / float3(1, flat, 1);
    float dd = dot(d, d), half_b = dot(o, d) / dd, near2 = dot(o, o) - half_b * half_b * dd, reach = -half_b;
    float height = sqrt(max(0.0, near2)) - 1;
    float3 limb = normalize(o + d * reach);
    float lit = dot(limb, sun);
    float seen = smoothstep(px * 1.2, -px * 1.2, height * lens / away);
    // Air on the edge: white gold low down, then gold, rose and petrol, and blue far above.
    float glowing = smoothstep(-0.30, 0.55, lit);
    float high = max(0.0, height);
    float3 air = (spark * 1.6 * exp(-high * 190) + gold * 1.25 * exp(-high * 95) + mix(gold, h.rose, 0.6) * 0.50 * exp(-high * 46) + h.teal * 0.42 * exp(-high * 21) + blue * 0.13 * exp(-high * 8)) * glowing * glowing;
    float2 side = normalize(float2(sun.x, sun.y * 0.55));
    float bead = pow(saturate(dot(normalize(q), side)), 500.0) * exp(-abs(height) * 60);
    // Keep drop glare slightly calmer directly behind the dancer's head so dark-room faces keep crisp contrast.
    float2 hf = (p - f.head.xy) / max(0.01, f.head.z * float2(1.4, 1.6));
    float head_calm = mix(1.0, smoothstep(0.6, 2.6, length(hf)), f.dancer.w * 0.55);
    air *= (1 + (0.45 * s.burst + 0.25 * s.sun) * head_calm); air += spark * bead * (0.25 + 4.8 * s.burst);
    float behind = 1e9;
    if (height < 0.004) {
        float t = reach - sqrt(max(0.0, (1 - near2) / dd)); behind = t;
        float3 n = normalize(o + d * t), at = n * float3(1, flat, 1);
        float day = dot(n, sun), low = saturate(1 + dot(n, normalize(d)));
        float turnround = atan2(n.x, n.z) * 0.32;
        float swirl = noise.sample(smooth_repeat, float2(turnround * 1.6 + f.time.z * 0.003, n.y * 1.5), level(0)).r - 0.5;
        float2 belt = float2(turnround * 0.22 + 0.4 + f.time.z * 0.001, n.y + swirl * 0.030);
        float broad = noise.sample(smooth_repeat, belt * float2(0.3, 0.85), level(0)).r, narrow = f.view.w < 0.5 ? broad : noise.sample(smooth_repeat, belt * float2(1, 3.1) + 0.3, level(0)).r;
        float belts = smoothstep(0.22, 0.80, 0.55 * broad + 0.45 * narrow);
        // Where the ring stands between the sun and the clouds, its shadow draws thin arcs.
        float s2 = -at.y / sun.y; float3 on = at + sun * s2;
        float shade = s2 > 0 ? 1 - 0.92 * ice((length(on.xz) - inner) / (outer - inner), 0.012, 0, noise).x : 1;
        float3 warmth = mix(gold * float3(0.75, 0.62, 0.50), pale, 0.25 + 0.6 * belts), cold = mix(blue * 0.9, mix(blue, spark, 0.45), belts);
        float3 ground = mix(warmth, cold, smoothstep(-0.08, 0.38, n.y + 0.10 * swirl));
        float dusk = pow(smoothstep(-0.10, 0.62, day), 1.5);
        float3 clouds = ground * dusk * shade * (0.16 + 1.25 * belts) * 1.5;
        // Night: just enough light from the ring to feel how large it is.
        clouds += (mix(gold, h.rose, 0.35) * (0.022 + 0.075 * s.breath) * exp(-abs(n.y + 0.05) * 3.8) + mix(h.teal, blue, 0.6) * 0.014 * smoothstep(-0.2, 0.7, n.y)) * (0.15 + 1.2 * belts);
        clouds += (mix(gold, pale, 0.6) * 0.8 + blue * 0.5) * glowing * glowing * pow(low, 6.0) * shade;
        // Far down on the dark side there are towns, warm and tiny, along valleys nobody has a map of.
        float facing_us = -dot(n, normalize(d)), night = smoothstep(-0.12, -0.50, day) * smoothstep(0.18, 0.55, facing_us);
        if (night > 0) {
            // They follow the bands of cloud: long, thin and broken, most of them tiny, with two or three large cities.
            float2 land = float2(turnround / 0.32 - f.time.z * 0.010, n.y * 1.1 + swirl * 0.05);
            float band = noise.sample(smooth_repeat, land * float2(0.17, 1.55) + 0.13, level(0)).r, valley = noise.sample(smooth_repeat, land * float2(0.55, 3.1) + 0.4, level(0)).g, big = noise.sample(smooth_repeat, land * float2(0.36, 0.95) + float2(0.71, 0.33), level(0)).r;
            float along = smoothstep(0.42, 0.72, band), road = smoothstep(0.70, 0.94, valley) * (0.15 + 0.85 * along), centre = smoothstep(0.66, 0.90, big) * (0.4 + 0.6 * along);
            float town = 0.006 + 0.05 * along * along + 0.55 * road * along + 0.50 * centre * centre;
            float2 cell = land * 124, id = floor(cell); float3 r3 = hash23(id + 41.0); float bright = pow(r3.x, 7.0), dot2 = length((cell - id - 0.2 - 0.6 * hash22(id + 9.0)) * float2(facing_us, 1));
            float lamp = exp(-square(dot2 / (0.15 + 0.22 * bright))) * step(r3.z, town) * (0.07 + 0.24 * r3.x + 1.7 * bright + 0.25 * centre);
            float3 warm = r3.y > 0.965 ? h.teal * 1.6 : r3.y > 0.90 ? h.rose * 1.4 : mix(gold * float3(1, 0.85, 0.7), pale, r3.y);
            clouds += night * (warm * lamp * (0.85 + 0.15 * sin(f.time.x * (1 + 2 * r3.x) + r3.y * 40)) + mix(gold, h.rose, 0.35) * (0.050 * centre * centre + 0.026 * along * road));
        }
        // Lightning far away in the clouds, one on every chord. It blooms smoothly inside the cloud deck and dies down.
        // Never more than two in a second, also in fast swing, and smooth onset/tail so no frame ever jumps.
        float chords = f.beat.w > 2.0 ? 4 : 2;
        for (int i = 0; i < (f.view.w > 0.5 ? 2 : 1); i++) {
            float chord = (f.beat.y - 0.16) / chords - 0.5 * i, id = floor(chord), t2 = (chord - id) * 2; float4 r4 = float4(hash23(float2(id, 3.0 + i * 11)), hash11(id + i * 57 + 0.5));
            float2 at_cloud = n.xy - float2(0.06 + 0.66 * r4.x, 0.02 + 0.62 * r4.y); float size = 0.06 + 0.09 * r4.z, near3 = dot(at_cloud, at_cloud) / (size * size);
            if (near3 > 7) continue;
            float wake = smoothstep(0.0, 0.34, t2);
            float shine = wake * wake * exp(-2.1 * max(0.0, t2 - 0.14)) * smoothstep(2.0, 1.45, t2) * 1.15 * (0.25 + 0.75 * f.sound.w) * (1 - f.mood.w);
            float4 puffs = noise.sample(smooth_repeat, n.xy * float2(0.75, 1.15) + r4.zw, level(0)); float lump = smoothstep(0.28, 0.80, puffs.r), vein = pow(puffs.g, 9.0);
            float3 hue = r4.w < 0.40 ? mix(gold, h.rose, 0.30) : r4.w < 0.75 ? mix(h.teal, blue, 0.35) * 1.15 : h.rose;
            clouds += (hue * max(0.0, exp(-near3 * 0.75) - 0.006) * (0.10 + 1.25 * lump * lump) + mix(hue, spark, 0.6) * vein * exp(-near3 * 2.4) * 0.9) * shine * seen * 1.35 * smoothstep(0.0, 0.3, facing_us);
        }
        // Light dances around the pole, as it does on Saturn. It answers the cymbal.
        if (n.y > 0.80) {
            float veil = noise.sample(smooth_repeat, float2(turnround * 2.2 + f.time.z * 0.02, 0.3 + f.time.z * 0.008), level(0)).r, ring_at = (length(n.xz) - 0.42 - 0.07 * (veil - 0.5)) / 0.05;
            clouds += mix(h.teal, h.violet, smoothstep(-0.5, 1.3, ring_at)) * exp(-square(ring_at * (ring_at > 0 ? 0.65 : 1.5))) * (0.12 + 1.1 * veil * veil) * (0.50 + 0.85 * s.ride) * 0.95;
        }
        c = mix(c, clouds, seen);
    }
    c += air * (1 - seen);

    // The moon of this turn. xyz where it is, w how large, 0 while there is none.
    float turns = (f.beat.y - 2) / 16, beats16 = floor(turns), pass = (turns - beats16) * 16 / 7; float3 chance = hash23(float2(beats16, 4.0));
    float moon_vis = pass < 1 ? smoothstep(0.0, 0.05, pass) * smoothstep(1.0, 0.90, pass) : 0;
    float round_moon = mix(-2.42, -1.66, pass);  // out from behind the planet, along the far end of the ring
    float4 moon = moon_vis > 0 ? float4(1.86 * sin(round_moon), 0.17 + 0.06 * chance.x, 1.86 * cos(round_moon), 0.036 + 0.018 * chance.y) : 0;

    // The ring. It comes round the planet from behind on the left, and passes us in front.
    float turning = f.time.z * 0.055;
    if (way.y < -1e-4) {
        float t = -from.y / way.y;
        float3 at = from + way * t;
        float r = length(at.xz), u = (r - inner) / (outer - inner), foot = max(1e-5, fwidth(u)), round = atan2(at.x, at.z);
        float2 du = float2(dfdx(u), dfdy(u)), da = float2(dfdx(round), dfdy(round));
        // One warm light that breathes with the bass. It leaves at the sun and runs along the near rim, gold first, then copper, then rose where the planet's shadow lies.
        float away_from_sun = saturate((round + 0.55) / 1.5), wave = 0.5 + 0.5 * cos(6.28318 * (f.beat.y * 0.5 - 0.08 - away_from_sun * 0.42)), close = smoothstep(3.0, 1.5, t);
        float3 ember = mix(mix(gold, pale, 0.45), mix(gold * float3(1, 0.52, 0.30), h.rose, smoothstep(0.45, 1.0, away_from_sun)), smoothstep(0.10, 0.55, away_from_sun)) * (0.20 + s.breath * (1.0 + 1.1 * wave));
        // It falls into the fine dust outside the ring.
        if (at.z > 0) c += ember * (0.17 * exp(-max(0.0, u - 0.95) * 9) + 0.055 * exp(-max(0.0, u - 0.95) * 2.6)) * smoothstep(0.80, 1.0, u) * close * (1 - 0.35 * s.sun);
        if (u > -0.02 && u < 1.05 && t < behind) {
            float2 grain = ice(u, foot, f.view.w > 0.5 ? 2 : 1, noise);
            float dense = grain.x, turned = angle + 0.10 + 0.010 * s.rock + 0.45 * s.sun;
            float along = at.z * sin(turned) - at.x * cos(turned), towards = -at.x * sin(turned) - at.z * cos(turned);
            float out = towards > 0 ? 1 : smoothstep(0.93, 1.05, along), edge = towards > 0 ? 0 : exp(-square((along - 0.95) / 0.045));
            // Clumps travel along it, so that one sees it turn.
            float clump = noise.sample(smooth_repeat, float2((round - turning) * 0.80, u * 0.55), level(0)).r, knot = noise.sample(smooth_repeat, float2((round - turning * (1.25 - 0.4 * u)) * 2.6, u * 2.4 + 0.4), level(0)).r;
            float uneven = 1 + 0.9 * (clump - 0.5) + 0.9 * (knot - 0.5) * close;
            if (u > 0.95) uneven = 0.35 + 2.4 * pow(knot, 3.0);
            // Light lies on fine grooves the way it lies on a cymbal, and it swings.
            float sheen = exp(-square((round + 0.32 - 0.07 * s.rock - 0.25 * (u - 0.5)) / 0.13)) * (0.75 + 0.75 * s.ride);
            if (moon.w > 0) {
                float2 dark = float2(sin(angle + 0.2), cos(angle + 0.2)), rel = at.xz - moon.xz * 0.80 - dark * moon.y * 0.9; float ahead = dot(rel, dark), beside = dot(rel, float2(dark.y, -dark.x));
                out *= 1 - 0.94 * moon_vis * smoothstep(1.25, 0.70, length(float2(ahead / 2.2, beside)) / (moon.w * 1.25));
            }
            float3 ink = mix(gold * float3(0.72, 0.62, 0.54), mix(gold, pale, 0.80), grain.y);
            float3 ring = ink * out * (0.42 + 0.50 * sheen) * uneven * mix(0.62, 1.0, close) * (1 + 0.45 * s.sun) + (gold * float3(1, 0.40, 0.16) * 0.20 + h.rose * 0.07) * edge * (1 - 0.7 * s.sun) + mix(h.teal, blue, 0.5) * 0.030 * (1 - out) + blue * 0.012;
            // Ice is a prism. Where the sun comes past the edge of the planet, the gold spreads into copper, rose, violet and petrol, and that place wanders with the cymbal.
            float across_ring = round + 0.47 - 0.10 * s.rock - 0.10 * s.ride - 0.25 * (u - 0.5) - 0.18 * s.sun, k = across_ring / 0.30 + 0.5, inside = smoothstep(-0.10, 0.18, k) * smoothstep(1.10, 0.80, k);
            float3 spectrum = mix(gold * float3(1.1, 0.62, 0.42), h.rose, smoothstep(0.02, 0.34, k)); spectrum = mix(spectrum, h.violet, smoothstep(0.50, 0.60, k) * 0.7); spectrum = mix(spectrum, h.teal, smoothstep(0.60, 0.80, k));
            ring = mix(ring, ring * 0.35 + spectrum * (0.65 + 0.55 * grain.y) * uneven, inside * out * (0.55 + 0.30 * s.ride + 0.15 * s.sun) * 0.85);
            // Everywhere else the grooves keep a breath of pearl.
            ring += pearl(0.30 + round * 0.9 + u * 0.45 + 0.35 * knot, h, pale * 0.8) * out * (0.05 + 0.03 * s.sun) * (0.4 + 1.2 * grain.y);
            // The rim of the near side glows like a valve in an old amplifier.
            ring += ember * smoothstep(0.62, 0.92, u) * close * mix(0.60, 1.0, out) * (0.7 + 0.6 * uneven) * (1 - 0.45 * s.sun);
            // Single grains, where the ring is closest.
            float near = smoothstep(0.016, 0.008, foot) * step(0.5, f.view.w) * exp(-square((round + 0.42 - 0.10 * s.rock) / 0.36));
            if (near > 0) {
                // A grid that lies in the ring and turns with it, each row a little faster than the one outside it. The grains are round on the screen.
                float row = floor(u * 40); float2 cell = float2((round - turning * (1.25 - 0.4 * (row + 0.5) / 40)) / 0.016 + hash11(row) * 97, u * 40), id = floor(cell); float3 h3 = hash23(id + 3.0);
                float2 off = (0.25 + 0.5 * h3.xy - (cell - id)) * float2(0.016, 0.025);
                float2 pixels = float2(off.x * du.y - off.y * da.y, off.y * da.x - off.x * du.x) / (abs(da.x * du.y - da.y * du.x) + 1e-9);
                float flash = pow(0.5 + 0.5 * sin(f.time.x * (0.9 + 2.4 * h3.x) + h3.y * 6.28), 16.0) * (0.25 + 1.5 * h3.x * h3.x);
                // Every grain is a tiny prism and flashes in another colour each time it turns.
                float3 pure = mix(spark, frost(h3.x * 3.7 + f.time.x * (0.10 + 0.12 * h3.y), h, spark) * 1.6, 0.35 + 0.60 * flash);
                ring += pure * exp(-dot(pixels, pixels) / (0.45 + 1.1 * flash)) * step(h3.z, 0.55) * near * (0.02 + 4.2 * flash * (0.45 + f.sound.z + 0.6 * s.ride)) * out * dense;
            }
            // At the drop one glint comes from behind the planet and runs along all of it.
            float since = 1 - f.mood.z, run = mix(-2.5, 0.30, smoothstep(0.0, 0.40, since)) + 0.10 * (u - 0.5), off = round - run;
            ring *= 1 + 1.3 * smoothstep(0.04, -0.12, off) * s.stays;
            float glint = step(0.0001, f.mood.z) * smoothstep(0.46, 0.34, since);
            ring += glint * (spark * 2.6 * exp(-square(off / 0.045)) * dense * dense + pale * 0.7 * exp(-square(off / 0.17)) * dense);
            // and draws a wave of all the colours behind it.
            ring += glint * pearl(0.05 - off * 1.05, h, pale) * 1.5 * smoothstep(0.02, -0.10, off) * smoothstep(-0.85, -0.15, off) * dense;
            float solid = 1 - exp(-dense * 3.2);
            c = mix(c, ring * (0.35 + 0.80 * dense), solid);
        }
    }
    // Every four bars a small moon comes out from behind the planet at the far end of the ring, and its shadow runs along below it.
    if (moon.w > 0) {
        float3 to = moon.xyz - from; float t = dot(to, way), miss = length(way * t - to), size = moon.w, one = px * t / lens;
        if (miss < size + one && t < behind) {
            float3 n = normalize(from + way * (t - sqrt(max(0.0, size * size - miss * miss))) - moon.xyz);
            float rough = noise.sample(smooth_repeat, n.xy * 0.42 + float2(n.z * 0.2 + beats16, 0.3), level(0)).r - 0.5, day = smoothstep(-0.06, 0.75, dot(n, normalize(float3(0.80, 0.10, 0.10))) + 0.35 * rough);
            float in_sun = smoothstep(0.90, 1.05, moon.z * sin(angle + 0.10 + 0.45 * s.sun) - moon.x * cos(angle + 0.10 + 0.45 * s.sun));
            float3 stone = mix(pale, spark, 0.5) * (0.75 + 0.7 * rough) * day * (0.45 + 0.55 * in_sun) * 1.25 + gold * 0.05 * saturate(-n.y);
            c = mix(c, stone, smoothstep(size + one, size - one, miss) * moon_vis);
        }
    }
    // Smoke, between the ring and the dancer: one thread that begins at the ring, bends, opens and tears. At the drop it makes room.
    float2 l = layer(p, 3.2, f);
    float4 left = smoke(float2(l.x + 0.20 + 0.13 * s.part, l.y + 0.20) * 1.35, f.time.z, f.time.w, 0.046, float2(-0.8, 0.6), px * 1.35, 1.0, 4.6, f.view.w > 0.5, noise);
    // Ice between us and the sun: a piece of colour on either side of it, rose inside and petrol outside, and a few soft rays. The drop opens it.
    float2 from_sun = q - side * 0.354; float sun_far = length(from_sun), since_drop = 1 - f.mood.z, halo = 0.16 * s.sun + live_drop * (1 - smoothstep(0.35, 1.0, since_drop));
    if (halo > 0.001) {
        float around = atan2(from_sun.y, from_sun.x) * 0.159155, uneven = noise.sample(smooth_repeat, float2(around * 2 + 0.2, f.time.z * 0.012), level(0)).r;
        float size = 0.335 * (live_drop > 0 ? mix(0.45, 1.0, 1 - pow(1 - saturate(since_drop / 0.22), 3.0)) : 1), k = (sun_far - size) / 0.030;
        // As in real ice: a sharp inner edge in rose and gold, then nearly white, then a long cool fade.
        float3 band = mix(h.rose * 1.1, pale * 0.95, smoothstep(-0.6, 0.4, k)); band = mix(band, gold * 0.9, smoothstep(0.5, 1.3, k)); band = mix(band, h.teal * 0.8, smoothstep(1.3, 2.8, k));
        band *= smoothstep(-0.9, 0.5, k) * exp(-max(0.0, k - 0.3) * 0.75);
        // Two short arcs, left and right of the sun where the ring runs, as real ice shows them. Never a circle.
        c += band * halo * exp(-square((from_sun.y - 0.03) / 0.105)) * (0.35 + 0.65 * uneven) * 0.42 * mix(0.55, 1.0, head_calm);
        float rays = f.view.w < 0.5 ? 0.5 : noise.sample(smooth_repeat, float2(around * 2 + 0.5, 0.4 + f.time.z * 0.010), level(0)).r;
        c += mix(pale, mix(gold, h.rose, 0.35), saturate(sun_far * 3.0)) * (0.35 + 1.1 * smoothstep(0.35, 0.85, rays)) * exp(-sun_far * 7.0) * halo * 0.15 * mix(0.42, 1.0, head_calm);
    }
    // Dust that sparkles between the ring and us.
    float dust = f.view.w < 0.5 ? 0 : sparks(layer(p, 4, f) + float2(f.time.z * 0.010, 0.3), 17, 0.26, px * 1.3, f.time.x * 2.2);
    c += dust * frost(noise.sample(smooth_repeat, p * 1.7 + f.time.z * 0.02, level(0)).r * 2.2, h, spark) * 0.8 * (0.5 + 1.0 * s.ride + 0.8 * s.sun);

    // Smoke takes on every light it passes: petrol in the shade, rose where it turns, gold near the ring,
    // and two lamps of the club that take turns, one low on the left and one high on the right.
    float2 low = p - float2(-0.27 + 0.03 * s.rock, -0.30), top = p - float2(0.22 - 0.03 * s.rock, 0.36);
    float four = fract(f.beat.y * 0.5 - 0.08) * 2, one_three = tap(four) + tap(four + 2), two_four = tap(four - 1) + tap(four + 1);
    float3 warm_lamp = mix(gold, h.rose, 0.40) * exp(-dot(low, low) * 17) * (0.40 + 1.5 * one_three * f.sound.w), cool_lamp = h.teal * exp(-dot(top, top) * 15) * (0.45 + 1.5 * two_four * f.sound.w);
    c += (warm_lamp + cool_lamp) * 0.018;
    float near_ring = q.y + 0.12, warmth = exp(-square(near_ring / (near_ring > 0 ? 0.19 : 0.09))) * (0.80 + 0.15 * s.sun);
    auto dyed = [&](float4 k) {
        float turned = saturate(k.z + 0.30 * (k.w - 0.5));
        float3 shade = mix(mix(blue * 0.55, h.teal * 0.90, 0.65), h.rose * 0.95, smoothstep(0.42, 0.88, turned) * 0.85);
        float3 col = mix(shade, mix(shade, h.mist, 0.55) * 1.55, k.y);
        return mix(col, mix(gold, pale, 0.45 * k.y), warmth) + (warm_lamp + cool_lamp) * (0.4 + 0.9 * k.y);
    };
    left.x *= 1 - 0.45 * s.part;
    c = c * (1 - 0.55 * saturate(left.x)) + left.x * dyed(left) * 1.15;
    return float4(c, 1);
}

/// The hues smoke of a hand goes through as it cools, x from 0 to about 1. Every other person starts in petrol instead of gold.
inline float3 cools(float x, int who, thread const AuraHues &h, constant Frame &f) {
    float3 first = who & 1 ? h.teal * 1.1 : mix(f.colours[2].rgb, f.colours[3].rgb, 0.6), second = who & 1 ? h.mist : h.rose;
    return x < 0.30 ? mix(first, second, smoothstep(0.02, 0.30, x)) : mix(second, h.teal * 0.9, smoothstep(0.36, 0.80, x));
}
/// Keeps faces clear of glare and haze so skin tones and features stay crisp for every person.
inline float face_clear(float2 p, constant Frame &f) {
    int all = clamp(int(f.people.x + 0.5), 1, 4);
    float keep = 1.0;
    for (int i = 0; i < all; i++) {
        float4 hd = i == 0 ? float4(f.head.xyz, f.dancer.w) : f.heads[i];
        if (hd.w < 0.05) continue;
        float2 v = (p - hd.xy) / max(0.01, hd.z * float2(1.08, 1.32));
        float r2 = dot(v, v);
        if (r2 >= 5.76) continue;
        keep = min(keep, mix(1.0, smoothstep(0.95, 2.40, sqrt(r2)), hd.w));
    }
    return keep;
}
/// A hand that moves leaves a thread of smoke where it was. It glows like an ember, cools, rises, widens, frays and is gone.
/// Scans the trail with cheap dot/min ops (reusing loaded points, zero dynamic indexing after the scan), then shades once per hand.
inline float4 smoke_of_hands(float2 p, constant Frame &f, texture2d<float> noise, thread bool &has_h, thread AuraHues &h) {
    float4 sum = 0, grain = 0; bool warped = false; float2 q = p; int all = hands(f);
    bool full = f.view.w > 0.5; bool party = all > 2;
    float life = !full ? 0.85 : party ? 1.05 : 1.65;
    for (int hand = 0; hand < all; hand++) {
        constant float4 *at = f.trail + hand * 16;
        // Fast coarse AABB reject before touching the rest of the trail.
        float4 s0 = at[0], s4 = at[4];
        float4 s8 = (full && !party) ? at[8] : s4;
        float quick = max(s0.w, max(s4.w, s8.w));
        if (quick < 0.3) continue;
        float2 lo = min(s0.xy + (s0.z < 0 ? 99.0 : 0.0), min(s4.xy + (s4.z < 0 ? 99.0 : 0.0), s8.xy + (s8.z < 0 ? 99.0 : 0.0)));
        float2 hi = max(s0.xy - (s0.z < 0 ? 99.0 : 0.0), max(s4.xy - (s4.z < 0 ? 99.0 : 0.0), s8.xy - (s8.z < 0 ? 99.0 : 0.0)));
        hi.y += (full && !party) ? 0.025 : 0.008;
        float2 past = max(lo - p, p - hi);
        if (max(past.x, past.y) > ((full && !party) ? 0.105 : 0.072)) continue;

        float best_d2 = 1e9, best_z = 0, best_spd = 0;
        float2 best_pa = 0, best_v = 0; int best_end = 0;
        auto test = [&](float4 a, float4 b, int end_mask) {
            float speed = max(a.w, b.w);
            if (a.z < 0 || b.z < 0 || speed < 0.3) return;
            float2 pa = a.xy + float2(0, 0.030 * a.z * a.z), pb = b.xy + float2(0, 0.030 * b.z * b.z);
            float2 v = pb - pa, o = p - pa;
            float t = saturate(dot(o, v) / (dot(v, v) + 1e-7));
            float2 miss = o - v * t; float d2 = dot(miss, miss);
            if (d2 < best_d2) { best_d2 = d2; best_z = mix(a.z, b.z, t); best_spd = mix(a.w, b.w, t); best_pa = pa; best_v = v; best_end = end_mask; }
        };
        if (full && !party) {
            // Solo dancer: full 0.8s trail with 2-chord capsule reject before loading intermediate points.
            auto chord_d2 = [&](float4 a, float4 b) {
                if (a.z < 0 || b.z < 0) return 9.0f;
                float2 pa = a.xy + float2(0, 0.030 * a.z * a.z), pb = b.xy + float2(0, 0.030 * b.z * b.z);
                float2 v = pb - pa, o = p - pa, m = o - v * saturate(dot(o, v) / (dot(v, v) + 1e-7));
                return dot(m, m);
            };
            float d04 = chord_d2(s0, s4), d48 = chord_d2(s4, s8);
            if (min(d04, d48) > 0.0085) continue;
            if (d04 <= 0.0085) { float4 s1 = at[1], s2 = at[2], s3 = at[3]; test(s0, s1, 1); test(s1, s2, 0); test(s2, s3, 0); test(s3, s4, 0); }
            if (d48 <= 0.0085) { float4 s6 = at[6]; test(s4, s6, 0); test(s6, s8, 2); }
        } else {
            // Party mode (2-4 dancers) or hot phone: 2 loads + 1 crisp 0.4s ribbon per hand.
            test(s0, s4, 3);
        }
        if (best_d2 > 0.02) continue;
        float zsum = best_z * 2.0, w = 0.0026 + 0.0056 * zsum + 0.0036 * min(2.5, best_spd) * min(1.0, 2.6 * zsum);
        float lim = w * 4.2 + 0.015;
        if (best_d2 > lim * lim) continue;

        // Only the thin ribbon of pixels actually on the smoke pays for sway, noise and colour.
        if (!warped) {
            warped = true;
            if (!has_h) { has_h = true; h = aura_hues(f); }
            q = full ? sway_pos(p, 21, 0.24, 0.14, f.time.z * 0.10, f.time.w * 17) : p;
            grain = noise.sample(smooth_repeat, float2(q.x, q.y - f.time.z * 0.10) * float2(1.5, 0.9) + f.time.w, level(0));
        }
        float long2 = dot(best_v, best_v) + 1e-7, inv = rsqrt(long2);
        float2 o = q - best_pa; float s = dot(o, best_v) * inv * inv, age = saturate(zsum / life);
        float side = (o.x * -best_v.y + o.y * best_v.x) * inv + 0.072 * age * (grain.r - 0.5);
        if (side > w * 4.0 || side < -w * 1.6) continue;
        float end_fade = 1.0;
        if ((best_end & 1) && s < 0) end_fade *= exp(-square(s * long2 * inv / (w * 1.1)));
        if ((best_end & 2) && s > 1) end_fade *= exp(-square((s - 1) * long2 * inv / (w * 1.5)));
        float line = exp(-square(side / (w * 0.58)));
        float sheet = smoothstep(-(0.3 + 1.3 * age) * w, 0.5 * w, side) * exp(-max(0.0, side) / (w * 1.6)) * smoothstep(4.0, 2.2, side / w);
        float frays = mix(1.0, smoothstep(0.28, 0.72, grain.r) * 1.35, saturate(0.45 + 1.5 * age));
        float amount = (0.50 * square(1 - saturate(age * 4)) * line + 0.80 * sheet * (0.30 + 1.5 * grain.g * grain.g * grain.g)) * end_fade * frays * (1 - age) * smoothstep(1.0, 0.7, age) * smoothstep(0.3, 1.6, best_spd);
        sum += float4(cools(age * 1.35 + 0.30 * (grain.r - 0.5), hand / 2, h, f) * amount * 1.35, amount * 0.32);
    }
    return sum;
}
/// When two people come close, a thread of smoke leaves the inner hand of each, and on the way up the two wind around each other.
inline float4 duet(float2 p, constant Frame &f, texture2d<float> noise, thread bool &has_h, thread AuraHues &h) {
    int all = hands(f) / 2, one = 0, two = 0; float least = 9;
    for (int i = 0; i < all; i++) for (int k = i + 1; k < all; k++) {
        float apart = f.heads[i].w * f.heads[k].w < 0.2 ? 9 : abs(f.heads[i].x - f.heads[k].x) + 0.3 * abs(f.heads[i].y - f.heads[k].y);
        if (apart < least) { least = apart; one = i; two = k; }
    }
    float close = smoothstep(0.44, 0.27, least); if (close <= 0) return 0;
    float middle = 0.5 * (f.heads[one].x + f.heads[two].x);
    float min_hy = min(f.heads[one].y, f.heads[two].y), max_hy = max(f.heads[one].y, f.heads[two].y);
    if (abs(p.x - middle) > 0.165 || p.y < min_hy - 0.34 || p.y > max_hy + 0.44) return 0;
    // Where the inner hands were lately. Smoke is lazy, it follows a slightly lagged hand position.
    float2 start[2];
    for (int k = 0; k < 2; k++) {
        int who = k == 0 ? one : two; constant float4 *a = f.trail + who * 32;
        float4 l2 = a[2], r2 = a[18];
        bool ok0 = l2.z >= 0, ok1 = r2.z >= 0;
        start[k] = !ok0 && !ok1 ? float2(middle, f.heads[who].y - 0.10) : !ok1 || (ok0 && abs(l2.x - middle) < abs(r2.x - middle)) ? l2.xy : r2.xy;
    }
    // Tight corridor reject before warp or texture fetches.
    float lo_y = min(start[0].y, start[1].y), hi_y = max(start[0].y, start[1].y) + 0.46;
    float lo_x = min(middle - 0.125, min(start[0].x, start[1].x) - 0.035);
    float hi_x = max(middle + 0.125, max(start[0].x, start[1].x) + 0.035);
    if (p.y < lo_y - 0.015 || p.y > hi_y + 0.015 || p.x < lo_x || p.x > hi_x) return 0;
    float t = f.time.z; bool full = f.view.w > 0.5;
    float2 q = p;
    if (full) q.x += 0.017 * sin(9 * (p.y - t * 0.10) + f.time.w * 13);
    float4 sum = 0, grain = 0; bool has_grain = false;
    float high = q.y, lean_base = 0.045 * sin(high * 6.5 - t * 0.55 + f.time.w * 19);
    float base_turns = 21 * high - 5 * high * high - t * 1.5;
    for (int k = 0; k < 2; k++) {
        float y = q.y - start[k].y, rise = y / 0.46; if (y <= 0 || rise >= 1) continue;
        // The turns get longer and wider as the smoke slows down.
        float joined = smoothstep(0.0, 0.17, y), turns = base_turns + 3.14159 * k;
        float st = sin(turns), ct = cos(turns);
        float wide = 0.012 + 0.052 * smoothstep(0.05, 0.42, y);
        float lean = lean_base * rise, at = mix(start[k].x, middle + lean + wide * st, joined);
        if (abs(q.x - at) > 0.042) continue;
        float slope = wide * 21 * ct * joined, away = (q.x - at) * rsqrt(1 + slope * slope);
        float w = 0.0034 + 0.011 * rise * rise;
        if (away > w * 4.5 || away < -w * 1.8) continue;
        if (!has_grain) {
            has_grain = true;
            if (!has_h) { has_h = true; h = aura_hues(f); }
            grain = noise.sample(smooth_repeat, float2(q.x * 2.2, (q.y - t * 0.10) * 0.8) + f.time.w, level(0));
        }
        float front = 0.5 + 0.5 * ct, line = exp(-square(away / (w * 0.6))), sheet = smoothstep(-0.4 * w, 0.4 * w, away) * exp(-max(0.0, away) / (w * 2.2));
        float tear = smoothstep(mix(-0.2, 0.42, rise), mix(0.15, 0.80, rise), grain.r);
        float amount = (0.42 * line * (1 - 0.7 * rise) + 0.60 * sheet * (0.25 + 1.4 * grain.g * grain.g)) * tear * smoothstep(0.0, 0.05, y) * smoothstep(1.0, 0.55, rise) * mix(0.55, 1.0, front) * close;
        // The one in front covers the one behind.
        sum = sum * (1 - 0.6 * saturate(amount * 2) * front) + float4(cools(rise * 0.95 + 0.25 * (grain.r - 0.5), k, h, f) * amount * 1.35, amount * 0.30);
    }
    return sum;
}

float4 aura(float d, float2 edge, float2 p, constant Frame &f, texture2d<float> noise) {
    if (d < -0.015) return 0;
    bool has_h = false; AuraHues h;
    float4 written = smoke_of_hands(p, f, noise, has_h, h);
    if (f.people.x > 1.5) written += duet(p, f, noise, has_h, h);
    bool full = f.view.w > 0.5;
    float2 from = (p - f.dancer.xy) / max(0.2, f.dancer.z);
    float over = smoothstep(-0.35, 0.45, from.y);
    float reach = (0.024 + 0.022 * f.mood.y + 0.012 * f.sound.w) * (0.6 + 1.3 * over);
    float cap = min(full ? 0.190 : 0.095, reach * (full ? 3.1 : 1.9));
    if (d > cap) {
        if (written.a <= 0) return 0;
        return written * mix(0.10, 1.0, face_clear(p, f)) * f.dancer.w;
    }
    float clear = face_clear(p, f);
    written *= mix(0.10, 1.0, clear);
    if (!has_h) { has_h = true; h = aura_hues(f); }
    float3 gold = f.colours[2].rgb, pale = f.colours[3].rgb, spark = f.colours[4].rgb;
    float far = max(0.0, d), t = f.time.z, beat = (tap(fract(f.beat.y - 0.16)) + tap(fract(f.beat.y - 0.16) + 1)) * f.sound.w;
    // Breath in cold air: it leaves the body all around, rises, and hangs longest over the shoulders.
    float loose = smoothstep(0.0, 0.10, far);
    float2 mq = full ? sway_pos(p, 22, 0.62 * loose, 0.50 * loose, t * 0.10, f.time.w * 11) : p;
    float2 q = float2(mq.x, mq.y - t * 0.10);
    float veil, broad, thin;
    if (full) {
        float4 n1 = noise.sample(smooth_repeat, q * float2(1.25, 0.60) + f.time.w, level(0));
        float4 n2 = noise.sample(smooth_repeat, q * float2(1.15, 0.16) + f.time.w + 0.4, level(0));
        veil = n1.r; broad = n2.g; thin = n1.g;
    } else {
        float4 n = noise.sample(smooth_repeat, q * float2(1.20, 0.36) + f.time.w, level(0));
        veil = n.r; broad = n.g; thin = n.g;
    }
    float k = far / (reach * (0.35 + 1.6 * veil)), body = exp(-k * k * 1.5);
    float puff = 0;
    if (full) {
        float sigh = fract(f.beat.y * 0.5 - 0.08);
        puff = exp(-square((k - 1.5 * sigh) / 0.30)) * square(1 - sigh) * smoothstep(0.0, 0.16, sigh) * f.sound.w;
    }
    float b2 = broad * broad, b4 = b2 * b2, b9 = b4 * b4 * broad;
    float t2 = thin * thin, t4 = t2 * t2, t7 = t4 * t2 * thin;
    float wisps = 0.95 * b9 + 0.75 * t7 * smoothstep(0.2, 0.7, veil);
    float breath = body * (0.02 + 0.06 * smoothstep(0.40, 0.85, veil) + 1.35 * wisps + 0.12 * puff) * smoothstep(cap, cap * 0.62, d) * mix(0.10, 1.0, clear);
    // It's warm where it leaves the body towards the sun and the ring, and cold everywhere else. The side away from the sun has no edge at all.
    float broadly = smoothstep(-0.30, 0.24, dot(from * float2(1.6, 1), float2(-0.95, -0.12)));
    float side = full ? facing(d, edge, p, float2(-0.62, 0.02), f) : broadly;
    // Further out the way back to the body jumps from one limb to the next, so there the whole body decides.
    side = mix(side * side * (0.35 + 0.65 * broadly), 0.45 * broadly * broadly, smoothstep(0.001, 0.008, far));
    float size = mix(0.0026, 0.0080, side) * (0.50 + 1.0 * veil), close = exp(-far / size) * smoothstep(-0.008, 0.002, d) * smoothstep(0.040, 0.010, far) * mix(0.08, 1.0, clear);
    // Living light: gold at the skin, then rose and petrol the further it has drifted, and petrol that shimmers on the side away from the sun.
    float3 warm = mix(gold, pale, 0.55);
    float flow = 0.55 * far / (reach + 0.02) + 1.5 * (broad - 0.55) + 0.9 * (veil - 0.45) + 0.50 * (1 - broadly) + 0.12 * sin(f.beat.y * 0.7854);
    float3 light = mix(warm * 1.15, h.rose * 1.20, smoothstep(0.10, 0.46, flow)); light = mix(light, h.teal * 1.05, smoothstep(0.42, 0.78, flow)); light = mix(light, h.mist * 1.05, smoothstep(0.85, 1.25, flow));
    light = mix(light, h.teal * 1.05, (1 - broadly) * smoothstep(0.45, 0.85, thin) * 0.65); light = mix(light, h.mist, 0.15 + 0.35 * t2);
    float3 c = light * breath * (1.15 + 0.35 * beat);
    c += mix(warm, spark, 0.35 * exp(-far * 260)) * close * side * (0.95 + 0.45 * beat) * (0.45 + 0.8 * veil) * (0.75 + 0.25 * f.mood.x);
    // On the far side a second light, thin and uneven.
    if (full) {
        float cold = (1 - broadly) * exp(-far / 0.0042) * smoothstep(-0.006, 0.002, d) * smoothstep(0.35, 0.80, veil) * mix(0.25, 1.0, clear);
        c += mix(h.teal, h.mist, saturate(2 * broad - 0.6)) * cold * (0.35 + 0.35 * beat);
    }
    return float4(c + written.rgb, saturate(breath * 0.45 + close * side * 0.25 + written.a)) * f.dancer.w;
}

float4 front(float2 p, constant Frame &f, texture2d<float> noise) {
    // Ice from the ring that drifts past the lens the way the ring turns, out of focus. Each grain catches the sun for a moment as it tumbles.
    if (p.y > 0.12 || p.y < -0.46) return 0;
    Hues h2 = hues(f); float2x2 lean = turn(-0.22); float2 q = lean * p, eye = lean * f.eye.xy; float3 c = 0; int many = f.view.w > 0.5 ? 13 : 6;
    for (int i = 0; i < many; i++) {
        float3 h = fract(float3(0.7549, 0.5698, 0.3247) * (i + 1.7) + float3(0.13, 0.41, 0.77)); float far = square(1 - h.z), near = 1.25 - 0.9 * far, r = 0.0022 + 0.0058 * far;
        // Most places are nowhere near a grain, and this finds out early.
        float dy = q.y + 0.053 + 0.22 * h.y + eye.y / near - 0.012 * sin(f.time.x * 0.5 + i * 2.4); if (abs(dy) > r * 1.3) continue;
        float across = fract(h.x + f.time.z * (0.035 + 0.030 * (1 - h.z))), dx = q.x - (across - 0.5) * (f.view.x + 0.30) + eye.x / near; if (abs(dx) > r * 1.3) continue;
        float3 g = hash23(float2(i, 21.9)); float tumble = sin(f.time.x * (0.5 + 0.9 * g.y) + g.z * 6.28); float2 rel = turn(g.x * 3) * float2(dx, dy); rel.y *= 1.25 + 0.75 * tumble;
        float flash = pow(max(0.0, tumble), 5.0), disc = smoothstep(r * 1.25, r * (0.2 + 0.6 * g.x), length(rel));
        c += mix(mix(f.colours[1].rgb, f.colours[3].rgb, g.x), frost(g.x * 2.3 + 0.35 * tumble, h2, f.colours[4].rgb) * 1.3, saturate(0.25 + flash)) * disc * (0.03 + 0.50 * flash * (0.7 + 0.5 * f.sound.z)) * (1 + 0.6 * f.mood.z) * smoothstep(0.0, 0.08, across) * smoothstep(1.0, 0.92, across);
    }
    return float4(c, 0);
}

} }
SPACE_WORLD(midnight)