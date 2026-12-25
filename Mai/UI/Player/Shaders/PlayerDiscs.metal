#include "PlayerCommon.h"
using namespace player;

/// Light reaching the top of a disc, with the arm above it.
inline float3 onDisc(constant Frame &f, float3 p, float3 n, float3 own) {
    float3 light = f.sky.rgb * armAmbient(f, p) * (0.6 + 0.4 * n.z);
    for (int i = 0; i < 4; i++) {
        float shade = i == 3 ? 1.0 : armShade(f, p, f.lights[i]);
        light += f.lights[i].color.rgb * matte(f.lights[i], p, n) * shade * discShade(f, p, f.lights[i], own);
    }
    return light;
}

// ------------------------------------------------------------------ black vinyl

/// Every song cuts its own record. Loud passages are cut deep and scatter light
/// wide, quiet ones are shallow and shine, and the gaps between are polished.
// Every disc gets the same numbers.
// a: angle, wobble, seconds since it was seated, opacity
// b: stylus in the disc's space (x, y, radius), 1 while it touches
// c: place in the song, coda, reveal, loudness
fragment float4 playerVinyl(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]],
                            texture2d<float> cut [[texture(1)]]) {
    float3 n = normalize(in.normal), v = normalize(f.eye.xyz - in.world);
    float3 centre = piece.model[3].xyz;
    float3 out = in.world - centre;
    out = normalize(out - n * dot(out, n) + 1e-6);
    // Pressed a hair off centre, so the rings breathe as it turns.
    float2 q = in.local.xy - float2(0.0035, 0.001);
    float r = length(q);
    float px = max(fwidth(r), 1e-5);
    float2 song = cut.sample(smooth, float2((r - 0.42) / 0.56, 0.5)).rg;
    float grooved = smoothstep(0.424, 0.432, r) * smoothstep(0.974, 0.968, r) * smoothstep(0.75, 0.95, n.z);
    float deep = song.r, gap = song.g;
    float fine = sin(r * 1450) * smoothstep(0.9, 0.3, px * 1450 / pi);
    float beat = f.sound.z * exp(-square((r - piece.b.z) / 0.05)) * 0.5 * piece.b.w;
    float spread = mix(0.02, mix(0.16, 0.40, deep) * (1 - gap * 0.9) + beat * 0.16, grooved);
    float3 t = cross(n, out);
    float3 tone = 0.045 + 0.02 * deep;
    float3 c = brushed(f, in.world, n, t, v, spread, mix(0.03, 0.075, deep) + 0.02 * grooved + curl(n), tone, 9);
    c *= mix(1.0, 0.86 + 0.14 * fine, grooved) * (1 - 0.35 * gap * grooved);
    float shade = armAmbient(f, in.world);
    float key = armShade(f, in.world, f.lights[0]) * discShade(f, in.world, f.lights[0], centre);
    c *= (0.35 + 0.65 * key) * shade * (0.5 + 0.5 * in.ao);
    c += float3(0.0052, 0.0054, 0.0062) * onDisc(f, in.world, n, centre);
    // On a cast the grooves are only lines.
    c = unveil(c, f, in.world, normalize(n + out * fine * 0.05 * grooved), q, 0.92 - 0.06 * deep * grooved, piece.c.z, centre);
    return lit(c, piece.a.w);
}

// ------------------------------------------------------------------ pizza

/// Slices are separate, and `ao` carries which one a vertex belongs to. As the
/// pizza is pulled off the platter the leading slice goes first and the rest follow.
// d: pull
vertex Surface playerPizzaVertex(uint id [[vertex_id]], const device Vertex *mesh [[buffer(0)]],
                                 constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]]) {
    const device Vertex &v = mesh[id];
    float4 at = float4(v.at) / 65535.0;
    Surface out;
    float3 p = piece.low.xyz + at.xyz * piece.span.xyz;
    float angle = (floor(at.w * 8) + 0.5) * pi / 4;
    float2 dir = float2(cos(angle), sin(angle));
    float lead = saturate(-normalize((piece.model * float4(dir, 0, 0)).xy).x);
    float r = length(p.xy), pull = piece.d.x;
    // It lands like dough, not like a plate.
    p.z += piece.a.y * 0.055 * r * r * cos(2 * angle + 0.6) * step(0.001, p.z);
    p.z = max(p.z, 0.0) + pull * lead * (0.10 + 0.25 * r);
    p.xy += dir * pull * (0.12 + lead);
    out.local = p;
    float4 world = piece.model * float4(p, 1);
    out.world = world.xyz;
    out.normal = normalize((piece.model * float4(unpackNormal(v.normal), 0)).xyz);
    out.uv = piece.uv.xy + float2(v.uv) / 65535.0 * piece.uv.zw;
    out.ao = 1;
    out.light = 0;
    out.position = f.view * world;
    return out;
}

fragment float4 playerPizza(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]],
                            texture2d<float> color [[texture(2)]], texture2d<float> shape [[texture(3)]]) {
    float3 centre = piece.model[3].xyz, v = normalize(f.eye.xyz - in.world);
    float2 uv = float2(in.uv.x, -in.uv.y) / 2.08 + 0.5;
    float r = length(in.uv);
    // Gather the small arc each point covers in a frame, as an eye would.
    float arc = piece.d.y;
    float4 c = 0;
    for (int i = 0; i < 3; i++) {
        float2 q = spin(in.uv, arc * (i - 1) / 3);
        c += color.sample(smooth, float2(q.x, -q.y) / 2.08 + 0.5);
    }
    c /= 3;
    float4 s = shape.sample(smooth, uv);
    float3 local = float3(s.xy * 2 - 1, 0);
    local.z = sqrt(max(1 - dot(local.xy, local.xy), 0.04));
    // Cheese and leaves keep moving a moment after the beat. The needle presses a dent.
    float2 away = in.uv - piece.b.xy;
    float near = length(away) + 1e-4;
    float ripple = sin(r * 34 - in.world.x * 9) * piece.a.y * 0.9 * c.a;
    local.xy += in.uv / max(r, 0.1) * ripple;
    local.xy -= away / near * exp(-square(near / 0.045)) * near / 0.045 * 0.9 * piece.b.w * (0.3 + 0.7 * c.a);
    float cut = smoothstep(0.9, 0.5, normalize(in.normal).z);
    float3 n = normalize((piece.model * float4(normalize(local), 0)).xyz);
    n = normalize(mix(n, normalize(in.normal), cut));
    // The cut face: pale crumb under a thin line of sauce.
    float3 base = mix(c.rgb, mix(float3(0.80, 0.58, 0.32), c.rgb * 0.8, smoothstep(0.55, 1.0, in.local.z / 0.05)), cut);
    float3 light = onDisc(f, in.world, n, centre) * mix(s.z, 0.75, cut);
    // Light goes a little way into dough and cheese and comes back warm.
    float3 soft = onDisc(f, in.world, normalize(n + float3(0, 0, 1.6)), centre);
    light = mix(light, soft * float3(1.06, 0.98, 0.90), 0.22 + 0.22 * c.a);
    // The label rests on top and keeps some light out.
    light *= 1 - 0.55 * smoothstep(0.055, 0.0, r - 0.392);
    float rough = mix(s.w, 0.7, cut);
    float shade = 0.4 + 0.6 * armShade(f, in.world, f.lights[0]);
    float2 k = brdf(rough, saturate(dot(n, v)));
    float3 sheen = studio(f, in.world, reflect(-v, n), lobe(rough) + curl(n) * 0.5) * (0.04 * k.x + k.y) * s.z * shade;
    return lit(unveil(base * light + sheen, f, in.world, n, in.uv, s.z, piece.c.z, centre), piece.a.w);
}
