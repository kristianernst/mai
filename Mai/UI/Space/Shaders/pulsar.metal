// name: Pulsar
// for: techno, house, trance, drum and bass, EDM
// colours: #02040D #7B42FF #36D4FF #CBEBFF #F7FAFF
// ground: none
// echoes: 0.18
//
// A neutron star hangs over the dancer. Two beams sweep once a bar, its field ticks outwards on every beat, and the lower beam
// rakes over a small dark planet like a spotlight over a stage. Raised hands become poles of their own: the current runs from
// the star through the hands into the planet, and the dancer opens wings of light.
// Nothing here is marched. Field lines, beams, wings and ground are all solved exactly, which is why they stay so sharp.
#include "Space.h"

namespace space { namespace pulsar {

constant float LENS = 1.15;                          // focal length in heights
constant float3 STAR = float3(0, 0.94, 3.4);         // x right, y up, z away from us. z is the depth of layer(), the dancer stands at 1
constant float STAR_R = 0.040;
constant float3 PLANET = float3(0, -3.20, 3.2);
constant float PLANET_R = 2.6;
constant float RING = 0.66;                          // how far from the top of the planet its polar light stands

struct Pose { float3x3 spin, body, field; float up, since, hush, outside; };

inline float3x3 about_y(float a) { float c = cos(a), s = sin(a); return float3x3(float3(c, 0, -s), float3(0, 1, 0), float3(s, 0, c)); }
inline float3x3 about_z(float a) { float c = cos(a), s = sin(a); return float3x3(float3(c, s, 0), float3(-s, c, 0), float3(0, 0, 1)); }

/// Beats that step, with some weight: they start softly, arrive a little too far, and rest until the next one. `speed` is in beats a second.
inline float ticks(float beats, float speed) {
    float whole = floor(beats), part = beats - whole, t = part / max(0.5, speed);
    return whole + 1 - exp(-t * 12) * (cos(t * 12.6) + 0.954 * sin(t * 12.6)) * (1 - part * part * part);
}

/// How the star stands right now. `spin` turns once a bar, the beams are the y of `body`, and `field` hangs on the same axis but turns slowly.
inline Pose pose(constant Frame &f) {
    Pose o;
    float drop = f.mood.z, turnaround = f.beat.z * 2 * M_PI_F, bars = f.beat.y * 0.25;
    o.since = drop > 0 ? (1 - drop) * 8 / max(0.5, f.beat.w) : 99;                       // seconds since the drop
    // Let the held breath lift smoothly instead of snapping the whole screen in one frame.
    o.hush = f.mood.w * (drop > 0 ? smoothstep(0.22, 0.0, o.since) : 1.0);
    // Upright after ~100 ms, swings ~3.5 degrees past and settles within ~300 ms.
    float snap = (1 - exp(-o.since * 13.5) * (cos(o.since * 21.0) + 0.64 * sin(o.since * 21.0))) * smoothstep(0.0, 0.05, o.since);
    o.up = drop > 0 ? snap * smoothstep(0.02, 0.42, drop) : 0;
    float lean = mix(0.16, 0.10, saturate(o.up)), tilt = 0.47 * (1 - o.up), cl = cos(lean), sl = sin(lean);
    // Sixteen bars are one story. From bar 9 another field presses in from outside, so loops tear open and join again.
    // In bars 13 and 14 the whole field turns over, a step on every beat, and in bar 16 it closes.
    float story = fract(bars / 16) * 16, over = saturate((ticks(f.beat.y, f.beat.w) - floor(bars / 16) * 64 - 48) / 8);
    o.outside = (smoothstep(8.0, 9.0, story) - smoothstep(15.0, 16.0, story)) * (1 - saturate(o.up));
    o.spin = about_z(-0.10 * (1 - saturate(o.up))) * float3x3(float3(1, 0, 0), float3(0, cl, sl), float3(0, -sl, cl)) * about_y(turnaround);
    o.body = o.spin * about_z(tilt);
    o.field = o.spin * about_z(tilt + M_PI_F * over * (1 - saturate(o.up))) * about_y(bars * M_PI_F / 5 - turnaround);
    return o;
}

/// Zero-register, zero-Oklab hue helpers that still follow the Director's cover-tinted f.colours.
inline float3 col_cyan(constant Frame &f)   { return mix(f.colours[2].rgb, float3(0.10, 0.96, 0.90), 0.36); }
inline float3 col_ice(constant Frame &f)    { return f.colours[2].rgb; }
inline float3 col_violet(constant Frame &f) { return f.colours[1].rgb; }
inline float3 col_gold(constant Frame &f)   { float3 inv = max(0.0, float3(1.0) - f.colours[2].rgb * 0.65); return mix(float3(1.0, 0.80, 0.30), inv / max(0.1, max(inv.r, max(inv.g, inv.b))), 0.25); }
inline float3 col_rose(constant Frame &f)   { return mix(f.colours[1].rgb, float3(1.0, 0.42, 0.78), 0.45); }
inline float3 col_teal(constant Frame &f)   { return mix(f.colours[2].rgb, float3(0.10, 0.92, 0.56), 0.55); }

inline float3 sample_hue(constant Frame &f, float u, float white) {
    float3 c = u < 0.35 ? mix(col_cyan(f), col_ice(f), saturate(u / 0.35))
                        : mix(col_ice(f), col_violet(f), smoothstep(0.45, 1.0, u));
    return mix(c, float3(1), saturate(white));
}
inline float3 gilded_fast(constant Frame &f, float3 own, float much) {
    if (much <= 0.001) return own;
    return mix(mix(own, col_gold(f), smoothstep(0.35, 0.75, much)), float3(1), 2.3 * much * (1 - much));
}
/// Fast prismatic spectrum without Oklab cost (-1 rose .. +1 violet through gold, green, cyan).
inline float3 prism_rgb(float x, float white) {
    float t = smoothstep(-0.95, 0.95, x);
    float3 rgb = 0.52 + 0.48 * cos(6.28318 * (t * 0.82 + float3(0.02, 0.33, 0.65)));
    return mix(rgb / max(0.1, max(rgb.r, max(rgb.g, rgb.b))), float3(1), saturate(white));
}

/// Where a place in space is in the picture.
inline float2 seen(float3 at, constant Frame &f) { return (transpose(turn(f.eye.z)) * at.xy * LENS - f.eye.xy) / at.z; }

/// Everybody who dances: the middle of the body and how tall they are. 0 is the one Juju dances with.
inline float2 middle(int who, constant Frame &f) { return who == 0 ? f.dancer.xy : mix(f.heads[who].xy, (f.steps[who].xy + f.steps[who].zw) * 0.5, 0.42); }
inline float tall(int who, constant Frame &f) { return max(0.2, who == 0 ? f.dancer.z : f.heads[who].y - min(f.steps[who].y, f.steps[who].w) + 0.08); }

/// Where a hand holds its wing, and how far it's up, 0…1. Zero loop when hand is already raised; smooth ~600 ms fade when lowered.
struct Hold { float2 at; float up; };
inline Hold hold(int h, constant Frame &f) {
    int who = h / 2; float size = tall(who, f), head = who == 0 ? f.head.y : f.heads[who].y, low = head - 0.03 * size, high = head + 0.10 * size;
    constant float4 *was = f.trail + h * 16; float2 here = who == 0 ? f.hands[h].xy : was[0].xy;
    float sure = who == 0 ? f.dancer.w : f.heads[who].w;
    float now = (who > 0 && was[0].z < 0) ? 0.0 : smoothstep(low, high, here.y);
    Hold o;
    if (now >= 0.99) { o.at = here; o.up = sure; return o; }
    float sum = 0, all = 0.05; float2 at = 0;
    for (int k = 0; k < 12; k++) {
        float z = was[k].z; if (z < 0) continue;
        float u = saturate(1.0 - z * 0.65);
        float w = u * u * saturate(z * 8.0);
        float g = w * smoothstep(low, high, was[k].y);
        all += w; sum += g; at += g * was[k].xy;
    }
    o.at = sum > 1e-4 ? mix(at / sum, here, now) : here;
    o.up = max(now, 0.85 * smoothstep(0.0, 0.72, sum / all)) * sure;
    return o;
}

/// Lines between two poles. Deferred reach computation so dark pixels skip extra sqrt/length work.
struct Arc { float light, far, place, angle, chance, reach; };
inline Arc arcs(float2 p, float2 a, float2 b, float lines, float shift, float px, float side_gate = 0.0, bool need_reach = false) {
    Arc o; o.light = 0; o.far = 99; o.place = 0; o.angle = 0; o.chance = 0; o.reach = 0;
    float2 v = p - a, w = p - b;
    float lv2 = dot(v, v), lw2 = dot(w, w), vw = dot(v, w);
    if (vw > 0 && vw * vw > 0.9126 * lv2 * lw2) return o;
    float cr = v.x * w.y - v.y * w.x;
    if (side_gate != 0.0 && cr * side_gate < -0.16 * sqrt(max(1e-10, lv2 * lw2))) return o;
    float lv = sqrt(max(1e-10, lv2)), lw = sqrt(max(1e-10, lw2)), angle = atan2(cr, vw);
    float ca, sa = sincos(angle * 4.1 + shift, ca);
    float k = lines / M_PI_F, u = angle * k + 0.32 * sa;
    float steep = length(a - b) / max(1e-5, lv * lw) * (k + 1.31 * ca) * px;
    float id = round(u), far = abs(u - id) / max(1e-5, steep), place = lv / max(1e-5, lv + lw);
    if (far > 11.0 && steep < 0.15) return o;
    bool leads = fmod(abs(id), 2.0) < 0.5;
    float size = (leads ? mix(3.0, 0.9, smoothstep(0.0, 0.9, place)) : 0.80) * mix(0.75, 1.1, 4.0 * place * (1.0 - place));
    float line = exp(-far * far / (size * size)) * (leads ? mix(1.15, 0.65, place) : 0.24) + (far < 9.0 ? (leads ? 0.05 : 0.01) * exp(-far * 0.22) : 0.0);
    line = mix(line, 0.04, smoothstep(0.18, 0.5, steep));
    o.light = line * smoothstep(0.30, 0.75, abs(angle)) * smoothstep(3.05, 2.7, abs(angle));
    if (o.light < 0.002) return o;
    o.far = far; o.place = place; o.angle = angle; o.chance = hash21(float2(id * 3.1, shift + 5));
    if (need_reach && far < 4.0) {
        o.reach = (lv + lw) * (lv + lw) / max(1e-5, length(v * (lw / max(1e-5, lv)) - w * (lv / max(1e-5, lw))) * px);
    }
    return o;
}

inline float beam_width(constant Frame &f, float up, float since) {
    float quiet_hair = mix(0.35, 1.0, smoothstep(0.0, 0.35, f.sound.w));
    float open = smoothstep(0.0, 0.14, since);
    return mix(0.044, 0.080, f.mood.x) * (1 - 0.80 * f.mood.w * (f.mood.z > 0 ? smoothstep(0.22, 0.0, since) : 1.0)) * quiet_hair * (1 + 2.1 * saturate(up) * f.mood.z * open);
}

/// How light is spread across a beam, x = 1 at its edge: like a good stage lamp, even inside and with a clear edge.
inline float across(float x) { x = abs(x); return 0.62 * smoothstep(1.12, 0.80, x) * (1 - 0.35 * x * x) + 0.38 * exp(-x * x * 1.6); }

struct Beam { float light, core, off, b, clear; float3 at, deeper; };

/// Light scattered towards us by a beam from the star, solved exactly, with fast cone rejection.
inline Beam beam(float3 s, float3 d, float from, float to, float3 m, float width, float pixel) {
    Beam r; r.light = 0; r.core = 0; r.off = 9; r.b = 1; r.clear = 0; r.at = 0; r.deeper = 0;
    float len = length(d); float3 a2 = d / len;
    float along = dot(s, a2); float3 near = s - a2 * along; float b = max(1e-4, length(near)); float3 a1 = near / b;
    float real = width; width = max(width, 1.3 * pixel / b);
    float off_s = clamp(dot(m, cross(a1, a2)), -1.0, 1.0);
    if (abs(off_s) > min(0.995, width * 2.15)) return r;
    float mid = atan2(dot(m, a2), dot(m, a1)), k = 1 / width;
    float start = atan((along + from * len) / b), stop = atan((along + to * len) / b);
    float whole = smoothstep(-1.2, 1.2, (stop - mid) * k) - smoothstep(-1.2, 1.2, (start - mid) * k);
    if (whole < 0.002) return r;
    float off = asin(off_s), fat = max(0.17 * real, 0.9 * pixel / b); r.off = off * k;
    float thin = smoothstep(-0.3, 0.3, (stop - mid) * k) - smoothstep(-0.3, 0.3, (start - mid) * k);
    float q = 1.1764 + 0.84 * dot(m, a2), phase = 0.8236 / (q * sqrt(max(1e-4, q)));
    float falls = (1 + 1.1 * b) / (b + 0.045);
    r.light = across(r.off) * whole * falls * phase * real * k;
    r.core = exp(-off * off / (fat * fat)) * thin * falls * phase * 0.17 * real / fat;
    float low = max(start, -1.3), high = min(stop, 1.3), one = clamp(mid - width * 0.45, low, high), two = clamp(mid + width * 0.45, low, high);
    r.at = STAR + (a1 + a2 * tan(one)) * b; r.deeper = STAR + (a1 + a2 * tan(two)) * b; r.b = b;
    r.clear = smoothstep(0.04, 0.35, cos(two) * cos(two));
    return r;
}

/// The ground of the planet. xy its slope, z how bright the dust is.
inline float3 craters(float2 g, float foot, int scales, float crowd) {
    float3 sum = 0; float cells = 0.95;
    for (int i = 0; i < scales; i++) {
        float fades = smoothstep(0.24, 0.06, foot * cells); if (fades <= 0) break;
        float2x2 way = turn(i * 1.9 + 0.4); float2 q = way * g * cells + i * 5.3, cell = floor(q); float3 h = hash23(cell + i * 31.0); float h2 = hash21(cell * 1.7 + i * 3.0);
        if (h2 < 0.14 + 1.5 * crowd * crowd) {
            float size = 0.05 + 0.21 * h.z * sqrt(h.z); float2 v = q - cell - 0.5 - (h.xy - 0.5) * max(0.0, 0.94 - 3.0 * size);
            float l = length(v), r = l / size, age = hash11(h2 * 91 + i), soft = mix(0.07, 0.45, age), rim = smoothstep(1 + soft, 1 - soft, r);
            float worn = 1 - age * saturate(0.5 + 0.8 * sin(atan2(v.y, v.x) + h.x * 6.28));
            float steep = (r * rim * mix(1.05, 0.30, age) - 0.42 * exp(-max(0.0, r - 1) * 3.2) * (1 - rim) * smoothstep(1.8, 1.3, r) * mix(1.0, 0.4, age)) * worn;
            sum.xy += fades * steep * (v / max(1e-3, l)) * way;
            if (age < 0.16 && i > 0) { float a = atan2(v.y, v.x), rays = pow(saturate(0.5 + 0.5 * sin(a * 7 + h.x * 9) * sin(a * 4.3 + h.y * 9)), 3.0); sum.z += fades * (0.6 * exp(-r * 1.1) + 1.3 * rays * exp(-r * 0.75)) * smoothstep(0.5, 0.36, l) * (r > 0.9 ? 1.0 : 0.5); }
        }
        cells *= 2.35;
    }
    return sum;
}

float4 back(float2 p, constant Frame &f, texture2d<float> noise) {
    float t = f.time.x, px = f.view.y * 2, treble = f.sound.z, energy = f.mood.x, loud = f.sound.w;
    float3 deep = f.colours[0].rgb, accent = f.colours[2].rgb, pale = f.colours[3].rgb, spark = f.colours[4].rgb;
    bool fine = f.view.w > 0.65;
    Pose now = pose(f); float hush = now.hush;
    float2x2 roll = turn(f.eye.z);
    float3 o = float3(roll * f.eye.xy / LENS, 0), d = float3(roll * p / LENS, 1), dx = float3(roll[0] / LENS, 0), dy = float3(roll[1] / LENS, 0), s = o - STAR;
    float3 m = now.body[1];
    float width = beam_width(f, now.up, now.since);
    float bang = f.mood.z > 0 ? f.mood.z : 0;
    float drop_rise = bang > 0 ? smoothstep(0.0, 0.065, now.since) : 0;

    // The planet hides what's behind it.
    float3 pc = o - PLANET; float dd = dot(d, d), pb = dot(pc, d) / dd, h2 = dot(pc, pc) - pb * pb * dd;
    float limb = (sqrt(max(0.0, h2)) - PLANET_R) * LENS / 3.6, ground = 60, disc = smoothstep(px * 0.8, -px * 0.8, limb);
    if (h2 < PLANET_R * PLANET_R) ground = -pb - sqrt((PLANET_R * PLANET_R - h2) / dd);

    // Stars and thin nebula gas.
    float3 c = deep * 0.05;
    if (disc < 1) {
        float2 far = layer(p, 60, f);
        if (fine) {
            float2 s1 = stars(far + 3.1, 30, 0.22, px, t * 0.55);
            float big = s1.y * s1.y;
            float3 s1_col = mix(mix(col_cyan(f), col_violet(f), s1.y), col_gold(f), smoothstep(0.76, 0.96, s1.y));
            c += s1.x * (0.18 + 2.2 * big * big) * mix(s1_col, float3(1), 0.35 + 0.55 * big);
            float warp = noise.sample(smooth_repeat, far * 0.5 + f.time.w, level(0)).r;
            float gas = cloud(far * 0.7 + warp * 0.6 + t * 0.002, noise, 2);
            float behind = 0.35 + 1.5 * smoothstep(0.2, 1.0, abs(dot(m, normalize(d))));
            float thick = pow(saturate(gas * 1.75 - 0.52), 2.0), far_out = saturate(length(p - float2(0, 0.30)) * 1.5);
            c += thick * behind * 0.08 * (0.6 + 0.7 * energy) * mix(col_ice(f), mix(col_violet(f), col_cyan(f), warp), smoothstep(0.15, 0.8, far_out + warp - 0.5));
        } else {
            // Fast low-quality starfield & single-sample nebula for hot phones (~65% GPU budget).
            float2 sq = (far + 3.1) * 28.0, si = floor(sq), sf = fract(sq) - 0.5;
            float3 sh = hash23(si + 17.0);
            if (sh.z > 0.78) {
                float sd2 = dot(sf - (sh.xy - 0.5) * 0.6, sf - (sh.xy - 0.5) * 0.6);
                float br = sh.y * sh.y;
                c += exp(-sd2 * 50.0) * (0.3 + 1.8 * br) * mix(pale, spark, br);
            }
            float gas = noise.sample(smooth_repeat, far * 0.7 + f.time.w + t * 0.002, level(0)).r;
            float thick = max(0.0, gas * 1.75 - 0.55);
            c += thick * thick * 0.08 * (0.6 + 0.7 * energy) * mix(col_ice(f), col_violet(f), gas);
        }
        c *= 1 - disc;
    }

    // The field: 3 crisp 3D meridian planes (6 loops) at full quality, 2 planes (4 loops) at quality 0.4.
    float3 so = s * now.field, sd = d * now.field, sx = dx * now.field, sy = dy * now.field;
    int planes = fine ? 3 : 2;
    float beats = f.beat.y, part = fract(beats), tick = ticks(beats, f.beat.w), calmer = smoothstep(3.6, 2.0, f.beat.w), thump = exp(-part * 4.2) * calmer;
    float shells = 1.8, wave = now.since * 2.5, reach = 0.62 + 0.75 * energy;
    float pause_reach = mix(0.32, 1.0, smoothstep(0.0, 0.32, loud));
    float neutral = mix(2.6, 0.95, now.outside), press = now.outside * 0.5 / (neutral * neutral * neutral);
    float max_L = bang > 0 ? min(5.0, wave + 1.4) : reach * 2.4 * pause_reach;
    float max_r2 = (bang > 0 ? min(2.65, max_L) : max(0.6, reach * 2.4 * pause_reach)); max_r2 *= max_r2;
    float max_z = min(ground, 6.2);
    float sd_xz_len = length(sd.xz);
    float3 lines = 0;
    for (int i = 0; i < planes; i++) {
        float a = (i + 0.5) * M_PI_F / planes; float2 n = float2(-sin(a), cos(a));
        float slope = dot(sd.xz, n);
        float seen_flat = smoothstep(0.04, 0.22, abs(slope) / max(1e-5, sd_xz_len));
        if (seen_flat < 0.005) continue;
        float z = -dot(so.xz, n) / slope;
        if (z < 0.9 || z > max_z) continue;
        float3 h = so + z * sd; float rho2 = dot(h.xz, h.xz), r2 = rho2 + h.y * h.y;
        if (r2 > max_r2 && now.outside <= 0.01) continue;
        float r1 = sqrt(r2), mixed = 1 + press * r2 * r1;
        float L = r2 * r1 / max(1e-6, rho2 * mixed);
        float size = mix(L, r1, now.outside);
        float outer_fade = smoothstep(reach * 2.4 * pause_reach, reach * 0.40 * pause_reach, size);
        float inner_keep = smoothstep(0.55, 0.20, L) * 0.55;
        float in = smoothstep(0.0064, 0.0484, rho2 / r2) * smoothstep(0.05, 0.34, r1) * max(outer_fade, inner_keep * (1 - pause_reach));
        float side = step(0.0, dot(h.xz, float2(n.y, -n.x))), flare = 0;
        if (now.outside > 0.01) {
            float2 torn = float2(sqrt(rho2) - neutral, h.y); torn *= float2(0.65, 1.7); float near = dot(torn, torn), mine = step(0.55, hash21(float2(i + side * 9, floor(beats))));
            flare = now.outside * thump * exp(-near * 14); lines += now.outside * mine * thump * thump * (float3(1) * 2.6 * exp(-near * 3200) + col_gold(f) * 0.30 * exp(-near * 420));
        }
        if (in < 0.002 && (bang <= 0 || L > max_L)) continue;
        float logL = log2(max(1e-5, L)), u = shells * logL;
        float3 g = shells * 1.4427 * (3 * h / (r2 * mixed) - 2 * float3(h.x, 0, h.z) / max(1e-6, rho2));
        float gd = dot(g, sd) / slope; float2 flat = float2(dot(sx.xz, n), dot(sy.xz, n));
        float steep = z * length(float2(dot(g, sx), dot(g, sy)) - gd * flat) * px;
        float v = u - tick + f.mood.w * 1.3 + 0.4 * smoothstep(0.85, 1.0, f.mood.w) + 0.35 * hash11(i * 7.7), id = round(v), away = abs(v - id) / max(steep, 1e-5);
        if (away > 10 && steep < 0.14) continue;
        float close = clamp((STAR.z - z) * 0.8, -1.0, 1.0), ec = exp(close * 0.52), h1 = hash21(float2(id, i * 3.7 + 1));
        bool leads = (i & 1) == 0 && fmod(abs(id) + (i >> 1), 3.0) < 0.5; float ends = smoothstep(0.10, 1.7, r1);
        float wide = (leads ? mix(3.2, 0.80, ends) : 0.82 + 0.25 * h1) * ec; wide = min(wide, 0.24 / max(steep, 1e-4));
        float line = exp(-away * away / (wide * wide)) * (leads ? mix(1.30, 0.65, ends) : (0.19 + 0.11 * h1) * mix(1.65, 1.0, saturate(bang * 2))) + (leads ? 0.055 : 0.014) * exp(-away * 0.25) * smoothstep(12.0, 7.0, away);
        if (!leads) line *= 1 - 0.88 * now.outside * smoothstep(0.85, 1.05, L * 1.5 / neutral);
        float sharp = smoothstep(0.32, 0.12, steep);
        line = mix(0.10, line, sharp) * smoothstep(0.35, 0.05, z * length(flat) * px / (abs(slope) * max(1e-4, sqrt(rho2)))) * seen_flat;
        float log_sz = now.outside > 0.01 ? log2(max(size, 0.05)) : logL;
        float reachd = saturate((log_sz + 2.9) / 4.4);
        float hue_u = saturate(reachd + 0.16 * sharp * sin(id * M_PI_F * 0.5) - 0.10 * close);
        float nr = 1.0 - reachd;
        float white_amt = 0.08 + 0.54 * nr * nr * nr + (leads ? 0.36 * sharp / (1.0 + r1 * r1 * 3.0) : 0.0);
        float late = fract(beats - r1 * 0.10 * f.beat.w), passes = 1.0 / (1.0 + late * late * 14.0) + smoothstep(0.82, 1.0, late);
        float lit = (1 + 2.2 * flare) * in * (0.15 + 0.54 * energy + 0.22 * passes * calmer / (1.0 + L * 0.8)) * (0.42 + 0.58 * loud), hit = 0, gold = 0;
        if (bang > 0) {
            hit = (0.65 * smoothstep(wave, wave * 0.65, L) + 1.35 * exp(-pow((L - wave) * 2.6, 2.0))) * bang * drop_rise * smoothstep(5.0, 1.5, L) * smoothstep(0.04, 0.40, r1);
            gold = smoothstep(0.90, 0.0, wave - L) * smoothstep(-0.45, 0.0, wave - L) * drop_rise;
        }
        float3 own = gilded_fast(f, sample_hue(f, hue_u, white_amt), gold);
        lines += line * ec * (lit * 2.55 + hit * 1.48) * own * mix(1.0, 0.75, saturate(-close)) * (fine ? 1.0 : 1.25);
        // Tiny lamps that travel along the lead lines (gold & rose-violet surprise sparks).
        if (fine && leads && away < 3.2 && (in > 0.01 || hit > 0.01)) {
            float co = h.y / r1, si = sqrt(max(1e-4, 1 - co * co)), many = 3 + floor(h1 * 5), cell = acos(clamp(co, -1.0, 1.0)) / M_PI_F * many - tick * (side * 2 - 1) - h1 * 3, k = floor(cell);
            float back_of = (cell - k - 0.5) * (side * 2 - 1), dots = size * si * sqrt(1 + 3 * co * co) * M_PI_F / many * LENS / (z * px), wideness = 1.15 + 0.75 * max(0.0, close);
            float place = back_of * dots, h2 = hash21(float2(k + id * 7, i * 5 + side + 3));
            float sparkle = 0.5 + 0.5 * sin(beats * 6.28318 * 0.5 + h2 * 37.0);
            float glimmer = (0.28 + 0.95 * h2 * h2) * (leads ? 1.3 : 0.7) + 0.65 * treble * sparkle * sparkle;
            float tail_fade = smoothstep(-0.48 * dots, -0.18 * dots, place);
            float lamp = exp(-(away * away + place * place) / (wideness * wideness)) + 0.14 * exp(-away * away * 0.8) * (place < 0 ? exp(place * 0.12) * tail_fade : 0.0);
            float3 lamp_col = h2 > 0.80 ? col_gold(f) : (h2 < 0.16 ? col_rose(f) : mix(own, float3(1), 0.45));
            lines += seen_flat * lamp * glimmer * max(in, saturate(hit)) * smoothstep(12.0, 34.0, dots) * smoothstep(0.30, 0.65, si) * ec * (0.5 + 2.0 * energy + 1.2 * bang * drop_rise) * lamp_col;
        }
    }
    c += lines * (1 - 0.75 * hush);

    // The wings (star -> hand -> planet) and shoulder field lines. Spatially culled so 1–4 people stay fast.
    float2 sun = seen(STAR, f);
    int all = hands(f);
    float still = (0.16 + 0.34 * energy + 0.09 * thump) * (0.35 + 0.65 * loud);
    float burst = 0.52 * bang * drop_rise, crowd = all > 2 ? 0.68 : 1.0;
    float wing_sweep = bang > 0 ? exp(-now.since * 2.4) * drop_rise : 0;
    if (disc < 0.95) {
        float2 p0_at = 0, p1_at = 0; float p0_up = 0, p1_up = 0;
        for (int i = 0; i < all; i++) {
            int who = i / 2;
            float4 hd = who == 0 ? float4(f.head.xyz, f.dancer.w) : f.heads[who];
            if (hd.w < 0.05) continue;
            float col_fade = 1.0;
            if (all > 2 && i >= 2) {
                float reach_x = all > 4 ? 0.075 : 0.24;
                float dx_p = abs(p.x - hd.x);
                if (dx_p > reach_x) continue;
                if (all > 4 && (p.y < hd.y + 0.05 || (i >= 4 && p.y < sun.y - 0.15) || !fine)) continue;
                col_fade = smoothstep(reach_x, reach_x * 0.35, dx_p);
            }
            Hold held = hold(i, f); float up = held.up;
            if (who == 0 && up > p0_up) { p0_up = up; p0_at = held.at; }
            if (who == 1 && up > p1_up) { p1_up = up; p1_at = held.at; }
            // Shoulder-to-star magnetic field lines when arm is down (clean, no broken body outline).
            if (all <= 4 && up < 0.98) {
                float side_s = (i & 1) ? 1.0 : -1.0;
                float2 shoulder = hd.xy + float2(side_s * 0.115, -0.165) * tall(who, f);
                if (p.y <= sun.y + 0.03 && p.y >= shoulder.y - 0.03 && (p.x - hd.x) * side_s >= -0.02) {
                    float sure = hd.w * (1 - up);
                    if (sure > 0.02) {
                        Arc A = arcs(p, sun, shoulder, fine ? 7 : 5, i * 2.3 + 0.4, px, side_s, false);
                        if (A.light > 0.004) {
                            float lens = smoothstep(1.3, 2.0, A.angle * side_s) * smoothstep(0.05, 0.35, A.place);
                            if (lens * sure * A.light > 0.004) {
                                float run = part * 2.6 - A.place, charge = run > 0 ? exp(-run * 4) : exp(run * 26);
                                float3 s_col = sample_hue(f, mix(0.18, 0.65, A.place) + 0.15 * who, 0.25);
                                c += A.light * lens * sure * (1 - 0.7 * hush) * (0.4 + 0.6 * loud) * (s_col * (0.35 + 0.80 * energy + 0.45 * bang * drop_rise) + float3(1) * charge * (0.55 + 1.5 * energy) * smoothstep(1.0, 0.7, part));
                            }
                        }
                    }
                }
            }
            if (up < 0.01 || (i > 1 && up < 0.12)) continue;
            float2 hand = held.at, out = hand - middle(who, f); hand += out / max(0.05, length(out)) * 0.018;
            float side = out.x < 0 ? -1.0 : 1.0, power = up * (1 - 0.7 * hush) * col_fade;
            float light = power * crowd, own_shift = 0.16 * who;
            float first = smoothstep(0.0, 0.24, now.since), then = smoothstep(0.10, 0.55, now.since);
            // Upper wing A (star -> hand): side-gated so left/right hands don't cross-compute across the full width.
            float side_a = (p.x - sun.x) * side;
            if (p.y > min(sun.y, hand.y) - 0.10 && side_a > -0.14) {
                Arc A = arcs(p, sun, hand, all > 2 ? 4 : (fine ? 8 : 4), i * 3.0 + 1.3, px, 0.0, fine && all <= 4);
                if (A.light > 0.002) {
                    float a = light * smoothstep(-0.14, -0.05, side_a) * (still * smoothstep(0.0, 0.2, up * 1.25 - A.place) + burst * smoothstep(0.0, 0.2, first * 1.25 - A.place)) * smoothstep(0.02, 0.30, A.place);
                    if (a > 0.003) {
                        float len_u = saturate(1.10 - abs(A.angle) * 0.34);
                        float3 own3 = gilded_fast(f, sample_hue(f, saturate(len_u + own_shift), 0.12 + 0.50 * exp(-len_u * 3.0)), wing_sweep * A.place);
                        float spark_a = 0;
                        if (fine && A.reach > 10.0) {
                            float sa = A.place * 3 - tick + A.chance * 9, ra = (fract(sa) - 0.5) / 3 * A.reach;
                            float g = hash21(float2(floor(sa), A.chance * 77));
                            spark_a = exp(-(ra * ra + A.far * A.far) / (1.3 + 2.0 * g)) * g * g * 3.8 * smoothstep(10.0, 24.0, A.reach);
                        }
                        c += a * (own3 * A.light * 1.10 + mix(own3, float3(1), 0.5) * spark_a);
                    }
                }
            }
            // Lower wing B (hand -> planet): 1–2 people at full quality, above planet.
            if (fine && all <= 4 && disc < 0.85 && p.y < hand.y + 0.04 && p.y > -0.24 && (p.x - hand.x) * side > -0.08 && abs(p.x - hand.x) < 0.22) {
                float2 foot = seen(PLANET + float3(side * RING * 0.93, sqrt(PLANET_R * PLANET_R - RING * RING), -RING * 0.3), f);
                Arc B = arcs(p, hand, foot, all > 2 ? 5 : 8, i * 5.0 + 2.1, px, side, false);
                if (B.light > 0.002) {
                    float b = light * (still * smoothstep(0.0, 0.25, up * up * 1.3 - B.place) + burst * smoothstep(0.0, 0.25, then * 1.3 - B.place)) * smoothstep(-0.15, 0.15, B.angle * side) * (1 - 0.85 * disc);
                    if (b > 0.003) {
                        float len_u = saturate(1.20 - abs(B.angle) * 0.40);
                        float3 own3 = gilded_fast(f, sample_hue(f, saturate(len_u + own_shift), 0.10 + 0.45 * exp(-len_u * 3.0)), wing_sweep);
                        c += b * own3 * B.light * 1.70;
                    }
                }
            }
            float2 to = p - hand;
            if (dot(to, to) < 0.025) c += (side < 0 ? col_cyan(f) : col_ice(f)) * light * (still + burst) * 0.0005 / (dot(to, to) + 0.0006);
        }

        // Hand-to-hand magnetic arc between two dancers (zero extra hold() calls).
        if (all > 2 && all <= 4 && fine && p0_up > 0.05 && p1_up > 0.05 && p.y > -0.02 && p.y < 0.36) {
            float d_ht = length(p0_at - p1_at);
            float best = p0_up * p1_up * smoothstep(0.75, 0.42, d_ht) * (1.1 - d_ht);
            if (best > 0.01) {
                Arc A = arcs(p, p0_at, p1_at, 8, 4.7, px, 0.0, false);
                float lens = smoothstep(1.3, 2.0, abs(A.angle));
                if (lens > 0.005) {
                    float way = fmod(floor(beats), 2.0) < 0.5 ? A.place : 1 - A.place, charge = part * 3.2 - way;
                    float jumps = (charge > 0 ? exp(-charge * 5) : exp(charge * 30)) * smoothstep(1.0, 0.5, part);
                    c += best * lens * (1 - 0.7 * hush) * ((A.light * (still * 2.8 + burst * 1.3) + 0.08 * still * smoothstep(1.8, 3.0, abs(A.angle))) * sample_hue(f, mix(0.05, 0.72, A.place), 0.20) + (A.light * 3.0 + 0.18 * smoothstep(1.8, 3.0, abs(A.angle))) * jumps * (0.4 + energy) * col_gold(f));
                }
            }
        }
    }

    float polar_up = f.people.y * (1 - 0.7 * hush);
    float ringing = (0.10 * smoothstep(0.5, 0.9, energy) + 0.50 * now.outside * (0.6 + 0.5 * thump) + (bang > 0 ? smoothstep(0.35, 0.60, now.since) * (0.25 + 0.95 * bang * bang) : 0.0) + 0.25 * polar_up * energy) * (0.35 + 0.65 * loud);

    // The ground, black until a beam comes round.
    if (ground < 50) {
        float3 at = o + ground * d, n = (at - PLANET) / PLANET_R, to = STAR - at; float r2 = dot(to, to); to /= sqrt(r2);
        float round = saturate(dot(n, to)), look = max(0.06, -dot(n, d) / sqrt(dd));
        float foot = ground * px / LENS / sqrt(look), e = 0.006;
        float2 g = turn(0.65) * at.xz * 0.62; float rock = noise.sample(smooth_repeat, g, level(0)).r, rough = noise.sample(smooth_repeat, at.xz * 0.19, level(0)).r;
        float2 grain = !fine ? float2(0) : (float2(noise.sample(smooth_repeat, g + float2(e, 0), level(0)).r, noise.sample(smooth_repeat, g + float2(0, e), level(0)).r) - rock) / e;
        float3 holes = craters(at.xz + 0.05 * float2(rough - 0.5, rock - 0.5), foot, fine ? 2 : 1, rough);
        float2 slope = 1.25 * holes.xy + 0.020 * (grain * turn(0.65)) * smoothstep(0.05, 0.012, foot);
        n = normalize(n - float3(slope.x, 0, slope.y));
        float facing = saturate(dot(n, to)) * smoothstep(0.0, 0.25, round), pools = 0;
        float cos_lim = cos(min(1.5, width * 2.6));
        for (int i = -1; i <= 1; i += 2) {
            float dm = dot(m * i, -to);
            if (dm > cos_lim) { float x = acos(clamp(dm, -1.0, 1.0)) / width; pools += across(x) + 0.035 * exp(-x * 0.35); }
        }
        float up_s = saturate(now.up);
        float3 lamp = mix(pale, spark, 0.4);
        if (up_s > 0.005 && pools > 0.002) lamp = mix(lamp, prism_rgb((at.x - STAR.x) / (sqrt(r2) * width), 0.25) * 0.55, up_s);
        float far = sqrt(r2), ring = 0.10 * exp(-pow((far - 1.3 - 2.6 * part) * 5, 2.0)) * (1 - part) * energy * loud + (bang > 0 ? 1.15 * bang * drop_rise * exp(-pow((far - 1.2 - wave) * 3.0, 2.0)) : 0.0);
        float3 soil = mix(pale, spark, 0.35) * (0.15 + 0.24 * rough + 0.10 * rock + 0.30 * holes.z);
        c = mix(c, soil * facing * facing * (0.060 * mix(accent, pale, 0.75) + ring * pale + pools * (1.6 + 1.5 * energy) * (1 - 0.7 * hush) * lamp) * 2.6 / r2, disc);
        float2 out = at.xz - PLANET.xz; float from_ring = length(out) - RING; out /= max(1e-3, length(out));
        float lee = saturate(0.30 + 1.1 * dot(slope, out) * (from_ring > 0 ? -1.0 : 1.0));
        c += disc * soil * lee * ringing * (col_teal(f) * 0.45 * exp(-abs(from_ring) * 11) + 0.06 * col_cyan(f) * exp(-abs(from_ring) * 2.6));
        c += disc * soil * 0.12 * (0.3 + bang * drop_rise) * polar_up * (col_cyan(f) * saturate(0.25 - 1.2 * slope.x) * smoothstep(0.05, -0.30, p.x) + col_violet(f) * saturate(0.25 + 1.2 * slope.x) * smoothstep(-0.05, 0.30, p.x));
        float thin = (limb + px * 1.6) / (px * 1.4);
        float3 rim_col = mix(col_cyan(f), col_violet(f), smoothstep(-0.35, 0.35, p.x));
        c += (mix(rim_col, float3(1), 0.28) * exp(-thin * thin) * 0.55 + accent * exp(limb * 40) * 0.010 * disc) * (0.25 + 0.75 * round * round) * (1 - 0.4 * hush);
    }

    // Polar light: crisp front aurora curtain where the lines hit the planet.
    if (ringing > 0.005 && p.y < -0.04 && p.y > -0.42) {
        float half_b = o.x * d.x - PLANET.z, qa = d.x * d.x + 1, root2 = half_b * half_b - qa * (o.x * o.x + PLANET.z * PLANET.z - RING * RING);
        if (root2 > 0) {
            float root = sqrt(root2), base = PLANET.y + sqrt(PLANET_R * PLANET_R - RING * RING);
            float z = (-half_b - root) / qa;
            if (z <= ground + 0.02) {
                float3 at = o + z * d; float tall = at.y - base;
                if (tall > -0.05 && tall < 0.6) {
                    float round = atan2(at.z - PLANET.z, at.x) / (2 * M_PI_F);
                    float2 folds = float2(noise.sample(smooth_repeat, float2(round * 2 + t * 0.010, 0.31), level(0)).r, noise.sample(smooth_repeat, float2(round * 7 - t * 0.017, 0.77), level(0)).r);
                    tall += (folds.x - 0.5) * 0.05;
                    float rays = 0.25 + 1.5 * folds.y * folds.y, reaches = 0.03 + 0.17 * folds.x * folds.x, through = min(1.5, 0.5 * RING / max(0.02, root)) * smoothstep(0.0, 0.85, root / RING);
                    float light = (0.65 * smoothstep(-0.012, 0.012, tall) * exp(-max(0.0, tall) / reaches) * rays + (0.14 + 1.6 * folds.y * folds.y * folds.x) * exp(-tall * tall / 0.00010)) * through;
                    c += light * ringing * mix(col_teal(f), col_violet(f), saturate(tall / 0.25));
                }
            }
        }
    }

    // The beams, and the dust they find.
    float power = (0.18 + 0.50 * energy + 0.22 * loud) * (1 - 0.55 * hush) * (1 + 0.28 * bang * drop_rise);
    for (int i = -1; i <= 1; i += 2) {
        if (m.y * i > 0.72 && p.y < sun.y - 0.14) continue;
        if (m.y * i < -0.72 && p.y > sun.y + 0.14) continue;
        Beam b = beam(s, d, 0.05, ground, m * i, width, px * STAR.z / LENS);
        if (b.light < 0.002) continue;
        float2 where = b.at.xy + b.at.z * float2(0.31, 0.17), deeper = b.deeper.xy + b.deeper.z * float2(0.31, 0.17), wind = float2(0.007, 0.003) * t;
        float4 n1 = noise.sample(smooth_repeat, where * 0.34 + wind, level(0)), n2 = fine ? noise.sample(smooth_repeat, deeper * 0.47 - wind + 0.3, level(0)) : n1.gbra;
        float smoke = smoothstep(0.22, 0.80, n1.r) * (0.5 + 0.7 * n2.g) + 0.55 * smoothstep(0.35, 0.85, n2.r);
        smoke = mix(0.55, smoke, b.clear);
        float streak = fine ? noise.sample(smooth_repeat, float2(b.off * 0.13 + i * 0.3, t * 0.011), level(0)).r : n1.g;
        float dust = (0.20 + 1.15 * smoke) * (0.30 + 1.9 * streak * streak), root = exp(-b.b * 2.2);
        float mote_l = 0;
        if (fine && b.light > 0.08) {
            float2 mq = (where + wind * 6) * 36.0, mi = floor(mq), mf = fract(mq) - 0.5;
            float3 mh = hash23(mi + 13.7);
            if (mh.z > 0.66) {
                float md = length(mf - (mh.xy - 0.5) * 0.65);
                float tw = 0.55 + 0.45 * sin(t * (2.5 + 3.0 * mh.x) + mh.y * 6.283);
                mote_l = exp(-md * md * 85.0) * mh.y * tw * 1.15;
            }
        }
        float3 tint = mix(mix(accent, pale, 0.25 + 0.42 * exp(-b.off * b.off * 3)), spark, root * 0.5);
        float rim = (abs(b.off) - 0.90) / 0.10;
        tint = mix(tint, (b.off * i > 0 ? col_violet(f) : col_cyan(f)) * 1.1, exp(-rim * rim) * (1 - root) * 0.65);
        float split = m.y * i < 0 ? saturate(now.up) * smoothstep(0.45, 1.25, b.b) : 0;
        if (split > 0.005) tint = mix(tint, prism_rgb(b.off, 0.20 + 0.22 * exp(-b.off * b.off * 5)) * 0.88, split);
        c += power * (b.light * tint * dust * ((0.35 + 0.26 * root) * (1 - 0.68 * split)) + b.core * mix(accent, spark, saturate(root * 1.2)) * 0.80 * root * (1 - 0.55 * split) + b.light * mote_l * pale);
    }

    // The star: a body smaller than a city and hotter than anything else, with one spot that comes round on every bar.
    float sb = dot(s, d) / dd, away = sqrt(max(0.0, dot(s, s) - sb * sb * dd));
    float size = STAR_R * (1 + 0.22 * bang * drop_rise * exp(-now.since * 2.4));
    float3 spot = float3(0, -0.22, -0.975); float shows = smoothstep(-0.05, 0.95, dot(now.spin * spot, normalize(float3(0, -0.26, -0.97))));
    float glare = 1;
    for (int who = 0; who < all / 2; who++) {
        float4 head = who == 0 ? float4(f.head.xyz, f.dancer.w) : f.heads[who];
        glare = min(glare, 1 - 0.72 * head.w * smoothstep(0.24, 0.08, length(head.xy - sun)));
    }
    c *= 1 - 0.80 * exp(-away * away / (size * size * 3.5));
    float ball = smoothstep(size, size - px * STAR.z / LENS * 1.2, away);
    if (ball > 0) {
        float3 at = (s + (-sb - sqrt(max(0.0, size * size - away * away) / dd)) * d) / size, on = at * now.spin; float mu = saturate(-dot(at, d) / sqrt(dd));
        float crust = noise.sample(smooth_repeat, float2(atan2(on.z, on.x) * 0.16, on.y * 0.35 + 0.2), level(0)).r, near = dot(on, spot);
        float3 skin = mix(accent, pale, 0.25 + 0.75 * mu) * (0.35 + 1.5 * crust * crust) * (0.5 + 0.9 * mu) + spark * (smoothstep(0.80, 0.93, near) * 14 + 0.9 * smoothstep(0.35, 0.95, near));
        c = mix(c, skin * 1.5 + spark * 4.5 * bang * bang * drop_rise * glare + c * 0.6, ball);
    }
    float shine = (0.45 + 0.75 * shows * shows + 0.08 * thump + 0.55 * bang * drop_rise) * glare;
    c += (1 - ball * 0.9) * shine * (mix(pale, spark, 0.5) * 0.0012 / (away * away + 0.0009) + accent * 0.0038 / (away * away + 0.02));
    if (bang > 0) c += (pale * 0.0075 / (away * away + 0.032) * exp(-away * 3.0) + col_ice(f) * 0.011 * exp(-away * 2.2)) * drop_rise * exp(-now.since * 2.8) * (1 - 0.7 * disc) * glare;

    // Gentle calm zone around every face (soft, never a black hole) + bloom ceiling.
    float most = max(c.r, max(c.g, c.b)); c /= 1 + max(0.0, most - 1.35) * 0.24;
    float hidden = 9;
    for (int who = 0; who < all / 2; who++) {
        float4 head = who == 0 ? float4(f.head.xyz, f.dancer.w) : f.heads[who]; if (head.w < 0.05) continue;
        float close = length((p - head.xy) / max(0.01, head.z));
        c *= 1 - head.w * smoothstep(4.4, 1.2, close) * (0.36 + 0.34 * bang);
        hidden = min(hidden, min(length((p - head.xy) / max(0.01, head.z * float2(0.84, 1.08))), length((p - middle(who, f)) / (tall(who, f) * float2(0.085, 0.20)))) + 1 - head.w);
    }
    c *= 1 - 0.84 * smoothstep(1.0, 0.58, hidden);
    return float4(max(0.0, c), 1);
}

/// Smooth outline sampling for clean aura light.
inline float3 calm(float3 o, float2 uv, constant Frame &f, texture2d<float> outline) {
    float2 a = float2(0.0034, 0.0014) * float2(1 / f.view.x, 1), b = float2(-0.0014, 0.0034) * float2(1 / f.view.x, 1);
    return (o + nearest(uv + a, outline) + nearest(uv - a, outline) + nearest(uv + b, outline) + nearest(uv - b, outline)) / 5;
}

/// Walks away from the body and looks whether the distance grows as fast as it should. 1 in the open, 0 in a gap between two limbs.
inline float outside(float3 o, float2 uv, constant Frame &f, texture2d<float> outline) {
    float2 way = o.yz * (o.x < 0 ? -1.0 : 1.0); float sure = length(way) / (length(way) + 0.020); way /= max(1e-5, length(way));
    float2 p = (float2(uv.x, 1 - uv.y) - 0.5) * float2(f.view.x, 1), body = (p - middle(whose(p, f), f)) * float2(2.4, 1.0); way = normalize(way * sure + body / max(0.05, length(body)) * (1 - sure)); float open = 1;
    for (float far : { 0.035, 0.085, 0.17 }) {
        float2 at = uv + way * far * float2(1 / f.view.x, -1);
        if (any(at < 0.0) || any(at > 1.0)) break;
        open = min(open, (nearest(at, outline).x - o.x) / far);
    }
    return smoothstep(0.20, 0.95, open);
}

/// What the star does to the body: soft light landing on shoulders and raised arms that face it. Nothing at the legs or over the face.
float4 current(float d, float2 edge, float2 p, float free, constant Frame &f) {
    if (d < -0.006 || free <= 0) return 0;
    int who = whose(p, f); float size = tall(who, f), bang = f.mood.z;
    float4 hd = who == 0 ? float4(f.head.xyz, f.dancer.w) : f.heads[who];
    float clear_head = smoothstep(1.10, 2.20, length((p - hd.xy) / max(0.01, hd.z)));
    if (clear_head <= 0.002) return 0;
    float below = (hd.y - edge.y) / size;
    float upper = smoothstep(0.50, 0.20, below);
    if (upper <= 0.002) return 0;
    float lands = fract(f.beat.x - 0.34 - max(0.0, below) * 0.5), glows = exp(-lands * 3.2) + exp(-(1 - lands) * 14);
    float towards = facing(d, edge, p, seen(STAR, f), f); towards *= towards;
    float loud = (0.10 + 0.50 * f.sound.w + 0.45 * f.mood.y) * (1 - 0.7 * f.mood.w * (bang > 0 ? 0 : 1)), out = max(0.0, d);
    float wave = noise2(p * 9 + float2(0, f.time.x * 0.5)), near = exp(-out * 210), wide = exp(-out * (44 + 40 * wave));
    float3 own = sample_hue(f, saturate(below * 1.3 + 0.45 * wave + 0.16 * who), 0.22);
    float3 hot = mix(float3(1), col_gold(f), smoothstep(0.35, 0.8, wave) * 0.75);
    float3 c = own * (near * (0.28 + 0.75 * glows) + wide * (0.09 + 0.38 * glows)) + hot * near * glows * glows * (0.6 + 0.7 * bang);
    float shape = towards * upper * clear_head * free * loud * hd.w;
    return float4(max(0.0, c * shape * 1.15), saturate(near * glows * 0.45) * shape);
}

/// Lines that hang between the star and us (fast analytic arcs), plus multi-person hand ink trails.
float4 front(float2 p, constant Frame &f, texture2d<float> noise) {
    float3 c = 0; bool fine = f.view.w > 0.65;
    float bang = f.mood.z, since = bang > 0 ? (1 - bang) * 8 / max(0.5, f.beat.w) : 99;
    float hush = f.mood.w * (bang > 0 ? smoothstep(0.22, 0.0, since) : 1.0);
    float energy = f.mood.x, loud = f.sound.w, bars = f.beat.y * 0.25;
    float drop_rise = bang > 0 ? smoothstep(0.0, 0.065, since) : 0;

    // Fast sweeping foreground field arcs (skipped at quality 0.4 so hot phones save ~35%).
    if (fine) {
        float body_clear = smoothstep(0.05, 0.13, abs(p.x - f.dancer.x));
        float2 top = seen(STAR, f);
        float end_y = -0.62 - f.eye.y * 1.6;
        float place = (top.y - p.y) / max(0.1, top.y - end_y);
        if (body_clear > 0.002 && place > 0.08 && place < 1.0) {
            float side = p.x < 0 ? -1.0 : 1.0;
            float end_x = side * 0.24 - f.eye.x * 1.6;
            float comes = smoothstep(0.10, 0.58, place) * smoothstep(1.0, 0.84, place);
            float arch = place * (1.0 - place) * 4.0;
            float base_x = mix(top.x, end_x, place);
            for (int i = 0; i < 2; i++) {
                float life = fract(bars * 0.5 + i * 0.5 + (side < 0 ? 0.25 : 0.0));
                float bulge = mix(0.06, 0.28, life) * side;
                float away = abs(p.x - (base_x + bulge * arch));
                float wide = mix(0.0012, 0.0052, comes * comes);
                if (away > wide * 3.8) continue;
                float line = exp(-away * away / (wide * wide)) * comes;
                float run = fract(f.beat.y * 0.5 + i * 0.5) * 1.3 - place, q = run > 0 ? exp(-run * 8) : exp(run * 40), shows = sin(life * M_PI_F); shows *= shows;
                c += line * shows * (sample_hue(f, life, 0.10) * (0.10 + 0.34 * energy + 0.42 * bang * drop_rise) + mix(col_ice(f), float3(1), 0.65) * q * (0.14 + 0.45 * energy));
            }
            c *= (1 - 0.8 * hush) * (0.35 + 0.65 * loud) * body_clear;
        }
    }

    // Multi-person hand light with ultra-fast AABB + tight ribbon culling so 1–4 people stay well under 0.08 ms.
    int all = hands(f);
    for (int h = 0; h < all; h++) {
        if (all > 4 && dot(c, float3(1.0)) > 0.12) break;
        constant float4 *tr = f.trail + h * 16;
        if (tr[0].z < 0) continue;
        float2 a0 = tr[0].xy, d0 = p - a0;
        float d0_2 = dot(d0, d0);
        float crowd_fade = 1.0;
        bool hit_ribbon = false;
        if (all > 4) {
            if (d0_2 > 0.0020 || tr[0].w < 0.10) continue;
            crowd_fade = smoothstep(0.045, 0.015, sqrt(d0_2));
            hit_ribbon = true;
        } else {
            float2 a1 = tr[7].z >= 0 ? tr[7].xy : a0;
            float2 a2 = (fine && tr[14].z >= 0) ? tr[14].xy : a1;
            float pad = fine ? 0.11 : 0.07;
            float2 lo = min(a0, min(a1, a2)) - pad, hi = max(a0, max(a1, a2)) + pad;
            if (any(p < lo) || any(p > hi)) continue;
            hit_ribbon = (tr[0].w >= 0.10 && d0_2 < 0.0003);
            if (!hit_ribbon) {
                float2 prev = a0; float prev_w = tr[0].w;
                int max_step = fine ? 15 : 6;
                for (int i = 3; i <= max_step; i += 3) {
                    float4 cur = tr[i];
                    if (cur.z < 0) break;
                    if (max(prev_w, cur.w) >= 0.10) {
                        float2 seg = cur.xy - prev, o = p - prev;
                        float s = saturate(dot(o, seg) / max(1e-7, dot(seg, seg)));
                        float2 r = o - seg * s;
                        float r_lim = mix(0.015, fine ? 0.036 : 0.022, saturate(cur.z * 0.7));
                        if (dot(r, r) < r_lim * r_lim) { hit_ribbon = true; break; }
                    }
                    prev = cur.xy; prev_w = cur.w;
                }
            }
        }
        if (!hit_ribbon) continue;
        float3 k = ink(p, f, h); if (k.x + k.z < 0.004) continue;
        float gone = 1 - exp(-sqrt(d0_2) * 7.5);
        k.y = max(k.y, 0.78 * gone);
        k.x *= 1 - 0.82 * gone;
        float3 ink_col = sample_hue(f, saturate(k.y + 0.16 * (h / 2)), 0.12 + 0.84 * exp(-k.y * 6.5));
        c += (0.22 + 0.34 * energy) * crowd_fade * (k.x * k.x / (k.x + 0.9) * ink_col + (fine ? k.z * col_gold(f) * 2.1 : 0.0));
    }
    return float4(max(0.0, c), 0);
}

} }
// The same three functions as in every world, with the same arguments. Only the aura looks at the outline itself, to find out where the outside is.
#undef SPACE_WORLD
#define SPACE_WORLD(NAME) \
    fragment float4 NAME##_back(space::Quad in [[stage_in]], constant space::Frame &f [[buffer(0)]], texture2d<float> noise [[texture(0)]]) { return space::NAME::back(in.p, f, noise); } \
    fragment float4 NAME##_front(space::Quad in [[stage_in]], constant space::Frame &f [[buffer(0)]], texture2d<float> noise [[texture(0)]]) { return space::NAME::front(in.p, f, noise); } \
    fragment float4 NAME##_aura(space::Quad in [[stage_in]], constant space::Frame &f [[buffer(0)]], texture2d<float> noise [[texture(0)]], texture2d<float> outline [[texture(1)]]) { \
        float3 o = space::nearest(in.uv, outline); if (o.x > 0.09) return 0; o = space::NAME::calm(o, in.uv, f, outline); \
        return space::NAME::current(o.x, in.p - o.yz, in.p, space::NAME::outside(o, in.uv, f, outline), f); }
SPACE_WORLD(pulsar)
