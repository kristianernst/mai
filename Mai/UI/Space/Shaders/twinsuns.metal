// name: Twin Suns
// for: reggae, latin, afrobeats, amapiano, dub
// colours: #06323D #EE6145 #FF9A3C #FFC660 #FFF2D0
// ground: none
// echoes: 0.3
#include "Space.h"

namespace space { namespace twinsuns {

// MARK: - The sky's clockwork

/// Rises and falls once a beat, on the "and" between two beats, where the guitar is. Starts and ends at 0. late is how many beats the light has been on its way.
inline float skank(constant Frame &f, float late = 0) { float a = fract(f.beat.x + 0.5 - late); return smoothstep(0.0, 0.2, a) * (1 - smoothstep(0.2, 1.0, a)); }
/// The light of the drop. u is 0 at the drop and 1 eight beats later.
inline float blaze(float u) { return (0.35 * smoothstep(0.0, 0.012, u) + 0.65 * smoothstep(0.03, 0.12, u)) * (1 - smoothstep(0.30, 0.95, u)); }

/// One of up to four people. 0 is the one Juju dances with.
struct Dancer { float2 head, middle; float4 feet; float tall, sure; };
inline int dancers(constant Frame &f) { return clamp(int(f.people.x + 0.5), 1, 4); }
inline Dancer dancer(int who, constant Frame &f) {
    if (who == 0) return { f.head.xy, f.dancer.xy, f.feet, f.dancer.z, f.dancer.w };
    float4 at = f.heads[who], feet = f.steps[who];
    return { at.xy, mix(at.xy, (feet.xy + feet.zw) * 0.5, 0.30), feet, max(0.2, at.y + at.z - min(feet.y, feet.w)), at.w };
}
/// The five colours of the world and four that come from them, so that they fit every cover: rose beside the coral, violet between coral and deep,
/// and two cool ones as the surprise, the turquoise of the plankton and the green of the flash.
struct Hues { float3 deep, coral, amber, gold, spark, rose, violet, sea, green; };

/// A colour turned around the wheel, with a lightness and a strength of its own.
inline float3 hue(float3 lab, float by, float light, float strong) { return max(0.0, from_lab(float3(light, turn(by) * lab.yz / max(0.02, length(lab.yz)) * strong))); }

inline Hues hues(constant Frame &f) {
    Hues h; h.deep = f.colours[0].rgb; h.amber = f.colours[2].rgb; h.gold = f.colours[3].rgb; h.spark = f.colours[4].rgb;
    float3 warm = to_lab(f.colours[1].rgb), cool = to_lab(h.deep);
    h.coral = f.colours[1].rgb; h.rose = hue(warm, -0.56, 0.70, 0.205); h.violet = hue(warm, -1.50, 0.53, 0.185);
    h.sea = hue(cool, -0.40, 0.84, 0.135); h.green = hue(cool, -1.08, 0.88, 0.200);
    return h;
}
inline Hues hues_aura(constant Frame &f) {
    Hues h; h.deep = f.colours[0].rgb; h.coral = f.colours[1].rgb; h.amber = f.colours[2].rgb; h.gold = f.colours[3].rgb; h.spark = f.colours[4].rgb;
    float3 warm = to_lab(h.coral), cool = to_lab(h.deep);
    h.rose = hue(warm, -0.56, 0.70, 0.205); h.violet = hue(warm, -1.50, 0.53, 0.185);
    h.sea = hue(cool, -0.40, 0.84, 0.135); h.green = 0;
    return h;
}

/// Soap film: rose, gold and turquoise run into each other through apricot, green and lilac.
inline float3 pearl(float x, thread const Hues &h) { float3 w = 0.5 + 0.5 * cos(6.28318 * (x + float3(0, 0.33, 0.67))); w *= w; return h.rose * w.x + h.gold * w.y + h.sea * w.z; }

struct Suns { float2 big, small, way; float R, r, liquid, lit, stay, pour, mixed, green, kindle; };

/// Where the two suns are. The gold one sets on the left, half in the sea. The rose one stands higher, on the right, so that the dancer is the third corner.
/// In a held breath the rose one swings behind the head. At the drop it flies on in an arc and falls into the gold one from above: first a narrow bridge,
/// light runs over it, then they are one. Over the second bar it is born again and flies back the same way.
inline Suns suns(constant Frame &f) {
    Suns s; float u = 1 - f.mood.z, dropped = step(0.0005, f.mood.z), off = skank(f), h = f.veil.z;
    s.lit = dropped * blaze(u);
    s.stay = 0.32 * smoothstep(0.55, 0.95, f.mood.x);   // a loud song keeps some of the drop's light on the water
    s.pour = dropped * smoothstep(0.040, 0.16, u) * (1 - smoothstep(0.22, 0.60, u));
    // The rose of the small one runs in veins through the gold. A loud song keeps a few of them.
    s.mixed = max(dropped * smoothstep(0.07, 0.20, u) * (1 - smoothstep(0.50, 0.98, u)), s.stay);
    // Where they melt it is hotter than anywhere else.
    s.kindle = dropped * smoothstep(0.044, 0.080, u) * (1 - smoothstep(0.26, 0.54, u));
    // The moment they become one, a green flash runs along the horizon.
    s.green = dropped * smoothstep(0.060, 0.076, u) * exp(-max(0.0, u - 0.076) * 13) * (1 - smoothstep(0.30, 0.42, u));
    s.R = 0.190 * (1 + 0.008 * off * f.sound.w + 0.04 * s.lit + dropped * 0.030 * sin(max(0.0, u - 0.12) * 42) * exp(-max(0.0, u - 0.12) * 15)); s.r = 0.040 * (1 + 0.03 * off * f.sound.w) * (1 - 0.95 * dropped * smoothstep(0.12, 0.22, u) * (1 - smoothstep(0.42, 0.58, u)));   // it dissolves, and grows again before it leaves
    s.big = float2(-0.5 * f.view.x + 0.062, h + 0.078);
    float2 rest = float2(0.5 * f.view.x - 0.072, h + 0.238) - s.big; float touch = 0.232;
    float there = mix(0.28 * f.mood.w, 1.0, dropped * smoothstep(0.0, 0.060, u)) * (1 - dropped * smoothstep(0.42, 0.92, u)), dives = dropped * smoothstep(0.050, 0.160, u) * (1 - dropped * smoothstep(0.42, 0.60, u));
    float turned = mix(atan2(rest.y, rest.x), 1.30, there), gap = mix(mix(length(rest), touch, there) + 0.56 * there * (1 - there), 0.050, dives);
    s.way = float2(cos(turned), sin(turned)); s.small = s.big + s.way * gap;
    // How far each of them reaches for the other: shortly before they touch, and wide once they are one.
    s.liquid = mix(1.15, 3.2, smoothstep(touch * 0.45, touch, gap));
    return s;
}

/// The air at a height above the horizon, without anything in it. Also what the sea reflects. A narrow fire, rose and violet above it, then a lot of dark.
inline float3 air(float e, float x, thread const Suns &s, thread const Hues &h) {
    float side = abs(x - s.big.x), low = e + 0.095 * smoothstep(0.05, 0.45, side) * (1 - 0.35 * s.lit) - 0.030 * s.lit;
    float3 c = mix(h.amber * 0.50 + h.coral * 0.10, h.coral * 0.44, smoothstep(0.0, 0.08, low));
    float warm = max(s.lit, 0.45 * s.stay);   // at the drop orange climbs up into the violet, while the upper vault stays deep twilight
    c = mix(c, mix(h.rose * 0.27 + h.coral * 0.05, h.amber * 0.48 + h.coral * 0.10, warm * 0.85), smoothstep(0.05, 0.14, low));
    c = mix(c, mix(h.violet * 0.42, h.coral * 0.30 + h.amber * 0.10 + h.violet * 0.18, warm * 0.72), smoothstep(0.11, 0.23, low));
    c = mix(c, h.violet * 0.05 + h.deep * 2.0, smoothstep(0.19, 0.33, low));
    return mix(c, h.deep * 0.66, smoothstep(0.33, 0.66, low));
}

/// How much of a small piece of far water flashes back a sun, when a share of its waves stands right: many thin dashes, dense in the middle.
inline float dashes(float x, float v, float share, float t, int layers, texture2d<float> noise) {
    float sum = 0;
    for (int i = 0; i < layers; i++) {
        float rows = i == 0 ? 9.0 : 13.0, speed = i == 0 ? 0.55 : 0.8;
        float l = log(v + 0.010) * rows - t * speed + i * 31.7, row = floor(l), part = fract(l);
        float at = exp((row + 0.5 + t * speed - i * 31.7) / rows), width = 0.0035 + 0.17 * at;
        float n = noise.sample(smooth_repeat, float2(x / width + hash11(row + 40.0 * i) * 512 + t * (hash11(row + 9) - 0.5) * 1.6, row + 0.5) / 512).a;
        float on = smoothstep(1 - share, 1 - share + 0.35, n);
        float thin = part * 2 - 1; thin = 1 - thin * thin;
        sum += on * thin * thin;
    }
    return sum * (layers > 1 ? 0.72 : 1.1);
}

/// Light and shade on the walls of craters, about -1…1. Many small ones, very few large ones. l is where the light comes from.
inline float craters(float2 p, float2 l, float share) {
    float2 i = floor(p), q = fract(p) - 0.5; float3 h = hash23(i + 5.0);
    if (h.z > share) return 0;
    float r = mix(0.05, 0.27, h.x * h.x); q -= (hash22(i + 31.0) - 0.5) * max(0.0, 0.94 - 2.3 * r);
    float d = length(q), a = atan2(q.y, q.x), at = d / (r * (1 + 0.07 * sin(a * 3 + h.y * 6) + 0.04 * sin(a * 7 + h.x * 9))), facing = dot(q, l) / max(d, 1e-4);
    float bowl = smoothstep(1.06, 0.72, at);
    return (bowl * (saturate(-facing) * at * at * 1.5 - saturate(facing + 0.55) * 0.95) + 0.22 * saturate(facing) * exp(-(at - 1) * (at - 1) * 22)) * (0.55 + 0.45 * h.y);
}

float4 back(float2 p, constant Frame &f, texture2d<float> noise) {
    float t = f.time.x, px = f.view.y * 2, off = skank(f) * f.sound.w; bool rich = f.view.w > 0.6;
    Hues hu = hues(f); float3 deep = hu.deep, coral = hu.coral, amber = hu.amber, gold = hu.gold, spark = hu.spark, rose = hu.rose, violet = hu.violet, sea = hu.sea;
    Suns s = suns(f); float since0 = 1 - f.mood.z, fell = step(0.0005, f.mood.z);
    float2 view = p;
    // The camera floats: the whole world rolls once in four beats, half a beat late.
    float wave = (f.beat.y - 0.5) * 1.570796, floats = f.sound.w * (1 - f.mood.w);
    p = turn(0.009 * floats * sin(wave + 0.9)) * p + float2(0, 0.0055 * floats * sin(wave));
    float2 q = layer(p, 24, f), firm = q; float h = f.veil.z;
    // Hot air climbs around the body and bends whatever is behind it.
    if (rich) {
        float bends = 0;
        for (int who = 0; who < dancers(f); who++) { Dancer one = dancer(who, f); float2 spine = view - float2(one.middle.x, clamp(view.y, min(one.feet.y, one.feet.w), one.head.y + 0.06)); bends = max(bends, exp(-dot(spine, spine) * 62) * one.sure); }
        bends *= 0.45 + 0.55 * f.mood.y;
        q += float2(sin(p.y * 141 - t * 8.3 + 1.7 * sin(p.x * 47 + t * 1.1)) + 0.5 * sin(p.y * 233 - t * 12.7 + p.x * 61), 0.4 * sin(p.x * 118 + p.y * 83 - t * 7.9)) * 0.0019 * bends;
    }
    float e = q.y - h;
    // Light leaves the big sun and takes a third of a second for one height of the view, so the far corners answer last.
    float late = max(0.0, length(q - s.big) - s.R) * 0.35 * f.beat.w; s.lit = fell * blaze(since0 - late / 8); off = skank(f, late) * f.sound.w;
    float3 c, haze = amber * 0.54 + coral * 0.12;

    if (e > 0) {
        // Sky.
        c = air(e, q.x, s, hu);
        float2 toBig = q - s.big, toSmall = q - s.small;
        float da = length(toBig), db = length(toSmall);
        c += (coral * 0.11 + amber * 0.17) * exp(-max(0.0, da - s.R) * 13.0) * (1 + 0.25 * off + 0.35 * s.lit);
        c += (rose * 0.42 + coral * 0.06) * exp(-max(0.0, db - s.r) * 17.0) * (1 - 0.5 * s.lit) * (1 + 0.35 * off);
        // Beams from the big sun turn slowly through the haze and change from gold through rose to violet on their way out.
        float around = atan2(toBig.y, toBig.x) / 6.28318, rays = noise.sample(smooth_repeat, float2(around * 2 + t * 0.0021, 0.21 + t * 0.0013), level(0)).r * 0.6 + noise.sample(smooth_repeat, float2(around * 5 - t * 0.0034, 0.63), level(0)).r * 0.4;
        float beams = smoothstep(0.42, 0.78, rays) * smoothstep(s.R * 0.9, s.R * 1.25, da) * exp(-max(0.0, da - s.R) * 4.2);
        c += mix(mix(gold, mix(rose, amber, s.lit), smoothstep(0.16, 0.34, da)), mix(violet * 1.5, coral, s.lit), smoothstep(0.32, 0.58, da)) * beams * (0.15 + 0.10 * off * f.mood.x + 0.24 * s.lit);
        // A giant moon, so far away that the air lies in front of its night side.
        float2 m = layer(p, 12, f) - float2(0.5 * f.view.x - 0.066, 0.398); float mr = 0.132, md = length(m), disc = smoothstep(mr, mr - 1.5 * px, md);
        if (e > 0.20 && disc < 1) { float2 st = stars(layer(p, 400, f), 74, rich ? 0.38 : 0.26, px, t); c += st.x * starlight(st.y) * 0.90 * (1 - disc) * smoothstep(0.20, 0.44, e); }
        // Evening haze lies in front of its lower edge.
        float mist = smoothstep(0.47, 0.34, e) * (0.30 + 0.55 * noise.sample(smooth_repeat, float2(q.x * 0.35 + t * 0.002, e * 1.5)).r);
        if (disc > 0) {
            float3 n = float3(m / mr, sqrt(max(0.0, 1 - md * md / (mr * mr))));
            float3 l = normalize(float3(s.big - float2(0.21, 0.398), 0.06));
            float2 on = n.xy / (0.6 + 0.4 * n.z);
            float sea2 = cloud(on * 0.13 + 0.31, noise, rich ? 4 : 2), high = dot(n, l), day = smoothstep(-0.06, 0.08, high), graze = mix(0.14, 1.0, smoothstep(0.72, 0.10, high)), walls = 0;
            if (day > 0) {
                float2 fine = on * 0.62 + 0.31; walls = (cloud(fine, noise, rich ? 3 : 2) - cloud(fine + l.xy * 0.010, noise, rich ? 3 : 2)) * 2.6;
                walls += craters(on * 4.3 + 7.7, l.xy, 0.42) * 0.62 + craters(on * 9.1 + 3.1, l.xy, 0.50) * 0.52; if (rich) walls += craters(on * 2.2 + 1.35, l.xy, 0.34) * 0.55 + craters(on * 19.0 + 5.9, l.xy, 0.55) * 0.42;
            }
            float veined = rich ? noise.sample(smooth_repeat, on * 0.42 + 0.2).g : 0.5, lit = smoothstep(-0.02, 0.82, high + (sea2 - 0.5) * 0.08 + walls * 0.20 * graze * day);
            float2 young = on - float2(-0.42, -0.34); float ring0 = length(young), spokes = noise.sample(smooth_repeat, float2(atan2(young.y, young.x) * 0.955, 0.37)).r;
            float rays0 = smoothstep(0.40, 0.90, spokes) * smoothstep(0.15 + 0.75 * spokes * spokes, 0.03, ring0) * (0.35 + 0.9 * veined) * 0.55 + smoothstep(0.060, 0.020, ring0) * 0.55;
            float3 ground = mix(coral * 0.20 + amber * 0.16, gold * 0.54 + amber * 0.12, smoothstep(0.43, 0.56, sea2 + (veined - 0.5) * 0.30)) * (0.70 + 0.58 * veined) + (gold * 0.20 + spark * 0.06) * rays0;
            float below = smoothstep(0.10, 1.0, dot(n, normalize(float3(s.small - float2(0.21, 0.398), 0.12)))), rim = pow(1 - n.z, 2.5);
            float3 other = rose * (0.10 + 0.55 * sea2) * below * below * 0.55 + mix(violet, sea, smoothstep(-0.2, 0.9, n.y)) * rim * smoothstep(0.25, -0.35, high) * 0.30;
            c = mix(c, c * 0.72 + ground * lit * (0.95 + 0.35 * s.lit) + other, disc * (1 - mist));
        }
        // The drop is a wave of light: gold, then amber, then coral, and a thin band of teal and green air runs ahead of it. The moon only catches a little.
        float runs = fell * smoothstep(0.055, 0.095, since0) * smoothstep(0.46, 0.14, since0);
        if (runs > 0) {
            float torn = noise.sample(smooth_repeat, float2(around * 2 + 0.4, since0 * 0.5), level(0)).r, wave0 = da - s.R - max(0.0, since0 - 0.055) * 2.3 + (torn - 0.5) * 0.13;
            float body0 = wave0 > 0 ? exp(-pow(wave0 / 0.115, 2.0)) : exp(-pow(wave0 / 0.26, 2.0));
            float3 veil0 = mix(coral * 0.48 + amber * 0.05, amber * 0.60, smoothstep(-0.30, -0.10, wave0)); veil0 = mix(veil0, gold * 0.80, smoothstep(-0.13, -0.01, wave0) * 0.45);
            veil0 = mix(veil0, sea * 0.42 + hu.green * 0.10, smoothstep(0.000, 0.090, wave0));
            veil0 = mix(veil0, violet * 0.40 + coral * 0.10, smoothstep(0.17, 0.36, since0) * smoothstep(0.08, 0.26, e));
            c = mix(c, veil0, saturate(body0 * runs * (0.42 + 0.62 * torn)) * (1 - 0.78 * disc));
        }
        // Its small sister, lit from the same side.
        float2 m2 = layer(p, 18, f) - float2(0.5 * f.view.x - 0.318 + 0.008 * sin(t * 0.012), 0.352 + 0.006 * cos(t * 0.012)); float lr = 0.021, ld = length(m2);
        if (ld < lr + px) {
            float3 ln = float3(m2 / lr, sqrt(max(0.0, 1 - ld * ld / (lr * lr)))), l = normalize(float3(s.big - float2(-0.04, 0.352), 0.03));
            float light = smoothstep(-0.12, 0.80, dot(ln, l)) * (0.70 + 0.6 * noise.sample(smooth_repeat, ln.xy * 0.13 + 0.6).r);
            c = mix(c, c * 0.10 + deep * 0.9 + mix(spark * 0.42 + rose * 0.14, pearl(ln.x * 0.6 + ln.y * 0.5 + t * 0.02, hu) * 0.55, 0.38) * light, smoothstep(lr + 0.5 * px, lr - 0.8 * px, ld));
        }

        // Long thin clouds on a ceiling that runs to the horizon, lit from below.
        float far = 1 / (e + 0.055);
        float2 cp = float2(q.x * 0.55, 0.16) * far + float2(t * 0.004, f.time.z * 0.01);
        float strand = cloud(cp * float2(0.32, 1.0), noise, rich ? 4 : 2);
        float veil = smoothstep(0.50, 0.80, strand) * smoothstep(0.02, 0.09, e) * smoothstep(0.52, 0.22, e);
        float close = saturate(exp(-da * 4.0) * 1.8 + exp(-db * 7.0));
        // Thin clouds near a sun shine like mother-of-pearl.
        c = mix(c, mix(violet * 0.30 + coral * 0.10, mix(gold * 0.60 + coral * 0.20, pearl(strand * 4.5 + da * 2.6 - t * 0.012, hu) * 0.72, 0.55), close), veil * 0.7);

        // Two suns made of the same liquid. The air over the sea makes their lower part tremble.
        float tremble = (sin(e * 97 - t * 2.3) + 0.6 * sin(e * 171 + t * 3.1 + 2) + 0.35 * sin(e * 293 - t * 4.7)) * 0.0062 * exp(-e * 25);
        float2 fromBig = firm - s.big, fromSmall = firm - s.small, a = float2(fromBig.x + tremble, fromBig.y * (1 + 0.10 * exp(-e * 12))), b = float2(fromSmall.x + tremble * 0.6, fromSmall.y);
        float aa = max(1e-6, dot(a, a)), rho0 = sqrt(aa) / s.R, bb = max(1e-6, dot(b, b)), fa = pow(s.R * s.R / aa, s.liquid), fb = pow(s.r * s.r / bb, s.liquid);
        // Every four bars the big one splashes: a few drops of different size leave its rim, fly a short arc and fall back in.
        float since = fract((f.beat.y - 3.5) / 16) * 16, round4 = floor((f.beat.y - 3.5) / 16), fd = 0; float2 pull = 0;
        if (since < 4.6 && rho0 > 0.78 && rho0 < 1.75) for (int i = 0; i < 4; i++) {
            float2 own = hash22(float2(round4 * 3 + i, 8.8)); float flies = (since - i * 0.42 - 0.3 * own.x) / (1.9 + 1.0 * own.y);
            if (flies <= 0 || flies >= 1) continue;
            float size = 0.0105 * pow(0.62, float(i)) * (0.85 + 0.5 * own.x), turned = 1.15 + 0.80 * fract(own.y * 7.3 + i * 0.41) + (0.10 + 0.30 * own.x) * flies; float2 at = float2(cos(turned), sin(turned));
            float2 k = a - at * (s.R * 0.93 + (0.022 + 0.030 * own.y + 0.016 * i) * 4 * flies * (1 - flies)); float kk = max(1e-6, dot(k, k)), fk = pow(size * size / kk, 2.0) * (1 - f.mood.w) * step(f.mood.z, 0.0005);
            fd += fk; pull += k * fk / kk;
        }
        float all = fa + fb + fd;
        // rho is 0 in the middle, 1 on the edge, whatever shape the two have together.
        float rho = pow(all, -0.5 / s.liquid), steep = rho / all * length(a * fa / aa + b * fb / bb + pull), body = (rho - 1) / max(steep, 1e-4);
        float blur = px * 0.9 + 0.0030 * exp(-e * 18), sun = smoothstep(blur, -blur, body);
        if (sun > 0) {
            float mu = sqrt(saturate(1 - rho * rho)), white = smoothstep(0.25, 0.85, fb / all);
            // It boils, slowly: cells that drift against a softer cloud and get stretched towards the rim.
            float2 on = (a + (q - firm) * 2) / s.R / (0.62 + 0.38 * mu); float soft = noise.sample(smooth_repeat, on * 0.11 + float2(t * 0.0031, -t * 0.0047)).r;
            float cells = noise.sample(smooth_repeat, on * 0.29 + (soft - 0.5) * 0.16 + float2(-t * 0.0052, t * 0.0021)).b, boil = (cells - 0.42) * 0.55 + (soft - 0.5) * 0.9;
            if (rich) boil += (noise.sample(smooth_repeat, on * 0.61 - (soft - 0.5) * 0.22 + float2(t * 0.0066, t * 0.0039)).b - 0.42) * 0.35;
            float heat = saturate(pow(mu, 1.05) * 1.05 + boil * (0.32 + 0.12 * rho));
            float3 hot = mix(rose * 0.24 + coral * 0.34, amber * 0.90, smoothstep(0.0, 0.46, heat));
            hot = mix(hot, gold * 1.00, smoothstep(0.32, 0.86, heat)); hot = mix(hot, spark * 0.96, smoothstep(0.74, 1.20, heat) * 0.55);
            float veins = smoothstep(0.02, 0.26, abs(soft - 0.5 + (cells - 0.42) * 0.22)); hot = mix(hot, coral * 0.92 + rose * 0.12 + gold * 0.16, (1 - veins) * s.mixed * smoothstep(0.05, 0.5, mu) * 0.85);
            hot = mix(hot, mix(rose * 0.92 + coral * 0.10, rose * 0.62 + spark * 0.80, smoothstep(0.25, 0.98, mu)), white * (1 - s.kindle));
            // It sets: orange above, deep red where it goes into the sea, and two long bands of cloud across it.
            hot = mix(hot, coral * 0.80 + rose * 0.05, smoothstep(0.17, 0.0, e) * 0.86 * (1 - white));
            float ragged = noise.sample(smooth_repeat, float2(q.x * 0.52 + t * 0.0016, 0.17)).r, second = noise.sample(smooth_repeat, float2(q.x * 0.61 - t * 0.0021, 0.58)).r;
            float wisp = strand * 1.4 - 0.45, lower = e - 0.058 - 0.030 * (second - 0.5), upper = e - 0.126 - 0.036 * (ragged - 0.5);
            float bands = max(exp(-pow(lower / (0.004 + 0.018 * saturate(ragged * 1.8 - 0.5 + wisp)), 2.0)) * smoothstep(0.25, 0.50, ragged), exp(-pow(upper / (0.003 + 0.013 * saturate(second * 1.8 - 0.6 + wisp)), 2.0)) * smoothstep(0.30, 0.58, second) * 0.8);
            hot = mix(hot, mix(rose * 0.42 + coral * 0.18, violet * 0.40 + coral * 0.14, smoothstep(-0.010, 0.012, lower)), bands * 0.62 * (1 - white));
            hot = mix(hot, hu.green * 1.1, s.green * smoothstep(0.62, 0.05, mu) * smoothstep(0.10, 0.27, e) * smoothstep(0.22, 0.55, soft) * 0.95);
            // The rose one turns white gold as it melts, and its heat runs into the big one, uneven, along the cells of the surface.
            float away = max(0.0, sqrt(bb) - 0.022) * (1 - 0.9 * boil), heats = exp(-away / (0.020 + 0.085 * s.pour)) * s.kindle;
            hot = mix(hot, gold * 1.22 + spark * 0.10, saturate(heats * 1.5)); hot = mix(hot, spark * 1.42 + gold * 0.25, smoothstep(0.30, 0.95, heats) * 0.92);
            c = mix(c, hot * (1 + 0.05 * off + 0.05 * s.lit), sun * (1 - veil * 0.45));
        }
        c = mix(c, haze, exp(-e * 70) * 0.5);
    } else {
        // Sea. The camera hangs a little above it: v below the horizon is z away.
        float v = max(-e, 0.0006), z = 0.30 / v;
        float2 w = float2(q.x * z, z);
        // Where the glitter paths cross, under the feet. At the drop a ring runs from there over the still water, out to the horizon.
        float feet = max(0.05, h - f.veil.w), cross = v / feet, mid = 0, u = 1 - f.mood.z, dropped = step(0.0005, f.mood.z);
        // With several dancers they cross in the middle of the group.
        float all0 = 0.25; for (int who = 0; who < dancers(f); who++) { Dancer one = dancer(who, f); mid += one.middle.x * one.sure; all0 += one.sure; } mid /= all0;
        float out = length(float2((q.x - mid) * 1.9 / (0.35 + 0.65 * min(cross, 2.0)), log(cross) * 0.5)), ring = u * 13 - out, passed = mix(1.0, smoothstep(0.0, 0.22, ring), dropped);
        float crest = dropped * (exp(-pow((ring - 0.08) / 0.026, 2.0)) + 0.45 * exp(-pow((ring - 0.20) / 0.022, 2.0))) * smoothstep(0.30, 0.10, u);
        float still = mix(1 - 0.76 * f.mood.w, 1.0, passed * dropped), rough = (0.34 + 0.52 * f.mood.x + 0.22 * s.lit) * still;
        float foot = z * z / 0.30 * px;
        // Waves with sharp crests and round troughs, each one pushed along by the ones before.
        float2 slope = 0; float k = 6.4, a = 0.078, angle = 0.4, lost = 0, whole = 0, tall = 0; float2 at = w;
        int many = rich ? 12 : 8;
        for (int i = 0; i < many; i++) {
            float2 dir = float2(sin(angle), cos(angle));
            float phase = dot(dir, at) * k + t * sqrt(k) * 0.62 + i * 1.7;
            float wave = exp(sin(phase) - 1), rise = wave * cos(phase);
            float seen = exp(-pow(k * foot * 0.55, 2.0));
            slope += dir * rise * a * seen * 2.2; lost += a * (1 - seen); whole += a; tall += wave * a * seen;
            at -= dir * rise * 0.10 / sqrt(k);
            k *= rich ? 1.34 : 1.55; a *= rich ? 0.88 : 0.82; angle = -angle * 1.21 + 0.35 * sin(float(i) * 2.4);
        }
        lost /= whole; tall /= whole;
        // The big swell comes in on every second beat, half a beat late.
        float roll = (f.beat.y + 0.5) * 3.14159 + z * 2.1 + q.x * 1.2;
        slope.y += 0.05 * cos(roll) * f.sound.w * exp(-pow(2.1 * foot * 0.55, 2.0));
        // Close to the lens the skin of the water has a grain of its own.
        float skin = exp(-pow(foot * 62, 2.0));
        if (rich && skin > 0.02) slope += (float2(noise.sample(smooth_repeat, w * float2(0.55, 0.95) + float2(t * 0.011, t * 0.023)).r, noise.sample(smooth_repeat, w * float2(0.62, 1.10) + float2(0.37 - t * 0.009, t * 0.031)).r) - 0.5) * float2(0.10, 0.13) * skin;
        slope *= rough; slope.y += 0.05 * crest;
        // Every step sends a ring over the water, left and right in turn, half a beat late.
        float steps = 0, lateness = f.beat.y + 0.5; int manyD = dancers(f);
        for (int who = 0; who < manyD; who++) {
            Dancer one = dancer(who, f); if (one.sure < 0.05) continue;
            float own = 0;
            for (int i = 0; i < (rich && manyD == 1 ? 2 : 1); i++) {
                float n = floor(lateness) - i, age = lateness - n; float2 sole = (fmod(n + who + 1024, 2.0) < 1 ? one.feet.xy : one.feet.zw) - float2(0, 0.03);
                float line = max(0.05, h - sole.y), away = length(float2((view.x - sole.x) * 1.9 / (0.35 + 0.65 * min(v / line, 2.0)), log(v / line) * 0.5)), wide = 0.020 + 0.022 * age;
                own += exp(-pow((away - 0.05 - age * 0.24) / wide, 2.0)) * pow(1 - age * 0.5, 2.0);
            }
            steps += own * one.sure;
        }
        steps *= (0.25 + 0.75 * f.mood.y) * (1 - f.mood.w); slope.y += 0.055 * steps;
        // What this piece of water looks at.
        float up = abs(v + 2.0 * slope.y) + 0.075 * lost * rough, side = q.x - 5.2 * (v + 0.10) * slope.x;
        float3 seen = air(up, side, s, hu);
        // The glitter paths lean towards the dancer and cross under the feet.
        float leans = 1.2 * tanh(cross * 0.95), pa = mix(s.big.x, mid, leans * 0.85), pb = mix(s.small.x, mid, leans);
        float front = max(s.lit, s.stay) * passed;
        float2 ra = float2((side - pa) / (1 + 1.5 * front), (up - s.big.y + h) * 0.66), rb = float2((side - pb) / (1 + 1.0 * front), (up - s.small.y + h) * 0.42);
        float near = 1 - smoothstep(0.35, 0.95, lost);
        float ga = smoothstep(s.R * 0.98, s.R * 0.50, length(ra)) * near, gb = smoothstep(s.r * 1.7, s.r * 0.5, length(rb)) * near;
        // Far out no wave can be seen on its own, only the share of them that flashes.
        float shareA = exp(-pow((q.x - pa) / (0.085 + 0.25 * v + 0.35 * front), 2.0)) * 0.62, shareB = exp(-pow((q.x - pb) / (0.022 + 0.14 * v + 0.35 * front), 2.0)) * 0.72;
        float band = 0.78 + 0.42 * cos(roll + 0.9) * exp(-pow(foot * 1.1, 2.0)) * f.sound.w;
        float share = max(shareA, shareB) * smoothstep(0.24, 0.05, v) * mix(band, 0.66 * band, front) + 0.35 * crest * smoothstep(0.24, 0.05, v);
        float flash = share > 0.02 ? dashes(q.x, v, share, t, rich ? 2 : 1, noise) * mix(0.25, 1.0, still) : 0;
        float grazing = pow(1 - saturate(v + slope.y), 4.0);
        c = seen * mix(0.30, 0.85, grazing) + deep * 0.05;
        // The valleys of the waves keep the cool colours: violet far out, turquoise where the light shines through the water close to us.
        float valley = smoothstep(0.02, -0.07, slope.y) * (1 - 0.6 * lost), lifted = smoothstep(0.42, 0.72, tall);
        c += mix(violet * 0.17, sea * 0.075 + violet * 0.05, smoothstep(0.05, 0.22, v)) * valley + (sea * 0.10 + deep * 0.5) * lifted * smoothstep(0.03, 0.12, v);
        // The sun lies in the water with its own shading: amber at the rim, gold, then almost white.
        ga *= 1 - (0.70 + 0.25 * f.mood.w) * smoothstep(0.22, 0.38, v); gb *= 1 - mix(0.8, 1.0, saturate(rough * 1.6)) * smoothstep(0.15, 0.27, v);
        // Every patch of light goes from gold over rose to turquoise at its edge.
        c = mix(c, sea * 0.17 + violet * 0.10, smoothstep(0.0, 0.16, ga) * 0.75);
        c = mix(c, rose * 0.44 + coral * 0.20, smoothstep(0.10, 0.42, ga) * 0.90);
        c = mix(c, mix(amber * 0.82, gold * 1.02, smoothstep(0.50, 0.90, ga)), smoothstep(0.32, 0.78, ga) * 0.95);
        c += pearl(slope.x * 7 + slope.y * 5 + v * 3 + t * 0.03, hu) * ga * (1 - ga) * 0.62;
        c = mix(c, spark * 1.02, smoothstep(s.R * 0.42, s.R * 0.08, length(ra)) * near * 0.36 * (1 - 0.7 * smoothstep(0.24, 0.40, v)));
        c = mix(c, mix(mix(c * 0.5 + rose * 0.42 + gold * 0.10, rose * 0.60 + spark * 0.56, smoothstep(0.15, 0.80, gb)), gold + spark * 0.20, s.kindle), smoothstep(0.0, 0.75, gb) * 0.92);
        c += mix(gold * 0.98, rose * 0.85 + spark * 0.32, smoothstep(-0.12, 0.22, shareB * (1 - 0.5 * front) - shareA * 0.6)) * flash * (0.9 + 0.35 * off);
        // Oil on water: close to the horizon the light lies flat on it and shows a thin film of rose, violet and green.
        float oil = (shareA + shareB) * smoothstep(0.17, 0.06, v) * smoothstep(0.003, 0.03, v);
        if (oil > 0.01) c += film(saturate(0.25 + v * 4 + slope.y * 3), 0.30 + 0.50 * noise.sample(smooth_repeat, float2(q.x * 0.16 / (v + 0.05), log(v + 0.01) * 0.30 + t * 0.006)).r) * oil * 0.34;
        // Once a bar a long swell carries the light in from the horizon and arrives on the last off-beat.
        float comes = fract((f.beat.y + 0.5) / 4), swellAt = mix(-1.45, 0.42, comes * comes * (3 - 2 * comes)), line = log(cross) * 0.5 + 0.05 * sin(q.x * 9 + f.beat.y) - swellAt;
        float swell = exp(-pow(line / (line < 0 ? 0.11 : 0.045), 2.0)) * sin(comes * 3.14159) * f.sound.w * (1 - f.mood.w) * (1 - s.lit);
        swell *= smoothstep(-0.004, 0.030, slope.y - 0.35 * slope.x) * exp(-pow((q.x - mix(pa, pb, 0.35)) / (0.15 + 0.25 * v), 2.0)) * smoothstep(0.24, 0.13, v);
        c = mix(c, gold * 1.05 + spark * 0.12, saturate(swell * 0.85));
        c += gold * 0.16 * steps * smoothstep(0.30, 0.10, v);
        // Everybody lies in the water too, dark against the gold and broken up by the waves. And two suns throw two shadows:
        // violet where the gold one is hidden, teal where the rose one is. They slide into one when the suns meet.
        float2 mirror = view + float2(slope.x * 0.30, slope.y * 0.45); float shade = 0, touch = 0; float2 dark = 0;
        for (int who = 0; who < manyD; who++) {
            Dancer one = dancer(who, f); if (one.sure < 0.05 || abs(view.x - one.middle.x) > 0.28) continue;
            float own = 0, near0 = 0;
            for (int i = 0; i < 2; i++) {
                float2 sole = (i == 0 ? one.feet.xy : one.feet.zw) - float2(0, 0.028), hip = float2(mix(one.middle.x, sole.x, 0.35), sole.y - 0.44 * one.tall), leg = hip - sole, by = (view - sole) * float2(34, 95);
                float along = saturate(dot(mirror - sole, leg) / max(1e-4, dot(leg, leg))), apart = length(mirror - sole - leg * along);
                own = max(own, smoothstep(1.35, 0.65, apart / mix(0.017, 0.036, along)) * (1 - along) * (1 - 0.4 * along)); near0 = max(near0, exp(-dot(by, by)));
            }
            shade = max(shade, own * one.sure); touch = max(touch, near0 * one.sure);
            float2 stand = float2((one.feet.x + one.feet.z) * 0.5, who == 0 ? f.veil.w : min(one.feet.y, one.feet.w) - 0.02), o = view + slope * 0.30 - stand;
            for (int i = 0; i < 2; i++) {
                float2 falls = normalize(float2((stand.x - (i == 0 ? s.big.x : s.small.x)) * 0.62, -0.30)); float along = dot(o, falls) / 0.21, apart = abs(o.x * falls.y - o.y * falls.x);
                dark[i] = max(dark[i], smoothstep(1.0, 0.25, apart / (0.030 + 0.045 * saturate(along))) * smoothstep(-0.06, 0.06, along) * smoothstep(1.0, 0.15, along) * one.sure);
            }
        }
        c *= 1 - saturate(shade * 0.74 + touch * 0.55) * float3(0.80, 0.88, 0.80);
        c = mix(c, violet * 0.15 + deep * 0.25, dark.x * 0.52); c = mix(c, sea * 0.07 + deep * 0.75, dark.y * 0.52);
        // Plankton: it lights up wherever the water is stirred. Under a step, in a breaking crest, behind the ring of the drop, and around Juju.
        float2 mine = float2(f.juju.x, f.juju.y - f.juju.z * 0.42); float bob = f.juju.w > 0 ? exp(-dot((view - mine) * float2(5.5, 21), (view - mine) * float2(5.5, 21))) * (0.35 + 0.65 * off) : 0;
        float2 drift = w + slope * 0.25 + float2(t * 0.010, t * 0.016); float swarm = noise.sample(smooth_repeat, drift * 0.16).r, points = 0;
        for (int i = 0; i < (rich ? 2 : 1); i++) {
            float2 g = drift * (i == 0 ? 17.0 : 41.0), at = floor(g); float3 own = hash23(at + 7.0 + i * 19);
            float2 off = fract(g) - 0.5 - (own.xy - 0.5) * 0.6; float size = 0.05 + 0.17 * own.z * own.z * own.z, flat = max(size, foot * (i == 0 ? 17.0 : 41.0) * 0.9);
            points += exp(-dot(off * float2(1, 1), off) / (flat * flat)) * size / flat * step(own.x, 0.25 + 0.60 * swarm) * (0.25 + 0.75 * own.z) * (0.55 + 0.45 * sin(t * (1 + 2 * own.y) + own.x * 20)) * exp(-pow(foot * (i == 0 ? 10.0 : 24.0), 2.0));
        }
        float breaks = smoothstep(0.52, 0.86, tall + 0.10 * sin(q.x * 11 + t * 0.6)) * smoothstep(0.02, 0.10, v), stirred = steps * 1.25 + touch * 0.55 + bob * 0.8 + breaks * (0.10 + 0.55 * off) + dropped * exp(-max(0.0, ring) * 1.5) * passed * smoothstep(0.42, 0.12, u) * 0.9;
        stirred *= (1 - 0.72 * max(ga, gb)) * (1 - 0.7 * f.mood.w);
        c += (sea * (0.05 + 0.24 * swarm * swarm) + mix(sea, spark, 0.35 * points) * 2.3 * points) * stirred;
        c = mix(c, haze, exp(-v * 130) * 0.35);
        c += (pearl(out * 1.7 + 0.35, hu) * 0.62 + gold * 0.16) * crest * (0.25 + 0.75 * smoothstep(-0.03, 0.05, slope.y + slope.x)) * smoothstep(0.27, 0.15, v);
        c *= mix(1.0, 0.45, smoothstep(0.18, 0.42, v));
    }
    // One soft step between sky and sea, so that the line never shows its pixels when the picture tilts.
    c = mix(c, haze * 0.55 + coral * 0.10, 0.6 * smoothstep(1.6 * px, 0.0, abs(e)));
    if (s.green > 0.002) {
        float far = abs(q.x - s.big.x - 0.14), runner = smoothstep(0.0, 0.10, (since0 - 0.058) * 7 - far);
        c += hu.green * (1.55 * exp(-abs(e) * 150) + 0.28 * exp(-abs(e) * 24)) * s.green * runner;
    }
    // Sparks of plankton that the warm air carries up from the sea.
    if (rich) { float2 up = glint(layer(p, 4, f) + float2(0.012 * sin(t * 0.31 + p.y * 9), -t * 0.010), 19, 0.34, (f.beat.y + 0.5) * 0.25, f); c += up.x * mix(sea, gold, step(0.55, up.y)) * 2.2 * smoothstep(-0.40, -0.14, p.y) * smoothstep(0.34, 0.02, p.y) * (0.45 + 0.75 * off); }
    return float4(max(c, 0.0), 1);
}

// MARK: - Heat and gold

/// A drop of liquid gold: where it is, how large, and how far it is drawn out.
struct Bead { float2 at; float r, age, then; };

/// Where a drop of a lane is on its way up: x its age 0…1, y its height. Cheap, so that everything else only happens close to one.
/// Lanes 0 and 1 leave the shoulders, 2 and 3 the hips, 10 and 11 the shoulders at the drop. Small ones follow and catch up.
inline float2 climb(int lane, bool small, int who, Dancer one, constant Frame &f) {
    float age = fract((f.beat.y + 0.5) / (lane > 9 ? 4.0 : 8.0) + fract(lane * 0.618 + 0.13 + who * 0.37));
    if (small) age = max(0.0, age - 0.055 * (1 - smoothstep(0.36, 0.56, age)));
    return float2(age, (lane == 2 || lane == 3 ? one.middle.y - 0.10 * one.tall : one.head.y - 0.20 * one.tall) + 0.27 * age * sqrt(age));
}
/// Drops keep clear of hands: 0 at one, 1 further away. So none ever sits around somebody's fingers.
inline float clear(float2 at, constant Frame &f) { float k = 1; for (int h = 0; h < hands(f); h++) { float4 hand = f.trail[h * 16]; if (hand.z >= 0) k = min(k, smoothstep(0.026, 0.062, length(at - hand.xy))); } return k; }
inline Bead bead(int lane, bool small, float2 climbs, int who, Dancer one, float2 p, constant Frame &f) {
    Bead b; b.r = 0; b.age = climbs.x; b.then = 0; bool extra = lane > 9, hip = lane == 2 || lane == 3; float side = lane & 1 ? 1.0 : -1.0, size = one.tall, age = climbs.x;
    float n = floor((f.beat.y + 0.5) / (extra ? 4.0 : 8.0) + fract(lane * 0.618 + 0.13 + who * 0.37)); float2 h = hash22(float2(n + 3 + who * 31, lane * 17 + 5));
    float out = smoothstep(0.10, 0.45, age);
    float r = (0.0060 + 0.0135 * h.x * h.x) * smoothstep(0.0, 0.16, age) * smoothstep(0.98, 0.70, age) * (small ? 0.30 + 0.30 * h.y : 1.0) * (extra ? f.mood.z : 1.0);
    if (r < 0.0006) return b;
    b.at = float2((hip ? one.middle.x + side * (0.06 * size + (0.055 + 0.050 * h.y) * out) : one.head.x + side * (0.105 * size + (0.010 + 0.040 * h.y) * out)) + (0.0035 + 0.004 * h.y) * sin(age * 17 + lane * 2.1) * out, climbs.y + (hip ? 0.0 : 0.012 * out));
    float2 q = p - b.at; float reach = r * 1.9 + 0.008; if (dot(q, q) > reach * reach) return b;
    b.r = r * clear(b.at, f); b.then = max(0.0, age - 0.52);
    return b;
}
/// A drop that a quick hand has flung off: it let go where the hand was then, flies on a little and rises. A hand at rest loses none.
inline Bead flung(int hand, float2 p, constant Frame &f) {
    Bead b; b.r = 0; b.then = 0; constant float4 *at = f.trail + hand * 16;
    float turnOf = (f.beat.y + 0.5 + hand * 0.75) / 2, ago = fract(turnOf) * 2 / f.beat.w, lasts = min(1.4, 1.98 / f.beat.w); if (ago > lasts || at[1].z < 0) return b;
    float place = 1 + max(0.0, ago - at[1].z) * 10; int i = min(14, int(place)); if (at[i].z < 0 || at[i + 1].z < 0) return b;
    float2 from = mix(at[i].xy, at[i + 1].xy, saturate(place - i)), v = (at[i].xy - at[i + 1].xy) * 10, o = p - from; if (at[i].w < 0.30 || abs(o.x) > 0.045 + 0.09 * abs(v.x) || o.y > 0.31 + 0.09 * abs(v.y) || o.y < -0.04 - 0.09 * abs(v.y)) return b;
    float2 h = hash22(float2(floor(turnOf) + 9, hand * 13 + 4));
    b.at = from + v * 0.085 * (1 - exp(-ago * 4)) + float2(0.005 * sin(ago * 9 + h.y * 6), 0.075 * ago + 0.085 * ago * ago);
    float r = (0.0045 + 0.0075 * h.x) * smoothstep(0.02, 0.16, ago) * smoothstep(lasts, lasts * 0.65, ago) * smoothstep(0.30, 1.0, at[i].w);
    float2 q = p - b.at; float reach = r * 1.9 + 0.008; if (r < 0.0006 || dot(q, q) > reach * reach) return b;
    b.r = r * mix(1.0, clear(b.at, f), smoothstep(0.18, 0.40, ago)); b.age = 0.30 + 0.45 * ago;
    return b;
}
/// Drawn out while it lets go, then it swings until it's round. It swings again when the small one runs into it.
inline float drawn(Bead b) {
    float free = max(0.0, b.age - 0.30);
    return 1 + 0.50 * smoothstep(0.08, 0.28, b.age) * exp(-free * 16) + 0.20 * exp(-free * 6) * sin(free * 62) - 0.16 * exp(-b.then * 13) * sin(b.then * 74);
}

/// The way a hand has taken, like the kit's way(), but only looked at inside a coarse span [lo..hi]: x distance, y seconds ago, z speed.
inline float3 ribbon(float2 p, constant float4 *at, int lo, int hi, bool smooth) {
    float least = 1e9, sum = 0, along = 0; float2 old = 0; int near = -1;
    for (int i = lo; i < hi; i++) {
        float4 a = at[i], b = at[i + 1]; if (a.z < 0 || b.z < 0) continue;
        float2 v = b.xy - a.xy, o = p - a.xy; float t = saturate(dot(o, v) / max(1e-9, dot(v, v))); o -= v * t; float far = dot(o, o), w = 1 / ((far + 2e-6) * (far + 2e-6)); sum += w; old += w * mix(a.zw, b.zw, t);
        if (far < least) { least = far; near = i; along = t; }
    }
    if (near < 0) return float3(9, 0, 0);
    if (!smooth) return float3(sqrt(least), old / sum);
    // A curve through the places, so that a quick arm never shows corners.
    float2 a = at[near].xy, v = at[near + 1].xy - a, m = near > 0 && at[near - 1].z >= 0 ? (at[near + 1].xy - at[near - 1].xy) * 0.5 : v, n = near < 14 && at[near + 2].z >= 0 ? (at[near + 2].xy - a) * 0.5 : v, q3 = m + n - 2 * v, q2 = 3 * v - 2 * m - n; float t = along;
    for (int k = 0; k < 2; k++) { float2 o = a + t * (m + t * (q2 + t * q3)) - p, d = m + t * (2 * q2 + 3 * t * q3); t = saturate(t - dot(o, d) / max(1e-9, dot(d, d))); }
    return float3(length(a + t * (m + t * (q2 + t * q3)) - p), old / sum);
}
/// One liquid: melts drop b into what's there already.
inline void pours(Bead b, float2 p, float i, float t, float skin, float2 out, thread float &m, thread float2 &lead, thread float &round) {
    float2 q = p - b.at; float reach = b.r * 1.9 + 0.008; if (b.r < 0.0006 || dot(q, q) > reach * reach) return;
    float tall = drawn(b); float2 shape = float2(1 / sqrt(tall), tall), k = q / shape; float l = max(1e-5, length(k)), turned = atan2(k.y, k.x);
    l /= 1 + 0.060 * sin(turned * 2 + t * 2.7 + i) + 0.035 * sin(turned * 3 - t * 3.9 + i * 2.3);
    float s = (l - b.r) * min(shape.x, shape.y), melt = 0.004 + b.r * 0.75; float2 g = normalize(k / shape);
    // Only a young drop still hangs on the skin. An older one that floats past an arm stays a drop.
    float hangs = max(1e-4, melt * smoothstep(0.50, 0.30, b.age)), v = saturate(0.5 + 0.5 * (s - skin) / hangs); s = mix(s, skin, v) - hangs * v * (1 - v); g = mix(g, out, v);
    float w = saturate(0.5 + 0.5 * (s - m) / melt); m = mix(s, m, w) - melt * w * (1 - w); lead = mix(g, lead, w); round = mix(b.r, round, w);
}

float4 aura(float d, float2 edge, float2 p, constant Frame &f, texture2d<float> noise) {
    int many = dancers(f); bool rich = f.view.w > 0.6;
    float farCut = rich ? (many > 1 ? 0.130 : 0.22) : (many > 1 ? 0.084 : 0.120);
    if (d < -0.008 || d > farCut) return 0;
    float t = f.time.x, px = f.view.y * 2;
    float2 out = (p - edge) / max(1e-4, abs(d)) * sign(d), lead = out; float skin = d + 0.0045, m = 9, round = 0.010, headCalm = 1.0; float4 writes = 0;
    int beadCount = rich ? (many == 1 ? 4 + (f.mood.z > 0 ? 1 : 0) : 1) : (many == 1 ? 1 : 0);
    for (int who = 0; who < many; who++) {
        float4 hd = who == 0 ? f.head : f.heads[who]; float sure = who == 0 ? f.dancer.w : hd.w;
        if (sure < 0.05) continue;
        float2 o = p - hd.xy; float hdR = max(0.01, hd.z), lim = hdR * 2.6, d2 = dot(o, o);
        if (d2 < lim * lim) headCalm = min(headCalm, mix(0.22, 1.0, smoothstep(hdR * 0.9, lim, sqrt(d2))));
        if (beadCount == 0 || abs(o.x) > 0.22 || o.y > 0.28 || o.y < -0.58) continue;
        Dancer one = dancer(who, f);
        if (abs(o.x) > 0.105 * one.tall + 0.10 || o.y < -0.58 * one.tall) continue;
        int side = p.x > one.middle.x ? 1 : 0;
        for (int n = 0; n < beadCount; n++) {
            bool extra = rich && many == 1 && f.mood.z > 0 && n == 0; int idx = n - (rich && many == 1 && f.mood.z > 0 ? 1 : 0);
            bool small = idx > 1; int lane = extra ? 10 + side : (idx & 1) * 2 + side;
            float2 climbs = climb(lane, small, who, one, f); if (abs(p.y - climbs.y - 0.006) > 0.044) continue;
            pours(bead(lane, small, climbs, who, one, p, f), p, lane + (small ? 4 : 0), t, skin, out, m, lead, round);
        }
    }
    int nh = hands(f); bool smoothTrail = rich && many == 1;
    float2 drift = rich ? float2(0.0075 * sin(p.y * 29 + t * 1.9) + (smoothTrail ? 0.0035 * sin(p.y * 71 - t * 3.1) : 0.0), 0.0035 * sin(p.x * 40 + t * 2.3)) : 0;
    float pad = smoothTrail ? 0.054 : 0.044;
    for (int hand = 0; hand < nh; hand++) {
        // Four-comparison early-out via f.reach[hand] before touching f.trail.
        float4 box = f.reach[hand]; bool hasBox = any(box != 0);
        if (hasBox && box.z < box.x) continue;
        if (smoothTrail && (!hasBox || !(any(p < box.xy - float2(0.08, 0.04)) || any(p > box.zw + float2(0.08, 0.28)))))
            pours(flung(hand, p, f), p, hand * 3 + 1, t, 9, out, m, lead, round);
        if (hasBox && (any(p < box.xy - pad) || any(p > box.zw + pad))) continue;
        constant float4 *at = f.trail + hand * 16; if (at[1].z < 0) continue;
        float2 wp = p + drift * ((hand & 1) ? -1.0 : 1.0);
        // Single-pass coarse polyline check (5 segments, 6 loads) rejects >90% of pixels inside the bounding box.
        float least = 1e9, most = at[1].w; int nearSeg = -1; float2 bestZW = 0;
        float4 prev = at[1];
        for (int i = 1; i < 15; i += 3) {
            int nxt = min(15, i + 3); float4 cur = at[nxt];
            most = max(most, cur.w);
            if (prev.z >= 0 && cur.z >= 0) {
                float2 v = cur.xy - prev.xy, o = (smoothTrail ? p : wp) - prev.xy;
                float tt = saturate(dot(o, v) / max(1e-9, dot(v, v)));
                o -= v * tt;
                float far = dot(o, o);
                if (far < least) { least = far; nearSeg = i; bestZW = mix(prev.zw, cur.zw, tt); }
            }
            prev = cur;
        }
        float lim2 = smoothTrail ? 0.0040 : 0.0018;
        if (most < 0.35 || nearSeg < 0 || least > lim2) continue;
        float3 w = smoothTrail ? ribbon(wp, at, max(0, nearSeg - 1), min(15, nearSeg + 4), true) : float3(sqrt(least), bestZW);
        if (w.x > 0.042) continue;
        float age = saturate(w.y / 1.5), left = 1 - age, quick = smoothstep(0.38, 1.6, w.z) * smoothstep(0.02, 0.14, w.y) * smoothstep(0.0, 0.35, left); if (quick < 0.01) continue;
        float uneven = smoothTrail ? smoothstep(0.30, 0.74, noise.sample(smooth_repeat, p * float2(0.95, 1.15) + float2(hand * 0.37, -t * 0.03)).r)
                                   : (0.54 + 0.28 * sin(p.y * 34 + hand * 2.1 - t * 2.2) * cos(p.x * 24 - hand));
        float thick = mix(0.0019, 0.0013 + 0.0074 * uneven, smoothstep(0.0, 0.35, age)) * (1 - 0.35 * age);
        float whole = smoothstep(age * 1.05 - 0.30, age * 1.05 - 0.02, uneven), x = w.x / max(thick, px * 0.6), light = quick * whole * (exp(-x * x) * (0.75 + 2.0 * exp(-age * 5)) + exp(-w.x / 0.011) * 0.26 * left) * smoothstep(0.042, 0.022, w.x);
        writes += float4(light, light * age, 0, light * (hand >> 1));
        if (writes.x > 2.8) break;
    }
    float glows = rich ? (many > 1 ? 0.060 : 0.100) : (many > 1 ? 0.046 : 0.072); bool wet = m < px, warm = d < glows; if (!wet && !warm && writes.x < 0.002) return 0;

    Hues hu = hues_aura(f); float3 deep = hu.deep, coral = hu.coral, amber = hu.amber, gold = hu.gold, spark = hu.spark, c = 0; float a = 0;
    if (warm && d > -0.006) {
        // Warm light, only outside the body. It trembles, it doesn't burn. Orange leads, the side away from the sun shimmers like the sea.
        float o = max(0.0, d), off = skank(f) * f.sound.w;
        float side = facing(d, edge, p, float2(-0.5 * f.view.x + 0.062, f.veil.z + 0.078) - f.eye.xy / 24, f);
        float close = exp(-o * 58), wide = exp(-o * 19);
        if (rich && many == 1) {
            float flow = noise.sample(smooth_repeat, float2(edge.x * 0.60 + t * 0.011, edge.y * 0.55 - t * 0.038)).r;
            float tremor = 0.82 + 0.18 * sin(p.y * 70 - t * 6.0 + p.x * 40);
            float3 living = mix(pearl(edge.y * 1.15 + flow * 1.5 - t * 0.045, hu), amber, 0.42);
            c = (mix(amber * 0.80, living, 0.62) * close * 0.46 + mix(coral, living, 0.40) * wide * 0.13) * side * tremor;
            c += mix(hu.sea, mix(hu.violet * 1.5 + hu.rose * 0.25, amber * 0.9, blaze(1 - f.mood.z) * step(0.0005, f.mood.z)), smoothstep(-0.16, 0.10, edge.y + 0.12 * (flow - 0.5))) * (close * 0.24 + wide * 0.09) * (1 - side) * (0.55 + 0.45 * off);
        } else {
            c = (amber * close * 0.42 + coral * wide * 0.12) * side * 0.90 + mix(hu.sea, hu.violet * 1.45 + hu.rose * 0.2, smoothstep(-0.16, 0.10, edge.y)) * (close * 0.23 + wide * 0.08) * (1 - side) * (0.55 + 0.45 * off);
        }
        c *= (0.75 + 0.35 * off + 0.25 * f.mood.y) * headCalm * smoothstep(-0.006, 0.004, d) * smoothstep(glows, glows * 0.43, d);
    }
    if (wet) {
        float cover = smoothstep(0.7 * px, -0.7 * px, m); float2 n = normalize(lead + 1e-5) * saturate(1 + m / max(round, 0.002)); float z = sqrt(saturate(1 - dot(n, n)));
        // Lit from behind: dark at the rim, glowing inside, brightest across from where the light comes in, and one real highlight.
        const float2 l = float2(0.55, 0.62);
        float3 metal = mix(amber * 0.26 + coral * 0.07, mix(amber * 0.95, gold * 1.02, smoothstep(0.55, 0.95, z)), smoothstep(0.12, 0.72, z));
        metal += deep * 1.6 * saturate(n.y * 1.2) * smoothstep(0.80, 0.25, z);
        metal *= 1 - 0.38 * saturate(dot(n, l) * 1.3);
        metal += (gold * 0.62 + spark * 0.12) * smoothstep(0.30, 0.80, -dot(n, l)) * smoothstep(0.10, 0.50, z);
        // Soap film: the flatter you look at it, the stronger its colours. They run down the drop.
        if (rich) metal = mix(metal, film(z, 0.36 + 0.22 * n.y + 0.10 * sin(t * 0.9 + p.x * 17)) * (gold * 0.4 + 0.75), 0.22 + 0.50 * (1 - z));
        metal += spark * 2.4 * smoothstep(0.24, 0.09, length(n - float2(0.34, 0.42)));
        c = mix(c, metal, cover); a = cover;
    }
    // Hands write in liquid gold. It cools from white gold over amber to coral, and the last of it turns teal. Everybody's own is a little different.
    if (writes.x > 0.002) {
        float age = writes.y / max(1e-4, writes.x), who = writes.w / max(1e-4, writes.x);
        float3 metal = mix(mix(spark * 1.1 + gold * 0.3, gold * 1.05, smoothstep(0.0, 0.12, age)), amber, smoothstep(0.10, 0.36, age)); metal = mix(metal, coral, smoothstep(0.34, 0.66, age)); metal = mix(metal, hu.sea * 0.8, smoothstep(0.72, 0.98, age));
        metal = mix(metal, who < 1.5 ? hu.rose : who < 2.5 ? hu.sea : hu.violet * 1.4, saturate(who) * 0.45 * smoothstep(0.0, 0.2, age));
        c += metal * writes.x;
    }
    return float4(c, a) * max(f.dancer.w, max(f.heads[1].w, max(f.heads[2].w, f.heads[3].w)) * step(1.5, f.people.x));
}

// MARK: - In front of the lens

float4 front(float2 p, constant Frame &f, texture2d<float> noise) {
    float side = 0.5 * f.view.x, here = smoothstep(0.25, 1.0, f.veil.x), t = f.time.x;
    // Grains of light drift past the lens, each with its own hue, size and time on the beat.
    float3 dust = 0; float2 m = (layer(p, 0.6, f) - float2(0.02 * sin(t * 0.23), t * 0.016)) * 6.5, cell = floor(m); float3 own = hash23(cell + 3.0);
    if (own.z < 0.42) {
        float2 off = fract(m) - 0.5 - (own.xy - 0.5) * 0.7; float r = 0.014 + 0.060 * pow(own.z / 0.42, 4.0), d = length(off);
        if (d < r * 1.3) { Hues hu = hues(f); float shines = pow(0.5 + 0.5 * sin((f.beat.y + 0.5) * 1.570796 + own.x * 6.28), 4.0); dust = pearl(own.y * 3 + t * 0.03, hu) * smoothstep(r * 1.25, r * 0.55, d) * (0.10 + 0.75 * shines) * mix(0.85, 0.22, smoothstep(0.02, 0.06, r)) * here; }
    }
    if (f.juju.w > 0) dust *= smoothstep(0.62, 0.85, length((p - f.juju.xy) / max(0.05, f.juju.z)));
    // At the drop one drop of gold falls past the lens, close and out of focus, on the side where Juju isn't.
    float falls = (1 - f.mood.z - 0.03) / 0.20, solid = 0;
    if (falls > 0 && falls < 1) {
        float2 o = (p - float2(side * (f.juju.x > 0 ? -0.64 : 0.64) + 0.012 * sin(falls * 7), 0.60 - 1.30 * falls * falls)) / float2(0.030, 0.030 + 0.020 * falls); float l = length(o);
        if (l < 1.3) { Hues hu = hues(f); float z = sqrt(saturate(1 - l * l)); solid = smoothstep(1.25, 0.72, l) * 0.90; dust = dust * (1 - solid) + (mix(hu.coral * 0.30 + hu.rose * 0.10, hu.gold * 0.95, smoothstep(0.15, 0.95, z)) + film(z, 0.40 + 0.2 * o.y) * (1 - z) * 0.55 + hu.spark * 1.3 * smoothstep(0.42, 0.05, length(o - float2(0.30, 0.38)))) * solid; }
    }
    return float4(dust, solid);
}

} }
SPACE_WORLD(twinsuns)
