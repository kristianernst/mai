#include "PlayerCommon.h"
using namespace player;

// ------------------------------------------------------------------ black vinyl

/// Loud passages are cut deep and scatter light wide, quiet ones are shallow and
/// shine, and the gaps between are polished.
fragment float4 playerVinyl(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]],
                            texture2d<float> cut [[texture(3)]]) {
    float3 n = normalize(in.normal), v = normalize(f.eye.xyz - in.world);
    float3 out = in.world - piece.model[3].xyz;
    out = normalize(out - n * dot(out, n) + 1e-6);
    // Pressed a hair off centre, so the rings breathe as it turns.
    float2 q = in.local.xy - float2(0.0035, 0.001);
    float r = length(q);
    float px = max(fwidth(r), 1e-5);
    float2 song = cut.sample(smooth, float2((r - 0.42) / 0.56, 0.5)).rg;
    float grooved = smoothstep(0.424, 0.432, r) * smoothstep(0.974, 0.968, r) * smoothstep(0.75, 0.95, n.z);
    float deep = song.r, gap = song.g;
    float fine = sin(r * 1450) * smoothstep(0.9, 0.3, px * 1450 / pi);
    float spread = mix(0.02, mix(0.16, 0.40, deep) * (1 - gap * 0.9), grooved);
    float3 t = cross(n, out);
    float3 tone = 0.045 + 0.02 * deep;
    float3 c = brushed(f, in.world, n, t, v, spread, mix(0.03, 0.075, deep) + 0.02 * grooved + curl(n), tone, 9);
    c *= mix(1.0, 0.86 + 0.14 * fine, grooved) * (1 - 0.35 * gap * grooved);
    c *= 0.5 + 0.5 * in.ao;
    c += float3(0.0052, 0.0054, 0.0062) * onDisc(f, in.world, n);
    return lit(c, piece.look.x);
}

// ------------------------------------------------------------------ pizza

fragment float4 playerPizza(Surface in [[stage_in]], constant Piece &piece [[buffer(1)]], constant Frame &f [[buffer(2)]],
                            texture2d<float> color [[texture(2)]], texture2d<float> shape [[texture(3)]]) {
    float3 v = normalize(f.eye.xyz - in.world);
    float2 uv = float2(in.uv.x, -in.uv.y) / 2.08 + 0.5;
    float r = length(in.uv);
    float4 c = color.sample(smooth, uv), s = shape.sample(smooth, uv);
    float3 local = float3(s.xy * 2 - 1, 0);
    local.z = sqrt(max(1 - dot(local.xy, local.xy), 0.04));
    float cut = smoothstep(0.9, 0.5, normalize(in.normal).z);
    float3 n = normalize((piece.model * float4(normalize(local), 0)).xyz);
    n = normalize(mix(n, normalize(in.normal), cut));
    // The cut face: pale crumb under a thin line of sauce.
    float3 base = mix(c.rgb, mix(float3(0.80, 0.58, 0.32), c.rgb * 0.8, smoothstep(0.55, 1.0, in.local.z / 0.05)), cut);
    float3 light = onDisc(f, in.world, n) * mix(s.z, 0.75, cut);
    // Light goes a little way into dough and cheese and comes back warm.
    float3 soft = onDisc(f, in.world, normalize(n + float3(0, 0, 1.6)));
    light = mix(light, soft * float3(1.06, 0.98, 0.90), 0.22 + 0.22 * c.a);
    // The label rests on top and keeps some light out.
    light *= 1 - 0.55 * smoothstep(0.055, 0.0, r - 0.392);
    float rough = mix(s.w, 0.7, cut);
    float2 k = brdf(rough, saturate(dot(n, v)));
    float3 sheen = studio(f, in.world, reflect(-v, n), lobe(rough) + curl(n) * 0.5) * (0.04 * k.x + k.y) * s.z;
    return lit(base * light + sheen, piece.look.x);
}
