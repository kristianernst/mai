// The flights: a passage from one world into the next, lift-off and landing.
// Two finished pictures of a layer come in, one goes out. Worlds are never faded into each other. Every pixel
// belongs to one of them, and what moves is the border between them: a door in the shape of the dancer.
#include "Space.h"

namespace space { namespace flight {

constexpr sampler folded(coord::normalized, address::mirrored_repeat, filter::linear);
constexpr sampler clear(coord::normalized, address::clamp_to_zero, filter::linear);

/// The share of a passage at which the new world is let in. The director puts it on a beat.
constant float BEAT = 0.4;
enum { PASSAGE = 0, LIFT_OFF = 1, LANDING = 3 };
enum { OLD = -1, DOOR = 0, NEW = 1 };

/// Where the flight is at one moment, the same for every pixel.
struct Moment {
    float2 centre;        // what we fly towards
    int shows = OLD;      // the old world, the new one, or the door between them
    float zoom = 1;       // how much the old world has grown
    float tail = 0;       // how long its light is drawn, as a share of the way from the centre
    float stars = 0;      // the same for its stars, which go first
    float breath = 0;     // how much light its edges have lost while everything holds its breath
    float reach = -1;     // how far the door stands from the outline of the dancer
    float grown = 1;      // how much larger than the dancer it has become by coming closer
    float glass = 0;      // how thick its rim is
    float shine = 0;      // how brightly it breaks the light into colours
    float speed = 0;      // 1 while it rushes past
    float away = 0;       // how much smaller the new world still is
    float haze = 0;       // what floats between us and it
    float swell = 0;      // the last of the way: its middle comes closer, its edges hold still
    float wake = 0;       // how long its light is drawn
    float bend = 0;       // how strongly space bends around the dancer
    float lines = 0;      // light of our own streaks
    float length = 0;     // how long they are
    float run = 0;        // how far we have flown
    float turn = 0;       // how far the streaks of the old world have turned through the hues, in radians
    float back = 0;       // how far those of the new one still have to
    float motes = 0;      // light of the hundreds that hang still around the dancer
    float drift = 0;      // how far they have come
    float rush = 0;       // how much speed draws them out
    float near = 0;       // light of the few that pass right in front of the lens
};

/// Grain without clumps or patterns, so nobody sees the steps of a trail.
inline float grain(float2 at) {
    at = floor(at);
    return saturate(0.5 + 0.62 * (hash21(at) - 0.25 * (hash21(at + float2(1, 0)) + hash21(at - float2(1, 0)) + hash21(at + float2(0, 1)) + hash21(at - float2(0, 1)))));
}
inline float ease(float t) { t = saturate(t); return t * t * (3 - 2 * t); }
inline float outs(float t, float k) { return 1 - pow(1 - saturate(t), k); }

/// The colour of some light without its strength.
inline float3 tint(float3 c) { return c / (max(c.r, max(c.g, c.b)) + 0.02); }

/// Turns a colour through its neighbours, a radian is a sixth of the way round.
inline float3 hue(float3 c, float turn) { const float3 k = float3(0.57735); float s = sin(turn), o = cos(turn); return max(0.0, c * o + cross(k, c) * s + k * dot(k, c) * (1 - o)); }
/// The colours of a soap film, around white. `much` is how strong they are.
inline float3 opal(float t, float much) { return 1 + much * cos(2 * M_PI_F * (t + float3(0.0, 0.33, 0.67))); }

// MARK: - The flights

inline Moment passage(float x, constant Frame &f) {
    Moment m; m.shows = DOOR;
    m.centre = mix(float2(0, 0.02), f.dancer.xy - float2(0, 0.10 * f.dancer.z), 0.9 * f.dancer.w);
    // Speeds up, all but stops just before the beat, and is let go on it. Growing by the same share every moment
    // is what flying straight ahead looks like.
    float pull = ease(pow(saturate(x / 0.37), 1.7)), creep = smoothstep(0.30, 0.42, x);
    float q = saturate((x - BEAT) / (1 - BEAT)), flung = q * q / (q + 0.035), lands = outs(flung * 1.035, 3.2);
    m.zoom = (1 + 0.38 * pull + 0.08 * creep) * exp(3.0 * flung);
    m.tail = 0.38 * pull + 0.6 * smoothstep(0.0, 0.12, q);
    m.stars = max(m.tail, 0.09 * smoothstep(0.0, 0.14, x));
    m.breath = ease((x - 0.14) / 0.22);
    m.reach = (-0.03 + 0.110 * ease((x - 0.09) / 0.27) + 0.008 * creep) * exp(5.4 * flung); m.grown = exp(1.8 * flung);
    m.glass = 0.036 * smoothstep(0.12, 0.36, x) * exp(2.3 * flung); m.shine = smoothstep(0.20, 0.37, x) * (1 - 0.8 * smoothstep(0.05, 0.3, q));
    m.speed = smoothstep(0.0, 0.10, q);
    m.away = (0.70 + 2.2 * (1 - ease((x - 0.09) / 0.27)) - 0.05 * creep) * pow(1 - lands, 2.0);
    m.haze = 1 - outs(flung * 5, 2);
    m.swell = 0.42 * (1 - lands);
    m.wake = 0.42 * smoothstep(0.02, 0.14, q) * (1 - outs(q, 2.4));
    m.bend = pull * (1 - outs(q, 2));
    m.lines = smoothstep(0.08, 0.34, x) * (1 - smoothstep(0.35, 0.75, q));
    m.length = 0.85 * (1 - 0.9 * outs(q * 1.25, 1.6));
    m.run = 1.6 * pull + 0.3 * x + 2.6 * outs(flung, 3);
    m.turn = 1.0 * pull; m.back = -1.3 * (1 - outs(q * 1.3, 1.6));
    m.motes = ease((x - 0.16) / 0.14) * (1 - smoothstep(0.06, 0.24, q)); m.drift = 0.9 * pull + 0.03 * creep + 5.0 * flung;
    m.rush = saturate(3.2 * pull * (1 - pull) + smoothstep(0.0, 0.07, q));
    m.near = smoothstep(0.0, 0.03, q) * (1 - smoothstep(0.08, 0.3, q));
    return m;
}

/// Up, with the room falling away below: everything streams down from a point high above.
inline Moment lift(float x, constant Frame &f) {
    Moment m;
    m.centre = float2(0.3 * f.dancer.x, 0.95); m.shows = NEW;
    float up = outs((x - 0.12) / 0.63, 2.6), rest = ease((x - 0.55) / 0.45);
    m.away = 1.1 * (1 - up); m.swell = 0.16 * (1 - rest) * smoothstep(0.2, 0.5, x);
    m.wake = 0.42 * smoothstep(0.17, 0.25, x) * (1 - outs((x - 0.25) / 0.65, 2));   // the room hides everything before that
    m.bend = 0.6 * smoothstep(0.1, 0.35, x) * (1 - ease((x - 0.45) / 0.45));
    m.lines = smoothstep(0.12, 0.3, x) * (1 - smoothstep(0.55, 0.85, x)); m.length = 0.5 * (1 - 0.8 * ease((x - 0.35) / 0.5));
    m.run = 2.4 * ease(pow(x, 0.9)); m.near = smoothstep(0.08, 0.25, x) * (1 - smoothstep(0.35, 0.65, x));
    return m;
}

/// Down again: everything streams up past us from below, slower and slower, until the floor is there.
inline Moment land(float x, constant Frame &f) {
    Moment m;
    m.centre = float2(0.3 * f.dancer.x, -0.95);
    float down = ease(pow(saturate(x / 0.8), 1.1)), fast = smoothstep(0.02, 0.3, x) * (1 - ease((x - 0.35) / 0.4));
    m.zoom = 1 + 0.75 * down; m.tail = 0.38 * fast; m.stars = m.tail; m.bend = 0.5 * fast;
    m.lines = fast; m.length = 0.12 + 0.4 * fast; m.run = 2.2 * down; m.near = 0.7 * fast;
    return m;
}

/// For Reduce Motion: nothing flies. The door opens slowly around the dancer, and that's all.
inline Moment still(int kind, float x, constant Frame &f) {
    Moment m; m.centre = mix(float2(0, 0.02), f.dancer.xy - float2(0, 0.10 * f.dancer.z), 0.9 * f.dancer.w);
    m.shows = kind == PASSAGE ? DOOR : kind == LIFT_OFF ? NEW : OLD;
    if (kind == PASSAGE) { m.reach = -0.04 + 0.75 * pow(ease((x - 0.06) / 0.86), 1.4); m.speed = 0.3; m.glass = 0.032 * smoothstep(0.08, 0.3, x); m.shine = 0.7 * smoothstep(0.1, 0.3, x) * (1 - smoothstep(0.6, 0.9, x)); }
    return m;
}

// MARK: - Light that is drawn out

/// The light along a line out from the centre: gas over a share `tail` of the way, stars as far as `reach`.
/// `aside` spreads it further, and red goes one way along it while blue goes the other, as in glass.
inline float4 smear(texture2d<float> world, float2 centre, float2 way, float2 aside, float tail, float reach, float split, int n, float j) {
    if (abs(reach) < 1e-3 && dot(aside, aside) < 1e-7) return clamp(world.sample(folded, centre + way, level(0)), 0.0, 32.0);
    // Half precision is plenty for light, and twice as fast.
    half4 sum = 0, all = 0; half3 peak = 0; half pure = 0; float share = abs(reach) < 1e-3 ? 1 : max(1e-3, abs(tail / reach)), far_ = saturate(abs(reach) * 8 + length(aside) * 40);
    // As many steps as the trail is long at this place.
    n = clamp(int((length(way) * abs(reach) + length(aside)) * 240), 4, n);
    // They fan out on the way, or the edge of a moon would become a straight cut through the sky.
    float wide = float(world.get_width()) / world.get_height(); float2 across = float2(way.y / wide, -way.x * wide) * min(abs(reach), 0.5) * 0.26; across *= min(1.0, 0.03 / max(1e-4, length(across)));
    const half3 eye = half3(0.2126h, 0.7152h, 0.0722h); half far = half(far_), apart = half(split);
    for (int i = 0; i < n; i++) {
        float k = (i + j) / n; half g = half(k / share);
        half4 s = half4(clamp(world.sample(folded, centre + way * (1 + reach * k) + aside * (float(g) - 0.5) + across * k * (fract(i * 0.618 + j * 5.3) - 0.5), level(0)), 0.0, 32.0));
        half m = max(s.r, max(s.g, s.b));
        // A single bright spot counts for less, or its trail would fall apart into dots.
        half fades = max(0.0h, 1 - 0.8h * g * far) * (g < 1.2h ? 1.0h : 0.0h) / (1 + far * m * (0.7h + 0.6h * m)) + (i == 0 ? 1e-3h : 0.0h);
        half4 w = fades * half4(max(0.0h, 1 + apart * (g - 0.5h)), 1 - 0.3h * abs(apart) * abs(g - 0.5h), max(0.0h, 1 - apart * (g - 0.5h)), 1);
        sum += s * w; all += w; peak = max(peak, s.rgb * half(1 - k)); pure += fades * (m - min(s.r, min(s.g, s.b)));
    }
    sum /= all; pure /= all.a;
    // Pink and green light together are grey. So it gets back as much colour as its parts had.
    half grey = dot(sum.rgb, eye), left = max(sum.r, max(sum.g, sum.b)) - min(sum.r, min(sum.g, sum.b));
    sum.rgb = max(0.0h, mix(half3(grey), sum.rgb, clamp(pure / (left + 0.004h), 1.0h, 1.9h)));
    sum.rgb += max(0.0h, peak - 2.2h * sum.rgb - 0.08h) * half(0.5 * saturate(abs(reach) * 40) * (1 - smoothstep(0.05, 0.10, abs(reach))));
    return float4(sum);
}

/// Our own streaks: thin lines out from the centre, near ones faster, each with a hue of its own.
inline float3 streaks(float3 polar, Moment m, float px) {
    float a = polar.x, r = polar.y; float3 light = 0;
    for (int i = 0; i < 2; i++) {
        float n = 61 + 46 * i, c = a * n, id = floor(c); float3 h = hash23(float2(id + 3, i * 17 + 5));
        float crowd = 0.5 + 0.26 * sin(id * 0.40 + i * 2.1) + 0.20 * sin(id * 0.93 + i * 4.7);   // they come in bundles
        if (h.z > 1.1 * smoothstep(0.30, 0.75, crowd)) continue;
        float off = (fract(c) - 0.5 - (h.x - 0.5) * 0.7) / n * 2 * M_PI_F * r, own = 0.0042 * r * (0.35 + h.y * h.y), w = max(px * 0.8, own);
        if (abs(off) > 2.6 * w) continue;
        float phase = fract(polar.z * 0.55 - m.run * (0.6 + 0.7 * h.y) + h.x * 7.3), long_ = max(0.01, m.length * (0.35 + 0.6 * h.y));
        light += own / w * exp(-off * off / (w * w)) * pow(saturate((phase - 1 + long_) / long_), 1.6) * smoothstep(1.0, 0.985, phase) * (0.35 + 0.65 * h.z) * opal(h.x + h.y, 0.30);
    }
    return light;
}

/// Around a centre: x the angle, 0…1, y the distance, z its logarithm.
inline float3 around(float2 q) { float r = max(1e-3, length(q)); return float3(atan2(q.y, q.x) / (2 * M_PI_F) + 0.5, r, log(r)); }

/// Tiny lights around the dancer. They come in with us, hang still for as long as everything holds its breath, and rush past, near ones first.
inline float3 motes(float3 polar, Moment m, float layer, float px, constant Frame &f) {
    float r = polar.y, n = 54 - 9 * layer, rows = 8.4 - 1.2 * layer;
    float2 at = float2(polar.x * n, (polar.z - m.drift * (1 + 0.5 * layer)) * rows), cell = floor(at), f_ = fract(at) - 0.5; float3 h = hash23(cell + layer * 37 + 11);
    if (h.z > 0.42) return 0;
    float big = pow(h.z / 0.42, 6.0);   // most are dust, a few are lamps
    float2 o = (f_ - (h.xy - 0.5) * 0.55) * r / float2(n / (2 * M_PI_F), rows);
    float own = (0.0009 + 0.0022 * big) * (0.6 + 1.1 * r), size = max(px * 0.75, own); o /= float2(1 - 0.5 * m.rush, 1 + 26 * m.rush * r);
    float d = dot(o, o) / (size * size), twinkle = 0.62 + 0.38 * sin(f.time.x * (1.5 + 2.5 * h.x) + h.y * 6.28);
    float2 whole = 1 - smoothstep(0.30, 0.50, abs(f_));   // never cut off where the next one's place begins
    return own * own / (size * size) * (exp(-d) + 0.09 * big * exp(-d / 16)) * (0.5 + 1.3 * big) * twinkle * opal(h.x * 2 + h.y, 0.38) * smoothstep(0.03, 0.10, r) * whole.x * whole.y;
}

// MARK: - The door

/// x: how far a place is from the door, negative inside. yz: straight away from the dancer.
/// The distance to their outline, looked at from several sides, and from further apart the further out it is.
/// So close to the body it has their shape, with every arm, and it gets rounder on the way out.
inline float3 door(float2 p, Moment m, constant Frame &f, texture2d<float> outline, int looks) {
    float2 scale = float2(1 / f.view.x, -1), at = m.centre + (p - m.centre) / m.grown, uv = 0.5 + at * scale, way = 0;
    float3 one = nearest(uv, outline); float first = one.x, s = 0, r = 0.010 + 0.34 * clamp(first, 0.0, 0.24);
    if (abs(first * m.grown - m.reach) > 0.21 * m.grown && first > 0.04) return float3(first * m.grown - m.reach, one.yz / first);
    for (int i = 0; i < looks; i++) {
        float a = (i + 0.5) * 2 * M_PI_F / looks; float3 o = nearest(uv + float2(cos(a), sin(a)) * r * scale, outline);
        s += o.x; way += o.yz / (abs(o.x) + 0.012) * sign(o.x);
    }
    s /= max(1, looks); way /= max(1, looks);
    // Nobody there: a plain round one.
    float2 q = (at - m.centre) / float2(min(1.0, f.view.x * 1.04), 1); float round_ = length(q) - 0.22, seen = first > 8 ? 0 : f.dancer.w;
    s = mix(round_, min(s, 1.0), seen); way = mix(q / max(1e-3, length(q)), way, seen);
    return float3(s * m.grown - m.reach, way);
}

// MARK: - The layers

float4 back(Quad in, constant Frame &f, Moment m, texture2d<float> a, texture2d<float> b, texture2d<float> noise, texture2d<float> outline) {
    float2 q = in.p - m.centre, scale = float2(1 / f.view.x, -1);
    float px = 2 * f.view.y, j = grain(in.position.xy + floor(fract(f.time.x) * 61) * float2(7, 13)); bool fine = f.view.w > 0.6;
    int n = m.shows == DOOR ? (fine && m.speed < 0.4 ? 11 : fine ? 9 : 7) : (fine ? 22 : 11);   // at full speed nobody can count the steps

    float3 polar = around(q);
    float3 gate = float3(m.shows == NEW ? -9 : 9, 0, 0);
    if (m.shows == DOOR || m.bend > 0.001) { float3 g = door(in.p, m, f, outline, m.speed < 0.4 ? 5 : 4); gate = m.shows == DOOR ? g : float3(gate.x, g.yz); }
    float s = gate.x, steep = length(gate.yz); float2 n_ = gate.yz / max(0.35, steep), along = float2(-n_.y, n_.x);
    // Space bends around the dancer.
    float2 lens = n_ * m.bend * 0.050 * exp(-max(0.0, s + m.reach) / 0.075);

    // The rim is as uneven as poured glass, thick in some places and gone in others.
    float4 pour = noise.sample(smooth_repeat, in.p * 0.55 / m.grown + float2(0.02 * f.time.x, f.time.w), level(0));
    float thick = smoothstep(0.30, 0.72, pour.r), rim = max(1e-4, m.glass * mix(0.30, 1.75, thick));
    float feather = px * 0.8 + 0.012 * m.speed * m.grown, inside = smoothstep(feather, -feather, s);

    // The new world: small and far away, held by the window and not by the frame, so it stays behind when they move.
    float2 own = m.centre * mix(1.0, 0.45, saturate(m.away)) - f.eye.xy * 0.7 * saturate(m.away);
    auto place = [&](float2 q) {
        float2 to = own + q * (1 + m.away);
        // What's near is further ahead: the ground and the sides come faster than the sky.
        float low = saturate((f.veil.z - to.y) / 0.4);
        return to + q * m.away * (0.8 * low + 0.6 * dot(q, q));
    };
    // Light from the other side: a few looks at the new world, spread so softly that no single thing in it shows.
    float3 spill = 0, from = 0, to = 0; float all = 0;
    if (m.shows == DOOR) {
        float2 here = place(q - n_ * (max(0.0, s) + 0.04)) * float2(1 / f.view.x, 1);
        bool rim_ = abs(s) < 0.24; for (int i = 0; i < 4; i += rim_ ? 1 : 3) {
            float2 at = float2(i & 1 ? 0.21 : -0.23, i & 2 ? 0.27 : -0.24); float3 l = clamp(b.sample(folded, 0.5 + at * float2(1, -1), level(0)).rgb, 0.0, 4.0); l /= 1 + 0.6 * max(l.r, max(l.g, l.b));
            float w = exp(-dot(here - at, here - at) * 6); spill += l * w; all += w; to += l;
            if (i % 3 == 0) from += min(a.sample(folded, 0.5 + at, level(0)).rgb, 1.0);
        }
        spill *= 1.35 / all; float grey = dot(spill, float3(0.2126, 0.7152, 0.0722)); spill = max(0.0, mix(float3(grey), spill, 1.8));   // a mean is pale
    }

    // The rim is a prism: the light of both worlds breaks into fine bands, wide where it bends most, finer on the way out.
    float3 lead = tint(spill + 0.15 * f.colours[2].rgb);
    auto prism = [&](float u) { float k = 1 - u; float3 band = saturate(opal(2.4 * u * u - 0.35 + pour.g * 1.4, 1.0)); return band * sqrt(band) * mix(float3(0.62), lead, 0.62) * k * sqrt(k) * (0.05 + 0.75 * thick * thick * thick) * m.shine; };

    float3 c = 0;
    if (inside < 1) {
        // Squeezed along the rim, folded over once, and split into its colours.
        float u = saturate(s / rim), fold = (1 - u) * (1 - u); float2 middle = 0.5 + m.centre * scale;
        float2 way = (q - lens + n_ * rim * 3.2 * fold) / m.zoom, aside = (n_ * rim * 2.2 + along * 0.6 * rim) * fold / m.zoom;
        float glassy = saturate(fold * 1.6) * step(0.001, m.glass);
        c = smear(a, middle, way * scale, aside * scale, m.tail, m.stars, mix(0.5 * saturate(m.tail), 1.7, glassy), n, j).rgb;
        if (m.shows == DOOR) {
            // A held breath: the light goes out from the edges, and what's left gets deeper in colour.
            float out = smoothstep(0.10, 0.62, length(q * float2(1.25, 1))) * m.breath; float grey = dot(c, float3(0.2126, 0.7152, 0.0722));
            c = max(0.0, mix(float3(grey), c, 1 + 0.45 * out)) * (1 - 0.70 * out);
            float ray = noise.sample(smooth_repeat, float2(polar.x * 5, 0.10 * polar.z - 0.05 * m.run), level(0)).r;
            c *= mix(1.0, 0.45 + 1.2 * ray, 0.8 * saturate(m.tail * 2));
            // Light from the other side falls on it, far where the glass is thick.
            float falls = exp(-max(0.0, s) / (0.012 + 0.075 * thick * m.grown)) * smoothstep(0.0, 0.03, m.glass);
            c = c * (1 + 2.2 * spill * falls) + spill * falls * (0.16 + 0.55 * thick) + prism(u);
        }
    }
    if (inside > 0) {
        float u = saturate(-s / (rim * 0.8 + 1e-4)), fold = m.shows == DOOR ? (1 - u) * (1 - u) : 0;
        float2 there = place(q - n_ * rim * 1.3 * fold), mid = 0.5 + own * scale, uv = there * scale;
        // Where the small picture ends it's drawn out, not mirrored.
        float ends = m.shows == DOOR ? smoothstep(0.86, 1.10, max(abs(uv.x), abs(uv.y)) * 2) * saturate(m.away * 3) : 0;
        float2 over = max(0.0, abs(uv) - 0.38); uv = 0.5 + mix(uv, sign(uv) * (min(abs(uv), 0.38) + 0.115 * (1 - exp(-over / 0.115))), m.shows == DOOR ? saturate(m.away * 5) : 0);
        uv += m.swell * (uv - mid) * saturate(4 * uv * (1 - uv)) * exp(-2 * m.away);
        float3 d = smear(b, mid, uv - mid, (n_ * rim * 0.8 * fold + float2(0.16, 0.10) * ends) * scale, -m.wake, -m.wake, mix(-0.5 * saturate(m.wake), 1.4, saturate(fold * 1.6)), n, j).rgb;
        if (m.shows == DOOR && m.haze + ends > 0.03) {
            // Haze in between. It's nearer, so it has its own way of moving, and it hides where the small picture ends.
            float2 near = q / (m.grown * m.grown * m.grown) + f.eye.xy * 0.9;
            float gas = cloud(near * 0.9 + float2(0.1, 0.03 * f.time.x) + f.time.w, noise, 2);
            float veil = saturate(0.55 * m.haze * smoothstep(0.42, 0.75, gas) * exp(min(0.0, s) / 0.06));
            d = d * (1 + 0.45 * m.haze) * (1 - 0.6 * veil) + spill * veil * (0.5 + 0.8 * gas);
            d = mix(d, spill * (0.12 + 0.5 * gas * gas), 0.75 * ends);
        }
        if (m.shows == DOOR) d += prism(u) * 0.5;
        c = mix(c, d, inside);
    }
    // Our own streaks begin in the hue of the light they fly through and turn through its neighbours towards the other
    // world. There they come from the other side and arrive. Behind the door nothing moves before the beat.
    float turned = m.shows == DOOR ? clamp(dot(cross(float3(0.57735), tint(from)), tint(to)) * 3, -1.0, 1.0) : 0;
    float3 own_hue = tint(c + 0.03 * f.colours[2].rgb), now = mix(hue(own_hue, turned * m.turn), hue(own_hue, turned * m.back), inside);
    if (m.lines > 0.001) c += now * streaks(polar, m, px) * m.lines * 1.5 * smoothstep(0.05, 0.3, length(q)) * (m.shows == DOOR ? mix(1.0, m.speed, inside) : 1);
    if (m.motes > 0.001) c += mix(now, tint(f.colours[3].rgb), 0.35) * motes(around(q + f.eye.xy * 0.3), m, 0, px, f) * m.motes * 2.6;
    return float4(c, 1);
}

/// The aura turns last. Light runs along the body, from the feet to the fingertips: it draws the old one in to the
/// skin, and behind it the new one opens. On landing it runs down and out through the feet.
float4 aura(Quad in, constant Frame &f, int kind, float x, Moment m, texture2d<float> a, texture2d<float> b, texture2d<float> noise, texture2d<float> outline) {
    float3 o = nearest(in.uv, outline); float2 scale = float2(1 / f.view.x, -1);
    float d = max(0.0, o.x), breath = 1;
    // It holds its breath too, close to the skin, and lets it out on the beat.
    if (kind == PASSAGE) breath = 1 - 0.18 * ease(x / 0.16) + 1.6 * ease((x - 0.12) / 0.22) * (1 - ease((x - BEAT) / 0.12));
    float t = 0;   // 0 still the old one, 1 all new
    {
        float up = (in.p.y - min(f.feet.y, f.feet.w) + 0.03) / max(0.2, f.dancer.z) + 0.10 * (noise.sample(smooth_repeat, in.p * 1.3 + 0.2, level(0)).r - 0.5);
        float run = kind == PASSAGE ? (x - 0.46) / 0.40 : kind == LIFT_OFF ? (x - 0.08) / 0.50 : (x - 0.25) / 0.50;
        t = saturate((mix(-0.35, 1.7, ease(run)) - (kind == LANDING ? 1.35 - up : up)) / 0.4 + 0.5);
    }
    float before = 0, after = 0; float4 c = 0;
    auto look = [&](texture2d<float> world, float k) {
        if (o.x <= 0 || o.x > 8 || abs(k - 1) < 0.004) return world.sample(clear, in.uv, level(0));
        float2 uv = in.uv + o.yz * (k - 1) * scale;
        // Between the legs the way out ends at the other leg. What would come from there stays away.
        float free = k > 1 ? smoothstep(0.55, 0.9, (nearest(uv, outline).x + 0.003) / (k * d + 0.003)) : 1;
        return world.sample(clear, uv, level(0)) * free;
    };
    float turned = o.x < 0 ? smoothstep(0.25, 0.75, t) : smoothstep(0.42, 0.58, t);
    before = 1 - turned; after = turned;
    float4 old = 0, new_ = 0;
    if (before > 0 && kind != LIFT_OFF) old = look(a, mix(breath, 6.0, pow(saturate(t * 2), 3.0)));
    if (after > 0 && kind != LANDING) new_ = look(b, 1 + 5 * pow(saturate(2 - t * 2), 3.0));
    c = old * before + new_ * after;
    // The runner itself.
    float lit = exp(-pow((t - 0.5) * 4.5, 2.0)) * step(0.001, t) * step(t, 0.999) * f.dancer.w;
    if (lit > 0.01) {
        float3 hue = tint(tint(old.rgb) * before + tint(new_.rgb) * after + 0.2 * f.colours[3].rgb);
        c.rgb += hue * lit * (2.2 * exp(-abs(o.x) / 0.0035) + 0.7 * exp(-abs(o.x) / 0.018));
    }
    return c;
}

float4 front(Quad in, constant Frame &f, int kind, float x, Moment m, texture2d<float> a, texture2d<float> b, texture2d<float> noise, texture2d<float> outline) {
    float2 q = in.p - m.centre, scale = float2(1 / f.view.x, -1), middle = 0.5 + m.centre * scale;
    float j = grain(in.position.xy); int n = f.view.w > 0.6 ? 12 : 5;
    float feather = 0.02 + 0.05 * m.speed, s = m.shows == NEW ? -9 : m.shows == OLD ? 9 : door(in.p, m, f, outline, 4).x, inside = smoothstep(feather, -feather, s);
    float4 c = 0;
    if (inside < 1) c = smear(a, middle, q / (m.zoom * m.zoom) * scale, 0, m.tail, m.tail, 0, n, j) * (1 - 0.6 * m.breath * float4(1, 1, 1, 0));
    if (inside > 0) c = mix(c, smear(b, middle, q * (1 + m.away * m.away) * scale, 0, -0.5 * m.wake, -0.5 * m.wake, 0, n, j) * (m.shows == DOOR ? mix(smoothstep(0.0, 0.02, nearest(in.uv, outline).x), 1.0, m.speed) : 1), inside);
    if (kind == LIFT_OFF) c *= smoothstep(0.35, 0.7, x);
    if (kind == LANDING) c *= 1 - smoothstep(0.3, 0.6, x);
    // The nearest of the floating lights are in front of them.
    if (m.motes > 0.001) c.rgb += tint(f.colours[3].rgb) * motes(around(q + f.eye.xy * 0.9), m, 2.2, 2 * f.view.y, f) * m.motes * 0.9 * smoothstep(0.55, 0.95, length(in.p - f.juju.xy) / max(0.01, f.juju.z)) * smoothstep(0.0, 0.03, nearest(in.uv, outline).x);
    // A few wide, soft ones right in front of the lens, clear of the body.
    if (m.near > 0.001) {
        float r = max(1e-3, length(q)), g = (atan2(q.y, q.x) / (2 * M_PI_F) + 0.5) * 17, id = floor(g); float3 h = hash23(float2(id + 7, 31 + floor(f.time.w * 97)));
        float off = (fract(g) - 0.5 - (h.x - 0.5) * 0.5) / 17 * 2 * M_PI_F * r, w = 0.016 * r * (0.5 + h.y), phase = fract(log(r) * 0.4 - m.run * (0.9 + 0.6 * h.y) + h.x * 5);
        float light = exp(-off * off / (w * w)) * pow(saturate((phase - 0.45) / 0.5), 2.0) * smoothstep(1.0, 0.94, phase) * step(h.z, 0.55) * smoothstep(0.02, 0.14, nearest(in.uv, outline).x);
        light *= smoothstep(0.55, 0.95, length(in.p - f.juju.xy) / max(0.01, f.juju.z));   // and of Juju
        c.rgb += mix(f.colours[2].rgb, f.colours[3].rgb, h.y) * light * m.near * 0.55;
    }
    return c;
}

} }

/// how: x how far, 0…1   y the layer: 0 back, 1 aura, 2 front   z the flight: 0 passage, 1 lift-off (shows b), 3 landing (shows a)
///      w 1 for Reduce Motion
fragment float4 change(space::Quad in [[stage_in]], constant space::Frame &f [[buffer(0)]], constant float4 &how [[buffer(1)]],
                       texture2d<float> a [[texture(0)]], texture2d<float> b [[texture(1)]], texture2d<float> noise [[texture(2)]], texture2d<float> outline [[texture(3)]]) {
    using namespace space;
    int kind = int(how.z + 0.5); if (kind != flight::LIFT_OFF && kind != flight::LANDING) kind = flight::PASSAGE;
    float x = saturate(how.x);
    flight::Moment m = how.w > 0.5 ? flight::still(kind, x, f) : kind == flight::LIFT_OFF ? flight::lift(x, f) : kind == flight::LANDING ? flight::land(x, f) : flight::passage(x, f);
    if (how.y < 0.5) return flight::back(in, f, m, a, b, noise, outline);
    if (how.y < 1.5) return flight::aura(in, f, kind, x, m, a, b, noise, outline);
    return flight::front(in, f, kind, x, m, a, b, noise, outline);
}
