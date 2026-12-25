// Puts the picture together: the room, the world behind the dancer, what hugs the body, the dancer, and what flies past.
// The stage belongs to one agent. Worlds never change it.
#include "Space.h"

namespace space {

struct Finish { float4 size; float4 grade; };  // size: width, height of the view in pixels, aspect of the camera's picture, headroom of the screen (0 and 1 are the same).   grade: exposure, saturation, bloom, grain

vertex Quad quad(uint id [[vertex_id]], constant Frame &f [[buffer(0)]]) {
    float2 uv = float2(id & 1, id >> 1);
    Quad out;
    out.position = float4(uv * 2 - 1, 0, 1);
    out.uv = float2(uv.x, 1 - uv.y);
    out.p = (uv - 0.5) * float2(f.view.x, 1);
    return out;
}

constexpr sampler edge(coord::normalized, address::clamp_to_edge, filter::linear);

// MARK: - Colour

/// room is how much brighter than white the screen can be: 1 is an ordinary picture, 2 lets the brightest lights go up to twice as bright.
inline float3 to_screen(float3 c, float room = 1) {
    // What's dark keeps its colour and only gets a little deeper. What's bright stays pure on its way to white.
    float low = min(c.r, min(c.g, c.b)); c -= 0.3 * (low < 0.08 ? low - 6.25 * low * low : 0.04);
    float peak = max(1e-5, max(c.r, max(c.g, c.b))), soft = peak / (peak + 0.005);
    c *= soft; peak *= soft;
    if (peak > 0.76) { float d = room - 0.76, top = room - d * d / (peak + d - 0.76); c *= top / peak; c = mix(c, float3(top), 1 - 1 / (0.12 / room * (peak - top) + 1)); }
    return clamp(c, 0.0, room);
}
// sRGB without powers, closer to the real curve than one step of an 8-bit picture.
inline float3 to_linear(float3 c) { return max(c / 12.92, c * (c * (c * 0.305306011 + 0.682171111) + 0.012522878)); }
inline float3 to_srgb(float3 c) { float3 a = sqrt(max(c, 0.0)), b = sqrt(a), d = sqrt(b); return mix(c * 12.92, 0.585122381 * a + 0.783140355 * b - 0.368262736 * d, step(0.0031308, c)); }

/// From the view to the camera's picture, which fills it and may lose its sides.
inline float2 in_room(float2 uv, float view, float room) {
    float2 q = uv - 0.5;
    if (room > view) q.x *= view / room; else q.y *= room / view;
    return q + 0.5;
}

// MARK: - Everybody

/// 1 on somebody's face, 0 away from all of them. Between `outer` and `inner`, in radii of a head.
inline float on_face(float2 p, constant Frame &f, float outer, float inner) {
    float most = f.dancer.w * smoothstep(outer, inner, length((p - f.head.xy) / max(0.01, f.head.z * float2(0.85, 1.1))));
    int all = min(4, int(f.people.x + 0.5));
    for (int i = 1; i < all; i++) most = max(most, f.heads[i].w * smoothstep(outer, inner, length((p - f.heads[i].xy) / max(0.01, f.heads[i].z * float2(0.85, 1.1)))));
    return most;
}

// MARK: - Mending the cut-out

inline float near_line(float2 p, float2 a, float2 b) { float2 v = b - a, o = p - a; return length(o - v * saturate(dot(o, v) / max(1e-6, dot(v, v)))); }

/// Vision loses fast and spread hands, thins out moving forearms and looks through eyes. The joints know where they are, so this puts them back:
/// around a hand every pixel is a mix of what's behind it and of skin, and the face in the same picture says what skin looks like.
/// The result takes the place of the cut-out in every pass after this one. how.z is the shape of the camera's picture, as in Finish.size.
kernel void mend(texture2d<float> room [[texture(0)]], texture2d<float> matte [[texture(1)]], texture2d<float, access::write> out [[texture(2)]],
                 constant Frame &f [[buffer(0)]], constant float4 &how [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    float2 uv = (float2(id) + 0.5) / float2(out.get_width(), out.get_height()); float m = matte.sample(edge, uv).r;
    float k = how.z > f.view.x ? 1 : f.view.x / how.z;  // how many heights of the view the camera's picture is high
    auto in_view = [&](float2 q) { return float2((q.x - 0.5) * how.z, 0.5 - q.y) * k; };
    auto in_picture = [&](float2 q) { return float2(q.x / k / how.z + 0.5, 0.5 - q.y / k); };
    float2 p = in_view(uv);
    int all = clamp(int(f.people.x + 0.5), 1, 4);
    for (int who = 0; who < all; who++) {
        // The one Juju dances with is known best. Of the others the head, the feet and the hands are.
        float4 head = who == 0 ? f.head : f.heads[who], step_at = who == 0 ? f.feet : f.steps[who]; float here = who == 0 ? f.dancer.w : head.w;
        float2 feet = (step_at.xy + step_at.zw) * 0.5, middle = who == 0 ? f.dancer.xy : mix(head.xy, feet, 0.30); float tall = who == 0 ? f.dancer.z : max(0.1, (head.y - feet.y) * 1.10);
        if (here < 0.05 || tall <= 0.1) continue;
        // Nobody is see-through, neither in the face nor from the neck to the hips.
        float solid = step(0.5, matte.sample(edge, in_picture(middle)).r), spine = near_line(p, head.xy, middle) / tall;
        m = max(m, smoothstep(0.62, 0.40, length((p - head.xy + float2(0, head.z * 0.18)) / max(0.01, head.z * float2(0.85, 1.1)))) * here * solid);
        m = max(m, max(smoothstep(0.12, 0.45, m) * smoothstep(0.075, 0.050, spine), smoothstep(0.030, 0.016, spine) * solid) * here);
        // Legs neither. For single pictures Vision sees one of them only faintly.
        float2 hip = mix(head.xy, feet, 0.48); float leg = min(near_line(p, hip, step_at.xy), near_line(p, hip, step_at.zw)) / tall;
        m = max(m, smoothstep(0.05, 0.28, m) * smoothstep(0.125, 0.085, leg) * here);
        for (int i = who * 2; i < who * 2 + 2; i++) {
            float4 last = f.trail[i * 16]; if (last.z < 0) continue;
            float2 hand = last.xy, on = who == 0 ? hand - f.hands[i].xy : normalize(hand - mix(head.xy, middle, 0.55) + 1e-4) * tall * 0.045, wrist = hand - on, elbow = wrist - on / 0.28;
            float arm = near_line(p, elbow, wrist + on * 0.15) / tall, palm = near_line(p, wrist + on * 0.2, hand + on * 1.1) / tall;
            bool isHand = palm < arm + 0.004;
            if (min(arm, palm) > 0.062 || (who > 0 && !isHand)) continue;
            float3 c = room.sample(edge, uv).rgb;
            if (f.view.z > 0.35) {  // in the dark, noise would look like cloth
                float2 grain = 1.4 / float2(out.get_width(), out.get_height());
                for (int j = 0; j < 8; j++) { float turn = j * 0.7854; c += room.sample(edge, uv + float2(cos(turn), sin(turn)) * grain * (j & 1 ? 1.0 : 0.55)).rgb; } c /= 9;
            }
            // The colour of the sleeve is on the line from elbow to wrist. The colour of skin is in the face.
            float4 own = 1e-4;
            for (int j = 0; j < 5; j++) {
                float2 q = isHand ? head.xy + head.z * float2((j % 3 - 1) * 0.30, -0.12 - 0.25 * (j / 3)) : elbow + (wrist - elbow) * (0.12 + 0.19 * j), u = in_picture(q);
                own += float4(room.sample(edge, u).rgb, 1) * (isHand ? smoothstep(0.4, 0.9, matte.sample(edge, u).r) : 1.0);
            }
            // What's behind, from places around it that aren't the dancer. The nearest ones count most.
            float4 behind = 0; float spread = 0; float2 centre = hand + on * 0.4, across = normalize(float2(-on.y, on.x) + 1e-5);
            for (int j = 0; j < 10; j++) {
                float turn = j * 0.6283; float2 q = isHand ? centre + float2(cos(turn), sin(turn)) * tall * 0.092 : elbow - on * 0.2 + (wrist - elbow) * (j / 2) * 0.27 + across * tall * (j & 1 ? 0.066 : -0.066), u = in_picture(q), d = q - p;
                float3 r = room.sample(edge, u).rgb; float w = (1 - smoothstep(0.1, 0.4, matte.sample(edge, u).r)) / (dot(d, d) + 1e-5);
                behind += float4(r, 1) * w; spread += dot(r, r) * w;
            }
            float reach = isHand ? smoothstep(0.062, 0.044, palm) : smoothstep(0.052, 0.036, arm), known = here * reach;
            if (own.w < 0.5 || behind.w < 1) continue;
            own.rgb /= own.w; behind.rgb /= behind.w; spread = sqrt(max(0.0, spread / behind.w - dot(behind.rgb, behind.rgb)));
            // Everything in shares of the brightness here, so a dark room works like a bright one.
            float level = 1 / max(0.06, max(dot(own.rgb, float3(0.333)), dot(behind.rgb, float3(0.333))));
            float3 way = (own.rgb - behind.rgb) * level, off = (c - behind.rgb) * level; float apart = dot(way, way), share = saturate(dot(off, way) / max(1e-4, apart)); off -= way * share;
            float clear = isHand ? smoothstep(0.07, 0.20, apart) : smoothstep(0.008, 0.06, apart);
            // In front of an even wall there's a better question than what looks like skin: what doesn't look like the wall? Pale fingers pass, too.
            float even = isHand ? smoothstep(0.075, 0.045, spread * level) : 0, unlike = 0;
            if (even > 0) {
                float2 tap = 0.7 / float2(out.get_width(), out.get_height()); float3 mean = c; for (int j = 0; j < 4; j++) mean += room.sample(edge, uv + tap * float2(j & 1 ? 1 : -1, j & 2 ? 1 : -1)).rgb; mean /= 5;
                unlike = smoothstep(0.022 + 0.8 * spread * level, 0.052 + 1.1 * spread * level, length(mean - behind.rgb) * level);
            }
            // Has Vision lost the whole hand? If not, fingers have to hang on what it found, or a flower pot becomes a hand.
            float lost = 1 - smoothstep(0.25, 0.6, matte.sample(edge, in_picture(mix(wrist, hand, 0.6))).r);
            float2 back = normalize(wrist - p + 1e-5) * tall; float hangs = max(matte.sample(edge, in_picture(p + back * 0.020)).r, matte.sample(edge, in_picture(p + back * 0.040)).r);
            if (isHand) known *= max(lost, smoothstep(0.15, 0.5, hangs));
            m = max(m, smoothstep(0.16, 0.62, share) * exp(-dot(off, off) * (isHand ? 34 : 7)) * clear * known);
            // Skin like the wall behind it: nobody can tell where the fingers are, but a soft hand is better than none.
            m = max(m, unlike * even * here * smoothstep(0.066, 0.050, palm) * max(lost, smoothstep(0.15, 0.5, hangs)));
            if (isHand) m = max(m, (1 - even) * lost * 0.9 * smoothstep(0.029, 0.011, near_line(p, wrist - on * 0.9, hand + on * 0.15) / tall) * (1 - clear) * here);
        }
    }
    out.write(float4(m), id);
}

// MARK: - The outline, by jumping floods

// Two numbers per pixel are enough while it floods (rg32Float): the nearest place on the outline, with 16 added to x inside the dancer.
inline float2 place(float2 s) { return float2(s.x > 4 ? s.x - 16 : s.x, s.y); }

kernel void outline_seed(texture2d<float> matte [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], constant float4 &shape [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float2 size = float2(out.get_width(), out.get_height()), px = 1 / size;
    float2 uv = (float2(id) + 0.5) / size;
    auto look = [&](float2 o) { return matte.sample(edge, in_room(uv + o * px, shape.x, shape.y)).r; };
    auto at = [&](float2 o) { return (look(o + float2(0.9, 0.3)) + look(o + float2(-0.3, 0.9)) + look(o + float2(-0.9, -0.3)) + look(o + float2(0.3, -0.9))) * 0.25; };
    float m = at(0), r = at(float2(1, 0)), l = at(float2(-1, 0)), u = at(float2(0, 1)), d = at(float2(0, -1));
    bool isEdge = m >= 0.5 ? min(min(r, l), min(u, d)) < 0.5 : max(max(r, l), max(u, d)) >= 0.5;
    // The edge runs between the pixels, where the cut-out is one half.
    float2 slope = float2(r - l, u - d) * 0.5, step = slope * (0.5 - m) / max(1e-3, dot(slope, slope));
    float2 s = isEdge ? uv + clamp(step, -0.75, 0.75) * px : float2(-9);
    out.write(float4(s.x + (m >= 0.5 ? 16 : 0), s.y, 0, 0), id);
}
kernel void outline_jump(texture2d<float> in [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], constant float4 &shape [[buffer(0)]], constant int &stride [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    int2 size = int2(in.get_width(), in.get_height());
    float2 uv = (float2(id) + 0.5) / float2(size), scale = float2(shape.x, 1), own = in.read(id).xy, best = place(own); 
    float2 v = (best - uv) * scale; float least = dot(v, v);
    for (int i = 0; i < 9; i++) {
        if (i == 4) continue;
        float2 s = place(in.read(uint2(clamp(int2(id) + int2(i % 3 - 1, i / 3 - 1) * stride, int2(0), size - 1))).xy); v = (s - uv) * scale;
        float d = dot(v, v);
        if (d < least) { least = d; best = s; }
    }
    out.write(float4(best.x + (own.x > 4 ? 16 : 0), best.y, 0, 0), id);
}
/// x distance in heights, negative inside. yz the way from the nearest place on the outline to here.
kernel void outline_end(texture2d<float> in [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], texture2d<float> matte [[texture(2)]], constant float4 &shape [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float2 size = float2(in.get_width(), in.get_height()), px = 1 / size, uv = (float2(id) + 0.5) * px, raw = in.read(id).xy, s = place(raw);
    bool inside = raw.x > 4;
    float2 way = (uv - s) * float2(shape.x, -1);
    if (s.x > -1 && !is_null_texture(matte)) {
        // The outline is a line, not a row of dots: what's sideways to it doesn't count up to the next dot.
        auto at = [&](float2 o) { return matte.sample(edge, in_room(s + o * px, shape.x, shape.y)).r; };
        float2 n = float2(at(float2(1.5, 0)) - at(float2(-1.5, 0)), at(float2(0, -1.5)) - at(float2(0, 1.5))); n /= max(1e-4, length(n));
        float2 along = float2(-n.y, n.x); float t = dot(way, along), reach = 0.7 * px.y;
        way -= along * clamp(t, -reach, reach);
    }
    float d = s.x < -1 ? 9 : length(way);
    out.write(float4(inside ? -d : d, way, 0), id);
}

// MARK: - A finer cut-out

/// Vision's cut-out is small and soft. Around every pixel this finds the mix of red, green and blue that tells the dancer from the
/// room there (a guided filter), so `finish` can redraw the edge as sharp as the camera saw it, hair and fingers included.
/// It also remembers the colour of the dancer and of the room on both sides, to take the old room out of half-covered pixels.
kernel void refine(texture2d<float> room [[texture(0)]], texture2d<float> matte [[texture(1)]], texture2d<float, access::write> fit [[texture(2)]],
                   texture2d<float, access::write> own [[texture(3)]], texture2d<float, access::write> old [[texture(4)]], uint2 id [[thread_position_in_grid]]) {
    float2 size = float2(fit.get_width(), fit.get_height()), uv = (float2(id) + 0.5) / size, px = 1.05 / size;
    // Most of the picture is nowhere near an edge.
    float4 round = float4(matte.sample(edge, uv + px * float2(-2, -2)).r, matte.sample(edge, uv + px * float2(2, -2)).r, matte.sample(edge, uv + px * float2(-2, 2)).r, matte.sample(edge, uv + px * float2(2, 2)).r);
    float here = matte.sample(edge, uv).r, low = min(here, min(min(round.x, round.y), min(round.z, round.w))), high = max(here, max(max(round.x, round.y), max(round.z, round.w)));
    if (high < 0.02 || low > 0.985) {
        float3 plain = 0; for (int i = 0; i < 4; i++) plain += room.sample(edge, uv + px * float2(i & 1 ? 1 : -1, i & 2 ? 1 : -1)).rgb * 0.25; plain = to_linear(plain);
        fit.write(float4(0, 0, 0, here), id); own.write(float4(plain, 1), id); old.write(float4(plain, 1), id); return;
    }
    float3 c[25], mean = 0; float m[25], share = 0; float4 inside = 0, outside = 0;
    for (int i = 0; i < 25; i++) {
        float2 at = uv + float2(i % 5 - 2, i / 5 - 2) * px;
        c[i] = room.sample(edge, at).rgb; m[i] = matte.sample(edge, at).r;
        mean += c[i]; share += m[i];
        float a = smoothstep(0.55, 1.0, m[i]) + 1e-4, b = smoothstep(0.45, 0.0, m[i]) + 1e-4; float3 light = to_linear(c[i]);
        inside += float4(light, 1) * a; outside += float4(light, 1) * b;
    }
    mean /= 25; share /= 25;
    // Covariance of the colours, and of colour and cut-out.
    float3 rr = 0, gb = 0, with = 0;  // rr: rr gg bb   gb: rg rb gb
    for (int i = 0; i < 25; i++) { float3 d = c[i] - mean; rr += d * d; gb += d.xxy * d.yzz; with += d * (m[i] - share); }
    rr = rr / 25 + 0.0006; gb /= 25; with /= 25;
    float3 a = float3(rr.y * rr.z - gb.z * gb.z, gb.y * gb.z - gb.x * rr.z, gb.x * gb.z - gb.y * rr.y);
    float whole = dot(a, float3(rr.x, gb.x, gb.y));
    float3 k = float3(dot(a, with), dot(float3(a.y, rr.x * rr.z - gb.y * gb.y, gb.x * gb.y - rr.x * gb.z), with), dot(float3(a.z, gb.x * gb.y - rr.x * gb.z, rr.x * rr.y - gb.x * gb.x), with)) / max(1e-12, whole);
    fit.write(float4(k, share - dot(k, mean)), id);
    own.write(float4(inside.rgb / inside.w, saturate(inside.w)), id);
    old.write(float4(outside.rgb / outside.w, saturate(outside.w)), id);
}

// MARK: - The light of the world

/// The world and the aura, a thirty-second as large and very soft: what the dancer's edges reflect. No line of the world survives this.
kernel void light_wide(texture2d<float> back [[texture(0)]], texture2d<float> aura [[texture(1)]], texture2d<float, access::write> out [[texture(2)]], uint2 id [[thread_position_in_grid]]) {
    float2 uv = (float2(id) + 0.5) / float2(out.get_width(), out.get_height()), px = 6 / float2(back.get_width(), back.get_height()); float4 sum = 0;
    for (int y = 0; y < 5; y++) for (int x = 0; x < 5; x++) { float2 at = uv + (float2(x, y) - 2) * px; float4 h = aura.sample(edge, at); sum += min(float4(back.sample(edge, at).rgb * (1 - h.a) + h.rgb, h.a), 8.0); }
    out.write(sum / 25, id);
}

/// How much a tilted place catches of a large soft lamp: quickly more at first, then hardly any more.
inline float2 leaning(float2 n) { return n / (0.35 + length(n)); }

/// Where the light comes from. Eight pixels:
///   0  xyz the way to the brightest part of the world, seen from the dancer   w how clearly it comes from one side, 0…1
///   1  rgb its colour, brightest channel 1    w how bright it is
///   2  rgb the colour of all the rest          w how bright the world is
///   3  rgb the light of the old room           w its brightness
///   4  xyz the way to the second light, from the other side       w how clearly
///   5  rgb its colour, another hue than the first                   w how bright it is
///   6  rgb the light that comes up from the floor                  w how bright it is
///   7  xy how much the old room's lamp lights the body from the right and from above, to be taken out again      w 1 if that's known
/// One group of 16 x 32 threads, each looks at one place. Twice: the second light needs to know the first.
[[max_total_threads_per_threadgroup(512)]]
kernel void light_lamp(texture2d<float> wide [[texture(0)]], texture2d<float> room [[texture(1)]], texture2d<float, access::write> out [[texture(2)]],
                       texture2d<float> own [[texture(3)]], texture2d<float> relief [[texture(4)]], texture2d<float> last [[texture(5)]], constant Frame &f [[buffer(0)]], constant float4 &how [[buffer(1)]],
                       threadgroup float4 *sums [[threadgroup(0)]], uint2 id [[thread_position_in_threadgroup]], uint group [[simdgroup_index_in_threadgroup]], uint groups [[simdgroups_per_threadgroup]], uint lane [[thread_index_in_simdgroup]]) {
    const float3 eye = float3(0.2126, 0.7152, 0.0722);
    // Lamps have weight: they swing over in a third of a second, change colour a little faster, and flare up at once. The old room's lamp hardly moves.
    auto put = [&](float4 v, uint i) {
        if (!is_null_texture(last) && how.z > 0) {
            float4 was = last.read(uint2(i, 0)); float dt = how.z; bool way = i == 0 || i == 4;
            float k = 1 - exp(-dt / (way ? 0.30 : i == 7 ? 0.8 : 0.16)), up = 1 - exp(-dt / (v.w > was.w ? 0.04 : 0.25));
            v = float4(mix(was.xyz, v.xyz, k), mix(was.w, v.w, way || i == 7 ? k : up));
            if (way) v.xyz = normalize(v.xyz + float3(0, 0, 1e-3));
        }
        out.write(v, uint2(i, 0));
    };
    float2 uv = (float2(id) + 0.5) / float2(16, 32); float4 c = wide.sample(edge, uv);
    float3 light = c.rgb / (1 + 0.12 * max(c.r, max(c.g, c.b))); float bright = dot(light, eye), free = 1 - 0.85 * c.a;
    float3 to = normalize(float3((uv.x - 0.5) * f.view.x - f.dancer.x, 0.5 - uv.y - f.dancer.y - 0.06, 0.30));
    auto hue = [](float3 c) { c -= min(c.r, min(c.g, c.b)) * 0.8; return c / max(1e-4, length(c)); };
    // What hugs the body shines from everywhere, so it says little about the way.
    float w = bright * bright * free;
    float4 all = simd_sum(float4(light, 1)), key = simd_sum(float4(light, 1) * w), way = simd_sum(float4(to * w, 0)), old = simd_sum(float4(to_linear(room.sample(edge, uv).rgb), 1)), low = simd_sum(float4(light, 1) * smoothstep(0.62, 0.85, uv.y));
    if (lane == 0) { sums[group * 5] = all; sums[group * 5 + 1] = key; sums[group * 5 + 2] = way; sums[group * 5 + 3] = old; sums[group * 5 + 4] = low; }
    threadgroup_barrier(mem_flags::mem_threadgroup);
    bool first = id.x == 0 && id.y == 0;
    if (first) {
        all = key = way = old = low = 0;
        for (uint i = 0; i < groups; i++) { all += sums[i * 5]; key += sums[i * 5 + 1]; way += sums[i * 5 + 2]; old += sums[i * 5 + 3]; low += sums[i * 5 + 4]; }
        all.rgb /= all.w; old.rgb /= old.w; low.rgb /= max(1e-5, low.w); way.xyz /= max(1e-5, key.w); key.rgb /= max(1e-5, key.w);
        // All of the light together always seems to come from the middle. A lamp comes from a side, and swings over softly when the light crosses the body.
        float lateral = way.x / (abs(way.x) + 0.05), clear = saturate(length(way.xy) * 1.8);
        way.xyz = float3(lateral, clamp(way.y * 1.4 + 0.30, -0.15, 1.0), 0.42);
        auto pack = [&](float3 c) { return float4(c / max(1e-4, max(c.r, max(c.g, c.b))), dot(c, eye)); };
        put(float4(normalize(way.xyz), clear), 0);
        put(pack(key.rgb), 1); put(pack(all.rgb), 2); put(pack(old.rgb), 3); put(pack(low.rgb), 6);
        sums[0] = float4(way.xy / max(0.05, length(way.xy)), 0, 0); sums[1] = float4(key.rgb, 1);
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);
    // The second light: what's bright on the other side and has another hue.
    float2 there = sums[0].xy; float3 one = sums[1].rgb;
    threadgroup_barrier(mem_flags::mem_threadgroup);
    float away = 0.5 - 0.5 * dot(to.xy / max(0.05, length(to.xy)), there), other = length(hue(light) - hue(one));
    w = bright * (0.08 + away * away) * (0.04 + other * other) * (0.35 + 0.65 * free);
    float4 rest = simd_sum(float4(light, 1) * w), side = simd_sum(float4(to * w, 0));
    if (lane == 0) { sums[group * 3] = rest; sums[group * 3 + 1] = side; }
    // The old lamp: on one body part in one piece of cloth, how much brighter is what faces right than what faces left? Two places close together at a time.
    float4 lean = 0;
    if (!is_null_texture(own) && !is_null_texture(relief)) {
        float2 size = float2(relief.get_width(), relief.get_height()), d = 1.5 / size, at = float2(f.dancer.x / f.view.x + 0.5, 0.5 - f.dancer.y) + (uv - float2(0.5, 0.45)) * float2(0.62 / f.view.x, 1.0) * f.dancer.z;
        auto look = [&](float2 q) {
            float2 n = float2(relief.sample(edge, q - float2(d.x, 0)).a - relief.sample(edge, q + float2(d.x, 0)).a, relief.sample(edge, q + float2(0, d.y)).a - relief.sample(edge, q - float2(0, d.y)).a) * 3.4 * relief.get_width() * f.view.y * 4 / f.view.x;
            float4 c = own.sample(edge, in_room(q, f.view.x, how.y));
            n /= sqrt(1 + dot(n, n));
            return float4(leaning(n), log(max(0.004, dot(c.rgb, eye))), smoothstep(2.6, 3.6, relief.sample(edge, q).a));
        };
        float gap = 0.030; float4 a = look(at - float2(gap / f.view.x, 0) * 0.5), b = look(at + float2(gap / f.view.x, 0) * 0.5), e = look(at + float2(0, gap) * 0.5), g = look(at - float2(0, gap) * 0.5);
        // A jump in brightness is another cloth, not light.
        float2 rise = float2(b.z - a.z, g.z - e.z), tilt = float2(b.x - a.x, g.y - e.y), sure = float2(a.w * b.w, e.w * g.w) * exp(-rise * rise * 2);
        lean = float4(rise * tilt, tilt * tilt) * sure.xyxy;
    }
    lean = simd_sum(lean);
    if (lane == 0) sums[group * 3 + 2] = lean;
    threadgroup_barrier(mem_flags::mem_threadgroup);
    if (!first) return;
    lean = 0; rest = side = 0; for (uint i = 0; i < groups; i++) { rest += sums[i * 3]; side += sums[i * 3 + 1]; lean += sums[i * 3 + 2]; }
    put(float4(clamp(1.2 * lean.x / (lean.z + 0.004), -1.2, 1.2), clamp(lean.y / (lean.w + 0.02), -0.6, 0.6), 0, 1), 7);
    rest.rgb /= max(1e-6, rest.w); side.xyz /= max(1e-6, rest.w);
    // A world in one hue: take the colour of its own five that differs most.
    float most = 0; float3 pick = f.colours[2].rgb;
    for (int i = 1; i < 5; i++) { float d = length(hue(f.colours[i].rgb) - hue(one)) * (0.3 + length(f.colours[i].rgb - dot(f.colours[i].rgb, eye))); if (d > most) { most = d; pick = f.colours[i].rgb; } }
    // Even those are all alike? Then a third of the way round the wheel, towards violet and rose, which is kind to every skin.
    float3 lab = to_lab(one / max(1e-3, max(one.r, max(one.g, one.b)))); float at0 = atan2(lab.z, lab.y), turned = at0 + (sin(at0 + 0.52) > 0 ? -1.9 : 1.9);
    pick = mix(max(0.0, from_lab(float3(0.68, cos(turned) * 0.19, sin(turned) * 0.19))), pick, smoothstep(0.30, 0.55, most));
    pick /= max(1e-3, max(pick.r, max(pick.g, pick.b)));
    float strength = dot(rest.rgb, eye); float3 colour = rest.rgb / max(1e-4, max(rest.r, max(rest.g, rest.b)));
    colour = mix(pick, colour, smoothstep(0.15, 0.55, length(hue(colour) - hue(one))));
    // Always from the other side than the first, and hardly ever from below, which makes faces scary.
    float over = there.x / (abs(there.x) + 0.25) * 1.25;
    put(float4(normalize(float3(-over, clamp(side.y * 0.5 + 0.12, -0.12, 0.5), 0.20)), saturate(length(side.xy))), 4);
    put(float4(colour, max(strength, 0.15)), 5);
}

// MARK: - Bloom

/// The first step: what's bright in the world and the aura, a quarter as large. how.x is where bright begins, how.y Finish.size.z.
/// The cut-out comes along in alpha, so in the end the alpha is the dancer blurred at every size, which looks like the relief of a body.
kernel void bloom_first(texture2d<float> back [[texture(0)]], texture2d<float> aura [[texture(1)]], texture2d<float> matte [[texture(2)]], texture2d<float, access::write> out [[texture(3)]], texture2d<float> front [[texture(4)]],
                        constant Frame &f [[buffer(0)]], constant float4 &how [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    float2 uv = (float2(id) + 0.5) / float2(out.get_width(), out.get_height()), px = 1 / float2(back.get_width(), back.get_height());
    float3 a = back.sample(edge, uv).rgb * 4, b = aura.sample(edge, uv).rgb * 4;
    for (int i = 0; i < 4; i++) { float2 at = uv + px * float2(i & 1 ? 1 : -1, i & 2 ? 1 : -1); a += back.sample(edge, at).rgb; b += aura.sample(edge, at).rgb; }
    a /= 8; b /= 8;
    // What flies past in front glows half as much.
    if (!is_null_texture(front)) { for (int i = 0; i < 4; i++) b += front.sample(edge, uv + px * float2(i & 1 ? 1 : -1, i & 2 ? 1 : -1)).rgb * 0.125; }
    // The halo is a little purer than the light itself, so it glows in its hue instead of going white.
    auto bright = [&](float3 c) { float top = max(c.r, max(c.g, c.b)); return max(0.0, mix(float3(top), c, 1.25)) * smoothstep(how.x, how.x + 0.9, top); };
    out.write(float4(bright(a) + bright(b), matte.sample(edge, in_room(uv, f.view.x, how.y)).r), id);
}
/// Half as large.
kernel void bloom_down(texture2d<float> in [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], uint2 id [[thread_position_in_grid]]) {
    float2 uv = (float2(id) + 0.5) / float2(out.get_width(), out.get_height()), px = 1 / float2(in.get_width(), in.get_height());
    float4 sum = in.sample(edge, uv) * 4;
    for (int i = 0; i < 4; i++) sum += in.sample(edge, uv + px * float2(i & 1 ? 1 : -1, i & 2 ? 1 : -1));
    out.write(sum / 8, id);
}
/// A level of its own, and everything smaller than it on top.
kernel void bloom_up(texture2d<float> own [[texture(0)]], texture2d<float> smaller [[texture(1)]], texture2d<float, access::write> out [[texture(2)]], uint2 id [[thread_position_in_grid]]) {
    float2 uv = (float2(id) + 0.5) / float2(out.get_width(), out.get_height()), px = 1 / float2(smaller.get_width(), smaller.get_height());
    float4 sum = 0;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) sum += smaller.sample(edge, uv + px * float2(x, y)) * (x == 0 ? 2 : 1) * (y == 0 ? 2 : 1);
    // Every step out it gets a little warmer, as light does in film. So halos end in rose and gold, and never look like fog.
    out.write(own.read(id) * float4(0.92, 0.92, 0.92, 1) + sum / 16 * float4(1.15, 1.04, 0.98, 1), id);
}

// The same as brushes, for a stage without compute.
/// Halves a picture. how.x keeps only what's brighter.
fragment float4 shrink(Quad in [[stage_in]], texture2d<float> source [[texture(0)]], constant float4 &how [[buffer(1)]]) {
    float2 px = 1 / float2(source.get_width(), source.get_height());
    float4 sum = source.sample(edge, in.uv) * 4;
    for (int i = 0; i < 4; i++) sum += source.sample(edge, in.uv + px * float2(i & 1 ? 1 : -1, i & 2 ? 1 : -1));
    sum /= 8;
    return how.x > 0 ? float4(sum.rgb * smoothstep(how.x, how.x + 0.9, max(sum.r, max(sum.g, sum.b))), 1) : sum;
}
fragment float4 grow(Quad in [[stage_in]], texture2d<float> source [[texture(0)]]) {
    float2 px = 1 / float2(source.get_width(), source.get_height());
    float4 sum = 0;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) sum += source.sample(edge, in.uv + px * float2(x, y)) * (x == 0 ? 2 : 1) * (y == 0 ? 2 : 1);
    return sum / 16;
}

// MARK: - Small helpers

/// Lays one layer over another. Both are premultiplied.
fragment float4 lay(Quad in [[stage_in]], texture2d<float> layer [[texture(0)]]) { return layer.sample(edge, in.uv); }

// MARK: - Everything together

/// The dancer on their own, for the echoes: colour times matte, linear, with the matte in alpha. how is Finish.size.
fragment float4 cutout(Quad in [[stage_in]], constant float4 &how [[buffer(1)]], constant Frame &f [[buffer(0)]], texture2d<float> room [[texture(0)]], texture2d<float> matte [[texture(1)]]) {
    float2 at = in_room(in.uv, f.view.x, how.z);
    float who = smoothstep(0.30, 0.78, matte.sample(edge, at).r);
    return float4(to_linear(room.sample(edge, at).rgb) * who, who);
}

// The room gives way: a dome of light closes from the ceiling and the walls down to the feet, and what it has passed turns to dust.

/// Seconds since the room began to give way, 0…1.9, read back from veil.x and its easing.
inline float since(constant Frame &f) { return 1.9 * saturate(0.5 - sin(asin(clamp(1 - 2 * f.veil.x, -1.0, 1.0)) / 3)); }

/// How large the dome is. It falls faster and faster, and hits the floor after 1.4 seconds.
inline float dome(constant Frame &f) { return 1.04 * (1 - pow(since(f) / 1.4, 1.8)); }
inline float2 floor_middle(constant Frame &f) { return mix(float2(0, f.veil.w), (f.feet.xy + f.feet.zw) * 0.5, f.dancer.w); }

/// How far the dome has passed this place, in heights. Below 0 the room still stands.
inline float gone(float2 p, float2 feet, float radius, constant Frame &f, texture2d<float> noise) {
    float2 q = (p - feet) * float2(1.15, p.y < feet.y ? 2.5 : 1); float r = length(q);
    float bend = noise.sample(smooth_repeat, p * 0.22 + f.time.w, level(0)).r - 0.5;
    return r + bend * 0.07 * smoothstep(0.05, 0.4, r) - radius;
}

/// Where the wind has carried what let go at this place: up, out and in slow curls. Smooth, so neighbours stay together like smoke.
inline float2 wind(float2 at, float age, float2 feet, constant Frame &f, texture2d<float> noise) {
    float4 n = noise.sample(smooth_repeat, at * 0.23 + float2(f.time.w, 0.3), level(0));
    return (normalize(at - feet + float2(0, 0.10)) * 0.10 + float2(0, 0.13) + float2(n.r - 0.5, n.g - 0.5) * 0.34) * age * age;
}

/// The room as dust. Each crumb lights up as the dome passes, cools down in the colour the room had there, shrinks, and a few end as stars.
inline float4 dust(float2 p, float2 feet, float radius, float cell, float reach, constant Frame &f, constant Finish &how, texture2d<float> room, texture2d<float> noise) {
    // Against the wind to where it came from.
    float2 from = p; float age = 0;
    for (int k = 0; k < 2; k++) { age = saturate(gone(from, feet, radius, f, noise) / reach); from = p - wind(from, age, feet, f, noise); }
    float at_angle = p.x / f.view.x + 0.35 * p.y;
    // The wind squeezes and stretches the space between them, but never the crumbs themselves.
    float2 a = dfdx(from), b = dfdy(from); float bent = a.x * b.y - a.y * b.x; bent = abs(bent) < 1e-9 ? 1e-9 : bent; float px = length(float2(length(dfdx(p)), length(dfdy(p)))) * 0.7071;
    if (age <= 0 || age >= 1) return 0;
    // White hot at the dome, then through the colours of the world as it cools.
    float3 early = mix(f.colours[4].rgb, shades(f, 0.66 - age * 0.35 + 0.25 * at_angle), smoothstep(0.0, 0.16, age)), late = shades(f, 0.40 - age * 0.55 + 0.25 * at_angle);
    float2 base = floor(from / cell - 0.5); float4 sum = 0;
    for (int k = 0; k < 4; k++) {
        float2 i = base + float2(k & 1, k >> 1); float3 h = hash23(i + 7.7); float own = hash21(i + 31.3);
        float2 at = (i + 0.5 + (h.xy - 0.5) * 0.7) * cell, o = from - at;
        float d = length(float2(o.x * b.y - o.y * b.x, a.x * o.y - a.y * o.x) / bent) * px;
        float star = step(0.88, own), life = saturate(age * mix(1.1 + 1.9 * h.z, 1.0, star));
        float size = cell * mix(mix(0.70, 0.26, h.x * smoothstep(0.0, 0.2, age)), 0.09 + 0.08 * star, smoothstep(0.0, 0.8, life));
        float3 c = to_linear(room.sample(edge, in_room(float2(at.x / f.view.x + 0.5, 0.5 - at.y), f.view.x, how.size.z)).rgb);
        float3 hot = mix(early, late, h.y * 0.8);
        float twinkle = 0.55 + 0.45 * sin(h.z * 60 + f.time.x * (5 + 6 * h.x));
        float3 light = c * (0.30 + 0.5 * h.y) * exp(-age * 7) + mix(hot, f.colours[4].rgb, 0.35 * star) * (exp(-age * 6.5) * (0.30 + 0.9 * h.x * h.x + 1.0 * dot(c, float3(0.33))) + star * smoothstep(0.08, 0.4, age) * twinkle * 2.8);
        float shape = smoothstep(size + px, size * 0.5, d) * (1 - smoothstep(0.6, 1.0, life));
        float halo = star * exp(-d * d / (cell * cell * 0.22)) * 0.30 * smoothstep(0.08, 0.4, age) * (1 - smoothstep(0.7, 1.0, age)) * twinkle;
        sum += float4(light * shape + hot * halo, shape * mix(0.95, 0.35, smoothstep(0.03, 0.35, age))) * (1 - sum.a);
    }
    return sum;
}

/// Everything soft about the reveal: the dust, the skin of the bubble, its bright edge and the ring on the floor. how is Finish.
inline float4 bubble(float2 p, constant Frame &f, constant Finish &how, texture2d<float> room, texture2d<float> noise, texture2d<float> lamp) {
    float2 feet = floor_middle(f); float went = since(f), radius = dome(f), s = gone(p, feet, radius, f, noise), fades = smoothstep(0.0, 0.25, f.veil.x) * smoothstep(1.62, 1.42, went);
    float4 grit = dust(p, feet, radius, 0.0072, 0.42, f, how, room, noise); if (s <= 0) grit = 0;
    float2 out = normalize(p - feet + 1e-4); float3 accent = f.colours[2].rgb, shine = f.colours[3].rgb, spark_colour = f.colours[4].rgb, c = 0;
    if (fades > 0) {
        if (s < 0.01) {
            // Its skin shimmers where we look along it, which is close to its edge, in the leading hue of the world and its two neighbours.
            // Only where the light enters there's a short piece of spectrum.
            float flow = noise.sample(smooth_repeat, p * 0.45 + float2(0.02, -0.05) * f.time.x + out * 0.05, level(0)).r;
            float3 lead = to_lab(accent); float turned = (flow * 2 - 1) * 1.1 - s * 1.5, strong = max(length(lead.yz), 0.05), hue = atan2(lead.z, lead.y) + turned * 0.62;
            float3 skin = max(0.0, from_lab(float3(0.78, cos(hue) * strong, sin(hue) * strong))), arc = film(saturate(-s * 3.2), 0.22 + 0.62 * flow);
            float2 sunny = is_null_texture(lamp) ? float2(-0.6, 0.8) : normalize(lamp.read(uint2(0, 0)).xy + float2(1e-3, 0.25));
            float enters = smoothstep(0.93, 0.995, dot(out, sunny)), thick = 0.45 + 0.9 * dot(arc, float3(0.333));
            c += mix(skin * thick, arc, enters * 0.8) * exp(min(0.0, s) * 15) * 0.36 + skin * exp(min(0.0, s) * 5) * 0.05;
        }
        // Its edge: a thin bright line with sparks running along it, and a glow.
        float run = noise.sample(smooth_repeat, float2(atan2(out.y, out.x) * 0.9 + f.time.x * 0.10, f.time.x * 0.05), level(0)).r, spark = smoothstep(0.45, 0.9, run);
        c += spark_colour * exp(-abs(s) * mix(520, 240, spark)) * (1.2 + 5 * spark) + mix(shine, accent, 0.35) * exp(-abs(s) * 60) * 0.50 + shades(f, 0.62 + 0.30 * run + 0.4 * out.x) * exp(-abs(s) * 14) * 0.22;
        c *= fades;
    }
    // It hits the floor at the feet, and in that very picture a ring runs out from there.
    float left = 1 - saturate((went - 1.4) / 0.5), ends = 1 - left * left;
    if (ends > 0) { float ring = length((p - feet) * float2(1, 3.4)) - ends * 0.62;
        c += mix(shine, spark_colour, 0.5) * (exp(-ring * ring * 9000) * 1.1 + exp(-abs(ring) * 26) * 0.22 * step(ring, 0.0) + exp(-abs(ring) * 90) * 0.2) * smoothstep(0.0, 0.10, ends) * left * 1.5; }
    return float4(grit.rgb + c, grit.a);
}
/// The same as a picture of its own, half as large, only while veil.x is between 0 and 1. It goes into `finish` as texture 14.
fragment float4 reveal(Quad in [[stage_in]], constant Frame &f [[buffer(0)]], constant Finish &how [[buffer(1)]], texture2d<float> room [[texture(0)]], texture2d<float> noise [[texture(1)]], texture2d<float> lamp [[texture(2)]]) {
    return bubble(in.p, f, how, room, noise, lamp);
}

fragment float4 finish(Quad in [[stage_in]], constant Frame &f [[buffer(0)]], constant Finish &how [[buffer(1)]],
                       texture2d<float> room [[texture(0)]], texture2d<float> matte [[texture(1)]], texture2d<float> back [[texture(2)]], texture2d<float> aura [[texture(3)]],
                       texture2d<float> bloom [[texture(4)]], texture2d<float> outline [[texture(5)]], texture2d<float> noise [[texture(6)]], texture2d<float> front [[texture(7)]],
                       texture2d<float> juju [[texture(8)]], texture2d<float> fit [[texture(9)]], texture2d<float> own [[texture(10)]], texture2d<float> old [[texture(11)]],
                       texture2d<float> wide [[texture(12)]], texture2d<float> lamp [[texture(13)]], texture2d<float> soft_reveal [[texture(14)]]) {
    const float3 eye = float3(0.2126, 0.7152, 0.0722);
    float2 p = in.p, at = in_room(in.uv, f.view.x, how.size.z);
    float3 o = nearest(in.uv, outline); float veil = f.veil.x; bool body_near = o.x < 0.03;
    float3 raw = body_near ? room.sample(edge, at).rgb : float3(0), camera = body_near ? to_linear(raw) : float3(0);
    float starts = smoothstep(0.0, 0.25, veil);
    float3 body = f.colours[1].rgb, accent = f.colours[2].rgb, shine = f.colours[3].rgb;

    // MARK: The world, and the room that gives way to it
    float4 sky = back.sample(edge, in.uv), hug = aura.sample(edge, in.uv) * mix(0.4, 1.0, smoothstep(0.0, 0.40, veil)), haze = bloom.sample(edge, in.uv);
    float3 c = sky.rgb; float open = 1;
    float edgeLight = 0;  // how close the dome is, for the light on the dancer
    if (veil < 1) {
        float2 feet = floor_middle(f); float went = since(f), s = gone(p, feet, dome(f), f, noise), fades = starts * smoothstep(1.62, 1.42, went); open = smoothstep(-0.002, 0.004, s);
        if (open < 1) {
            // The lights go out from the ceiling down, the walls bend towards the dome and catch its light.
            float2 out = normalize(p - feet + 1e-4); float near = exp(min(0.0, s) * 13);
            float3 wall = to_linear(room.sample(edge, at - out * 0.022 * exp(min(0.0, s) * 24) * starts * float2(1 / f.view.x, -1)).rgb);
            float3 mood = mix(float3(1), body / max(0.05, max(body.r, max(body.g, body.b))), 0.75), dusk = mix(float3(dot(wall, eye)), wall, 0.55) * mood * 0.16;
            wall = mix(wall, dusk, smoothstep(0.0, 0.16, went - (0.5 - p.y) * 0.20)) + wall * mix(shine, accent, 0.4) * (near * 1.5 + 0.10) * fades;
            c = mix(wall, sky.rgb, open);
        }
        edgeLight = exp(-abs(s) * 9) * fades;
        if (veil > 0) { float4 d = is_null_texture(soft_reveal) ? bubble(p, f, how, room, noise, lamp) : soft_reveal.sample(edge, in.uv); c = c * (1 - d.a) + d.rgb; }
    }
    // Below the feet there's a floor, and nothing can hang in front of it.
    if (f.eye.w > 0.5) hug *= mix(0.35, 1.0, smoothstep(f.veil.w - 0.055, f.veil.w - 0.015, p.y));
    c = c * (1 - hug.a) + hug.rgb;

    // MARK: The dancer
    float who = o.x < 0 ? 1 : 0;
    float3 own_colour = camera;
    if (is_null_texture(fit)) who = smoothstep(0.30, 0.78, matte.sample(edge, at).r);
    else if (abs(o.x) < 0.03) {
        float4 k = 0; float2 px = 0.8 / float2(fit.get_width(), fit.get_height());
        if (f.view.w > 0.75) { for (int i = 0; i < 4; i++) k += fit.sample(edge, at + px * float2(i & 1 ? 1 : -1, i & 2 ? 1 : -1)) * 0.25; } else k = fit.sample(edge, at);
        float3 seen = raw;
        if (f.view.z > 0.35) { float2 grain = 1.3 / float2(room.get_width(), room.get_height()); for (int i = 0; i < 4; i++) seen += room.sample(edge, at + grain * float2(i & 1 ? 1 : -1, i & 2 ? 1 : -1)).rgb; seen /= 5; }
        float fine = dot(k.rgb, seen) + k.a, soft = matte.sample(edge, at).r;
        // Vision says where to look, the camera decides in between.
        who = clamp(smoothstep(0.10, 0.90, fine), smoothstep(0.50, 0.86, soft), smoothstep(0.03, 0.35, soft));
        // Vision sometimes sees through eyes and glasses. A face is never see-through.
        who = max(who, on_face(p + float2(0, f.head.z * 0.18), f, 0.62, 0.40));
        if (who < 0.995) {
            // Half of this pixel is still the old room. Take it out.
            float3 mine = own.sample(edge, at).rgb, theirs = old.sample(edge, at).rgb;
            own_colour = max(0.0, mine + who * (camera - who * mine - (1 - who) * theirs));
        }
    }
    if (who > 0.002) {
        float4 sun = float4(0, 0.4, 0.9, 0), key = float4(accent, 0.4), rest = float4(body, 0.2), before = float4(1, 1, 1, 0.2);
        if (!is_null_texture(lamp)) { sun = lamp.read(uint2(0, 0)); key = lamp.read(uint2(1, 0)); rest = lamp.read(uint2(2, 0)); before = lamp.read(uint2(3, 0)); }
        float4 sun2 = float4(-sun.xy, 0.25, 0.5), key2 = float4(body, 0.3), floor = rest, stale = 0;
        if (!is_null_texture(lamp) && lamp.get_width() > 6) { sun2 = lamp.read(uint2(4, 0)); key2 = lamp.read(uint2(5, 0)); floor = lamp.read(uint2(6, 0)); stale = lamp.read(uint2(7, 0)); }
        // The relief of the body, from the cut-out blurred at every size.
        float2 px = 1.5 / float2(bloom.get_width(), bloom.get_height()); float small = bloom.get_width() * f.view.y * 4 / f.view.x;  // 1 for a quarter of the view, less for less
        float2 slope = float2(bloom.sample(edge, in.uv + float2(px.x, 0)).a - bloom.sample(edge, in.uv - float2(px.x, 0)).a, bloom.sample(edge, in.uv - float2(0, px.y)).a - bloom.sample(edge, in.uv + float2(0, px.y)).a);
        float3 n = normalize(float3(-slope * 3.4 * small, 1));
        float face = on_face(p, f, 1.45, 0.8);
        float dressed = mix(0.5, 1.0, smoothstep(0.0, 0.6, veil));

        // A dark room is a noisy one. What's alike around this pixel is mixed.
        if (f.view.z > 0.35 && who > 0.6) {
            float2 grain = 1.6 / float2(room.get_width(), room.get_height()); float4 sum = float4(own_colour, 1); float level = dot(raw, eye);
            for (int i = 0; i < (f.view.w > 0.75 ? 8 : 4); i++) {
                float a = i * 2.39996 + 0.4; float3 r = room.sample(edge, at + float2(cos(a), sin(a)) * grain * (0.7 + 0.28 * i)).rgb; float off = (dot(r, eye) - level) * 9;
                sum += float4(to_linear(r), 1) * exp(-off * off);
            }
            own_colour = mix(own_colour, sum.rgb / sum.a, smoothstep(0.35, 0.7, f.view.z) * smoothstep(0.6, 1.0, who));
        }

        // Out of the old light: a dark room gets brighter, a coloured one a little more neutral.
        float dim = smoothstep(0.35, 0.8, f.view.z), lift = clamp(pow(0.24 / max(0.004, before.w), mix(0.55, 0.70, dim)), 1.0, mix(2.8, 4.8, dim));
        own_colour = max(0.0, own_colour - 0.0022 * dim);  // the grey veil a phone puts over dark pictures
        float3 skin = own_colour * mix(1.0, lift / mix(1.0, before.rgb / max(0.05, dot(before.rgb, eye)), 0.22 * (1 - 0.7 * face)), dressed);
        // The lamp of the old room is still on this body. What it adds on its side goes, and the other side gets it back.
        skin *= mix(1.0, clamp(exp(-(1 - 0.65 * face) * dot(stale.xy, leaning(n.xy))), 0.50, 2.0), dressed);
        // A phone loses colour in the dark. Bring it back, and a little more light on the face.
        skin = max(0.0, mix(float3(dot(skin, eye)), skin, 1 + 0.40 * dim * dressed)) * (1 + (0.18 + 0.22 * face) * dim * dressed);
        // Eyes, nose and mouth keep their own shadows: contrast around the middle of this very face, so light and dark skin get the same.
        if (face > 0.01) {
            int near = whose(p, f); float4 head = near == 0 ? f.head : f.heads[near]; float middle = 0;
            for (int i = 0; i < 5; i++) { float2 q = head.xy + head.z * float2((i % 3 - 1) * 0.32, -0.05 - 0.30 * (i / 3)); middle += dot(to_linear(room.sample(edge, in_room(float2(q.x / f.view.x + 0.5, 0.5 - q.y), f.view.x, how.size.z)).rgb), eye) * 0.2; }
            middle = max(0.002, middle - 0.0022 * dim); float mine = max(0.0008, dot(own_colour, eye));
            skin *= mix(1.0, clamp(pow(mine / middle, mix(0.18, 0.34, dim)), 0.35, 1.5), face * dressed);
        }
        // Skin keeps its blood. Only what has the hue of skin, light or dark, near a face or not.
        float3 lab = to_lab(skin); float chroma = length(lab.yz), hue = atan2(lab.z, lab.y);
        float flesh = smoothstep(0.62, 0.25, abs(hue - 0.82)) * smoothstep(0.012, 0.035, chroma) * smoothstep(0.20, 0.13, chroma);
        // A little more contrast around the middle, but never on a face: it would make dark skin darker.
        float deep = dot(skin, eye); skin *= mix(1.0, pow(max(deep, 1e-4) / 0.20, 0.16), dressed * (1 - face));

        // Into the new one: a key from the brightest side, a second lamp in another hue from the other, the floor from below. The face stays itself.
        auto tint = [&](float3 l, float k) { l = mix(float3(dot(l, eye)), l, k); return l / max(0.05, 0.7 * dot(l, eye) + 0.3 * max(l.r, max(l.g, l.b))); };
        float side = pow(saturate(dot(n, sun.xyz) * 0.66 + 0.34), 1.7), kick = smoothstep(0.30, 1.10, dot(n, sun2.xyz)), under = saturate(0.35 - 0.9 * n.y);
        float3 soft = float3(0.32) + tint(rest.rgb, 0.45) * 0.16 + tint(floor.rgb, 0.75) * under * 0.42;
        float3 lamps = tint(key.rgb, 0.50) * side * 1.36 + tint(key2.rgb, mix(0.55, 0.95, kick)) * kick * 1.25;  // cloth stays the colour it is, only its edge takes the hue
        // The face gets the same lamps, much softer and nearly white, so everybody stays themselves.
        float3 calm = 0.94 + tint(key.rgb, 0.24) * (0.26 + 0.46 * side) + tint(key2.rgb, 0.55) * kick * 0.30;
        float3 light = mix(soft + lamps, calm, face);
        // On skin the lamps colour the edges, never the whole. In between it's as warm as in daylight.
        float level = dot(light, eye); light = mix(light, float3(1.06, 0.99, 0.93) * level, flesh * mix(0.35, 0.75, face) * (1 - 0.8 * kick));
        // Together they never blow out a light shirt.
        light /= 1 + 0.30 * max(0.0, dot(light, eye) - 1.15);
        float glowing = 1 + flesh * dressed * mix(0.05, 0.08, face);
        skin = max(0.0, mix(float3(dot(skin, eye)), skin, glowing));
        float3 lit = skin * mix(1.0, light, dressed) * (1 - 0.30 * smoothstep(0.02, 0.3, veil) * smoothstep(0.85, 0.45, veil));

        // The edge burns where it faces a lamp, and picks up what's right behind it everywhere else.
        float2 away = n.xy / max(0.05, length(n.xy));
        float3 behind = wide.sample(edge, in.uv + away * float2(1 / f.view.x, -1) * 0.030).rgb; behind /= 1 + 0.30 * max(behind.r, max(behind.g, behind.b));
        float rim = exp(min(0.0, o.x) * 170), broad = (1 - n.z) * (1 - n.z);
        float turned = smoothstep(-0.2, 0.9, dot(away, normalize(sun.xy + 1e-4))), other = smoothstep(-0.1, 0.9, dot(away, normalize(sun2.xy + 1e-4)));
        float3 cloth = 0.22 * (1 - 0.95 * max(face, flesh * 0.95)) + skin * 1.5;
        lit += (behind * (rim * mix(0.7, 1.4, turned) + broad * 0.45) + key.rgb * clamp(key.w * 1.3, 0.35, 1.2) * turned * (rim * 0.60 + broad * 0.38)
              + key2.rgb * clamp(key2.w * 2.0, 0.40, 1.0) * other * (rim * 0.75 + broad * 0.50)) * cloth * (1 - 0.75 * face) * dressed;
        lit += mix(shine, f.colours[4].rgb, 0.4) * edgeLight * (rim * 0.9 + broad * 0.7 + 0.10) * (0.15 + skin * 1.5) * (1 - 0.4 * face);
        // And the air between us and them.
        lit += min(wide.sample(edge, in.uv).rgb, 2.0) * 0.035 * veil * (1 - face) * (1 - 0.80 * flesh);
        c = mix(c, lit, who);
    }

    // MARK: The lens
    c += haze.rgb * how.grade.z * (1 - who) * open * starts;
    if (!is_null_texture(juju) && f.juju.w > 0) {
        float2 q = (p - f.juju.xy) / f.juju.w;
        if (max(abs(q.x), abs(q.y)) < 0.5) { float4 j = juju.sample(edge, float2(q.x + 0.5, 0.5 - q.y)); c = c * (1 - j.a) + j.rgb; }
    }
    float4 near = front.sample(edge, in.uv) * smoothstep(0.15, 0.7, veil);
    if (near.a + near.r + near.g + near.b > 0) near *= 1 - on_face(p, f, 1.7, 1.0);
    c = c * (1 - near.a) + near.rgb;

    c *= how.grade.x;
    float y = dot(c, eye);
    float3 shown = to_srgb(to_screen(max(0.0, mix(float3(y), c, how.grade.y)), max(1.0, how.size.w)));
    // With the room still there, it's simply the camera's picture.
    c = veil < 0.12 ? mix(to_srgb(saturate(c)), shown, max(who, veil / 0.12)) : shown;
    c += (dither(in.position.xy) - 0.5) / 255 + (hash21(in.position.xy + fract(f.time.x) * 91) - 0.5) * how.grade.w * starts;
    return float4(c, 1);
}

}
