// What the app needs besides the kit: the camera's picture comes in, and space goes out as layers of their own.
#include "Shaders/Space.h"

namespace space { namespace engine {

constexpr sampler edge(coord::normalized, address::clamp_to_edge, filter::linear);

inline float2 in_room(float2 uv, float view, float room) {
    float2 q = uv - 0.5;
    if (room > view) q.x *= view / room; else q.y *= room / view;
    return q + 0.5;
}
inline float2 mirrored(float2 uv) { return float2(1 - uv.x, uv.y); }

// MARK: - The noise every world samples

inline float chance(int x, int y, uint s) {
    uint v = uint(x) * 374761393u + uint(y) * 668265263u + s * 2246822519u;
    v = (v ^ (v >> 13)) * 1274126177u;
    return float((v ^ (v >> 16)) & 0xffffu) / 65535;
}
inline float value(float2 p, int period, uint s) {
    int2 i = int2(floor(p));
    float2 f = p - float2(i);
    f = f * f * f * (f * (f * 6 - 15) + 10);
    auto at = [&](int2 o) { int2 q = (((i + o) % period) + period) % period; return chance(q.x, q.y, s); };
    return mix(mix(at(int2(0, 0)), at(int2(1, 0)), f.x), mix(at(int2(0, 1)), at(int2(1, 1)), f.x), f.y);
}
/// Four noises that tile: r soft clouds, g ridges, b cells, a fine grain. The same ones the bench makes.
kernel void grain(texture2d<float, access::write> out [[texture(0)]], uint2 id [[thread_position_in_grid]]) {
    float2 uv = float2(id) / float(out.get_width());
    float soft = 0, ridge = 0, a = 0.5;
    int period = 6;
    for (uint o = 0; o < 5; o++) {
        soft += a * value(uv * period, period, o);
        ridge += a * (1 - abs(value(uv * period, period, o + 20) * 2 - 1));
        a *= 0.5;
        period *= 2;
    }
    float cell = 9;
    float2 c = uv * 16;
    int2 ci = int2(c);
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
        int2 q = ((ci + int2(x, y)) % 16 + 16) % 16;
        float2 d = float2(ci + int2(x, y)) + float2(chance(q.x, q.y, 40), chance(q.x, q.y, 41)) - c;
        cell = min(cell, dot(d, d));
    }
    out.write(saturate(float4((soft / 0.97 - 0.18) / 0.64, ridge / 0.97, sqrt(cell), chance(id.x, id.y, 77))), id);
}

// MARK: - From the camera

/// how: x 1 for a picture in two planes, y 1 for BT.601, z 1 for full range.
fragment float4 feed(Quad in [[stage_in]], constant float4 &how [[buffer(1)]], texture2d<float> picture [[texture(0)]], texture2d<float> tint [[texture(1)]]) {
    float2 at = mirrored(in.uv);
    if (how.x == 0) return float4(picture.sample(edge, at).rgb, 1);
    float y = picture.sample(edge, at).r;
    float2 c = tint.sample(edge, at).rg - 128.0 / 255;
    if (how.z == 0) { y = (y - 16.0 / 255) * 255 / 219; c *= 255.0 / 224; }
    float3 rgb = how.y > 0 ? float3(y + 1.402 * c.y, y - 0.344136 * c.x - 0.714136 * c.y, y + 1.772 * c.x)
                           : float3(y + 1.5748 * c.y, y - 0.187324 * c.x - 0.468124 * c.y, y + 1.8556 * c.x);
    return float4(saturate(rgb), 1);
}
fragment float4 feed_matte(Quad in [[stage_in]], texture2d<float> matte [[texture(0)]]) { return matte.sample(edge, mirrored(in.uv)).r; }

struct Limb { float4 ends; float4 size; };  // heights of the camera's picture, x radius
/// Where people are, from nothing but their joints: 1 on them, 0 a good way off.
fragment float4 rough(Quad in [[stage_in]], constant float4 &how [[buffer(1)]], constant Limb *limbs [[buffer(2)]]) {
    float2 p = float2(in.uv.x * how.y, 1 - in.uv.y);
    float sum = 0;
    for (int i = 0; i < int(how.x); i++) {
        float2 a = limbs[i].ends.xy, way = limbs[i].ends.zw - a;
        float d = length(p - a - way * saturate(dot(p - a, way) / max(1e-6, dot(way, way)))) - limbs[i].size.x;
        sum += exp(-d * 18);
    }
    return saturate(1 + log(max(sum, 1e-9)) / (18 * 0.17));
}

// MARK: - To the screen

/// The camera's own picture, untouched.
fragment float4 plain(Quad in [[stage_in]], constant Frame &f [[buffer(0)]], constant float4 &how [[buffer(1)]], texture2d<float> room [[texture(0)]]) {
    return float4(room.sample(edge, in_room(in.uv, f.view.x, how.x)).rgb, 1);
}

inline float3 to_linear(float3 c) { return select(c / 12.92, pow((c + 0.055) / 1.055, 2.4), c > 0.04045); }
inline float3 to_srgb(float3 c) { return select(c * 12.92, 1.055 * pow(max(c, 0.0), 1 / 2.4) - 0.055, c > 0.0031308); }

/// Without a cut-out: a pool of light around everybody, in a room that opens into the world above and beside them. how.x is the camera's aspect.
fragment float4 spot(Quad in [[stage_in]], constant Frame &f [[buffer(0)]], constant float4 &how [[buffer(1)]], texture2d<float> room [[texture(0)]], texture2d<float> near [[texture(1)]],
                     texture2d<float> back [[texture(2)]], texture2d<float> bloom [[texture(3)]], texture2d<float> noise [[texture(4)]]) {
    float2 at = in_room(in.uv, f.view.x, how.x);
    float3 camera = to_linear(room.sample(edge, at).rgb), light = f.colours[1].rgb * 0.5 + f.colours[2].rgb * 0.5;
    float veil = saturate(f.veil.x / 0.66), pool = near.sample(edge, at).r, far = 1 - pool;
    light /= max(0.05, max(light.r, max(light.g, light.b)));
    float grey = dot(camera, float3(0.2126, 0.7152, 0.0722));
    // The further from a person, the less is left of the room.
    float3 wall = mix(camera, mix(float3(grey), camera, 0.4) * (0.05 + 0.20 * light), veil * smoothstep(0.0, 0.85, far));
    wall *= mix(1.0, mix(0.92, 0.80 + 0.25 * light.g, 0.5), veil);
    float leaves = smoothstep(0.0, 0.42, veil * 1.75 - 0.42 - (0.5 - in.p.y) * 0.95 + (cloud(in.p * 1.3 + f.time.w * 7, noise, 3) - 0.5) * 0.7) * smoothstep(0.35, 1.0, far);
    float3 c = mix(wall, back.sample(edge, in.uv).rgb, leaves) + bloom.sample(edge, in.uv).rgb * 0.2 * leaves;
    float peak = max(c.r, max(c.g, c.b));
    c = mix(c, c * (0.76 + 0.24 * (1 - exp(-(peak - 0.76) / 0.24))) / max(peak, 1e-4), step(0.76, peak));
    return float4(saturate(to_srgb(c) + (dither(in.position.xy) - 0.5) / 255), 1);
}

/// What flies past everybody, as a layer of its own above Juju. how.x is how far space has opened.
fragment float4 lens(Quad in [[stage_in]], constant Frame &f [[buffer(0)]], constant float4 &how [[buffer(1)]], texture2d<float> front [[texture(0)]]) {
    float4 near = front.sample(edge, in.uv);
    // Never over a face, whoever it belongs to.
    float face = mix(1.0, smoothstep(1.0, 1.7, length((in.p - f.head.xy) / max(0.01, f.head.z * float2(0.85, 1.1)))), f.dancer.w);
    for (int i = 0; i < 4; i++) if (f.heads[i].w > 0) face *= mix(1.0, smoothstep(1.0, 1.7, length((in.p - f.heads[i].xy) / max(0.01, f.heads[i].z * float2(0.85, 1.1)))), f.heads[i].w);
    near = max(near, 0.0) * how.x * face;
    // Light adds up differently on a screen than in space. A bit of cover keeps it from glaring on something bright.
    float peak = max(near.r, max(near.g, near.b));
    float3 c = near.rgb / (1 + max(0.0, peak - 0.8));
    c = saturate(to_srgb(c) + (dither(in.position.xy) - 0.5) / 255 * step(1e-4, peak));
    return float4(c, saturate(max(near.a, 0.7 * max(c.r, max(c.g, c.b)))));
}

/// A layer that was drawn into the corner of its texture, at its full size. how.xy is how much of the texture it filled, how.zw one pixel.
fragment float4 stretch(Quad in [[stage_in]], constant float4 &how [[buffer(1)]], texture2d<float> layer [[texture(0)]]) {
    return layer.sample(edge, min(in.uv * how.xy, how.xy - how.zw));
}

struct Stamp { float4 position [[position]]; float2 uv; };
/// A finished picture, such as Juju, somewhere on a page. place: left, bottom, right, top in -1…1.
vertex Stamp stamp_place(uint id [[vertex_id]], constant float4 &place [[buffer(0)]]) {
    float2 uv = float2(id & 1, id >> 1);
    return { float4(mix(place.xy, place.zw, uv), 0, 1), float2(uv.x, 1 - uv.y) };
}
fragment float4 stamp(Stamp in [[stage_in]], texture2d<float> picture [[texture(0)]]) { return picture.sample(edge, in.uv); }

} }
