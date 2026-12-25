// name: Still Rain
// for: sad songs, ballads, heartbreak, slow pop
// colours: #040816 #1D4FA8 #2F9BE8 #FFAA50 #DCEBFF
// ground: none
// echoes: 0
//
// Rain that stops in the air, with a whole city of lights behind it, out of focus. Every drop carries all of them upside down.
// One number rules everything: how far the rain has fallen (`Fall.y`). Drops, splashes on the body and rings on the water are
// drawn from that number alone. So when it stands still they hang in the air, and when it runs backwards after the drop,
// splashes close again, the rain goes home, and a rainbow stands where it was.
#include "Space.h"

namespace space { namespace rain {

// MARK: - Time that has to be pushed

struct Fall {
    float y;      // how far the rain has come, in heights at the depth of the dancer
    float v;      // how fast, in heights a second. Negative while it rises
    float shake;  // seconds since the last push, for drops that still tremble
    float hard;   // how hard that push was, 0…1. 0 in the held breath
};

constant float SLOW = 0.15625;  // heights for every unit of time.z. 1024 units are 160 heights, so every layer closes its loop

inline Fall falling(constant Frame &f) {
    Fall r; float rate = max(0.5, f.beat.w), k = f.beat.x, left = 1 - k, l2 = left * left, l4 = l2 * l2, l7 = l4 * l2 * left;
    float flow = 0.25 + 0.9 * f.mood.x, still = 1 - 0.92 * f.mood.w;
    // Every beat pushes: quickly away, softly to a stop. The same way as time.z on average, so it never drifts off.
    float push = 1 - l7 * left * (1 + 8 * k), speed = 72 * k * l7;
    if (f.mood.z > 0) {
        // The drop. All of it falls at once, slows, turns round and rises for two bars. a counts the beats.
        float a = (1 - f.mood.z) * 8, whole = 8 / rate, lost = SLOW * 3.4 * whole / 3, base = SLOW * flow * whole, both = lost + base;
        float s = exp(-2.2 * a), b = exp(-1.25 * a), deep = 5.2 * a * a * b;
        // In the last beats the pushes come back, so nothing jumps when it's over, wherever in a beat that is.
        float c = saturate((a - 5.5) / 2.5), w = c * c * (3 - 2 * c), dw = 6 * c * (1 - c) / 2.5, beat = SLOW * flow / rate * (push - k), more = beat - base * (8 - a) / 8 - deep;
        float e = saturate(a / 0.6), first = still * (1 - e * e * (3 - 2 * e)), gone = -still * 6 * e * (1 - e) / 0.6;
        r.y = SLOW * f.time.z + both * (1 - s * (1 + 2.2 * a)) + deep - lost * (1 - f.mood.z * f.mood.z * f.mood.z) - base * a / 8 + more * w + beat * first;
        float sinks = 5.2 * b * (2 * a - 1.25 * a * a), pushed = SLOW * flow / rate * (speed - 1);
        r.v = (both * 4.84 * a * s + sinks + (pushed + base / 8 - sinks) * w + more * dw + pushed * first + beat * gone) * rate;
    } else {
        r.y = SLOW * (f.time.z + flow * still / rate * (push - k));
        r.v = SLOW * flow * still * speed;
    }
    r.shake = k / rate; r.hard = still * (0.35 + 0.65 * f.mood.x) * (1 - f.mood.w);
    return r;
}

// MARK: - Light

/// Blue leads. These are its shades, for everything that flows: glow, cloud, water, spray.
constant float3 BLUES[5] = { float3(0.10, 0.52, 1.20), float3(0.07, 0.26, 1.15), float3(0.24, 0.27, 1.20), float3(0.05, 0.38, 1.10), float3(0.07, 0.74, 1.00) };
/// The rare ones, for small lights only: rose, violet, teal, orchid.
constant float3 RARE[4] = { float3(1.0, 0.17, 0.38), float3(0.60, 0.22, 1.15), float3(0.06, 0.80, 0.62), float3(0.88, 0.26, 0.80) };
/// The cover of the song tints a light, but never takes it over.
inline float3 tinted(float3 c, int i, constant Frame &f) { float3 own = f.colours[i].rgb; return mix(c, own / max(0.05, max(own.r, max(own.g, own.b))), 0.12); }
/// Once around the shades of blue for x from 0 to 1. The key moves on every eight bars, and again while the song is wide open.
inline float3 hue(float x, constant Frame &f) {
    float bars = f.beat.y / 32, key = (floor(bars) + smoothstep(0.92, 1.0, fract(bars))) * 0.1875 + 0.13 * smoothstep(0.60, 0.90, f.mood.x);
    x = fract(x + key) * 5; int i = min(4, int(x)); return tinted(mix(BLUES[i], BLUES[(i + 1) % 5], smoothstep(0.2, 0.8, x - i)), 2, f);
}
/// The colour of one light, for a number of its own: most are blue, every fifth is amber like the lamp, and a few of the small ones have a colour nobody else has.
inline float3 light_of(float x, bool small, constant Frame &f) {
    if (x < 0.20) return tinted(float3(1.0, 0.45, 0.11), 3, f);
    if (small && x > 0.80) return RARE[min(3, int((x - 0.80) * 20))];
    return hue(x * 3, f);
}
/// At the drop a wave goes once through all the blues. It starts at the lamp and runs over the city and the sky.
inline float wave(float2 p, constant Frame &f) { return f.mood.z > 0 ? smoothstep(0.0, 1.0, ((1 - f.mood.z) * 8 - 2.6 * length(p - float2(-f.view.x * 0.285, 0.1))) / 2.6) : 0; }
/// Light that has come through water: x from 0, violet, to 1, red. The hues run into each other, and a little white stays in.
inline float3 prism(float x) {
    float3 d = (float3(x) - float3(0.80, 0.53, 0.24)) / float3(0.25, 0.23, 0.21); float v = (x - 0.04) / 0.12, all = smoothstep(-0.22, 0.12, x) * smoothstep(1.28, 0.92, x);
    return (exp(-d * d) * float3(1.0, 0.74, 1.10) + float3(0.38, 0, 0.12) * exp(-v * v) + 0.10) * all;
}

/// A street lamp that stands alone in dark water. The one that leads.
inline float2 lamp(constant Frame &f) { return float2(-f.view.x * 0.285, 0.235); }
/// Where the lamp is in the view, as it's far away.
inline float2 lamp_seen(constant Frame &f) { return lamp(f) - f.eye.xy / 8; }
/// Amber stays amber, whatever the cover of the song says.
inline float3 amber(constant Frame &f) { float3 c = f.colours[3].rgb; return mix(float3(1.0, 0.44, 0.10), c / max(0.05, max(c.r, max(c.g, c.b))), 0.20); }
inline float3 silver(constant Frame &f) { float3 c = f.colours[1].rgb; return mix(float3(0.62, 0.79, 1.0), c / max(0.05, max(c.r, max(c.g, c.b))), 0.10); }
/// The night stays blue, a cover only leans it to one side.
inline float3 inky(constant Frame &f) { return mix(float3(0.0035, 0.0210, 0.1060), f.colours[1].rgb * 0.27, 0.30); }
inline float power(constant Frame &f) { return (0.80 + 0.22 * f.sound.x + 0.15 * f.mood.x) * (1 - 0.45 * f.mood.w) + 0.6 * f.mood.z * f.mood.z; }
/// Light travels. At the drop it leaves the lamp and needs about a third of a second for one height of the view.
inline float arrives(float2 p, constant Frame &f) { return f.mood.z > 0 ? smoothstep(0.0, 0.16, (1 - f.mood.z) * 8 / max(0.5, f.beat.w) - 0.36 * length(p - float2(-f.view.x * 0.285, 0.1))) : 1; }
/// How much of the city is awake: a few windows in a quiet song, all of them when it opens.
inline float awake(constant Frame &f) { return saturate(0.13 + 0.78 * f.mood.x + 0.10 * f.sound.w) * (1 - 0.40 * f.mood.w); }

inline float4 look(float2 p, texture2d<float> noise) { return noise.sample(smooth_repeat, p, level(0)); }

// MARK: - The rainbow

struct Bow { float on, climb, r; float2 middle; };
/// It comes when the rain turns round, climbs from the water on both sides until it meets above the dancer, and some of it stays.
inline Bow bow(constant Frame &f) {
    Bow b; float stays = 0.36 * smoothstep(0.66, 0.90, f.mood.x), a = (1 - f.mood.z) * 8; b.on = stays; b.climb = 1;
    if (f.mood.z > 0) { b.climb = smoothstep(1.1, 3.0, a); b.on = smoothstep(1.0, 1.8, a) * mix(1.0, stays, smoothstep(5.5, 8.0, a)); }
    b.r = clamp(f.view.x * 0.5 - 0.016, 0.24, 0.30); float x = f.head.x; int all = clamp(int(f.people.x + 0.5), 1, 4); for (int i = 1; i < all; i++) x += f.heads[i].x;
    b.middle = float2((all > 1 ? x / all : f.dancer.x) * 0.4 - f.eye.x * 0.1, 0.012); return b;
}
/// rgb its light, a how much of the sky it leaves. Real ones are brighter inside, darker outside, and have a second one, faint and the other way round.
inline float4 arch(float2 p, Bow b, constant Frame &f) {
    float2 o = p - b.middle; float r = length(o), x = (r - b.r) / 0.056 + 0.5; if (b.on < 0.004) return float4(0, 0, 0, 1);
    float top = mix(f.veil.z - 0.02, b.middle.y + b.r * 1.45, b.climb), there = b.on * smoothstep(top + 0.02, top - 0.07, p.y);
    float3 c = x > -0.4 && x < 1.5 ? prism(x) : float3(0);
    // Finer and finer ones inside, rose and green.
    if (x < 0.25) { float s = 0.10 - x; c += mix(float3(0.95, 0.30, 0.80), float3(0.25, 0.85, 0.60), 0.5 + 0.5 * cos(s * 15.0)) * 0.17 * exp(-s * 1.7) * smoothstep(-0.15, 0.25, s); }
    float two = (b.r * 1.31 - r) / 0.080 + 0.5; if (two > -0.4 && two < 1.5) c += prism(two) * 0.14;
    c += float3(0.50, 0.62, 0.90) * 0.075 * smoothstep(0.30, -0.30, x);
    return float4(c * there, 1 - 0.35 * there * smoothstep(0.7, 1.2, x) * smoothstep(-0.1, 0.4, 1 - two + 0.5));
}

// MARK: - The city

/// Five rows of lights, from a few large ones to many small: width of a column, radius, how high they climb, how bright.
constant float4 ROWS[5] = { float4(0.112, 0.0240, 0.150, 0.42), float4(0.071, 0.0155, 0.125, 0.55), float4(0.046, 0.0100, 0.105, 0.85), float4(0.029, 0.0064, 0.085, 1.25), float4(0.0185, 0.0040, 0.060, 1.8) };
struct Light { float2 at; float r, on, hue; };
/// The one light of a row that belongs to this place.
inline Light bulb(float x, int row, float open, constant Frame &f) {
    float4 w = ROWS[row]; float g = x / w.x + row * 0.37 + f.time.w * 9, id = floor(g); float3 h = hash23(float2(id, row * 13 + 3)); Light l;
    l.r = w.y * (0.65 + 0.35 * fract(h.x * 17.1)); l.hue = fract(h.x * 7.7 + h.y * 3.3);
    l.at = float2((id + 0.5 - g + (h.x - 0.5) * (1 - 2.3 * w.y / w.x)) * w.x, l.r * 0.7 + h.y * h.y * w.z);
    // They wake one after the other, and every row hears its own part of the music.
    float hears = row == 0 ? f.sound.x : row < 3 ? f.sound.y : f.sound.z;
    l.on = smoothstep(h.z * 1.04 - 0.09, h.z * 1.04, open) * w.w * (0.55 + 0.9 * hears) * (0.6 + 0.8 * fract(h.z * 23.7));
    return l;
}
/// Premultiplied, half see-through. q from the shore, y up. blur is how soft the edge of a light is, large makes them larger.
inline float4 city(float2 q, int from, int to, float blur, float large, float open, float turned, constant Frame &f) {
    if (q.y < -0.03 || q.y > 0.21) return 0;
    float4 c = 0;
    for (int i = from; i < to; i++) {
        Light l = bulb(q.x, i, open, f); if (l.on <= 0) continue;
        float d = length(float2(l.at.x, q.y - l.at.y)), r = l.r * large; if (d > r + blur) continue;
        // Out of focus every light becomes a disc, brighter at its rim. Large ones stand in front, so none sits in the middle of another.
        float in = smoothstep(r + blur, r - blur, d) * (1 - saturate(c.a * 2.6)), k = d / r; k *= k;
        c += float4(light_of(l.hue, i > 1, f) * (1 + 0.8 * sin(turned * 3.14159)) * l.on * in * (0.50 + 0.90 * k * k), 0.55 * in * saturate(l.on * 3));
    }
    return c;
}
/// Houses, one to a column, none like the next. x how much is behind them, y their windows.
inline float2 houses(float2 q, float wide, float tall, float key, float open) {
    float g = q.x / wide + key, i = floor(g); float3 h = hash23(float2(i, key * 7)); float half_ = wide * (0.24 + 0.24 * h.x), x = (g - i - 0.5) * wide, top = tall * (0.16 + 0.84 * h.y * h.y) * (0.72 + 0.28 * sin(i * wide * 11 + key));
    // Some have a tower.
    if (h.z > 0.72 && abs(x) < half_ * 0.45) top *= 1.28;
    float there = smoothstep(0.0020, -0.0020, abs(x) - half_) * smoothstep(0.0026, -0.0026, q.y - top); if (there <= 0) return 0;
    float2 w = float2(x, q.y) / float2(0.0062, 0.0074) + key, c = floor(w); w = w - c - 0.5; float n = hash21(c + i * 13);
    return float2(there, exp(-dot(w, w) * 16) * step(n, 0.10 + 0.34 * open) * there * (0.4 + fract(n * 91)));
}
/// The glow of the city in the wet air: three colours, each with its own part of the music.
inline float3 haze(float2 q, float open, float turned, constant Frame &f) {
    float3 x = (float3(q.x) - float3(-0.20, 0.03, 0.24)) / float3(0.16, 0.13, 0.15), g = exp(-x * x) * (0.4 + float3(f.sound.x, f.sound.y, f.sound.z)), up = exp(-max(0.0, q.y) * float3(11, 9, 8));
    return (hue(0.08 + turned, f) * g.x * up.x + hue(0.24 + turned, f) * g.y * up.y + hue(0.70 + turned, f) * g.z * up.z) * open * 0.20;
}

// MARK: - Small drops

/// One layer of rain. Tall, narrow cells with one drop in each, every column shifted by itself, so no grid shows.
/// cell is its width and height, size the largest radius. x light, y a number of its own.
inline float2 sheet(float2 p, Fall r, float depth, float2 cell, float share, float size, float key, constant Frame &f) {
    float2 q = layer(p, depth, f); float x = q.x / cell.x, column = floor(x), rows = 160 / (depth * cell.y);
    float u = (q.y + r.y / depth) / cell.y + hash11(column * 1.37 + key) * 7, row = floor(u);
    float3 h = hash23(float2(column + key * 31, row - rows * floor(row / rows)));
    if (h.z > share) return 0;
    float big = h.z / share, own = max(size * (0.45 + 0.55 * big), 1.35 * f.view.y), run = min(0.017 * abs(r.v) / depth, 0.27 * cell.y);
    float2 d = float2(x - column - 0.5 - (h.x - 0.5) * 0.7, u - row - 0.5 - (h.y - 0.5) * 0.4) * cell;
    float along = abs(d.y) / (run + own), thin = own * (1 - 0.35 * run / (run + own)), k = d.x * d.x / (thin * thin) + max(0.0, abs(d.y) - run) * max(0.0, abs(d.y) - run) / (own * own);
    if (k > 7) return 0;
    // The same light on a longer way, and a streak that ends in nothing.
    float gain = mix(1.0, (own / (own + 0.22 * run)) * saturate(1.15 - along * along * 0.9), saturate(run / own));
    return float2(exp(-k) * gain * (0.12 + 1.6 * big * big * big), fract(h.x * 13.7));
}

// MARK: - Everybody who dances, as one soft shape each

struct Person { float2 head, neck, hip, hands[2], elbows[2], feet[2]; float r, tall, there; };
inline int crowd(constant Frame &f) { return clamp(int(f.people.x + 0.5), 1, 4); }

/// Only head, hands and feet are known here, so this is a figure, not a portrait. For drops and for the water.
inline Person person(int i, constant Frame &f) {
    Person o; bool first = i == 0; float4 h = first ? f.head : f.heads[i], s = first ? f.feet : f.steps[i], a = f.trail[i * 32], b = f.trail[i * 32 + 16];
    o.head = h.xy; o.r = h.z; o.there = first ? f.dancer.w : h.w; o.tall = first ? f.dancer.z : max(0.2, h.y + 0.08 - min(s.y, s.w));
    float2 l = first ? f.hands[0].xy : a.z >= 0 ? a.xy : h.xy + o.tall * float2(-0.20, -0.46), r = first ? f.hands[1].xy : b.z >= 0 ? b.xy : h.xy + o.tall * float2(0.20, -0.46);
    bool swap = l.x > r.x, crossed = s.x > s.z; o.hands[0] = swap ? r : l; o.hands[1] = swap ? l : r; o.feet[0] = crossed ? s.zw : s.xy; o.feet[1] = crossed ? s.xy : s.zw;
    float2 ground = (s.xy + s.zw) * 0.5; o.neck = o.head - float2(0, o.r * 1.25); o.hip = float2(mix(o.head.x, ground.x, 0.40), mix(o.head.y, ground.y, 0.48));
    for (int k = 0; k < 2; k++) {
        // Elbows go outwards, by as much as the arm is longer than the way to the hand.
        float side = k == 0 ? -1 : 1; float2 shoulder = o.neck + o.tall * float2(side * 0.115, -0.050), v = o.hands[k] - shoulder; float far = length(v) + 1e-4, half_ = 0.165 * o.tall;
        float2 out = float2(-v.y, v.x) / far; o.elbows[k] = (shoulder + o.hands[k]) * 0.5 + out * sqrt(max(0.0, half_ * half_ - far * far * 0.25)) * 0.75 * clamp(out.x * side * 4, -1.0, 1.0);
    }
    return o;
}
/// Two shapes that flow into each other.
inline float merge(float a, float b, float k) { float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k * 0.25; }
/// A limb that gets thinner on its way from a to b.
inline float limb(float2 p, float2 a, float2 b, float ra, float rb) { float2 ab = b - a, o = p - a; float t = saturate(dot(o, ab) / max(1e-6, dot(ab, ab))); return length(o - ab * t) - mix(ra, rb, t); }
/// How far outside of somebody this is, in heights. No joints, no gaps.
inline float figure(float2 p, thread const Person &o) {
    float t = o.tall; if (abs(p.x - o.head.x) > 0.60 * t || p.y > o.head.y + 0.45 * t || p.y < min(o.feet[0].y, o.feet[1].y) - 0.10 * t) return 9;
    float2 up = p - o.head, l = o.neck + t * float2(-0.115, -0.050), r = o.neck + t * float2(0.115, -0.050);
    float d = limb(p, l, r, 0.040 * t, 0.040 * t);
    d = merge(d, limb(p, o.neck - float2(0, 0.075 * t), o.hip, 0.098 * t, 0.078 * t), 0.09 * t);
    d = merge(d, limb(p, o.head, o.neck - float2(0, 0.05 * t), 0.034 * t, 0.046 * t), 0.06 * t);
    d = merge(d, (length(up / float2(0.90, 1.12)) - o.r) * 0.95, 0.025 * t);
    d = merge(d, min(limb(p, o.hip + t * float2(-0.036, 0), o.feet[0], 0.058 * t, 0.026 * t), limb(p, o.hip + t * float2(0.036, 0), o.feet[1], 0.058 * t, 0.026 * t)), 0.05 * t);
    d = merge(d, merge(limb(p, l, o.elbows[0], 0.040 * t, 0.030 * t), limb(p, o.elbows[0], o.hands[0], 0.030 * t, 0.024 * t), 0.03 * t), 0.045 * t);
    return merge(d, merge(limb(p, r, o.elbows[1], 0.040 * t, 0.030 * t), limb(p, o.elbows[1], o.hands[1], 0.030 * t, 0.024 * t), 0.03 * t), 0.045 * t);
}

// MARK: - Large drops

/// The whole picture in a few strokes, for the drops to turn upside down.
inline float3 scene(float2 p, float blur, constant Frame &f, float3 cool, float3 warm) {
    float hz = f.veil.z, open = mix(min(awake(f), 0.42), awake(f), arrives(p, f)), up = p.y - hz, turned = wave(p, f); float2 l = p - lamp(f); float3 ink = inky(f);
    float3 c = ink * (0.35 + 2.4 * exp(-abs(up) * 4.0)) + haze(float2(p.x, abs(up)), open, turned, f) * 1.6 + cool * 0.10 * smoothstep(0.0, 0.7, p.y);
    float wet = smoothstep(blur, -blur, up);
    // In focus here, as a drop is a lens of its own. In the water they become long.
    c = mix(c + city(float2(p.x, up), 0, f.view.w > 0.55 ? 3 : 2, min(blur, 0.005) + 0.001, 1.08, open, turned, f).rgb * 4.5, c * 0.40 + warm * exp(-l.x * l.x * 500) * exp(-abs(up) * 1.5), wet);
    float d = length(l), lb = max(0.009, blur * 0.7); c += (warm * 2 + float3(2.0, 1.5, 0.9)) * smoothstep(0.031 + lb, max(0.0, 0.031 - lb), d) * (0.009 / lb) + warm * 0.6 * exp(-d * 13);
    Bow b = bow(f); if (b.on > 0.004) c += arch(p, b, f).rgb * 0.8 * (1 - wet);
    for (int i = 0; i < crowd(f); i++) {
        float4 h = i == 0 ? f.head : f.heads[i], s = i == 0 ? f.feet : f.steps[i];
        if ((i == 0 ? f.dancer.w : h.w) < 0.02 || abs(p.x - h.x) > 0.36 || p.y > h.y + 0.28 || p.y < min(s.y, s.w) - 0.08) continue;
        Person o = person(i, f);
        float out = figure(p, o); if (out > blur) continue;
        // Warm edge towards the lamp (left), cool night edge on the other side.
        float faces = clamp((o.neck.x - p.x) / (0.12 * o.tall), -1.0, 1.0);
        float edge = smoothstep(-0.045 * o.tall, 0.0, out), sunny = saturate(faces), cold = saturate(-faces);
        float3 body = ink * 0.45 + warm * 0.10 * saturate(0.5 + (o.neck.x - p.x) / (0.24 * o.tall)) + (warm * 2.8 + 0.45) * edge * edge * sunny * sunny + (cool * 0.30 + hue(0.36, f) * 0.45) * edge * edge * cold;
        c = mix(c, body, smoothstep(blur, -blur, out) * o.there);
    }
    return c;
}

/// A drop of clear water: q runs from -1 to 1 across it, to is the way to the lamp.
/// The world stands on its head in it, the rim is dark, bright on the side of the light, and splits what grazes it into its colours.
inline float3 lens(float2 q, float2 to, float px, constant Frame &f, float3 cool, float3 warm) {
    float rr = dot(q, q), r = sqrt(rr), side = dot(q, to) / max(0.05, r), aa = max(px * 0.85, 0.001);
    float3 c = scene(-q * (0.33 + 0.55 * rr * rr) + float2(0, 0.01), px * (0.26 + 2.2 * rr * rr) + 0.001, f, cool, warm);
    c *= 1 - 0.80 * smoothstep(0.74, 0.96, r) * (0.75 - 0.25 * side);
    float toward = saturate(side), away = saturate(-side), thick = mix(0.022, 0.055, toward), w_edge = max(thick, aa);
    float edge = exp(-pow((r - 0.965 + thick) / w_edge, 2.0)) * (thick / w_edge), t3 = toward * toward * toward;
    c += (warm * 3.4 + cool * 0.6) * edge * t3 + cool * edge * (0.05 + 0.40 * pow(saturate(q.y), 3.0));
    // The prism: a fine band of all hues, away from the lamp, red outside.
    c += prism((r - 0.80) / 0.17) * smoothstep(1.0, 0.95, r) * (0.05 + 0.60 * away) * (0.7 + 0.5 * awake(f));
    float2 s = q - to * 0.68; s = float2(dot(s, to), dot(s, float2(-to.y, to.x)) * 0.6);
    float sw = max(0.082, aa), sg = (0.082 * 0.082) / (sw * sw);
    c += (warm + float3(0.9)) * 2.8 * sg * exp(-dot(s, s) / (sw * sw));
    return c;
}

/// A small drop, too small to find the dancer in it: dark on top, bright horizon, the lamp as a point and two lights of the city.
inline float3 bead(float2 q, float2 to, float2 chance, constant Frame &f, float3 cool, float3 warm) {
    float rr = dot(q, q), r = sqrt(rr), side = dot(q, to) / max(0.05, r); float3 other = light_of(fract(chance.x * 7), true, f) * (0.35 + awake(f));
    float3 c = inky(f) * (0.5 + 2.0 * exp(-pow((q.y - 0.05) * 2.2, 2.0))) + cool * 0.22 * smoothstep(0.35, -0.75, q.y) * smoothstep(1.0, 0.6, r);
    float edge = smoothstep(0.55, 0.85, r) * smoothstep(1.05, 0.9, r), toward = saturate(side); c *= 1 - 0.6 * edge;
    c += (warm * 2.0 + cool * 0.5) * edge * toward * toward + cool * edge * 0.18 + other * edge * saturate(-side) * 1.3;
    float2 s = q + to * 0.52, g = q - to * 0.60, h = q - float2(0.35 * (chance.y - 0.5), 0.16); return c + warm * 3.2 * exp(-dot(s, s) * 14) + (warm + float3(0.9)) * 1.4 * exp(-dot(g, g) * 26) + other * 2.0 * exp(-dot(h, h) * 20);
}

/// One large drop, d the way from its middle, own its radius, run how far it moves while the shutter is open.
inline float4 drop(float2 d, float own, float run, float soft, float2 chance, float2 way, Fall r, constant Frame &f, float3 cool, float3 warm, bool whole) {
    if (abs(d.x) > own * 1.4 + soft || abs(d.y) > own * 1.4 + run + soft) return 0;
    // A push stretches it, and it rings like a bell until it's round again. Large ones ring slowly.
    float w = 15 * pow(0.03 / own, 0.7), wave = r.hard * (0.17 * exp(-r.shake * 4.2) * cos(r.shake * w) + 0.020 * sin(f.time.x * w * 0.5 + chance.x * 40));
    float2 e = own * float2(1 - 0.5 * wave, 1 + wave);
    if (whole) e *= 1 + r.hard * 0.028 * sin(3 * atan2(d.y, d.x) + f.time.x * w * 0.37 + chance.y * 30) * (0.4 + exp(-r.shake * 3));
    // Its water stays the same, so a long drop is a thin one.
    float thin = own / (own + run); e.x *= mix(0.42, 1.0, sqrt(thin));
    float2 n = float2(d.x / e.x, d.y / (e.y + run)); float l = length(n), edge = (soft + 1.4 * f.view.y) / own;
    if (l > 1 + edge) return 0;
    float far = length(way), gold = exp(-far * far * 12); float2 to = way / max(1e-4, far);
    float fast = whole ? smoothstep(0.66, 0.34, thin) : smoothstep(0.86, 0.45, thin); float4 c = 0;
    if (fast < 1) {
        float2 q = n * min(1.0, 0.999 / max(l, 1e-3));
        c = float4(whole ? lens(q, to, 2 * f.view.y / own, f, cool, warm) : bead(q, to, chance, f, cool, warm), 1) * smoothstep(1 + edge, 1 - edge, l) * 0.97 * (1 - fast);
    }
    // Too fast for the eye: one thread of light, a little to the side of the lamp, in a breath of silver.
    if (fast > 0) {
        float ends = saturate(1 - n.y * n.y), x = n.x - 0.30 * sign(to.x), line = exp(-x * x * 16), body = exp(-n.x * n.x * 3.2);
        c += float4((warm * line * (0.10 + 1.0 * gold) + (cool * 0.8 + hue(chance.x * 5, f) * 0.35) * (line * 0.75 + body * 0.18)) * ends * ends, body * ends * 0.10) * fast * (0.30 + 0.70 * thin);
    }
    return c;
}

/// One layer of large drops, in cells like the small ones. Premultiplied.
inline float4 pearls(float2 p, Fall r, float depth, float2 cell, float share, float2 size, float soft, float key, constant Frame &f, float3 cool, float3 warm, bool whole) {
    float2 q = layer(p, depth, f); float x = q.x / cell.x, column = floor(x), rows = 160 / (depth * cell.y);
    float u = (q.y + r.y / depth) / cell.y + hash11(column * 1.37 + key) * 7, row = floor(u);
    float3 h = hash23(float2(column + key * 31, row - rows * floor(row / rows)));
    if (h.z > share) return 0;
    float big = h.z / share, own = mix(size.x, size.y, big * big), run = min((whole ? 0.010 : 0.014) * abs(r.v) / depth, 0.26 * cell.y);
    float2 d = float2(x - column - 0.5 - (h.x - 0.5) * 0.6, u - row - 0.5 - (h.y - 0.5) * 0.4) * cell;
    return drop(d, own, run, soft, h.xy, lamp_seen(f) - p, r, f, cool, warm, whole && f.view.w > 0.55 && own > 0.0066);
}

// MARK: - The water they stand on

/// Rings where rain has met the water. at is a place on it, grain how much of it one pixel covers. xy the slope, z how bright.
inline float3 rings(float2 at, Fall r, float cell, float often, float grain, float key) {
    float2 q = at / cell + key, id = floor(q); float3 h = hash23(id + key * 7);
    float age = r.y * often + h.z * 5, hit = floor(age); age -= hit; float3 g = hash23(float2(hit + 3, h.x * 71 + h.y * 37));
    float2 d = (q - id - 0.5 - (g.xy - 0.5) * 0.36) * cell; float l = length(d) + 1e-5, reach = cell * 0.34 * (0.6 + 0.4 * g.z), at_r = reach * sqrt(age), wide = max(cell * 0.022 * (0.6 + age), grain);
    float x = (l - at_r) / wide; if (abs(x) > 4) return 0;
    float fade = (1 - age) * (1 - age) * min(1.0, cell * 0.02 / grain) * smoothstep(0.0, 0.04, age), wave = cos(x * 2.0) * exp(-x * x * 0.45);
    return float3(d / l * wave, exp(-x * x * 1.4)) * fade;
}

inline float3 water(float2 p, Fall r, constant Frame &f, texture2d<float> noise, float3 cool, float3 warm, bool fine) {
    float hz = f.veil.z, below = max(1e-4, hz - p.y), s = 0.2 / below, here = 0.2 / max(0.02, hz - f.veil.w), t = f.time.x, open = mix(min(awake(f), 0.42), awake(f), arrives(float2(p.x, hz + below), f)), turned = wave(float2(p.x, hz + below), f);
    float2 at = float2(p.x * s - f.eye.x * 0.8 * (s - here), 0.9 * s); float grain = 2 * f.view.y * s * s / 0.2 * 0.9 * 0.5, far = 1 / (1 + pow(grain * 60, 2.0));
    float3 ring = rings(at, r, 0.21, 1.7, grain, 1.3); if (fine) ring += rings(at, r, 0.125, 2.3, grain, 5.7) * 0.8 + rings(at, r, 0.31, 1.1, grain, 9.1);
    float2 swell = !fine ? look(at * float2(0.55, 0.35) + float2(0.011 * t, 0.3), noise).rb - 0.5 : float2(look(at * float2(0.55, 0.35) + float2(0.011 * t, 0.3), noise).r, look(at * float2(0.45, 0.60) + float2(0.5, -0.009 * t), noise).r) - 0.5;
    float2 slope = (swell * 0.55 * far + ring.xy * 0.9) * smoothstep(0.0, 0.010, below);
    float broken = mix(0.35 + 1.3 * smoothstep(0.30, 0.75, look(float2(at.x * 0.55, at.y * 1.4) + float2(0.2, 0.006 * t), noise).r + slope.y * 0.6), 0.80 + 0.8 * slope.y, max(smoothstep(0.06, 0.26, below) * 0.85, smoothstep(0.016, 0.002, below)));
    // What it mirrors: the night above the horizon …
    float3 ink = inky(f), c = ink * (0.10 + 1.1 * exp(-abs(below + slope.y * 0.05) * 7.0));
    // … the lamp and the city, as long roads of light that every wave breaks …
    float2 l = lamp_seen(f); float bent = p.x - l.x + slope.x * (0.012 + 0.10 * below), deep = below - (l.y - hz) + slope.y * 0.10, wide = 0.008 + 0.042 * below;
    float3 roads = warm * exp(-bent * bent / (wide * wide)) * (exp(-deep * deep * 60) * 1.5 + 0.38 * exp(-abs(deep) * 2.2));
    float2 q = float2(p.x + f.eye.x / 14 + slope.x * (0.010 + 0.09 * below), below + slope.y * 0.03);
    for (int i = 0; i < (fine ? 3 : 2); i++) {
        Light b = bulb(q.x, i, open, f); if (b.on <= 0) continue;
        float w = min(b.r * 0.8 + 0.035 * below, 0.30 * ROWS[i].x), x = b.at.x / w, y = q.y - b.at.y;
        roads += light_of(b.hue, i > 1, f) * b.on * exp(-x * x) * (y < 0 ? exp(y * 60) : exp(-y * (i < 2 ? 6.5 : 10.0))) * 0.80;
    }
    roads += haze(float2(q.x, below * 0.6), open, turned, f) * 0.9; c += roads * broken;
    Bow b = bow(f); if (b.on > 0.004) c += arch(float2(p.x + slope.x * 0.05, 2 * hz - p.y + slope.y * 0.06), b, f).rgb * 0.26 * broken * exp(-below * 2.0);
    // … the rings, which take the colour of what they cross …
    c += (cool * (0.12 + 0.08 * f.mood.x) + warm * exp(-bent * bent * 26) * 0.5 + roads * 1.6 + hue(at.x * 0.13 + 0.5, f) * 0.12 * open) * ring.z * (0.6 + 0.8 * saturate(ring.y * 2 + 0.3)) * smoothstep(0.0, 0.05, below);
    // … and whoever dances on it.
    for (int i = 0; i < crowd(f); i++) {
        float4 h = i == 0 ? f.head : f.heads[i], s = i == 0 ? f.feet : f.steps[i];
        float there = i == 0 ? f.dancer.w : h.w; if (there < 0.02 || abs(p.x - h.x) > 0.34) continue;
        float line = min(s.y, s.w) - 0.032, down = line - p.y;
        if (fine && down > -0.01 && line + down < h.y + 0.26) {
            float t = i == 0 ? f.dancer.z : max(0.2, h.y + 0.08 - min(s.y, s.w));
            float2 rp = float2(p.x + slope.x * (0.004 + 0.05 * down), line + 0.03 + down + slope.y * 0.04);
            float2 gnd = (s.xy + s.zw) * 0.5, hip = float2(mix(h.x, gnd.x, 0.40), mix(h.y, gnd.y, 0.48)), neck = h.xy - float2(0, h.z * 1.25);
            float4 ha = f.trail[i * 32], hb = f.trail[i * 32 + 16];
            float2 hl = i == 0 ? f.hands[0].xy : ha.z >= 0 ? ha.xy : h.xy + t * float2(-0.20, -0.46);
            float2 hr = i == 0 ? f.hands[1].xy : hb.z >= 0 ? hb.xy : h.xy + t * float2(0.20, -0.46);
            float fd = min(limb(rp, h.xy, hip, 0.085 * t, 0.080 * t), min(limb(rp, hip, s.xy, 0.055 * t, 0.028 * t), limb(rp, hip, s.zw, 0.055 * t, 0.028 * t)));
            fd = min(fd, min(limb(rp, neck + t * float2(-0.11, -0.05), hl, 0.038 * t, 0.026 * t), limb(rp, neck + t * float2(0.11, -0.05), hr, 0.038 * t, 0.026 * t)));
            float soft = 0.006 + 0.10 * max(0.0, down);
            c = mix(c, ink * 0.10, smoothstep(soft, -soft, fd) * there * 0.80);
        }
        if (down < 0.06 && down > -0.08) {
            float2 z = (p - s.xy + float2(0, 0.035)) * float2(1, 2.6); c *= 1 - 0.75 * there * exp(-dot(z, z) * 1500);
            z = (p - s.zw + float2(0, 0.035)) * float2(1, 2.6); c *= 1 - 0.75 * there * exp(-dot(z, z) * 1500);
        }
    }
    return c;
}

// MARK: - Behind the dancer

float4 back(float2 p, constant Frame &f, texture2d<float> noise) {
    Fall r = falling(f); bool fine = f.view.w > 0.55; float t = f.time.x, hz = f.veil.z, on = power(f), open = mix(min(awake(f), 0.42), awake(f), arrives(p, f)), turned = wave(p, f);
    float3 cool = silver(f), warm = amber(f) * on, deep = mix(float3(0.0012, 0.0024, 0.0080), f.colours[0].rgb, 0.4), ink = inky(f), c;
    float2 q = layer(p, 8, f) - lamp(f); float d = length(q); Bow b = bow(f); float4 a = float4(0, 0, 0, 1);

    if (p.y < hz) c = water(p, r, f, noise, cool, warm, fine);
    else {
        // A night that is space: ink, with a river of cloud that goes from violet to teal, and stars.
        float2 s = layer(p, 60, f); float up = p.y - hz;
        float4 n1 = look(turn(0.5) * s * float2(0.42, 0.80) + float2(0.13, t * 0.0012), noise), n2 = fine ? look(turn(-0.3) * s * 1.3 + n1.rg * 0.16 + 0.4, noise) : n1.grab;
        float n3 = fine ? look(turn(1.1) * s * 3.1 + n2.rg * 0.12 + 0.7, noise).r : n2.g * 0.7;
        float across = dot(s - float2(0.10, 0.24), float2(0.80, -0.60)), along = dot(s, float2(0.60, 0.80)), river = exp(-across * across * 34) * smoothstep(0.30, 0.85, n1.r * 0.50 + n2.r * 0.32 + n3 * 0.18);
        c = deep * 0.55 + ink * (0.10 + 1.15 * exp(-up * 5.0)) + mix(BLUES[2], BLUES[4], saturate(0.30 + along * 1.5 + (n2.g - 0.5))) * river * (1 + 1.2 * sin(turned * 3.14159)) * (0.030 + 0.070 * f.mood.x) + cool * river * river * 0.05;
        float2 star = stars(s, 30, 0.40, f.view.y * 2.2, t * 0.6), dust = fine ? stars(turn(0.4) * s + 3, 74, 0.45, f.view.y * 1.8, t * 0.4) : float2(0);
        c += (mix(cool, hue(star.y * 3, f), 0.45) * star.x * (0.25 + 0.75 * star.y * star.y) * 0.8 + cool * dust.x * 0.16 * (0.4 + 2 * river)) * smoothstep(0.06, 0.28, up) * (1 + 0.8 * f.mood.w);
        // The city on the other shore, its glow in the mist, and every light out of focus.
        float2 k = float2(p.x + f.eye.x / 14, up); c += haze(k, open, turned, f) * (0.7 + 0.6 * n2.r) + ink * exp(-up * 30) * 1.2 * n2.r;
        if (up < 0.16) {
            float2 back = fine ? houses(k, 0.034, 0.120, 3.3, open) : float2(0), front = houses(k + float2(0.013, 0), 0.047, 0.070, 8.7, open);
            c = mix(c, c * 0.55 + ink * 0.10, back.x * 0.8) + mix(warm, hue(k.x * 2, f), 0.45) * back.y * 0.20; c = mix(c, c * 0.35 + deep * 0.2, front.x * 0.9) + mix(warm, hue(k.x * 2 + 0.3, f), 0.25) * front.y * 0.34;
        }
        float4 lights = city(k, 0, fine ? 5 : 4, 0.0016, 1.0, open, turned, f); c = c * (1 - lights.a) + lights.rgb;
        if (b.on > 0.004) { a = arch(p, b, f); c = c * a.a + a.rgb * (0.13 + 0.16 * n1.r * n1.r + 0.05 * n2.r) * smoothstep(-0.02, 0.10, up); }
        // The post, its bow, and the hood that hangs from it. A little out of focus, like everything over there.
        float2 h = q - float2(-0.017, 0.030); float post = smoothstep(0.0034, 0.0006, abs(q.x + 0.034)) * step(q.y, 0.030);
        if (h.y > 0) post = max(post, smoothstep(0.0032, 0.0006, abs(length(h) - 0.017)));
        post = max(post, smoothstep(0.0032, 0.0006, abs(q.x)) * step(0.012, q.y) * step(q.y, 0.030)); post = max(post, smoothstep(0.0085, 0.0040, abs(q.x + 0.034)) * smoothstep(0.022, 0.004, up));
        c = mix(c, deep * 0.5 + warm * 0.04 * exp(-d * 18), 0.92 * post);
    }
    // The lamp itself is tiny and white. What's large is its glow in the wet air: white, gold, amber, and a breath of rose where the blue air takes over.
    float down = -q.y / max(1e-4, d), under = smoothstep(-0.55, 0.45, down), cone = smoothstep(0.35, 0.85, down); float2 o = q * float2(1, q.y > 0 ? 1.2 : 0.82); float halo = length(o), glows = 0.35 + 0.65 * on;
    c += (float3(1.0, 0.66, 0.30) * 1.5 * exp(-halo * 95) + warm * 0.80 * exp(-halo * 34)) * on * mix(0.45, 1.0, under) + warm * (0.15 * exp(-halo * 13) + 0.20 * cone * exp(-halo * 9)) * smoothstep(hz - 0.03, hz + 0.05, p.y);
    c += float3(1.0, 0.26, 0.20) * 0.030 * exp(-halo * 12) * glows;
    // A pale ring around it, as the moon has one in wet air. It makes room for the rainbow.
    c += prism((halo - 0.062) / 0.036) * 0.024 * glows * (1 - saturate(b.on * 1.6));
    float2 cap = float2(q.x, q.y - 0.0050) / float2(0.0165, 0.0115); float hood = smoothstep(1.10, 0.86, length(cap)) * smoothstep(-0.10, 0.12, cap.y);
    c = mix(c, deep * 0.6 + warm * 0.16 * smoothstep(0.35, 0.0, cap.y), hood);
    float2 bulb = q / float2(1.25, 1.0); c += float3(1.0, 0.80, 0.55) * on * 13 * exp(-dot(bulb, bulb) / (0.0046 * 0.0046)) * (1 - hood);

    // Rain, from mist to drops. It catches the lamp close to it, a light of the city now and then, and in the rainbow every drop shows the one colour that belongs to its place.
    float lit = exp(-d * d * 30) * (0.45 + 0.75 * cone), some = 0.30 + 0.70 * exp(-d * 3.5); float2 x; float3 split = b.on > 0.004 && p.y > hz ? min(a.rgb, 1.0) * 5.0 : float3(0);
    if (fine) { x = sheet(p, r, 5.0, float2(0.0095, 0.08), 0.80, 0.0009, 1, f); c += x.x * (cool * 0.24 * some + warm * lit * 0.8 + split); }
    if (fine) { x = sheet(p, r, 3.2, float2(0.0155, 0.10), 0.75, 0.0011, 2, f); c += x.x * (mix(cool * 0.8, light_of(x.y, true, f), 0.30 * open) * 0.55 * some + warm * lit * 1.3 + split); }
    x = sheet(p, r, 2.5, float2(0.022, 0.128), 0.70, 0.0014, 3, f); c += x.x * (mix(cool * 0.8, light_of(x.y, true, f), 0.55 * open) * 0.95 * some + warm * lit * 1.8 + split);
    float4 near = pearls(p, r, 2.0, float2(0.042, 0.100), 0.62, float2(0.0021, 0.0052), 0.0004, 5, f, cool, warm, false); c = c * (1 - near.a) + near.rgb;
    near = pearls(p, r, 1.25, float2(0.088, 0.160), 0.55, float2(0.0045, 0.0145), 0.0005, 4, f, cool, warm, true); c = c * (1 - near.a) + near.rgb;
    return float4(c, 1);
}

// MARK: - Around the dancer

/// Splashes of one size where the rain meets the body. d is the distance from the outline, e the nearest place on it, n the way out.
/// x drops in the air, y the place where it hit, z a number of its own for the hue.
inline float3 splashes(float d, float2 e, float2 n, Fall r, float cells, float tall, float often, float dot0, float wild, float key, int count) {
    if (d > tall * 1.9 * wild) return 0;
    float2 id = floor(e * cells + key); float3 h = hash23(id + key * 17);
    float2 c = (id - key + 0.5 + (h.xy - 0.5) * 0.20) / cells, along = float2(-n.y, n.x), off = e - c;
    // It fades in and out as the outline wanders through its cell, so nothing pops while they dance.
    float s = dot(off, along) * cells, here = smoothstep(0.56, 0.26, abs(dot(off, n)) * cells) * smoothstep(0.43, 0.28, abs(s)); if (here <= 0) return 0;
    float age = r.y * often + h.z * 7, hit = floor(age); age -= hit;
    float3 g = hash23(float2(hit, h.x * 91 + h.y * 53)); if (g.z > 0.88) return 0;
    float2 rel = n * d + along * (s / cells); float size = tall * (0.45 + 0.90 * g.x) * wild;
    float foot = d < dot0 * 4.5 ? exp(-(d * d * 1.6 + s * s / (cells * cells) * 0.35) / (dot0 * dot0 * 3)) * exp(-age * 5) * 1.3 : 0;
    if (length(rel) > size * age * (2.4 + 1.4 * age) + 2.6 * dot0) return float3(0, foot * here, g.y);
    float old = max(0.0, age - min(0.07, 0.022 * abs(r.v))), light = 0, maxO2 = 6.1 * dot0 * dot0;
    for (int i = 0; i < count; i++) {
        float a = (i - (count - 1) * 0.5) * (2.0 / count) + (fract(g.y * (7.3 + i * 3.1)) - 0.5) * 0.6, v = 0.55 + 0.85 * fract(g.x * (5.1 + i * 2.7));
        // Thrown up, slower and slower, then down again. A short thread of water follows each drop.
        float a2 = a * a; float2 way = n * (1 - a2 * (0.5 - a2 * 0.0417)) + along * a * (1 - a2 * (0.1667 - a2 * 0.0083));
        float2 at = size * (way * v * (1.7 * age) - float2(0, 1.35 * age * age)), was = size * (way * v * (1.7 * old) - float2(0, 1.35 * old * old));
        float2 ab = at - was, o = rel - was; float ab2 = dot(ab, ab), k = saturate(dot(o, ab) / max(1e-8, ab2)); o -= ab * k;
        float o2 = dot(o, o); if (o2 >= maxO2) continue;
        float small = dot0 * (0.55 + 0.80 * fract(g.z * (9 + i * 5))) * (0.60 + 0.40 * k); small /= 1 + 0.22 * sqrt(ab2) / small;
        float z = max(0.0, 1 - 0.30 * o2 / (small * small)); light += z * z * z * (0.25 + 0.75 * k);
    }
    return float3(light * smoothstep(1.0, 0.55, age) * smoothstep(0.0, 0.05, age) * here, foot * here, g.y);
}

/// Spray: grains too small to follow, dense at the body and gone a finger's width away.
inline float spray(float2 p, float prob, Fall r, float cells, float px, float key) {
    if (prob < 0.01) return 0;
    float2 q = p * cells + key, id = floor(q); float3 h = hash23(id);
    if (fract(h.z * 7.7 + h.x) >= prob) return 0;
    float age = fract(r.y * 9 + h.z * 13);
    float2 g = (q - id - 0.5 - (h.xy - 0.5) * 0.7) / cells; float size = 1.35 * px * (0.8 + 0.6 * h.x);
    return exp(-dot(g, g) / (size * size)) * smoothstep(0.0, 0.2, age) * smoothstep(1.0, 0.5, age) * (0.3 + 1.1 * h.y);
}

/// Water that lets go under an arm and falls with the rain, longer the faster it goes.
inline float drips(float2 p, float d, Fall r, float px) {
    float prob = 0.70 * exp(-max(0.0, d) / 0.020); if (prob < 0.02) return 0;
    float2 cell = float2(0.0145, 0.040), q = p / cell; float column = floor(q.x); q.y += r.y / cell.y * 0.8 + hash11(column + 4) * 7; float row = floor(q.y), rows = 128 / cell.y; float3 h = hash23(float2(column, row - rows * floor(row / rows)) + 71);
    if (h.z >= prob) return 0;
    float2 o = (q - float2(column, row) - 0.5 - (h.xy - 0.5) * float2(0.6, 0.4)) * cell; float run = min(0.009 * abs(r.v), 0.008), size = px * (1.3 + 1.0 * h.y);
    float along = saturate(0.5 - 0.5 * o.y / (run + size)); size *= mix(1.0, 0.45 + 0.65 * along, saturate(run / size)); o.y = max(0.0, abs(o.y) - run);
    return exp(-dot(o, o) / (size * size)) * mix(1.0, along * along, saturate(run / size)) * (0.35 + 0.65 * h.x) * smoothstep(0.0, 0.25, prob - h.z) * smoothstep(0.0, 0.004, d);
}

inline void trail_seg(float2 p, float2 p_lo, float2 p_hi, float4 a, float4 b, int k, thread float &best_d2, thread float2 &best_zw, thread int &best_k) {
    if (a.z < 0 || b.z < 0 || max(a.w, b.w) < 0.35) return;
    if (any(min(a.xy, b.xy) > p_hi) || any(max(a.xy, b.xy) < p_lo)) return;
    float2 v = b.xy - a.xy, o = p - a.xy; float t = saturate(dot(o, v) / max(1e-6, dot(v, v))); o -= v * t;
    float d2 = dot(o, o); if (d2 < best_d2) { best_d2 = d2; best_zw = mix(a.zw, b.zw, t); best_k = k; }
}

/// Water off the hands. What they throw stays in the air where they threw it, first as a thread, then as drops, and its light grows older with it.
inline float3 thrown(float2 p, constant Frame &f, float px, bool fine) {
    int nh = hands(f); bool two_seg = fine && nh <= 2;
    float reach = two_seg ? 0.034 : 0.026, best_d2 = reach * reach;
    float2 p_lo = p - reach, p_hi = p + reach, best_zw = 0; int best_k = -1;
    for (int k = 0; k < nh; k++) {
        float4 box = f.reach[k];
        if (any(box != 0) && (any(box.xy > p_hi) || any(box.zw < p_lo))) continue;
        constant float4 *at = f.trail + k * 16;
        float4 a = at[0], b = at[4];
        if (max(a.w, b.w) >= 0.35) trail_seg(p, p_lo, p_hi, a, b, k, best_d2, best_zw, best_k);
        if (two_seg && best_d2 > 0.00012) {
            float4 c = at[9];
            if (max(b.w, c.w) >= 0.35) trail_seg(p, p_lo, p_hi, b, c, k, best_d2, best_zw, best_k);
        }
        if (best_d2 < 0.00009) break;
    }
    if (best_k < 0) return 0;
    float fast = smoothstep(0.35, 1.5, best_zw.y); if (fast <= 0.001) return 0;
    float wx = sqrt(best_d2), old = saturate(best_zw.x / (two_seg ? 0.95 : 0.45)), wide = 0.0040 + 0.014 * old;
    float2 q = p + float2(0, 0.030 * old * old); float drops = 0, prob = 0.95 * exp(-wx / wide);
    for (int i = 0; i < (two_seg ? 2 : 1); i++) {
        float cells = i == 0 ? 68 : 110; float2 g = q * cells + i * 7.3, id = floor(g); float3 h = hash23(id + 57);
        if (h.z >= prob) continue;
        g = (g - id - 0.5 - (h.xy - 0.5) * 0.6) / cells; float size = px * (i == 0 ? 1.5 + 1.3 * h.x : 1.3);
        drops += exp(-dot(g, g) / (size * size)) * smoothstep(0.0, 0.2, prob - h.z) * (0.4 + h.y);
    }
    // White gold at the hand, then ice, azure and a deep blue.
    float3 tint = mix(float3(1.0, 0.86, 0.66), hue(0.70 + 0.55 * old + 0.13 * (best_k / 2), f) * 1.35, smoothstep(0.02, 0.30, old));
    return tint * fast * (drops * (two_seg ? 2.4 : 2.9) + 0.10 * exp(-wx / 0.006)) * (1 - old) * (1 - old * 0.5) * smoothstep(reach, reach * 0.65, wx);
}

constant float4 SP_CFG[2] = { float4(22, 0.044, 3.4, 3), float4(44, 0.025, 5.5, 11) };

float4 aura(float d, float2 edge, float2 p, constant Frame &f, texture2d<float> noise) {
    // How far the nearest place on the outline moves while we go one step along it. Where two limbs meet it stands still or jumps, and no splash would keep its shape.
    float2 ex = dfdx(edge), ey = dfdy(edge), step1 = float2(dfdx(p.x), dfdy(p.y));
    if (d < -0.004) return 0;
    bool fine = f.view.w > 0.55; float px = max(f.view.y, 0.00045);
    float3 c = d > 0.0005 && d < (fine && hands(f) <= 2 ? 0.22 : 0.14) ? thrown(p, f, px, fine) : float3(0);
    if (d > (fine ? 0.064 : 0.040)) return float4(c, 0) * f.dancer.w;
    Fall r = falling(f); float3 cool = silver(f), warm = amber(f) * power(f);
    float2 lseen = lamp_seen(f), to = lseen - edge, n = (p - edge) / (d < 0 ? -max(1e-4, -d) : max(1e-4, d)); float up = smoothstep(-0.35, 0.75, n.y);
    // The rain comes from above, and it shines most where the lamp shines through it.
    float2 way1 = float2(-n.y, n.x); float even = dot(ex * way1.x / step1.x + ey * way1.y / step1.y, way1);
    float sure = smoothstep(0.45, 0.85, length(p - edge) / max(1e-4, abs(d))) * smoothstep(0.22, 0.50, even) * smoothstep(2.4, 1.6, even), above = sure * (0.18 + 0.82 * smoothstep(0.10, 0.50, up));
    float side = facing(d, edge, p, lseen, f), through = side * side * 2.0 / (0.55 + 6 * dot(to, to));
    float wave = 0; int nh = hands(f);
    for (int i = 0; i < nh; i++) {
        float4 h = f.trail[i * 16];
        if (h.z >= 0 && h.w > 0.15) {
            float2 g = edge - h.xy; float d2 = dot(g, g);
            if (d2 < 0.018) { float w = 1 - d2 / 0.018; wave = max(wave, w * w * w * smoothstep(0.15, 1.2, h.w)); if (wave > 0.85) break; }
        }
    }
    int me = 0, all = crowd(f);
    if (all > 1) { float best = abs(edge.x - f.head.x); for (int i = 1; i < all; i++) if (f.heads[i].w > 0.05) { float dx = abs(edge.x - f.heads[i].x); if (dx < best) { best = dx; me = i; } } }
    // Hues flow along the body: gold and amber towards the lamp, all the blues on the other side, silver on top. With the rainbow come its colours.
    float4 nval = look(edge * 0.55 + float2(0.02 * f.time.x, 0.1 - 0.03 * f.time.x), noise);
    float flow = nval.r, out = saturate(d / 0.045);
    float3 shine = mix(warm, mix(float3(1.0, 0.68, 0.30), float3(1.0, 0.30, 0.22), saturate(flow * 1.6 - 0.3)) * power(f), 0.30 + 0.5 * out), other = hue(0.36 + 0.42 * flow + 0.10 * out + 0.13 * me, f) * (0.45 + 0.6 * awake(f));
    float3 light = cool * (0.04 + 0.55 * up) + shine * through * (0.10 + 1.15 * up) + other * (1 - side) * (0.12 + 0.75 * up);
    // Harder rain splashes higher.
    float hard = saturate(abs(r.v) * 0.35), wild = (1 + 1.1 * wave + 0.8 * hard) * (1 - 0.22 * f.mood.w);
    float reach = (0.005 + 0.011 * up) * wild, prob = exp(-max(0.0, d) / reach);
    float dust = prob >= 0.02 ? spray(p, prob, r, fine ? 165 : 135, px, 0) : 0;
    if (above > 0.002) {
        float stays = 0.36 * smoothstep(0.66, 0.90, f.mood.x), a = (1 - f.mood.z) * 8;
        float bon = f.mood.z > 0 ? smoothstep(1.0, 1.8, a) * mix(1.0, stays, smoothstep(5.5, 8.0, a)) : stays;
        float bright = dot(light, float3(0.3, 0.5, 0.2)), vivid = 0.75 * bon;
        float3 sp = 0; int layers = fine ? 2 : 1;
        for (int L = 0; L < layers; L++) {
            float4 cfg = SP_CFG[L];
            float3 s = splashes(d, edge, n, r, cfg.x, cfg.y, cfg.z, (L == 0 ? 2.05 : 1.75) * px, wild, cfg.w, fine ? 3 : 2);
            float amt = s.x * 2.55 + s.y * 1.95;
            if (amt > 0.001) sp += (vivid > 0.004 ? mix(light, prism(s.z) * bright * 1.9, vivid) : light) * amt;
        }
        c += sp * above * (1 + 0.7 * hard);
    }
    c += light * dust * (fine ? 2.15 : 1.7) * (1 + 0.7 * hard);
    // Water on the edge itself, in patches, and the finest mist.
    if (abs(d) < 0.014) c += light * exp(-abs(d) * 420) * smoothstep(0.35, 0.8, nval.a) * 0.6;
    c += light * exp(-max(0.0, d) / (0.35 * reach + 0.002)) * smoothstep(0.062, 0.025, d) * 0.13;
    // What runs off again, from the arms and most from the hands.
    if (fine && n.y < 0.05 && d > 0.001 && d < 0.042 && edge.y > f.veil.w + 0.03) c += (cool * 0.6 + shine * through + other * 0.5) * drips(p, d, r, px) * 1.5 * smoothstep(0.05, -0.5, n.y) * (0.45 + 1.4 * wave) * smoothstep(f.veil.w + 0.03, f.veil.w + 0.12, edge.y);
    return float4(c, 0) * f.dancer.w;
}

// MARK: - In front of the lens

float4 front(float2 p, constant Frame &f, texture2d<float> noise) {
    if (abs(p.x) < f.view.x * 0.12) return 0;
    int side = p.x < 0 ? 0 : 1; bool fine = f.view.w > 0.55;
    Fall r = falling(f); float3 cool = silver(f), warm = amber(f) * power(f); float4 c = 0;
    // A few that hang right before the lens. Those of one side share a depth and a speed, so none ever meets another.
    int each = fine ? 3 : 2, all = crowd(f);
    float depth = side == 0 ? 0.50 : 0.625, right = side == 0 ? -1 : 1, many = 125 / depth, way = r.y / depth / 1.28 + (side == 0 ? 0.13 : 0.31);
    float run = min(0.009 * abs(r.v) / depth, 0.13); float2 lseen = lamp_seen(f);
    for (int i = 0; i < each; i++) {
        float u = way + (i + 0.16 * sin(i * 4.1 + side)) / each, n = floor(u); n -= many * floor(n / many); float3 h = hash23(float2(i + side * 3 + 11, n));
        float2 at = float2(right * f.view.x * (0.31 + 0.12 * h.x), 0.64 - fract(u) * 1.28) - f.eye.xy / depth + f.eye.xy, d = p - at;
        if (abs(d.x) > 0.058 || abs(d.y) > 0.058 + run) continue;
        // Small in front of people, gone in front of Juju.
        float room = smoothstep(0.40, 0.56, length(at - f.juju.xy) / max(0.05, f.juju.w)), beside = 1;
        for (int k = 0; k < all; k++) { float4 who = k == 0 ? float4(f.head.xyz, f.dancer.w) : f.heads[k]; beside = min(beside, mix(1.0, smoothstep(0.9, 2.1, abs(at.x - who.x) / max(0.02, who.z * 1.6)), who.w * smoothstep(who.y + 0.16, who.y + 0.06, at.y))); }
        float own = mix(0.040, 0.017, saturate(fract(i * 0.62 + side * 0.4) + 0.3 * (h.z - 0.5))) * room * mix(0.28, 1.0, beside); if (own < 0.003) continue;
        float4 one = drop(d, own, run, 0.0008, h.xy, lseen - at, r, f, cool, warm, fine && own > 0.0066); c = c * (1 - one.a) + one;
    }
    return c;
}

} }
SPACE_WORLD(rain)
