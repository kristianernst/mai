// When the hands of two people meet, light bursts there: a high five you can see.
//
//   0 s        a small flash between the palms
//   0…1 s      two hoops of light open, tilted in space. White in front, behind that they fall apart into the colours of a prism
//   0…1.4 s    sparks fly off in the hues of the world and fall slowly
//   0…1 s      light runs along both arms, away from the hands
//   after that a warm glow on both hands, for as long as they stay together
#include "Space.h"

namespace space {

/// White light on its way through a prism: 0 white, then gold, rose, violet, 1 blue.
inline float3 prism(float x) {
    return float3(smoothstep(0.80, 0.35, x), smoothstep(0.42, 0.0, x) + 0.22 * smoothstep(0.70, 1.0, x), 1 - smoothstep(0.0, 0.20, x) + smoothstep(0.28, 0.62, x));
}
/// A ring of light that opens in space, tilted like a thrown hoop. Dense in front, and behind the front it falls apart into colours and threads.
inline float3 hoop(float2 d, float t, float size, float turned, float tilt, float seed, texture2d<float> noise) {
    if (t < 0) return 0;
    float2 q = turn(turned) * d; q.y /= cos(tilt);
    float r = length(q), front = size * (1 - exp(-t * 4.6)) + 0.03 * t, lag = front - r, veil = 0.012 + 0.115 * (1 - exp(-t * 3));
    if (lag < -0.012 || lag > veil * 1.6) return 0;
    float angle = atan2(q.y, q.x) / 6.28318;
    float4 fine = noise.sample(smooth_repeat, float2(angle * 4, seed + 0.4 + r * 0.35), level(0));
    // One side is bright and the other almost gone, so it never looks drawn with a compass.
    float bright = (0.52 + 0.52 * sin(angle * 6.28318 + seed * 23)) * (0.75 + 0.35 * sin(angle * 18.8495 + seed * 51)), x = saturate(lag / veil);
    float edge = (lag < 0 ? exp(-lag * lag / 0.000008) : exp(-lag / (0.003 + 0.005 * t))) * exp(-t * 1.6);
    float threads = (1 - x) * (1 - x) * smoothstep(0.0, 0.10, x) * (0.30 + 1.5 * smoothstep(0.40, 0.95, fine.g));
    return prism(saturate(x * 1.15)) * (edge * 1.9 * bright + threads * 2.7) * bright * exp(-t * 2.6) * smoothstep(1.0, 0.6, t);
}

/// Where two people hold hands right now, between the two hands that are closest. z how firmly, 0…1.
inline float3 held(constant Frame &f) {
    float least = 1; float2 place = 0; int all = min(4, int(f.people.x + 0.5)) * 2;
    for (int i = 0; i < all; i++) for (int j = (i / 2 + 1) * 2; j < all; j++) {
        float4 a = f.trail[i * 16], b = f.trail[j * 16]; float2 way = b.xy - a.xy; float d = dot(way, way);
        if (a.z >= 0 && b.z >= 0 && d < least) { least = d; place = (a.xy + b.xy) / 2; }
    }
    return float3(place, smoothstep(0.09, 0.035, sqrt(least)));
}

fragment float4 touch(Quad in [[stage_in]], constant Frame &f [[buffer(0)]], texture2d<float> noise [[texture(0)]], texture2d<float> outline [[texture(1)]]) {
    float t = f.touch.z, hard = 0.45 + 0.55 * saturate(f.touch.w), px = f.view.y * 2;
    if (t < 0) return 0;
    // Holding on. The glow goes where the hands go, for as long as they stay together.
    float3 hold = held(f); float from = distance(in.p, hold.xy), warm = hold.z * smoothstep(0.25, 0.9, t) * smoothstep(30.0, 28.0, t) * glow(from, 0.22);
    // Everything falls together, so the sparks stay on their rays and only the nearest one of each round has to be looked at.
    float2 d = in.p - f.touch.xy, fallen = d + float2(0, 0.11 * t * t);
    float r = length(d), far = (0.10 + 0.27 * (1 - exp(-t * 6))) * (0.75 + 0.25 * hard), nearer = min(r, length(fallen));
    bool bursts = t < 1.5 && nearer < far;
    if (!bursts && warm < 0.002) return 0;
    // Nobody's face.
    float clear = 1;
    for (int i = 0; i < min(4, int(f.people.x + 0.5)); i++) clear *= mix(1.0, smoothstep(1.05, 1.7, length((in.p - f.heads[i].xy) / max(0.01, f.heads[i].z * float2(0.85, 1.1)))), f.heads[i].w);
    if (clear <= 0) return 0;

    // The glow clings to the hands and arms, gold close to them and rose further out.
    float edge_ = nearest(in.uv, outline).x, behind = mix(0.14, 1.0, smoothstep(-0.004, 0.004, edge_));
    float cling = edge_ < 0 ? 0.30 * exp(edge_ * 70) : exp(-edge_ * 55) + 0.16 * exp(-edge_ * 14);
    float3 c = mix(float3(1.0, 0.62, 0.24), mix(f.colours[2].rgb, float3(1.0, 0.28, 0.30), 0.6), smoothstep(0.02, 0.13, from)) * warm * cling * (0.85 + 0.35 * pulse(f, 4) * f.sound.w) * 1.25 * exp(-from * from / 0.012);
    if (!bursts) return float4(c * clear, 0);
    clear *= smoothstep(far, far * 0.8, nearer);

    float up = smoothstep(0.0, 0.04, t), own = f.touch.w * 5.7;
    bool full = f.view.w > 0.7;
    float3 white = mix(f.colours[4].rgb, float3(1), 0.5);

    // The flash. Small, with fine rays.
    float flash = up * exp(-t * 8) * hard;
    if (flash > 0.004 && r < 0.13) {
        float rays = smoothstep(0.35, 0.95, noise.sample(smooth_repeat, float2(atan2(d.y, d.x) * 0.477465 + own, 0.31), level(0)).g);
        c += white * flash * (3.4 * exp(-r * r / 0.00032) + (0.25 + 1.3 * rays) * exp(-r / 0.022));
    }

    // Two hoops, the second a moment later and tilted the other way. They pass behind the people.
    if (t < 1) {
        float3 light = hoop(d, t, 0.11 + 0.09 * hard, own, 0.55 + 0.35 * t, 0.13, noise);
        if (full) light += 0.7 * hoop(d, t - 0.09, 0.08 + 0.07 * hard, own + 1.9, 1.05 - 0.25 * t, 0.61, noise);
        c += light * up * hard * behind;
    }

    // Sparks. Three rounds of rays with one spark on each, seen from its ray: x along it, y across.
    float gone = 1 - exp(-t * 3.4), pace = 3.4 * exp(-t * 3.4), size = max(px * 0.65, 0.0010 - 0.0003 * t), strong = 0.6 + 0.4 * hard, out = length(fallen);
    if (out > 0.07 * strong * gone - 0.012 && out < 0.28 * strong * gone + 0.012) {
        float2 to = fallen / max(1e-4, out), drop = float2(to.y, to.x) * -0.0030 * t;  // how far it falls while the eye still sees it
        float ray = atan2(fallen.y, fallen.x) / 6.28318 + 0.5;
        for (int s = 0; s < (full ? 3 : 2); s++) {
            float many = 13 + s * 6, a = fract(ray + own * (s + 1) * 0.37) * many, i = floor(a);
            float3 h = hash23(float2(i + 3, s * 7 + 11)); float life = 0.65 + 0.8 * h.z, way = (0.07 + 0.21 * h.y) * strong;
            float2 q = float2(out - way * gone, (a - i - 0.5 - (h.x - 0.5) * 0.6) / many * 6.28318 * out);
            if (t > life || dot(q, q) > 0.0009) continue;
            float2 tail = float2(way * pace * 0.034, 0) + drop;
            float along = saturate(-dot(q, tail) / max(1e-7, dot(tail, tail))), off = length(q + tail * along), thin = size * (1 - 0.65 * along), left = (1 - along) * (1 - along) * (1 - along);
            float spark = exp(-off * off / (thin * thin)) * left + 0.045 * exp(-length(q) / 0.0032) * smoothstep(0.0, 0.15, min(a - i, 1 - a + i));
            if (spark < 0.002) continue;
            float shine = up * (1 - smoothstep(0.55, 1.0, t / life)) * (0.70 + 0.30 * sin(t * (22 + 14 * h.x) + h.y * 40)) * (0.35 + 0.9 * fract(h.x * 7.3));
            c += mix(white, shades(f, 0.35 + 0.5 * h.z), smoothstep(0.0, 0.30, t)) * spark * shine * behind * 11;
        }
    }

    // Light runs along both arms, away from the hands, and changes its hue on the way.
    float run = t * 0.42, lag = run - r;
    float wave = (lag < 0 ? exp(-lag * lag * 1600) : exp(-lag * 11)) * exp(-t * 2.4) * smoothstep(0.26, 0.12, r) * hard;
    if (wave > 0.004) wave *= 2.2 * exp(-abs(edge_) * 190) + 0.55 * (edge_ < 0 ? exp(edge_ * 45) : exp(-edge_ * 60)) * smoothstep(0.0, 0.05, r);
    if (wave > 0.004) c += shades(f, 0.72 - r * 1.9) * wave;
    return float4(c * clear, 0);
}

}
