#include <metal_stdlib>
using namespace metal;

// A lit sphere under a set of fine moving contours. Work in radii so that
// the edge and the filaments stay antialiased as the device folds.
[[ stitchable ]] half4 maiOrb(float2 position, half4 source, float side, float phase,
                             float response, half4 accent, float dark) {
    float2 p = (position / side - 0.5) * 3.32;
    float r = length(p);
    float2 d = p / max(r, 0.001);
    float pixel = max(fwidth(r), 0.001);
    float2 wind = float2(cos(phase), sin(phase));
    float sweep = dot(d, wind);
    float roll = dot(d, float2(-wind.y, wind.x));
    float wave = sin(4.0 * sweep + phase) * cos(3.0 * roll - phase);
    float swell = 0.018 * sin(phase * 2.0) + (0.025 + response * 0.055) * wave;
    float radius = r - swell;
    float z = sqrt(saturate(1.0 - radius * radius));
    float3 normal = float3(d * radius, z);
    float3 tint = float3(accent.rgb);
    float3 pearl = mix(tint, float3(1), 0.68);
    float3 indigo = float3(0.44, 0.45, 0.98);
    float3 spectrum = mix(indigo, tint, smoothstep(-0.9, 0.55, d.y - d.x));

    // The softbox and rim light wrap around the glass. Leave the centre
    // dark enough for the eyes, independent of the current album colour.
    float softbox = saturate(dot(normal, float3(-0.46, -0.75, 0.47)));
    float rim = pow(1.0 - z, 2.3);
    float3 core = float3(0.013, 0.021, 0.046);
    core += float3(0.19, 0.22, 0.28) * pow(softbox, 5.0);
    core += pearl * 0.32 * pow(softbox, 28.0);
    core += spectrum * (0.6 + 0.35 * d.y) * rim;
    core += tint * pow(saturate(dot(normal, float3(0.29, 0.89, 0.35))), 12.0) * 0.38;

    // A ribbon of closely spaced strands curls around the circumference.
    // Fade their contrast once they become finer than a display pixel.
    float bend = sin(3.0 * d.x + 2.0 * d.y - phase * 2.0);
    float band = r - 0.93 - 0.12 * bend - 0.085 * wave - 0.065 * roll;
    float width = 0.17 + 0.07 * sweep + 0.06 * response;
    float u = band / width;
    float strands = u * 7.5;
    float contrast = 1.0 - smoothstep(0.22, 0.58, fwidth(strands));
    float threads = mix(0.19, pow(0.5 + 0.5 * cos(6.2831853 * strands), 4.0), contrast);
    if (r > 1.6) return half4(0);
    float falloff = exp(-1.5 * u * u) * smoothstep(0.44, 0.77, r) * (1.0 - smoothstep(1.39, 1.6, r));
    float sheen = pow(abs(d.x * 0.81 - d.y * 0.58), 5.0);
    float3 silk = mix(spectrum, pearl, 0.22 + 0.72 * sheen);
    core += silk * falloff * (0.20 + 0.68 * threads);
    core += pearl * 0.72 * exp(-abs(radius - 0.97) * 72.0) * (0.4 + sheen);
    float solid = 1.0 - smoothstep(1.0 - pixel, 1.0 + pixel, radius);
    float halo = falloff * (0.16 + 0.72 * threads);
    float3 outer = mix(spectrum * 0.65, silk, dark);
    float alpha = solid + (1.0 - solid) * halo;
    return half4(half3(core * solid + outer * (1.0 - solid) * halo), half(alpha)) * source.a;
}
