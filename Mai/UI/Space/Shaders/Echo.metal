// The dancer leaves copies of themselves behind, made of light, on the beat.
//
// Three ways of moving that blend into each other:
//   fan     one copy a beat. They step outwards and away from us on every beat, left and right in turn, like the feathers of a peacock
//   trail   copies from between the beats, close behind a fast arm
//   steps   the faster the move, the longer its copy stays where it was, until it turns to dust
//
// Light that has gone through a prism: the youngest copy is almost white, each older one takes the next hue of the world.
// No line anywhere. The light is dense where a copy is heading and torn into streaks behind it, and it never makes the world darker.
#include "Space.h"

namespace space {

constexpr sampler echo_edge(coord::normalized, address::clamp_to_edge, filter::linear);

// MARK: - Taking a copy

/// One slice of `past`. Same arguments as `cutout` in Stage.metal, but alpha rises softly across the outline (0.5 is the outline itself),
/// so one look later gives a line of light, its glow and what's inside.
fragment float4 echo_cutout(Quad in [[stage_in]], constant Frame &f [[buffer(0)]], constant float4 &how [[buffer(1)]], texture2d<float> room [[texture(0)]], texture2d<float> matte [[texture(1)]]) {
    float2 at = in.uv - 0.5;
    if (how.z > f.view.x) at.x *= f.view.x / how.z; else at.y *= how.z / f.view.x;
    at += 0.5;
    float who = smoothstep(0.30, 0.78, matte.sample(echo_edge, at).r), near = who, wide = 0;
    float2 height = float2(1 / how.z, 1) * (how.z > f.view.x ? 1.0 : how.z / f.view.x);
    for (int i = 0; i < 8; i++) { float a = i * 0.7854; near += smoothstep(0.30, 0.78, matte.sample(echo_edge, at + float2(cos(a), sin(a)) * 0.009 * height).r); }
    float all = 0, spin = dither(in.position.xy) * 6.2832;  // every pixel turns the pattern, so its steps never line up into rings
    for (int i = 0; i < 64; i++) {
        float a = i * 2.39996 + spin, k = (i + 0.5) / 64, weight = 1 - k * k;
        wide += weight * smoothstep(0.30, 0.78, matte.sample(echo_edge, at + float2(cos(a), sin(a)) * 0.032 * sqrt(k) * height).r); all += weight;
    }
    float3 c = room.sample(echo_edge, at).rgb;
    c = mix(c / 12.92, pow((c + 0.055) / 1.055, 2.4), step(0.04045, c));
    return float4(c * who, 0.25 * near / 9 + 0.75 * wide / all);
}

// MARK: - One copy

struct Copy {
    int slice;
    float2 foot;    // where its feet stand in the view
    float2 lean;    // sine and cosine of how far it leans around its feet
    float2 heads;   // the way it's heading, length 1
    float depth;    // 1 where the dancer is, more is further away and smaller
    float light;    // how bright
    float picture;  // 1 the dancer's own picture, in the light of the world … 0 only light
    float age;      // 0 almost white, then a hue for every step
    float dust;     // 0 whole … 1 gone
};

/// Whose copies are seen here. In a group everybody has their own strip of the picture, and copies only move outwards, so nobody's copy gets near anybody else.
struct Owner {
    float x;        // where they stand
    float2 strip;   // from where to where the picture is theirs
    float side;     // which way their copies go, -1 left … 1 right. 0 is alone: left and right in turn
    float middle;   // of the group
    float hue;      // everybody has hues of their own
};
inline Owner owner(float x, constant Frame &f) {
    int many = min(4, int(f.people.x + 0.5));
    Owner o = {f.dancer.x, float2(-9, 9), 0, f.dancer.x, 0};
    if (many < 2) return o;
    float least = 9, low = 9, high = -9;
    for (int i = 0; i < many; i++) { float at = f.heads[i].x, d = abs(at - x); low = min(low, at); high = max(high, at); if (d < least) { least = d; o.x = at; o.hue = 0.6 + 1.3 * (i & 1) + 0.6 * (i >> 1); } }
    for (int i = 0; i < many; i++) {
        float at = f.heads[i].x;
        if (at < o.x - 0.001) o.strip.x = max(o.strip.x, (at + o.x) / 2); else if (at > o.x + 0.001) o.strip.y = min(o.strip.y, (at + o.x) / 2);
    }
    o.middle = (low + high) / 2;
    o.side = clamp((o.x - o.middle) / max(0.02, (high - low) / 2), -1.0, 1.0);
    if (abs(o.side) < 0.05) o.side = 0.05;
    return o;
}
/// 1 inside a strip, 0 from its border on.
inline float within(float2 strip, float x) { return smoothstep(0.0, 0.035, x - strip.x) * smoothstep(0.0, 0.035, strip.y - x); }

struct Pile { float3 light; float clear; };  // clear: how much of the copies behind still shows

/// Six hues of the world, from almost white through its glow and accent to its depth.
struct Hues { float3 at[6]; };
inline Hues hues_of(constant Frame &f) {
    return {{mix(shades(f, 0.80), float3(1), 0.40), shades(f, 0.60), shades(f, 0.49), shades(f, 0.40), shades(f, 0.29), shades(f, 0.20)}};
}
inline float3 hue_at(thread const Hues &hues, float age) { age = clamp(age, 0.0, 4.999); int i = int(age); return mix(hues.at[i], hues.at[i + 1], age - i); }

inline void add(thread Pile &pile, Copy c, float2 p, thread const Owner &whose, thread const Hues &hues, constant Frame &f, texture2d<float> noise, texture2d_array<float> past) {
    // Back from the screen to the moment it was taken.
    float2 feet = float2(whose.x, f.veil.w), w = (p + f.eye.xy / c.depth * saturate(c.depth * 4 - 4) - c.foot) * c.depth;
    float2 q = feet + float2(c.lean.y * w.x - c.lean.x * w.y, c.lean.x * w.x + c.lean.y * w.y);
    float2 uv = float2(q.x / f.view.x + 0.5, 0.5 - q.y), rim = min(uv, 1 - uv), ahead = float2(c.heads.x / f.view.x, -c.heads.y);
    float inside = smoothstep(0.0, 0.05, min(rim.x, rim.y)) * within(whose.strip, q.x);
    if (inside <= 0) return;
    // What's here, and what's ahead of here.
    auto look = [&](float far) { return past.sample(echo_edge, uv + ahead * far, c.slice, level(0)).a; };
    float at = look(0), soon = look(0.020), then = look(0.045), last = look(0.085), here = smoothstep(0.16, 0.66, at), most = max(max(here, soon), max(then, last));
    if (most < 0.02) return;

    // Fine threads that run along its way, like silk in front of a lamp.
    float2 along = float2(dot(q, c.heads), dot(q, float2(-c.heads.y, c.heads.x)));
    float4 n = noise.sample(smooth_repeat, float2(along.x * 0.6 - f.time.x * 0.03, along.y * 2.3) + c.slice * 0.37, level(0));
    float thread_ = smoothstep(0.45, 0.95, n.g), torn = smoothstep(0.25, 0.80, n.r);
    // Like a long exposure: the light is dense where the body is heading, thins out through the body and runs on behind it in shreds.
    float dense = here * (0.40 * (1 - soon) + 0.34 * (1 - then) + 0.26 * (1 - last)), behind = (1 - here) * (0.40 * soon + 0.34 * then + 0.26 * last) * torn;
    float body = dense * dense * dense * dense * 1.15 + 0.20 * dense * (0.6 + 0.8 * thread_) + 0.60 * behind * (0.25 + 1.2 * thread_);
    // Legs are quiet, arms and head carry the pose.
    float high = mix(0.12, 1.0, smoothstep(f.veil.w, f.dancer.y + 0.04, q.y));
    float stays = smoothstep(c.dust * 1.3 - 0.4, c.dust * 1.3, n.r);
    // The hue runs on from the front to the shreds behind.
    float3 light = hue_at(hues, c.age * 1.35 + 2.8 * (1 - saturate(dense * 1.25)) + 0.3 * n.r - 0.1) * body * stays;
    if (c.picture > 0.01) light += c.picture * here * hue_at(hues, c.age * 1.2 + 0.8) * past.sample(echo_edge, uv, c.slice, level(0)).g * 0.22;
    if (c.dust > 0.02) {
        // Sparks come loose and rise.
        float4 grain = noise.sample(smooth_repeat, p * 0.85 + float2(c.slice * 0.29, -f.time.x * 0.022), level(0));
        light += hue_at(hues, c.age * 0.6 + 0.5) * smoothstep(0.90, 0.985, grain.a) * most * smoothstep(0.0, 0.3, c.dust) * (1.1 - c.dust) * (0.5 + 0.5 * sin(f.time.x * 7 + grain.g * 50)) * 6;
    }
    pile.light += light * c.light * high * inside * pile.clear;
    pile.clear *= 1 - 0.6 * here * stays * inside * saturate(c.light * 1.6);
}

// MARK: - All of them

fragment float4 echo(Quad in [[stage_in]], constant Frame &f [[buffer(0)]], constant float4 *ages [[buffer(1)]], texture2d<float> noise [[texture(0)]], texture2d<float> outline [[texture(1)]], texture2d_array<float> past [[texture(2)]]) {
    // At the drop the world has its own finale right behind the dancer. Two faint copies stay close, and afterwards the fan opens wide.
    float drop = f.mood.z, finale = smoothstep(0.18, 0.34, drop), after = smoothstep(0.30, 0.16, drop) * smoothstep(0.0, 0.10, drop);
    float reach = smoothstep(0.15, 0.85, f.mood.y), far = mix(mix(0.17, 0.30, reach), 0.15, finale);
    // The dancer is in front, so nothing is drawn behind the body. No copy gets far from it or below the floor, so most of the picture is done here.
    float away = nearest(in.uv, outline).x, under = in.p.y - f.veil.w + 0.13;
    if (f.dancer.w < 0.01 || away < -0.012 || away > far || under < 0) return 0;
    int newest = 0; float least = 1e9;
    for (int i = 0; i < 12; i++) if (ages[i].w > 0 && ages[i].x < least) { least = ages[i].x; newest = i; }
    if (least > 60) return 0;

    // In a group all copies of one person go the same way, so there are fewer of them.
    Owner whose = owner(in.p.x, f);
    bool group = whose.side != 0;
    float mine = within(whose.strip, in.p.x);
    if (mine <= 0) return 0;

    bool full = f.view.w > 0.7;  // a hot phone gets fewer copies and no trails
    float energy = f.mood.x, phase = f.beat.x, tempo = max(0.5, f.beat.w), seconds = phase / tempo;
    float many = mix(mix(1.0, group ? 2.0 : full ? 4.0 : 3.0, reach), 1.0, finale);
    // On the beat they jump to their next place, in a quiet song they glide. The fan opens and closes with the bar, the held breath draws it in.
    float jump = (1 - exp(-seconds * 11)) / (1 - exp(-11 / tempo)), step_ = mix(phase, jump, smoothstep(0.2, 0.6, energy));
    float open = (1 - 0.55 * f.mood.w) * mix(0.82, 1.12, sin(f.beat.z * M_PI_F)) * mix(1 + 0.45 * after, 0.55, finale), lean = mix(0.05, 0.14, reach) * open;
    float2 feet = float2(whose.x, f.veil.w), gone = float2(mix(whose.x, whose.middle, 0.5) * (group ? 1.0 : 0.5), f.veil.z);

    Hues hues = hues_of(f);
    Pile pile = {float3(0), 1};
    for (int j = 0; j < 10; j++) {
        int i = newest - j; if (i < 0) i += 12;
        if (ages[i].w <= 0) continue;
        float taken = f.beat.y - ages[i].y, beat = floor(taken + 0.2), fast = ages[i].z;
        int before = i == 0 ? 11 : i - 1;
        Copy c; c.slice = i;
        if (taken - beat < 0.2) {
            // Fan.
            float k = floor(f.beat.y) - beat, b = k + phase, r = k + step_, u = b / 6;
            if (b >= 6 || r > many + 1) continue;
            float s = r / (0.835 + 0.165 * r), side = group ? whose.side * 1.5 : fract(beat * 0.5) > 0.25 ? 1 : -1;
            if (ages[before].w > 0) fast = max(fast, ages[before].z * 0.8);  // who hits the beat stands still on it
            c.light = smoothstep(0.08, 0.6, fast) * smoothstep(many + 1.0, many, r) * smoothstep(6.0, 5.0, b) * mix(0.45, 1.0, reach);
            float late = seconds - k * 0.045;  // a glint runs from the first to the last on every beat
            c.light *= mix(1.0, 0.6, u) * mix(1 + 0.3 * after, 0.33, finale) * (late > 0 ? 1 + 0.8 * glow(late, 0.4) * energy : 1);
            float cosine, sine = sincos(side * s * lean, cosine);
            c.lean = float2(sine, cosine);
            c.heads = normalize(float2(side * 0.94, 0.34));  // outwards and a little up
            c.depth = 1 + 0.085 * r * open;
            c.foot = gone + (feet + float2(side * 0.026 * s * open, 0) - gone) / c.depth;
            c.picture = glow(b, 1.2) * (1 - finale);
            c.age = max(0.0, r - 1) * (group ? 1.5 : 1.0) + whose.hue;
            c.dust = smoothstep(0.30, 1.05, b / (many + 1));
        } else if (full) {
            // Trail and steps. The faster the move, the longer it stays where it was.
            float stays = smoothstep(0.7, 1.5, fast) * (1 - finale), life = mix(mix(0.8, 0.5, energy) * tempo, 5.0, stays), u = ages[i].y / life;
            if (u >= 1) continue;
            c.light = smoothstep(0.3, 0.9, fast) * (1 - u) * mix(1 - u, 1.0, stays) * mix(0.5, 0.9, reach) * (1 - finale);
            c.lean = float2(0, 1);
            c.heads = float2(0, 1);  // light rises
            c.depth = 1 + 0.07 * ages[i].y;
            c.foot = gone + (feet - gone) / c.depth;
            c.picture = 0.6 * stays * glow(ages[i].y, 1.5);
            c.age = ages[i].y + whose.hue;
            c.dust = mix(0.5 * u, smoothstep(0.25, 1.0, u), stays);
        } else continue;
        c.light *= ages[i].w;  // the world says how strong they are
        if (c.light < 0.004) continue;
        add(pile, c, in.p, whose, hues, f, noise, past);
        if (pile.clear < 0.07) break;
    }
    // They fade away from the body, and there's calm air around every face.
    float near = 1 - away / far, face = length((in.p - f.head.xy) / max(0.02, f.head.z));
    for (int i = 1; i < min(4, int(f.people.x + 0.5)); i++) if (f.heads[i].w > 0) face = min(face, length((in.p - f.heads[i].xy) / max(0.02, f.heads[i].z)));
    float calm = smoothstep(0.0, 0.05, under) * mine * mix(0.3, 1.0, smoothstep(1.0, 2.4, face));
    return float4(pile.light * 1.45 * near * (0.5 + 0.5 * near) * calm * f.dancer.w, 0);
}

}
