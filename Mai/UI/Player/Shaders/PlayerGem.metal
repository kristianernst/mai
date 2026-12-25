#include "PlayerCommon.h"
using namespace player;

// Brilliant. The mesh is only the crown, one flat facet at a time. Everything
// seen inside is found by following the light: in through the crown, off the
// faceted underside, and out again somewhere else, split into colours.

constant float tableZ = 0.185, girdleZ = 0.095, tableR = 0.470, starR = 0.760;
constant float crownN = 12, crownSlope = (tableZ - girdleZ) / (1 - tableR);
constant float keelZ = 0.004, innerR = 0.415, bandW = (1.0 - innerR) / 3;
constant float gemIOR = 2.42;

struct Facet { float z; float3 n; };

/// The crown over a point: the lowest of the planes that cut it.
inline Facet crown(float2 p) {
    float step = 2 * pi / crownN, a = atan2(p.y, p.x), k = round(a / step);
    Facet f = { tableZ, float3(0, 0, 1) };
    auto cut = [&](float2 dir, float slope, float at, float z) {
        float h = z - slope * (dot(p, dir) - at);
        if (h < f.z) { f.z = h; f.n = normalize(float3(dir * slope, 1)); }
    };
    float t = k * step;
    cut(float2(cos(t), sin(t)), crownSlope, tableR, tableZ);
    // Star facets touch the table, halves touch the girdle. Both sit between two kites.
    float side = a / step > k ? 1.0 : -1.0, m = t + side * step * 0.5;
    float2 mid = float2(cos(m), sin(m));
    float edge = tableR * cos(step * 0.5), starZ = tableZ - crownSlope * (starR * cos(step * 0.5) - tableR);
    cut(mid, (tableZ - starZ) / (starR - edge), edge, tableZ);
    float h = t + side * step * 0.27;
    float2 half_ = float2(cos(h), sin(h));
    float2 star = mid * starR;
    cut(half_, (starZ - girdleZ) / (cos(step * 0.25) - dot(star, half_)) * 1.02, dot(star, half_), starZ);
    return f;
}

/// The underside: three rings of steep facets, so light coming down is turned
/// twice and sent back up. No two lean quite alike, or they would all flash at once.
inline Facet pavilion(float2 p) {
    float r = length(p), i = clamp(floor((r - innerR) / bandW), 0.0, 2.0);
    if (r < innerR) return { 0.100, float3(0, 0, 1) };
    float n = i < 1 ? 16.0 : i < 2 ? 24.0 : 32.0, shift = i == 1 ? 0.5 : 0.0;
    float a = atan2(p.y, p.x) / (2 * pi) * n + shift, c = round(a), t = (c - shift) / n * 2 * pi;
    float2 dir = float2(cos(t), sin(t)), across = float2(-dir.y, dir.x);
    float at = innerR + (i + 0.5) * bandW, rho = dot(p, dir) - at, tau = dot(p, across);
    float s = rho > 0 ? 1.0 : -1.0, q = tau > 0 ? 1.0 : -1.0;
    float seed = hash(float2(c + n * step(c, -0.5) + i * 57, s * 3 + q * 7 + 20));
    float lean = 0.90 + (seed - 0.5) * 0.16, turn = 0.24 + 0.14 * hash(seed * 31.7);
    Facet f;
    f.z = keelZ + lean * abs(rho) + turn * abs(tau) * 0.5;
    f.n = normalize(float3(-dir * s * lean - across * q * turn * 0.5, 1));
    return f;
}

/// The studio, plus a scatter of small bright lamps such as jewellers hang, which
/// is where the fire comes from. They swell with the beat.
inline float3 sparkle(constant Frame &f, float3 p, float3 r) {
    float3 c = room(f, p, r, 0.02) * mix(2.35, 2.0, f.sound.w);
    for (int i = 0; i < 4; i++) c += min(f.lights[i].color.rgb, 4.0) * softbox(f.lights[i], p, r, 0.012);
    float hot = 0;
    for (int i = 0; i < 12; i++) {
        float a = i * 2.39996 + 0.4, z = 0.34 + 0.62 * fract(i * 0.618), w = sqrt(1 - z * z);
        hot += smoothstep(0.9925, 0.9985, dot(r, float3(cos(a) * w, sin(a) * w, z)));
    }
    return c + hot * (2.6 + 4.6 * f.sound.z + 1.2 * f.sound.w);
}

struct Stone { float3 color; bool label; };

/// One ray through the stone, in the disc's own space.
inline Stone through(float3 p, float3 d, constant Piece &piece, constant Frame &f, float3x3 turn,
                     texture2d<float> art, texture2d<float> old) {
    float3 sum = 0;
    float left = 1, path = 0;
    const float labelZ = 0.152, labelR = 0.395;
    for (int bounce = 0; bounce < 6; bounce++) {
        if (d.z < 0 && p.z > labelZ) {
            // The label lies just under the table.
            float2 u = (p.xy + d.xy * ((labelZ - p.z) / d.z)) / labelR;
            float r = length(u);
            if (r < 1) {
                float3 cover = art.sample(smooth, float2(u.x, -u.y) * 0.5 + 0.5, level(0.6)).rgb;
                float3 before = piece.d.y > 0 ? old.sample(smooth, float2(u.x, -u.y) * 0.5 + 0.5, level(0.6)).rgb : f.tint.rgb;
                float3 paper = mix(mix(before, cover, piece.d.x), float3(0.82), smoothstep(0.085, 0.070, r) * 0.9);
                float3 w = (piece.model * float4(u * labelR, labelZ, 1)).xyz;
                float3 light = f.sky.rgb * armAmbient(f, w);
                for (int k = 0; k < 4; k++) light += f.lights[k].color.rgb * matte(f.lights[k], w, turn[2]) * (k < 3 ? armShade(f, w, f.lights[k]) : 1.0) * discShade(f, w, f.lights[k], piece.model[3].xyz);
                return { sum + left * paper * light * 0.94, true };
            }
        }
        // Nothing in here is steeper than it is wide, so the height left over is
        // a safe distance to go before looking again.
        float side = length(d.xy) + 1e-4, t = 0;
        Facet low, high;
        bool up = false;
        for (int i = 0; i < 13; i++) {
            float3 q = p + d * t;
            low = pavilion(q.xy); high = crown(q.xy);
            float a = q.z - low.z, b = high.z - q.z, r = length(q.xy);
            up = b < a;
            float go = min3(a / (max(-d.z, 0.0) + side * 1.15), b / (max(d.z, 0.0) + side * 0.25), (1.004 - r) / side);
            if (go < 0.0007) break;
            t += go;
        }
        float3 q = p + d * t;
        path += t;
        float r = length(q.xy);
        float3 inward = up ? -high.n : low.n;
        if (r > 0.998) inward = normalize(float3(-q.xy, 0.12));
        if (r < innerR && !up) { sum += left * f.sky.rgb * 0.7; break; }
        float c = saturate(-dot(d, inward)), bent = gemIOR * gemIOR * (1 - c * c);
        if (bent < 1) {
            float back = fresnel(0.172, sqrt(1 - bent));
            if (up) {
                // Out into the room. Each colour leaves at its own angle.
                float3 w = (piece.model * float4(q, 1)).xyz, o;
                const float3 spread = float3(2.390, 2.420, 2.462);
                for (int k = 0; k < 3; k++) {
                    float3 e = refract(d, inward, spread[k]);
                    // One that can't get out here comes out a little later, weaker.
                    o[k] = dot(e, e) < 0.5 ? (k > 0 ? o[k - 1] * 0.8 : 0.3) : sparkle(f, w, turn * e)[k];
                }
                sum += left * (1 - back) * o;
            } else {
                // Lost through the bottom, onto the mat.
                sum += left * (1 - back) * (0.035 + 0.10 * f.sky.rgb);
            }
            left *= back;
            if (left < 0.05) break;
        }
        d = reflect(d, inward);
        p = q + inward * 0.0016;
    }
    // A stone this size holds a breath of blue.
    return { sum * exp(-path * float3(0.34, 0.17, 0.08)), false };
}

// d: how far the new cover is in, whether there is an old one
fragment float4 playerGem(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]],
                          texture2d<float> art [[texture(5)]], texture2d<float> old [[texture(6)]]) {
    float3x3 turn = float3x3(normalize(piece.model[0].xyz), normalize(piece.model[1].xyz), normalize(piece.model[2].xyz));
    float3 view = normalize(f.eye.xyz - in.world), n = normalize(in.normal), ln = n * turn;
    float3 d = refract(-(view * turn), ln, 1 / gemIOR);
    float outside = fresnel(0.172, saturate(dot(n, view)));
    float3 face = room(f, in.world, reflect(-view, n), 0.01);
    for (int i = 0; i < 4; i++) face += min(f.lights[i].color.rgb, 2.6) * softbox(f.lights[i], in.world, reflect(-view, n), 0.02);

    // Its facets differ by a few degrees. A cast has to exaggerate to show them.
    float3 cut = normalize(n + (n - turn[2]) * 2.6);
    if (piece.c.z <= 0) return lit(plaster(f, in.world, cut, 0.95, piece.model[3].xyz), piece.a.w);

    // Two rays a pixel. The edges inside the stone are too fine for one.
    float3 dx = dfdx(in.local), dy = dfdy(in.local), low = ln * 0.0012;
    Stone a = through(in.local + dx * 0.25 + dy * 0.18 - low, d, piece, f, turn, art, old);
    Stone b = through(in.local - dx * 0.25 - dy * 0.18 - low, d, piece, f, turn, art, old);
    float3 c = (min(a.color, 2.4) + min(b.color, 2.4)) * 0.5 * (1 - outside) + face * outside;
    if (!a.label) {
        float shade = armShade(f, in.world, f.lights[0]) * discShade(f, in.world, f.lights[0], piece.model[3].xyz);
        c *= 0.70 + 0.30 * shade;
    }
    c = unveil(c, f, in.world, cut, in.local.xy, 0.95, piece.c.z, piece.model[3].xyz);
    return lit(c, piece.a.w);
}
