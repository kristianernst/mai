// What they stand on: a floor in true perspective, from the horizon to the lens, that ends softly in space.
// Glass, water, dust or grid. f.eye.w says which one. How it works, and what it needs from others: Ground.md.
#include "Space.h"

namespace space { namespace underfoot {

constexpr sampler edge(coord::normalized, address::clamp_to_edge, filter::linear);

constant float LENS = 0.9;   // from the lens to the dancer, in heights of the view at the dancer
constant float TALL = 0.2;   // how high the lens is over the floor, same unit

/// Everything this floor is lit by and mirrors.
struct World { texture2d<float> noise, camera, matte, back, outline, aura, juju, lights; bool live; };

/// One place on the floor.
struct Spot {
    float2 p;        // in the view
    float2 at;       // on the floor, x to the right and y away from the lens. The dancer stands at y = LENS
    float2 grain;    // how much floor one pixel covers, along x and y
    float below;     // how far under the horizon
    float horizon;
    float fresnel;   // 0 looking straight down … 1 along the floor
};

/// The feet: where they touch, or would touch, the floor.
struct Feet { float2 sole[2]; float2 at[2]; float lift[2]; float2 middle; float line; float there; float pool; float small; };   // small: how dark it is right under Juju

/// How a floor lies there and shines, before anything is mirrored in it.
struct Skin { float2 slope; float rough, blur, mirror; float4 crack; };

/// What every floor gets to paint with: the mirrored world, the dancer and Juju in front of it, the light around the feet, and glitter.
struct Paint { float3 up; float4 who; float lamp, touch; float2 glint; float3 lights; };

/// What steps do to the floor.
struct Stir { float2 slope; float3 light; float ember; };

inline float sq(float x) { return x * x; }
inline float2 to_uv(float2 p, constant Frame &f) { return float2(p.x / f.view.x + 0.5, 0.5 - p.y); }
/// All hues of the world on one smooth, closed curve through its five colours, all about equally bright. A cheap cousin of `shades()`, which
/// is too slow to be asked several times a pixel. Every eight bars it moves on.
struct Hues { float3 all, a, b, c, d; float key; };
inline Hues hues(constant Frame &f) {
    float eight = f.beat.y / 32; Hues h = { 0, 0, 0, 0, 0, (floor(eight) + smoothstep(0.0, 0.04, fract(eight))) * 5 / 32 };
    const float4 turns[5] = { float4(1, 0, 1, 0), float4(0.3090, 0.9511, -0.8090, 0.5878), float4(-0.8090, 0.5878, 0.3090, -0.9511), float4(-0.8090, -0.5878, 0.3090, 0.9511), float4(0.3090, -0.9511, -0.8090, -0.5878) };
    for (int i = 0; i < 5; i++) {
        // Pale colours borrow their hue from the strong ones.
        float3 c = f.colours[i].rgb; float most = max(c.r, max(c.g, c.b)), pale = smoothstep(0.55, 0.15, 1 - min(c.r, min(c.g, c.b)) / max(1e-3, most));
        c = mix(c, 0.5 * (f.colours[1].rgb / max(0.05, f.colours[1].r + f.colours[1].g + f.colours[1].b) + f.colours[2].rgb), 0.75 * pale); float y = dot(c, float3(0.2126, 0.7152, 0.0722)); c = (y + (c - y) * 1.5) * (0.45 / (0.10 + y));
        h.all += c * 0.2; h.a += c * turns[i].x * 0.4; h.b += c * turns[i].y * 0.4; h.c += c * turns[i].z * 0.4; h.d += c * turns[i].w * 0.4;
    }
    return h;
}
/// Any number is a hue, one round for every whole one. Around 0.5 are the accent and the glow.
inline float3 tone(Hues h, float t) {
    t = (t + h.key) * 2 * M_PI_F; float x = cos(t), y = sin(t);
    float3 c = max(0.0, h.all + h.a * x + h.b * y + h.c * (x * x - y * y) + h.d * (2 * x * y));
    // It swings to the neighbours on both sides, by almost forty degrees of the wheel.
    float a = 1.3 * x * y, even = (c.r + c.g + c.b) / 3; return max(0.0, even + (c - even) * (1 - a * a * 0.5) + float3(c.b - c.g, c.r - c.b, c.g - c.r) * 0.577 * a * (1 - a * a / 6));
}
inline float bright(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }

inline float3 linear_from(float3 c) { return c * (c * (c * 0.305306011 + 0.682171111) + 0.012522878); }

/// The horizon tilts a little with the eye.
inline float horizon_at(float x, constant Frame &f) { return f.veil.z + f.eye.z * x; }
/// From the view to the floor. The place under the dancer never moves, whatever the eye does. Far places slide a little.
inline float2 project(float2 p, constant Frame &f) {
    float s = TALL / max(1e-4, horizon_at(p.x, f) - p.y), here = TALL / max(0.02, f.veil.z - f.veil.w), v = f.eye.x * 0.8;
    return float2(p.x * s - v * (s - here), LENS * s);
}

inline Feet stand(constant Frame &f, World w, float horizon) {
    // Without a floor yet, it lies somewhere under the picture.
    Feet k; float floor = f.veil.w < horizon - 0.02 ? f.veil.w : -0.65; k.there = f.dancer.w; k.small = 0;
    for (int i = 0; i < 2; i++) {
        float2 foot = i == 0 ? f.feet.xy : f.feet.zw;
        bool seen = foot.y > -0.5 && foot.y < min(horizon, f.dancer.y) + 0.12 && any(foot != 0);
        // The joint is the ankle. The outline knows where the sole ends.
        float2 under = foot - float2(0, 0.085), sole = foot - float2(0, 0.03);
        float3 o = w.outline.sample(edge, to_uv(under, f), level(0)).xyz;
        if (o.x > 0 && o.x < 0.12) sole = under - o.yz;
        k.lift[i] = seen ? max(0.0, foot.y - 0.02 - f.veil.w) : 0;
        // A little higher may just be a little further back, so the reflection only lets go when it is really in the air.
        float air = k.lift[i] * smoothstep(0.003, 0.028, k.lift[i]);
        k.sole[i] = seen ? float2(sole.x, sole.y - air) : float2(f.dancer.x + (i == 0 ? -0.04 : 0.04), floor);
        k.at[i] = project(k.sole[i] + float2(0, 0.007), f);
    }
    k.middle = (k.at[0] + k.at[1]) / 2;
    k.line = min(k.sole[0].y, k.sole[1].y);
    k.pool = 0.34 * (0.75 + 0.25 * f.sound.x) * (1 - 0.45 * f.mood.w) + (k.lift[0] + k.lift[1]) * 0.8;
    return k;
}

/// The world, mirrored at the horizon. Rough floors smear it, mostly up and down.
inline float3 sky(Spot s, float2 slope, float rough, constant Frame &f, World w, float grain) {
    float2 q = float2(s.p.x + slope.x * 1.2, s.horizon + abs(s.below + slope.y * 1.6));
    int n = f.view.w > 0.6 ? 3 : 1; float3 sum = 0;
    for (int i = 0; i < n; i++) sum += w.back.sample(edge, to_uv(q + rough * float2(0.25 * sin(i * 2.4 + 1), (i + 0.25 + 0.5 * grain) / n * 2 - 1), f), level(0)).rgb;
    return sum / n;
}

/// The dancer upside down under their own feet, and what hugs them. rgb light, a how much of the sky they cover.
inline float4 mirrored(Spot s, Feet k, float2 slope, float rough, constant Frame &f, World w, float grain) {
    // Each leg turns over at its own foot.
    float2 d = float2(s.p.x) - float2(k.sole[0].x, k.sole[1].x), near = 1 / (d * d + 0.0004);
    float line = dot(near, float2(k.sole[0].y, k.sole[1].y)) / (near.x + near.y), high = line - s.p.y;
    if (high < 0 || k.there < 0.01) return 0;
    float2 q = float2(s.p.x, line + high) + slope * float2(0.5, 1.0) * min(1.0, high * 9);
    float blur = 0.0018 + rough * high, fade = k.there * exp(-high * 3.0);
    float3 o = nearest(to_uv(q, f), w.outline);
    float who = smoothstep(blur, -blur, o.x + 0.0015);
    float3 body = 0;
    if (who > 0) {
        // Looks a little inside the outline, and only believes what the cut-out calls the dancer, or the room would shine through.
        float2 inward = -o.yz / max(1e-4, length(o.yz)) * sign(o.x) * clamp(o.x + blur + 0.004, 0.0, max(0.016, o.x + 0.012));
        float room = float(w.camera.get_width()) / float(w.camera.get_height()), all = 1e-3; int n = f.view.w > 0.6 ? 3 : 2;
        for (int i = 0; i < n; i++) {
            float2 uv = to_uv(q + inward + float2(sin(i * 2.4 + 0.6) * 0.3, (i + 0.25 + 0.5 * grain) / n * 2 - 1) * blur * 0.9, f) - 0.5;
            if (room > f.view.x) uv.x *= f.view.x / room; else uv.y *= room / f.view.x;
            float sure = smoothstep(0.5, 0.95, w.matte.sample(edge, uv + 0.5, level(0)).r) + 1e-3;
            body += linear_from(w.camera.sample(edge, uv + 0.5, level(0)).rgb) * sure; all += sure;
        }
        body *= (0.95 + 1.1 * f.view.z) / all * mix(float3(1), 0.72 + 0.33 * f.colours[1].rgb + 0.22 * f.colours[2].rgb, 0.42 * f.veil.x);
    }
    float3 hug = 0; float cover = 0;
    if (o.x > 0.18) {
    } else if (w.live) {
        int n = f.view.w > 0.6 ? 2 : 1; float4 sum = 0;
        for (int i = 0; i < n; i++) sum += w.aura.sample(edge, to_uv(q + float2(sin(i * 2.4) * 0.5, (i + 0.25 + 0.5 * grain) / n * 2 - 1) * blur, f), level(0));
        sum *= smoothstep(0.18, 0.13, o.x) / n; hug = sum.rgb; cover = sum.a;
    } else {
        float reach = 0.030 + 0.035 * f.mood.y + 0.02 * f.sound.x, out = max(0.0, o.x);
        hug = mix(f.colours[2].rgb, f.colours[3].rgb, exp(-out * 40)) * exp(-out / reach) * 0.7 + f.colours[4].rgb * exp(-out * 160) * 0.5;
    }
    // The aura itself hangs over the floor at the feet. Its picture takes over from there, for about the width of a hand.
    float takes = smoothstep(0.0, 0.030, high) * exp(-max(0.0, high - 0.03) * 13);
    return float4(mix(hug * takes, body, who), max(who, cover * takes)) * fade;
}

/// Juju stands on it too, a little nearer to the lens. The same, for a small white cloud.
inline float4 little(Spot s, float2 slope, float rough, constant Frame &f, World w, float grain) {
    float side = f.juju.w, line = f.juju.y - 0.3 * side, high = line - s.p.y;
    if (side <= 0 || high < 0 || high > side * 0.8 || abs(s.p.x - f.juju.x) > side * 0.62) return 0;
    float2 q = (float2(s.p.x - f.juju.x, high) + slope * float2(0.5, 1.0) * min(1.0, high * 9)) / side + float2(0, -0.3);
    float blur = (0.003 + rough * high) / side, fade = exp(-high * 4.0);
    if (!w.live) {
        float2 e = (q + float2(0, 0.03)) / float2(0.35, 0.25); float a = smoothstep(1.0 + blur * 4, 1.0 - 0.15 - blur * 4, length(e));
        return float4(mix(f.colours[4].rgb, float3(0.75), 0.6) * 0.45 * a, a) * fade;
    }
    float4 sum = 0; int n = f.view.w > 0.6 ? 3 : 1;
    for (int i = 0; i < n; i++) {
        float2 o = q + float2(sin(i * 2.4 + 0.6) * 0.5, (i + grain) / n * 2 - 1) * blur;
        // The picture brings a contact shadow along. It stays up there.
        sum += w.juju.sample(edge, float2(o.x + 0.5, 0.5 - o.y), level(0)) * smoothstep(-0.32, -0.26, o.y);
    }
    return sum / n * fade;
}

/// Steps, newest or oldest first, nobody minds. xy where, z seconds since, w how hard 0…1, negative for the left foot, 2 at the drop, 0 for none.
struct Remembered { constant float4 *all; int count() const { return 6; } float4 at(int i, constant Frame &f) const { return all[i]; } };
/// Without a memory: the feet take turns on the beat, wherever they are now.
struct Guessed {
    int count() const { return 4; }
    float4 at(int i, constant Frame &f) const {
        float beat = 1 / max(0.5, f.beat.w), hard = f.dancer.w * (0.12 + 0.38 * f.mood.y) * (1 - f.mood.w); bool left = fmod(f.beat.y - i, 2.0) < 1;
        return i == 3 ? float4((f.feet.x + f.feet.z) / 2, f.veil.w, (1 - f.mood.z) * 8 * beat, f.mood.z > 0 ? 2 : 0) : float4(left ? f.feet.x : f.feet.z, f.veil.w, (f.beat.x + i) * beat, left ? -hard : hard);
    }
};

inline float since(float t) { return 1 / sq(1 + 0.42 * max(0.0, t)); }
/// Rings run outwards from every step. Their edge shimmers like a soap film, and where they have been a few grains go on glowing.
template <typename Steps> inline Stir stir(Spot s, Steps steps, Hues h, constant Frame &f) {
    Stir o = { 0, 0, 0 };
    for (int i = 0; i < steps.count(); i++) {
        float4 step = steps.at(i, f); float hard = min(1.5, abs(step.w)), age = step.z; bool big = hard > 1.4;
        if (hard < 0.01 || age > 4) continue;
        float2 to = s.at - project(step.xy, f);
        float r = length(to) + 1e-4, all = big ? 1.7 : 0.40 + 0.35 * hard, reach = all * (1 - exp(-age * 1.7));
        if (r > reach + 0.22) continue;
        if (r < reach) o.ember = max(o.ember, min(1.0, 0.35 + hard) * since(age - r / (all - 0.75 * r) / 1.7) * smoothstep(4.0, 3.0, age));
        if (!big && age > 2.2) continue;
        float grain = (s.grain.y * abs(to.y) + s.grain.x * abs(to.x)) / r, wide = sqrt(sq((big ? 0.045 : 0.020) * (1 + age)) + grain * grain), x = (r - reach) / wide;
        if (x > 2.6 || x < -5) continue;
        float fade = hard * exp(-age * (big ? 1.0 : 2.0)) * smoothstep(0.0, 0.05, age);
        o.slope += to / r * cos(x * 2.6) * exp(-x * x * (x > 0 ? 1.0 : 0.2)) * fade * min(1.0, 0.02 / wide);
        float fine = 0.0022 + 0.0012 * age, thin = max(fine, grain * 0.8), a = (r - reach) / thin;
        o.light += mix(tone(h, 0.5 + age * 0.3), f.colours[4].rgb, 0.85 * exp(-age * 3)) * exp(-a * a) * fine / thin * 2.6 * fade;
        o.light += film(0.55 + 0.45 * abs(to.x) / r, 0.42 + x * 0.09 + 0.10 * sin(to.x / r * 5 + age * 3)) * tone(h, 0.5 + age * 0.3 + x * 0.06) * exp(-x * x * (x > 0 ? 3.0 : big ? 2.2 : 0.30)) * 0.55 * fade;
    }
    return o;
}

/// The few grains that go on glowing after a ring, each in its own hue. They go out one after the other.
inline float3 embers(Spot s, float ember, Hues h, constant Frame &f) {
    if (ember < 0.03) return 0;
    float2 cell = exp2(floor(log2(s.grain * 13))), q = s.at / cell, i = floor(q); float3 k = hash23(i + 1.9 + log2(cell.y) * 23);
    if (k.x > 0.050 * cell.x * cell.y / (s.grain.x * s.grain.y) / 169) return 0;
    float2 d = (i + 0.3 + 0.4 * fract(k.xy * 91.7) - q) * cell / s.grain; float d2 = dot(d, d);
    float live = smoothstep(0.12 + k.z * 0.6, 0.34 + k.z * 0.6, ember) * (0.75 + 0.25 * sin(f.time.x * (2 + 3 * k.y) + k.z * 40));
    return (tone(h, 0.42 + 0.30 * k.y * k.y * k.y * 3) * (exp(-d2 * 0.55) * 1.6 + exp(-d2 * 0.07) * 0.20) + f.colours[4].rgb * exp(-d2 * 1.6) * 1.5) * live;
}

/// All lights above the floor, mirrored, drawn out towards the lens, a little stronger in colour than they are.
inline float3 drawn_out(Spot s, float2 slope, World w, constant Frame &f) {
    if (!w.live) return 0;
    float3 sum = 0;
    for (int i = 0; i < 2; i++) sum += w.lights.sample(edge, to_uv(float2(s.p.x + slope.x, s.horizon + s.below * (0.70 + 0.55 * i) + slope.y), f), level(0)).rgb;
    sum = max(0.0, sum / 2 - 0.02); return max(0.0, mix(float3(bright(sum)), sum, 1.5));
}

/// Islands end somewhere, but nobody can say where.
inline float island(Spot s) {
    float2 q = (s.at - float2(0, LENS)) * float2(0.9, 0.55);
    float ragged = sin(s.at.x * 1.9 + sin(s.at.y * 1.1) * 1.3) * 0.22 + sin(s.at.y * 2.3 + s.at.x * 0.7 + 1.4) * 0.16;
    return smoothstep(2.6, 0.7, length(q) + ragged);
}

/// Dark under a foot that touches, wide and faint under one in the air.
inline float contact(Spot s, Feet k) {
    float light = 1;
    for (int i = 0; i < 2; i++) {
        float2 to = (s.at - k.at[i]) * float2(1, 0.62); float r = 0.020 + k.lift[i] * 0.9, d2 = dot(to, to) / (r * r);
        light *= 1 - k.there * 0.92 / (1 + d2 * d2) / (1 + sq(k.lift[i] * 30));
    }
    return light * (1 - 0.85 * k.small);
}

/// The light of the dancer on the floor around the feet, wider and fainter while they're in the air.
inline float pool(Spot s, Feet k) {
    float2 to = (s.at - k.middle) / k.pool; float d = dot(to, to);
    return k.there / (1 + d * 3 + d * d * 3) * 0.12 / (0.12 + (k.pool - 0.30) * (k.pool - 0.30));
}

/// Grains that catch the light, each one or two pixels big at any distance. x light, y a number of its own.
inline float2 glitter(Spot s, constant Frame &f, float share) {
    float2 cell = exp2(floor(log2(s.grain * 5.0))), q = s.at / cell, i = floor(q);
    float3 h = hash23(i + 3.7 + log2(cell.y) * 17);
    float full = cell.x * cell.y / (s.grain.x * s.grain.y) / 25;
    if (h.y > share * full) return 0;
    float2 d = (i + 0.25 + 0.5 * fract(h.xy * 57.3) - q) * cell / s.grain;
    float turning = 0.5 + 0.5 * cos(h.z * 251 + f.eye.x * 70 + f.time.x * (0.3 + h.x)), size = 0.30 + 0.5 * h.x * h.x;
    return float2(exp(-dot(d, d) / size) * pow(turning, 14.0) * (0.16 + 2.6 * pow(h.x, 6.0)), h.z);
}

// MARK: - Glass

/// Hairline scratches show only where they lie across the light, so they draw circles around the dancer.
inline float scratches(Spot s, Feet k) {
    float sum = 0; float2 lamp = normalize(s.at - k.middle + 1e-4);
    for (int i = 0; i < 2; i++) {
        float2 q = turn(i * 1.3 + 0.4) * s.at / (0.16 + 0.05 * i), c = floor(q); float3 h = hash23(c + i * 31.7);
        float2 way = float2(cos(h.x * 6.28), sin(h.x * 6.28)), d = fract(q) - 0.5 - (h.yz - 0.5) * 0.4;
        float along = dot(d, way), across = (dot(d, float2(-way.y, way.x)) + along * along * (h.z - 0.5) * 0.8) * (0.16 + 0.05 * i);
        float grain = max(s.grain.x, s.grain.y * 0.5), wide = grain * 0.8, on = abs(dot(turn(-(i * 1.3 + 0.4)) * way, lamp));
        sum += exp(-across * across / (wide * wide)) * smoothstep(0.42, 0.15, abs(along)) * min(1.0, 0.0006 / wide) * pow(1 - on, 6.0) * h.y;
    }
    return sum;
}

inline float hash_of(float a, float b) { return hash21(float2(a, b)); }
/// Straight pieces with a kink in between, as cracks in glass run. -0.5…0.5
inline float kinks(float x, float own) { float i = floor(x); return mix(hash_of(i, own), hash_of(i + 1, own), x - i) - 0.5; }

/// At the drop the pane cracks out from the feet, glows, and mends itself. Every crack thins out as it runs and most stop halfway, and every
/// song breaks it in its own way. xy how the piece leans, z the light in the cracks, w how hot.
inline float4 shards(Spot s, float2 centre, float age, float left, constant Frame &f) {
    const float n = 9; float2 to = s.at - centre; float r = length(to) + 1e-4, song = floor(f.time.w * 977), runs = 1 - exp(-age * 5.5), mends = smoothstep(0.0, 0.55, left);
    if (r > 1.75 * runs || mends < 0.01) return 0;
    float turned = atan2(to.x, to.y) / (2 * M_PI_F) * n + n, here = floor(turned), light = 0, piece = 0, before = 0, after = -1; float2 u = to / r;
    float across = max(0.0004, 0.8 * (abs(u.y) * s.grain.x + abs(u.x) * s.grain.y)), along = max(0.0004, 0.8 * (abs(u.x) * s.grain.x + abs(u.y) * s.grain.y));
    for (int i = -1; i <= 1; i++) {
        float id = fmod(here + i + n, n), own = id + song * 13; float3 k = hash23(float2(own, 3.1));
        float at = here + i + 0.5 + (k.x - 0.5) * 0.75, angle = (turned - at) / n * 2 * M_PI_F;
        // Most are short, about every fourth one runs far.
        float all = (k.y > 0.74 ? 1.25 + k.z * 0.45 : 0.34 + 0.60 * k.z) * mends, reach = all * runs, x = r * cos(angle);
        float y = r * sin(angle) - kinks(r * 8 + k.z * 9, own) * 0.10 * min(1.0, r * 5);
        // The piece between two cracks leans as one, and only as far as both of them have come.
        if (y > 0) { piece = own; before = reach; } else if (after < 0) after = reach;
        if (abs(angle) > 1.2) continue;
        float thin = 1 - r / all, wide = 0.0030 * (0.35 + k.x) * max(0.0, thin) + 0.0002, w = max(wide, across), tip = exp(-sq((r - reach) / 0.05)) * exp(-age * 2.5);
        if (r < reach) { light += exp(-y * y / (w * w)) * sqrt(wide / w) * (4.5 + 9 * tip) * (0.25 + 0.75 * thin) + exp(-abs(y) / 0.012) * 0.22 * thin; }
        // One or two branches, each thinner and shorter than where it comes from.
        for (int b = 0; b < 2; b++) {
            float2 m = hash22(float2(own, 7.7 + b)); float start = all * (0.22 + 0.40 * m.x), turn_ = (0.42 + 0.35 * m.y) * (b == 0 ? 1 : -1), length_ = all * (0.18 + 0.22 * m.y);
            float2 q = float2(x - start, y), e = float2(cos(turn_), sin(turn_)); float far = dot(q, e), off = q.y * e.x - q.x * e.y - kinks(far * 13, own + b * 5 + 40) * 0.035 * smoothstep(0.0, 0.05, far);
            if (far < 0 || far > length_ || start + far > reach) continue;
            float slim = (0.0018 * (1 - far / length_)) * (1 - start / all) + 0.0002, v = max(slim, across); light += exp(-off * off / (v * v)) * sqrt(slim / v) * 3.2 * (1 - far / length_);
        }
    }
    // Close to the feet a few short cracks run across, from one to the next, never all the way round.
    float mid = fract(turned) - 0.5, cell = fmod(here, n) + song * 13;
    for (int c = 0; c < 2; c++) {
        float2 m = hash22(float2(cell, 21.3 + c)); if (m.x > (c == 0 ? 0.62 : 0.40)) continue;
        float ring = (c == 0 ? 0.075 + 0.05 * m.y : 0.17 + 0.13 * m.y) * mends, y = r * (1 + mid * mid * 0.22) * (1 + mid * (m.y - 0.5) * 0.7) - ring, slim = 0.0013 * (1 - 1.6 * abs(mid) * m.y), v = max(slim, along);
        if (ring < 1.2 * runs) light += exp(-y * y / (v * v)) * sqrt(slim / v) * 2.4;
    }
    float hot = exp(-age * 0.85) * smoothstep(0.0, 0.2, left);
    float2 lean = hash22(float2(piece + 1, 9.1)) - 0.5;
    return float4(lean * hot * smoothstep(0.0, 0.5, 1 - r / max(0.01, min(before, after))) * mends, light * hot, hot);
}

inline Skin glass(Spot s, Stir o, float4 boom, constant Frame &f, World w) {
    float wipe = sq(w.noise.sample(smooth_repeat, s.at * float2(0.9, 0.5) + 0.2, level(0)).r); Skin k;
    k.crack = boom.w > 0 ? shards(s, boom.xy, boom.z, f.mood.z, f) : 0; k.slope = o.slope * 0.014 + k.crack.xy * 0.11;
    k.rough = 0.0020 + 0.0065 * wipe; k.blur = 0.022 + 0.055 * wipe; k.mirror = mix(0.09, 1.0, s.fresnel);
    return k;
}
inline float4 glass(Spot s, Feet k, Stir o, Skin skin, Paint a, Hues h, float4 boom, constant Frame &f, World w) {
    float3 c = f.colours[0].rgb * 0.008 + (a.up * (1 - a.who.a) + a.who.rgb * 1.7) * skin.mirror * a.touch + tone(h, 0.5) * a.lamp * 0.012;
    // A film as thin as oil on water, only at a flat angle, only where light falls on it.
    float flat = smoothstep(0.0, 0.05, s.below) * smoothstep(0.36, 0.10, s.below);
    c += film(s.fresnel, 0.25 + skin.rough * 70 + s.below * 0.8 + 0.04 * sin(s.at.x * 2 + s.at.y) + o.slope.y * 0.3) * mix(float3(1), tone(h, 0.4 + s.below * 1.5), 0.5) * 1.5 * flat * (0.012 + 0.45 * bright(a.up) + 0.4 * bright(a.lights) + 0.05 * a.lamp) * a.touch * (1 - 0.8 * a.who.a) + a.lights * 0.20 * a.touch * (1 - 0.9 * a.who.a);
    if (f.view.w > 0.6 && skin.crack.w <= 0) {
        if (a.lamp > 0.03) c += mix(f.colours[3].rgb, f.colours[4].rgb, 0.5) * a.lamp * scratches(s, k) * 6;
    }
    if (skin.crack.w > 0) {
        // The colours run outwards along the cracks, and every piece is a window of its own hue.
        float run = 0.5 + length(s.at - boom.xy) * 0.5 - boom.z * 0.35;
        c += mix(tone(h, run), f.colours[4].rgb, saturate(skin.crack.z * 0.12)) * skin.crack.z + tone(h, run + skin.crack.x * 2) * dot(abs(skin.crack.xy), 1) * 0.16;
    }
    return float4(c + o.light, 0.94);
}

// MARK: - Water

inline Skin water(Spot s, Stir o, constant Frame &f, World w) {
    float t = f.time.x, still = (1 - 0.92 * f.mood.w) * (0.40 + 0.70 * f.mood.x), far = 1 / (1 + sq(s.grain.y * 90)); float2 slope = 0; Skin k;
    for (int i = 0; i < 4; i++) {
        float a = i * 2.1 + 0.6, m = 5.0 * pow(1.75, float(i)); float2 way = float2(cos(a), sin(a));
        slope += way * cos(dot(s.at, way) * m + t * sqrt(m) * 0.55 + i * 1.7) * 0.018 / (1 + sq(s.grain.y * m * 0.5)) / (1 + i * 0.3) * mix(1.0, smoothstep(0.5, 1.5, s.at.y), i / 3.0);
    }
    float4 one = w.noise.sample(smooth_repeat, s.at * 0.8 + t * float2(0.013, 0.02), level(0)), two = w.noise.sample(smooth_repeat, s.at * 0.8 + 0.37 - t * float2(0.017, 0.011), level(0)); float2 fine = float2(one.r, two.r) - 0.5;
    k.slope = (slope + fine * 0.034 * far * smoothstep(0.65, 1.7, s.at.y)) * still + o.slope * 0.085; k.crack = float4(smoothstep(0.60, 0.92, min(one.g, two.g)) * far, one.r, 0, 0);
    k.rough = 0.003 + 0.022 * (1 - far) * still; k.blur = 0.030; k.mirror = mix(0.05, 1.0, saturate(s.fresnel - k.slope.y * 1.6 * (1 - s.fresnel)));
    return k;
}
inline float4 water(Spot s, Stir o, Skin skin, Paint a, Hues h, constant Frame &f, World w) {
    // Space shines through the skin, bent by it, and gets lost in the depth.
    float3 under = w.back.sample(edge, to_uv(s.p + skin.slope * 0.6, f), level(0)).rgb * mix(f.colours[1].rgb, float3(1), 0.3) * 0.26;
    float3 c = (under + tone(h, 0.5) * a.lamp * 0.035) * (1 - skin.mirror) + (a.up * (1 - a.who.a) + a.who.rgb * 1.7) * skin.mirror;
    // Light dances on it as a net, brightest around the feet and under the lights of the sky.
    c += tone(h, skin.crack.y * 1.6 + s.at.y * 0.35 + s.at.x * 0.2) * skin.crack.x * (0.03 + 0.40 * a.lamp + 0.9 * bright(a.lights)) + a.lights * 0.22 * (1 - 0.9 * a.who.a);
    c *= mix(1.0, a.touch, 0.75);
    // Wherever a ring has just been, tiny things in the water light up.
    c += o.light * 0.45 * (0.6 + 9 * max(0.0, o.slope.y)) + tone(h, 0.4 + 0.5 * a.glint.y) * (0.008 + a.glint.x * 0.45) * o.ember;
    return float4(c, 0.97);
}

// MARK: - Dust

/// Craters of one size, one to a cell, some fresh and some worn away. How steeply the ground climbs away from the lens.
inline float craters(float2 at, float cell, float share, float grain, float ragged) {
    float2 q = at / cell, i = floor(q); float3 h = hash23(i + cell * 91);
    if (h.z > share) return 0;
    float size = cell * mix(0.09, 0.26, h.x * h.y * 2), worn = 0.10 + 0.35 * fract(h.x * 37.7); float2 d = (fract(q) - 0.5) * cell - (h.xy - 0.5) * (cell - size * 4);
    float r = length(d) / size * (1 + ragged * 0.16), soft = worn + grain / size;
    float bowl = 1.45 * r * r * smoothstep(1 + soft, 1 - soft, r), rim = -1.5 * exp(-max(0.0, r - 1) * 3.6) * smoothstep(1 - soft, 1 + soft, r);
    return (bowl + rim) * d.y / (size * max(r, 0.05)) * (1.25 - worn * 1.6) * smoothstep(1.7, 1.25, r) / (1 + sq(grain / size * 1.3));
}

/// The sole of a shoe, toes towards the lens. Negative inside.
inline float sole(float2 d, bool left) {
    d = turn(left ? -0.20 : 0.20) * d; d.x += (left ? 0.004 : -0.004) * smoothstep(0.03, -0.03, d.y);
    float t = saturate((0.028 - d.y) / 0.056);
    return length(float2(d.x, d.y - clamp(d.y, -0.028, 0.028))) - mix(0.0115, 0.0165, t) + 0.004 * exp(-sq((t - 0.36) * 5));
}

template <typename Steps> inline float4 dust(Spot s, Feet k, Stir o, Paint a, Hues h, Steps steps, constant Frame &f, World w) {
    // Low light from behind the dancer: only what rises out of the plain is lit.
    float rise = 0;
    rise += (cos(s.at.x * 1.1 + s.at.y * 2.9 + sin(s.at.x * 1.7) * 0.8) + 0.7 * cos(s.at.y * 5.1 - s.at.x * 4.3 + 2.3)) * 0.055;
    float ragged = w.noise.sample(smooth_repeat, s.at * 1.9, level(0)).r * 2 - 1; float2 scale = float2(1.9, 5.2), reach = float2(0.006, 0.0030);
    for (int i = 0; i < 2; i++) {
        float2 q = s.at * scale[i] + i * 0.31;
        rise += (w.noise.sample(smooth_repeat, q + float2(0, reach[i]), level(0)).r - w.noise.sample(smooth_repeat, q - float2(0, reach[i]), level(0)).r) * (i == 0 ? 0.9 : 2.1) / (1 + sq(s.grain.y / (reach[i] / scale[i]) * 0.35));
    }
    rise += craters(s.at, 0.66, 0.70, s.grain.y, ragged) * 0.42 + craters(s.at + 3.3, 0.23, 0.55, s.grain.y, ragged) * 0.36 + (f.view.w > 0.6 ? craters(s.at + 7.7, 0.071, 0.55, s.grain.y, 0) * 0.32 : 0);
    // Every step leaves a print of light, deepest at the edge, with the ribs of the sole in it.
    float3 prints = 0;
    for (int i = 0; i < steps.count(); i++) {
        float4 step = steps.at(i, f); float hard = abs(step.w), age = step.z;
        if (hard < 0.01 || hard > 1.4 || age > 5) continue;
        float2 seen = abs(s.p - step.xy);
        if (seen.x > 0.09 || seen.y > 0.045) continue;
        float2 d = s.at - project(step.xy, f) - float2(0, 0.022);
        float e = sole(d, step.w < 0), soft = max(0.0012, s.grain.y * 0.6), in = smoothstep(soft, -soft, e);
        float ribs = mix(0.55 + 0.45 * smoothstep(-0.4, 0.4, sin(d.y * 620)), 0.78, saturate(s.grain.y * 160)), live = (0.4 + 0.6 * hard) * pow(saturate(1 - age / 4.8), 1.5) * smoothstep(0.0, 0.05, age), hot = exp(-age * 1.1);
        float shine = in * ribs * (0.45 + 0.75 * exp(min(0.0, e) * 240)) * 1.5 + exp(-max(0.0, e) * 70) * 0.10;
        prints = max(prints, mix(tone(h, 0.5 + age * 0.16), f.colours[4].rgb, 0.65 * hot * in) * shine * live);
    }
    float lit = saturate(0.17 - rise * 1.05 - o.slope.y * 0.45);
    float3 tint = f.colours[1].rgb / max(0.05, max(f.colours[1].r, max(f.colours[1].g, f.colours[1].b)));
    float3 sun = mix(f.colours[3].rgb, f.colours[4].rgb, 0.6), ground = mix(float3(0.32), tint * 0.36, 0.30);
    // Their shadow falls towards the lens and gets softer on the way.
    float back = max(0.0, k.middle.y - s.at.y); float2 q = float2(s.p.x / s.below * (s.horizon - k.line), k.line + back * 0.55 + (k.lift[0] + k.lift[1]) * 0.5);
    float shadow = s.at.y < k.middle.y ? smoothstep(-0.003 - back * 0.05, 0.005 + back * 0.10, nearest(to_uv(q, f), w.outline).x) : 1;
    shadow = mix(1.0, shadow, k.there);
    float powder = 0.74 + 0.52 * w.noise.sample(smooth_repeat, s.at * 3.7, level(0)).a / (1 + s.grain.y * 260);
    float3 c = ground * powder * (sun * lit * mix(0.07, 1.0, shadow) * 2.0 + f.colours[1].rgb * 0.05);
    c += ground * powder * (tone(h, length(s.at - k.middle) * 0.7 + 0.45) * a.lamp * (0.26 + 0.39 * lit) + a.lights * (0.10 + 0.9 * lit) * mix(0.25, 1.0, shadow));
    c = c * a.touch + ground * o.light * 0.55;
    c += a.glint.x * mix(f.colours[4].rgb, tone(h, a.glint.y), 0.6) * (0.10 + 1.3 * lit * shadow + 1.2 * a.lamp + 1.1 * o.ember);
    c += prints;
    return float4(c, 1);
}

// MARK: - Grid

/// A line of light in every cell that stays even all the way to the horizon.
inline float line(float x, float grain, float half_width) {
    float d = abs(fract(x - 0.5) - 0.5), w = max(half_width, grain * 0.75);
    return mix((1 - smoothstep(w - grain * 0.75, w + grain * 0.75, d)) * half_width / w, 2 * half_width, saturate(grain * 2.4 - 0.7));
}

inline float4 grid(Spot s, Feet k, Stir o, Skin skin, Paint a, Hues h, constant Frame &f) {
    const float cell = 0.13; float2 q = (s.at - float2(0, LENS)) / cell + 0.5, fine = s.grain / cell;
    float3 c = f.colours[0].rgb * 0.010 + (a.up * (1 - a.who.a) * 0.75 + a.who.rgb * 1.5) * skin.mirror + a.lights * 0.16 * (1 - 0.9 * a.who.a);
    // Steps press the net down, so its lines bend as a ring runs through.
    q += o.slope * 0.13;
    float2 to = s.at - k.middle; float near = 1 / (1 + dot(to, to) * 2.2);
    float2 l = float2(line(q.x, fine.x, 0.0065), line(q.y, fine.y, 0.0065)), d = abs(fract(q - 0.5) - 0.5), haze = mix(exp(-d * 15), float2(0.13), saturate(fine * 2 - 0.3));
    // Sparks run along the lines, away from the dancer, one to a line and never two in step.
    float2 id = floor(q + 0.5), own = float2(hash11(id.x + 40), hash11(id.y + 90)), run = fract(own * 7 + f.beat.y * 0.25 - abs(to.yx) * 0.42);
    float2 spark = pow(run, 26.0) * (0.25 + 0.75 * f.mood.x) * (1 - f.mood.w);
    float lines = max(l.x, l.y), cross = exp(-dot(d, d) * 900) * saturate(1 - fine.y * 3);
    float far = length(to); float3 colour = mix(tone(h, 0.5 + far * 0.42), f.colours[4].rgb, saturate(lines * 0.25 + dot(l, spark)));   // the hue changes with the distance
    c += colour * (lines * 1.6 * (0.30 + 0.70 * near + 0.45 * f.sound.x * near) + (haze.x + haze.y) * 0.035 * near + dot(l, spark) * 5 + dot(haze, spark) * 0.12 + cross * 0.9 * near);
    // Tiles light up as a ring goes over them.
    c += o.light * (0.45 + lines * 6) + tone(h, hash21(floor(q)) * 0.6 + far * 0.4) * o.ember * o.ember * (0.02 + 0.20 * pow(hash21(floor(q) + 9), 4.0)) * saturate(1 - fine.y * 1.5);
    return float4(c * a.touch, 0.93);
}

// MARK: - The wall of light at the drop

/// It stands on the ring and runs outwards with it: behind the dancer first, then past the lens.
inline float3 wall(float2 p, float horizon, float4 boom, Hues h, constant Frame &f, World w) {
    float age = boom.z, size = boom.w, r = 1.7 * size * (1 - exp(-age * 1.7)), tall = 0.30 * size * smoothstep(0.0, 0.10, age) * exp(-age * 1.9);
    if (tall < 0.002) return 0;
    if (p.y > horizon + max(0.0, tall * 1.9 - TALL) * 4.5) return 0;
    float own = TALL / max(0.02, f.veil.z - f.veil.w), v = f.eye.x * 0.8;
    float a = (p.x - v) / LENS, b = v * own - boom.x, A = 1 + a * a, B = a * b - boom.y, C = b * b + boom.y * boom.y - r * r, D = B * B - A * C;
    if (D <= 0) return 0;
    float3 sum = 0; D = sqrt(D);
    for (int i = 0; i < 2; i++) {
        float z = (-B + (i == 0 ? D : -D)) / A;
        if (z < 0.12) continue;
        float s = z / LENS, high = (p.y - horizon) * s + TALL;
        // It's mirrored in the floor too, except in dust.
        float here = high < 0 ? (f.eye.w > 2.5 && f.eye.w < 3.5 ? 0.0 : 0.30) * exp(high * 14) : 1; high = abs(high);
        if (here == 0 || high > tall * 1.9) continue;
        float x = a * z + b, angle = atan2(x, z - boom.y) / (2 * M_PI_F) + 0.5, m;
        float up = high / tall, light;
        if (f.eye.w > 3.5) {          // grid: bars, like an equaliser
            float n = 72, c = floor(angle * n), u = fract(angle * n); m = 0.25 + 0.75 * hash11(c + 3) * (0.7 + 0.3 * sin(age * 14 + c * 2.1));
            float row = fract(high / 0.010), cap = tall * m * 1.5, tip = exp(-abs(high - cap) / 0.010);
            light = smoothstep(0.0, 0.10, u) * smoothstep(0.80, 0.70, u) * (step(high, cap) * (0.16 + 0.34 * exp(-up * 2)) + step(high, cap + 0.007) * tip * 0.8) * smoothstep(0.0, 0.14, row) * smoothstep(0.78, 0.64, row);
        } else if (f.eye.w > 2.5) {   // dust: it billows
            float n = cloud(float2(angle * 5, high * 2.2 - age * 0.25), w.noise, 2); light = sq(saturate(n * 1.5 - up * 0.42)) * 0.55 * smoothstep(1.9, 1.3, up);
        } else if (f.eye.w > 1.5) {   // water: a crown with a bright lip
            // Fingers of water, no two alike, that sink back into one soft wave long before it reaches the horizon.
            float n = w.noise.sample(smooth_repeat, float2(angle * 2, 0.1 + age * 0.05 + f.time.w), level(0)).r, swell = w.noise.sample(smooth_repeat, float2(angle, 0.63 + f.time.w), level(0)).r;
            float turns = angle * 17 + 2.6 * n + 1.9 * sin(angle * 4 * M_PI_F + f.time.w * 40), u = fract(turns) - 0.5, own = hash11(fmod(floor(turns) + 34, 17.0) + 7 + floor(f.time.w * 331)), jets = exp(-age * 4.2);
            float jet = own < 0.30 ? 0 : exp(-sq(sq(u * (2.4 + 2.2 * fract(own * 17))))) * own * own * (1 - 4 * u * u), top = tall * ((0.18 + 0.55 * swell) * (1 - 0.35 * jets) + jets * (0.25 * n + 1.05 * jet)), e = top - high, about = 2 * M_PI_F * r / 17;
            float2 bead = float2((u + 0.2 * (own - 0.6)) * about, high - tall * (0.55 + 0.9 * own + age * 0.5)) / (0.0025 + 0.0050 * fract(own * 7)); float drop = own < 0.45 ? 0 : exp(-sq(dot(bead, bead))) * smoothstep(0.02, 0.10, age);
            light = smoothstep(-0.0015 * s, 0.0015 * s, e) * (0.06 + (0.16 + 0.55 * jets) * exp(-max(0.0, e) / 0.006) + 0.25 * jets * jet) + drop * (0.35 + 0.9 * saturate(bead.y * 0.6 + 0.4));
        } else {                      // glass: a curtain of fine rays
            float n = w.noise.sample(smooth_repeat, float2(angle * 7, 0.2), level(0)).r * w.noise.sample(smooth_repeat, float2(angle * 2, 0.7 + age * 0.05), level(0)).r; light = smoothstep(1.9, 1.2, up) * exp(-up * (2.2 - 1.4 * n)) * smoothstep(0.12, 0.75, n) * 0.8;
        }
        light *= smoothstep(0.0, 0.45, D / r) * smoothstep(0.20, 0.75, z) * (i == 0 ? 1 : 0.7) * here * smoothstep(0.0, 0.004, high) * smoothstep(0.0, 0.22, f.mood.z + (size < 0.9 ? 1 : 0));
        sum += mix(tone(h, angle + up * 0.32 + age * 0.30), f.colours[4].rgb, exp(-up * 6) * 0.7) * light * exp(-age * 0.5);
    }
    return sum;
}

template <typename Steps> inline float4 draw(Quad in, constant Frame &f, World w, Steps steps) {
    if (f.eye.w < 0.5) return 0;
    Spot s; s.p = in.p; s.horizon = horizon_at(in.p.x, f); s.below = s.horizon - in.p.y;
    // Juju's body hides the floor behind it.
    if (w.live && f.juju.w > 0) { float2 q = (in.p - f.juju.xy) / f.juju.w; if (max(abs(q.x), abs(q.y)) < 0.4 && w.juju.sample(edge, float2(q.x + 0.5, 0.5 - q.y), level(0)).a > 0.985) return 0; }
    float4 boom = 0; float3 light = 0; Hues h = hues(f);
    if (f.mood.z > 0) for (int i = 0; i < steps.count(); i++) { float4 step = steps.at(i, f); if (step.w > 1.4) boom = float4(project(step.xy, f), step.z, 1); }
    if (boom.w > 0) light = wall(in.p, s.horizon, boom, h, f, w);
    if (s.below < 0.0005) return float4(light, 0);
    s.at = project(in.p, f);
    float px = 2 * f.view.y; s.grain = float2(TALL / s.below * px * sqrt(1 + s.p.x * s.p.x / (s.below * s.below)), s.at.y / s.below * px);
    float down = s.below / sqrt(s.below * s.below + LENS * LENS + s.p.x * s.p.x);
    s.fresnel = sq(sq(1 - down)) * (1 - down);
    float grain = dither(in.position.xy);
    float mask = island(s);
    if (mask < 0.004) return float4(light, 0);
    Feet k = stand(f, w, s.horizon);
    if (f.juju.w > 0) { float2 to = (s.p - float2(f.juju.x, f.juju.y - 0.3 * f.juju.w)) / (f.juju.w * float2(0.33, 0.075)); float d = dot(to, to); k.small = 1 / (1 + d * d); }
    Stir o = stir(s, steps, h, f);
    // Every floor says how it lies there, the mirror is the same for all of them, and then each one paints.
    bool isGlass = f.eye.w < 1.5, isWater = !isGlass && f.eye.w < 2.5, isDust = !isGlass && !isWater && f.eye.w < 3.5;
    Paint a = { 0, 0, pool(s, k), contact(s, k), 0, 0 }; Skin skin = { o.slope * 0.012, 0.005, 0.04, mix(0.05, 0.85, s.fresnel), 0 };
    if (isGlass) skin = glass(s, o, boom, f, w); else if (isWater) skin = water(s, o, f, w);
    if (!isDust) {
        a.up = sky(s, skin.slope, skin.rough, f, w, grain); a.who = mirrored(s, k, skin.slope, skin.blur, f, w, grain);
        float4 pal = little(s, skin.slope, skin.blur, f, w, grain); a.who = a.who * (1 - pal.a) + pal;
    }
    a.lights = drawn_out(s, skin.slope, w, f);
    if (isDust || (isWater && o.ember > 0.01 && f.view.w > 0.6)) a.glint = glitter(s, f, 0.52);
    float4 c = isGlass ? glass(s, k, o, skin, a, h, boom, f, w) : isWater ? water(s, o, skin, a, h, f, w) : isDust ? dust(s, k, o, a, h, steps, f, w) : grid(s, k, o, skin, a, h, f);
    c.rgb += embers(s, o.ember, h, f) * a.touch;
    // While the song holds its breath, the light draws in around the feet.
    c.rgb *= 1 - 0.6 * f.mood.w * smoothstep(0.15, 0.9, length((s.at - k.middle) * float2(1, 0.7)));
    return c * mask + float4(light, 0);
}

}

/// As agreed in APP.md. Without a memory of steps the rings run from the feet on every beat.
fragment float4 ground(Quad in [[stage_in]], constant Frame &f [[buffer(0)]], texture2d<float> noise [[texture(0)]], texture2d<float> camera [[texture(1)]],
                       texture2d<float> matte [[texture(2)]], texture2d<float> back [[texture(3)]], texture2d<float> outline [[texture(4)]]) {
    return underfoot::draw(in, f, { noise, camera, matte, back, outline, outline, outline, outline, false }, underfoot::Guessed());
}

/// The same with real steps, xy where, z seconds since, w how hard (negative left, 2 at the drop), the real aura, Juju,
/// and the stage's soft picture of all lights (`wide`), one picture old.
fragment float4 ground_live(Quad in [[stage_in]], constant Frame &f [[buffer(0)]], constant float4 *steps [[buffer(1)]], texture2d<float> noise [[texture(0)]], texture2d<float> camera [[texture(1)]],
                            texture2d<float> matte [[texture(2)]], texture2d<float> back [[texture(3)]], texture2d<float> outline [[texture(4)]], texture2d<float> aura [[texture(5)]], texture2d<float> juju [[texture(6)]], texture2d<float> lights [[texture(7)]]) {
    return underfoot::draw(in, f, { noise, camera, matte, back, outline, aura, juju, lights, true }, underfoot::Remembered { steps });
}

}
