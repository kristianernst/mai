// name: Fireworks
// for: New Year's Eve, party songs, countdowns
// colours: #03060F #1F5FD0 #FFB648 #FF4D86 #FFF1D2
// ground: none
// echoes: 0
#include "Space.h"

// New Year seen from orbit. No spark is simulated, every one is solved: it leaves the middle of its shell, air slows it down, and any
// place on its way knows how long ago it came past. So a tail keeps the hue its spark had right there, and then cools: white, its own
// colour, violet, black.
namespace space { namespace fireworks {

constant float TAU = 6.2831853;

// MARK: - Hues

/// Eight hues out of the five colours of the world, so a cover tints all of them. Gold leads.
struct Hues { half3 white, gold, amber, rose, violet, blue, sea, mint, petrol; };
inline Hues hues(constant Frame &f) {
    Hues h; h.white = half3(f.colours[4].rgb); h.gold = half3(f.colours[2].rgb); h.rose = half3(f.colours[3].rgb); h.blue = half3(f.colours[1].rgb); half3 b = h.blue;
    h.amber = mix(h.gold, h.rose, 0.42); h.violet = h.rose * 0.38 + b * 1.15; h.sea = half3(b.g * 0.5, b.b * 0.95, b.b); h.mint = half3(b.g * 0.9, b.b * 1.15, b.b * 0.55); h.petrol = half3(b.g * 0.25, b.b * 0.60, b.b * 0.78);
    return h;
}
/// What burns, by how hot it still is: 1 white, 0.5 its own colour, then violet, 0 black.
inline half3 burn(half heat, half3 own, half3 after, half3 white) {
    half h2 = heat * heat;
    return mix(after, own, smoothstep(0.05h, 0.42h, heat)) * heat * 1.35 + white * h2 * h2 * 1.4;
}
/// The hues of somebody's sparkler. The first is gold, rose and violet, the others start elsewhere, so four people write in four colours.
struct Ink { half3 white, first, then, late, last; };
inline Ink ink(int who, thread const Hues &h) {
    Ink i; i.white = h.white; i.last = who == 0 ? h.petrol * 1.5h : who == 1 ? h.rose : h.violet;
    i.first = who == 0 ? h.gold : who == 1 ? h.sea : who == 2 ? h.rose : h.mint; i.then = who == 0 ? h.amber : who == 1 ? h.blue * 1.7h : who == 2 ? mix(h.rose, h.violet, 0.5h) : h.sea; i.late = who == 0 ? h.rose : who == 3 ? h.blue * 1.6h : h.violet;
    return i;
}
/// The way of a line of light through the hues, by its age from 0 to 1.
inline half3 cooling(half k, thread const Ink &i) {
    half3 c = mix(i.white * 1.5h, i.first * 1.35h, smoothstep(0.0h, 0.16h, k));
    c = mix(c, i.then * 1.2h, smoothstep(0.26h, 0.42h, k)); c = mix(c, i.late * 1.15h, smoothstep(0.42h, 0.60h, k));
    return mix(c, i.last, smoothstep(0.62h, 0.86h, k));
}

/// An angle in turns, 0…1, for much less than atan2.
inline float turns(float2 q) {
    float2 a = abs(q); float k = min(a.x, a.y) / max(1e-6, max(a.x, a.y)), s = k * k;
    float r = ((-0.0464964749 * s + 0.15931422) * s - 0.327622764) * s * k + k;
    if (a.y > a.x) r = 1.57079637 - r;
    if (q.x < 0) r = 3.14159274 - r;
    return (q.y < 0 ? TAU - r : r) / TAU;
}
/// Tails glitter: whole behind the head, then grains that drift apart and go out one by one. way is the place along the tail in grains,
/// across the distance from its middle and thin its width.
inline float grains(float spark, float way, float since, float lasts, float across, float thin) {
    float i = floor(way), k = way - i, h = hash11(spark * 7.31 + i * 1.73), g = fract(h * 57.3), old = since / lasts, loose = smoothstep(0.05, 0.7, old);
    float bead = mix(1.0, 4 * k * (1 - k), loose * 0.8), x = across + (g - 0.5) * thin * 3.0 * loose;
    return smoothstep(1.0, 0.4, old / (0.3 + 2.2 * h * h)) * bead * mix(1.0, 0.25 + 2.2 * g * g, loose) * exp(-x * x / (thin * thin));
}

/// Stars of one size on a grid. x light, y a number of its own.
inline float2 star(float2 p, float cells, float share, float px, float t) {
    float2 q = p * cells, i = floor(q); float3 h = hash23(i + 17); if (h.z > share) return 0;
    float2 o = (q - i - 0.5 - (h.xy - 0.5) * 0.7) / cells; float size = max(px * 0.75, 0.0011 * (0.5 + h.z / max(share, 1e-3)));
    return float2(exp(-dot(o, o) / (size * size)) * (0.72 + 0.28 * sin(t * (1 + h.x * 3) + h.y * TAU)), h.x);
}
/// Glitter on a grid that sticks to a tail or a line: round points in uneven places. x light, y a number of its own. share: how many cells have one.
inline float2 speck(float2 g, float seed, float share, float t) {
    float2 cell = floor(g); float3 h = hash23(cell + seed * 1.37); if (h.z > share) return 0;
    float2 o = g - cell - 0.5 - (h.xy - 0.5) * 0.55; float own = fract(h.z * 91.7 + h.x * 13.1), on = fract(own * 7.3 + t * (1.2 + 3 * h.y));
    return float2(exp(-dot(o, o) * mix(16.0, 7.0, own)) * (0.25 + 1.4 * on * on), own);
}

// MARK: - Shells

constant int peony = 0, palm = 1, hoop = 2, twice = 3;
/// from, then and tip are the three hues it runs through while it opens.
struct Shell { float2 at; float size, age, life, tail, seed, grain, fall, count, depth, rise, tilt, drag; int kind, id; bool close; half3 from, then, tip; };

inline half3 hue(thread const Shell &s, half moment) { return mix(mix(s.from, s.then, smoothstep(0.10h, 0.30h, moment)), s.tip, smoothstep(0.45h, 0.95h, moment)); }

/// The big shells. Two rockets leave on every bar, one bursts on the third beat, one on the next bar, so there's one every two beats. Four bars are a
/// phrase: a ring, one close to us, a palm, and one around the dancer that blooms twice. i counts the bursts. This part only says when and where.
inline Shell shell(int i, constant Frame &f) {
    float beat = 1 / max(0.5, f.beat.w); bool main = (i & 1) == 0; int b = ((i - 1) >> 1) & 255, part = b & 3;
    Shell s; s.rise = (main ? 4 : 2) * beat; s.age = (f.beat.y - 2 * i) * beat; s.id = b * 2 + (main ? 1 : 0); s.close = main && (part & 1) == 1;
    float3 r = hash23(float2(s.id, 7.7 + floor(f.time.w * 50))); s.seed = r.y; s.tilt = r.x * 2 - 1; bool two = main && part == 3;
    s.kind = main ? (part == 0 ? hoop : part == 1 ? peony : part == 2 ? palm : twice) : (part == 1 ? palm : part == 3 ? hoop : peony);
    s.at = s.close ? (two ? float2(0.14, 0.26) : float2(-0.14, 0.24)) : float2(((b + s.id) & 1 ? 1 : -1) * (0.09 + 0.10 * r.y), 0.19 + 0.17 * r.z);
    s.size = s.close ? (two ? 0.42 : 0.46) : 0.17 + 0.07 * r.x; s.depth = s.close ? 1.6 : 3 + 4 * r.x; s.tail = r.z;
    return s;
}
/// And this is how it looks.
inline void dress(thread Shell &s, thread const Hues &h, float last, float calm) {
    int way = (s.id * 3 + (s.id >> 4)) & 7; way = way > 4 ? way - 5 : way; bool arms = s.kind == palm;
    s.drag = 2.3 - 0.7 * calm; s.life = min((arms ? 3.0 : s.close || s.kind == twice ? 2.9 : 2.5) * (1 + calm), last); s.count = arms ? 10 : s.kind == twice ? 14 : s.close ? 104 : 66;
    s.tail = arms ? 1.1 : s.kind == twice ? 0.5 : s.kind == hoop ? 0.35 : s.tail < 0.5 ? 0.35 : 0.65; s.fall = arms ? 0.10 : 0.045; s.grain = 0.0010;
    s.from = arms ? h.white : s.kind == twice ? h.white : s.close ? h.petrol : way == 0 ? h.gold : way == 1 ? h.white : way == 2 ? h.petrol : way == 3 ? h.white : h.rose;
    s.then = arms ? h.gold : s.kind == twice ? h.gold : s.close ? h.sea : way == 0 ? h.amber : way == 1 ? h.rose : way == 2 ? h.sea : way == 3 ? h.gold : h.amber;
    s.tip = arms ? h.amber : s.kind == twice ? h.rose : s.close ? h.gold : way == 0 ? h.rose : way == 1 ? h.petrol * 1.5h : way == 2 ? h.gold : way == 3 ? h.gold : h.sea;
}
/// 1 in a very quiet song. Then only the shells on the bar burst, slower, and they live twice as long.
inline float calmly(constant Frame &f) { return 1 - smoothstep(0.24, 0.36, f.mood.x); }
/// Everything burns out within a second when the sound goes.
inline float heard(constant Frame &f) { return smoothstep(0.0, 0.18, f.sound.w); }
/// How much of the big shells there is: none in a held breath and under the willow.
inline float shows(int i, constant Frame &f) { return (1 - f.mood.w) * smoothstep(0.06, 0.0, f.mood.z) * ((i & 1) == 0 ? 1.0 : 1 - calmly(f)) * heard(f); }
/// When the willow goes out, three shells burst quickly after each other, half a beat apart, before the old order comes back.
inline Shell salvo(int j, constant Frame &f, thread const Hues &h) {
    float beat = 1 / max(0.5, f.beat.w), at = 4.5 + 0.5 * j; Shell s; s.kind = peony; s.id = 900 + j; s.close = false; s.age = ((1 - f.mood.z) * 8 - at) * beat; s.rise = beat; s.seed = 0.23 + 0.31 * j; s.tilt = 0.4 * j - 0.4;
    s.at = j == 0 ? float2(-0.15, 0.24) : j == 1 ? float2(0.16, 0.31) : float2(-0.02, 0.37); s.size = 0.17 + 0.025 * j; s.depth = 4 - j; s.drag = 2.6; s.life = (7.5 - at) * beat + 0.3; s.count = 48; s.tail = 0.4; s.fall = 0.045; s.grain = 0.0010;
    s.from = h.white; s.then = j == 0 ? h.gold : j == 1 ? h.rose : h.sea; s.tip = j == 0 ? h.rose : j == 1 ? h.petrol * 1.5h : h.gold;
    return s;
}

/// A sphere of sparks in three slices, the far one small and dim, the near one coming at us, and for a rich picture a small second sphere inside.
inline half3 burst(float2 q, thread const Shell &s, int slices, float px, thread const Hues &hs, float t) {
    float drag = s.drag, open = 1 - exp(-drag * s.age), far = length(q); half3 sum = 0;
    if (far > s.size * open * 1.17 + s.fall * s.age * 0.7 + 4 * px || s.age > s.life) return 0;
    // The whole sphere sinks a little, so tails hang. When a spark came past here says how far. Real sparks clump: the angle is warped a little, so some
    // fly close together and leave holes elsewhere.
    float reach = min(open, far / s.size), when = -log(max(0.02, 1 - reach)) / drag; float2 u = q + float2(0, s.fall * (when - reach / drag));
    float r = length(u), round = turns(u) + s.seed, dense = 1; { float a = TAU * (3 * round + s.seed * 5); round += 0.015 * sin(a); dense = 1 + 0.283 * cos(a); }
    for (int slice = 0; slice < slices; slice++) {
        bool inner = slice == 3;
        float z = inner ? 0.25 : slices == 2 ? slice * 0.9 - 0.45 : (slice - 1) * 0.62, ring = sqrt(1 - z * z), lens, big = s.size * (inner ? 0.40 : 1.0), n = floor(s.count * (inner ? 0.55 : ring));
        float place = fract(round + slice * 0.137) * n, j = floor(place), gap = TAU * r / (n * dense);
        float3 h = hash23(float2(j + slice * 71, s.seed * 913)), v = fract(h.yzx * 97.3 + h.zxy * 13.7);
        z = clamp(z + (h.x - 0.5) * 0.6, -0.95, 0.95); ring = sqrt(1 - z * z); lens = z * 0.42 / s.size;
        float full = big * (0.60 + 0.43 * sqrt(h.y)), a = r / (ring + r * lens) / full;                                                                   // some are slow
        float bend = min(a, 1.1), off = place - j - 0.5 - (h.z - 0.5) * 0.46 - (v.x - 0.5) * (s.kind == palm ? 0.62 : 0.40) * bend * bend, across = off * gap, near = 1 + z * (1.05 + 0.65 * z);   // nothing flies quite straight
        bool blooms = s.kind == twice && s.age > 0.86; float power = 0.28 + 1.9 * v.z * v.z * v.z, fat = px * 0.50 + s.grain * near * (0.35 + 0.65 * power);
        if (abs(off) > 0.5 || abs(across) > (s.kind == palm ? 0.030 * near : blooms ? s.size * 0.36 : fat * 2.4)) continue;                     // black between two sparks, most of the picture
        float ends = s.life * (v.y < 0.16 ? 0.30 : 0.50 + 0.50 * h.z), left = 1 - s.age / ends; if (left <= 0) continue;                        // some are late, and some break off early
        float lag = 0.09 * v.x * v.x, age = s.age - lag;
        float e0 = (1 - open) * (1 + drag * lag * (1 + 0.5 * drag * lag));
        float open2 = age > 0 ? saturate(1 - e0) : 0.0, head = ring * full * open2 / (1 - lens * full * open2), dr = r - head;
        if (!blooms && dr > fat * 3.0) continue;
        float moment = a < 0.9999 && dr < 0 ? -log(max(1e-4, 1 - a)) / drag : age + 1.0, since = age - moment;
        float edge = smoothstep(px * 0.8, px * 3.0, gap);
        half3 now = inner ? s.tip : hue(s, s.age + 0.12), after = mix(now * 0.10, hs.violet * 0.34, 0.7);
        if (s.kind == palm) {
            // Thick arms: a bright vein, and around it a brush of glitter that widens and thins out as it hangs.
            float wide = (0.0016 + 0.0070 * smoothstep(0.0, 1.2, since)) * near * (0.55 + 0.75 * h.y), x = across / wide;
            if (abs(x) > 2.4) continue;
            float2 g = speck(float2(r, across) / (px * 2.9) + float2(0, j * 57), slice * 31 + s.seed * 50, since > 0 && a < 1 ? 0.85 * exp(-x * x * 0.9) * exp(-since / 1.3) : 0.0, t); float dust = g.x;
            float vein = since > 0 && a < 1 ? exp(-x * x * 7) * exp(-since * 2.6) : 0, cool = saturate(since / 1.8);
            sum += (mix(mix(hs.white, hs.gold, smoothstep(0.0, 0.25, cool)), mix(hs.rose, hs.violet, smoothstep(0.5, 1.0, cool)), smoothstep(0.35, 0.8, cool)) * dust * 1.7 + burn(0.9 * vein, hs.gold, after, hs.white) * 1.2) * edge * saturate(left * 2.5) * min(1.6, near);
            fat = px * 0.8 + 0.0022 * near; sum += burn(saturate(left * 1.6), hs.gold, after, hs.white) * exp(-(across * across + dr * dr) / (fat * fat)) * 1.3;
            continue;
        }
        if (blooms) {
            // The second bloom: every spark is a small shell of its own.
            float b = s.age - 0.86 - 0.16 * v.x, wide = s.size * 0.27 * (1 - exp(-3.6 * max(0.0, b))) * (0.6 + 0.6 * h.y); float2 m = float2(across, dr); float rr = length(m);
            if (b > 0 && rr < wide * 1.05 + 3 * px && rr < gap * 0.5) {
                float fade = saturate(1.1 - b / (0.9 + 0.6 * h.z)), w = px * 0.62 + 0.0002 * near, dots = 0;
                for (int ply = 0; ply < 2; ply++) {
                    float m9 = 11 + 6 * ply, c = fract(turns(m) + h.x + ply * 0.31) * m9, i = floor(c), g = hash11(i * 5.3 + j * 17 + slice * 131 + ply * 57), e = fract(g * 71.3), arc = (c - i - 0.5 - (g - 0.5) * 0.7) * TAU * rr / m9, tip = wide * (0.30 + 0.70 * fract(g * 29.3));
                    float ray = rr < tip ? exp(-(tip - rr) / (wide * 0.12)) * 0.45 : 0; dots += (exp(-arc * arc / (w * w)) * ray + exp(-(arc * arc + (rr - tip) * (rr - tip)) / (w * w * 1.5)) * (0.3 + 1.6 * e * e)) * step(0.40, e) * step(0.15, fract(g * 13.7 + t * 5 * smoothstep(0.4, 0.9, b)));
                }
                sum += burn(fade * 0.92, mix(s.then, s.tip, smoothstep(0.1, 0.6, b)), after, hs.white) * dots * min(1.8, near);
            }
        }
        float thin = px * 0.45 + s.grain * 0.38 * near;
        float lasts = s.tail * (0.35 + 1.3 * v.y);
        if (since > 0 && a < 1 && since < lasts * 3.2 && abs(across) < thin * 3.6) {
            float taper = exp(-since * 1.5 / lasts);
            float tail = grains(j + slice * 91, r / (px * 3.0), since, lasts * 1.7, across, thin * (0.30 + 0.80 * taper)) * (0.55 * exp(-since * 14) + 0.60 * taper);
            sum += burn(saturate(left * 1.3) * tail * (0.42 + 0.58 * min(power, 1.4)), hue(s, moment), after, hs.white) * edge * min(1.7, near) * 1.15;
        }
        if (blooms || abs(dr) > fat * 3.0) continue;
        float flicker = mix(1.0, 1.9 * step(0.5, fract(h.x * 17 + t * (6 + 6 * h.y))), smoothstep(0.42, 0.12, left));
        sum += burn(saturate(left * 1.3), now, after, hs.white) * exp(-(across * across + dr * dr) / (fat * fat)) * power * min(2.0, near) * 1.05 * flicker;
    }
    return sum;
}

/// A ring of sparks that lies askew in space, with a small round shell in its middle.
inline half3 ring(float2 q, thread const Shell &s, float px, thread const Hues &hs, float t) {
    float drag = s.drag * 0.87, open = 1 - exp(-drag * s.age), lift = 0.30 + 0.24 * abs(s.tilt), deep = sqrt(1 - lift * lift); half3 sum = 0;
    if (length(q) > s.size * 1.5 || s.age > s.life) return 0;
    float2 g = turn(s.tilt * 0.75) * (q + float2(0, s.fall * s.age * 0.6)); float lens = 0.42 * deep / s.size, y = g.y / (lift + lens * g.y); float2 m = float2(g.x * (1 - lens * y), y);
    float r = length(m), n = 58; if (r > s.size * open * 1.16 + 0.01) return 0;
    float place = turns(m) * n, j = floor(place); float2 way = m / max(1e-4, r); float stretch = length(float2(way.x, way.y * lift)), near = exp(-1.0 * way.y * deep);
    float3 h = hash23(float2(j, s.seed * 517)); float full = s.size * 1.12 * (0.93 + 0.09 * h.y), a = r / full, ends = s.life * (0.55 + 0.45 * h.z), left = 1 - s.age / ends;
    float across = (place - j - 0.5 - (h.x - 0.5) * 0.6) * TAU * r / n * lift / stretch, dr = (r - full * open) * stretch, moment = -log(max(1e-4, 1 - a)) / drag, since = s.age - moment;
    float fat = px * 0.55 + s.grain * near * 1.15, thin = px * 0.5 + s.grain * 0.4 * near;
    if (left > 0 && abs(across) < fat * 2.4) {
        half3 now = hue(s, s.age + 0.1), after = mix(now * 0.10, hs.violet * 0.34, 0.7);
        if (since > 0 && a < 1 && since < s.tail * 3.2) sum += burn(saturate(left * 1.3) * grains(j, r / (px * 3.0), since, s.tail * 1.7, across, thin) * exp(-since * 1.3 / s.tail), hue(s, moment), after, hs.white) * near;
        if (abs(dr) < fat * 3.0) sum += burn(saturate(left * 1.35), now, after, hs.white) * exp(-(across * across + dr * dr) / (fat * fat)) * (0.5 + 1.2 * h.z) * min(2.0, near) * 1.2;
    }
    return sum;
}

/// What stays in the air when the sparks are gone: dust that sinks and keeps twinkling in all the hues of its shell.
inline half3 glitter(float2 q, thread const Shell &s, float px, thread const Hues &hs, float t) {
    float here = smoothstep(0.7, 1.6, s.age) * smoothstep(s.rise + 4.2, 2.2, s.age); if (here < 0.01) return 0;
    float2 qs = q + float2(0, 0.035 * s.age); const float n = 78; float2 g = qs * n, cell = floor(g); float3 h = hash23(cell + s.seed * 77);
    if (h.z > 0.24) return 0;
    float r = length(q) / (s.size * (1 + 0.10 * s.age));
    if (r > 1.05 || h.z > 0.24 * smoothstep(1.05, 0.55, r) * smoothstep(0.05, 0.45, r)) return 0;
    float2 m = (g - cell - 0.5 - (h.xy - 0.5) * 0.7) / n; float w = px * (0.48 + 0.30 * h.y); if (dot(m, m) > 6 * w * w) return 0;
    float beat = sin(t * (3 + 6 * h.x) + h.y * 40), on = beat * beat; on *= on; on *= on;
    float pick = fract(h.z * 191.7);
    return (pick < 0.55 ? hs.gold : pick < 0.68 ? s.then : pick < 0.78 ? s.tip : hs.white) * on * here * exp(-dot(m, m) / (w * w)) * 1.7;
}

/// The way up. It slows down as it climbs, and everything it leaves behind knows how long it has been there.
inline half3 rocket(float2 q, thread const Shell &s, constant Frame &f, float px, thread const Hues &hs) {
    float2 from = float2(s.at.x * 0.45, f.veil.z - 0.05) - s.at; if (s.close) from = float2(s.at.x * 0.8, -0.62) - s.at;
    float up = min(1.0, 1 + s.age / s.rise), high = 1 - (1 - up) * (1 - up), v = 1 - q.y / from.y; if (v < -0.02 || v > high + 0.05) return 0;
    float bend = from.x * (1 - v) * (1 + 0.4 * v) + (s.close ? 0.004 * sin(v * 21) * v : 0), dx = q.x - bend, dy = (high - v) * from.y, passed = 1 - sqrt(max(0.0, 1 - v)), since = (up - passed) * s.rise + max(0.0, s.age);
    float size = s.close ? 1 : 0, thin = px * 0.55 + 0.0005 * v + 0.0010 * size, wide = thin + size * 0.011 * smoothstep(0.0, 0.9, since); half3 sum = 0;
    if (abs(dx) > wide * 2.6) return 0;
    if (v < high && v > 0) {
        float vein = exp(-dx * dx / (thin * thin)) * exp(-since * (s.close ? 3.2 : 2.4)) * (0.55 + 0.9 * hash11(floor(v * 130) + s.seed * 91));
        sum += burn(vein * 0.75, hs.gold, hs.violet * 0.25, hs.white);
        if (s.close) {
            float x = dx / wide; float2 g = speck(float2(dx, q.y + since * since * 0.02) / (px * 3.0), 3, 0.75 * exp(-x * x) * exp(-since * 1.2), f.time.x);
            sum += cooling(saturate(since / 1.6), ink(0, hs)) * g.x * 1.5;
        }
    }
    float w = px * (1.25 + 1.8 * size); sum += hs.white * exp(-(dx * dx + dy * dy) / (w * w)) * 2 * step(s.age, 0.0);
    return sum * smoothstep(0.0, 0.08, up);
}

/// The finale. Six layers of sparks, two of them half as long, so lengths differ. A spark is a tiny white-hot point; its tail is brightest and widest
/// right behind the tip and tapers thinly inward to nothing, leaving single grains from 6.2 s that cool from gold through rose and violet into petrol.
/// Gravity droops the trajectories downward, especially the lower skirt.
constant float4 layers[6] = { float4(-0.72, 1.00, 92, 0.35), float4(-0.25, 0.94, 118, 0.7), float4(-0.45, 0.52, 66, 0.5), float4(0.20, 0.48, 76, 0.9), float4(0.42, 1.00, 96, 1.2), float4(0.76, 0.98, 28, 2.4) };   // towards us, speed, how many, how near
inline half3 willow(float2 p, float age, float life, int first, int last, float px, thread const Hues &hs, float t) {
    const float drag = 2.5, size = 0.56, fall = 0.24;
    half3 sum = 0; float far = length(p), end = exp(-drag * age), sunk = fall * (age - (1 - end) / drag); float2 now = p + float2(0, sunk);
    if (length(now) > size * 1.9 * (1 - end) + sunk + 0.02) return 0;
    for (int slice = first; slice < last; slice++) {
        float4 l = layers[slice]; float z = l.x, ring = sqrt(1 - z * z), n = l.z, near = l.w, lens = z * 0.75, speed = size * l.y, j = 0, keep = 0, miss = 0, slow = 0, side = 0, dense = 1, widest = speed * 1.13 * (1 - end);
        if (length(p + float2(0, clamp(-p.y, 0.0, sunk))) * (1 - lens * widest) > ring * widest + 0.006 * near) continue;
        float s = min(age, -log(max(0.05, 1 - far / (ring + far * lens) / speed)) / drag); float2 u = p; float3 h = 0;
        for (int pass = 0; pass < 2; pass++) {
            for (int i = 0; i < 2; i++) {
                slow = exp(-drag * s);
                float a = speed * (1 - slow), da = speed * drag * slow, g = fall * (s - (1 - slow) / drag), dg = fall * (1 - slow);
                u = p * (1 - lens * a) + float2(0, g); side = max(1e-4, length(u));
                float dF = ring * da - (u.y * dg - dot(u, p) * lens * da) / side; miss = ring * a - side;
                s = clamp(s - miss / max(0.03, dF), 0.0, age + 0.3);
            }
            // Clumps and gaps: the angle is warped, so some fly together and others leave a hole.
            // dense says how much closer together they are here, and every width has to know it, or round sparks turn into bars.
            float round = turns(u) + slice * 0.173, a3 = TAU * (3 * round + slice * 0.37), a8 = TAU * (8 * round + slice * 0.71); dense = 1 + 0.32 * cos(a3) + 0.32 * cos(a8); round += 0.017 * sin(a3) + 0.0064 * sin(a8);
            float place = fract(round) * n;
            if (pass == 0) { j = floor(place); h = hash23(float2(j + slice * 157, 5.1)); speed *= 0.80 + 0.32 * h.y; }
            else keep = place - j - 0.5 - (h.z - 0.5) * 0.55;
        }
        float3 v = fract(h.yzx * 97.3 + h.zxy * 13.7); float ends = life * (0.62 + 0.38 * v.x), left = 1 - age / ends, since = age - s;
        if (left <= 0 || abs(miss) > 0.012 || abs(keep) > 0.5 || v.y < 0.12) continue;
        float2 d = u / side, way = d * ring * speed * drag * slow - float2(0, fall * (1 - slow)); float pace = length(way), straight = abs(dot(d, way)) / max(1e-4, pace), gap = TAU * side / (n * dense);
        float across = keep * gap * max(0.3, straight), power = 0.30 + 1.9 * v.z * v.z * v.z, late = max(0.0, since);
        float up = mix(1.0, smoothstep(0.45, 0.85, straight), smoothstep(0.0, 0.3, d.y)), alive = saturate(left * 2.6) * up;
        // Gold leads (~48%), with rose (~22%), violet (~16%), petrol (~9%) and white-gold (~5%) tips from the very start of the drop.
        half3 tip = v.y < 0.48 ? hs.gold : v.y < 0.70 ? hs.rose : v.y < 0.86 ? hs.violet * 1.45h : v.y < 0.95 ? hs.petrol * 1.8h : hs.white;
        // The head: a tiny white-hot burning point, never blunt. Near ones soften slightly.
        float big = px * 0.56 + 0.00080 * near * (0.45 + 0.55 * power), soft = min(1.0, px * 2.5 / big), shrinks = 1 - lens * speed * (1 - end), out = ring * speed * (1 - end) - length(p * shrinks + float2(0, sunk)), aside = keep * gap, core = exp(-(aside * aside + out * out) / (big * big * shrinks * shrinks)), sparkle = mix(1.0, 0.35 + 1.3 * step(0.45, fract(v.x * 17 + t * (5 + 5 * v.z))), smoothstep(0.55, 0.2, left));
        sum += (hs.white * core * core * 2.0 + tip * core * 1.25) * saturate(left * 2.6) * soft * (0.55 + 0.6 * power) * sparkle;
        if (since <= 0) continue;
        // Its tail: brightest and widest right behind the point, tapering thinly inward to nothing.
        float lasts = (0.032 + 0.115 * v.x * v.x + 0.08 * smoothstep(0.3, 1.2, age)) * (0.7 + 0.5 * power), fade = exp(-late / lasts), thin = px * 0.30 + (big * 0.88 - px * 0.30) * fade * fade;
        half3 tailCol = v.y < 0.48 ? mix(hs.amber, hs.gold, half(fade)) : mix(hs.gold, tip, 0.72h);
        sum += tailCol * fade * exp(-across * across / (thin * thin)) * alive * soft * (0.45 + 0.7 * power) * 1.25;
        // What it leaves: glitter grains starting by 6.2 s, each with its own brightness, twinkle, and cooling path.
        float run = (speed * (1 - slow) + fall * s) / (px * 2.3), i = floor(run), k = run - i, g = hash11((j + slice * 177) * 7.31 + i * 1.73), e = fract(g * 57.3), f = fract(g * 311.7);
        if (e > 0.65) continue;
        float x = across + (f - 0.5) * (px * 2.3 + 0.010 * smoothstep(0.0, 1.5, late)) * min(1.6, near), w = px * (0.42 + 0.30 * f) * min(1.8, 0.7 + 0.35 * near), stays = smoothstep(1.0, 0.55, late / (0.14 + 2.9 * g * g * g + 0.5 * g));
        float o = (k - 0.5) * px * 2.3, twinkle = 0.28 + 1.55 * step(0.48, fract(g * 31 + t * (2.5 + 4 * f)));
        half3 cools = v.y < 0.48
            ? mix(mix(hs.gold, hs.amber, smoothstep(0.18, 0.60, late)), mix(hs.rose, hs.petrol * 1.6h, smoothstep(1.15, 1.95, late)), smoothstep(0.55, 1.25, late))
            : v.y < 0.70 ? mix(hs.rose, hs.violet * 1.35h, smoothstep(0.25, 1.15, late))
            : v.y < 0.86 ? mix(hs.violet * 1.45h, hs.petrol * 1.8h, smoothstep(0.25, 1.15, late))
            : mix(hs.petrol * 1.8h, hs.sea, smoothstep(0.25, 1.05, late));
        float early = 0.75 + 0.65 * smoothstep(0.14, 0.28, age) + 0.55 * smoothstep(1.0, 2.2, age);
        sum += cools * exp(-(x * x + o * o) / (w * w)) * stays * twinkle * alive * smoothstep(0.012, 0.055, late) * (0.45 + 0.75 * f) * smoothstep(px * 0.7, px * 2.2, gap) * early;
    }
    return sum;
}
/// Dust that flies out with the willow, in between its sparks, and keeps glittering.
inline half3 dust(float2 q, float age, float px, thread const Hues &hs, float t) {
    float open = 0.56 * (1 - exp(-2.5 * age)); q.y += 0.24 * (age - open / 1.4); float r = length(q) / max(0.02, open); if (r > 1.08) return 0;
    const float n = 38; float2 g = q / max(0.02, open) * n, cell = floor(g); float3 h = hash23(cell + 7), v = fract(h.zxy * 57.1 + 0.2); if (h.z > 0.58 * smoothstep(1.08, 0.75, r) * smoothstep(0.08, 0.55, r)) return 0;
    float2 m = (g - cell - 0.5 - (h.xy - 0.5) * 0.7) * open / n; float w = px * (0.45 + 0.40 * v.x * v.x), on = fract(v.y + t * (1.5 + 3 * v.z)); on *= on; on *= on;
    return (v.x < 0.45 ? hs.gold : v.x < 0.68 ? hs.rose : v.x < 0.84 ? hs.violet * 1.45h : v.x < 0.94 ? hs.petrol * 1.8h : hs.white) * on * exp(-dot(m, m) / (w * w)) * 2.5 * smoothstep(0.03, 0.18, age) * exp(-age * 0.28);
}

/// The tips of the willow crackle before it goes out: hundreds of white flashes of 60 ms, each at a time of its own.
inline half3 crackle(float2 q, float age, float life, float px, thread const Hues &hs) {
    float open = 0.56 * (1 - exp(-2.5 * age)); q.y += 0.24 * (age - open / 1.4); float r = length(q) / open; if (r < 0.35 || r > 1.12) return 0;
    const float n = 62; float2 g = q * n, cell = floor(g); float3 h = hash23(cell + 19); if (h.z > 0.40) return 0;
    float2 m = (g - cell - 0.5 - (h.xy - 0.5) * 0.7) / n; float w = px * (0.6 + 1.2 * h.z), now = (age - life * (0.40 + 0.40 * fract(h.z * 71.3 + h.x))) / 0.028;
    return (h.y < 0.7 ? hs.white : h.y < 0.88 ? hs.gold : hs.rose) * exp(-dot(m, m) / (w * w) - now * now) * 3.0;
}
/// The held breath: a shell before it bursts. It draws together, its core gets lighter, and sparks fall into it.
inline half3 breath(float2 q, float hush, float t, float px, thread const Hues &hs) {
    float r2 = dot(q, q); if (r2 > 0.08) return 0; float size = mix(0.15, 0.065, hush * hush), beats = 0.92 + 0.08 * sin(t * 23) * sin(t * 7.1);
    half3 c = (hs.rose * 0.20 * exp(-r2 / (size * size)) + hs.gold * 0.40 * exp(-r2 / (size * size * 0.30)) + hs.white * 1.4 * hush * exp(-r2 / 0.00035)) * hush * beats;
    for (int i = 0; i < 16; i++) {
        float3 h = hash23(float2(i, 61)); float k = fract(t * (0.55 + 0.5 * h.x) + h.y), far = (0.10 + 0.16 * h.z) * (1 - k * k), a = h.x * 41 + k * 0.7; float2 d = float2(cos(a), sin(a)), o = q - d * far;
        float along = saturate(dot(o, d) / 0.018); o -= d * along * 0.018; c += mix(hs.violet, hs.gold, k) * exp(-dot(o, o) / (px * px * 0.7)) * (1 - along) * smoothstep(0.0, 0.25, k) * hush * 1.6;
    }
    return c;
}

// MARK: - Where the light comes from

/// The brightest thing right now: xy its place, z its strength. For the side of the body that shines.
inline float3 sun(constant Frame &f, thread const Hues &h, thread half3 &colour) {
    float3 sum = float3(-0.24, -0.14, 1) * 0.10; colour = h.amber * 0.10; int newest = int(floor(f.beat.y / 2)) + 512;
    Shell s = shell(newest, f); s.age += 1024 / max(0.5, f.beat.w);
    float e0 = shows(newest, f) * smoothstep(0.0, 0.05, s.age) * exp(-s.age * 1.5);
    half3 sc = s.close ? h.sea : ((s.id & 1) ? h.rose : h.gold);
    sum += float3(s.at * e0, e0); colour += sc * e0;
    float age = (1 - f.mood.z) * 8 / max(0.5, f.beat.w), e = f.mood.z > 0.002 ? 2 * exp(-age * 0.8) * heard(f) : 0.0; sum += float3(0, 0.13, 1) * e; colour += h.gold * e;
    colour /= sum.z; return float3(sum.xy / sum.z, saturate(sum.z));
}

// MARK: - Writing in the air (sparkler trails built on kit ink())

/// Moving hands leave a brief white-hot sparkler flash that immediately breaks into single sparks flying off sideways,
/// sinking gently and dying out one by one — never a blunt glowing stick.
inline half3 sparkler_trails(float2 p, constant Frame &f, thread const Hues &hs, bool rich) {
    half3 all = 0; int count = hands(f); float t = f.time.x;
    for (int h = 0; h < count; h++) {
        // Ultra-lean 3-segment pre-cull (4 trail loads) before calling space::ink().
        constant float4 *tr = f.trail + h * 16;
        float4 p0 = tr[0], p1 = tr[5], p2 = tr[10], p3 = tr[15];
        float fastest = max(max(p0.z >= 0 ? p0.w : 0.0, p1.z >= 0 ? p1.w : 0.0), max(p2.z >= 0 ? p2.w : 0.0, p3.z >= 0 ? p3.w : 0.0));
        if (fastest < 0.14) continue;
        float minD2 = 9.0;
        if (p0.z >= 0 && p1.z >= 0) { float2 v = p1.xy - p0.xy, o = p - p0.xy; o -= v * saturate(dot(o, v) / max(1e-7, dot(v, v))); minD2 = min(minD2, dot(o, o)); }
        if (p1.z >= 0 && p2.z >= 0) { float2 v = p2.xy - p1.xy, o = p - p1.xy; o -= v * saturate(dot(o, v) / max(1e-7, dot(v, v))); minD2 = min(minD2, dot(o, o)); }
        if (p2.z >= 0 && p3.z >= 0) { float2 v = p3.xy - p2.xy, o = p - p2.xy; o -= v * saturate(dot(o, v) / max(1e-7, dot(v, v))); minD2 = min(minD2, dot(o, o)); }
        if (minD2 > 0.0020) continue;
        float3 k = space::ink(p, f, h);
        if (k.x + k.z < 0.010) continue;
        Ink own = ink(h / 2, hs); float age = k.y;
        // Ultra-brief fractured hot spark right at the moving tip — dissolves immediately so fast swipes never look like sticks.
        float fresh = k.x * exp(-age * 20.0) * (0.08 + 0.14 * k.z);
        half3 col = cooling(half(age), own);
        all += mix(hs.white * 1.3h, own.first, half(smoothstep(0.0, 0.14, age))) * fresh;
        // Crisp sparkler grains from kit ink(), cooling through gold -> rose -> violet -> petrol.
        all += col * k.z * 4.4 + hs.white * k.z * exp(-age * 5.0) * 1.5;
        // Lively spray of individual sparks flying sideways off the path and winking out one by one.
        if (rich) {
            float envelope = smoothstep(0.012, 0.12, k.x + k.z * 2.5) * smoothstep(0.004, 0.04, age);
            if (envelope > 0.01) {
                float2 q = (p + float2(0, 0.062 * age * age)) * 165.0;
                float2 cell = floor(q), o = q - cell - 0.5;
                float3 r = hash23(cell + float2(h * 19.3, 11.7));
                if (r.z < 0.68) {
                    float life = 0.12 + 0.88 * r.z * r.z;
                    float alive = smoothstep(life, life * 0.35, age);
                    if (alive > 0.01) {
                        float2 dir = (r.xy - 0.5) * 0.95;
                        float2 m = o - dir * (0.28 + 0.72 * age);
                        float dot2 = dot(m, m);
                        float twinkle = 0.28 + 1.70 * step(0.42, fract(t * (7.0 + 9.0 * r.x) + r.y * 17.0));
                        half3 scol = cooling(half(saturate(age * 0.85 + 0.28 * (1.0 - alive))), own);
                        all += (scol + hs.white * 0.40h * half(exp(-age * 6.0))) * exp(-dot2 * 24.0) * alive * envelope * twinkle * 2.7;
                    }
                }
            }
        }
    }
    return all;
}

// MARK: - Back

float4 back(float2 p, constant Frame &f, texture2d<float> noise) {
    float t = f.time.x, px = f.view.y * 2, bps = max(0.5, f.beat.w), beats = f.beat.y, energy = f.mood.x, hush = f.mood.w, drop = f.mood.z;
    Hues hs = hues(f); bool rich = f.view.w > 0.6;
    half3 fire = 0, lit = 0; float smoke = 0; float2 lamp = 0; float lamps = 1e-3;

    float calm = calmly(f), last = (!rich ? 3.9 : calm > 0.5 ? 7.8 : 5.8) / bps; float2x2 roll = turn(f.eye.z); int newest = int(floor(beats / 2)) + 512;   // nothing may live longer than this loop looks back
    bool three = drop > 0.06; int shells = three ? (rich ? 3 : 2) : (calm > 0.5 ? 3 : 2);
    // The newest bursts. Keep loop compact so GPU register pressure stays low.
    for (int j = 0; j < shells; j++) {
        int i = newest - j;
        float on = three ? smoothstep(0.06, 0.16, drop) * heard(f) : shows(i, f); if (on < 0.004) continue;
        Shell s; if (three) s = salvo(j, f, hs); else { s = shell(i, f); s.age += 1024 / bps; } if (s.age < 0) continue;   // counted from 512, so it never falls below 0
        float2 q = roll * (p + f.eye.xy / s.depth) - s.at; float r2 = dot(q, q); if (j > 1 && r2 > s.size * s.size * 2.25) continue;
        if (!three) dress(s, hs, last, calm);
        float r = sqrt(r2), riseIn = smoothstep(0.0, 0.08, s.age);
        float env = (j < 2 || three) ? exp(-s.age * 2.0) * on * riseIn * (s.close ? 1.45 : 1.0) : 0.0; half3 glows = hue(s, s.age) * env; lamp += s.at * env; lamps += env;
        // Light travels: a cloud further off lights up a little later. Close bursts wash the dancer in their colour.
        lit += glows * smoothstep(0.0, 0.05, s.age - r * 0.28) / (1 + r2 * r * (s.close ? 160 : 420));
        if (r < s.size * 1.5) {
            float open = 1 - exp(-s.drag * s.age), rad = s.size * open * 1.18 + s.fall * s.age * 0.7 + 4 * px;
            if (s.age <= s.life && r < rad) {
                if (s.kind == hoop) { fire += on * ring(q, s, px, hs, t); s.size *= 0.42; s.count = 26; s.from = s.tip; s.then = hs.gold; s.tip = hs.white; }
                fire += on * burst(q, s, (j == 0 && rich) ? 2 : 1, px, hs, t);
                if (s.kind == hoop) s.size /= 0.42;
            }
            if (j > 0 && rich && s.age > 0.7 && r < s.size * (1.06 + 0.11 * s.age)) fire += on * glitter(q, s, px, hs, t);
            if (r < 0.08) fire += on * burn(exp(-s.age * 5.5), s.from, s.from * 0.3, hs.white) * smoothstep(-0.02, 0.04, s.age) * exp(-r2 * 2600) * 1.3;
            if (s.close && r < 0.45) fire += on * glows * exp(-r2 * 18) * 0.08;
            smoke += smoothstep(0.05, 0.9, s.age) * smoothstep(last, last * 0.45, s.age) * glow(r, s.size * 1.45) * (s.close ? 1.35 : 1.15);
        }
    }
    // Two rockets on their way, and the trail of the one that just burst.
    for (int j = -2; j < 1; j++) {
        int i = newest - j; if (j == -2 && (i & 1)) continue;                                                        // the one after next hasn't left yet
        float on = shows(i, f); if (drop > 0.002 && (j == -2 || drop < 0.12)) on = max(on, smoothstep(0.30, 0.20, drop) * step(1.0, float(-j)) * heard(f)); if (on < 0.004) continue;
        Shell s = shell(i, f); s.age += 1024 / bps; float2 q = roll * (p + f.eye.xy / s.depth) - s.at; if (s.age < 0.55 && abs(q.x) < 0.08) fire += on * rocket(q, s, f, px, hs);
    }

    // MARK: The finale, a golden willow behind the dancer, and a wave of colour that runs out through the haze.
    float2 sky = p - float2(0, 0.10); float wave = 0;
    if (drop > 0.002) {
        float age = (1 - drop) * 8 / bps + 0.04, on = heard(f); float2 q = roll * (p + f.eye.xy / 3) - float2(0, 0.13); float r2 = dot(q, q), r = sqrt(r2), at = age * 0.62, wide = 0.07 + 0.10 * age, side = (r - at) / wide;
        fire += (willow(q, age, 8 / bps, rich ? 0 : 1, rich ? 6 : 5, px, hs, t) + dust(q, age, px, hs, t)) * smoothstep(0.0, 0.12, drop) * on + crackle(q, age, 8 / bps, px, hs) * on;
        fire += hs.white * exp(-r2 / 0.0004) * exp(-age * 9) * 2.2 * on;                                             // the first picture: one white point
        wave = exp(-side * side) * smoothstep(0.0, 0.15, age) * exp(-age * 1.1);
        half3 key = mix(mix(hs.gold, hs.rose, smoothstep(0.08, 0.28, r)), mix(hs.violet * 1.35h, hs.petrol * 1.65h, smoothstep(0.42, 0.64, r)), smoothstep(0.24, 0.44, r));
        float e = smoothstep(0.0, 0.06, age) * exp(-age * 0.9) * on;
        lit += hs.gold * e * 1.0 / (1 + r2 * r * 90) + key * wave * 1.3; lamp += float2(0, 0.13) * e * 2; lamps += e * 2;
        fire += hs.gold * half3(1.0, 0.72, 0.42) * exp(-age * 3.2) * exp(-r2 / ((0.02 + 0.45 * age) * (0.02 + 0.45 * age) + 1e-5) * step(0.0, 0.5 - age) - r2 * 18 * step(0.5, age)) * 0.45;
        smoke += 0.75 * smoothstep(0.1, 0.9, age) * drop * glow(r, 0.55) + wave * 0.55; wave *= on;
    }
    if (hush > 0.01 && drop < 0.002) fire += breath(p - float2(0, 0.10), hush, t, px, hs);

    // MARK: The Earth at night, or the stars above it. After the finale the first light of the new year runs along its edge.
    const float R = 0.86;
    float2 e = layer(p, 60, f) - float2(0.10, f.veil.z - 0.03 - R); float re = length(e), high = re - R, up = max(0.0, high), ground = smoothstep(px * 0.8, -px * 0.8, high), side = e.x / re;
    float dawn = smoothstep(0.55, 0.85, energy) * (1 - smoothstep(0.12, 0.72, drop)), along = abs(side + 0.36), runs = 0.05 + 0.42 * dawn, light = exp(-along * along / (runs * runs)), core = exp(-along * along / (0.0035 + 0.006 * dawn));
    half3 c = 0;
    if (ground < 1) {
        float2 far = layer(p, 400, f);
        float2 q1 = (far + 3.7) * (rich ? 56.0 : 38.0), i1 = floor(q1); float3 h1 = hash23(i1 + 17.0);
        if (h1.z < 0.34) {
            float2 o1 = (q1 - i1 - 0.5 - (h1.xy - 0.5) * 0.7) / (rich ? 56.0 : 38.0);
            float rank = h1.z / 0.34, bright = 0.08 + 0.25 * rank * rank + 0.75 * pow(rank, 10.0);
            float sz = max(px * 0.70, 0.00075 + 0.00075 * bright);
            float tw = 0.72 + 0.28 * sin(t * (1.0 + h1.x * 3.0) + h1.y * TAU);
            float sx = exp(-dot(o1, o1) / (sz * sz)) * bright * tw;
            c = sx * mix(half3(0.62, 0.78, 1.0), hs.gold, 0.8h * step(0.68, h1.x)) * 1.25h;
        }
        // The air: white on the ground, turquoise, blue, and violet where it ends.
        if (high < 0.28) {
            float air = exp(-up * 120), blue = exp(-up * 40), violet = exp(-up * 17), shine = (high - 0.021) / 0.0045, day = 0.42 + 0.58 * exp(-along * along * 4);
            c = c * (1 - air) + (mix(hs.sea, hs.white, 0.35) * air * 0.62 + hs.blue * blue * 0.26 + hs.violet * violet * 0.055) * day + (hs.sea * 0.6 + hs.mint * 0.5) * exp(-shine * shine) * 0.045;
            if (dawn > 0.001 && high < 0.20) c += dawn * light * (hs.gold * exp(-up * 260) * 1.9 + hs.amber * exp(-up * 120) * 0.55 + hs.rose * exp(-up * 55) * 0.20 + hs.violet * exp(-up * 24) * 0.06) + dawn * core * hs.white * exp(-up * 240) * 2.4;
        }
    }
    if (ground > 0) {
        float3 n = float3(e / R, sqrt(max(0.0, 1 - re * re / (R * R))));
        float2 g = turn(0.4) * (n.xz * 1.15 + float2(0, -t * 0.004));
        float land = noise.sample(smooth_repeat, g * 0.62 + 0.31, level(0)).r, haze = noise.sample(smooth_repeat, g * 1.3 + 0.7, level(0)).r, clouds = smoothstep(0.38, 0.80, haze);
        float people = smoothstep(0.46, 0.70, land) * (1 - 0.75 * smoothstep(0.50, 0.75, haze)), clear = smoothstep(0.03, 0.30, n.z);
        // Clouds by moonlight, and in the colour of everything that bursts above them.
        half3 soil = half3(f.colours[0].rgb) * 0.30 + mix(hs.blue, hs.violet, 0.35) * 0.030 * clouds * clear + lit * 0.20 * clouds * (0.35 + 0.65 * clear);
        if (people * clear > 0.004) {
            float web = noise.sample(smooth_repeat, g * 1.9, level(0)).g, streets = noise.sample(smooth_repeat, turn(1.1) * g * 4.7, level(0)).g, towns = noise.sample(smooth_repeat, g * 5.3 + 0.5, level(0)).b;
            float dense = smoothstep(0.46, 0.70, land), w2 = web * web, roads = w2 * w2; roads *= roads * w2; float s2 = streets * streets, busy = s2 * s2; busy *= busy; dense *= dense;
            float lights = (roads * (0.35 + 2.2 * busy) + smoothstep(0.08 + 0.26 * s2, 0.01, towns) * (0.05 + 1.8 * roads + 0.9 * dense * streets)) * people * clear;
            float quarter = smoothstep(0.55, 0.85, noise.sample(smooth_repeat, g * 2.9 + 0.2, level(0)).r);
            soil += mix(mix(hs.gold * half3(1, 0.80, 0.62), quarter > 0.5 ? hs.sea : hs.rose, 0.45 * abs(quarter - 0.5) * 2 * step(0.02, quarter)), hs.white, saturate(lights * 0.5)) * lights * 1.9 * (1 - 0.85 * hush);
        }
        soil += (hs.blue * 0.34 + hs.sea * 0.10 * exp(high * 90)) * exp(high * 30) * (0.35 + 0.65 * exp(-along * along * 4));
        soil += dawn * light * (hs.amber * exp(high * 80) * 0.40 + hs.gold * exp(high * 300) * 1.3) * (0.5 + 0.9 * clouds);
        c = mix(c, soil, ground);
    }

    // MARK: The same night further away. Shells over the horizon on the beats between, and tiny ones over the cities, a whole planet celebrating.
    if (p.y > f.veil.z - 0.08 && p.y < f.veil.z + 0.34) for (int n = 0; n < (rich ? 2 : 1); n++) {
        float id = fmod(floor((beats - 1) / 2) - n + 512, 512.0), age = (beats - 1 - (floor((beats - 1) / 2) - n) * 2) / bps, on = (1 - hush) * heard(f);
        float3 h = hash23(float2(id, 31.3)); on *= smoothstep(-0.06, 0.06, 0.25 + energy - h.z * 0.9);
        if (on < 0.004) continue;
        Shell s; s.kind = peony; s.close = false; s.size = 0.045 + 0.045 * h.x; s.age = age; s.life = min(2.1, (rich ? 4 : 2) / bps); s.tail = 0.35; s.seed = h.z; s.grain = 0.00045; s.fall = 0.02; s.count = 20; s.drag = 2.3;
        s.from = hs.white; s.then = h.y < 0.4 ? hs.gold : h.y < 0.65 ? hs.rose : hs.sea; s.tip = h.y < 0.4 ? hs.rose : h.y < 0.65 ? hs.violet : hs.blue * 1.5;
        float2 q = roll * (p + f.eye.xy / 14) - float2((fmod(id, 2.0) < 1 ? -1 : 1) * (0.12 + 0.14 * h.y), f.veil.z + 0.08 + 0.12 * h.x); float r = length(q), env = on * smoothstep(0.0, 0.05, age) * exp(-age * 2.6);
        if (r < 0.2) lit += s.then * env * 0.25 * (1 / (1 + r * r * 400) - 0.0588);
        float open = 1 - exp(-2.3 * age);
        if (age <= s.life && r < s.size * open * 1.20 + 0.010) fire += on * burst(q, s, 1, px, hs, t) + s.then * env * exp(-r * r * 1500) * 0.16;
    }
    if (rich && high < 0.03 && high > -0.118) {
        const float cell = 0.046; float2 g = float2(side * R + t * 0.0012, high + 0.118) / cell, i = floor(g);
        if (i.y >= 0) {
            float3 h = hash23(i + 41); float age = fmod(beats + floor(h.x * 8), 8.0) / bps, on = smoothstep(-0.05, 0.05, 0.22 + 0.55 * energy + 0.3 * drop - h.z) * (1 - hush) * heard(f);
            if (on > 0.004 && age < 1.6) {
                float2 q = (g - i - 0.5 - (hash22(i + 5) - 0.5) * 0.34) * cell; float r2 = dot(q, q), rad = cell * (0.16 + 0.17 * h.y), open = 1 - exp(-2.3 * age), lim = rad * open * 1.25 + px * 2.5;
                if (r2 < lim * lim) {
                    float r = sqrt(r2), pick = fract(h.z * 37.1); half3 col = pick < 0.4 ? hs.gold : pick < 0.6 ? hs.rose : pick < 0.75 ? hs.violet : pick < 0.9 ? hs.sea : hs.mint;
                    float n = 11, pl = fract(turns(q) + h.x) * n, j = floor(pl), rj = hash11(j * 13.7 + h.x * 71.0);
                    float tip = rad * open * (0.65 + 0.42 * rj), across = (pl - j - 0.5) * TAU * r / n, dr = r - tip, w = px * 0.85, left = saturate(1 - age / 1.5);
                    float ray = r < tip ? exp(-(tip - r) / max(1e-4, rad * 0.28)) * exp(-across * across / (w * w * 0.6)) * 0.65 : 0;
                    float dot1 = exp(-(across * across + dr * dr) / (w * w * 1.3));
                    fire += on * (burn(left, col, hs.violet * 0.3h, hs.white) * (dot1 + ray) * 0.9 + col * smoothstep(0.0, 0.05, age) * exp(-age * 2.6) * (exp(-r2 * 14000) * 0.45 + exp(-r2 * 3500) * 0.05));
                }
            }
        }
    }

    // MARK: Smoke. Every shell leaves some, and the next one lights it from inside, brighter on the side of the light.
    float old = 0.07 * (0.4 + energy) * smoothstep(-0.12, 0.10, p.y), much = saturate(smoke * 0.9 + old);
    if (much * max(lit.r, max(lit.g, lit.b)) > 0.008) {
        float2 air = layer(p, 5, f) * 1.5 + float2(t * 0.006, 0), to = lamp / lamps - p;
        float one = noise.sample(smooth_repeat, air, level(0)).r;
        float puff = rich ? one * 0.62 + noise.sample(smooth_repeat, turn(0.7) * air * 2.03 + 0.17, level(0)).r * 0.38 : one;
        float shade = rich ? saturate(0.50 + (one - noise.sample(smooth_repeat, air + to / (length(to) + 0.05) * 0.045, level(0)).r) * 2.6 + (puff - one) * 0.8) : 0.65;
        float thick = much * smoothstep(0.36, 0.80, puff);
        c = c * (1 - thick * 0.60 * (1 - ground)) + thick * lit * (0.06 + 1.25 * shade * shade) * 0.60;
    }
    if (f.dancer.w > 0.01) fire += sparkler_trails(p, f, hs, rich) * half(f.dancer.w);
    c += fire;
    // Bright, but never so bright that it burns through the dancer.
    float most = max(c.r, max(c.g, c.b)); if (most > 0.9) c *= (0.9 + 0.9 * (1 - exp((0.9 - most) / 0.9))) / most;
    return float4(float3(c), 1);
}

// MARK: - Aura

float4 aura(float d, float2 edge, float2 p, constant Frame &f, texture2d<float> noise) {
    if (d < -0.012 || d > 0.14) return 0;                                                                                        // the dancer covers it
    float px = f.view.y * 2, t = f.time.x, line = 0; Hues hs = hues(f); half3 c = 0;
    // The hands hold sparklers. They burn from the first moment, and the faster the hand the wilder.
    int count = hands(f); float sound = heard(f);
    if (d > -0.002) for (int i = 0; i < count; i++) {
        float4 at = f.trail[i * 16]; if (at.z < 0) { if (i > 1) continue; at = float4(f.hands[i].xy, 0, f.hands[i].z); }
        float2 q = p - at.xy; float r2 = dot(q, q); if (r2 > 0.0121) continue;
        float r = sqrt(r2);
        // Without sound one quiet sparkler stays.
        float wild = (0.55 + 0.45 * smoothstep(0.3, 1.8, at.w) + 0.3 * f.mood.z * f.mood.z) * (1 - 0.6 * f.mood.w) * mix(i == 0 ? 0.45 : 0.0, 1.0, sound); half3 hand = 0; Ink own = ink(i / 2, hs);
        float ang = turns(q);
        for (int k = 0; k < 2; k++) {
            float n = 20 + 10 * k, u = (ang + k * 0.31) * n, j = floor(u); float3 h = hash23(float2(j + 40 * k + 100 * i, floor(t * (12 + 4 * k) + hash11(j + k * 7) * 5))); if (h.z > 0.74) continue;
            float reach = (0.020 + 0.082 * h.y * h.y) * (0.6 + 0.6 * wild) * (1 - 0.22 * k), across = (u - j - 0.5 - (h.x - 0.5) * 0.6) * TAU * r / n, tip = r - reach; if (abs(across) > px * 1.9 || tip > px * 2) continue;
            float crackle = exp(-(across * across + tip * tip) / (px * px * (0.4 + 0.9 * h.x)));
            hand += mix(hs.white, own.first, half(saturate(r * 14))) * exp(-across * across / (px * px * (0.30 + 0.35 * h.y))) * smoothstep(reach, reach * 0.35, r) * 1.05 + (h.z < 0.14 ? own.late : h.z < 0.24 ? hs.sea : h.z < 0.32 ? own.last : hs.white) * crackle * 1.3;
        }
        c += (hand + hs.white * exp(-r2 * 5200) * 0.9 + own.first * exp(-r2 * 900) * 0.30 + own.late * exp(-r2 * 260) * 0.05) * wild * 1.35 * smoothstep(-0.002, 0.002, d);
    }
    if (d < 0.030) {
        // Living light: strong on the side of what burns, in its hue, and flowing through the cold hues on the other.
        // sure is 0 on the seam half way between two edges, where the way back to the outline is a mix of both.
        float wide = max(0.0, d), sure = smoothstep(0.0035, 0.0010, abs(length(p - edge) - abs(d))) * smoothstep(0.030, 0.018, d); half3 shine; float3 lamp = sun(f, hs, shine);
        float faces = facing(d, edge, p, lamp.xy, f), flow = noise.sample(smooth_repeat, edge * 1.4 + float2(t * 0.03, -t * 0.08), level(0)).r, wave = noise.sample(smooth_repeat, edge * 4 + float2(0, t * 0.13), level(0)).r;
        half3 warm = mix(mix(hs.gold, hs.rose, smoothstep(0.42, 0.68, flow)), shine, 0.5), cold = mix(hs.petrol * 1.4h, hs.violet, smoothstep(0.45, 0.70, flow)); if (count > 2) warm = mix(warm, ink(whose(p, f), hs).first, 0.65h);
        float w = 0.0014 + 0.0030 * faces * wave, off = d - 0.0018; line = exp(-off * off / (w * w)) * sure;
        c += mix(cold * 0.22 * (0.3 + 1.1 * wave), warm * (0.30 + 0.80 * lamp.z) * (0.35 + 1.1 * wave), faces) * (1 - 0.75 * f.mood.w) * (line + exp(-wide * 150) * 0.45 * sure);
    }
    return float4(float3(c), saturate(line * 0.4)) * f.dancer.w;
}

// MARK: - Front

float4 front(float2 p, constant Frame &f, texture2d<float> noise) {
    float drop = f.mood.z; if (drop <= 0.002) return 0;
    float t = f.time.x, px = f.view.y * 2; Hues hs = hues(f);
    // Keep foreground willow rays off dancers' bodies and trousers.
    float over = 0; int people = hands(f) / 2;
    for (int i = 0; i < people; i++) {
        float2 fl = i == 0 ? f.feet.xy : f.steps[i].xy, fr = i == 0 ? f.feet.zw : f.steps[i].zw, feet = (fl + fr) * 0.5;
        float2 head = i == 0 ? f.head.xy : f.heads[i].xy; float tall = max(0.22, head.y - feet.y);
        float2 mid = (head + feet) * 0.5 - float2(0, tall * 0.04);
        float2 body = abs(p - mid) / float2(max(0.11, tall * 0.36), tall * 0.68);
        over = max(over, smoothstep(1.12, 0.72, max(body.x, body.y)));
    }
    float clear = 1.0 - 0.92 * over * f.dancer.w;
    half3 c = 0;
    // Sparks of the willow that came our way: framing the sides in depth, never cutting across trousers.
    float age = (1 - drop) * 8 / max(0.5, f.beat.w);
    float slow = exp(-2.4 * age), open = 1 - slow, fell = 0.13 * (age - open / 2.4);
    for (int i = 0; i < 6; i++) {
        float3 h = hash23(float2(i, 12.4)); float side = (i & 1) ? 1.0 : -1.0;
        float near = 1 + (0.5 + 1.5 * h.y) * (1 - exp(-0.7 * age)) * 1.4;
        float2 way = float2(side * (0.20 + 0.13 * h.x), 0.16 + 0.24 * h.z) * (0.95 + 0.25 * h.y);
        float2 at = float2(side * 0.06, 0.14) + (way * open - float2(0, fell)) * near - f.eye.xy * near;
        float2 q = p - at; float blur = px * 0.7 + 0.00020 * near * near * near, tail = (0.018 + 0.028 * h.z) * near, lim = tail + blur * 2.6;
        if (dot(q, q) > lim * lim) continue;
        float2 v = normalize(way * 2.4 * slow - float2(0, 0.13 * open)); float along = dot(q, v), across = dot(q, float2(-v.y, v.x));
        if (abs(across) > blur * 2.6 || along > blur * 2.6 || -along > tail) continue;
        float back = saturate(-along / tail), thin = blur * (1 - 0.65 * back), body = exp(-across * across / (thin * thin)) * (along > 0 ? exp(-along * along / (blur * blur)) : (1 - back) * (1 - back));
        half3 col = i < 3 ? cooling(0.05 + 0.75 * back, ink(0, hs)) : mix(hs.rose, hs.violet * 1.35h, half(back));
        c += col * heard(f) * body * min(1.0, px * 4.5 / blur) * smoothstep(0.2, 0.6, age) * saturate(drop * 3) * (0.8 + 0.4 * step(0.4, fract(t * (5 + 4 * h.x) + h.z)));
    }
    // Never over bodies/trousers or Juju's face.
    c *= clear * smoothstep(0.40, 0.60, length(p - f.juju.xy) / max(0.05, f.juju.z));
    return float4(float3(c), 0);
}

} }
SPACE_WORLD(fireworks)
