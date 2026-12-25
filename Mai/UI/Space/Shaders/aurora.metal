// name: Aurora
// for: ambient, lo-fi, chill, sleep
// colours: #071326 #8450F2 #2FE58C #6FF0C4 #DDFFE6
// ground: water
// echoes: 0.4
#include "Space.h"

namespace space { namespace aurora {

/// The same light with another hue: a turn around grey. A third of a circle takes green to blue, half of that to turquoise, and backwards to gold.
inline float3 hued_cs(float3 c, float k, float s) { float3 g = float3(0.57735); return max(0.0, c * k + cross(g, c) * s + g * dot(g, c) * (1 - k)); }
inline float3 hued(float3 c, float a) { return hued_cs(c, cos(a), sin(a)); }
/// One pure colour of the rainbow, as a crystal of ice throws it.
inline float3 pure(float h) { return saturate(abs(fract(h + float3(0.0, 2.0 / 3, 1.0 / 3)) * 6 - 3) - 1); }

/// The hues of the curtain, from its hem to the top. All of them come from the colours of the world, so the cover of the song tints them together.
struct Hues { float3 rose, pale, lead, next, violet, wine, red, gold; };
/// turn moves the leading green and its neighbour, the others follow less, so every hue keeps its place.
inline Hues hues(constant Frame &f, float turn) {
    float3 g = f.colours[2].rgb, v = f.colours[1].rgb; Hues h;
    h.lead = hued(g, turn); h.next = hued(g, 0.68 + turn * 0.7); h.violet = hued(v, turn * 0.25);
    h.rose = hued(v, 1.15 + turn * 0.2) * float3(1.15, 0.8, 0.75) + 0.03; h.wine = hued_cs(v, 0.65998315, 0.75128041); h.red = float3(0.85, 0.03, 0.10) * (0.4 + 0.6 * v.b);
    h.gold = hued_cs(g, 0.43568245, -0.90010044) + f.colours[4].rgb * 0.12; h.pale = f.colours[4].rgb;
    return h;
}
/// The key of colour: how far the leading green has turned at this place. It moves on every eight bars, between green and turquoise, which lead this world.
/// The drop is a wave of colour from left to right, through turquoise, blue, violet and rose, and behind it everything is green again. y is how far behind the wave we are.
inline float2 key(float2 p, constant Frame &f) {
    float k = f.beat.y / 32, i = floor(k), u = smoothstep(0.0, 0.14, k - i); const float4 keys = float4(0.0, 0.26, -0.12, 0.38);
    float secs = (1 - f.mood.z) * 8 / max(0.5, f.beat.w), wave = f.mood.z > 0 ? (secs * 0.40 - (p.x + 0.34) - 0.10 * abs(p.y)) / 0.36 : 2;
    return float2(mix(keys[int(i + 3) & 3], keys[int(i) & 3], u) + 0.06 * smoothstep(0.60, 0.95, f.mood.x) * smoothstep(0.0, 1.0, wave) + 2.9 * sin(M_PI_F * smoothstep(0.0, 1.0, wave)), wave);
}
/// The hues at this place. Without a wave they're the same everywhere, so the GPU works them out once for the whole picture.
inline Hues hues_at(float2 tone, constant Frame &f) { if (f.mood.z > 0) return hues(f, tone.x); return hues(f, key(float2(0), f).x); }
/// Light that changes its hue as it fades: pale gold, green, turquoise, and violet at the very end. age 0…1.
inline float3 fading(thread const Hues &h, float age) { return mix(mix(h.pale * 0.6 + h.gold * 0.5, h.lead * 1.25, smoothstep(0.0, 0.18, age)), mix(h.next * 1.2, h.violet, smoothstep(0.65, 1.0, age)), smoothstep(0.18, 0.62, age)); }

/// Turns that fit into the 1024 seconds after which time starts again, so nothing ever jumps.
inline float slow(float t, float turns) { return t * turns * (2 * M_PI_F / 1024); }
/// Somebody asleep: in for two fifths, out for three. One breath takes two bars, or four when the song is quick.
inline float breath(constant Frame &f) {
    float k = fract(f.beat.y / (f.beat.w > 1.7 ? 16.0 : 8.0));
    k = k < 0.4 ? k / 0.4 * 0.5 : 0.5 + (k - 0.4) / 0.6 * 0.5;
    return 0.5 - 0.5 * cos(k * 2 * M_PI_F);
}
/// The drop, without a flash: the sky opens within a second and takes the rest of two bars to close.
inline float opening(constant Frame &f) {
    float u = 1 - f.mood.z;
    return (1 - exp(-u * 9)) * (1 - smoothstep(0.30, 1.0, u));
}

/// Where the curtain hangs on a hand: x the place, y how far it is raised, 0 at the chest of its owner and 1 well above their head.
/// The curtain is heavy, so both follow where the hand has been over the last second and a half. Depends on the picture alone, so it costs nothing per pixel.
inline float2 held(constant Frame &f, int hand) {
    if (hand >= hands(f)) return 0;
    float4 head = f.heads[hand / 2]; if (hand < 2) head.xyz = f.head.xyz;
    float r = max(0.03, head.z), lo = head.y - 2.2 * r, hi = head.y + 2.0 * r, at = 0, lift = 0, all = 0;
    constant float4 *tr = f.trail + hand * 16;
    for (int i = 0; i < 16; i++) {
        float4 a = tr[i]; if (a.z < 0) continue;
        float u = saturate(a.z * 0.625); float w = 4.0 * u * (1.0 - u); w *= w;
        at += a.x * w; lift += smoothstep(lo, hi, a.y) * w; all += w;
    }
    return float2(at / (all + 1e-4), lift / (all + 0.05));
}

/// Everybody writes and glows in a hue of their own: this far around the circle from the first.
constant float own_hue[4] = { 0.0, 0.85, -0.75, 2.0 };
/// The body around this place: xy its middle, z its height, w its hue. Halfway between two people it is a bit of both, so nothing shows a seam.
inline float4 body_near(float2 p, constant Frame &f) {
    float4 first = float4(f.dancer.xy, max(0.2, f.dancer.z), 0); int all = hands(f) / 2; if (all == 1) return first;
    float4 sum = 0; float weights = 1e-6;
    for (int i = 0; i < all; i++) {
        float tall = max(0.2, f.heads[i].z / 0.085); float4 body = i == 0 ? first : float4(f.heads[i].xy - float2(0, 0.28 * tall), tall, own_hue[i]);
        float2 o = (p - body.xy) / body.z; o.y -= clamp(o.y, -0.45, 0.25); float w = exp(-dot(o, o) * 60) * f.heads[i].w + 1e-5; sum += body * w; weights += w;
    }
    return sum / weights;
}

struct Curtain { float far, near, foot, middle, swing, waves, phase, wobble, thick, rays; };

/// Where the curtain stands at this depth, seen from here. u is how near it is and v the logarithm of that.
inline float path(float v, float u, thread const Curtain &c, float2 drift, float lean) {
    float a = c.swing * (0.42 + 0.58 * u);
    return c.middle - lean * u + a * sin(c.waves * v + c.phase + drift.x) + c.wobble * u * sin(c.waves * 2.7 * v + c.phase * 1.7 - drift.y);
}
/// The light of a sheet from its middle to a, all of it between -1 and 1.
inline float gathered(float a) { a = clamp(a, -1.0, 1.0); float s = a * a; return a * (1 - s * (0.66667 - 0.2 * s)); }

/// Light of one curtain. It is a sheet that stands upright on a line which snakes away from us over the ice.
/// The way to it is cut into pieces, shorter ones near us, and the light in each piece is added up exactly, so folds seen edge on get bright by themselves.
/// At this height we see the sheet only up to one depth, beyond it we look under its lower edge. Cutting the light off right there gives a clean edge.
/// Three kinds of rays run along it: broad ones that hardly move, finer ones, and hairlines the other way. blur is 0 in the sky and more in the lake.
inline float3 curtain(float x, float e, thread const Curtain &c, constant Frame &f, texture2d<float> noise, thread const Hues &h, int steps, float2 drift, float lift, float open, float blur, bool allowRich) {
    if (e < 0.004) return 0;
    float lean = f.eye.x * 0.09, extra = 0.002 + blur * 0.03, t = f.time.x, run = f.time.z;   // near folds slide more than far ones when the dancer moves
    bool rich = allowRich && f.view.w > 0.6 && blur == 0; float lively = smoothstep(0.15, 0.75, f.mood.x), bassAmp = 1.7 * f.sound.x * lively;
    float invFootLift = 1.0 / (c.foot * lift), eScale = e * invFootLift, last = log2(eScale);
    float invSteps = 1.0 / steps, span = c.near - c.far, beat16 = f.beat.y * 0.0625, beat8 = f.beat.y * 0.125, beat2 = f.beat.y * 0.5;
    float v0 = c.far, a0 = (x - path(v0, exp2(v0), c, drift, lean)) / (c.thick * exp2(v0) + extra);
    float3 sum = 0;
    for (int i = 1; i <= steps && v0 < last + 0.07; i++) {
        float k = float(i) * invSteps, v1 = c.far + span * k * (1.45 - 0.45 * k), u = exp2(v1), dv = v1 - v0;
        float a1 = (x - path(v1, u, c, drift, lean)) / (c.thick * u + extra);
        // Most pieces are nowhere near this ray.
        if (min(a0, a1) < 1 && max(a0, a1) > -1 && eScale < 6.2 * u) {
            float da = a1 - a0; if (abs(da) < 1e-3) da = 1e-3;
            // The rays hang on the place where we cross the sheet, which is the same at every height, so they stand upright.
            float w = v0 + dv * saturate(0.5 - 0.5 * (a0 + a1) * da / (da * da + 0.12));
            float r1 = noise.sample(smooth_repeat, float2(w * 0.45 * c.rays + c.phase, w * 0.11 + t * 5 / 1024)).r;
            float ends = saturate((last + (r1 - 0.5) * 0.12 - v0) / dv), in = clamp((-1 - a0) / da, 0.0, ends), out = clamp((1 - a0) / da, 0.0, ends);
            float along = dv * (gathered(a0 + da * ends) - gathered(a0)) / da, whole = dv * (gathered(a1) - gathered(a0)) / da;
            float v = v0 + dv * 0.5 * (in + out), up = max(0.0, eScale * exp2(-v) - 1);   // the middle of what we see of it
            if (up < 5 && along > 1e-5) {
                // Rays blur away where the sheet turns its edge to us. Sampled along a slant, so they never repeat along the curtain.
                float fine = 1 / (1 + 40 * whole * whole * c.rays * c.rays), finest = 1 / (1 + 500 * whole * whole);
                float r2 = noise.sample(smooth_repeat, float2(w * 2.1 * c.rays + run * 26 / 1024, w * 0.37 + 0.6)).r, hair = 0, ripple = 0.35;
                if (rich) {
                    if (r1 > 0.42 && finest > 0.04) {
                        float r3 = noise.sample(smooth_repeat, float2(w * 5.7 * c.rays - run * 88 / 1024, w * 0.83 + t * 3 / 1024)).g;
                        float h3 = saturate((r3 - 0.45) * 1.9);
                        hair = h3 * h3 * h3 * smoothstep(0.42, 0.66, r1) * finest;   // sharp in some places, soft in others
                    }
                    if (up < 0.24) {
                        ripple = noise.sample(smooth_repeat, float2(w * 1.7 * c.rays + run * 150 / 1024, w * 0.21 + 0.4)).r;
                        ripple = smoothstep(0.38, 0.74, ripple);   // the hem runs much faster than the rest
                    }
                }
                float ray = mix(0.45, r1 * 0.45 + r2 * 0.55, fine), strong = ray * ray * 2.6;
                float tall = 0.30 + 0.70 * strong + 0.55 * r1 * r1 + 0.7 * hair + 0.35 * open;
                float swell = 0.5 + 0.5 * cos((v * 0.16 - beat16) * 2 * M_PI_F); swell *= swell; swell *= swell; swell *= swell;   // every four bars a wave of tall violet rays
                tall += 0.55 * swell;
                float invTall = 1.0 / tall, uT = -up * invTall;
                float green = exp(uT * 3.7037) * smoothstep(-0.02, 0.07, up), next = smoothstep(0.03, 0.36, up) * exp(uT * 2.2727);
                float violet = smoothstep(0.10, 0.85, up) * exp(uT * 1.3514);
                float wine = up > 0.55 ? smoothstep(0.55, 1.5, up) * exp(uT * 1.0526) : 0;
                float red = up > 1.0 ? smoothstep(1.0, 2.6, up) * exp(uT * 0.7143) : 0;
                // Broad places have a hue of their own.
                float place = smoothstep(0.36, 0.64, r1); float3 lead = mix(h.lead, h.next, place * 0.45);
                // Light runs along the curtain: slowly once in eight beats, and with every second beat on the bass.
                float age = 1 - fract(v * 0.30 - beat8);
                float3 runs = fading(h, age) * exp(-age * 5.0) * smoothstep(0.0, 0.05, age) * 0.48;
                if (bassAmp > 0.005) {
                    float quick = 1 - fract(v * 0.42 - beat2);
                    runs += fading(h, quick) * exp(-quick * 5.5) * smoothstep(0.0, 0.05, quick) * bassAmp;
                }
                float3 light = lead * green * 1.35 + h.next * next * 0.52 + h.violet * violet * (0.36 + 0.08 * open + 0.40 * swell) + h.wine * wine * 0.20 + h.red * red * (0.26 + 0.08 * open)
                             + runs * (exp(uT * 5.0) + 0.35 * violet);
                if (up < 0.75) light += h.pale * exp(-up / (0.05 + 0.08 * hair)) * smoothstep(-0.01, 0.04, up) * (0.16 + 1.5 * hair);
                if (up < 0.24) light += h.rose * exp(-up * 29.4118) * (0.30 + 2.0 * ripple);
                sum += light * along * (0.22 + 1.15 * strong + 1.1 * hair) * smoothstep(5.0, 3.0, up) * smoothstep(c.far, c.far + 0.9, v) * (1 - smoothstep(c.near - 0.6, c.near, v));
            }
        }
        v0 = v1; a0 = a1;
    }
    return max(0.0, mix(float3(dot(sum, float3(0.2126, 0.7152, 0.0722))), sum, 1.28));   // hues that lie on top of each other stay pure
}

/// Fast C1-smooth sine wave from turns (period 1), matching +sin(2*pi*turns) so 1024-second wrap is exact with zero trig.
inline float fsin_t(float turns) { float f = fract(turns) * 2.0 - 1.0; return -4.0 * f * (1.0 - abs(f)); }
/// Soft far background curtain: fewer steps and one noise lookup for the dim back sheet.
inline float3 curtain_far(float x, float e, thread const Curtain &c, constant Frame &f, texture2d<float> noise, thread const Hues &h, int steps, float2 drift, float lift, float open, float blur) {
    if (e < 0.004) return 0;
    float lean = f.eye.x * 0.09, extra = 0.002 + blur * 0.03, t = f.time.x;
    float eScale = e / (c.foot * lift), last = log2(eScale), invSteps = 1.0 / steps, span = c.near - c.far;
    float v0 = c.far, a0 = (x - path(v0, exp2(v0), c, drift, lean)) / (c.thick * exp2(v0) + extra);
    float3 sum = 0;
    for (int i = 1; i <= steps && v0 < last + 0.07; i++) {
        float k = float(i) * invSteps, v1 = c.far + span * k * (1.45 - 0.45 * k), u = exp2(v1), dv = v1 - v0;
        float a1 = (x - path(v1, u, c, drift, lean)) / (c.thick * u + extra);
        if (min(a0, a1) < 1 && max(a0, a1) > -1 && eScale < 6.2 * u) {
            float da = a1 - a0; if (abs(da) < 1e-3) da = 1e-3;
            float w = v0 + dv * saturate(0.5 - 0.5 * (a0 + a1) * da / (da * da + 0.12));
            float r1 = noise.sample(smooth_repeat, float2(w * 0.45 * c.rays + c.phase, w * 0.11 + t * 5 / 1024)).r;
            float ends = saturate((last + (r1 - 0.5) * 0.12 - v0) / dv), in = clamp((-1 - a0) / da, 0.0, ends), out = clamp((1 - a0) / da, 0.0, ends);
            float along = dv * (gathered(a0 + da * ends) - gathered(a0)) / da, whole = dv * (gathered(a1) - gathered(a0)) / da;
            float v = v0 + dv * 0.5 * (in + out), up = max(0.0, eScale * exp2(-v) - 1);
            if (up < 5 && along > 1e-5) {
                float fine = 1 / (1 + 40 * whole * whole * c.rays * c.rays), ray = mix(0.45, r1, fine), strong = ray * ray * 2.6;
                float tall = 0.30 + 0.70 * strong + 0.55 * r1 * r1 + 0.35 * open, uT = -up / tall;
                float green = exp(uT * 3.7037) * smoothstep(-0.02, 0.07, up), next = smoothstep(0.03, 0.36, up) * exp(uT * 2.2727), violet = smoothstep(0.10, 0.85, up) * exp(uT * 1.3514);
                float3 lead = mix(h.lead, h.next, smoothstep(0.36, 0.64, r1) * 0.45);
                float3 light = lead * green * 1.35 + h.next * next * 0.52 + h.violet * violet * (0.36 + 0.08 * open);
                if (up < 0.24) light += h.rose * exp(-up * 29.4118);
                sum += light * along * (0.22 + 1.15 * strong) * smoothstep(5.0, 3.0, up) * smoothstep(c.far, c.far + 0.9, v) * (1 - smoothstep(c.near - 0.6, c.near, v));
            }
        }
        v0 = v1; a0 = a1;
    }
    return max(0.0, mix(float3(dot(sum, float3(0.2126, 0.7152, 0.0722))), sum, 1.28));
}

/// The ridge across the lake, by its summits: where each stands, how high it is, how steep to the left and to the right.
constant float4 peaks[5] = { {0.218, 0.086, 0.46, 0.50}, {0.130, 0.050, 0.34, 0.60}, {0.292, 0.060, 0.60, 0.30}, {0.030, 0.021, 0.16, 0.26}, {-0.300, 0.017, 0.16, 0.12} };

/// Lights on the far shore whose glow stands upright in the frozen air: where, how high, how wide, and which hue, 0 amber, 1 rose, 2 turquoise.
constant float4 lamps[4] = { {-0.247, 0.060, 0.0030, 0}, {-0.083, 0.115, 0.0042, 1}, {0.094, 0.150, 0.0052, 0}, {0.171, 0.070, 0.0026, 2} };

float4 back(float2 p, constant Frame &f, texture2d<float> noise) {
    float t = f.time.x, px = f.view.y, q = f.view.w, b = breath(f), lively = smoothstep(0.15, 0.75, f.mood.x);
    // The drop opens the sky. So does everybody who raises both arms, a little, and each hand lifts the hem of the curtain above it.
    float2 h0 = held(f, 0), h1 = held(f, 1), h2 = held(f, 2), h3 = held(f, 3), h4 = held(f, 4), h5 = held(f, 5), h6 = held(f, 6), h7 = held(f, 7);
    float4 near = (p.x - float4(h0.x, h1.x, h2.x, h3.x)) / 0.105, more = (p.x - float4(h4.x, h5.x, h6.x, h7.x)) / 0.105;
    near = 1 - exp(-near * near) * float4(h0.y, h1.y, h2.y, h3.y); more = 1 - exp(-more * more) * float4(h4.y, h5.y, h6.y, h7.y);
    float4 both = 1 - 0.42 * float4(h0.y * h1.y, h2.y * h3.y, h4.y * h5.y, h6.y * h7.y);
    float open = 1 - (1 - opening(f)) * both.x * both.y * both.z * both.w * (1 - 0.24 * smoothstep(0.65, 0.95, f.mood.x)), pull = 1 - near.x * near.y * near.z * near.w * more.x * more.y * more.z * more.w;
    // The horizon is the one of the ground. With the kit's water in front of us only a strip at the far shore is ours.
    float2 s = layer(p, 14, f);
    float e = p.y - (f.veil.z + f.eye.z * p.x), below = max(0.0, -e);
    bool lake = e < 0, water = f.eye.w > 1.5 && f.eye.w < 2.5;
    if (water && below > 0.11 && q < 0.6) return float4(f.colours[0].rgb * 0.12 + f.colours[2].rgb * 0.010, 1);

    float2 tone = key(p, f); float front = tone.y; Hues h = hues_at(tone, f);
    float2 sky = s; float up = e, bright = 1;
    if (lake) {
        float away = 1 / (below + 0.05), moves = smoothstep(0.0, 0.10, below);
        float r = noise.sample(smooth_repeat, float2(s.x * away * 0.050, away * 0.115 + t * 4 / 1024)).r + 0.5 * noise.sample(smooth_repeat, float2(s.x * away * 0.11 + 0.3, away * 0.29 - t * 7 / 1024)).r - 0.75;
        up = max(below * 1.05 + r * 0.004 * moves, 0.0005); sky.x += r * 0.003 * moves;
        bright = water ? 1 : mix(0.85, 0.22, smoothstep(0.0, 0.42, below));
    }

    // Night, a little lighter towards the horizon.
    float3 c = f.colours[0].rgb * (0.30 + 0.8 * exp(-up * 6)) + h.next * 0.006 * smoothstep(0.1, 0.6, up) + h.rose * 0.012 * exp(-up * 42) + (h.next * 0.034 + h.violet * 0.030 + f.colours[4].rgb * 0.006) * exp(-up * (13 + 7 * open)) * (0.7 + 0.3 * b) * (1 - 0.35 * open);
    // When the sky opens we fall into the stars: they stream away from a place above the dancer.
    float2 far = layer(float2(p.x, lake ? p.y + 2 * below : p.y), 400, f) - float2(0, 0.22); far *= 1 - 0.24 * open;
    float2 s1 = below > 0.10 ? 0 : stars(far + 3.1, 44, 0.34, px, t), s2 = q > 0.6 && below < 0.10 ? stars(turn(0.8) * far * 1.03 + 7.7, 21, 0.20, px, t * 0.7) : 0;
    c += (s1.x * starlight(s1.y) + s2.x * mix(starlight(s2.y), pure(s2.y * 5) + 0.4, 0.35)) * 0.95 * smoothstep(0.0, 0.012, f.view.x * 0.5 - abs(p.x)) * smoothstep(0.0, 0.16, up) * (1 + 1.2 * open);

    // Behind the sky there is more sky: the Milky Way, only while it is open.
    if (open > 0.01 && !lake) {
        float2 m = turn(-0.95) * far * float2(1, 1); float dust = noise.sample(smooth_repeat, m * float2(0.55, 1.1) + 0.21).r, fine = noise.sample(smooth_repeat, m * float2(3.1, 4.6) + 0.63).r, across = (m.y - 0.02 + 0.10 * (dust - 0.5)) / 0.105;
        float band = exp(-across * across), lane = smoothstep(0.62, 0.40, dust * 0.6 + fine * 0.4 + 0.10 * exp(-across * across * 9));
        c += (mix(mix(h.next, h.violet, 0.45 * smoothstep(0.25, 0.60, dust)), h.wine * 0.6 + h.pale * 0.35, band * band * smoothstep(0.45, 0.85, fine) * 0.7) * 0.44 * band * (0.10 + 1.5 * fine * fine) * (0.12 + 0.88 * lane)) * open * smoothstep(0.05, 0.30, up);
    }

    // A planet, well clear of the horizon, mostly night. Only the curtain lights it, from the upper right, and its thin air shines like pearl there.
    float2 o = float2(sky.x + 0.185, up - 0.128) + (layer(0, 14, f) - layer(0, 40, f)) * float2(1, 0); float R = 0.072, d = length(o);
    if (d < R * 1.7) {
        float3 n = float3(o / R, sqrt(max(0.0, 1 - d * d / (R * R))));
        float day = dot(n, normalize(float3(0.62, 0.66, -0.12))), disc = smoothstep(R + px, R - px * 1.5, d);
        float3 g = float3(turn(0.42) * n.xy, n.z); float swirl = noise.sample(smooth_repeat, float2(g.x * 0.16 + t / 1024, g.y * 0.30)).r;
        float bands = noise.sample(smooth_repeat, float2(g.x * 0.07 / (0.4 + n.z) + t / 1024, g.y * 0.55 + swirl * 0.09)).r;
        float3 shine = mix(h.lead, h.next, bands) * 0.55 + h.pale * 0.12, pearl = film(n.z, 0.30 + 0.35 * bands);
        float3 ball = shine * smoothstep(0.05, 0.85, day) * (0.25 + 0.9 * bands) * (0.40 + 0.25 * b) + pearl * shine * pow(1 - n.z, 3.0) * smoothstep(-0.2, 0.6, day) * 1.4
                    + (f.colours[0].rgb * 0.40 + h.violet * 0.012 * (0.4 + bands)) * (0.4 + 0.6 * n.z);
        c = mix(c, ball, disc);
        float limb = smoothstep(-0.35, 0.95, dot(o / max(d, 1e-4), float2(0.685, 0.729)));
        c += mix(h.violet, shine, limb) * (exp(-abs(d - R) * 420) * (0.05 + 0.50 * limb * limb) + exp(-max(0.0, d - R) * 60) * (1 - disc) * 0.12 * limb * limb);
    }

    float zenith = mix(1.8, 0.74, open); float2 drift = float2(slow(t, 5) + slow(f.time.z, 9), slow(t, 11) + slow(f.time.z, 12));
    float power = (0.65 + 0.26 * lively + 0.04 * f.sound.w + 0.16 * b + 0.03 * f.sound.x) * (1 - 0.30 * f.mood.w) * (1 + 0.16 * open), full = saturate((q - 0.4) / 0.6);
    Curtain main { -2.2, 1.5, 0.215, 0.02, 0.205 * (1 + 0.40 * open), 2.35, 0.6 + f.time.w * 1.2, 0.035, 0.018, 1.0 };
    float lift = (1 + 0.05 * b + 0.22 * open) * (1 + 0.26 * pull);

    // The curtains. Upright lines meet far above us. At the drop they meet right over the dancer, and the curtain is drawn aside and up.
    float x = sky.x / max(0.14, 1 - up / zenith) * (1 - 0.16 * open), blur = lake ? 0.02 + 0.6 * smoothstep(0.0, 0.45, below) : 0;
    c += curtain(x, up, main, f, noise, h, int(mix(lake ? 9.0 : 12.0, below > 0.11 ? 10.0 : lake ? 14.0 : 22.0, full)), drift, lift, open, blur, true) * power * 8.6 * (1 + 0.22 * pull);
    Curtain behind { -2.4, 0.2, 0.20, -0.05, 0.42, 1.7, 3.9 + f.time.w * 2.0, 0.05, 0.05, 1.6 };
    if (q > 0.6 && below < 0.12) c += curtain_far(x, up, behind, f, noise, h, 6, drift.yx * float2(0.6, 0.8), 1 + 0.03 * b + 0.5 * open, open, blur) * power * (0.9 + 0.5 * open);
    // Behind them, only while the sky is open: rays from everywhere that lead up to one point.
    if (open > 0.01 && !lake) {
        float2 to = float2(sky.x, zenith - up); float ray = noise.sample(smooth_repeat, float2(to.x / max(0.05, to.y) * 0.33 + 0.2, f.time.z * 11 / 1024)).r, wide = noise.sample(smooth_repeat, float2(to.x / max(0.05, to.y) * 0.09 + 0.6, f.time.z * 5 / 1024)).r;
        c += (mix(h.next, h.lead, smoothstep(0.4, 0.6, wide)) * 0.50 + h.violet * 0.16) * ray * ray * smoothstep(0.35, 0.7, wide) * smoothstep(0.10, 0.45, up) * open * 0.30;
    }

    // One ridge of ice, higher to the right. Its snow is green on the side of the curtain and violet on the other, and mist lies at its foot.
    if (up < 0.115) {
        float3 a = noise.sample(smooth_repeat, float2(s.x * 1.3 + 0.10, 0.43)).rgb, b2 = noise.sample(smooth_repeat, float2(s.x * 4.7 + 0.31, 0.77)).rgb; float top = -1, face = 0;
        for (int i = 0; i < 5; i++) { float side = s.x - peaks[i].x, h2 = peaks[i].y - (side < 0 ? -side * peaks[i].z : side * peaks[i].w); if (h2 > top) { top = h2; face = side; } }
        top = max(0.0, top) + ((a.g - 0.62) * 0.036 + (b2.g - 0.62) * 0.016) * smoothstep(-0.004, 0.030, top);
        if (up < top + px * 2) {
            // Each summit has a bright side towards the curtain and a cool one. Snow lies in streaks that run down the slope, and thins out below.
            float down = saturate((top - up) / 0.055), turnedaway = smoothstep(-0.020, 0.020, face + (a.r - 0.5) * 0.030 + (b2.r - 0.5) * 0.012);
            float streak = noise.sample(smooth_repeat, float2(s.x * 5.5 + (turnedaway - 0.5) * up * 5.0, up * 1.6 + 0.2)).r * 0.6 + noise.sample(smooth_repeat, float2(s.x * 13.0 + (turnedaway - 0.5) * up * 11.0, up * 3.4 + 0.6)).r * 0.4;
            float snow = smoothstep(0.38, 0.62, streak + 0.20 - 0.42 * down) * (1 - 0.75 * down);
            float3 rock = f.colours[0].rgb * 0.14 + mix(mix(h.next, h.pale, 0.55) * 0.105 + h.lead * 0.020, mix(h.violet, h.next, 0.35) * 0.075, turnedaway) * (0.06 + 0.94 * snow) * (0.45 + 0.65 * power);
            float3 mist = (h.next * 0.045 + h.violet * 0.034 + h.rose * 0.010 + f.colours[4].rgb * 0.006) * (0.8 + 0.3 * b);
            rock = mix(rock, mist, 0.85 * exp(-up * 85) + 0.12);
            c = mix(c, rock, smoothstep(top + px * 1.4, top - px * 1.4, up));
        }
    }
    // The lamps on the shore. Each listens to its own part of the music.
    if (up < 0.22) {
        for (int i = 0; i < 4; i++) {
            float aside = abs(sky.x - lamps[i].x); if (aside > 0.05) continue;
            float hears = i == 0 ? f.sound.x : i == 3 ? f.sound.z : f.sound.y, tall = lamps[i].y * (0.6 + 0.5 * hears) * (0.9 + 0.2 * sin(slow(t, 60 + 23 * i) + i)), grows = lamps[i].z * (1 + up * 9);
            float3 hue = lamps[i].w < 0.5 ? float3(1.0, 0.50, 0.16) : lamps[i].w < 1.5 ? h.rose * 1.1 : h.next;
            float beam = exp(-aside * aside / (grows * grows)) * lamps[i].z / grows + 0.10 * exp(-aside / 0.010);
            c += hue * (beam * exp(-up / (tall * 0.45)) * 0.20 + exp(-(aside * aside + up * up * 1.6) / 0.0000065) * 0.9) * (0.45 + 0.7 * hears);
        }
    }
    if (front > -0.25 && front < 0.45) c += mix(h.rose, h.next, saturate(front * 2.0)) * exp(-abs(front) * (front < 0 ? 26 : 7)) * 0.10 * f.mood.z;
    if (lake && water) {
        // The kit's water mirrors less and less towards us. What shines up through it is a quarter of what we paint here, tinted by the world, so this makes the mirror whole.
        float3 through = 0.26 * mix(f.colours[1].rgb, float3(1), 0.3);
        c = mix(c, f.colours[0].rgb * 0.12 + c * mix(0.60, 0.42, smoothstep(0.1, 0.4, below)) / through, smoothstep(0.05, 0.11, below));
    }
    else if (lake) c = mix(f.colours[0].rgb * 0.12 + f.colours[2].rgb * 0.010, c * bright, 0.94);
    // Cold air above the shore, and here and there a line of light where the water begins.
    if (abs(e) < 0.14) {
        c += (h.next * 0.020 + h.rose * 0.010) * exp(-abs(e) * 60) * (0.7 + 0.4 * b) * power;
        if (abs(e) < 0.012) {
            float glint = smoothstep(0.42, 0.75, noise.sample(smooth_repeat, float2(s.x * 0.9 + t * 2 / 1024, 0.83)).r);
            c += mix(h.lead, h.pale, 0.4) * 0.10 * glint * exp(-abs(e + 0.0015) * 800) * power;
        }
    }
    return float4(c, 1);
}

/// Where the light that a hand has left at this place has gone since. It rises a little and folds to the side like the large curtain, so even a straight stroke unfurls.
inline float2 drifted(float4 a, float t1, float hph) {
    return a.xy + a.z * float2(0.105 * fsin_t(a.y * 2.069014 + hph + t1), 0.020);
}

/// Tint accumulated hand-curtain scalar weights without computing unused curtain hues (wine, red, gold).
inline float3 hand_tint(float4 acc, float paleA, float2 p, constant Frame &f) {
    float turn = f.mood.z > 0 ? key(p, f).x : key(float2(0), f).x;
    float3 g = f.colours[2].rgb, v = f.colours[1].rgb;
    float3 lead = hued(g, turn), next = hued(g, 0.68 + turn * 0.7), violet = hued(v, turn * 0.25);
    float3 rose = hued(v, 1.15 + turn * 0.2) * float3(1.15, 0.8, 0.75) + 0.03;
    return lead * acc.x + next * acc.y + violet * acc.z + rose * acc.w + f.colours[4].rgb * paleA;
}

float4 aura(float d, float2 edge, float2 p, constant Frame &f, texture2d<float> noise) {
    if (d < -0.02) return 0;
    bool rich = f.view.w > 0.55;
    int nHands = hands(f);
    float t = f.time.x, t1 = t * (150.0 / 1024.0);
    float3 written = 0;
    // What the hands leave behind: a small curtain of northern light, tightly culled per hand and streamed with low register pressure.
    int kMax = rich ? (nHands > 4 ? 11 : 13) : 10, kFine = nHands > 4 ? 1 : 4, kStep = nHands > 4 ? 3 : 2;
    for (int hand = 0; hand < nHands; hand++) {
        float4 rb = f.reach[hand];
        if (any(rb != 0) && (rb.z < rb.x || p.x < rb.x - 0.19 || p.x > rb.z + 0.19 || p.y < rb.y - 0.05 || p.y > rb.w + 0.25)) continue;
        constant float4 *at = f.trail + hand * 16;
        float hph = hand * 0.334225;
        float2 lo = 9, hi = -9; float maxW = 0;
        for (int i = 0; i < 16; i += 4) {
            float4 a = at[i];
            if (a.z >= 0 && a.z < 1.50) {
                float2 dp = drifted(a, t1, hph);
                float s = 0.078 + 0.026 * a.z;
                lo = min(lo, float2(dp.x - s, dp.y)); hi = max(hi, float2(dp.x + s, dp.y)); maxW = max(maxW, a.w);
            }
        }
        if (maxW <= 0.08 || p.x < lo.x || p.x > hi.x || p.y < lo.y - 0.08 || p.y > hi.y + 0.25) continue;

        float4 acc = 0; float paleA = 0;
        bool haveN = false; float rayH = 0, torn = 0.5;
        float4 prev = at[0]; float2 pPrev = drifted(prev, t1, hph);
        for (int k = 1; k < kMax; k += (rich ? (k < kFine ? 1 : kStep) : 3)) {
            float4 b = at[k]; float2 p1 = drifted(b, t1, hph);
            float4 a = prev; float2 p0 = pPrev;
            prev = b; pPrev = p1;
            if (a.z < 0 || b.z < 0 || max(a.w, b.w) <= 0.12 || min(a.z, b.z) >= 1.50) continue;
            float s0 = 0.006 + 0.026 * a.z, s1 = 0.006 + 0.026 * b.z, sHi = max(s0, s1);
            if (p.x < min(p0.x, p1.x) - sHi || p.x > max(p0.x, p1.x) + sHi || p.y < min(p0.y, p1.y) - 0.04 || p.y > max(p0.y, p1.y) + 0.22) continue;
            float a0 = (p.x - p0.x) / s0, a1 = (p.x - p1.x) / s1, da = a1 - a0; if (abs(da) < 1e-3) da = 1e-3;
            float cover = abs(gathered(a1) - gathered(a0)) * 0.9375, m = min(1.0, 0.5 * abs(a0 + a1));
            float dx = abs(p1.x - p0.x), dy = abs(p1.y - p0.y), flat = dx / (dy + dx + 1e-4), steep = dy * (1 - flat);
            float m2 = 1 - m * m, edge_on = m2 * m2 * steep * 3.2;
            float kk = saturate(0.5 - 0.5 * (a0 + a1) * da / (da * da + 0.12)), age = mix(a.z, b.z, kk), fast = mix(a.w, b.w, kk), up = p.y - mix(p0.y, p1.y, kk);
            if (!haveN) {
                float fine = noise.sample(smooth_repeat, float2(p.x * 4.3 + 0.2, t * 6 / 1024), level(0)).r;
                if (rich) {
                    float wide = noise.sample(smooth_repeat, float2(p.x * 1.3 + 0.6, 0.3), level(0)).r;
                    rayH = fine * 0.6 + wide * 0.4; rayH *= rayH;
                    torn = noise.sample(smooth_repeat, p * 1.6 + float2(0.3, t * 11 / 1024), level(0)).r;
                } else { rayH = fine * fine; torn = fine; }
                haveN = true;
            }
            float fades = saturate(1 - age / 1.5 - 0.55 * age * (1 - torn));
            if (fades <= 0 || fast <= 0.12) continue;
            float wAll = smoothstep(-0.004 - 0.022 * (1 - flat) - 0.008 * age, 0.004 + 0.022 * (1 - flat), up) * smoothstep(0.22, 0.15, up) * fades * smoothstep(0.12, 0.8, fast);
            float hot = exp(-age * 5), tall = (0.030 + 0.17 * rayH) * (0.8 + 0.5 * age) * mix(0.32, 1.0, flat), low = max(0.0, up);
            float rGain = (0.25 + 2.6 * rayH) * (1 + 1.2 * hot) * (cover + edge_on) * wAll;
            float eMain = exp(-low / tall) * rGain, ag = saturate(age * 0.9);
            acc.x += eMain * (1 - ag);
            acc.y += eMain * ag;
            if (rich && up > 0) acc.z += 0.45 * smoothstep(0.0, 0.07, up) * exp(-low / (tall * 1.6)) * rGain;
            if (low < 0.07) {
                float hc = flat * cover * wAll;
                acc.w += exp(-low / (0.005 + 0.006 * age)) * 2.0 * hc;
                paleA += exp(-low / 0.003) * (0.25 + 1.8 * hot) * hc;
            }
        }
        if (acc.x + acc.y + acc.z + acc.w + paleA > 0) {
            float3 sum = hand_tint(acc, paleA, p, f);
            written += hand < 2 ? sum : hued(sum, own_hue[hand / 2]);
        }
    }
    float maxD = rich ? 0.34 : 0.22;
    if (d > maxD) return float4(written, 0);
    Hues h = hues_at(key(p, f), f);
    float b = breath(f), open = opening(f), out = max(0.0, d), lively = smoothstep(0.15, 0.75, f.mood.x);
    // Faint upright rays that drift through it. Everything hangs on the place and the distance alone, so it has no seams.
    float ray, flow;
    if (rich) {
        ray = noise.sample(smooth_repeat, float2(p.x * 1.3 + 0.3, p.y * 0.05 + t * 6 / 1024)).r * 0.45 + noise.sample(smooth_repeat, float2(p.x * 4.1, p.y * 0.07 - t * 9 / 1024)).r * 0.55;
        flow = noise.sample(smooth_repeat, float2(p.x * 0.8 + 0.7, p.y * 0.55 - t * 14 / 1024)).r;
    } else {
        float2 ns = noise.sample(smooth_repeat, float2(p.x * 2.2 + 0.3, p.y * 0.20 - t * 8 / 1024)).rg;
        ray = ns.x; flow = ns.y;
    }
    float there = nHands > 2 ? max(f.dancer.w, max3(f.heads[1].w, f.heads[2].w, f.heads[3].w)) : f.dancer.w; float4 body = body_near(p, f); float high = smoothstep(-0.35, 0.45, (p.y - body.y) / body.z);
    float reach = (0.044 + 0.014 * lively + 0.022 * b + 0.018 * open) * (1 - 0.15 * f.mood.w) * (0.62 + high * (0.28 + 0.9 * ray));
    // The light comes from the curtain, above and to the right. That side glows, the other one is nearly gone.
    // It hangs on the place alone. The direction to the outline jumps between arm and body and would draw a comb.
    float side = dot(p - body.xy, float2(0.60, 0.80)) / body.z, lit = mix(0.14, 1.0, smoothstep(-0.38, 0.42, side));
    // Three hues flow up through it. From the outline outwards the light goes from pale through the leading hue and its neighbour into violet. The far side shimmers in rose.
    float turn = 0.5 + 0.5 * cos((flow * 1.6 + p.y * 1.1 - f.beat.y / 8) * 2 * M_PI_F);
    float3 lead = mix(mix(h.lead, h.next, smoothstep(0.1, 0.6, turn)), h.gold * 0.8 + h.rose * 0.3, smoothstep(0.72, 1.0, turn) * 0.8);
    float k = out / reach, near = exp(-out * 80), wide = exp(-k * 2.2), last = exp(-k * k * 0.9), dark = 1 - lit;
    float3 c = (h.pale * near * 0.12 + lead * wide * (0.09 + 0.72 * ray * ray)) * lit + mix(h.violet, h.wine, turn) * last * (1 - 0.8 * wide) * (0.04 + 0.24 * ray * ray) * mix(0.5, 1.0, lit)
             + mix(h.rose, h.violet, turn) * wide * dark * (0.03 + 0.42 * ray * ray) * (0.75 + 0.5 * f.sound.y);
    c *= 0.62 + 0.16 * lively + 0.32 * b + 0.25 * open; if (body.w != 0) c = hued(c, body.w * 0.6);
    return float4(c, wide * 0.08 * lit) * there * smoothstep(maxD, maxD * 0.42, out) + float4(written, 0);
}

float4 front(float2 p, constant Frame &f, texture2d<float> noise) {
    float t = f.time.x, px = f.view.y; float3 c = 0; float a = 0; bool rich = f.view.w > 0.55;
    // Diamond dust at three depths (two at low quality): crystals of ice that sink and turn, each flashing in one pure colour. Most of them are dark at any moment.
    float bass = 0.6 + 0.8 * f.sound.x * f.mood.x;
    int layers = rich ? 3 : 2;
    for (int i = 0; i < layers; i++) {
        float cells = i == 0 ? 6 : i == 1 ? 13 : 27, falls = i == 0 ? 64 : i == 1 ? 96 : 128, near = i == 0 ? 0.4 : i == 1 ? 0.75 : 1.6;
        float2 g = (p + f.eye.xy / near) * cells; g.x += 0.22 * sin(slow(t, 23) + p.y * 2 + i); g.y += t * falls / 1024;
        float2 id = floor(g); float3 h = hash23(float2(id.x, fmod(id.y + 8 * falls, falls)) + 19.7 * i);
        float own = fract(h.z * 31.7); if (h.z > (i == 0 ? 0.40 : 0.72)) continue;
        float fc = 0.5 + 0.5 * cos(slow(t, floor(50 + 120 * h.y)) + h.z * 97), fc2 = fc * fc, fc4 = fc2 * fc2, fc8 = fc4 * fc4, faces = fc8 * fc4 * fc2;
        float wv = 0.5 + 0.5 * cos((p.x * 0.9 + h.x * 0.15 - f.beat.y / 8) * 2 * M_PI_F); wv *= wv; float wave = wv * wv;
        float own2 = own * own, light = (0.02 + 0.85 * wave * own2 + (0.8 + 2.8 * own2) * faces) * bass; if (light < 0.02) continue;
        float2 fr = fract(g) - 0.5, in = abs(fr), d = turn(slow(t, floor(30 + 90 * h.x)) + h.y * 6.28) * (fr - (h.xy - 0.5) * 0.7) / cells;
        float own4 = own2 * own2, wide = max(px * 1.0, (i == 0 ? 0.0013 : 0.0008) * (0.55 + 0.9 * own2)), tall = wide * (1.0 + 2.2 * own4 * own4);
        float invW2 = 1.0 / (wide * wide), body = exp(-d.x * d.x * invW2 - d.y * d.y / (tall * tall)), shine = exp(-dot(d, d) * invW2 * (1.0 / 30.0)) * 0.10 * faces * smoothstep(0.5, 0.40, max(in.x, in.y));
        c += (pure(own * 5.0 + h.x) * (0.55 * body + 1.5 * shine) + (0.35 + 0.65 * own) * body * body * body) * light;
    }
    // None of it in front of Juju.
    float2 friend_ = (p - f.juju.xy) / max(0.05, f.juju.z * 0.62); if (f.juju.w > 0) c *= smoothstep(0.80, 1.15, length(friend_));
    // A thin breath of mist over the ice. It makes way for the legs and for Juju.
    float high = p.y - f.veil.w;
    if (abs(high - 0.02) < 0.13) {
        float2 push = 0; float room = 1;
        for (int i = 0; i < hands(f); i++) {   // as many feet as hands
            float4 feet = i < 2 ? f.feet : f.steps[i / 2]; float ground = i < 2 ? f.veil.w : min(feet.y, feet.w) - 0.02, sure = i < 2 ? f.dancer.w : f.heads[i / 2].w;
            float2 d = p - float2(i & 1 ? feet.z : feet.x, ground + 0.03); float k = exp(-dot(d * float2(25, 11), d * float2(25, 11)));
            push += d * k * 0.7 * sure; room *= 1 - 0.95 * k * sure;
        }
        if (f.juju.w > 0) room *= smoothstep(0.75, 1.25, length(friend_));
        float2 m = p - push;
        float n = rich
            ? noise.sample(smooth_repeat, float2(m.x * 0.38 + t * 8 / 1024, m.y * 3.1 + 0.3)).r * 0.55 + noise.sample(smooth_repeat, float2(m.x * 0.95 - t * 13 / 1024, m.y * 9.0 + 0.7)).r * 0.45
            : noise.sample(smooth_repeat, float2(m.x * 0.55 + t * 8 / 1024, m.y * 4.5 + 0.3)).r;
        float band = (high - 0.022) / 0.042, thick = smoothstep(0.34, 0.72, n) * exp(-band * band) * room * (0.8 + 0.3 * breath(f));
        a = thick * 0.16; c += (f.colours[2].rgb * 0.090 + f.colours[4].rgb * 0.040 + f.colours[1].rgb * 0.060) * thick;
    }
    return float4(c * f.veil.x, a * f.veil.x);
}

} }
SPACE_WORLD(aurora)
