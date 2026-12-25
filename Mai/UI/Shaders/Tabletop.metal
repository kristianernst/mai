#include <metal_stdlib>
using namespace metal;

struct StageFrame {
    float2 size;
    float horizon, time;
    packed_float3 levels;
    float hue;
    float2 tilt, shape;
};

namespace stage {
constant float tau = 6.2831853;
float hash(float n) { return fract(sin(n * 97.31f) * 43758.5453f); }
float2 turn(float2 p, float angle) {
    float c = cos(angle), s = sin(angle);
    return float2(c * p.x - s * p.y, s * p.x + c * p.y);
}

float3 tint(float hue) {
    float3 rgb = saturate(abs(fract(hue + float3(0, 0.66667, 0.33333)) * 6 - 3) - 1);
    return 0.10 + 0.90 * rgb * rgb * (3 - 2 * rgb);
}

// Album light, violet shadows and a cool alternating edge light.
float3 spectrum(float x, float hue) {
    float3 album = tint(hue);
    float3 rim = mix(float3(0.13, 0.72, 1.0), float3(1, 0.39, 0.16),
                     smoothstep(0.4, 0.85, album.b));
    float3 color = mix(rim, album, smoothstep(-0.75, 0.65, x));
    return mix(color, float3(0.49, 0.22, 1), exp(-7 * x * x) * 0.9);
}

float radius(constant StageFrame &f) {
    return 0.325 + 0.045 * f.levels.x + 0.008 * sin(f.time * 2.0);
}
float2 center(constant StageFrame &f) {
    return float2(f.tilt.x * 0.09, 0.025 * sin(f.time * 1.2) - 0.07 * f.tilt.y);
}
float aspect(constant StageFrame &f) {
    return f.size.x / f.size.y;
}
float2 project(float3 p, constant StageFrame &f) {
    return p.xy * (4.8 / (4.8 - p.z)) + center(f);
}
float4 clip(float2 p, constant StageFrame &f) {
    return float4(p.x / aspect(f), p.y - 0.10, 0, 1);
}

// Swept strands of a twisted annulus. Each curve is closed at 2π. Animate
// the cross section, then orbit the camera before projecting the geometry.
float3 strand(float a, float v, constant StageFrame &f) {
    float t = f.time;
    float band = v * 0.5 + 0.5;
    float wave = a * 3 - t * 1.3;
    float twist = a * 2 + t * 0.72;
    float flutter = sin(a * 5 + v * 2.5 + t) * (0.03 + 0.055 * f.levels.y);
    float r = 1.01 + 0.26 * v + 0.09 * cos(wave + v) + 0.07 * f.levels.x;
    float h = (0.13 + 0.10 * band) * sin(twist + v) + 0.11 * sin(wave + v * 1.7)
            + 0.09 * v * cos(twist) + flutter;
    float3 orbit = float3(r * cos(a), h, r * sin(a));
    float petals = cos(5 * a + t + 2.8 * v);
    float petalRadius = 0.64 + 0.12 * v + (0.17 + 0.06 * f.levels.x) * petals + flutter;
    float3 bloom = float3(petalRadius * cos(a) * 1.23, petalRadius * sin(a),
                          0.36 * sin(a * 5 + t + 2.8 * v) + 0.26 * v);
    float3 tide = float3(1.86 * cos(a), 0.32 * sin(4 * a + 0.87 * t + v * 1.8) + flutter
                        + 0.15 * sin(wave + v) + 0.14 * v, 0.92 * sin(a) + 0.24 * cos(twist + v));
    float3 p = orbit + (bloom - orbit) * f.shape.x + (tide - orbit) * f.shape.y;
    p.xz = turn(p.xz, f.tilt.x * 4 + 0.14 * sin(0.33 * t));
    p.yz = turn(p.yz, 0.33 + 0.08 * sin(t * 0.49) + 2.2 * f.tilt.y);
    p.xy = turn(p.xy, 0.19 * cos(0.42 * t) + 0.36 * f.tilt.x);
    return p;
}

struct Quad { float4 position [[position]]; float2 uv; };
struct Fiber { float4 position [[position]]; float3 color; float edge; };
struct Mote { float4 position [[position]]; float3 color; float diameter [[point_size]]; };
} // namespace stage

using namespace stage;

vertex Quad stageQuad(uint id [[vertex_id]]) {
    float2 uv = float2((id << 1) & 2, id & 2);
    return { float4(uv.x * 2 - 1, 1 - uv.y * 2, 0, 1), uv };
}

fragment half4 stageSky(Quad in [[stage_in]], constant StageFrame &f [[buffer(0)]]) {
    float2 p = (in.uv - float2(0.5, 0.55)) * float2(2 * aspect(f), -2) - center(f);
    float r = radius(f);
    float d = length(p);
    float3 light = spectrum(p.x + 0.54 * p.y, f.hue);
    float3 sky = float3(0.012, 0.018, 0.044);
    sky += light * (0.056 + 0.022 * f.levels.x) * exp(-2.2 * (p.x * p.x * 0.44 + p.y * p.y));
    sky += light * (0.32 * exp(-13 * abs(d - r)) + 0.09 * exp(-4 * abs(d - r)));
    float aa = 2.0 / f.size.y;
    if (d > r + aa) return half4(half3(sky), 1);

    // Glass sphere with a reflected strip of stage lights, an incandescent
    // horizon and a pair of white capsule eyes painted on the front.
    float2 xy = p / r;
    float z = sqrt(saturate(1 - dot(xy, xy)));
    float3 normal = float3(xy, z);
    float3 reflection = reflect(float3(0, 0, -1), normal);
    float fresnel = pow(1 - z, 2.2);
    float3 rim = spectrum(xy.x + 0.6 * xy.y, f.hue);
    float3 pearl = mix(rim, float3(1), 0.76);
    float3 body = float3(0.012, 0.020, 0.043) + (0.04 + 1.36 * fresnel) * rim;
    float spot = saturate(dot(normal, normalize(float3(-0.44, 0.76, 0.52))));
    body += pearl * (0.24 * pow(spot, 10.0) + 0.62 * pow(spot, 68.0));
    float arc = reflection.y - 0.22 * sin(3 * reflection.x - f.time) - 0.18 * reflection.x;
    body += rim * smoothstep(0.51, 0.99, length(xy)) *
            (0.46 * exp(-45 * abs(arc)) + 0.18 * exp(-7 * abs(arc)));
    body += rim * 0.40 * pow(saturate(dot(normal, float3(0.28, -0.91, 0.31))), 10.0);
    body += pearl * 1.2 * exp(-120 * abs(d - r));

    float2 eye = xy - float2(0.15 * f.tilt.x, 0.055 - 0.13 * f.tilt.y);
    float blink = smoothstep(0.0, 0.085, abs(fmod(f.time, 4.7) - 2.7));
    eye.x = abs(eye.x) - 0.25;
    eye.y = max(0.0, abs(eye.y) - 0.112 * blink);
    eye.y /= 0.33 + 0.67 * blink;
    float edge = length(eye) - 0.068;
    body += pearl * (0.31 * exp(-11 * abs(edge)) + 0.18 * exp(-42 * abs(edge)));
    body += 3.2 * (1 - smoothstep(-0.012, 0.012, edge));
    return half4(half3(mix(body, sky, smoothstep(r - aa, r + aa, d))), 1);
}

vertex Fiber stageThread(uint id [[vertex_id]], uint line [[instance_id]],
                         constant StageFrame &f [[buffer(0)]]) {
    float v = float(line) * (2.0 / 95) - 1;
    float a = float(id >> 1) * (tau / 384);
    float3 p = strand(a, v, f);
    float2 uv = project(p, f);
    float2 next = project(strand(a + 0.002, v, f), f);
    float2 normal = float2(next.y - uv.y, uv.x - next.x);
    normal /= max(length(normal), 1e-6);
    float side = (id & 1) ? 1 : -1;
    float glint = pow(saturate(cos(3 * a + 3 * v - 1.52 * f.time)), 14.0);
    float weight = 0.18 + 0.44 * pow(abs(v), 4.0) + 0.67 * glint;
    weight *= 0.50 + 0.50 * hash(float(line) + 12);
    float3 color = spectrum(sin(a + 0.48 * v - f.time * 0.39), f.hue);
    color = mix(color, float3(1), 0.42 * glint);
    color *= weight * (0.97 + 0.39 * p.z + 0.52 * f.levels.y);
    // Let the front strands pass over the rim without washing out Mai's eyes.
    float mask = distance(uv, center(f)) / radius(f);
    color *= p.z < 0 ? smoothstep(0.98, 1.0, mask) : smoothstep(0.30, 0.83, mask);
    return { clip(uv + side * normal * (2.35 / f.size.y), f), color, side };
}

fragment half4 stageFiber(Fiber in [[stage_in]]) {
    return half4(half3(in.color * exp(-4.2 * in.edge * in.edge)), 0);
}

vertex Mote stageParticle(uint id [[vertex_id]], constant StageFrame &f [[buffer(0)]]) {
    float seed = float(id);
    float u = hash(seed + 11), v = hash(seed + 363), w = hash(seed + 947);
    float a = u * tau + f.time * (0.14 + 0.09 * w);
    float3 p = strand(a, v * 2 - 1, f);
    float spread = 0.01 + w * w * (0.55 + f.levels.z * 0.46);
    p.xy += spread * float2(cos(341 * u + f.time), sin(567 * v + f.time));
    if (id < 850) {
        p = float3(4.6 * (u - 0.5), 3.3 * (v - 0.5), -w * 2);
        p.xy += float2(sin(f.time * 0.17 + seed), cos(f.time * 0.3 + seed)) * 0.045;
        p.xy -= f.tilt * (0.4 + 0.5 * w);
    }
    float2 uv = project(p, f);
    float flicker = pow(0.5 + 0.5 * sin(seed + f.time * 2.8), 3.0);
    float3 color = mix(spectrum(sin(a - f.time * 0.39), f.hue), float3(1), w * 0.6);
    color *= (0.29 + flicker + 1.05 * f.levels.z) * (id < 850 ? 0.45 : 1.24);
    color *= smoothstep(0.85, 1.04, distance(uv, center(f)) / radius(f));
    float diameter = (0.0020 + 0.0040 * w * w + 0.0020 * flicker) * f.size.y;
    return { clip(uv, f), color, max(1.0, diameter) };
}

fragment half4 stageSpark(Mote in [[stage_in]], float2 point [[point_coord]]) {
    float d = distance(point, float2(0.5));
    return half4(half3(in.color * (exp(-38 * d * d) + 0.12 * exp(-13 * d * d))), 0);
}

// Sample the actual sky texture across the hinge. Increasing the footprint
// with distance softens the reflection behind the controls.
fragment half4 stageReflection(Quad in [[stage_in]], constant StageFrame &f [[buffer(0)]],
                               texture2d<float> scene [[texture(0)]]) {
    constexpr sampler image(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float2 uv = float2(in.uv.x, in.uv.y / f.horizon);
    float depth = max(0.0, uv.y - 0.94);
    float3 ink = float3(0.022, 0.028, 0.056);
    if (depth > 0.40) return half4(half3(ink), 1);
    float blur = 0;
    float ripple = 0;
    if (depth > 0) {
        float2 water = float2((uv.x - 0.5) * 2 * aspect(f), depth * 6);
        float ring = length(water) * 23 - f.time * 3;
        float chop = sin(water.x * 6 + sin(water.y * 22 + f.time)) + sin(water.y * 59 - f.time);
        float phase = ring + chop * 1.65;
        ripple = sin(phase) * 0.5 + 0.5;
        float amount = smoothstep(0.0, 0.12, depth);
        uv.y = 0.94 - depth * 2.45 + (0.022 * chop + 0.039 * sin(phase)) * amount;
        uv.x += 0.017 * amount * sin(phase + f.time);
        blur = amount * (1.3 + 2.5 * depth + ripple);
    }
    float3 color = scene.sample(image, uv, level(blur)).rgb;
    color += 0.28 * scene.sample(image, uv, level(2.4 + blur)).rgb;
    color += 0.37 * scene.sample(image, uv, level(4.5 + blur)).rgb;
    color += 0.34 * scene.sample(image, uv, level(6.7)).rgb;
    if (depth > 0) {
        color *= mix(1.0, 0.24 + 0.59 * ripple, smoothstep(0.0, 0.06, depth));
        color = mix(min(color, float3(0.96)), ink, smoothstep(0.04, 0.35, depth));
    }
    return half4(half3(1 - exp(-color)), 1);
}
