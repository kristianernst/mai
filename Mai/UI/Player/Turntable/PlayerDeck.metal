#include "../Shaders/PlayerCommon.h"
using namespace player;

// The record player's own materials.

/// What Cycles worked out for each lamp on white paint, with the arm's shadow drawn live.
inline float3 bakedLight(constant Frame &f, float3 p, float4 lamps, float2 extra, float skyGain, float pilotGain) {
    float3 sum = f.sky.rgb * skyGain * extra.x * armAmbient(f, p);
    for (int i = 0; i < 4; i++) {
        float shade = i == 3 ? 1.0 : armShade(f, p, f.lights[i]);
        sum += f.lights[i].color.rgb * f.lights[i].color.w * lamps[i] * shade * discShade(f, p, f.lights[i]);
    }
    return sum + f.pilot.rgb * extra.y * pilotGain;
}

// a: colour, roughness. b: lamp peaks. c: sky peak, pilot gain, deck height. d: box of the baked light.
fragment float4 playerPaint(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]],
                            texture2d<float> lamps [[texture(0)]], texture2d<float> sky [[texture(1)]]) {
    float3 n = normalize(in.normal), v = normalize(f.eye.xyz - in.world);
    float2 uv = float2((in.local.x - piece.d.x) / (piece.d.z - piece.d.x), (piece.d.w - in.local.y) / (piece.d.w - piece.d.y));
    float4 e = lamps.sample(smooth, uv);
    float2 s = sky.sample(smooth, uv).rg;
    float flat = smoothstep(0.80, 0.98, n.z) * step(piece.c.z - 0.012, in.local.z) * step(0.0, uv.x);
    float3 baked = bakedLight(f, in.world, e * e * piece.b, s * s, piece.c.x, piece.c.y);
    float3 light = mix(in.light, baked, flat);
    float open = mix(in.ao, saturate(s.x * 1.1), flat);
    float3 c = piece.a.rgb * light * 0.96 + shine(f, in.world, n, v, piece.a.w, 0.04, open);
    return lit(c, 1);
}

/// Hairlines the arm reads against, the numerals and the volume scale.
fragment float4 playerPrint(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]],
                            texture2d<float> art [[texture(0)]]) {
    float a = art.sample(smooth, in.uv, bias(-0.4)).r * piece.a.w;
    return lit(piece.a.rgb * in.light, a);
}

/// A grid of real holes. You see a lit sliver of the far wall in each, and
/// below a pixel or so the grid settles into its average tone.
// a: colour, roughness. b: pitch, radius, first row, rows. c: depth
fragment float4 playerBand(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]]) {
    float3 n = normalize(in.normal), v = normalize(f.eye.xyz - in.world);
    float pitch = piece.b.x, radius = piece.b.y;
    float2 at = float2(in.uv.x, in.uv.y - piece.b.z) / pitch;
    float row = floor(at.y);
    float2 q = (fract(at) - 0.5) * pitch;
    float2 px = float2(fwidth(in.uv.x), fwidth(in.uv.y));
    float soft = max(length(px) * 0.6, 1e-5);
    float present = step(0.0, row) * step(row, piece.b.w - 1);
    float hole = smoothstep(radius + soft, radius - soft, length(q));
    // Look into the hole: the far rim shifts by how far off axis we are.
    float3 side = normalize(cross(float3(0, 0, 1), n));
    float2 lean = float2(dot(v, side), v.z) / max(dot(v, n), 0.25) * piece.c.x;
    float deep = smoothstep(radius + soft, radius - soft, length(q - float2(-lean.x, -lean.y)));
    float wall = hole * (1 - deep);
    float average = pi * radius * radius / (pitch * pitch);
    float blur = smoothstep(0.25, 0.75, length(px) / pitch * 1.6);
    hole = mix(hole, average, blur) * present;
    wall = mix(wall, average * 0.3, blur) * present;
    float3 paint = piece.a.rgb * in.light;
    float3 c = paint + shine(f, in.world, n, v, piece.a.w, 0.04, in.ao) * (1 - hole);
    c = mix(c, float3(0.004, 0.0042, 0.005), hole);
    c += paint * 0.34 * wall;
    return lit(c, 1);
}

// a: colour, roughness. b: brush spread, axis (0 follows uv about z, 1 is y), strobe dots
fragment float4 playerMetal(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]]) {
    float3 n = normalize(in.normal), v = normalize(f.eye.xyz - in.world);
    float open = 0.2 + 0.8 * in.ao;
    float3 c;
    if (piece.b.x > 0) {
        float a = in.uv.x * 2 * pi;
        float3 t = piece.b.y < 0.5 ? float3(-sin(a), cos(a), 0) : cross(float3(0, 1, 0), float3(in.local.x, 0, in.local.z));
        t = (piece.model * float4(t, 0)).xyz;
        t = normalize(t - n * dot(t, n) + 1e-5);
        c = brushed(f, in.world, n, t, v, piece.b.x, lobe(piece.a.w) + curl(n), piece.a.rgb, 7);
    } else {
        c = studio(f, in.world, reflect(-v, n), lobe(piece.a.w) + curl(n)) * mix(piece.a.rgb, float3(1), pow(1 - saturate(dot(n, v)), 5.0) * 0.7);
    }
    c *= open;
    // The pilot lamp shines across the deck onto the platter's edge.
    float3 d = float3(0.73, -0.815, 0.40) * f.place.w + float3(f.place.xy, 0) - in.world;
    float d2 = length_squared(d);
    c += f.pilot.rgb * piece.a.rgb * pow(saturate(dot(n, normalize(d) * 0.6 + v * 0.4)), 3.0) * 0.0016 / (d2 + 0.004);
    if (piece.b.z > 0) {
        // Two rows of dots. At the right speed each frame moves them by exactly
        // one step, so they stand still, as they do under a strobe lamp.
        float2 rows = float2(216, 160), level = float2(0.0375, 0.0660);
        float side = smoothstep(0.7, 0.95, length(n.xy));
        for (int i = 0; i < 2; i++) {
            float step = 2 * pi * 1.045 / rows[i];
            float2 q = float2((fract(in.uv.x * rows[i]) - 0.5) * step, in.local.z - level[i]);
            float soft = max(length(float2(fwidth(in.uv.x * 2 * pi * 1.045), fwidth(in.local.z))) * 0.6, 1e-5);
            float r = 0.0072, dot = smoothstep(r + soft, r - soft, length(q));
            float average = smoothstep(r + soft, r - soft, abs(q.y)) * 1.57 * r / step;
            c *= 1 - 0.93 * side * mix(dot, average, smoothstep(0.35, 0.9, soft / step * 2.4));
        }
    }
    return lit(c, 1);
}

/// The rubber mat, ribbed so a record can breathe.
fragment float4 playerMat(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]]) {
    float3 n = normalize(in.normal), v = normalize(f.eye.xyz - in.world);
    float r = length(in.local.xy), px = max(fwidth(r), 1e-5), pitch = 0.0125;
    float wave = sin(r / pitch * 2 * pi) * smoothstep(0.42, 0.14, px / pitch) * step(0.41, r) * step(r, 0.985);
    float3 out = float3(in.local.xy / max(r, 1e-4), 0);
    out = (piece.model * float4(out, 0)).xyz;
    n = normalize(n + out * wave * 0.55);
    float3 light = f.sky.rgb;
    for (int i = 0; i < 4; i++) light += f.lights[i].color.rgb * matte(f.lights[i], in.world, n) * discShade(f, in.world, f.lights[i]);
    float3 c = piece.a.rgb * light * (0.75 + 0.25 * wave) + shine(f, in.world, n, v, 0.6, 0.04, 0.8);
    return lit(c, 1);
}

/// Milk glass with a light behind it, in the shape of Mai's eyes.
// a: centre. b: how far on, half size
fragment float4 playerLamp(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]]) {
    float3 n = normalize(in.normal), v = normalize(f.eye.xyz - in.world);
    float2 q = (in.local.xy - piece.a.xy) / piece.b.yz;
    float core = 1 - 0.35 * saturate(dot(q, q)), on = piece.b.x;
    float3 c = float3(0.62, 0.64, 0.64) * in.light * (1 - 0.6 * on) + shine(f, in.world, n, v, 0.2, 0.04, 1);
    c += float3(0.82, 0.92, 1.0) * (3.4 + 1.2 * f.sound.w) * on * core;
    return lit(c, 1);
}

/// The floor is the app itself. Only the light that no longer reaches it is drawn.
// b: peaks. d: box
fragment float4 playerShadow(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]],
                             texture2d<float> lamps [[texture(0)]], texture2d<float> sky [[texture(1)]]) {
    float2 uv = float2((in.local.x - piece.d.x) / (piece.d.z - piece.d.x), (piece.d.w - in.local.y) / (piece.d.w - piece.d.y));
    float4 e = lamps.sample(smooth, uv);
    float s = sky.sample(smooth, uv).r;
    e *= e; s *= s;
    float3 all = f.sky.rgb, left = f.sky.rgb * s;
    for (int i = 0; i < 4; i++) {
        float3 c = f.lights[i].color.rgb * piece.b[i];
        all += c;
        left += c * e[i] * discShade(f, in.world, f.lights[i]);
    }
    float shade = saturate(1 - luma(left) / luma(all));
    // Let it go before the view ends. d: distance from the body.
    float2 d = max(abs(in.local.xy - float2(0.315, 0)) - float2(1.345, 1.026), 0.0);
    shade *= square(saturate(1 - length(d) / 0.60));
    float a = shade * piece.a.w;
    return float4(piece.a.rgb * a * (1 - 0.985 * f.sound.w), a);
}

/// Clear acrylic. Mostly what it reflects, a little of what it absorbs, and
/// the bright line where light leaves through a cut edge.
// a: colour, opacity. b: whether it has a cut edge, height of that edge
fragment float4 playerGlass(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]]) {
    float3 n = normalize(in.normal), v = normalize(f.eye.xyz - in.world);
    if (dot(n, v) < 0) n = -n;
    float c = dot(n, v);
    float k = fresnel(0.042, c);
    float3 r = reflect(-v, n);
    float3 seen = room(f, in.world, r, 0.01);
    for (int i = 0; i < 4; i++) seen += min(f.lights[i].color.rgb, 11.0) * softbox(f.lights[i], in.world, r, 0.008);
    float cut = piece.b.x * smoothstep(0.005, 0.0, abs(in.local.z - piece.b.y));
    // Looking along a wall you look through more of it, and at its very edge
    // the light bends away and leaves a dark line.
    float along = pow(1 - c, 2.5), edge = smoothstep(0.16, 0.02, c);
    // What a surface sends back it no longer lets through.
    float night = f.sound.w, stop = k * 0.7 + 0.006 + 0.04 * along + 0.42 * edge + mix(0.30, 0.10, night) * cut;
    float3 light = seen * k * (1 - edge * 0.7) + f.sky.rgb * piece.a.rgb * (0.010 + 0.04 * along + cut * mix(0.22, 0.75, night));
    return float4(light, saturate(stop)) * piece.a.w;
}

/// The cover itself, standing up. Its colours are kept as they were printed.
// a: tint, side. b: how far the new cover is in, whether there is an old one
fragment float4 playerSleeve(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]],
                             texture2d<float> art [[texture(0)]], texture2d<float> old [[texture(1)]]) {
    float side = piece.a.w;
    float2 p = float2(in.local.x, in.local.y - side * 0.5), q = abs(p) - (side * 0.5 - 0.035);
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 0.035, px = fwidth(d);
    float shape = smoothstep(px, -px, d);
    float2 uv = float2(p.x, -p.y) / side + 0.5;
    float3 before = piece.b.y > 0 ? old.sample(smooth, uv).rgb : piece.a.rgb;
    float3 c = mix(before, art.sample(smooth, uv).rgb, piece.b.x);
    // The player keeps a little light off its foot, and card has a pale edge.
    c *= mix(0.98, 0.74, f.sound.w) * mix(0.70, 1.0, smoothstep(0.25, 0.75, in.local.y));
    c += smoothstep(0.012 + px, 0.0, -d) * 0.10 * f.sky.rgb;
    return lit(c, shape);
}

// ------------------------------------------------------------------ glows

struct Glow { float4 at; float4 color; float4 shape; };  // xyz size, rgb strength, (aspect, turn, kind, -)
struct GlowOut { float4 position [[position]]; float2 uv; float4 color; float kind [[flat]]; };

vertex GlowOut playerGlowVertex(uint id [[vertex_id]], uint instance [[instance_id]], const device Glow *glows [[buffer(0)]],
                                constant Frame &f [[buffer(2)]], constant float4 &screen [[buffer(3)]]) {
    Glow g = glows[instance];
    float2 q = float2(id & 1, id >> 1) * 2 - 1;
    GlowOut out;
    out.uv = q;
    out.color = g.color;
    out.kind = g.shape.z;
    if (g.shape.w > 0.5) {
        // Lies on the deck.
        float2 d = spin(q * float2(g.at.w * g.shape.x, g.at.w), g.shape.y);
        out.position = f.view * float4(g.at.xyz + float3(d, 0), 1);
    } else {
        float4 p = f.view * float4(g.at.xyz, 1);
        float2 d = spin(q * float2(g.at.w * g.shape.x, g.at.w), g.shape.y);
        out.position = p + float4(d * screen.xy, 0, 0);
    }
    return out;
}

/// Light added to whatever is behind, the app included.
fragment float4 playerGlow(GlowOut in [[stage_in]], constant Frame &f [[buffer(2)]]) {
    float r2 = dot(in.uv, in.uv);
    float3 c;
    if (in.kind < 0.5) {
        c = in.color.rgb * square(saturate(1 - r2)) * (0.35 + 0.65 * exp(-r2 * 7));
    } else if (in.kind < 1.5) {     // A glint: two crossed blades and a core.
        float2 a = abs(in.uv);
        float s = exp(-a.x * 26) * square(saturate(1 - a.y)) + exp(-a.y * 26) * square(saturate(1 - a.x));
        c = in.color.rgb * (s * 0.7 + exp(-r2 * 60) * 1.4);
    } else if (in.kind > 2.5) {     // A drop: a clear bead with one bright spot.
        float2 q = in.uv - float2(-0.3, 0.35);
        c = in.color.rgb * smoothstep(1.0, 0.7, r2) * (0.35 + 1.5 * exp(-dot(q, q) * 9));
    } else {
        // A dash of spectrum. White paper can't get brighter, so by day the dash
        // also takes away the colours it isn't.
        float h = in.uv.x * 0.5 + 0.5, body = square(saturate(1 - r2));
        float3 hue = saturate(1.6 - abs(h * 4.2 - float3(0.75, 2.1, 3.4)) * 1.15);
        float take = saturate(in.color.r * body * 0.62) * (1 - f.sound.w);
        return float4(hue * in.color.rgb * body * mix(0.62, 1.0, f.sound.w) + hue * take * 0.45, take);
    }
    return float4(c, 0);
}

// ------------------------------------------------------------------ the shelf

/// The board. Its light is worked out here, because it slides under the lamps.
// a: colour, roughness. c: well radius. d: the disc in or over the well (centre, radius)
fragment float4 playerBoard(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]]) {
    float3 n = normalize(in.normal), v = normalize(f.eye.xyz - in.world);
    float3 light = f.sky.rgb * (0.7 + 0.3 * n.z);
    // Room taken by the disc, right round its edge.
    float3 to = in.world - piece.d.xyz;
    float gap = max(length(to.xy) - piece.d.w, 0.0), lift = max(piece.d.z - in.world.z, 0.0);
    float near = piece.d.w > 0 ? exp(-gap / (0.05 + lift * 0.7)) * exp(-lift * 3.0) : 0;
    light *= 1 - 0.42 * near;
    for (int i = 0; i < 4; i++) {
        float shade = 1;
        if (piece.d.w > 0) {
            float3 l = f.lights[i].at.xyz - in.world;
            float t = (piece.d.z - in.world.z) / max(l.z, 0.05);
            float w = max(t * (f.lights[i].u.w + f.lights[i].v.w) * 0.5, 0.012);
            shade = 1 - smoothstep(piece.d.w + w, piece.d.w - w, length(in.world.xy + l.xy * t - piece.d.xy)) * step(in.world.z, piece.d.z);
        }
        light += f.lights[i].color.rgb * matte(f.lights[i], in.world, n) * shade * discShade(f, in.world, f.lights[i]);
    }
    float inside = smoothstep(piece.c.x + 0.004, piece.c.x - 0.002, length(in.local.xy)) * step(in.local.z, 0.146);
    light *= 1 - 0.35 * inside;
    float3 c = piece.a.rgb * light * 0.96 + shine(f, in.world, n, v, piece.a.w, 0.04, 0.9);
    return lit(c, 1);
}

/// Dark felt in the well, deepest in shade by the wall nearest the light.
fragment float4 playerFelt(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]]) {
    float3 v = normalize(f.eye.xyz - in.world), n = float3(0, 0, 1);
    float r = length(in.local.xy);
    float3 light = f.sky.rgb * (0.45 + 0.55 * smoothstep(piece.c.x, piece.c.x - 0.10, r));
    for (int i = 0; i < 4; i++) {
        float3 l = normalize(f.lights[i].at.xyz - in.world);
        float edge = length(in.local.xy + l.xy / max(l.z, 0.1) * 0.022);
        float shade = smoothstep(piece.c.x + 0.012, piece.c.x - 0.012, edge);
        if (piece.d.w > 0) {
            float3 to = f.lights[i].at.xyz - in.world;
            float t = (piece.d.z - in.world.z) / max(to.z, 0.05), w = max(t * (f.lights[i].u.w + f.lights[i].v.w) * 0.5, 0.012);
            shade *= 1 - smoothstep(piece.d.w + w, piece.d.w - w, length(in.world.xy + to.xy * t - piece.d.xy));
        }
        light += f.lights[i].color.rgb * matte(f.lights[i], in.world, n) * shade;
    }
    float nap = hash(floor(in.local.xy * 420)) * smoothstep(0.7, 0.2, fwidth(r) * 420);
    float3 c = piece.a.rgb * light * (0.92 + 0.16 * nap);
    c += piece.a.rgb * light * pow(1 - saturate(dot(n, v)), 2.0) * 0.8;
    return lit(c, 1);
}

/// Shade under the board, softest away from it.
// d: half size of the board, opacity
fragment float4 playerBoardShadow(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]]) {
    float2 p = in.local.xy, h = piece.d.xy;
    auto box = [&](float2 q, float w) {
        float2 a = smoothstep(-w, w, h.x + float2(q.x, -q.x)), b = smoothstep(-w, w, h.y + float2(q.y, -q.y));
        return a.x * a.y * b.x * b.y;
    };
    float a = 0.42 * box(p + float2(-0.05, 0.07), 0.13) + 0.32 * box(p + float2(-0.02, 0.02), 0.05);
    a *= piece.d.z;
    return float4(piece.a.rgb * a * (1 - 0.985 * f.sound.w), a);
}

// ------------------------------------------------------------------ strands

/// A strand between two points: melted cheese, a water drip, a bolt of lightning.
struct Strand { float4 a, b, color, shape; };   // ends with radius; colour, opacity; sag, waist, kind, seed
struct StrandOut { float4 position [[position]]; float3 world; float3 side; float3 face; float across; float along; float4 color; float kind [[flat]]; };

vertex StrandOut playerStrandVertex(uint id [[vertex_id]], uint instance [[instance_id]], const device Strand *strands [[buffer(0)]],
                                    constant Frame &f [[buffer(2)]]) {
    Strand s = strands[instance];
    const float last = 23;
    auto at = [&](float t) {
        float3 p = mix(s.a.xyz, s.b.xyz, t);
        p.z -= s.shape.x * 4 * t * (1 - t);
        if (s.shape.z > 0.5) {
            // Lightning: broken at every joint, pinned at both ends.
            float k = floor(t * last + 0.5) + s.shape.w * 37;
            float amp = 0.13 * sin(pi * t) * length(s.b.xyz - s.a.xyz);
            p.xy += (float2(hash(k), hash(k + 11.3)) - 0.5) * 2 * amp;
        }
        return p;
    };
    float t = float(id >> 1) / last, u = (id & 1) ? 1.0 : -1.0;
    float3 p = at(t), next = at(min(t + 1 / last, 1.0)), before = at(max(t - 1 / last, 0.0));
    float3 eye = normalize(f.eye.xyz - p), side = normalize(cross(normalize(next - before + 1e-6), eye));
    float waist = mix(s.shape.y, 1.0, pow(abs(2 * t - 1), 2.2));
    float r = mix(s.a.w, s.b.w, t) * waist;
    StrandOut out;
    out.world = p + side * u * r;
    out.position = f.view * float4(out.world, 1);
    out.side = side; out.face = eye; out.across = u; out.along = t;
    out.color = s.color; out.kind = s.shape.z;
    return out;
}

fragment float4 playerStrand(StrandOut in [[stage_in]], constant Frame &f [[buffer(2)]]) {
    float u = in.across, px = fwidth(u);
    float edge = smoothstep(1.0, 1.0 - min(px * 1.5, 0.9), abs(u));
    if (in.kind > 0.5) return float4(in.color.rgb * (1 - u * u) * 3 * in.color.a, 0);
    float3 n = normalize(in.side * u + in.face * sqrt(max(1 - u * u, 0.0))), v = in.face;
    float3 light = f.sky.rgb;
    for (int i = 0; i < 4; i++) light += f.lights[i].color.rgb * matte(f.lights[i], in.world, n);
    float3 c = in.color.rgb * light + studio(f, in.world, reflect(-v, n), 0.08, false) * 0.06;
    return lit(c, in.color.a * edge);
}
