// name: Stardust
// for: anything whose kind of music nobody knows yet
// colours: #060A18 #B84562 #5E9BFF #FFD28A #FFF4DC
// ground: none
// echoes: 0
#include "Space.h"

namespace space { namespace stardust {

constant float TAU = 6.2831853;

// MARK: - Colour. Every colour of the cover has a place of its own: body is the dust, accent the arms, glow the heart.
// Around them live their neighbours on the wheel, and one opposite, so that a cover with a single colour is a rich sky too.

struct Look { float3 deep, dust, arms, heart, spark; float strong, hue; };
inline float weight(float3 c) { return mix(dot(c, float3(0.30, 0.50, 0.20)), max(c.r, max(c.g, c.b)), 0.55); }
inline float3 lit(float3 c, float light) { c += 0.0015; return c * (light / weight(c)); }
/// Pale colours turn to mud when they get dark. This gives them back some of their colour, and leaves greys alone.
inline float3 richer(float3 c) {
    float most = max(c.r, max(c.g, c.b)), pure = (most - min(c.r, min(c.g, c.b))) / max(most, 1e-4);
    return max(0.0, mix(float3(dot(c, float3(0.30, 0.50, 0.20))), c, 1 + 1.1 * (1 - pure) * smoothstep(0.05, 0.30, pure)));
}
inline Look lookBase(constant Frame &f) {
    Look l;
    l.deep = 0;
    l.dust = lit(richer(f.colours[1].rgb), clamp(1.5 * weight(f.colours[1].rgb), 0.10, 0.42));     // a black cover keeps its black
    float3 a2 = f.colours[2].rgb; float pale = min(a2.r, min(a2.g, a2.b)) / max(1e-3, max(a2.r, max(a2.g, a2.b)));
    l.arms = lit(pale > 0.3 ? mix(richer(a2), a2, 0.6) : richer(a2), 0.62 + 0.38 * smoothstep(0.25, 0.60, pale));
    l.heart = lit(f.colours[3].rgb, 0.86);
    l.spark = mix(lit(f.colours[4].rgb, 1.0), float3(1), 0.25);
    float2 a = to_lab(f.colours[2].rgb).yz, b = to_lab(f.colours[1].rgb).yz; float m = length(a); if (m < 0.04) { a = b; m = length(b); }
    float colour = smoothstep(0.02, 0.07, m);
    l.hue = mix(-1.7, atan2(a.y, a.x), step(0.012, m)); l.strong = mix(0.030, clamp(m * 1.15, 0.075, 0.17), colour);      // black and white gets the breath of a pearl
    return l;
}
inline Look look(constant Frame &f) {
    Look l = lookBase(f);
    l.deep = lit(f.colours[0].rgb, clamp(weight(f.colours[0].rgb), 0.0015, 0.007));
    float3 d = to_lab(l.deep); float turn = -1.75 - atan2(d.z, d.y); turn -= TAU * round(turn / TAU); float has = length(d.yz);
    if (has > 0.01) { float h = atan2(d.z, d.y) + clamp(turn, -2.4, 2.4) * 0.8; l.deep = max(0.0, from_lab(float3(d.x, max(has, 0.045) * float2(cos(h), sin(h))))); }      // a warm cover shines against a cool night, or its orange would only be brown
    return l;
}
/// A relative of the cover's colour: `turn` around the wheel in radians, 0 itself, 3.14 its opposite.
inline float3 kin(Look l, float turn, float light) {
    float h = l.hue + turn, d = h - 1.95; d -= TAU * round(d / TAU); h -= 0.55 * exp(-d * d * 4) * smoothstep(0.06, 0.11, l.strong);      // dim yellow looks like mud, so it leans to orange
    return max(0.0, from_lab(float3(light, l.strong * cos(h), l.strong * sin(h)))); }
/// Single Oklab hue step as the wave carries the new key along.
inline float3 kin(Look l, float turn, float light, float2 key) { return kin(l, turn + key.x * key.y, light); }
/// Real stars go from blue through white to amber. Here they lean towards the cover.
inline float3 starlight(Look l, float x) { return mix(x < 0.5 ? mix(float3(0.42, 0.62, 1.25), float3(1), x * 2) : mix(float3(1), float3(1.25, 0.62, 0.26), x * 2 - 1), x < 0.6 ? l.arms * 1.4 : l.heart, 0.30); }

/// Precomputed cover-honest palette for this pixel, avoiding repeated Oklab conversions.
struct Pal { float3 plus, minus, opp, rose, aqua, gold; };
inline Pal palette(Look l, float2 key, bool fast) {
    Pal p;
    p.gold  = richer(l.heart);
    p.plus  = kin(l,  0.58, 0.70, key);
    p.minus = kin(l, -0.60, 0.72, key);
    p.rose  = kin(l,  1.50, 0.74, key);
    if (fast) {
        p.opp  = p.gold;
        p.aqua = p.minus;
    } else {
        p.opp  = kin(l,  3.14, 0.78, key);
        p.aqua = kin(l, -0.95, 0.82, key);
    }
    return p;
}
/// Smooth three-hue shimmer walk: liquid gold (held clearly at the wave front) -> radiant rose -> electric aqua-pearl.
inline float3 triHue(Pal pal, float3 spark, float u) {
    float3 h1 = mix(pal.gold, spark, 0.26);
    return u < 0.52 ? mix(h1, pal.rose, smoothstep(0.08, 0.52, u))
                    : mix(pal.rose, pal.aqua, smoothstep(0.52, 1.0, u));
}

// MARK: - Which galaxy. The seed of the song decides.

struct Kind { float arms, wind, bar, ring, guest, side, start; float2 at; };
inline Kind kind(constant Frame &f) {
    float s = saturate(f.time.w) * 4.9999, n = floor(s), h = fract(s);
    Kind k;
    k.arms = n == 4 ? 3 : 2; k.wind = n == 4 ? 2.1 : 1.5 + 0.5 * h;
    k.bar = n == 0; k.ring = n == 2; k.guest = n == 3;
    k.side = fract(s * 7.31) < 0.5 || n == 1 ? 1 : -1;               // some songs see it from the other side
    k.start = 0.45 + 0.5 * h; k.at = float2(h * 5.17, h * 3.71);
    return k;
}

// MARK: - The camera. The galaxy is a plane, seen from one unit above it. Its heart stands high on one side, and an arm sweeps down to us.

constant float FOCAL = 1.15, ROLL = -0.62, SP = 0.70328, CP = 0.71091;      // sine and cosine of the pitch, 0.78
constant float2 SEAT = float2(0.074, 0.371); constant float SEAT_X = 0.1358, SEAT_Z = 1.9788;

/// It leans to one side and the other with the beat, around its heart.
inline float lean(constant Frame &f) { float b = cos(f.beat.y * TAU / 4); return (b * (1.5 - 0.5 * b * b)) * (0.006 + 0.016 * f.mood.y) * (1 - f.mood.w); }

struct Ray { float2 s, eye; float k, grow; };   // s: the view, rolled.   k: how far the plane is, 1 near … 2 far
inline Ray ray(float2 p, float side, constant Frame &f) {
    Ray r; r.eye = f.eye.xy * float2(0.45 * side, 0.30);
    r.s = turn(lean(f)) * (turn(ROLL + f.eye.z) * p - SEAT) + SEAT;
    r.k = 1 / max(0.02, FOCAL * SP - r.s.y * CP); r.grow = 1 + 0.55 * exp(-f.time.y * 1.1);
    return r;
}
/// Where the ray meets a plane this high above the disc. The heart is (0, 0), negative y is this side of it.
inline float2 meets(Ray r, float height) { float k = r.k * (1 + r.eye.y - height); return float2(r.s.x * k + r.eye.x - SEAT_X, (r.s.y * SP + FOCAL * CP) * k - SEAT_Z) * r.grow; }
/// Where the heart stands in the view.
inline float2 seat(float2 eye) { return SEAT - float2(0.545 * eye.x, 0.511 * eye.y); }
inline float2 heart(constant Frame &f, float side) { return seat(f.eye.xy * float2(0.45 * side, 0.30)) * turn(ROLL + f.eye.z) * float2(side, 1); }
/// How far it has turned: x the arms, y the middle, which is faster. It swings into place when the world appears.
inline float2 turned(Kind k, constant Frame &f) { return k.start + f.time.z * TAU / 1024 * float2(9, 27) - float2(0.7, 1.4) * exp(-f.time.y * 0.9); }

/// A place on the disc, unwound along the arms.   x how far through an arm, 0 its sharp inner edge … 1 the next one
struct Arm { float r, lr, wound, x; };
inline Arm arm(float2 P, float angle, float2x2 spin, Kind k) {
    Arm a; a.r = length(P); a.lr = log(a.r + 0.02); a.wound = atan2(P.y, P.x) - angle + k.wind * a.lr;
    float2 R = spin * P + k.at;                                       // slow bends, so that no arm is a perfect curve
    float bends = 0.45 * sin(dot(R, float2(3.1, 1.7))) + 0.40 * sin(dot(R, float2(-2.3, 4.1)) + 1.3) + 0.22 * sin(dot(R, float2(7.3, 5.2)) + 4.1);
    a.x = fract((k.arms * a.wound + bends) / TAU);
    return a;
}
/// How much light reaches this place. Strong in the heart and along the sweeping arm behind the dancer (out to r~1.9 for the 7.4s gold wave),
/// opening into quiet cosmic dark on the far right and lower outer void.
inline float shine(float2 P, float r) {
    float invR = 1.0 / max(r, 0.2);
    float toward = smoothstep(0.02, 0.90, -P.y * invR);
    float rightFade = smoothstep(0.88, 0.06, P.x * invR);             // opens the far right into a quiet dark cosmic bay
    float armReach = toward * mix(0.24, 1.0, rightFade) * smoothstep(0.18, 0.62, r) * smoothstep(1.95, 0.95, r);
    return exp(-r * 3.1) + 0.28 * armReach;
}

// MARK: - The drop

/// The wave: x how far it has come from the core, y how strong it is.
inline float2 wave(constant Frame &f) { float k = 1 - f.mood.z; return float2(0.02 + 2.5 * (1 - pow(max(0.0, 1 - k), 2.2)), smoothstep(0.0, 0.22, f.mood.z)); }
/// The heart flares once as the wave leaves it.
inline float flare(constant Frame &f) { float k = 1 - f.mood.z; return f.mood.z > 0 ? exp(-k * 11) * smoothstep(0.0, 0.06, k * 8 / max(0.5, f.beat.w)) : 0; }
/// Light at a place this far from the core while the wave passes: up at once, down slowly.
inline float passes(float r, float2 w, float soft) { float d = w.x - r; return w.y * smoothstep(-soft, soft * 0.4, d) * exp(-max(0.0, d) * 4.5); }

// MARK: - Stars

/// One star: a sharp point, and a halo around the few bright ones. off is the way to it on the screen, px the size of a pixel.
inline float point(float2 off, float size, float rank, float px) {
    float d = dot(off, off) / (px * px * size * size);
    float p = exp(-d / 1.9);
    if (rank > 0.7) p += 0.10 * exp(-sqrt(d) * 0.45) * smoothstep(0.7, 1.0, rank);
    return p;
}
inline float bright(float rank) {
    float r2 = rank * rank, r4 = r2 * r2, r8 = r4 * r4;
    return 0.07 + 0.20 * rank + 3.2 * r8 * r8;                        // a hundred faint ones for a bright one
}
inline float twinkle(float3 h, constant Frame &f) {
    float b = sin(f.time.x * TAU * (0.25 + floor(h.x * 6) * 0.125) + h.y * TAU);
    float g = 0;
    if (b > 0.5 && fract(h.z * 311.7) < 0.10) { float b2 = b * b, b4 = b2 * b2, b8 = b4 * b4; g = 3.5 * b8 * b8 * b8; }
    return 0.75 + 0.25 * b + g;                                       // some of them glitter
}
/// Stars that float in the disc. Round on the screen, placed in the galaxy, and shimmering through three hues as the golden drop wave passes.
inline float3 swarm(Ray ray, float height, float cells, float share, float rest, float2x2 spin, float px, float lights, float behind, float waveOn, Pal pal, Look l, constant Frame &f) {
    float2 at = meets(ray, height), q = (spin * at) * cells, i = floor(q); float3 h = hash23(i + cells);
    if (h.z > share) return 0;
    float2 in = q - i, rim = min(in, 1 - in), off = ((in - 0.5) - (h.xy - 0.5) * 0.64) / (cells * ray.grow) * spin;
    float k = ray.k * (1 - height), sy = off.y / (FOCAL * k * k), sx = off.x / k - ray.s.x * CP * k * sy, rank = fract(h.z * 917.3);
    float shape = point(float2(sx, sy), clamp(1.5 / k, 1.2, 1.6), rank, px) * smoothstep(0.0, 0.12, min(rim.x, rim.y)) * bright(rank);
    if (shape < 1e-4) return 0;
    // As the golden drop wave sweeps past, each star shimmers through three vivid hues:
    // leading liquid gold -> mid-wake radiant rose -> trailing electric cyan-aqua.
    float3 baseCol = starlight(l, h.y);
    float3 waveCol = pal.gold;
    float glint = 1.0;
    if (waveOn > 0.001) {
        float walk = saturate((behind + (h.x - 0.5) * 0.13) * 2.65);
        waveCol = triHue(pal, l.spark, walk);
        float sh = 0.5 + 0.5 * sin(f.time.x * (5.5 + 9.5 * h.z) + h.y * TAU + behind * 18.0);
        glint = 0.72 + 0.92 * sh * sh;
    } else if (rest > 0.35) {
        // Gentle pearlescent shimmer on bright arm stars even between drops.
        float sh = 0.5 + 0.5 * sin(f.time.x * (1.8 + 3.2 * h.z) + h.x * TAU);
        baseCol = mix(baseCol, h.x < 0.5 ? pal.rose : pal.aqua, 0.24 * sh * sh * smoothstep(0.45, 0.95, rank));
    }
    float litAmt = rest * twinkle(h, f) * (0.45 + 0.90 * f.mood.x) * (1 - 0.6 * f.mood.w) + 9.8 * lights * glint;
    return shape * litAmt * mix(baseCol, waveCol, saturate(lights * 1.6 + waveOn * 0.72));
}

/// Clouds where stars are born, a neighbour of the cover's colour outside and its opposite inside. Each glows on its own beat of the bar.
inline float3 nests(float2 R, float ragged, Pal pal, Look l, constant Frame &f) {
    float2 q = R * 3.7, i = floor(q), in = q - i; float3 h = hash23(i + 3.1); if (h.z > 0.52) return 0;
    float own = fract(h.z * 37.7), size = 0.040 + 0.045 * own;
    float2 v = (in - 0.5 - (h.xy - 0.5) * 0.30) / 3.7, rim = min(in, 1 - in); float d = length(v) * (1.45 - 0.9 * ragged), g = exp(-d * d / (size * size));
    float since = fract((f.beat.y - floor(own * 4)) / 4) * 4, beat = 0.55 + (0.5 + 0.7 * f.mood.x) * exp(-since * 1.5) * smoothstep(0.0, 0.05, since);
    float3 cloud = (fract(h.z * 91.3) < 0.5 ? pal.plus : pal.minus) * g * (0.10 + 1.5 * ragged * ragged);
    float3 young = mix(pal.opp, l.spark, 0.45) * exp(-d * d / (size * size * 0.05)) * (0.2 + 1.5 * ragged * ragged);
    return (cloud + young * 1.05) * beat * smoothstep(0.0, 0.10, min(rim.x, rim.y));
}

/// A small galaxy of its own, `size` 1 is a tenth of the view.
inline float3 visitor(float2 at, float size, Pal pal, Look l, texture2d<float> noise, constant Frame &f) {
    float2 g = turn(0.55) * at / size; g.y *= 1.9; float r = length(g) + 1e-4; if (r > 0.26) return 0;
    float a = 0.5 + 0.5 * cos(2 * (atan2(g.y, g.x) + 2.6 * log(r)) + f.time.z * TAU * 40 / 1024), n = noise.sample(smooth_repeat, g * 5 + 0.2, level(0)).r;
    return (pal.opp * exp(-r * 26) * a * a * (0.4 + 1.6 * n) * 1.2 + l.dust * exp(-r * 20) * 0.35 + l.heart * exp(-r * r * 9000) * 1.5) * smoothstep(0.26, 0.16, r);
}

// MARK: - Translucent hydrogen clouds & delicate foreground dust.
// Same lanes along the inner edges of the arms, rendered as airy translucent rose hydrogen light
// with a soft bright rim on the young-star side and delicate dark dust filaments in front.

constant float TALL = 0.14;
inline float lane(Arm a, float2 P) {
    return (smoothstep(0.56, 0.92, a.x) + 1 - smoothstep(0.0, 0.10, a.x))
         * smoothstep(0.18, 0.44, a.r) * smoothstep(1.26, 0.78, a.r)
         * mix(1.0, 0.45, smoothstep(-0.2, 0.7, P.y / max(a.r, 0.01)));
}
inline float cloudH(float2 Q, float on, float2x2 spin, Kind k, texture2d<float> noise) {
    float2 n = noise.sample(smooth_repeat, spin * Q * 0.62 + k.at, level(0)).rg;
    return TALL * smoothstep(0.0, 0.76, n.x * 0.82 + n.y * 0.28 - 0.30 - 0.36 * (1 - saturate(on))) * smoothstep(0.0, 0.75, on);
}
/// xyz translucent rose hydrogen glow + soft young-star rim, w gentle transmission through delicate foreground dark dust
inline float4 nebula(Ray ray, float2 P, float rHere, float here, float angle, float2x2 spin, Kind k, Look l, Pal pal, float2 w, float3 hot, float youngHere, float fine, float crisp, bool fast, texture2d<float> noise) {
    // Fast radial reject before ray-height arm() trig — skips ~50% of the screen!
    if (rHere < 0.12 || rHere > 1.42) return float4(0, 0, 0, 1);

    // Hot-phone path (q0.4): single-sample volumetric nebula right on the disc plane (1 texture fetch, zero extra arm() trig).
    if (fast) {
        if (here < 0.03) return float4(0, 0, 0, 1);
        float h = cloudH(P, here, spin, k, noise);
        float gas = smoothstep(0.015, 0.120, h);
        if (gas < 0.015) return float4(0, 0, 0, 1);
        float shines = (1.30 / (1 + rHere * rHere * 5.0) + 0.18) * mix(1.0, 0.64, smoothstep(-0.2, 0.7, P.y / max(rHere, 0.01)));
        float hasBody = smoothstep(0.02, 0.12, weight(l.dust));
        float3 rose = mix(mix(l.dust, lit(l.dust, 0.62), hasBody), pal.rose, 0.56);
        float3 rimCol = mix(rose, mix(l.spark, pal.rose, 0.22), 0.55);
        float starLit = 0.45 + 0.55 * saturate(youngHere * 1.1 + exp(-rHere * 2.4));
        float rimMask = smoothstep(0.04, 0.36, gas) * smoothstep(0.92, 0.22, gas) * starLit;
        float passed = passes(rHere, w, 0.09);
        float dustAmt = gas * smoothstep(0.32, 0.84, fine) * 0.55;
        float3 glowCol = rose * (1 - 0.70 * saturate(passed)) * 0.40 * shines * gas * 0.50
                       + rimCol * rimMask * shines * 0.36
                       + hot * passed * 0.38 * gas;
        return float4(glowCol * (1.0 - 0.35 * dustAmt), 1.0 - 0.32 * dustAmt);
    }

    float2 way = meets(ray, TALL) - P;
    float above = lane(arm(P + way, angle, spin, k), P + way);
    if (here + above < 0.035) return float4(0, 0, 0, 1);

    float gas = 0, dustFront = 0, mean = 0;
    for (int i = 0; i < 3; i++) {
        float u = 1 - (i + 0.5) * (1.0 / 3.0);
        float h = cloudH(P + way * u, mix(here, above, u), spin, k, noise);
        float density = smoothstep(-0.018, 0.10, h - TALL * u);
        float wStep = density * (1.0 / 3.0);
        gas += wStep;
        mean += wStep * u;
        // Delicate dark dust filaments sit on the nearer side in front of the glowing rose hydrogen gas.
        dustFront += wStep * smoothstep(0.32, 0.86, u) * smoothstep(0.22, 0.82, density);
    }
    if (gas < 0.016) return float4(0, 0, 0, 1);

    float t = mean / gas;
    float2 Q = P + way * t;
    float r = length(Q), on = mix(here, above, t);
    float high = cloudH(Q, on, spin, k, noise);
    float2 inDir = -Q / max(r, 1e-3);
    float hIn = cloudH(Q + inDir * 0.044, on, spin, k, noise);
    float rimSide = smoothstep(-0.030, 0.042, high - hIn);
    float grain = crisp, wisp = smoothstep(0.34, 0.82, fine * 0.52 + crisp * 0.48);

    float shines = (1.30 / (1 + r * r * 5.0) + 0.18) * mix(1.0, 0.64, smoothstep(-0.2, 0.7, Q.y / max(r, 0.01)));
    float softGas = smoothstep(0.016, 0.58, gas);
    // Soft bright ionized rim on the young-star side of the cloud.
    float starLit = 0.52 + 0.48 * saturate(youngHere * 1.15 + exp(-r * 2.4));
    float rimMask = smoothstep(0.016, 0.22, gas) * smoothstep(0.84, 0.10, gas) * (0.30 + 0.70 * rimSide) * starLit;
    // Delicate dark dust wisps in front: gently attenuate background & inner gas without any opaque black shadows.
    float dustAmt = saturate(dustFront * (0.20 + 0.88 * wisp) * 0.90);
    float through = 1.0 - 0.38 * dustAmt;

    // Luminous transparent rose hydrogen light (cover-honest via lifted `l.dust` blended with rose-jewel `pal.rose`, zero muddy beige).
    float hasBody = smoothstep(0.02, 0.12, weight(l.dust));
    float3 liftedDust = mix(l.dust, lit(l.dust, 0.62), hasBody);
    float3 rose = mix(liftedDust, pal.rose, 0.56);
    float3 rimCol = mix(rose, mix(l.spark, pal.rose, 0.22), 0.64);
    float passed = passes(r, w, 0.09);

    // One-third the contrast of solid cliffs: airy transparent rose emission, soft bright young-star rim, delicate foreground dark dust.
    float body = (0.32 + 0.20 * rimSide) * (0.74 + 0.26 * grain) * shines;
    float3 glowCol = rose * (1 - 0.70 * saturate(passed)) * body * softGas * 0.52
                   + rimCol * rimMask * shines * (0.72 + 0.34 * grain)
                   + hot * passed * (0.26 + 0.34 * rimSide) * softGas * (0.55 + 0.45 * grain);
    glowCol *= (1.0 - 0.38 * dustAmt);
    return float4(glowCol, through);
}

// MARK: - The floor. A pool of stars under the feet, in the perspective of the dancer.

/// Stars that lie under a foot are pushed aside. `under` finds the star you see here, `aside` puts it in its new place.
inline float2 under(float2 at, float3 foot) { float2 v = at - foot.xy; float d = dot(v, v); return foot.xy + v * sqrt(max(0.0, d - foot.z) / max(d, 1e-6)); }
inline float2 aside(float2 star, float3 foot) { float2 v = star - foot.xy; float d = dot(v, v); return foot.xy + v * sqrt((d + foot.z) / max(d, 1e-6)); }
inline float3 ground(float2 p, Look l, Pal pal, float stir, bool fast, texture2d<float> noise, constant Frame &f) {
    int all = clamp(int(f.people.x + 0.5), 1, 4); float low = 9; for (int i = 0; i < all; i++) low = min(low, min(f.steps[i].y, f.steps[i].w));
    low -= 0.010; float deep = low + 0.17 - p.y; if (f.dancer.w <= 0 || deep < 0.05) return 0;                               // the horizon of the floor is a little above the feet
    float z = 0.17 / deep; float2 at = float2(p.x * z, z);
    // The one of a bar is gold and goes twice as far, from both feet. The others are small, left and right in turn, each in its own hue.
    int beat = int(f.beat.y) % 4; bool one = beat == 0; float phase = f.beat.x, since = phase / max(0.5, f.beat.w);
    float q1 = 1 - phase, quick = 1 - q1 * q1 * sqrt(max(0.0, q1)), run = 0.05 + (one ? 0.46 : 0.23) * quick;
    float strong = q1 * (0.40 + 0.75 * f.mood.y) * (one ? 1.25 : 0.9), press = smoothstep(0.0, 0.08, since) * exp(-since * 4) * q1; float2 turns = one ? 1 : beat == 2 ? float2(1, 0) : float2(0, 1);
    float ringW = one ? 0.034 : 0.022, invRing = 1.0 / ringW, rLo = max(0.0, run - ringW * 3.0), rHi = run + ringW * 3.0, rLo2 = rLo * rLo, rHi2 = rHi * rHi;
    float away = 9, light = 0, rings = 0; float3 fa = 0, fb = 0;
    for (int i = 0; i < all; i++) {
        float4 s = f.steps[i]; float underY = min(s.y, s.w) - 0.010, own = 0.17 / max(0.06, low + 0.17 - underY);            // somebody further back stands higher in the view
        float2 a = float2(s.x * own, own), b = float2(s.z * own, own), v = (at - (a + b) * 0.5) * float2(1, 0.75);
        float d2 = dot(v, v); if (d2 > 0.64) continue;
        float d = sqrt(d2);
        float2 stands = smoothstep(0.050, 0.010, s.yw - underY), push = (0.045 + 0.075 * press * (0.3 + f.mood.y)) * stands;
        if (d < away) { away = d; fa = float3(a, push.x * push.x); fb = float3(b, push.y * push.y); }
        float2 va = (at - a) * float2(1, 0.75), vb = (at - b) * float2(1, 0.75);
        float da2 = dot(va, va), db2 = dot(vb, vb);
        if (turns.x > 0 && da2 >= rLo2 && da2 <= rHi2) { float ra = (sqrt(da2) - run) * invRing; rings += strong * exp(-ra * ra) * turns.x; }
        if (turns.y > 0 && db2 >= rLo2 && db2 <= rHi2) { float rb = (sqrt(db2) - run) * invRing; rings += strong * exp(-rb * rb) * turns.y; }
        float footL = 0;
        if (da2 < 0.065) footL += (0.30 + 0.5 * strong) * exp(-da2 * 110) * stands.x;
        if (db2 < 0.065) footL += (0.30 + 0.5 * strong) * exp(-db2 * 110) * stands.y;
        if (v.x > 0.02) {
            float across = abs(v.y) / (0.05 + 0.30 * v.x) - 1;
            if (across * across < 1.8) footL += 0.45 * exp(-across * across * 5) * smoothstep(0.02, 0.14, v.x) * exp(-v.x * 3.5) * (0.35 + 0.65 * f.mood.y);
        }
        light += footL;
    }
    if (away > 0.80) return 0;
    light = (light + stir) * (1 - f.mood.w); rings *= 1 - f.mood.w;
    float ends = smoothstep(0.80, 0.30, away);
    float3 poolHue = mix(pal.aqua, mix(pal.plus, pal.rose, smoothstep(0.32, 0.72, away)), smoothstep(0.08, 0.45, away));
    float3 hue = mix(l.spark, poolHue, smoothstep(0.0, 0.14, away)), c = 0;
    float3 ringing = one ? mix(pal.gold, l.arms, 0.10) : (beat == 1 ? pal.aqua : beat == 2 ? pal.rose : pal.opp);
    hue = mix(hue, ringing, rings / (rings + light + 0.05)); light += rings;
    float flow = f.time.z * 64 / 1024;                                                                                       // it streams to the side, 64 cells a round
    for (int i = 0; i < (fast ? 1 : 2); i++) {
        float cells = i ? 44 : 20; float2 q = (under(under(at, fa), fb) - float2(flow, 0)) * cells, n = floor(q), in = q - n; float3 h = hash23(float2(fmod(n.x + 64 * 64 * cells, 64 * cells), n.y) + 7.7 * i);
        if (h.z > 0.62) continue;
        float2 star = (n + 0.5 + (h.xy - 0.5) * 0.5) / cells + float2(flow, 0), off = at - aside(aside(star, fb), fa), rim = min(in, 1 - in);
        float2 s = float2(off.x / z - at.x * off.y / (z * z), 0.17 * off.y / (z * z)); float rank = fract(h.z * 917.3);
        c += point(s, 1.25 + 0.4 * saturate(1 - z), rank, f.view.y) * smoothstep(4.0, 9.0, 0.17 / (z * z * cells * f.view.y)) * smoothstep(0.0, 0.12, min(rim.x, rim.y)) * bright(rank)
           * (0.55 * twinkle(h, f) * (0.4 + 0.8 * f.mood.x) + 9 * light) * mix(starlight(l, h.y), hue, saturate(light * 1.6));
    }
    float mist = fast ? 0.55 : noise.sample(smooth_repeat, (at - float2(flow, 0)) * float2(1.0, 0.8), level(0)).r;
    return (c + hue * light * (0.05 + 0.26 * mist * mist) * smoothstep(1.7, 0.8, z) * smoothstep(0.42, 0.80, z)) * ends;      // close to the viewer only the stars light up, or gold would be khaki
}

// MARK: - Behind the dancer

/// Evaluate one trail segment `ta -> tb` using already-loaded registers, skipping exp() when far.
inline void trailSeg(float2 seen, float4 ta, float4 tb, thread float &glows, thread float &old) {
    if (ta.z < 0 || tb.z < 0) return;
    float2 v = tb.xy - ta.xy, o = seen - ta.xy;
    float u = saturate(dot(o, v) / max(1e-6, dot(v, v)));
    float2 hh = mix(ta.zw, tb.zw, u);
    o -= v * u;
    float wide = 0.016 + 0.024 * hh.x, w2 = wide * wide, d2 = dot(o, o);
    if (d2 > 5.5 * w2) return;
    float g = exp(-d2 / w2) * smoothstep(1.05, 0.10, hh.x) * smoothstep(0.30, 1.1, hh.y);
    if (g > glows) { glows = g; old = hh.x; }
}

float4 back(float2 p, constant Frame &f, texture2d<float> noise) {
    Look l = look(f); Kind k = kind(f); float2 seen = p; p.x *= k.side;
    float px = f.view.y, t = f.time.x, energy = f.mood.x, hush = f.mood.w; bool fast = f.view.w < 0.7;      // a hot phone: fewer looks at the noise and fewer stars
    Ray ray = stardust::ray(p, k.side, f); float2 P = meets(ray, 0), w = wave(f), angle = turned(k, f); float2x2 spin = turn(-angle.x);
    Arm a = arm(P, angle.x, spin, k); float r = a.r, light = shine(P, r); float2 R = spin * P;
    // The wave leaves every arm it passes in a subtle new key of colour while keeping the cover's accent in charge.
    float2 key = float2(0.26 * smoothstep(0.55, 0.9, energy), f.mood.z > 0 ? smoothstep(-0.02, 0.10, w.x - r) : 1);
    Pal pal = palette(l, key, fast);

    // Where a hand was, the stars wake up for a moment.
    // Tight register-reused AABB (zero sqrt): 2 segments for 1-2 people, crisp 1-segment wake for a 4-person crowd so 8 hands stay super fast!
    float stir = 0; float3 written = 0;
    int nh = hands(f);
    bool crowdHands = nh > 4;
    for (int i = 0; i < nh; i++) {
        constant float4 *tr = f.trail + i * 16;
        float4 p0 = tr[0]; if (p0.z < 0) continue;
        float4 pMid = tr[crowdHands ? 6 : 5];
        float4 pEnd = crowdHands ? pMid : tr[10];
        if (max(p0.w, max(pMid.w, pEnd.w)) < 0.35) continue;
        float2 lo = p0.xy, hi = p0.xy;
        if (pMid.z >= 0) { lo = min(lo, pMid.xy); hi = max(hi, pMid.xy); }
        if (!crowdHands && pEnd.z >= 0) { lo = min(lo, pEnd.xy); hi = max(hi, pEnd.xy); }
        float pad = crowdHands ? 0.078 : 0.088;
        if (seen.x < lo.x - pad || seen.x > hi.x + pad || seen.y < lo.y - pad || seen.y > hi.y + pad) continue;
        float glows = 0, old = 0;
        trailSeg(seen, p0, pMid, glows, old);
        if (!fast && !crowdHands) trailSeg(seen, pMid, pEnd, glows, old);
        if (glows > 0.004) {
            stir += glows;
            int who = i / 2;
            float3 tailCol = who == 0 ? mix(pal.rose, pal.aqua, saturate(old * 1.1))
                           : who == 1 ? mix(pal.aqua, pal.plus, saturate(old * 1.1))
                           : who == 2 ? mix(pal.opp,  pal.rose, saturate(old * 1.1))
                                      : mix(pal.minus, pal.gold, saturate(old * 1.1));
            written += mix(l.heart, tailCol, smoothstep(0.0, 0.28, old)) * glows;
        }
    }

    if (f.mood.z > 0) energy = mix(min(energy, 0.40), energy, smoothstep(-0.02, 0.16, w.x - r));        // the drop's light travels with the wave, it isn't switched on

    // The far sky: deep dark, with a quiet breath of colour and stars in clusters.
    float2 far = p + f.eye.xy * float2(k.side, 1) / 200;
    float haze = noise.sample(smooth_repeat, far * 0.55 + k.at + float2(t, 0) * 2 / 1024, level(0)).r;
    float crowd = 0.15 + 2.2 * haze * haze * haze;
    float skyVis = exp(-light * 7);
    float3 sky = 0;
    if (skyVis > 0.015) {
        if (fast) {
            float2 sq = (far + 3.1) * 28.0, si = floor(sq), sf = sq - si - 0.5; float3 sh = hash23(si + 17.0);
            float sd = length(sf - (sh.xy - 0.5) * 0.65) / 28.0, sr = max(px * 1.5, 0.0014);
            sky = step(sh.z, 0.22 * crowd) * exp(-sd * sd / (sr * sr)) * (0.25 + 1.3 * sh.x * sh.x) * starlight(l, sh.x) * crowd;
        } else {
            float2 st = stars(far + 3.1, 30, 0.26, px * 2, t);
            sky = st.x * (0.35 + 1.6 * pow(fract(st.y * 57.3), 9.0)) * starlight(l, st.y) * crowd;
        }
        sky += (pal.plus * smoothstep(0.0, 0.5, far.x + far.y) + pal.opp * smoothstep(0.0, 0.5, -far.y - far.x * 0.5) * 0.45) * haze * haze * haze * 0.09;
    }

    // Two large quiet dark cosmic spaces:
    // 1. An organic dark calm pocket directly behind every dancer's face.
    // 2. A wide quiet dark cosmic bay on the outer right (opposite the heart) and bottom-right behind Juju,
    //    while keeping the sweeping main galaxy arm behind the dancer rich and alive (including gold dust at 7.4s).
    float faceQuiet = 1.0;
    int peopleCount = clamp(int(f.people.x + 0.5), 1, 4);
    if (f.dancer.w > 0.01) {
        for (int i = 0; i < peopleCount; i++) {
            if (f.heads[i].w < 0.05) continue;
            float hr = max(0.036, f.heads[i].z);
            float2 fh = (seen - f.heads[i].xy - float2(0.0, 0.012)) / float2(hr * 3.1, hr * 2.7);
            float d2 = dot(fh, fh); if (d2 > 3.8) continue;
            float dFace = sqrt(d2) + (haze - 0.5) * 0.30;
            faceQuiet = min(faceQuiet, mix(0.14, 1.0, smoothstep(0.55, 1.62, dFace)));
        }
    }
    float rightBay = mix(0.16, 1.0, smoothstep(0.22, -0.04, p.x + (haze - 0.5) * 0.12 - smoothstep(0.05, -0.35, p.y) * 0.08));
    float jujuBay  = mix(0.24, 1.0, smoothstep(-0.46, -0.22, p.y - max(0.0, p.x + 0.05) * 0.55 + (haze - 0.5) * 0.10));
    float calmSpace = faceQuiet * mix(1.0, rightBay * jujuBay, smoothstep(0.28, 0.62, r));

    // The disc. The middle turns faster than the arms, and the two slide into each other.
    float mid = noise.sample(smooth_repeat, float2(a.wound, a.lr) * 4 / TAU + k.at, level(0)).r;
    float fine = noise.sample(smooth_repeat, R * 1.3 + mid * 0.10, level(0)).r;
    float crisp = fast ? fine * 0.5 + 0.40 : noise.sample(smooth_repeat, R * 3.3 + fine * 0.05, level(0)).g;
    float frays = smoothstep(0.5, 1.4, r);
    // Crowd the blue web tightly along the galaxy arm instead of fraying uniformly like marble.
    float x = fract(a.x + (mid - 0.5) * (0.12 + 0.10 * frays) + (fine - 0.5) * (0.05 + 0.08 * frays));
    float edge = 0.17 + 0.30 * exp(-r * 4.5) + 0.14 * frays, other = fract(x + 0.5);
    float omx = 1 - x, omx2 = omx * omx, omx6 = omx2 * omx2 * omx2;
    float omo = 1 - other, omo2 = omo * omo, omo5 = omo2 * omo2 * omo;
    float young = smoothstep(0.0, 0.46 * edge, x) * omx6 * omx * 3.3
                + 0.25 * smoothstep(0.0, edge, other) * omo5 * 2.3 * smoothstep(0.68, 0.28, r);
    float middle = smoothstep(0.58, 0.20, r) * (1 - k.bar), veins = 0;
    if (middle > 0) {
        float wound = a.wound + angle.x - angle.y + 1.3 * a.lr;
        // Analytic mip level + continuous periodic dark lane so the galaxy heart has zero pixel stepping at full size.
        float lod = fast ? 1.5 : clamp(log2(max(1.0, px * 175.0 / max(r, 0.055))), 0.0, 3.0);
        float2 n = noise.sample(smooth_repeat, float2(wound * 3, a.lr * 3) / TAU + 0.4, level(lod)).rg;
        float y = fract((2 * wound + (n.r - 0.5) * 3.0) / TAU);
        young = mix(young, smoothstep(0.0, 0.5, y) * pow(1 - y, 1.3) * 2.2 * (0.15 + 1.1 * n.r), middle);
        float laneWave = smoothstep(0.46, 0.78, y) * smoothstep(1.0, 0.82, y);
        float ng2 = n.g * n.g;
        veins = middle * (ng2 * n.g * 1.40 + laneWave * 0.80 * (0.35 + 0.65 * n.r)) * smoothstep(0.045, 0.17, r);
    }
    float clumps = saturate((mid * 0.50 + fine * 0.45 + (crisp - 0.62) * 0.55 - 0.28) * 1.85);
    float band = young * (0.03 + 1.75 * clumps * clumps * clumps + 0.24 * clumps) * calmSpace;
    if (k.ring > 0) { float at = (r - 0.72) / 0.10; band = band * smoothstep(0.5, 1.0, r) * 0.6 + 1.5 * exp(-at * at) * (0.2 + 1.4 * clumps * clumps) * calmSpace; light = mix(light, 0.30, exp(-at * at)); }

    float behind = w.x - r;
    float3 hot = pal.gold;
    if (f.mood.z > 0) hot = mix(pal.gold, triHue(pal, l.spark, saturate(behind * 2.2)), smoothstep(0.05, 0.25, behind));
    // The arms carry the cover's own colour (blue web on default), drifting gently into cyan/indigo at their wispy edges.
    float shift = clamp((r - 0.7) * 0.65 + (fine - 0.5) * 2.0, -0.62, 0.62);
    float3 own = mix(l.arms, mix(pal.minus, pal.plus, shift / 1.24 + 0.5), saturate((0.18 + 0.75 * abs(shift)) * (1 - 0.70 * smoothstep(0.32, 0.78, clumps)) + 0.55 * key.x * key.y));
    float3 disc = own * band * light * (1.25 + 5.2 * energy) + mix(own, l.spark, 0.6) * band * band * light * light * 2.3;
    int pulses = fast ? 1 : 2;
    for (int i = 0; i < pulses; i++) {
        float age = (f.beat.x + i) * 0.5, runs = 0.06 + 1.25 * age * (1.5 - 0.5 * age) + 0.16 * x, farB = (r - runs) / (0.07 + 0.10 * age);
        bool one = (int(f.beat.y) - i) % 4 == 0;
        disc += mix(own, one ? l.heart : l.spark, 0.4) * band * light * exp(-farB * farB) * (1 - age) * smoothstep(0.0, 0.10, age) * (one ? 5.0 : 2.8) * (0.3 + energy) * (1 - hush);
    }
    if (!fast && young > 0.18 && r > 0.18 && calmSpace > 0.25) {
        disc += nests(R + k.at, fine, pal, l, f) * smoothstep(0.18, 0.80, young) * smoothstep(0.18, 0.36, r) * light * calmSpace * (1.4 + 4.4 * energy) * smoothstep(0.95, 1.3, ray.k);
    }
    float3 fading = mix(l.heart, mix(l.dust * 1.35, l.arms, smoothstep(0.38, 0.75, r)), smoothstep(0.10, 0.45, r));               // from the heart's gold through the dust into the arms
    disc += fading * (exp(-r * 5.5) * 0.9 + (0.03 + 0.5 * middle * clumps) * exp(-r * 3.6)) * (1 - 0.4 * hush);
    if (k.bar > 0) { float2 b = turn(-(angle.x + 0.45 - k.wind * log(0.46))) * P; disc = disc * mix(0.35, 1.0, smoothstep(0.25, 0.48, r)) + mix(l.heart, l.spark, 0.2) * exp(-b.y * b.y * 260) * smoothstep(0.52, 0.30, abs(b.x)) * (0.35 + 0.5 * fine); }
    disc *= 1 - 0.75 * hush * smoothstep(0.05, 0.4, r);

    // Every four bars a star dies somewhere in the arms and lights up what's around it.
    float roundN = f.beat.y / 16, ageN = fract(roundN) * 16 / max(0.5, f.beat.w);
    float dies = smoothstep(0.0, 0.06, ageN) * exp(-ageN * 0.75) * (0.4 + 0.6 * energy);
    float2 vN = 0;
    if (dies > 0.004) {
        float3 hN = hash23(float2(floor(roundN), 5.1 + f.time.w * 9));
        float2 nova = (0.40 + 0.35 * hN.x) * float2(cos(-1.5 + 2.0 * hN.y), sin(-1.5 + 2.0 * hN.y));
        vN = P - nova;
        disc += pal.opp * dies * exp(-dot(vN, vN) * 50) * (0.10 + 2.2 * band);
    }

    // The wave of the drop: golden dust crest running along the sweeping arm + shimmering three-hue star wake behind it.
    float lights = passes(r, w, 0.12);
    float waveWake = w.y * smoothstep(-0.06, 0.025, behind) * exp(-max(0.0, behind) * 2.4);
    float armMask = 0.16 + 0.84 * smoothstep(0.02, 0.36, young) * mix(0.40, 1.0, calmSpace);
    float waveSparks = waveWake * (0.20 + 1.75 * smoothstep(0.30, 0.66, fine * 0.6 + mid * 0.4)) * armMask;
    float sparks = waveSparks + stir * 0.72;
    float crest = (r - w.x + 0.02) / 0.055; crest = w.y * exp(-crest * crest);
    disc *= 1 - 0.42 * saturate(lights);
    // Keep the leading crest rich liquid gold along the sweeping arm (especially iconic at 7.4s!).
    disc += pal.gold * crest * (0.065 * fine * calmSpace + band * (0.38 + 1.15 * clumps));
    disc += hot * lights * (0.032 * calmSpace + band * 0.82);
    float3 c = l.deep + sky * skyVis + disc * exp(-veins * (1.75 - 1.1 * l.dust)) + l.dust * veins * exp(-r * 4) * 0.08;

    // Stars in the disc: crowded in the arms, shimmering through gold -> rose -> aqua as the drop wave sweeps down the arm.
    float thick = fast ? 0 : max(0.0, 2.8 * band + 1.6 * smoothstep(0.58, 0.80, fine) * young * calmSpace - 0.10);
    if (thick > 0 || sparks > 0.06) {
        c += swarm(ray, 0.02, fast ? 34 : 25, fast ? 0.85 : 0.62, thick, spin, px, sparks, behind, waveWake * armMask, pal, l, f);
        if (!fast && ray.k < 2.1 && (thick > 0.05 || waveSparks > 0.08)) c += swarm(ray, 0.01, 60, 0.80, thick * 0.64, spin, px, waveSparks * 0.95, behind, waveWake * armMask, pal, l, f) * smoothstep(2.1, 1.7, ray.k);
    }

    // The heart.
    float2 e = ray.s - seat(ray.eye); e.y *= 1.45; e *= ray.grow; float b = dot(e, e), burst = flare(f), beats = (1 + 0.10 * f.sound.x) * (1 - 0.35 * hush); b /= 1 + 1.2 * burst;
    c += (l.heart * 0.70 / pow(1 + b / 0.0021, 1.25) + l.spark * 1.6 / pow(1 + b / 0.00018, 1.5) + l.heart * 0.05 / (1 + b / 0.02) + l.heart * 0.30 * burst / pow(1 + b / 0.003, 2.0)) * beats * exp(-veins * 0.55);

    // Translucent rose hydrogen clouds with soft young-star rims and delicate foreground dark dust.
    float4 d = nebula(ray, P, r, lane(a, P), angle.x, spin, k, l, pal, w, hot, young, fine, crisp, fast, noise);
    float nebKeep = mix(0.24, 1.0, faceQuiet) * mix(0.42, 1.0, rightBay);
    c = c * mix(1.0, d.w, nebKeep) + d.rgb * nebKeep * (0.48 + 1.05 * energy) * (1 - 0.68 * hush);

    // The dying star itself, in front of the dust.
    if (dies > 0.004) {
        float2 q = float2(vN.x / ray.k, vN.y / (ray.k * ray.k * FOCAL)); q.x -= ray.s.x * CP * ray.k * q.y; float n2 = dot(q, q) / (px * px);
        c += (pal.opp * 0.6 + l.spark * 0.6) * dies * (3.0 * exp(-n2 / 5) + 0.5 / (1 + n2 / 14) * exp(-n2 / 900));
    }

    // A second, small galaxy: some songs have one that comes to meet the first, and in every song one passes close by every eight bars, for three seconds.
    float2 view = p + f.eye.xy * float2(k.side, 1) * 0.10; float seconds = fract((f.beat.y + 12) / 32) * 32 / max(0.5, f.beat.w), come = seconds / 3.4;
    if (k.guest > 0) c += visitor(view - float2(0.175, 0.375), 1.0, pal, l, noise, f) * (1 - 0.6 * hush) * (0.6 + 0.6 * energy);
    if (come < 1 && f.beat.y > 4) c += visitor(view - mix(float2(0.40, 0.10), float2(0.06, 0.58), come), 1.7, pal, l, noise, f) * smoothstep(0.0, 0.2, come) * smoothstep(1.0, 0.8, come) * 1.3 * (1 - hush);
    c = c * (1 - 0.35 * smoothstep(0.10, -0.02, length((seen - float2(f.dancer.x, f.feet.y)) * float2(0.5, 1.6)) - 0.12) * f.dancer.w) + ground(seen, l, pal, stir, fast, noise, f);
    if (stir > 0.004 && (fast || stir < 0.11)) c += written * (0.18 + 0.55 * fine * fine);
    else if (stir > 0.004) {
        float2 g = glint(seen + f.eye.xy * 0.2, 72, 0.85, t * 0.4, f);
        c += written * (0.22 + 0.60 * fine * fine) + g.x * 5.2 * stir * mix(l.spark, triHue(pal, l.spark, g.y), 0.55);
    }
    return float4(max(0.0, c), 1);
}

// MARK: - Around the dancer

float4 aura(float d, float2 edge, float2 p, constant Frame &f, texture2d<float> noise) {
    if (d < -0.02 || d > 0.30) return 0;
    bool fast = f.view.w < 0.7;
    Look l = lookBase(f); Kind k = kind(f);
    float t = f.time.x, out = max(0.0, d);
    float2 w = wave(f), sun = heart(f, k.side); float swell = w.y * exp(-abs(w.x - 1.0) * 3.0);
    // The heart of the galaxy lights one side of the body. The other side stays dark.
    float faces = facing(d, edge, p, sun, f), litF = 0.03 + 0.97 * faces * faces, close = exp(-1.8 * length(p - sun));
    float slow = noise.sample(smooth_repeat, float2(p.x * 1.1, p.y * 0.8 - t * 60 / 1024) + 0.2, level(0)).r;
    float reach = 0.010 + 0.006 * f.mood.y + 0.004 * f.sound.x + 0.006 * swell;
    float rim = exp(-abs(d) * 230) * (0.30 + 0.80 * slow) * litF, soft = exp(-out / reach) * (0.25 + 0.95 * slow) * litF;
    // Its hue flows along the body, from the heart's gold into the arms' colour and on. On the dark side the opposite colour shimmers.
    float flow = fast ? slow : noise.sample(smooth_repeat, float2(edge.x * 0.7 + 0.3, edge.y * 0.9 - t * 50 / 1024), level(0)).r;
    float3 lively = fast
        ? mix(l.heart, l.arms, smoothstep(0.28, 0.68, flow + out * 5))
        : mix(l.heart, kin(l, (flow - 0.5) * 3.2, 0.74), smoothstep(0.30, 0.62, flow + out * 5));
    float3 c = mix(lively, l.spark, 0.35) * rim * (0.60 + 0.25 * pulse(f) + 0.8 * swell) * (0.5 + close) + lively * soft * (0.24 + 0.35 * swell);
    if (!fast) {
        c += kin(l, 0.8, 0.68) * exp(-out / (reach * 2.6)) * litF * 0.14;
        c += kin(l, 2.6 + 1.4 * flow, 0.78) * exp(-out / (reach * 0.45)) * (1 - faces) * smoothstep(0.40, 0.75, flow) * 0.13;
    }

    // Dust in the colour of the cover lifts off the shoulders, and the light of the heart blows it away.
    int all = clamp(int(f.people.x + 0.5), 1, 4); float powder = 0, clear = 1, blows = -sign(sun.x - f.dancer.x);
    for (int i = 0; i < all; i++) clear = min(clear, smoothstep(1.1, 2.6, length(p - f.heads[i].xy) / max(0.02, f.heads[i].z)));        // bright light close to a head would spill over the face
    if (d > 0) {
        for (int i = 0; i < all * 2; i++) {
            float4 head = f.heads[i / 2]; float hr = max(0.02, head.z);
            // Safe lower-only bound (where smoothstep(-0.8*hr, ...) is strictly 0) so rising plume never clips horizontally!
            if (p.y < head.y - 3.0 * hr) continue;
            float2 q = p - head.xy - hr * float2(i & 1 ? 1.7 : -1.7, -1.9); float up = max(0.0, q.y); q.x -= blows * up * 0.45;      // it drifts as it rises
            float wide = hr * (0.9 + 5.0 * up); powder += exp(-q.x * q.x / (wide * wide)) * smoothstep(-0.8 * hr, 0.3 * hr, q.y) * exp(-up * 9) * (0.55 + 0.45 * f.mood.y);
        }
        if (powder > 0.004) {
            float2 u = float2(p.x * blows, p.y);
            float a = fast ? slow : noise.sample(smooth_repeat, u * float2(1.5, 1.2) - t * float2(50, 90) / 1024 + slow * 0.22, level(0)).r;
            powder *= smoothstep(0.34, 0.74, a + 0.12 * swell) * smoothstep(0.0, 0.012, d) * smoothstep(0.30, 0.12, d);
            float3 dustCol = fast ? l.dust * 1.35 : mix(l.dust * 1.2, kin(l, (a - 0.5) * 3.0, 0.62), 0.45) * 1.1;
            if (!fast) {
                float2 g = glint(u - t * float2(0.03, 0.055), 105, 0.55, t * 0.35 + a * 3, f);
                dustCol += mix(l.spark, kin(l, g.y * 6.28, 0.80), 0.5) * g.x * 5.0;
            }
            c += dustCol * powder * (1.0 + 0.8 * swell);
        }
    }
    return float4(max(0.0, c), saturate(rim * 0.3 + soft * 0.1 + powder * 0.25)) * f.dancer.w * (0.66 + 0.50 * f.mood.x) * (1 - 0.55 * f.mood.w) * mix(0.35, 1.0, clear);
}

// MARK: - In front of the lens

float4 front(float2 p, constant Frame &f, texture2d<float> noise) {
    // A few stars pass right by the lens, near the sides only. At the drop they rush.
    bool fast = f.view.w < 0.7;
    float3 arms = lit(f.colours[2].rgb, 0.75);
    float3 heart = lit(f.colours[3].rgb, 0.86);
    float3 spark = mix(lit(f.colours[4].rgb, 1.0), float3(1), 0.25);
    float3 c = 0; float rush = f.mood.z * f.mood.z;
    int count = fast ? 3 : 5;
    float seed = 3.7 + floor(f.time.w * 50);
    for (int i = 0; i < count; i++) {
        float3 h = hash23(float2(i, seed));
        float life = fract(h.z + f.time.z * float(24 + i * 9) / 1024), side = i & 1 ? 1 : -1, near = life * life;
        float2 at = float2(side * f.view.x * mix(0.26, 0.66, near) + 0.05 * (h.x - 0.5), mix(0.14, -0.62, near) + 0.35 * (h.y - 0.4)) - f.eye.xy * (1.0 + 1.6 * near);
        float2 e = p - at;
        float r = 0.0013 + 0.0045 * near * (0.4 + h.x);
        float stretch = 1 + 9 * rush * near;
        float maxReach = r * 8.0 * stretch;
        if (dot(e, e) > maxReach * maxReach) continue;
        float2 way = normalize(float2(side * f.view.x * 0.40, -0.76));
        float along = dot(e, way) / stretch, across = dot(e, float2(-way.y, way.x));
        float d2 = along * along + across * across, r2 = r * r;
        float3 star = spark * exp(-d2 / r2) * 2.2;
        if (!fast) {
            float d = sqrt(d2);
            star += mix(arms, heart, h.y) * 0.18 * pow(saturate(1 - d / (r * 8)), 3.0);
        }
        c += star * sin(life * 3.14159) * (0.7 + 0.5 * f.sound.z);
    }
    return float4(max(0.0, c), 0);
}

} }
SPACE_WORLD(stardust)
