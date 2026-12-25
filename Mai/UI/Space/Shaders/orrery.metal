// name: Orrery
// for: classical, piano, opera, film scores
// colours: #07141B #2E6E6A #D09A4E #FFD9A3 #FFF5E6
// ground: none
// echoes: 0
#include "Space.h"

namespace space { namespace orrery {

// A celestial clockwork in real perspective. The lens sits at the origin and looks along z, the dancer stands at z = LENS,
// where one unit is one height of the view, in the middle of a huge engraved dial. The lamp hangs a little behind and above
// them, so the far half of every orbit runs behind the dancer. Gold leads, the jewels are the surprise.
constant float LENS = 1.6, TURN = 6.2831853, SLANT = 0.86;
constant int ORBITS = 8;

enum Kind { wire, scale, gear };
struct Orbit { float radius, width, lean, turn; int pearls, first; Kind kind; float largest, joins, deep; };   // joins: how loud it has to be for this orbit. deep: how thick the metal is
constant Orbit orbits[ORBITS] = {
    { 0.066, 0.0007,  0.30, -0.50, 1,  0, wire,  0.0060, 0.00, 0.0   },
    { 0.180, 0.0009,  0.06, -0.12, 2,  1, wire,  0.0120, 0.00, 0.0   },
    { 0.290, 0.0085, -0.04,  0.06, 1, 11, gear,  0.0100, 0.28, 0.0   },
    { 0.410, 0.0011,  0.10,  0.12, 3,  3, wire,  0.0165, 0.00, 0.0   },
    { 0.570, 0.0400, -0.02, -0.03, 1, 12, scale, 0.0220, 0.29, 0.030 },
    { 0.710, 0.0012,  0.08, -0.12, 4,  6, wire,  0.0180, 0.285, 0.0   },
    { 0.820, 0.0011, -0.06,  0.06, 1, 13, wire,  0.0130, 9.00, 0.0   },
    { 1.060, 0.0620,  0.03,  0.02, 1, 10, gear,  0.0170, 9.00, 0.055 },
};
constant float2 pearls[14] = {   // size, and which jewel: 0 ruby, 1 jade, 2 opal, 3 lapis, 4 amber, 5 moonstone, 6 amethyst, 7 pearl
    { 0.0060, 7 }, { 0.0120, 0 }, { 0.0085, 5 }, { 0.0165, 3 }, { 0.0110, 4 }, { 0.0120, 6 }, { 0.0180, 1 }, { 0.0130, 7 }, { 0.0160, 0 }, { 0.0130, 5 },
    { 0.0170, 4 }, { 0.0100, 6 }, { 0.0220, 2 }, { 0.0130, 7 },
};
constant float3 stones[8] = { { 0.86, 0.035, 0.10 }, { 0.05, 0.55, 0.27 }, { 0.74, 0.78, 0.86 }, { 0.045, 0.14, 0.86 }, { 1.0, 0.36, 0.035 }, { 0.40, 0.62, 1.0 }, { 0.46, 0.11, 0.92 }, { 0.95, 0.86, 0.74 } };
/// A jewel keeps its own colour and takes a little from the cover of the song.
inline float3 jewel(int i, constant Frame &f) { return mix(stones[i], f.colours[2 + i % 3].rgb, 0.14); }
/// All hues of the jewels in a circle.
inline float3 hues(float x) { float3 c = 0.5 + 0.5 * cos(TURN * (x + float3(0.0, 0.36, 0.62))); return c * c * 1.15 + 0.03; }

// MARK: - Time

/// Whole turns that fit into the 1024 seconds after which time starts again, so nothing ever jumps.
inline float slow(constant Frame &f, float turns) { return TURN * fract(f.time.x * turns / 1024); }
inline float beats(constant Frame &f) { return f.beat.w > 0.2 ? f.beat.y : f.time.x; }      // music without a beat breathes once a second
/// Beats so far, for things with weight: they get going a moment after the beat, arrive a little too far and settle.
inline float ticks(constant Frame &f, float after) { float b = beats(f), s = max(0.0, fract(b) / (f.beat.w > 0.2 ? f.beat.w : 1.0) - after); return floor(b) + 1 - exp(-12 * s) * (cos(15 * s) + 0.8 * sin(15 * s)); }
/// Bars so far. Everything lingers where it meets and hurries in between.
inline float bars(constant Frame &f) { float b = beats(f) / 4, x = fract(b); return floor(b) + x - 0.42 * sin(TURN * x) / TURN; }

// MARK: - The clockwork as it stands in this picture

inline float ease(float x) { x = saturate(x); return x * x * (3 - 2 * x); }
/// Where the lamp hangs. For the flower it rises up and to the left, so nobody wears it as a hat.
inline float2 lifted(float since) { return float2(0.0, 0.372) + float2(-0.095, 0.058) * ease(since / 1.05) * (1 - ease((since - 5.7) / 1.3)); }
struct Works { float3 centre, x, y, w; float2 light; float bars, breath, dim, held, meet, chime, level, since, bar, bar_long, dropped; bool rests, thrifty; };   // since: beats since the drop
inline Works works(constant Frame &f) {
    Works k;
    k.since = f.mood.z > 0 ? (1 - f.mood.z) * 8 : 99; k.centre = float3(lifted(k.since), 2.02) - float3(f.eye.xy, 0);
    k.w = normalize(k.centre); k.x = normalize(float3(k.w.z, 0, -k.w.x)); k.y = cross(k.w, k.x);
    k.light = k.centre.xy * LENS / k.centre.z;
    bool dropped = f.mood.z > 0; float beat_long = 1 / (f.beat.w > 0.2 ? f.beat.w : 1.0); k.dropped = k.since * beat_long;
    k.bars = bars(f); k.held = dropped ? 0 : smoothstep(0.04, 0.75, f.mood.w);
    float bar = beats(f) / 4, x = fract(bar), four = fract(bar / 4) * 4;
    k.bar_long = 4 * beat_long; k.bar = x * k.bar_long; k.meet = max(0.0, (exp(-x * 4) - 0.018316) / 0.981684) * smoothstep(0.0, 0.18, k.bar);
    k.chime = exp(-four * 1.1) * smoothstep(0.0, 0.35, four * k.bar_long);
    k.level = 0.92 * f.mood.x + 0.08 * f.sound.w;
    k.rests = !dropped && k.held <= 0; k.thrifty = f.view.w < 0.5;
    k.breath = 0.72 + 0.30 * f.sound.w + 0.10 * f.sound.x + 0.6 * f.mood.z * f.mood.z - 0.40 * k.held; k.dim = 0.36;
    return k;
}
/// Light leaves the lamp and takes a third of a second for one height of the view. The light of the bar, and the light of the drop, at this distance.
inline float meets(thread const Works &k, float far) { float s = k.bar - 0.30 * far; if (s < 0) s += k.bar_long; return max(0.0, (exp(-4 * s / k.bar_long) - 0.018316) / 0.981684) * smoothstep(0.0, 0.22, s); }
inline float arrives(thread const Works &k, float far) { return k.since > 8 ? k.breath : mix(k.dim, k.breath, smoothstep(0.0, 0.08, k.dropped - 0.35 * far)); }

/// Every ring stands still in the axes of the clockwork, so all of this is known beforehand: its long and its short side (and that side's
/// measure), its normal, where it crosses the line on which all of them meet, and how large it is as a petal.
struct Pose { packed_float3 a, across, n; float squeeze, zero, petal; };
constant Pose rests[ORBITS] = {
    { { 0.88929, -0.21958, -0.40118 }, { 0.09793, 0.94828, -0.30195 }, { 0.44673, 0.22924, 0.86480 }, 1.00000, 1.17626, 0 },
    { { 0.99351, -0.05462, -0.09978 }, { 0.04884, 0.99704, -0.05941 }, { 0.10273, 0.05415, 0.99323 }, 1.00000, 0.26060, 0 },
    { { 0.99838, 0.02735, 0.04997 }, { -0.02923, 0.99888, 0.03726 }, { -0.04890, -0.03866, 0.99806 }, 1.00000, -0.11075, 0 },
    { { 0.99351, 0.05462, 0.09978 }, { -0.04490, 0.99426, -0.09710 }, { -0.10452, 0.09199, 0.99026 }, 1.00000, -0.28230, 0 },
    { { 0.99959, -0.01368, -0.02500 }, { 0.01415, 0.99972, 0.01882 }, { 0.02473, -0.01917, 0.99951 }, 1.00000, 0.05733, 0 },
    { { 0.99351, -0.05462, -0.09978 }, { 0.04688, 0.99583, -0.07827 }, { 0.10364, 0.07309, 0.99193 }, 1.00000, 0.27098, 0 },
    { { 0.99838, 0.02735, 0.04997 }, { -0.03015, 0.99796, 0.05622 }, { -0.04833, -0.05763, 0.99717 }, 1.00000, -0.10739, 0 },
    { { 0.99982, 0.00912, 0.01667 }, { -0.00864, 0.99955, -0.02857 }, { -0.01692, 0.02842, 0.99945 }, 1.00000, -0.04175, 0 },
};
constant Pose opens[ORBITS] = {   // six petals round the lamp, no two alike. The first comes towards the lens, the others lean and twist their own way
    { { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 }, 1.00000, 0, 0 },
    { { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 }, 1.00000, 0, 0 },
    { { 0.71143, 0.06224, -0.70000 }, { -0.00492, 1.60699, 0.13789 }, { 0.70276, -0.05869, 0.70901 }, 0.38440, 0, 0.2350 },
    { { 0.70481, -0.68062, -0.20000 }, { 0.92842, 1.15076, -0.64439 }, { 0.41462, 0.16646, 0.89464 }, 0.38440, 0, 0.1400 },
    { { -0.62297, -0.60159, -0.50000 }, { 0.87238, -1.32597, 0.50846 }, { -0.58132, -0.07166, 0.81051 }, 0.36000, 0, 0.1860 },
    { { -0.98757, 0.12126, -0.10000 }, { -0.14516, -1.58636, -0.49006 }, { -0.13084, -0.28167, 0.95055 }, 0.36000, 0, 0.1600 },
    { { -0.46485, 0.87425, 0.14000 }, { -1.40652, -0.85812, 0.68854 }, { 0.40437, 0.06897, 0.91199 }, 0.31360, 0, 0.1960 },
    { { 0.48420, 0.87353, -0.05000 }, { -1.34296, 0.71367, -0.53721 }, { -0.26882, 0.20291, 0.94158 }, 0.38440, 0, 0.1700 },
};
/// Half the width of a petal at x, from -1 at the lamp to 1 at its tip, in the measure of its circle: slim at the foot, full further out, with a soft wave in its edge.
inline float leaf(float x, int i) { float t = 0.5 + 0.5 * x; return pow(max(0.0, 1 - x * x), 0.62) * (mix(0.60, 0.93, smoothstep(0.0, 0.72, t)) + (0.030 * sin(x * 7 + i * 2.3) + 0.016 * sin(x * 17 + i)) * t); }
/// The axes of the clockwork in this picture. It sways as one, a held breath turns it until we see it from the edge,
/// and for the flower it leans back, so that the petals below come towards us.
struct Stand { float3 x, y, z; bool flower; };
inline Stand stand(thread const Works &k, constant Frame &f) {
    Stand s; s.flower = k.since < 7.0;
    if (s.flower) { float a = -0.035 * k.since, c = cos(a), d = sin(a); float3 y = 0.86 * k.y + 0.51 * k.w; s.x = c * k.x + d * y; s.y = c * y - d * k.x; s.z = 0.86 * k.w - 0.51 * k.y; return s; }
    float t = SLANT + 0.030 * sin(slow(f, 17)) * (1 - k.held), lean = mix(1.07 + 0.045 * sin(slow(f, 19) + 1), 1.5703, k.held); float2 c = float2(cos(t), sin(t)), l = float2(cos(lean), sin(lean));
    float3 up = c.x * k.y - c.y * k.x; s.x = c.x * k.x + c.y * k.y; s.y = l.x * up + l.y * k.w; s.z = l.y * up - l.x * k.w; return s;
}
struct Ring { float3 a, across, n; float squeeze, radius, shift, petal, zero, there; };   // across is its short side in the measure of the long one, squeeze how much shorter it is, squared. there: how much of it is drawn
/// At the drop each orbit is pulled into the lamp and comes out as a petal, one after the other within a beat, with the lamp in its focus
/// as Kepler has it. Afterwards the petals go the same way and a pen of light draws the orbits again.
inline Ring ring(int i, thread const Works &k, thread const Stand &s, constant Frame &f) {
    Ring r; r.petal = s.flower ? 1 : 0; constant Pose &o = s.flower ? opens[i] : rests[i]; float3 a = o.a, c = o.across, n = o.n; r.squeeze = o.squeeze; r.zero = o.zero * (1 - k.held);
    if (s.flower) { float u = saturate((k.since - 0.105 * (i - 2)) / 0.38) - 1; r.radius = o.petal * (1 + u * u * (2.7 * u + 1.7)) * (1 - ease((k.since - 6.15 - 0.06 * i) / 0.42)); r.there = 1; }
    else {
        constant Orbit &made = orbits[i]; r.radius = made.radius; float drawn = 1 - saturate((f.time.y - 0.15 - 0.10 * i) / 1.5); drawn = 1 - drawn * drawn * drawn;
        r.there = min(drawn, made.joins == 0 ? 1.0 : max(smoothstep(made.joins - 0.05, made.joins + 0.05, k.level), made.joins > 1 ? smoothstep(0.96, 1.0, k.held) : smoothstep(0.0, 0.6, k.held))); if (k.since < 90) r.there = min(r.there, ease((k.since - 7.0 - 0.06 * i) / 0.56));
        if (k.held > 0) { a = normalize(mix(a, float3(1, 0, 0), k.held)); n = normalize(mix(n, float3(0, 0, 1), k.held)); c = cross(n, a); }
    }
    r.a = a.x * s.x + a.y * s.y + a.z * s.z; r.across = c.x * s.x + c.y * s.y + c.z * s.z; r.n = n.x * s.x + n.y * s.y + n.z * s.z; r.shift = r.radius * 0.87 * r.petal; return r;
}
inline float spin(int i, thread const Works &k) { return TURN * fract(k.bars / max(orbits[i].pearls, i > 1 ? 2 : 1)); }
/// In the flower a jewel lingers at the tip of its petal and hurries past the lamp, as a planet does.
inline float kepler(float angle, float petal) { return angle - 0.55 * petal * sin(angle); }

/// The large jewel. It drifts past behind the dancer once every eight bars, and it's another one every time.
struct Planet { float3 at; float radius; int look; float3 colour; float turned; };
inline Planet planet(thread const Works &k, constant Frame &f) {
    Planet g; float t = (beats(f) / 4 + 1) / 8, x = fract(t); int n = int(floor(t));
    float z = 2.40 - 0.18 * sin(3.1416 * x);
    g.radius = 0.168; g.at = float3((n & 1 ? -1 : 1) * (x - 0.5) * 1.30, 0.045 + 0.05 * sin(3.1416 * x), z) - float3(f.eye.xy, 0);
    g.look = (int(f.time.w * 7) + n) % 7; g.colour = g.look == 2 ? hues(0.1 + 0.25 * t * 8 / 4) * 0.8 + 0.2 : jewel(g.look, f); g.turned = slow(f, 14) / TURN;
    return g;
}
/// The shadow of the large jewel on a thing at this place, and what it still lets through.
inline float eclipse(float3 at, thread const Works &k, thread const Planet &g) {
    float3 way = at - k.centre, to = g.at - k.centre; float s = dot(to, way) / dot(way, way);
    return s < 0 || s > 1 ? 1.0 : mix(0.10, 1.0, smoothstep(0.72, 1.25, length(to - way * s) / g.radius));
}

// MARK: - Materials

constant float3 KEY = float3(-0.512, 0.717, -0.473);   // a tall window, up on the left

/// Things that lie in front of each other. Two deep is enough for things this thin.
inline void lay(thread float4 &sum, thread float &nearest, float4 c, float z) {
    if (z < nearest) { sum = c + sum * (1 - c.a); nearest = mix(nearest, z, c.a); } else sum += c * (1 - sum.a);
}
inline float soft_step(float x) { x = saturate(x * 0.5 + 0.5); return x * x * (3 - 2 * x); }
/// How much of a pixel a line covers, sharp or out of focus.
inline float cover(float d, float half_width, float blur) { return saturate(soft_step((half_width - d) / blur) + soft_step((half_width + d) / blur) - 1); }
/// Out of focus the further it is from the dancer.
inline float focus(float z) { return 0.0040 * abs(z - LENS) / z; }
/// Gold in this much light. Its shadows turn to red umber, its brightest places to rose and white.
inline float3 gild(float light, constant Frame &f) { return f.colours[2].rgb * mix(float3(0.95, 0.42, 0.36), float3(1), smoothstep(0.0, 0.34, light)) * light; }
/// Polished brass: dark where it mirrors the night, with hard bright bands where it mirrors the lamp and the window, and the finest lines from the lathe.
inline float3 brass(float angle, float v, float light, float shine, constant Frame &f, texture2d<float> noise, bool thrifty = false) {
    float lathe = thrifty ? noise.sample(smooth_repeat, float2(0.37, v * 2.3 + 0.31), level(0)).a
                          : noise.sample(smooth_repeat, float2(0.37, v * 2.3 + 0.31), level(0)).a * 0.5 + noise.sample(smooth_repeat, float2(0.11, v * 0.7), level(0)).g * 0.5;
    float band = pow(0.5 + 0.5 * cos(2 * angle + 0.9 * sin(angle) + 1.1), 9.0) + (thrifty ? 0.0 : 0.45 * pow(0.5 + 0.5 * cos(3 * angle - 1.7), 22.0));
    float mirror = 0.20 + 1.30 * band; light *= mirror * (0.86 + 0.28 * lathe);
    float3 cool = float3(0.030, 0.020, 0.060) * (1 - saturate(band));      // the violet of the night in its dark places
    return gild(light, f) + cool * 0.5 + mix(float3(1.0, 0.66, 0.50) * f.colours[2].rgb, f.colours[4].rgb, smoothstep(0.20, 0.85, shine)) * shine * (0.75 + 0.5 * lathe);
}

/// Small jewels: polished drops that the lamp shines through, so the side away from it glows.
inline float3 gem(float3 n, float3 to, float lamp, int look, constant Frame &f) {
    float rim = 1 + n.z, day = saturate(dot(n, to) * 0.7 + 0.3), window = saturate(dot(n, KEY) * 0.75 + 0.25), shine = saturate(dot(n, normalize(KEY + float3(0, 0, -1))));
    float3 c = jewel(look, f), white = f.colours[4].rgb, sheen = film(-n.z, 0.42 + 0.25 * n.y);
    float through = pow(saturate(0.5 - 0.62 * dot(n.xy, normalize(to.xy + 1e-4))), 2.0);
    float3 body = look == 7 ? white * mix(float3(1), sheen * 1.6, 0.45 * rim) * (day * day * lamp + window * window * 0.6 + 0.05)
                            : c * (0.10 + 0.30 * day * lamp + 0.95 * through * lamp + 0.14 * window) + sheen * (look == 2 ? 0.40 : 0.07) * (0.3 + rim) * (0.3 + lamp);
    return body + white * (pow(shine, 110) * 1.8 + pow(shine, 12) * 0.05);
}

/// The large jewel: stone with depth. The lamp lights it, its light sinks in and changes colour before it dies on the far side.
inline float3 stone(float3 n, float3 at, thread const Works &k, thread const Planet &g, constant Frame &f, texture2d<float> noise) {
    float3 to = normalize(k.centre - at), white = f.colours[4].rgb, own = g.look == 2 ? float3(0.05, 0.10, 0.20) : g.colour; float facing_ = dot(n, to);
    float3 m = float3(n.x * 0.94 + n.y * 0.34, n.y * 0.94 - n.x * 0.34, n.z);
    float2 q = float2(atan2(m.x, -m.z) * 0.15 + g.turned, m.y * 0.22 + 0.13 * g.look);
    float bend = k.thrifty ? 0.0 : noise.sample(smooth_repeat, q * float2(0.8, 1.6), level(0)).r;
    float2 w = q + float2(bend * 0.20, bend * 0.34);
    float4 tap = noise.sample(smooth_repeat, w * float2(1.1, 2.2), level(0));
    float cloud_ = tap.r, vein = k.thrifty ? tap.g : noise.sample(smooth_repeat, w * float2(1.9, 2.7) + 0.4, level(0)).g;
    float day = smoothstep(-0.18, 0.95, facing_), dusk = smoothstep(-0.55, 0.15, facing_) * smoothstep(0.55, -0.05, facing_), rim = 1 + n.z;
    float opal = g.look == 2 ? 1.0 : 0.0, milky = g.look == 5 ? 1.0 : 0.0;
    float3 deep = own * own * 0.55 + own * 0.12, light_ = mix(own * 1.1, white, (0.10 + 0.22 * milky) * (1 - opal));
    float3 body = mix(deep, light_, smoothstep(0.30, 0.78, cloud_)) * day * day * 0.95 * k.breath + own * own * dusk * 0.42 * k.breath;
    body = mix(body, gild(0.15 + 1.5 * day, f), smoothstep(0.80, 0.90, vein) * (g.look == 5 || g.look == 2 ? 0.0 : 0.70) * smoothstep(-0.2, 0.3, facing_));
    if (opal + milky > 0) {
        // The fire of an opal: crisp Voronoi flakes at full quality; fast cell texture at q 0.4.
        if (!k.thrifty) {
            float2 c = q * float2(21.0, 18.9) + bend * 1.6 - n.xy * 0.4, i = floor(c), r = c - i; float first = 9, second = 9; float2 who = 0;
            for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) { float2 o = float2(x, y), h = hash22(i + o); float d = length_squared(o + h - r); if (d < first) { second = first; first = d; who = h; } else second = min(second, d); }
            float flash = pow(0.5 + 0.5 * cos(TURN * (who.x * 3 + g.turned * 9 + 0.5 * n.x - 0.4 * n.y)), 5.0), soft = smoothstep(0.02, 0.26, sqrt(second) - sqrt(first));
            float hue = who.y < 0.72 ? mix(0.34, 0.54, who.y / 0.72) : who.y < 0.86 ? 0.24 : 0.90;
            body += hues(hue) * flash * soft * day * (1.25 * opal + 0.20 * milky) * k.breath;
        } else {
            float4 cell = noise.sample(smooth_repeat, q * 4.6 + float2(g.turned, -n.y * 0.35 + slow(f, 7) / TURN), level(0));
            float flash2 = smoothstep(0.30, 0.72, 1.0 - cell.b) * (0.35 + 0.65 * smoothstep(0.25, 0.75, cell.a));
            body += hues(mix(0.34, 0.56, cell.r)) * flash2 * day * (0.95 * opal + 0.16 * milky) * k.breath;
        }
    }
    if (!k.thrifty) body += film(saturate(-n.z), 0.45 + 0.2 * n.y) * rim * rim * (0.04 + 0.42 * day);
    float shine = saturate(dot(n, normalize(to + float3(0, 0, -1)))); return body + white * (pow(shine, 420) * 1.1 + pow(shine, 26) * 0.09);
}

// MARK: - Orbits

/// A circle in space is an ellipse on the picture, g(p) = 0. Its slope and its bend give the distance in one step, even when it's seen from the edge.
struct Seen { float away, steep, lz, dz; float2 slope, q, qx, qy; bool inside; };
inline Seen seen(float2 p, float3 centre, thread const Ring &r) {
    Seen s; float3 o = -centre - r.a * r.shift, ray = float3(p, LENS); float rr = r.radius * r.radius; float2 l = float2(dot(o, r.a), dot(o, r.across)), d = float2(dot(ray, r.a), dot(ray, r.across)); s.lz = dot(o, r.n); s.dz = dot(ray, r.n);
    s.q = l * s.dz - d * s.lz; s.qx = l * r.n.x - float2(r.a.x, r.across.x) * s.lz; s.qy = l * r.n.y - float2(r.a.y, r.across.y) * s.lz;
    float g = dot(s.q, s.q) - rr * s.dz * s.dz; s.slope = 2 * float2(dot(s.q, s.qx) - rr * s.dz * r.n.x, dot(s.q, s.qy) - rr * s.dz * r.n.y);
    s.steep = length(s.slope) + 1e-7; float2 u = s.slope / s.steep, e = s.qx * u.x + s.qy * u.y; float ez = r.n.x * u.x + r.n.y * u.y, curve = dot(e, e) - rr * ez * ez;
    s.away = 2 * g / (s.steep + sqrt(max(0.0, s.steep * s.steep - 4 * curve * g))); s.inside = g < 0; return s;
}
inline float teeth(float x, float foot) { return saturate(0.5 + (0.25 - abs(fract(x + 0.5) - 0.5)) / max(foot, 0.10)); }

/// The metal of a flat ring at one place. v runs from -1 inside to 1 outside.
inline float4 band(Kind kind, bool heavy, float away, float wide, float blur, float pixel, float angle, float turned, float turning, float step_, float light, float shine, float glaze, float open, float hue, bool thrifty, constant Frame &f, texture2d<float> noise) {
    float v = away / wide, n = kind == gear ? (heavy ? 72 : 96) : heavy ? 144 : 180, x = angle / TURN * n + (kind == gear ? turned / TURN * n : 0);
    float foot = turning * pixel * n / TURN, clear_ = smoothstep(0.70, 0.28, foot) * open, line = abs(fract(x + 0.5) - 0.5);
    float3 metal = heavy ? brass(angle, v * 0.5, light, shine, f, noise, thrifty) : gild(light, f) + f.colours[3].rgb * shine;
    float bevel = max(blur / wide, 0.05), lip = smoothstep(bevel * 2, 0.0, abs(abs(v) - 0.93)), lit_ = 0.6 + 0.9 * smoothstep(-0.3, 0.9, v * 0.5 + shine);
    if (kind == gear) {
        float tooth = mix(0.5, teeth(x, foot), clear_), outer = heavy ? mix(0.45, 1.0, tooth) : mix(0.25, 1.0, tooth), a = cover(abs(away), wide * (away > 0 ? outer : 0.8), blur);
        float groove = smoothstep(bevel * 1.6, 0.0, abs(v - (heavy ? 0.30 : 0.16))) + smoothstep(bevel * 1.6, 0.0, abs(v + 0.66));
        return float4(metal * (heavy ? 0.85 - 0.6 * saturate(groove) + 0.7 * smoothstep(bevel * 2, 0.0, abs(v - outer + bevel)) : 0.45 + 0.8 * groove), a);
    }
    // Enamel between two gilt rims, with the marks laid in gold. Waves turned into the metal shimmer through it in the colours of a peacock.
    float hair = max(pixel * 0.55, heavy ? wide * 0.10 : 0.0009), rims = cover(abs(abs(away) - wide * (heavy ? 0.90 : 1.0)), hair, blur) + cover(abs(away + wide * 0.58), max(pixel * 0.5, hair * 0.3), blur) * 0.7;
    float body = cover(abs(away), wide, blur) * open;
    if (thrifty) {
        float3 enamel = f.colours[1].rgb * (light * 0.18 + glaze * 0.35);
        return float4(mix(enamel, metal * 1.25 * lit_, saturate(rims)), max(body * 0.94, saturate(rims)));
    }
    float five = abs(fract(x / 6 + 0.5) - 0.5) * 6, twelve = abs(fract(x / 12 + 0.5) - 0.5) * 12, reach = twelve < 0.5 ? 0.10 : five < 0.5 ? -0.02 : -0.26;
    float mark = mix(0.16, saturate(0.5 + ((five < 0.5 ? 0.13 : 0.07) - line) / max(foot, 0.02)), clear_) * step(v, reach) * step(-0.58, v);
    if (twelve < 0.5) mark = max(mark, soft_step((wide * 0.17 - length(float2(line * TURN / n / step_, away - wide * 0.45))) / pixel) * clear_);
    float cut = mix(1.0, 0.45 + 1.5 * smoothstep(-0.12, 0.12, fract(x + 0.5) - 0.5), smoothstep(0.10, 0.03, foot));
    float gilt = saturate(rims + mark * body);
    float waves = 0.5 + 0.5 * cos((x * 0.5 + 0.42 * sin(v * 6.5)) * TURN); waves = mix(0.45, waves * waves, smoothstep(0.5, 0.15, foot));
    float3 peacock = mix(f.colours[1].rgb * 0.8, hues(0.37 + 0.09 * sin(TURN * hue) + 0.05 * v + 0.06 * waves), 0.55);
    float3 enamel = peacock * (light * 0.16 * (0.5 + waves) + glaze * (0.10 + 0.55 * waves)) + f.colours[4].rgb * pow(glaze, 5.0) * 0.10;
    return float4(mix(enamel, metal * mix(1.25 * lit_, 1.35 * cut, mark), gilt) + metal * lip * 0.25, max(body * 0.94, saturate(rims)));
}

/// The whole clockwork. nearer: only what passes in front of the dancer.
inline float4 clockwork(float2 p, float pixel, bool nearer, thread const Works &now, thread const Planet &g, float4 under, float under_z, constant Frame &f, texture2d<float> noise) {
    float4 sum = under; float nearest = under.a > 0 ? under_z : 1e3; Works k = now; float2 to_ = p - k.light; float from = length(to_); k.breath = arrives(now, from); k.meet = meets(now, from);
    if (!nearer) {
        // The large jewel hangs among the rings.
        float size = g.radius * LENS / g.at.z; float2 u = (p - g.at.xy * LENS / g.at.z) / size; float far = length(u);
        if (far < 1.02) {
            float m = min(far * far, 0.9995), deep = sqrt(1 - m), a = soft_step((1 - far) * size / (pixel * 1.3)) * smoothstep(0.2, 1.2, f.time.y);
            lay(sum, nearest, float4(stone(float3(u * min(1.0, 0.9997 / max(far, 1e-4)), -deep), g.at, k, g, f, noise) * a, a), g.at.z - g.radius * deep);
        }
    }
    Stand s = stand(k, f); float3 ray = float3(p, LENS);
    // Which orbits can touch this pixel? One look at the plane they share says how far out it lies, and in which direction from the lamp.
    float2 slant = float2(dot(ray, s.x), dot(ray, s.y)) / dot(ray, s.z), lies_ = slant * dot(k.centre, s.z) - float2(dot(k.centre, s.x), dot(k.centre, s.y)); float out_ = length(lies_); float2 aims = lies_ / max(out_, 1e-4); float tips = dot(slant, aims);
    uint hits = 0;
    if (nearer) hits = 1u << 5;
    else if (s.flower) { if (under.a < 0.995) { for (int i = 2; i < ORBITS; i++) if (from < (i == 2 ? 0.80 : 0.50) && (from < 0.12 || dot(aims, normalize(float2(opens[i].a[0], opens[i].a[1]))) > (i == 2 ? 0.20 : 0.50))) hits |= 1u << i; } }
    else if (k.held > 0) { if (k.held < 0.98 || abs(to_.x * -0.7578 + to_.y * 0.6524) < 0.045) hits = 0xffu; }
    else for (int i = 0; i < 6; i++) {
        constant Orbit &made = orbits[i]; if ((made.joins > 0 && k.level < made.joins - 0.05)) continue;
        // A ring that leans stands above the plane here and below it there, which moves it in or out on the picture.
        float high = dot(aims, float2(rests[i].a[2], rests[i].across[2]));
        if (i == 0 ? from < 0.085 : abs(out_ - made.radius * (1 - high * tips)) < made.radius * (0.03 + 0.9 * high * high * (1 + dot(slant, slant))) + max(made.largest * 2.2, made.width + made.deep * 1.9) + 0.008) hits |= 1u << i;
    }
    float3 h = normalize(KEY - normalize(ray));
    while (hits) {
        int i = ctz(hits); hits &= hits - 1; Orbit made = orbits[i]; Ring r = ring(i, k, s, f); if (r.there <= 0 || r.radius < 0.004) continue;
        Seen c = seen(p, k.centre, r); if (!(r.petal > 0 && c.inside) && abs(c.away) > max(made.width * 1.6 + made.deep * 1.5, made.largest * 1.04) * LENS / (k.centre.z - r.radius) + 0.002) continue;
        float open = 1 - k.held, z = clamp(-c.lz * LENS / c.dz, k.centre.z - r.radius * 1.9, k.centre.z + r.radius * 1.9), turned = spin(i, k) + r.zero; bool heavy = made.deep > 0 && r.petal <= 0;
        float2 at = normalize(c.q) * sign(c.dz); float angle = atan2(at.y, at.x), shade = 1, trail = 0; float3 pool = 0;
        // Its jewels. Seen from above only the nearest one can be here, on the string or on a petal all of them.
        bool some = r.petal > 0 || k.held > 0.3; float share = TURN / max(1, made.pearls);
        int pearl_count = (k.thrifty && r.petal > 0) ? 0 : (some ? made.pearls : min(made.pearls, 1));
        for (int n = 0; n < pearl_count; n++) {
            int j = some ? n : int(floor((angle - turned) / share + 0.5)); j = ((j % made.pearls) + made.pearls) % made.pearls;
            float2 one = pearls[made.first + j]; if (!some) { float off = (angle - turned) / share; if (abs(off - floor(off + 0.5)) * share * r.radius > one.x * 6.5) break; }
            float place = kepler(turned + share * j, r.petal); int look = int(one.y);
            float3 rel = r.a * (r.shift + r.radius * cos(place)) + r.across * (r.squeeze * r.radius * (r.petal > 0 ? sign(sin(place)) * leaf(cos(place), i) : sin(place))) + r.n * (made.kind == wire || r.petal > 0 ? 0.0 : one.x * 0.9 * open), where = k.centre + rel; float far_ = length(rel), lamp = k.breath / (0.35 + 2.0 * far_ * far_); float3 to = -rel / far_;
            one.x = r.petal > 0 ? min(one.x, 0.0115) : one.x * mix(1.0, min(1.0, 0.45 * where.z), k.held);
            float size = one.x * LENS / where.z, blur = max(pixel, focus(where.z) * open); float2 u = (p - where.xy * LENS / where.z) / size; float far = length(u);
            // It throws its shadow and, in the middle of it, a spot of its own colour, away from the lamp.
            if (some) trail = max(trail, exp(-TURN * fract((place - angle) / TURN) * 1.6));
            if (far < 4.5) {
                float2 fall = u + normalize(to.xy + 1e-4) * 1.5; float f2 = dot(fall, fall);
                if (f2 < 9.0) { shade = min(shade, mix(0.30, 1.0, smoothstep(0.4, 1.9, sqrt(f2)))); pool += jewel(look, f) * exp(-f2 * 0.42) * (1.1 + 1.2 * k.meet); }
            }
            float show = smoothstep(0.0, 0.3, f.time.y - 0.4 - 0.08 * i) * (r.petal <= 0 ? smoothstep(made.joins > 0 ? 0.55 : 0.15, 1.0, r.there) : 1.0) * (nearer ? smoothstep(LENS + 0.04, LENS - 0.06, where.z) * open : 1.0);
            if (far > 1 + blur / size) continue;
            float m = min(far * far, 0.995), deep = sqrt(1 - m), a = soft_step((1 - far) * size / blur) * show;
            lay(sum, nearest, float4(gem(float3(u * min(1.0, 0.9975 / max(far, 1e-4)), -deep), to, lamp, look, f) * (1 + 0.35 * k.meet) * a, a), where.z - one.x * deep);
        }
        if (!some && made.kind == wire) trail = exp(-fract((turned - angle) / share) * share * 2.6);
        float across = dot(at.x * r.across * r.squeeze - at.y * r.a, h), lies = saturate(1 - across * across);
        if (r.petal > 0) {
            // A petal of enamel, as in an old brooch. The light of the lamp goes through it: honey at the foot, deeper the further it has to go, nearly dark at the rim.
            // Neighbours share a hue, a gold vein branches in the glaze, and what's near has the heavier wire and falls out of focus.
            float2 at_ = c.q / (c.dz * r.radius); float x = at_.x, y = abs(at_.y), half_ = leaf(x, i), scale = r.radius * sqrt(r.squeeze) * LENS / z, slope = 1.24 * abs(x) * sqrt(r.squeeze) / max(0.25, sqrt(max(0.0, 1 - x * x)));
            float off = (y - half_) * scale / sqrt(1 + slope * slope), near_ = saturate((1.93 - z) / 0.36), blur_ = max(pixel, 0.016 * near_ * near_), weight = 0.0011 + 0.0030 * near_, inner = smoothstep(0.022, 0.06, from);
            if (abs(x) > 1 || off > weight + blur_) continue;
            constexpr int glasses[ORBITS + 1] = { 0, 0, 0, 4, 1, 3, 6, 0, 0 }; constexpr float hues_[ORBITS + 1] = { 0, 0, 0.02, 0.98, 0.50, 0.40, 0.31, 0.16, 0.02 };
            float3 first_ = i == 3 ? jewel(4, f) : mix(hues(hues_[i]), jewel(glasses[i], f), i == 4 || i == 7 ? 0.0 : 0.6), second_ = i == 3 ? jewel(0, f) : i == 2 ? jewel(4, f) : hues(hues_[i + 1]);
            float rim_ = saturate(y / max(half_, 0.05)), edge_ = cover(abs(off), weight, blur_), body = soft_step(-off / blur_);
            float mottle = k.thrifty ? 0.5 : noise.sample(smooth_repeat, at_ * float2(0.16, 0.10) + 0.21 * i, level(0)).r;
            float3 glass = mix(first_, second_, smoothstep(0.12, 0.88, 0.5 + 0.5 * at_.y + 0.5 * (mottle - 0.5)));
            float deep = 0.30 + 1.75 * smoothstep(0.02, 0.24, from) + 1.5 * rim_ * rim_ * rim_ + 1.1 * (mottle - 0.5);
            float3 lit_ = (k.thrifty ? mix(glass, glass * glass, saturate(deep * 0.45)) : pow(max(glass, 0.02), max(0.1, deep))) * mix(f.colours[4].rgb, f.colours[3].rgb, saturate(from * 8)) * (0.30 + 1.35 * exp(-from * 9.0)) * (1 - 0.55 * rim_ * rim_ * rim_ * rim_) * k.breath;
            float vein = cover(y * scale, 0.0016 * (1.05 - 0.9 * (0.5 + 0.5 * x)), blur_);
            if (!k.thrifty) {
                // It's curved and glazed, so the window runs along one side of it, and where we look along it, it shimmers.
                float3 turned_ = normalize(-r.n + 0.50 * at_.y * normalize(r.across) + 0.30 * x * r.a), see = normalize(ray); float grazing = 1 - saturate(-dot(turned_, see)), gloss = saturate(dot(turned_, h));
                lit_ += f.colours[4].rgb * (pow(gloss, 70) * 0.55 + pow(gloss, 9) * 0.045) + film(1 - grazing, 0.30 + 0.5 * mottle) * grazing * grazing * 0.22 * k.breath;
                float run = x * 3.4 - y * 1.9 + 0.9 * (mottle - 0.5) + (at_.y > 0 ? 0.42 : 0.0), side = abs(fract(run) - 0.5) / length(float2(3.4 / r.radius, 1.9 / (r.radius * sqrt(r.squeeze)))) * LENS / z, foot_ = smoothstep(-0.85, -0.35, x);
                vein = max(vein, cover(side, 0.0010 * (1 - rim_), blur_) * smoothstep(1.0, 0.55, rim_) * foot_ * smoothstep(1.0, 0.5, x));
            }
            float along_ = 2.6 * x + i;
            float3 gold = gild(0.30 + 0.95 * k.breath * pow(0.5 + 0.5 * cos(along_ + (at_.y > 0 ? 0.0 : 2.0)), 3.0), f) + f.colours[3].rgb * (0.9 * pow(lies, 20) + 0.45 * trail);
            float a = max(body * mix(0.84, 0.94, near_), edge_) * inner; lay(sum, nearest, float4(mix(mix(lit_, gild(0.35 + 0.8 * exp(-from * 5) * k.breath, f), vein * 0.8), gold, edge_) * a, a), z); continue;
        }
        bool thin = made.kind == wire; float facing_ = made.width * LENS / z, wide = thin ? mix(facing_, 0.0005, k.held) : max(min(facing_, made.width * 2 * r.radius * c.dz * c.dz / c.steep) * open, 0.0005), blur = max(pixel, focus(z) * open);
        if (abs(c.away) > (thin ? wide * 2.6 : wide * 1.04 + made.deep * 0.95 * LENS / z) + blur + 0.0005) continue;
        // Turned metal shines where its thread lies across the light. The far half shows us the side the lamp shines on.
        float shine = pow(lies, heavy ? 14 : 36) * open * (0.65 + 0.5 * f.sound.z), dark = (nearer || k.thrifty) ? 1 : eclipse(float3(p, LENS) * (z / LENS), k, g), lamp = mix(0.22, 1.0, 0.5 + 0.5 * at.y) * k.breath / (0.40 + 1.5 * r.radius * r.radius) * dark, light = 0.13 + 0.60 * lamp;
        float2 swing = float2(c.q.x * c.qx.y - c.q.y * c.qx.x, c.q.x * c.qy.y - c.q.y * c.qy.x) / dot(c.q, c.q); float turning = length(swing), step_ = max(abs(c.slope.x * swing.y - c.slope.y * swing.x) / c.steep, 1e-3); float4 paint = 0;
        if (thin) {
            trail *= open; float3 gold = gild(light, f) + f.colours[3].rgb * (shine * mix(0.35, 1.0, dark) + 0.80 * k.held) + pool * 0.8;
            // A hair of gold, and light that every jewel draws behind it. It cools down through rose to violet.
            paint.a = cover(abs(c.away), max(wide * (1 + 1.5 * trail), 0.0006), blur);
            gold += mix(float3(0.42, 0.16, 0.85), mix(float3(1.0, 0.42, 0.36), f.colours[4].rgb, smoothstep(0.35, 0.95, trail)), smoothstep(0.04, 0.40, trail)) * smoothstep(0.02, 0.8, trail) * 0.75;
            paint.rgb = gold;
        } else {
            if (heavy && open > 0.02 && !k.thrifty) {
                // Its thickness: the same ring a little deeper, and everything that lies between the two.
                float2 deeper = -(r.n.xy - p / LENS * r.n.z) * made.deep * LENS / z * open; float other = seen(p - deeper, k.centre, r).away;
                float between = c.away * other < 0 ? 0 : min(abs(c.away), abs(other)), side = cover(between, wide * (made.kind == gear ? 0.86 : 1.0), blur);
                float sinks = saturate((abs(c.away) - wide * 0.8) / (abs(c.away - other) + 1e-4)), mirror = pow(0.5 + 0.5 * cos(2 * angle - 0.6), 5.0);
                paint = float4(gild((0.035 + (0.16 + 0.75 * mirror) * lamp + 0.45 * shine) * (1.15 - 0.95 * sinks), f) + float3(0.010, 0.008, 0.030) * sinks, side);
            }
            float4 top = band(made.kind, heavy, c.away, wide, blur, pixel, angle, turned, turning, step_, light, shine * mix(0.3, 1.0, dark), pow(lies, 6.0) * mix(0.3, 1.0, dark), open, 0.45 + 0.1 * at.y + 0.04 * k.bars, k.thrifty, f, noise);
            top.rgb = (top.rgb + pool * (0.35 + 0.5 * light)) * shade + f.colours[3].rgb * 0.8 * k.held;
            paint = float4(mix(paint.rgb, top.rgb, top.a), max(paint.a, top.a));
        }
        // It's drawn by a pen of light when it joins in, and goes the same way.
        if (r.there < 1) { float w = fract(angle / TURN + 0.13 * i); paint.a *= smoothstep(0.0, 0.004, r.there - w); paint.rgb += f.colours[3].rgb * (thin ? 2.4 : 0.4) * smoothstep(0.03, 0.0, r.there - w); }
        if (nearer) paint.a *= smoothstep(LENS + 0.04, LENS - 0.06, z) * open;
        lay(sum, nearest, float4(paint.rgb * paint.a, paint.a), k.held > 0.5 ? 50.0 : z);      // folded up, the jewels sit on the string
    }
    return sum;
}

// MARK: - Everybody who dances

struct Body { float2 middle, head, feet; float tall, swing, sure; };
inline int everybody(constant Frame &f) { return clamp(int(f.people.x + 0.5), f.dancer.w > 0 ? 1 : 0, 4); }
/// One of up to four people. The first is the one Juju dances with, and the only one whose hands we know this well.
inline Body somebody(int i, constant Frame &f) {
    Body b; constant float4 &at = i == 0 ? f.feet : f.steps[i]; b.feet = (at.xy + at.zw) * 0.5; b.swing = 0;
    if (i == 0) { float2 arms = f.hands[1].xy - f.hands[0].xy; b.middle = f.dancer.xy; b.head = f.head.xy; b.tall = f.dancer.z; b.sure = f.dancer.w; b.swing = clamp(arms.x * arms.y / (dot(arms, arms) + 0.02), -0.5, 0.5); return b; }
    b.head = f.heads[i].xy; b.middle = mix(b.feet, b.head, 0.60); b.tall = max(0.2, (b.head.y - b.feet.y) * 1.14); b.sure = f.heads[i].w; return b;
}
/// Calm pocket around every active face: 0 right behind a face, smoothly 1 away from it, so drop glare never blows out skin.
inline float face_calm(float2 p, constant Frame &f) {
    float calm = 1.0; int all = everybody(f);
    for (int i = 0; i < all; i++) {
        float4 hd = i == 0 ? float4(f.head.xyz, f.dancer.w) : f.heads[i];
        if (hd.w < 0.05 || hd.z < 0.005) continue;
        float d = length((p - hd.xy) / (hd.z * float2(1.15, 1.35)));
        calm *= mix(1.0, smoothstep(0.65, 2.55, d), hd.w);
    }
    return calm;
}

// MARK: - The dial they stand on

/// One Roman numeral, upright in a box from 0 to 1. Thick strokes fall to the right, thin ones rise, as with a broad pen.
inline float numeral(float2 q, int hour, float foot) {
    constexpr int word[12] = { 0x1, 0x11, 0x111, 0x1111, 0x2, 0x12, 0x112, 0x1112, 0x31, 0x3, 0x13, 0x113 };      // 1 is I, 2 is V, 3 is X, read from the right
    int w = word[hour]; float all = 0; for (int i = 0, u = w; i < 4; i++, u >>= 4) all += (u & 15) == 0 ? 0 : (u & 15) == 1 ? 0.30 : 0.62;
    float x = q.x + all / 2, d = 9;
    if (q.y < -0.1 || q.y > 1.1 || x < -0.1 || x > all + 0.1) return 0;
    for (int i = 0; i < 4; i++, w >>= 4) {
        int c = w & 15; if (c == 0) break; float wide = c == 1 ? 0.30 : 0.62, m = x - wide / 2; x -= wide;
        if (c == 1) d = min(d, abs(m) - 0.050);
        else { float s = c == 2 ? 0.23 * q.y : 0.23 * (2 * q.y - 1); d = min(d, min(abs(m + s) - 0.055, abs(m - s) - 0.022)); }
    }
    d = max(d, max(-q.y, q.y - 1)); float serif = max(min(abs(q.y - 0.02), abs(q.y - 0.98)) - 0.022, max(-(q.x + all / 2 - 0.02), q.x - all / 2 + 0.02));
    return saturate(0.5 - min(d, serif) / foot);
}

inline float4 dial(float2 p, float pixel, thread const Works &now, thread const Planet &g, constant Frame &f, texture2d<float> noise, thread float &deep) {
    // The floor goes through the feet and leans a little towards us. The eye turns around the dancer, so it never slides under them.
    constexpr float2 lean = float2(0.156, 0.988); float2 e = f.eye.xy; float3 way = float3(p - e, LENS), up = float3(0, lean.y, -lean.x);
    float down = dot(way, up), s = ((f.veil.w - e.y) * lean.y - LENS * lean.x) / min(down, -1e-4); float3 hit = float3(e, 0) + s * way - float3(0, f.veil.w, LENS);
    float2 w = float2(hit.x, dot(hit, float3(0, lean.x, lean.y))), wx = dfdx(w), wy = dfdy(w); deep = s * LENS; float r = length(w);
    if (down > -0.01 || r > 0.44) return 0;
    float2 o = w / max(r, 1e-4), t = float2(-o.y, o.x); float fr = length(float2(dot(wx, o), dot(wy, o))) + 1e-5, ft = length(float2(dot(wx, t), dot(wy, t))) + 1e-5;
    float close = saturate((LENS - deep) / 0.35), blur = max(1.5 * fr, 0.0018 + 0.0048 * close), beat = beats(f), x = fract(beat); Works k = now; k.breath = arrives(now, length(p - k.light)); k.meet = meets(now, length(p - k.light));

    // One tick on every beat, with the little bounce of an escapement. The hand goes round once a bar.
    float tick = ticks(f, 0.03), clock = atan2(w.x, w.y) / TURN, turned = fract(clock + fract(tick / 60)), hand = fract(beat / 4), behind = fract(hand - clock);
    float swept = exp(-behind * 7.0), wake = swept * (1 - k.held);

    // Light: the lamp from above, its mirror image in the glaze, and the jewels' own colours.
    float3 at = float3(p, LENS) * s, to = k.centre - (at - 0 * at), view = normalize(-way); float far = length(to); to /= far;
    float dark = k.thrifty ? 1.0 : eclipse(at, k, g), lamp = saturate(dot(up, to)) * k.breath / (0.30 + 1.1 * far * far) * dark;
    float dense = 36 * ft / (TURN * r + 1e-3) + 23 * abs(cos(r * 62)) * fr;
    float waves = k.thrifty ? 0.0 : cos(TURN * (turned * 36 + 0.37 * sin(r * 62))) * smoothstep(0.42, 0.16, dense) * smoothstep(0.05, 0.14, r);      // gone before a wave is two pixels wide
    float3 bump = k.thrifty ? up : normalize(up + 0.045 * waves * float3(t.x, t.y * lean.x, t.y * lean.y)); float shine = saturate(dot(bump, normalize(to + view)));

    float3 all; float body = 1, glow_ = 0; float3 spots = 0;
    float hour = turned * 12, near = floor(hour + 0.5);
    if (r < 0.2755) {
        float3 peacock = k.thrifty ? f.colours[1].rgb * 0.85 : mix(f.colours[1].rgb * 0.8, hues(0.52 - 0.95 * r + 0.05 * waves + 0.06 * sin(TURN * k.bars / 8) - 0.05 * o.x), 0.62);
        float3 c = peacock * (0.020 + 0.20 * lamp * (0.85 + 0.24 * waves) + 0.30 * wake * (0.8 + 0.2 * waves)) + f.colours[3].rgb * (pow(shine, 90) * 1.3 + pow(shine, 14) * 0.10) * dark * k.breath;
        // Spots of coloured light: the large jewel throws the biggest, three small ones wander.
        float net = k.thrifty ? 0.5 : smoothstep(0.32, 0.66, noise.sample(smooth_repeat, w * 2.3 + float2(slow(f, 9), slow(f, 7)) / TURN, level(0)).g * noise.sample(smooth_repeat, w * 2.9 - float2(slow(f, 6), slow(f, 11)) / TURN, level(0)).g);
        float2 big = w - float2(g.at.x * 0.55, 0.05); spots = g.colour * exp(-dot(big, big) * 48) * (0.22 + 0.9 * net) * 0.7;
        for (int i = 0; i < (k.thrifty ? 1 : 3); i++) {
            float a = TURN * (fract(k.bars / (2 + i % 3)) * (i & 1 ? -1 : 1) + i * 0.19); float2 to_ = w - float2(cos(a), sin(a)) * (0.13 + 0.055 * i);
            spots += jewel((i * 3 + 1) % 7, f) * exp(-dot(to_, to_) * 1100) * (0.30 + 0.7 * net);
        }
        // Gold laid into the glaze: numerals, minutes, circles.
        float light = 0.20 + 1.35 * lamp + 1.6 * wake, gilt = 0;
        float2 q = float2((hour - near) * TURN / 12 * r, r - 0.187) / 0.055;
        if (r > 0.185 && r < 0.245) gilt = numeral(q, (int(near) + 11) % 12, (max(ft, fr) * 0.9 + 0.0022 * close) / 0.055);
        float m = turned * 60, mark = abs(fract(m + 0.5) - 0.5) * TURN * r / 60, five = abs(fract(m / 5 + 0.5) - 0.5) * 5 < 0.5;
        if (r > 0.249 && r < 0.272) gilt = max(gilt, saturate(0.5 + ((five ? 0.0024 : 0.0010) - mark) / ft) * saturate(0.5 + (0.0105 - abs(r - 0.2605)) / fr));
        float circles = min(min(abs(r - 0.180), abs(r - 0.246)), min(abs(r - 0.275), abs(r - 0.060))); gilt = max(gilt, saturate(0.5 + (0.0011 - circles) / fr));
        float3 gold = gild(light, f) + f.colours[3].rgb * pow(shine, 18) * 0.7 * dark; c = mix(c, gold, gilt) + spots * (0.5 + 0.8 * gilt);

        // The hand, cut as the old masters did: thin, with a small moon near the tip. Its shadow runs along beside it.
        float2 points = float2(sin(hand * TURN), cos(hand * TURN)); for (int i = (k.thrifty ? 1 : 0); i < 2; i++) {
            float2 v = w + (i == 0 ? float2(0.006, 0.010) : float2(0)); float a = dot(v, points), b = abs(v.x * points.y - v.y * points.x), foot = length(float2(ft, fr)) * 0.75;
            float shape = max(b - mix(0.0052, 0.0014, saturate(a / 0.262)), max(-a - 0.045, a - 0.264)), moon = length(v - points * 0.205); shape = max(min(shape, moon - 0.0125), 0.0080 - moon);
            shape = min(shape, length(v + points * 0.045) - 0.011); float on = saturate(0.5 - shape / foot);
            c = i == 0 ? c * (1 - 0.65 * on) : mix(c, gild(0.55 + 1.1 * lamp, f) + f.colours[4].rgb * 0.35, on);
        }
        c = mix(c, brass(clock * TURN, r * 6, 0.10 + 1.1 * lamp, pow(shine, 10) * 0.8, f, noise, k.thrifty), saturate(0.5 + (0.030 - r) / fr));
        all = c; glow_ = gilt;
    } else {
        // The rim: heavy brass with twelve jewels set in it, teeth outside, and its thickness in front.
        float tooth = teeth(turned * 72, 72 * max(1.8 * ft, 0.40 * blur) / (TURN * r)), outer = mix(0.352, 0.374, tooth); body = saturate(0.5 + (outer - r) / blur);
        float2 lies = o; float thread_ = dot(normalize(float3(-lies.y, lies.x * lean.x, lies.x * lean.y)), normalize(KEY + view)), sheen = pow(saturate(1 - thread_ * thread_), 12);
        float3 metal = brass(clock * TURN, (r - 0.31) * 12, 0.07 + 0.72 * lamp + 0.30 * wake, sheen * 0.80 * mix(0.35, 1.0, dark), f, noise, k.thrifty);
        float step_ = min(abs(r - 0.283), abs(r - 0.343)); metal *= 0.62 + 0.38 * smoothstep(0.0, 0.004 + blur, step_); metal += f.colours[3].rgb * smoothstep(0.0025 + blur, 0.0, abs(r - 0.2795)) * (0.15 + 1.4 * lamp);
        float2 set = float2((hour - near) * TURN / 12 * r, r - 0.313); float gem_ = length(set) / 0.0135;
        if (gem_ < 1.6) {
            float glows = 0.25 + 2.2 * swept + 0.5 * k.meet; float3 own = jewel(int(near) % 7, f), n = float3(set / 0.0135, 0); float dome = sqrt(saturate(1 - gem_ * gem_));
            float3 cut = own * (0.10 + glows * (0.35 + 0.65 * dome)) + (k.thrifty ? float3(0) : film(dome, 0.5) * 0.10) + f.colours[4].rgb * smoothstep(0.36, 0.10, length(n.xy - float2(-0.3, 0.35))) * 0.8;
            metal = mix(metal + own * glows * 0.22 * exp(-(gem_ - 1) * 3), mix(metal * 0.35, cut, saturate(0.5 + (0.86 - gem_) * 0.0135 / blur)), saturate(0.5 + (1.0 - gem_) * 0.0135 / blur));
        }
        float2 big = w - float2(g.at.x * 0.55, 0.05); all = metal + g.colour * exp(-dot(big, big) * 30) * 0.10;
    }

    // What they throw on it: soft shadows under the feet, a long one away from the lamp.
    if (w.y < 0.09) {
        for (int i = 0; i < everybody(f); i++) {
            Body b = somebody(i, f); if (b.sure <= 0) continue; float4 step_ = i == 0 ? f.feet : f.steps[i];
            float2 l = (w - float2(step_.x, 0.004)) / float2(0.034, 0.026), n = (w - float2(step_.z, 0.004)) / float2(0.034, 0.026); float left = max(0.0, step_.y - 0.02 - f.veil.w), right = max(0.0, step_.w - 0.02 - f.veil.w);
            float under = max(exp(-dot(l, l)) / (1 + left * 40), exp(-dot(n, n)) / (1 + right * 40)), falls = w.y < 0.02 ? exp(-pow((w.x - b.middle.x * (1 + w.y)) / (0.050 - 0.10 * min(0.0, w.y)), 2.0)) * exp(w.y * 7) * 0.55 : 0;
            all *= (1 - 0.80 * under * b.sure) * (1 - falls * b.sure * smoothstep(0.02, -0.03, w.y));
        }
    }
    if (f.juju.z > 0) { float2 j = (p - f.juju.xy + float2(0, 0.44 * f.juju.z)) / (f.juju.z * float2(0.52, 0.13)); all *= 1 - 0.75 * exp(-dot(j, j)); }
    // The wave of the drop runs outwards through all hues, and every beat sends a small one.
    float wave = k.since < 4 ? exp(-pow((r - 0.20 * k.since) / 0.035, 2.0)) * (1 - k.since / 4) : 0, small = exp(-pow((r - 0.04 - 0.26 * x) / 0.014, 2.0)) * (1 - x) * f.mood.x * (1 - k.held);
    all += hues(0.40 - 0.42 * saturate(0.5 + (r - 0.20 * k.since) / 0.09)) * wave * (0.5 + 0.9 * glow_) + hues(0.02 + 0.36 * fract(r * 2.0 + 0.13 * floor(beat))) * small * (0.10 + 0.9 * glow_);

    // Its thickness, seen below the near edge.
    if (!k.thrifty && body < 1 && w.y < 0.1) {
        float3 low = float3(e, 0) + ((f.veil.w - 0.030 - e.y) * lean.y - LENS * lean.x) / min(down, -1e-4) * way - float3(0, f.veil.w - 0.030, LENS); float2 v = float2(low.x, dot(low, float3(0, lean.x, lean.y)));
        float wall = saturate(0.5 + (0.350 - length(v)) / blur), side = atan2(v.x, v.y); float low_ = saturate((length(v) - 0.300) / 0.05); float3 c_ = gild(0.030 + (0.05 + 0.55 * pow(saturate(0.5 + 0.5 * cos(side * 3 + 1.2)), 14.0)) * (0.35 + 0.65 * low_), f) * (0.6 + 0.4 * k.breath) + float3(0.006, 0.004, 0.014);
        float a = max(body, wall); return float4(mix(c_, all, body) * a, a);
    }
    return float4(all * body, body);
}

// MARK: - Behind the dancer

/// The light that streams off the lamp, as a sun's does when the moon is in front of it: fine threads, a few long ones, always on the move.
/// White gold close by, then rose, then violet.
inline float3 corona(float2 to, float reach, float3 rose, float3 violet, thread const Works &k, constant Frame &f, texture2d<float> noise) {
    float d = length(to); if (d > reach * 3.2) return 0;
    float a = atan2(to.y, to.x) / TURN, flow = slow(f, 11) / TURN;
    float w0 = noise.sample(smooth_repeat, float2(a * 3 + 0.13, 0.9 * d - flow), level(0)).r;
    float wide = k.thrifty ? w0 : (0.55 * w0 + 0.45 * noise.sample(smooth_repeat, float2(a * 2 + 0.61, 0.5 * d + flow), level(0)).r);
    float fine = noise.sample(smooth_repeat, float2(a * 5 + 0.5 * wide, 0.7 * d - flow * 2), level(0)).g;
    float hair = k.thrifty ? 0.0 : noise.sample(smooth_repeat, float2(a * 13 + 0.3 * wide, 0.35 * d - flow), level(0)).g;
    float ray = smoothstep(0.25, 0.75, wide), x = max(0.0, d - 0.026) / (reach * (0.50 + 0.65 * ray));
    float light = exp(-2.3 * x) * (0.42 + 0.42 * ray) * (0.30 + 0.65 * fine * fine + 1.15 * hair * hair * hair * smoothstep(0.03, 0.06, d));
    return mix(mix(f.colours[3].rgb, rose, smoothstep(0.25, 1.1, x)), violet * 1.5, smoothstep(0.8, 1.9, x)) * light * 1.55 * k.breath;
}
/// Stars as a sharp lens sees them: many faint ones, very few bright ones, no two of the same colour.
inline float3 dots(float2 q, float cells, float pixel, constant Frame &f) {
    q *= cells; float2 i = floor(q); float3 h = hash23(i + 17.0); if (h.z > 0.30) return 0;
    float d = length(fract(q) - 0.5 - (h.xy - 0.5) * 0.7) / cells / (pixel * 0.85), m = h.z / 0.30;
    return exp(-d * d) * (0.06 + 1.7 * m * m * m * m * m * m) * (0.75 + 0.25 * sin(slow(f, 90 + floor(h.x * 160)) + h.y * TURN)) * mix(f.colours[4].rgb, hues(h.y), 0.30) * min(1.0, 0.0010 / pixel);
}

float4 back(float2 p, constant Frame &f, texture2d<float> noise) {
    float pixel = max(abs(dfdy(p.y)), 1e-4);
    Works k = works(f); Planet g = planet(k, f); float2 e = turn(f.eye.z) * p, to = e - k.light; float d = length(to), floor_ = 1e3;
    float4 ground = dial(p, pixel, k, g, f, noise, floor_);
    float3 c = 0; float full = k.since < 7 ? 1 - ease(k.since - 6) : 0, ball = soft_step((0.029 - d) / pixel);
    if (ground.a < 0.995) {      // nobody sees the sky through the dial
        // The dark, and dust that takes the light of the lamp from white gold through rose and violet into blue.
        float2 far = layer(p, 40, f), band_ = turn(-SLANT) * far; float gas = cloud(band_ * float2(0.55, 1.1) + 0.3, noise, k.thrifty ? 1 : 2), key = f.mood.x + 0.10 * k.bars / 8;
        float river = exp(-pow((band_.y - 0.17 + 0.22 * (gas - 0.5)) * 2.6, 2.0)), dust = smoothstep(0.30, 0.95, gas);
        float3 violet = mix(float3(0.10, 0.20, 0.85), float3(0.50, 0.12, 0.90), smoothstep(0.35, 0.9, key)), rose = float3(1.0, 0.30, 0.38);
        c = f.colours[0].rgb * (0.10 + 0.40 * river) + mix(f.colours[1].rgb, violet, smoothstep(-0.45, 0.45, band_.x + 0.5 * (gas - 0.5))) * river * dust * dust * 0.12;
        c += dots(layer(p, 60, f), 46, pixel, f) * (0.12 + 1.9 * river * dust * dust) + (k.thrifty ? float3(0) : dots(layer(p, 12, f) + 3.7, 15, pixel * 1.1, f) * (0.10 + 1.2 * dust * river));
        float haze = 0.45 + 1.0 * gas; c += k.breath * haze * (f.colours[3].rgb * 0.30 * pow(1 + d * d * 190, -1.5) + rose * 0.036 * pow(1 + d * d * 52, -1.5) + violet * 0.030 * pow(1 + d * d * 15, -1.5));
        // Gold dust floats in that light and sparkles in the colours of the jewels as it turns. More of it when the music is full.
        if (!k.thrifty) {
            float lit_dust = glow(d, 0.42) * (0.35 + 0.65 * k.level) + 0.25 * river * dust;
            if (lit_dust > 0.04) { float2 spark = glint(layer(p, 5, f) + float2(0, -0.0035 * f.time.z), 54, 0.20, f.time.x * 0.16 + f.eye.x * 7, f); c += mix(f.colours[3].rgb, spark.y < 0.5 ? rose : violet * 1.6, 0.45 * smoothstep(0.05, 0.35, d)) * spark.x * lit_dust * lit_dust * smoothstep(0.30, 0.62, gas) * (3.2 + 1.1 * k.meet) * (1 - 0.8 * k.held); }
        }
        // At the drop the lamp pulls the string in, within a quarter of a beat.
        if (k.since < 0.4) { float left = 0.75 * (1 - ease(k.since / 0.4)); c += mix(f.colours[3].rgb, f.colours[4].rgb, 0.5) * cover(abs(dot(to, float2(-sin(SLANT), cos(SLANT)))), 0.0007 + 0.0016 * k.since, pixel) * smoothstep(left, left * 0.7, abs(dot(to, float2(cos(SLANT), sin(SLANT))))) * 1.6; }
        // The wave of the drop, as a ring of thin film that opens in the haze.
        if (k.since < 3) { float x = (d - 0.02 - 0.27 * k.since) / (0.011 + 0.016 * k.since); c += mix(f.colours[3].rgb, hues(0.16 - 0.14 * x), smoothstep(0.0, 1.2, abs(x))) * exp(-x * x) * 0.50 * (1 - k.since / 3) * gas * gas * 2.2; }

        // On the bar all jewels stand in one line through the lamp, and their light joins into one beam of many hues.
        if (k.rests) {
            float2 way_ = float2(cos(SLANT), sin(SLANT)); float on = dot(to, way_), off = dot(to, float2(-way_.y, way_.x)), run = abs(on), broad = 0.004 + 0.030 * run * (0.5 + 0.8 * k.meet), here = meets(k, run);
            float beam = exp(-pow(off / broad, 2.0)) * smoothstep(0.02, 0.07, run) * here * here;
            c += mix(f.colours[3].rgb * 0.95, hues(0.20 + 0.22 * off / broad), smoothstep(0.2, 1.1, abs(off) / broad) * smoothstep(0.04, 0.25, run)) * beam * (0.55 + 0.6 * gas) * (0.25 + 0.75 * smoothstep(0.2, 0.7, k.level)) / (1 + 2.5 * run);
            c += f.colours[3].rgb * cover(abs(off), 0.0004, pixel) * smoothstep(0.03, 0.06, run) * here * 0.9;
        }

        // The lamp: a ball of alabaster lit from inside, with a corona that swells on every bar and reaches further every four.
        // While the music holds its breath it goes dark like a sun in eclipse, and the drop brings it back with one bright point.
        c += corona(to, (0.050 + 0.008 * k.meet + 0.026 * k.chime * f.mood.x) * (1 - 0.35 * k.held), rose, violet, k, f, noise) * (1 - 0.70 * k.held);
        c += f.colours[3].rgb * exp(-max(0.0, d - 0.028) * 44) * 0.40 * k.breath * (1 - ball) * (1 - 0.7 * k.held);
        if (ball > 0.001) {
            float2 u = to / 0.029; float in = saturate(1 - dot(u, u)), high = sqrt(in);
            float vein = noise.sample(smooth_repeat, to * 2.1 + u * (1 - high) * 0.03 + 0.2 + slow(f, 2) / TURN, level(0)).g, mist = noise.sample(smooth_repeat, to * 4.3 + 0.6 - slow(f, 3) / TURN, level(0)).r;
            float3 warm = mix(f.colours[3].rgb * float3(1.0, 0.90, 0.76), f.colours[3].rgb, smoothstep(0.0, 0.40, high)); warm = mix(warm, f.colours[4].rgb, smoothstep(0.15, 0.85, high));
            float3 alabaster = warm * (0.86 + 0.46 * k.breath) * (0.86 + 0.28 * mist) * mix(float3(1), float3(0.92, 0.62, 0.36), smoothstep(0.56, 0.86, vein) * 0.75);
            c = mix(c, mix(alabaster, f.colours[0].rgb * 0.4, k.held * 0.94), ball);
        }
        float crown = exp(-abs(d - 0.0295) * 420) * k.held, point = k.since < 1.5 ? exp(-k.since * 3.2) : 0; float2 jewel_ = to - 0.029 * float2(0.62, 0.78);
        c += mix(f.colours[3].rgb, float3(1.0, 0.45, 0.42), 0.35) * crown * 0.9 + f.colours[4].rgb * (point * 1.4 * exp(-dot(jewel_, jewel_) * 5200) + point * 0.45 * exp(-abs(d - 0.0295) * 160));
    }
    float4 gold = clockwork(e, pixel, false, k, g, ground, floor_, f, noise); gold *= 1 - ball * full;
    float3 out_c = max(0.0, c * (1 - gold.a) + gold.rgb);
    // Soft peak compression right behind active faces so bright drop bloom never spills onto skin.
    float peak = max(out_c.r, max(out_c.g, out_c.b));
    if (peak > 0.58) { float calm = face_calm(p, f); out_c *= mix(0.58 / peak, 1.0, calm); }
    return float4(out_c, 1);
}

// MARK: - The dancer

struct Thread { float height, wide, flat_, lean, length_, width, turns, joins; };
constant int THREADS = 4;
constant Thread wound[THREADS] = {
    { 0.50, 0.36, 0.20,  0.40, 0.74, 0.00105, 0.50, 0.00 },
    { 0.64, 0.29, 0.30, -0.62, 0.50, 0.00050, -0.33, 0.00 },
    { 0.27, 0.31, 0.17, -0.20, 0.66, 0.00075, 0.25, 0.30 },
    { 0.42, 0.45, 0.14,  0.10, 0.30, 0.00045, 0.33, 0.50 },
};
/// Threads for one person, wound loosely round the body.
inline float4 threads_one(float2 p, float pixel, bool nearer, int who, thread const Body &body, int all, float t, float b_now, float wild, float level, bool thrifty, constant Frame &f) {
    float4 sum = 0;
    int count = (thrifty && nearer) || all > 2 ? 1 : (thrifty || all > 1) ? 2 : THREADS;
    for (int i = 0; i < count; i++) {
        Thread one = wound[(i + 2 * (who & 1)) % THREADS]; float there = one.joins == 0 || all > 1 ? 1 : smoothstep(one.joins - 0.05, one.joins + 0.05, level); if (there <= 0) continue;
        float h = one.height; float2 middle = h < 0.5 ? mix(body.feet, body.middle, h * 2) : mix(body.middle, body.head, h * 2 - 1);
        float a = body.tall * one.wide * (1 + 0.10 * f.mood.y * sin(TURN * t * 0.5 + i));
        if (abs(p.y - middle.y) > a * 0.85 + 0.016) continue;
        float b = a * one.flat_, lean = one.lean + 0.30 * wild * sin(TURN * fract(t * 0.25) + i * 1.9 + who) + body.swing * 0.5 * h;
        float2 q = turn(-lean) * (p - middle), e = q / float2(a, b); float m = max(length(e), 1e-3), away = m * (m - 1) / max(1e-4, length(e / float2(a, b)));
        if (abs(away) > 0.012) continue;
        float s = one.turns < 0 ? -1 : 1, x = fract((TURN * fract(t * one.turns) + i * 2.4 + who * 1.7 - atan2(e.y, e.x)) * s / TURN) / (one.length_ * there), near = 0.5 - 0.5 * e.y / m;
        if (x > 1) continue;
        float thin = pow(sin(3.1416 * pow(x, 0.7)), 0.6), run = (fract(b_now / (3 + i % 3) + 0.37 * i + 0.21 * who) * 1.3 - 0.15 - x) * one.length_, packet = exp(-run * run * 420) * (0.15 + 1.6 * f.sound.y);
        float line = cover(abs(away), one.width * thin * (0.55 + 0.75 * near) * (1 + 0.8 * packet), pixel) * smoothstep(0.0, 0.25, thin);
        float halo = thrifty ? 0.0 : exp(-abs(away) * 420) * packet * 0.35;
        float3 hue = thrifty ? f.colours[3].rgb : mix(f.colours[3].rgb, hues(0.02 + 0.09 * who + 0.36 * x + 0.03 * sin(TURN * t * 0.25 + i)), smoothstep(0.05, 0.7, x + 0.25 * who) * 0.8);
        float4 c = float4(mix(hue, f.colours[4].rgb, saturate(packet * 0.45)) * (line * (0.10 + 0.40 * near + 1.1 * packet) + halo), saturate(line * (0.45 + 0.55 * packet))) * body.sure;
        if (nearer) c *= smoothstep(0.42, 0.60, near);
        sum = c + sum * (1 - c.a);
    }
    return sum;
}
inline float4 threads(float2 p, float pixel, bool nearer, bool thrifty, constant Frame &f) {
    int all = everybody(f);
    float rx = all > 1 ? 0.38 : 0.48;
    int best_who = -1; float best_d2 = 1e9; Body best_b = {};
    for (int who = 0; who < all; who++) {
        Body body = somebody(who, f); float2 q = p - body.middle;
        if (body.sure <= 0 || abs(q.x) > rx * body.tall || abs(q.y) > 0.60 * body.tall) continue;
        float d2 = dot(q, q); if (d2 < best_d2) { best_d2 = d2; best_who = who; best_b = body; }
    }
    if (best_who < 0) return 0;
    float t = bars(f), b_now = beats(f), wild = (0.35 + 0.65 * f.mood.y) * (1 - f.mood.w), level = 0.92 * f.mood.x + 0.08 * f.sound.w;
    return threads_one(p, pixel, nearer, best_who, best_b, all, t, b_now, wild, level, thrifty, f);
}

/// Fast polyline distance for hand ink when thrifty or crowded (avoids cubic Newton solver & 15 per-segment divisions).
inline float3 fast_way(float2 p, constant Frame &f, int hand, float reach, int segs, int step) {
    constant float4 *at = f.trail + clamp(hand, 0, 7) * 16;
    float best = reach * reach, best_age = 0, best_spd = 0;
    float4 a = at[0];
    for (int i = step; i <= segs; i += step) {
        float4 b = at[i];
        if (a.z < 0 || b.z < 0) { a = b; continue; }
        if (a.w < 0.16 && b.w < 0.16) { a = b; continue; }
        float2 v = b.xy - a.xy, o = p - a.xy;
        float t = saturate(dot(o, v) / max(1e-7, dot(v, v)));
        float2 d = o - v * t; float d2 = dot(d, d);
        if (d2 < best) { best = d2; best_age = mix(a.z, b.z, t); best_spd = mix(a.w, b.w, t); }
        a = b;
    }
    return best < reach * reach ? float3(sqrt(best), best_age, best_spd) : float3(9, 0, 0);
}

/// What a hand writes in the air: hot white-gold at the nib, widening and dissolving into rose, violet and sapphire dust as it cools.
inline float3 gold_ink(float2 p, int hand, constant Frame &f, bool thrifty, bool crowded) {
    float reach = thrifty ? 0.022 : crowded ? 0.024 : 0.046;
    float4 box = f.reach[clamp(hand, 0, 7)];
    if (any(box != 0) && (box.z < box.x || any(p < box.xy - reach) || any(p > box.zw + reach))) return 0;
    if (f.trail[clamp(hand, 0, 7) * 16].z < 0) return 0;
    float3 w = (thrifty || crowded) ? fast_way(p, f, hand, reach, crowded ? 8 : 10, 2) : way(p, f, hand, reach);
    if (w.x > reach) return 0;
    float max_age = crowded ? 0.80 : 1.55;
    float age = saturate(w.y / max_age), fast = smoothstep(0.18, 1.10, w.z), left = 1 - age;
    if (fast * left <= 0) return 0;
    float own = 0.09 * (hand / 2);
    if (thrifty || crowded) {
        float thin = (0.0018 + 0.0065 * age) * (0.65 + 0.45 * fast), x = w.x / max(thin, f.view.y * 0.9);
        float c0 = w.x * 460.0, core = exp(-c0 * c0) * left * left * left;
        float light = (exp(-x * x) * (0.45 + 1.0 * left * left) + core * 1.7) * fast * left * left * smoothstep(reach, reach * 0.5, w.x);
        float3 hue = mix(f.colours[4].rgb, mix(f.colours[3].rgb, hues(0.04 + own + 0.34 * age), smoothstep(0.24, 0.72, age)), smoothstep(0.0, 0.35, age));
        return hue * light;
    }
    float3 hue = age < 0.28 ? mix(f.colours[4].rgb, f.colours[3].rgb, age / 0.28)
                            : mix(f.colours[3].rgb, hues(0.04 + own + 0.34 * age), smoothstep(0.24, 0.72, age + own * 0.5));
    float2 q = p + float2(0.008 * sin(w.y * 3.0 + p.y * 28.0), -0.026 * w.y) * age;
    float seed = hand * 7.3 + f.time.w * 40.0;
    float torn = noise2(q * 36.0 + seed) * 0.65 + noise2(q * 115.0 + seed * 2.7) * 0.35;
    float width = (0.0020 + 0.0115 * pow(age, 0.78)) * (0.65 + 0.50 * fast) * (0.55 + 0.90 * torn);
    float x = w.x / max(width, f.view.y * 0.9);
    float body = exp(-x * x) * smoothstep(age * 0.90 - 0.22, age * 0.90 + 0.14, torn + 0.14);
    float core = exp(-pow(w.x / 0.0020, 2.0)) * exp(-age * 3.6);
    float light = (body * (0.45 + 1.45 * exp(-age * 2.4)) + core * 2.3) * fast * smoothstep(0.0, 0.35, left)
                + exp(-w.x * mix(160.0, 65.0, age)) * 0.16 * fast * left * left;
    float2 cell = floor(q * 195.0), o = fract(q * 195.0) - 0.5; float3 h3 = hash23(cell + seed);
    float wide = exp(-pow(w.x / (0.006 + 0.024 * age), 2.0));
    float spark = step(0.80, h3.z) * smoothstep(0.42, 0.05, length(o - (h3.xy - 0.5) * 0.5)) * (0.5 + 0.5 * sin(w.y * (8.0 + 12.0 * h3.x) + h3.y * TURN));
    float edge_fade = smoothstep(reach, reach * 0.55, w.x);
    return (hue * light + mix(f.colours[4].rgb, hues(h3.x * 0.45 + 0.35), 0.45) * spark * wide * fast * smoothstep(0.04, 0.25, age) * smoothstep(0.0, 0.4, left) * 1.8) * edge_fade;
}

float4 aura(float d, float2 edge, float2 p, constant Frame &f, texture2d<float> noise) {
    float pixel = max(abs(dfdy(p.y)), 1e-4); if (d < -0.004 || f.dancer.w <= 0) return 0;
    bool thrifty = f.view.w < 0.5; int n_hands = hands(f); bool crowded = n_hands > 2;
    // One compact pass over active dancers for face calm, closest person, and threads.
    float4 all = 0;
    if (d < 0.28) {
        int all_people = everybody(f), best_who = -1, near_who = 0;
        float best_d2 = 1e9, near_d2 = 1e9, calm_head = 1.0, rx = all_people > 1 ? 0.38 : 0.48;
        Body best_b = {};
        for (int who = 0; who < all_people; who++) {
            Body body = somebody(who, f); if (body.sure <= 0) continue;
            float2 q = p - body.middle; float d2 = dot(q, q);
            if (d2 < near_d2) { near_d2 = d2; near_who = who; }
            if (abs(q.x) <= rx * body.tall && abs(q.y) <= 0.60 * body.tall && d2 < best_d2) { best_d2 = d2; best_who = who; best_b = body; }
            float4 hd = who == 0 ? float4(f.head.xyz, f.dancer.w) : f.heads[who];
            if (hd.w >= 0.05 && hd.z >= 0.005) calm_head *= mix(1.0, smoothstep(0.65, 2.55, length((p - hd.xy) / (hd.z * float2(1.15, 1.35)))), hd.w);
        }
        // The lamp on hair and shoulders. On the far side a second light, that goes through the jewels' hues as it runs along the body.
        if (d < (thrifty ? 0.060 : 0.11)) {
            float2 lamp = lifted(f.mood.z > 0 ? (1 - f.mood.z) * 8 : 99) * 0.79 - f.eye.xy * 0.8; float lit_ = facing(d, edge, p, lamp, f);
            float near = exp(-max(0.0, d) * 150), soft = exp(-max(0.0, d) * 48), calm = mix(0.45, 1.0, calm_head);
            float3 fill = thrifty ? f.colours[1].rgb * (0.18 * near + 0.04 * soft)
                                  : hues(0.31 + 0.09 * near_who + 0.11 * sin(TURN * (edge.y * 1.3 - edge.x * 0.8 + 0.09 * bars(f)))) * (0.20 * near + 0.045 * soft) * (0.6 + 0.4 * sin(TURN * (edge.y * 3.1 + edge.x * 1.7 - 0.5 * beats(f) / 4)));
            float3 c = mix(f.colours[3].rgb, f.colours[4].rgb, near) * lit_ * lit_ * (0.42 * near + 0.07 * soft) + fill * (1 - lit_) * (0.6 + 0.8 * f.sound.y);
            all = float4(c * calm, 0.3 * near * lit_ * calm);
        }
        if (best_who >= 0) {
            float t = bars(f), b_now = beats(f), wild = (0.35 + 0.65 * f.mood.y) * (1 - f.mood.w), level = 0.92 * f.mood.x + 0.08 * f.sound.w;
            float4 th = threads_one(p, pixel, false, best_who, best_b, all_people, t, b_now, wild, level, thrifty, f);
            all = th + all * (1 - th.a);
        }
    }
    for (int i = 0; i < n_hands; i++) all.rgb += gold_ink(p, i, f, thrifty, crowded);
    return max(0.0, all) * f.dancer.w * smoothstep(-0.004, 0.0, d);
}

// MARK: - In front

/// One heavy wheel right at the lens, out of focus, up in the corner. It comes in with the full orchestra, moves on by one tooth a beat,
/// and makes room when the dancer comes its way.
inline float4 wheel(float2 p, float2 e, thread const Works &k, constant Frame &f) {
    float there = smoothstep(0.55, 0.68, k.level) * smoothstep(0.5, 1.0, f.veil.x) * (1 - k.held) * smoothstep(0.5, 3.0, k.since); if (there <= 0) return 0;
    float right = f.dancer.x * f.dancer.w; for (int i = 1; i < everybody(f); i++) right = max(right, (f.heads[i].x - 0.05) * f.heads[i].w);
    float aside = 0.16 * (1 - there) + 0.7 * max(0.0, f.eye.x) + 0.2 * max(0.0, right); float3 centre = float3(0.285 + aside, 0.372 + 0.10 * (1 - there), 0.98) - float3(f.eye.xy, 0);
    float far = length(e - centre.xy * LENS / centre.z); if (far > 0.47 || far < 0.16) return 0;
    Ring r; r.radius = 0.200; r.shift = 0; r.n = normalize(float3(-0.28, -0.42, -0.86)); r.a = normalize(cross(float3(0, 1, 0), r.n)); r.across = cross(r.n, r.a);
    Seen s = seen(e, centre, r); if (abs(s.away) > 0.075) return 0;
    float z = -s.lz * LENS / s.dz; float2 at = normalize(s.q) * sign(s.dz); float angle = atan2(at.y, at.x), wide = 0.0235 * LENS / z, blur = 0.0062;
    float around = angle / TURN * 40 + ticks(f, 0.0), v = s.away / wide, across = dot(-at.y * r.a + at.x * r.across, normalize(KEY - normalize(float3(p, LENS)))), shine = pow(saturate(1 - across * across), 9);
    float a = cover(abs(s.away), wide * (s.away > 0 ? 0.72 : mix(0.66, 1.0, teeth(around, 0.30))), blur);
    float other = k.thrifty ? 0.0 : cover(abs(seen(e - float2(0.010, 0.014), centre, r).away), wide * 0.8, blur * 1.2);
    float to = length(p - k.light), lamp = arrives(k, to) * 0.5 / (0.6 + to * to * 9);
    float3 metal = gild((0.05 + 0.85 * lamp * smoothstep(-0.9, 0.9, -v)) * (0.75 + 0.5 * smoothstep(0.30, 0.0, abs(v + 0.40)) - 0.55 * smoothstep(0.24, 0.0, abs(v - 0.12))), f) + f.colours[3].rgb * float3(1.0, 0.80, 0.52) * (shine * 0.65 + 0.50 * lamp * pow(0.5 + 0.5 * cos(2 * angle + 1.9), 6.0)) + float3(0.05, 0.045, 0.16) * smoothstep(0.2, 1.0, v) * k.breath * 0.6;
    float all = max(a, other); return float4(mix(gild(0.035 + 0.10 * lamp, f), metal, a) * all, all);
}

float4 front(float2 p, constant Frame &f, texture2d<float> noise) {
    float pixel = max(abs(dfdy(p.y)), 1e-4); bool thrifty = f.view.w < 0.5;
    int all_people = everybody(f);
    // Quick check for corner wheel and closest dancer before running full clockwork setup.
    bool near_wheel = p.x > -0.15 && p.y > -0.10;
    float side = 0, low = 0, best_d2 = 1e9; int best_who = -1; Body best_b = {};
    float rx_scale = all_people > 1 ? 0.34 : 0.46;
    for (int who = 0; who < all_people; who++) {
        Body b = somebody(who, f); float2 q = p - b.middle; float reach = rx_scale * b.tall;
        if (b.sure <= 0 || abs(q.x) > reach || q.y > 0.16 || q.y < -0.75 * b.tall) continue;
        float here = smoothstep(reach, reach * 0.77, abs(q.x)) * smoothstep(0.16, 0.12, q.y) * b.sure;
        if (here > 0) {
            side = max(side, here); low = max(low, here * smoothstep(0.0, -0.08, q.y));
            float d2 = dot(q, q); if (d2 < best_d2) { best_d2 = d2; best_who = who; best_b = b; }
        }
    }
    if (!near_wheel && best_who < 0) return 0;
    Works k = works(f); float2 e = turn(f.eye.z) * p;
    float4 big = near_wheel ? wheel(p, e, k, f) : float4(0);
    if (big.a > 0.995 || best_who < 0) return max(0.0, big);
    // Then only what crosses the dancer: everywhere else the back already shows it. It passes behind Juju.
    float juju = f.juju.z > 0 ? smoothstep(0.58, 0.72, length((p - f.juju.xy) / f.juju.z * float2(0.86, 1.0))) : 1; if (juju <= 0) return max(0.0, big);
    float3 spots = 0; float4 line = 0;
    float veil_line = smoothstep(0.05, 0.4, f.veil.x);
    if (veil_line > 0) {
        float b_now = beats(f), wild = (0.35 + 0.65 * f.mood.y) * (1 - f.mood.w);
        line = threads_one(p, pixel, true, best_who, best_b, all_people, k.bars, b_now, wild, k.level, thrifty, f) * side * veil_line;
    }
    // Spots of the jewels' light wander over the clothes, never near the face.
    if (!thrifty) {
        float2 q = p - best_b.middle; int n_spots = all_people > 1 ? 1 : 3;
        for (int i = 0; i < n_spots; i++) {
            float2 at = q - float2(0.030 * sin(TURN * k.bars / (2 + i) + i * 2.0), 0.035 - 0.055 * i + 0.018 * cos(TURN * k.bars / (3 + i) + i));
            spots += jewel((i * 2 + best_who * 3) % 7, f) * exp(-dot(at, at) * 2600) * 0.16 * best_b.sure;
        }
    }
    float4 gold = 0; low *= smoothstep(0.45, 0.80, f.veil.x) * (k.rests ? 1.0 : 0.0);
    if (low > 0) { Planet g = {}; gold = clockwork(e, pixel, true, k, g, 0, 0, f, noise) * low; }
    return max(0.0, big + (1 - big.a) * (gold + line * (1 - gold.a) + float4(spots * k.breath * smoothstep(0.5, 1.0, f.veil.x), 0)) * juju);
}

} }
SPACE_WORLD(orrery)
