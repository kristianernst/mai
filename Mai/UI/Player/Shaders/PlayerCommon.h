#pragma once
#include <metal_stdlib>
using namespace metal;

// The photo studio around the record player, shared by every material.
// Space is Blender's: x right, y away from the viewer, z up. One unit is the
// radius of a record and the spindle is the origin.
namespace player {

struct Light {
    float4 at;      // Centre
    float4 u, v;    // Unit axes, half extents in w
    float4 n;       // Facing the room
    float4 color;   // Radiance. w: gain over the baked level
};

struct Frame {
    float4x4 view;
    float4 eye;         // w: pixels per unit at the spindle
    Light lights[4];    // key, sheen, fill, side
    float4 sky;         // What surrounds the studio
    float4 paper;       // The lit floor, tinted by the song
    float4 pilot;       // Pilot lamp radiance. w: how far it is on
    float4 capsules[8]; // The arm, as pairs of ends with a radius
    float4 covers[3];   // Discs that can shade what is under them: centre, radius
    float4 record;      // Average colour of the disc on the platter. w: height of its top
    float4 sound;       // time, level, kick, night
    float4 needle;      // Where the stylus is. w: 1 when it touches
    float4 place;       // Player origin on the floor. w: scale
    float4 tint;        // The song's colour
};

struct Piece {
    float4x4 model;
    float4 low, span;   // Bounds the positions were packed in
    float4 uv;          // uv low, uv span
    float4 a, b, c, d;  // Meaning depends on the material
};

struct Vertex {
    ushort4 at;
    short2 normal;
    ushort2 uv;
};

struct Surface {
    float4 position [[position]];
    float3 world;
    float3 normal;
    float3 local;
    float2 uv;
    float3 light;       // Diffuse light on white
    float ao;
};

constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(8));
constexpr sampler tiled(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4));

constant float pi = 3.14159265;

inline float3 unpackNormal(short2 packed) {
    float2 e = max(float2(packed) / 32767.0, -1.0);
    float3 n = float3(e, 1.0 - abs(e.x) - abs(e.y));
    if (n.z < 0) n.xy = (1.0 - abs(n.yx)) * select(float2(-1), float2(1), n.xy >= 0);
    return normalize(n);
}

inline float square(float x) { return x * x; }
inline float hash(float n) { return fract(sin(n * 91.3458) * 47453.5453); }
inline float hash(float2 p) { return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }
inline float2 spin(float2 p, float a) { float c = cos(a), s = sin(a); return float2(c * p.x - s * p.y, s * p.x + c * p.y); }
inline float luma(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }

// ------------------------------------------------------------------ light

/// How much of a bell of width `w` centred on `x` falls within -a...a.
inline float within(float x, float a, float w) {
    return smoothstep(-1.7, 1.7, (x + a) / w) - smoothstep(-1.7, 1.7, (x - a) / w);
}

/// A softbox seen in a reflection. Follow the ray to the lamp's own plane, so
/// near surfaces see it move across them as they would in a room.
inline float softbox(constant Light &l, float3 p, float3 r, float w) {
    float facing = -dot(r, l.n.xyz);
    if (facing <= 0.02) return 0;
    float t = dot(p - l.at.xyz, l.n.xyz) / facing;
    if (t <= 0) return 0;
    float3 d = p + r * t - l.at.xyz;
    float blur = max(t * w, 0.03);
    return within(dot(d, l.u.xyz), l.u.w, blur) * within(dot(d, l.v.xyz), l.v.w, blur);
}

/// Light from a rectangle on a matte surface, as a share of its radiance.
inline float matte(constant Light &l, float3 p, float3 n) {
    float3 u = l.u.xyz * l.u.w, v = l.v.xyz * l.v.w, c = l.at.xyz - p;
    if (dot(-c, l.n.xyz) <= 0) return 0;
    float3 q0 = normalize(c - u - v), q1 = normalize(c + u - v), q2 = normalize(c + u + v), q3 = normalize(c - u + v);
    float3 f = 0;
    auto edge = [](float3 a, float3 b) {
        float x = dot(a, b), y = abs(x);
        float m = (0.8543985 + (0.4965155 + 0.0145206 * y) * y) / (3.4175940 + (4.1616724 + y) * y);
        return cross(a, b) * (x > 0 ? m : 0.5 * rsqrt(max(1 - x * x, 1e-7)) - m);
    };
    f += edge(q0, q1); f += edge(q1, q2); f += edge(q2, q3); f += edge(q3, q0);
    if (dot(f, c) < 0) f = -f;
    float size = length(f);
    return max((size * size + dot(f, n)) / (size + 1), 0.0);
}

/// The arm in front of a lamp. A thin rod never hides a big lamp completely,
/// and its shadow sharpens as it comes down to the record.
inline float armShade(constant Frame &f, float3 p, constant Light &l) {
    float3 d = l.at.xyz - p;
    float far = length(d);
    d /= far;
    float open = 1, reach = (l.u.w + l.v.w) * 0.5 / far;
    for (int i = 0; i < 4; i++) {
        float3 a = f.capsules[i * 2].xyz - p, ab = f.capsules[i * 2 + 1].xyz - f.capsules[i * 2].xyz;
        float r = f.capsules[i * 2].w;
        if (r <= 0) continue;
        float3 m = ab - d * dot(ab, d), k = a - d * dot(a, d);
        float s = saturate(-dot(k, m) / max(dot(m, m), 1e-6));
        float3 near = a + ab * s;
        float t = dot(near, d);
        if (t <= 0) continue;
        float off = length(near - d * t);
        open *= 1 - within(off, r, max(t * reach, 0.004));
    }
    return open;
}

/// Room lost to the arm right above a surface.
inline float armAmbient(constant Frame &f, float3 p) {
    float open = 1;
    for (int i = 0; i < 4; i++) {
        float3 a = f.capsules[i * 2].xyz, b = f.capsules[i * 2 + 1].xyz;
        float r = f.capsules[i * 2].w;
        if (r <= 0) continue;
        float3 ab = b - a;
        float s = saturate(dot(p - a, ab) / max(dot(ab, ab), 1e-6));
        float d2 = length_squared(p - a - ab * s);
        open *= 1 - 0.55 * r * r / (d2 + r * r * 0.4);
    }
    return open;
}

/// Shade from a disc held above. `own` is the centre of the disc being drawn, which can't shade itself.
inline float discShade(constant Frame &f, float3 p, constant Light &l, float3 own = 1e3) {
    float open = 1;
    for (int i = 0; i < 3; i++) {
        float4 c = f.covers[i];
        if (c.w <= 0 || c.z <= p.z + 0.012 || distance_squared(c.xyz, own) < 0.01) continue;
        float3 d = l.at.xyz - p;
        float t = (c.z - p.z) / max(d.z, 0.05);
        float2 q = p.xy + d.xy * t - c.xy;
        float w = max(t * (l.u.w + l.v.w) * 0.5, 0.01);
        open *= 1 - smoothstep(c.w + w, c.w - w, length(q));
    }
    return open;
}

/// The four lamps on a matte surface. The arm only stands in front of the first `arms`.
inline float3 lamplight(constant Frame &f, float3 p, float3 n, float3 own, int arms = 3) {
    float3 light = 0;
    for (int i = 0; i < 4; i++) light += f.lights[i].color.rgb * matte(f.lights[i], p, n) * (i < arms ? armShade(f, p, f.lights[i]) : 1.0) * discShade(f, p, f.lights[i], own);
    return light;
}

/// Light reaching the top of a disc, with the arm above it.
inline float3 onDisc(constant Frame &f, float3 p, float3 n, float3 own) {
    return f.sky.rgb * armAmbient(f, p) * (0.6 + 0.4 * n.z) + lamplight(f, p, n, own);
}

/// The room in a reflection: sky above, and below it whatever is really there.
/// Metal without a dark record or a bright deck under it looks like plastic.
inline float3 room(constant Frame &f, float3 p, float3 r, float w) {
    float up = smoothstep(-0.06 - w, 0.06 + w, r.z);
    float3 above = f.sky.rgb * (0.72 + 0.28 * r.z);
    if (up > 0.999) return above;
    float3 below = f.paper.rgb;
    float t = (p.z - f.record.w) / max(-r.z, 0.03);
    float3 q = p + r * max(t, 0.0);
    float2 local = (q.xy - f.place.xy) / f.place.w;
    float blur = 0.02 + w * abs(t);
    float onDeck = within(local.x - 0.31, 1.35, blur) * within(local.y, 1.026, blur);
    below = mix(below, f.paper.rgb * 0.86, onDeck);
    below = mix(below, f.record.rgb, smoothstep(1.0 + blur, 1.0 - blur, length(local)) * step(0.0, t));
    return mix(below, above, up);
}

/// Real surfaces keep a wide faint skirt around every highlight. The lamps are
/// far brighter than the room, so it shows.
inline float3 studio(constant Frame &f, float3 p, float3 r, float w, bool skirt = true) {
    float3 c = room(f, p, r, w);
    for (int i = 0; i < 4; i++) {
        float s = softbox(f.lights[i], p, r, w);
        if (skirt) s = s * 0.75 + 0.25 * softbox(f.lights[i], p, r, w * 4 + 0.03);
        c += f.lights[i].color.rgb * s;
    }
    return c;
}

/// Blur of a reflection for a roughness, as the tangent of the lobe's spread.
inline float lobe(float rough) { return 1.25 * rough * rough + 0.004; }

/// Where a curve is tighter than a pixel, its reflections average out instead of sparkling.
inline float curl(float3 n) { return min(0.9 * length(fwidth(n)), 0.7); }

inline float fresnel(float f0, float c) { return f0 + (1 - f0) * pow(saturate(1 - c), 5.0); }

/// Average reflectance of a rough surface, after Karis.
inline float2 brdf(float rough, float c) {
    float4 r = rough * float4(-1, -0.0275, -0.572, 0.022) + float4(1, 0.0425, 1.04, -0.04);
    float a = min(r.x * r.x, exp2(-9.28 * c)) * r.x + r.y;
    return float2(-1.04, 1.04) * a + r.zw;
}

/// Fine lines along `t` smear every highlight across them. This is what tells
/// the eye that a surface was turned on a lathe, or that a record has grooves.
inline float3 brushed(constant Frame &f, float3 p, float3 n, float3 t, float3 v, float spread, float along, float3 f0, int count) {
    float3 b = cross(n, t), sum = 0;
    float total = 0;
    for (int i = 0; i < count; i++) {
        float k = (float(i) + 0.5) / count * 2 - 1;
        float s = k * (0.42 + 0.58 * k * k) * spread * 2.1;
        float weight = exp(-2.2 * k * k);
        float3 m = normalize(n + b * s);
        float c = dot(m, v);
        if (c <= 0.01) continue;
        float3 r = reflect(-v, m);
        float grade = saturate(dot(r, n) * 6 + 0.3);
        sum += studio(f, p, r, along + spread * 0.55 / count, false) * (f0 + (1 - f0) * pow(1 - c, 5.0)) * weight * grade;
        total += weight;
    }
    return sum / max(total, 1e-4);
}

inline float3 shine(constant Frame &f, float3 p, float3 n, float3 v, float rough, float f0, float open) {
    float2 k = brdf(rough, saturate(dot(n, v)));
    return studio(f, p, reflect(-v, n), lobe(rough) + curl(n)) * (f0 * k.x + k.y) * open;
}

// ------------------------------------------------------------------ film

/// Rolls off what is brighter than the screen, towards white.
inline float3 shoulder(float3 c) {
    float peak = max3(c.r, c.g, c.b);
    if (peak < 0.76) return max(c, 0.0);
    float now = 1 - 0.0576 / (peak + 0.24 - 0.76);
    return mix(c * now / peak, float3(now), 1 - 1 / (0.15 * (peak - now) + 1));
}

/// Khronos PBR Neutral, the same curve the Blender stills go through.
inline float3 neutral(float3 c) {
    float x = min3(c.r, c.g, c.b);
    return shoulder(c - (x < 0.08 ? x - 6.25 * x * x : 0.04));
}

inline float3 encoded(float3 c) {
    return select(1.055 * pow(max(c, 0.0), 1 / 2.4) - 0.055, c * 12.92, c <= 0.0031308);
}

inline float3 decoded(float3 c) {
    return select(pow((max(c, 0.0) + 0.055) / 1.055, 2.4), c / 12.92, c <= 0.04045);
}

/// Half a step of noise hides banding in the dark.
inline float grain(float2 pixel) { return (fract(52.9829189 * fract(dot(pixel, float2(0.06711056, 0.00583715)))) - 0.5) / 255; }

/// Colour leaves in linear light, premultiplied. With no alpha it only adds.
/// The cap keeps the edge of a blinding highlight as smooth as any other.
inline float4 lit(float3 c, float alpha) { return float4(min(c, 3.2) * alpha, alpha); }

// ------------------------------------------------------------------ not yet yours

/// Until it is unlocked a disc is a plain cast of itself, unglazed and still.
inline float3 plaster(constant Frame &f, float3 p, float3 n, float open, float3 own) {
    float3 light = f.sky.rgb * (0.6 + 0.4 * n.z) * open;
    for (int i = 0; i < 4; i++) light += f.lights[i].color.rgb * matte(f.lights[i], p, n) * (0.4 + 0.6 * open) * discShade(f, p, f.lights[i], own);
    return float3(0.70, 0.685, 0.655) * light;
}

/// Unlocking plays the colour in along one long groove, from the rim to the
/// middle. x: how much of it is here, y: how hot the edge is.
inline float2 veil(float2 local, float reveal) {
    if (reveal >= 1) return float2(1, 0);
    if (reveal <= 0) return float2(0);
    float r = length(local), turn = fract(atan2(local.y, local.x) / (2 * pi) + reveal * 5);
    float front = 1.04 - reveal * 1.30 + 0.20 * turn;
    float hot = exp(-abs(r - front) * 60) + 0.5 * exp(-abs(r - front) * 16);
    return float2(smoothstep(front - 0.008, front + 0.008, r), hot * smoothstep(0.0, 0.03, reveal) * smoothstep(1.0, 0.94, reveal));
}

inline float3 unveil(float3 real, constant Frame &f, float3 p, float3 n, float2 local, float open, float reveal, float3 own) {
    if (reveal >= 1) return real;
    float2 v = veil(local, reveal);
    return mix(plaster(f, p, n, open, own), real, v.x) + v.y * float3(1.0, 0.36, 0.09) * 1.5;
}

} // namespace player
