// What the check measures on the GPU. Compiled together with Space.h and Stage.metal, so it sees colours exactly as the stage does.
#include "Space.h"

namespace space {

inline float noise3(float3 p) {
    float3 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f);
    float4 a = mix(float4(hash31(i), hash31(i + float3(0, 1, 0)), hash31(i + float3(0, 0, 1)), hash31(i + float3(0, 1, 1))),
                   float4(hash31(i + float3(1, 0, 0)), hash31(i + float3(1, 1, 0)), hash31(i + float3(1, 0, 1)), hash31(i + 1)), f.x);
    float2 b = mix(a.xz, a.yw, f.y);
    return mix(b.x, b.y, f.z);
}

/// The mean linear light of every cell of the finished picture.
kernel void check_page(texture2d<float> page [[texture(0)]], device half4 *cells [[buffer(0)]], constant uint4 &shape [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    float3 sum = 0;
    for (uint y = 0; y < shape.z; y++) for (uint x = 0; x < shape.z; x++) sum += to_linear(page.read(id * shape.z + uint2(x, y)).rgb);
    cells[id.y * shape.x + id.x] = half4(half3(sum / float(shape.z * shape.z)), 1);
}
/// The same for one layer before it's put together, as bright as a screen can be.
kernel void check_layer(texture2d<float> layer [[texture(0)]], device half4 *cells [[buffer(0)]], constant uint4 &shape [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    float4 sum = 0;
    for (uint y = 0; y < shape.z; y++) for (uint x = 0; x < shape.z; x++) { float4 v = layer.read(id * shape.z + uint2(x, y)); sum += float4(clamp(v.rgb, 0, 1), v.a); }
    cells[id.y * shape.x + id.x] = half4(sum / float(shape.z * shape.z));
}
/// 0 broken numbers, 1 light below zero, 2 and 3 where the first of each is.
kernel void check_bad(texture2d<float> layer [[texture(0)]], device atomic_uint *bad [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    uint4 bits = as_type<uint4>(layer.read(id)); uint place = id.y << 16 | id.x;
    if (any((bits & 0x7f800000u) == 0x7f800000u)) { atomic_fetch_add_explicit(bad, 1, memory_order_relaxed); atomic_fetch_min_explicit(bad + 2, place, memory_order_relaxed); }
    else if (any((bits.xyz >> 31) != 0 && (bits.xyz & 0x7fffffffu) > 0x3b03126fu)) { atomic_fetch_add_explicit(bad + 1, 1, memory_order_relaxed); atomic_fetch_min_explicit(bad + 3, place, memory_order_relaxed); }
}
/// How much of the front layer lies on the face, before the stage clears it: x how solid, y how bright.
kernel void check_face(texture2d<float> front [[texture(0)]], device float4 *out [[buffer(0)]], constant Frame &f [[buffer(1)]], uint id [[thread_position_in_grid]]) {
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 sum = 0; float count = 0;
    for (int y = -8; y <= 8; y++) for (int x = -8; x <= 8; x++) {
        float2 o = float2(x, y) / 8; if (dot(o, o) > 1) continue;
        float2 p = f.head.xy + o * f.head.z * float2(0.85, 1.1);
        float4 v = front.sample(s, float2(p.x / f.view.x + 0.5, 0.5 - p.y));
        sum += float2(v.a, min(1.0, dot(max(v.rgb, 0.0), float3(0.2126, 0.7152, 0.0722)))); count += 1;
    }
    out[id] = float4(sum / count, f.head.xy);
}
/// One layer as a screen would show it, 0…255 but not rounded, so that bands made by the shader itself can be seen.
kernel void check_codes(texture2d<float> layer [[texture(0)]], device float *out [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    out[id.y * layer.get_width() + id.x] = dot(to_srgb(to_screen(max(layer.read(id).rgb, 0.0))), float3(0.299, 0.587, 0.114)) * 255;
}
/// What the camera sees, with nothing done to it.
fragment float4 check_room(Quad in [[stage_in]], constant Frame &f [[buffer(0)]], texture2d<float> room [[texture(0)]]) {
    return float4(room.sample(edge, in_room(in.uv, f.view.x, 0.75)).rgb, 1);
}
/// How large a Frame is, to notice when the check's own copy is out of date.
kernel void check_size(device uint *out [[buffer(0)]], uint id [[thread_position_in_grid]]) { out[id] = sizeof(Frame); }
/// The reference picture: always the same work, whatever the moment. It does what worlds do, half arithmetic and half looks into the noise.
fragment float4 check_yard(Quad in [[stage_in]], texture2d<float> noise [[texture(0)]]) {
    float sum = 0;
    for (int i = 0; i < 14; i++) sum += noise3(float3(in.p * (4 + i), i));
    for (int i = 0; i < 5; i++) sum += cloud(in.p * (0.7 + i * 0.4) + sum * 0.01, noise, 5);
    return float4(sum / 20);
}

}
