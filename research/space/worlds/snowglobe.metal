// name: Snow Globe
// for: Christmas
// colours: #060A1C #1C4180 #A4D2E6 #FFAE48 #F6F5F0
// ground: none
// echoes: 0
//
// You stand inside a snow globe that floats through space, next to a cabin with a light in the window. From far to near:
// stars, northern light, one small world with a village on its bright side, a comet that flies like a sleigh, the glass with its frost,
// firs, snow at five depths. One warm light, from the window on the left. Snow settles on whoever holds still.
// It falls with the way flown (time.z), not with the clock, so it hangs still in the air while the song holds its breath.
#include "Space.h"

namespace space { namespace snowglobe {

constant float2 MIDDLE = float2(0, 0.018);  // the globe in the view
constant float GLASS = 0.474;

// MARK: - The shake

/// Seconds since the drop, 99 when there is none.
inline float since(constant Frame &f) { return f.mood.z > 0.002 ? (1 - f.mood.z) * 8 / max(0.5, f.beat.w) : 99; }
/// How far the globe is tilted, in radians, s seconds after somebody shook it: 5 degrees within 80 ms, then back over the middle and out, less each time.
/// What hangs or lies loose in it gets a later s, so it stays behind.
inline float jolt(float s) { return s <= 0 || s > 20 ? 0 : 0.100 * smoothstep(0.0, 0.08, s) * exp(-1.6 * s) * cos(7.0 * (s - 0.08)); }
/// Total globe shake at delay `lag`: strong jolt on the drop, playful mini-shake when two hands meet, and gentle sway when people dance hard.
inline float shake(constant Frame &f, float s, float lag) {
    float t = jolt(s - lag);
    if (f.touch.z >= 0 && f.touch.z < 6.0) t += jolt(f.touch.z - lag) * 0.42 * f.touch.w;
    return t;
}

constant float FLAT = -0.27 - 0.018;                 // the snow in the globe. It never moves, whoever jumps on it
constant float2 WINDOW = float2(-0.222, -0.155);     // the window of the cabin in the view, where all the warm light comes from

// MARK: - The people

struct One { float2 mid; float tall; float3 head; float4 feet; float sure; };
inline int people(constant Frame &f) { return clamp(int(f.people.x + 0.5), 1, 4); }
/// 0 over any active face, 1 well clear of all faces. Vectorized across all four dancers with zero loops.
inline float face_clear(float2 p, constant Frame &f, float inner, float outer) {
    float4 hx = float4(f.head.x, f.heads[1].x, f.heads[2].x, f.heads[3].x);
    float4 hy = float4(f.head.y, f.heads[1].y, f.heads[2].y, f.heads[3].y);
    float4 hr = max(float4(0.01), float4(f.head.z, f.heads[1].z, f.heads[2].z, f.heads[3].z));
    float4 sure = f.people.x > 1.5 ? step(float4(0.5, 1.5, 2.5, 3.5), f.people.x) * float4(f.dancer.w, f.heads[1].w, f.heads[2].w, f.heads[3].w) : float4(f.dancer.w, 0, 0, 0);
    float4 dx = p.x - hx, dy = p.y - hy, dist = sqrt(dx * dx + dy * dy) / hr;
    float4 c = mix(float4(1.0), smoothstep(float4(inner), float4(outer), dist), sure);
    c.xy = min(c.xy, c.zw);
    return min(c.x, c.y);
}
inline One person(int i, constant Frame &f) {
    if (i == 0) return { f.dancer.xy, max(0.2, f.dancer.z), f.head.xyz, f.feet, f.dancer.w };
    float2 low = (f.steps[i].xy + f.steps[i].zw) * 0.5, top = f.heads[i].xy;
    return { mix(low, top, 0.66), max(0.2, (top.y - low.y) * 1.12), f.heads[i].xyz, f.steps[i], f.heads[i].w };
}
/// Everybody at once, one person in each lane: how surely they're there, and the places of their feet.
struct All { float4 sure, leftX, leftY, rightX, rightY; };
inline All everybody(constant Frame &f) {
    constant float4 *a = f.steps; float4 n = f.people.x > 0.5 ? step(float4(0.5, 1.5, 2.5, 3.5), f.people.x) * float4(f.heads[0].w, f.heads[1].w, f.heads[2].w, f.heads[3].w) : float4(f.dancer.w, 0, 0, 0);
    return { n, float4(a[0].x, a[1].x, a[2].x, a[3].x), float4(a[0].y, a[1].y, a[2].y, a[3].y), float4(a[0].z, a[1].z, a[2].z, a[3].z), float4(a[0].w, a[1].w, a[2].w, a[3].w) };
}
/// Whose body this is. Everybody is a line from between the feet to the head.
inline int nearest_one(float2 p, constant Frame &f) {
    if (f.people.x < 1.5) return 0;
    All a = everybody(f); float4 headX = float4(f.heads[0].x, f.heads[1].x, f.heads[2].x, f.heads[3].x), headY = float4(f.heads[0].y, f.heads[1].y, f.heads[2].y, f.heads[3].y), footX = (a.leftX + a.rightX) * 0.5, footY = (a.leftY + a.rightY) * 0.5, tall = max(headY - footY, 0.1);
    float4 far = abs(p.x - mix(footX, headX, saturate((p.y - footY) / tall))) / tall + step(a.sure, float4(0.05)) * 9;
    int i = far.y < far.x ? 1 : 0, j = far.w < far.z ? 3 : 2; return far[j] < far[i] ? j : i;
}

// MARK: - Lights

/// Fairy lights: soft red, gold, green, blue, violet.
constant float3 LAMPS[5] = { float3(1.0, 0.12, 0.09), float3(1.0, 0.58, 0.13), float3(0.10, 0.82, 0.24), float3(0.12, 0.40, 1.0), float3(0.58, 0.20, 1.0) };
/// How bright lamp n is. On every beat a light runs along the wire, 40 ms from lamp to lamp. All of them dim in the held breath.
inline float burns(int n, constant Frame &f) {
    float w = max(0.5, f.beat.w), ago = fract(f.beat.x - n * 0.04 * w) / w, runs = smoothstep(0.0, 0.05, ago) * smoothstep(0.45, 0.05, ago), s = since(f);
    float burst = s < 20 ? f.mood.z * f.mood.z * smoothstep(0.0, 0.12, s - 0.03 * (n % 12)) : 0;
    return (0.55 + 0.10 * sin(f.time.x * 1.7 + n * 2.4) + (0.30 + 0.90 * f.mood.x) * runs + 0.45 * burst) * (1 - 0.72 * f.mood.w);
}
inline float3 lamp(int n) { return LAMPS[((n % 5) + 5) % 5]; }
/// The colours of the northern light: green, turquoise, deep blue, blue with a little violet, and back again. Blue has the largest share.
inline float3 polar(float x) {
    const float3 hues[4] = { float3(0.05, 0.62, 0.44), float3(0.04, 0.50, 0.86), float3(0.05, 0.20, 0.92), float3(0.11, 0.16, 0.92) };
    x = (1 - abs(fract(x) * 2 - 1)) * 2.999; int i = int(x); return mix(hues[i], hues[i + 1 > 3 ? 3 : i + 1], smoothstep(0.0, 1.0, x - i));
}
/// The key of colour. It moves on every eight bars. When the song gets loud a new one runs over the picture, from the side the jolt came from.
inline float tone(float2 p, constant Frame &f) {
    float b = f.beat.y / 32, loud = smoothstep(0.66, 0.95, f.mood.x), s = since(f);
    if (s < 20) loud *= smoothstep(0.0, 0.25, s - (p.x + 0.30) * 1.6);
    return 0.11 * (floor(b) + smoothstep(0.95, 1.0, fract(b))) + 0.16 * loud;
}
/// One pure colour of the rainbow.
inline float3 prism(float x) { return saturate(abs(fract(x + float3(0, 0.667, 0.333)) * 6 - 3) - 1) * 0.92 + 0.08; }
/// White snow that flashes in one pure colour whenever a flake turns the right way.
inline float3 flash(float3 white, float own, constant Frame &f) {
    if (own == 0) return white;
    float k = pow(saturate(sin(f.time.x * (0.9 + 1.7 * fract(own * 7.7)) + own * 80)), 9.0);
    return mix(white, prism(own * 5.3) * 3.2, k);
}

// MARK: - Ice

/// One feather of ice that grows from (0, 0) along y. Barbs at 60 degrees, as ice does it, and finer ones on those.
inline float feather(float2 q, float size, float thin, float chance) {
    float along = q.y / size;
    if (along < -0.02 || along > 1) return 0;
    q.x += (chance - 0.5) * 0.7 * q.y * along;
    float a = abs(q.x), k = q.y - a * 0.577, base = k / size;
    float stem = smoothstep(thin * 1.6, 0.0, a) * (1 - along * 0.6);
    if (base < 0) return stem;
    float gap = max(size * 0.105, thin * 3.2), row = k / gap, side = q.x > 0 ? 0.5 : 0.0;
    float n = floor(row + side), off = abs(fract(row + side) - 0.5) * gap * 0.866, out = a * 1.155;
    float reach = size * 0.46 * (1 - base) * smoothstep(-0.02, 0.22, base) * (0.62 + 0.38 * hash11(n + chance * 91));
    float left = 1 - out / max(1e-5, reach);
    if (left <= 0) return stem;
    float barb = smoothstep(thin * 1.35, 0.0, off) * smoothstep(0.0, 0.35, left);
    float fine = max(gap * 0.55, thin * 2.6), hair = smoothstep(thin * 1.1, 0.0, abs(fract(a / fine) - 0.5) * fine) * smoothstep(gap * 0.42 * left, 0.0, off);
    return max(stem, max(barb * 0.85, hair * 0.5));
}

/// A snow crystal with six arms, r its size. Folded, so that one feather makes all of it.
inline float crystal(float2 q, float r, float thin, float chance) {
    q = abs(turn(chance * 6.28) * q);
    const float2 n = float2(-0.5, 0.8660254);
    q -= 2 * max(0.0, dot(q, n)) * n; q.y = abs(q.y);
    float along = q.x / r; if (along > 1) return 0;
    float k = q.x - q.y * 0.577, base = k / r, gap = max(r * (0.13 + 0.06 * chance), thin * 3), row = k / gap;
    float stem = smoothstep(thin * 1.5, thin * 0.2, q.y) * (1 - 0.5 * along);
    float reach = r * (0.20 + 0.26 * hash11(floor(row) + chance * 57)) * smoothstep(1.0, 0.35, base) * smoothstep(0.06, 0.4, base), out = q.y * 1.155;
    float barb = smoothstep(thin * 1.4, thin * 0.2, abs(fract(row) - 0.5) * gap * 0.866) * smoothstep(reach, reach * 0.6, out);
    float heart = smoothstep(thin * 1.4, 0.0, abs(q.x - r * 0.17)) * 0.7;
    return max(stem, max(barb * 0.85, heart));
}

/// Crystals on places in q that stay where they are. One grows when the edge comes near and shrinks when it leaves.
/// d is how far the edge is, out the way that leads away from it. share is how many places have one.
inline float freeze(float2 q, float d, float2 out, float reach, float cell, float share, float lean, float thin, float key) {
    float best = 0; float2 u = turn(lean) * q / cell - 0.5, i = floor(u);
    for (int y = 0; y < 2; y++) for (int x = 0; x < 2; x++) {
        float2 at = i + float2(x, y); float3 h = hash23(at + key);
        if (fract(h.x * 17.3 + h.z * 7.1) > share) continue;
        float2 way = (u - at - (h.xy - 0.5) * 0.5) * cell;       // from the middle of the crystal to here
        float away = d - dot(turn(-lean) * way, out);             // how far its middle is from the edge
        float grown = smoothstep(reach, reach * 0.15, abs(away + 0.002)), size = cell * (0.40 + 0.55 * h.z), here = length(way);
        if (here > size * grown || grown < 0.05) continue;
        best = max(best, crystal(way, size, thin, h.z) * smoothstep(size * grown, size * grown * 0.55, here) * (0.45 + 0.60 * h.y));
    }
    return best;
}

/// Feathers of frost that grow straight out of an edge, from places in q that stay where they are. A feather shrinks away when the edge leaves its place.
inline float2 ferns(float2 q, float d, float2 out, float cell, float tall, float share, float lean, float thin, float key) {
    if (d > tall * 1.2 || tall < thin * 3) return 0;
    float2 best = 0; float2 u = turn(lean) * q / cell - 0.5, i = floor(u), side = float2(-out.y, out.x);
    for (int y = 0; y < 2; y++) for (int x = 0; x < 2; x++) {
        float2 at = i + float2(x, y); float3 h = hash23(at + key);
        if (fract(h.x * 17.3 + h.z * 7.1) > share) continue;
        float2 way = turn(-lean) * ((u - at - (h.xy - 0.5) * 0.5) * cell);
        float size = tall * (0.30 + 0.90 * h.z * h.z) * smoothstep(0.80, 0.25, abs(d - dot(way, out)) / cell);
        if (size < thin * 3 || d > size) continue;
        float here = feather(float2(dot(way, side) + d * (h.y - 0.5) * 0.9, max(d, 0.0)), size, thin, h.y) * smoothstep(size, size * 0.3, d);
        if (here > best.x) best = float2(here, h.x);
    }
    return best;
}

/// What a place on a fir is like.
struct Fir { float cover, snow, light, tip; };

constant float TIER[13] = { 0.1400, 0.2209, 0.3002, 0.3777, 0.4532, 0.5267, 0.5979, 0.6666, 0.7325, 0.7952, 0.8540, 0.9081, 0.9556 }, SPAN[13] = { 0.3320, 0.3062, 0.2805, 0.2549, 0.2295, 0.2042, 0.1791, 0.1541, 0.1293, 0.1048, 0.0806, 0.0568, 0.0337 };
/// A fir, foot at (0, 0), one unit tall. Boughs fan out from the trunk in thirteen tiers and hang under their snow. The upper ones lie over the lower ones
/// and shade them, so it starts with the upper ones and stops as soon as a place is covered.
inline Fir fir(float2 q, float px, float key, int tiers, texture2d<float> noise) {
    Fir c = { 0, 0, 0, 0 };
    float grain = noise.sample(smooth_repeat, q * float2(2.3, 1.2) + key, level(0)).g, fine = noise.sample(smooth_repeat, q * float2(4.7, 3.3) + key * 1.7, level(0)).r, left = 1, dim = 1;
    int low = int(floor(13 * (1 - pow(saturate((0.99 - q.y) * 1.17647), 0.80))));
    for (int j = tiers - 1; j >= 0; j--) {
        int i = low + j; if (i < 0 || i > 12) continue;
        float k = i / 13.0, own = hash11(i * 3.7 + key * 11), y0 = TIER[i] + 0.010 * (own - 0.5) * (1 - k), R = SPAN[i] * (0.84 + 0.30 * own), down = y0 + 0.014 - q.y;
        if (down < 0 || down > 0.86 * R + 0.03 || abs(q.x) > R * 1.25) continue;
        float u = q.x / (R * clamp(down / (0.60 * R), 0.30, 1.0)) * 3.1 + own * 5; int first = int(floor(u - 0.5));
        for (int m = 1; m >= 0; m--) {
            int n = first + m; float2 h = hash22(float2(n, i * 7 + key * 31));
            float to = (n + 0.5 + 0.55 * (h.x - 0.5) - own * 5) / 3.1; if (abs(to) > 1.06) continue;
            float front = sqrt(max(0.0, 1 - to * to)); float2 a = float2(to, -(0.40 + 0.26 * front) * (1 + 0.5 * k)) * R * (0.70 + 0.46 * h.y), v = q - float2(0, y0 + (h.x - 0.5) * 0.10 * R);
            float along = dot(v, a) / dot(a, a); if (along < 0 || along > 1.12) continue;
            float2 e = v - a * (along - 0.10 * along * along); float wide = R * (0.15 + 0.09 * h.x) * (0.45 + 0.95 * along) * sqrt(saturate(1.06 - along)) * 1.35 + 0.004;
            float gap = length(e) - wide * (0.62 + (0.55 * grain + 0.45 * fine) * (e.y < 0 ? 1.0 : 0.55)); if (gap > 0.032) continue;
            float in = smoothstep(px, -px, gap);
            if (in > 0) {
                float top = mix(1.08 - along * 1.05, 0.52 + 0.5 * e.y / wide, smoothstep(0.20, 0.75, abs(to))), is = left * in;
                c.cover += is; c.snow += is * smoothstep(0.34, 0.58, top + 0.55 * (fine - 0.5) + 0.22 * (h.y - 0.5)); c.tip += is * along;
                c.light += is * dim * (0.30 + 0.70 * smoothstep(0.05, 0.65, along)) * (0.72 + 0.28 * h.y) * (0.75 + 0.35 * saturate(top));
                left *= 1 - in; if (left < 0.02) return c;
            }
            float shade = saturate(1 - gap / 0.032); dim *= 1 - 0.55 * shade * shade * (1 - in);
        }
    }
    // What's left is the dark inside of the tree.
    float in = left * smoothstep(px, -px, abs(q.x) - (0.012 + 0.17 * smoothstep(0.10, 0.20, q.y) * (0.6 + 0.8 * grain)) * (1.0 - q.y)) * step(q.y, 1.0);
    c.cover += in; c.light += in * 0.20 * dim; return c;
}
/// Lamps on wires that hang around a fir. rgb what they send, on snow about three times as much as on needles.
inline float3 wires(float2 q, float tall, float lean, float snow, int key, constant Frame &f) {
    if (q.y < 0.04 || q.y > 0.96) return 0;
    float3 c = 0; float v = (q.y + lean * q.x + 0.5 * q.x * q.x) * 6.2, u = q.x * 8.4 + 20; float2 i = floor(float2(u, v) - 0.5);
    for (int y = 0; y < 2; y++) for (int x = 0; x < 2; x++) {
        float2 at = i + float2(x, y), h = hash22(at + key * 13); int n = int(at.x) + int(at.y) * 2 + key;
        float2 o = (float2(u, v) - at - 0.5 - (h - 0.5) * float2(0.62, 0.40)) * float2(1 / 8.4, 1 / 6.2) * tall; float far = dot(o, o), size = 0.0016 + 0.0010 * h.x; if (far > 0.00117 || h.y < 0.12) continue;
        c += lamp(n) * burns(n, f) * ((0.45 + 0.55 * h.y) * smoothstep(size * 1.5, size * 0.6, sqrt(far)) * 3.4 + exp(-far * 13000) * 0.50 + max(0.0, exp(-far * 3000) - 0.03) * (0.05 + 0.42 * snow));
    }
    return c;
}

/// The four firs: x place, y height, z how far their foot is above the snow, w a number of their own.
constant float4 WOOD[4] = { float4(-0.207, 0.305, 0.052, 0.1), float4(-0.124, 0.212, 0.040, 0.23), float4(0.170, 0.175, 0.056, 0.32), float4(0.232, 0.275, 0.046, 0.8) };
/// One fir with its lamps in the light of the place, premultiplied. dangle: how far lamps and top still swing.
inline float4 tree(int i, float2 g, float px, int tiers, float gold, float dangle, float3 sky, constant Frame &f, texture2d<float> noise) {
    float4 w = WOOD[i]; float2 stand = float2(g.x - w.x, g.y - FLAT - w.z) / w.y;
    if (abs(stand.x) > 0.05 + 0.35 * (1 - stand.y) || stand.y > 1.02 || stand.y < -0.02) return 0;
    float hangs = dangle * stand.y * 0.9; stand.x += (0.012 * sin(f.time.x * 0.8 + i) - dangle * 1.3) * stand.y * stand.y;
    Fir t = fir(stand, px * 0.8 / w.y, w.w, tiers, noise); if (t.cover < 0.01) return 0;
    t.snow /= t.cover; t.light /= t.cover; t.tip /= t.cover;
    float3 warm = f.colours[3].rgb, snow = f.colours[4].rgb, blue = f.colours[1].rgb; float side = smoothstep(0.22, -0.22, i > 1 ? stand.x : -stand.x);
    float3 needles = float3(0.005, 0.022, 0.017) * (0.5 + 1.3 * t.tip) + sky * 0.012, white = blue * 0.26 + (snow * 0.30 + sky * 0.34) * t.light;
    float3 c = mix(needles, white * (0.45 + 0.55 * t.light), t.snow) * (i & 1 ? 1.0 : 0.75) + warm * float3(1, 0.72, 0.45) * gold * side * (0.05 + 0.55 * t.snow) * t.light;
    c += wires(float2(stand.x - hangs, stand.y), w.y, i & 1 ? 0.26 : -0.26, t.snow * t.light, i, f) * (0.35 + 0.65 * t.light);
    return float4(mix(c, blue * 0.22 + sky * 0.07, i == 0 ? 0.42 : 0.10), 1) * t.cover;
}

// MARK: - Snow

struct Flake { float2 way; float3 chance; float there; };

/// The flake nearest to here in one depth of snow. fall is in cells for every unit flown. The grid repeats after 1024, where the clocks wrap.
inline Flake flake(float2 p, float cells, float fall, float share, float key, constant Frame &f) {
    float2 q = p * cells;
    float column = floor(q.x), own = hash11(column + key), steps = round(fall * (0.75 + 0.5 * own) * 1024);
    q.y += steps / 1024 * f.time.z + own * 17;
    float2 i = float2(column, floor(q.y)), g = fract(q) - 0.5;
    i.y -= steps * floor(i.y / steps);
    float3 h = hash23(i + key); float t = f.time.x; if (h.z > share) return { float2(9), h, 0 };
    g -= (h.xy - 0.5) * 0.5 + 0.10 * float2(sin(t * (0.5 + h.x) + h.y * 6.28), cos(t * (0.4 + h.y) + h.x * 6.28));
    return { g / cells, h, saturate((share - h.z) * 7) };
}
/// One depth of soft snow. x light, y a number of its own.
inline float2 flakes(float2 p, float cells, float fall, float share, float r, float soft, float key, constant Frame &f) {
    Flake k = flake(p, cells, fall, share, key, f);
    float size = r * (0.55 + 0.8 * k.chance.x); if (dot(k.way, k.way) > size * size) return 0;
    return float2(smoothstep(size, size * (1 - soft), length(k.way)) * k.there, k.chance.y);
}

/// Air inside the globe: slow gusts, a vortex when hands meet, and a whirl around each hand that moves fast.
/// xy the way it carries a flake, z how much snow the hands stir up here.
inline float3 air_group(float2 p, float4 h0, float4 h1, float4 h2, float4 h3) {
    float4 vx = p.x - float4(h0.x, h1.x, h2.x, h3.x), vy = p.y - float4(h0.y, h1.y, h2.y, h3.y);
    float4 valid = step(float4(0.0), float4(h0.z, h1.z, h2.z, h3.z));
    float4 spd = float4(h0.w, h1.w, h2.w, h3.w), d2 = vx * vx + vy * vy;
    float4 k = max(float4(0.0), 1 - d2 * 11) * valid, e = saturate(1 - d2 * 15) * valid;
    float4 swirl = k * k * k * smoothstep(0.1, 2.0, spd) * float4(-0.95, 0.95, -0.95, 0.95);
    float4 stir = e * e * e * smoothstep(0.22, 1.5, spd);
    return float3(dot(-vy, swirl), dot(vx, swirl), dot(stir, float4(1.0)));
}
inline float3 air(float2 p, constant Frame &f, float rich) {
    float t = f.time.x, move = 1 + 0.70 * f.mood.y;
    float3 way = float3(0.036 * move * sin(p.y * 7.5 + p.x * 2 + t * 0.23), 0.024 * move * sin(p.x * 9 - p.y * 2 - t * 0.19 + 1), 0);
    if (rich == 0) return way;
    if (f.touch.z >= 0 && f.touch.z < 3.5) {
        float2 tv = p - f.touch.xy; float td2 = dot(tv, tv);
        if (td2 < 0.14) {
            float tk = max(0.0, 1 - td2 * 7.14), fade = exp(-f.touch.z * 1.6) * f.touch.w;
            way += float3(float2(-tv.y, tv.x) * tk * tk * fade * 0.95, tk * tk * fade * 0.85);
        }
    }
    if (f.people.x > 1.5) {
        way += air_group(p, f.trail[0], f.trail[16], f.trail[32], f.trail[48]);
        if (f.people.x > 2.5) way += air_group(p, f.trail[64], f.trail[80], f.trail[96], f.trail[112]);
    } else {
        float4 a0 = f.trail[0], a1 = f.trail[16];
        float2 v0 = p - a0.xy; float d0 = dot(v0, v0);
        if (d0 < 0.09 && a0.z >= 0) { float k = max(0.0, 1 - d0 * 11), e = saturate(1 - d0 * 15); way += float3(float2(-v0.y, v0.x) * k * k * k * smoothstep(0.1, 2.0, a0.w) * -0.95, e * e * e * smoothstep(0.22, 1.5, a0.w)); }
        float2 v1 = p - a1.xy; float d1 = dot(v1, v1);
        if (d1 < 0.09 && a1.z >= 0) { float k = max(0.0, 1 - d1 * 11), e = saturate(1 - d1 * 15); way += float3(float2(-v1.y, v1.x) * k * k * k * smoothstep(0.1, 2.0, a1.w) * 0.95, e * e * e * smoothstep(0.22, 1.5, a1.w)); }
    }
    way.z = min(way.z, 1.5); return way;
}

/// Snow that was shaken up. It circles the middle of the globe on a drum. x the half behind everybody, y the half in front, which runs the other way.
inline float2 storm(float2 p, float s, float drum, float around, float r, float key, bool both) {
    float x = p.x / drum; if (abs(x) > 0.985) return 0;
    float a = asin(x), run = (1 - exp(-s * 0.55)) * 5.2 + s * 0.12, deep = sqrt(1 - x * x), rows = around / (6.2831853 * drum), lifts = (1 - exp(-s * 1.4)) * 0.45 * rows - s * 0.05 * rows, calms = 1.8 * exp(-s * 1.6) * deep; float2 sum = 0;
    for (int k = both ? 0 : 1; k < 2; k++) {
        float side = k * 2 - 1, y = p.y + 0.018 * side * deep, v = y * rows - lifts + k * 0.5, n = floor(v), own = hash11(n + key + k * 31);
        float u = (a * side + run * (0.75 + 0.5 * own)) / 6.2831853 * around + own * 7, m = floor(u); m -= around * floor(m / around);
        float3 h = hash23(float2(m, n + 200) + key + k * 31); float rises = smoothstep(0.0, 0.25, -0.30 + s * 1.7 + 0.2 * h.x - y); if (h.z > 0.60 || rises <= 0) continue;
        float2 g = (float2((fract(u) - 0.5) * deep, fract(v) - 0.5) - (h.xy - 0.5) * 0.52 * float2(deep, 1)) / rows;
        float size = r * (0.8 + 0.4 * k) * (0.45 + h.x * h.x), fast = min(1 + calms, max(1.0, 0.24 / (rows * size))), lean = 0.25 * (h.y - 0.5) - 0.12 * side; g += float2(-g.y, g.x) * lean; g.x /= fast;
        float d2 = dot(g, g); if (d2 < size * size) sum[k] = smoothstep(size, size * 0.1, sqrt(d2)) * rises * (0.5 + 0.5 * h.y);
    }
    return sum;
}

// MARK: - The small world

/// A small world far away: a crisp bright edge on one side, deep night on the other, and in the night a delicate cluster of warm village lights and three tiny silhouettes.
inline float4 village(float2 q, float r, float px, float lit, float3 sky, constant Frame &f, texture2d<float> noise) {
    float2 n = q / r; float h = length(n), one = px / r * 0.85; if (h > 1.55) return 0;
    float3 warm = f.colours[3].rgb, snow = f.colours[4].rgb, blue = f.colours[1].rgb, ice = f.colours[2].rgb;
    const float2 to = float2(0.80, 0.60); float ball = smoothstep(1 + one, 1 - one, h), z = sqrt(max(0.0, 1 - h * h)), side = dot(n, to);
    float4 c = float4((ice * 0.35 + snow * 0.25 + sky * 0.35) * exp(-max(0.0, h - 1) * 11) * (1 - ball) * smoothstep(-0.05, 0.95, side) * 0.85, 0);
    if (ball <= 0) return c;
    float hills = noise.sample(smooth_repeat, n * 0.16 + 0.37, level(0)).r - 0.5, day = smoothstep(0.06, 0.56, side * 0.98 + z * 0.05 + hills * 0.16);
    float3 g = blue * 0.045 + sky * (0.024 + 0.03 * hills) + (snow * 0.66 + ice * 0.26 + sky * 0.14) * day * (0.85 + 0.55 * hills) + (snow * 1.15 + ice * 0.50) * pow(1 - z, 4.5) * smoothstep(0.05, 0.85, side) * 1.45;
    float2 v = (n - float2(-0.26, 0.22)) * float2(1.0, 1.45); float town = exp(-dot(v, v) * 8.5);
    g += warm * float3(1, 0.80, 0.58) * town * 0.30 * lit * (1 - 0.65 * day);
    for (int i = 0; i < 3; i++) {
        float2 u = (n - (i == 0 ? float2(-0.44, 0.20) : i == 1 ? float2(-0.22, 0.30) : float2(-0.08, 0.16))) / (i == 1 ? 0.095 : 0.078); float edge = one * 11;
        float wall = smoothstep(edge, -edge, max(abs(u.x) - 0.78, abs(u.y + 0.42) - 0.44));
        float roof = smoothstep(edge, -edge, max(abs(u.x) - 1.04 * (1 - u.y), -u.y));
        g = mix(g, blue * 0.04 + float3(0.008, 0.012, 0.025), wall * 0.92);
        g = mix(g, blue * 0.28 + snow * 0.40 + sky * 0.20, roof * 0.88);
        g += warm * lit * 2.4 * smoothstep(edge, -edge, max(abs(u.x) - 0.26, abs(u.y + 0.44) - 0.22));
    }
    float2 e = n * 11.5, j = floor(e); float3 w = hash23(j + 23); float2 o = e - j - 0.5 - (w.xy - 0.5) * 0.58;
    g += warm * float3(1, 0.72 + 0.28 * w.x, 0.45 + 0.45 * w.y) * exp(-dot(o, o) * 38) * step(w.z, 1.15 * town + 0.04) * (0.55 + 1.8 * w.x) * (1 - day) * 1.85 * lit;
    return c * (1 - ball) + float4(g, 1) * ball;
}

/// The cabin: logs, a roof deep in snow, lamps under the eaves, one large window with somebody home. q from the middle of its foot, in heights.
inline float4 cabin(float2 q, float px, float lit, float3 sky, constant Frame &f, texture2d<float> noise) {
    float a = abs(q.x + 0.045); if (a > 0.170 || q.y < -0.03 || q.y > 0.27) return 0;
    float3 warm = f.colours[3].rgb, snow = f.colours[4].rgb, blue = f.colours[1].rgb;
    float lumps = noise.sample(smooth_repeat, float2(q.x * 1.1, 0.77), level(0)).r, slope = 0.128 + 0.60 * (0.140 - a);
    float2 w = q - float2(0.003, 0.066); float away = length(w * float2(1, 1.1));
    // Round logs, dark, with the light of the window running along them, and their sawn ends at the corner.
    float row = q.y / 0.0165 + 0.12 * lumps, round = 2 * fract(row) - 1, log1 = sqrt(max(0.0, 1 - round * round)), grain = noise.sample(smooth_repeat, float2(q.x * 1.4 + floor(row) * 0.37, q.y * 9), level(0)).g;
    float3 wood = float3(0.034, 0.018, 0.012) * (0.25 + 0.75 * log1) * (0.45 + 0.9 * grain) + (blue * 0.030 + sky * 0.012) * log1 * smoothstep(-0.2, 0.9, round);
    wood += warm * float3(1, 0.62, 0.36) * (0.34 * exp(-away * 34) + 0.05 * exp(-away * 12)) * log1 * (0.35 + 0.9 * grain) * lit;
    float2 ends = float2(q.x - 0.064, (fract(row) - 0.5) * 0.0165); float saw = length(ends);
    float4 c = float4(wood, 1) * smoothstep(px, -px, max(a - 0.111, q.y - slope));
    c = mix(c, float4((float3(0.052, 0.028, 0.017) * (0.6 + 0.7 * grain) + blue * 0.030) * (0.45 + 0.55 * smoothstep(0.0, 0.0065, saw - ends.y)) + warm * 0.035 * lit, 1), smoothstep(px, -px, saw - 0.0074 * (0.85 + 0.25 * hash11(floor(row)))) * step(q.y, 0.135) * step(0.002, q.y));
    // The window: a room with a candle, curtains to both sides, frost in the corners of the panes.
    float2 e = abs(w); c.rgb = mix(c.rgb, float3(0.060, 0.030, 0.016) + warm * 0.08 * lit, smoothstep(px, -px, max(e.x - 0.0385, e.y - 0.0370)));
    float bars = smoothstep(0.0011, 0.0011 + px, e.x) * smoothstep(0.0011, 0.0011 + px, abs(w.y - 0.006)), glass = smoothstep(px, -px, max(e.x - 0.0335, e.y - 0.0320));
    float2 flame = w - float2(0.0125, -0.0135); float candle = exp(-dot(flame * float2(1.5, 0.8), flame * float2(1.5, 0.8)) * 60000) * (1 + 0.12 * sin(f.time.x * 9.1 + 2 * sin(f.time.x * 4.3)));
    float room = 0.46 + 0.62 * exp(-dot(flame, flame) * 1500) + 0.22 * smoothstep(-0.03, 0.03, w.y), hem = 0.0205 + 0.0075 * smoothstep(0.02, -0.03, w.y) + 0.0010 * sin(w.y * 300), cloth = smoothstep(hem - 0.002, hem + 0.002, e.x);
    float3 inside = warm * float3(1, 0.80, 0.46) * room * 1.9; inside = mix(inside, float3(0.52, 0.10, 0.045) * room * (0.75 + 0.35 * sin(e.x * 1500)), cloth * 0.72);
    inside += warm * float3(1, 0.92, 0.66) * candle * 5; inside = mix(inside, float3(0.30, 0.13, 0.05), smoothstep(px, -px, max(abs(flame.x) - 0.0022, abs(flame.y + 0.0115) - 0.0080)) * 0.75);
    float2 corner = float2(0.0168 - abs(e.x - 0.0170), 0.0160 - abs(abs(w.y - 0.003) - 0.016)); float rime = smoothstep(0.0065, 0.0, min(corner.x, corner.y) + 0.007 * (grain - 0.4)) * smoothstep(0.030, 0.012, corner.x + corner.y);
    inside = mix(inside, (snow * 0.7 + warm * 0.6) * (0.6 + 0.6 * room), rime * 0.45);
    c.rgb = mix(c.rgb, mix(float3(0.050, 0.024, 0.012), inside * lit, bars), glass);
    float sill = 0.0050 + 0.0030 * lumps; sill = smoothstep(px, -px, max(e.x - 0.0425, abs(w.y + 0.0385 - 0.0035 * (1 - pow(min(1.0, e.x / 0.043), 4.0))) - sill)); c = mix(c, float4(snow * 0.34 + blue * 0.2 + warm * float3(1, 0.8, 0.6) * 0.65 * smoothstep(-0.045, -0.034, w.y) * lit, 1), sill);
    // Under the eaves it's dark, with lamps on a wire. Every one lights the snow and the wood around it.
    c.rgb *= 1 - 0.72 * exp(-max(0.0, slope - q.y) * 120);
    float3 glows = 0; float u = (q.x + 0.2) / 0.0200; int first = int(floor(u - 0.5));
    for (int i = 0; i < 2; i++) {
        int n = first + i; float x1 = (n + 0.5 + 0.35 * (hash11(n * 1.7) - 0.5)) * 0.0200 - 0.2, a1 = abs(x1 + 0.045); if (a1 > 0.136) continue;
        float2 o = q - float2(x1, 0.128 + 0.60 * (0.140 - a1) - 0.0070 - 0.0050 * hash11(n * 3.1)); float far = dot(o, o);
        glows += lamp(n) * burns(n, f) * (smoothstep(0.0040, 0.0016, length(o * float2(1, 0.8))) * 3.2 + exp(-far * 14000) * 0.55 + 0.24 * pow(saturate(1 - far / 0.00042), 2.0));
    }
    // The chimney, then icicles and the snow on the roof: heavy, with soft lumps, blue in its own shade.
    float2 ch = float2(abs(q.x - 0.026), q.y - 0.212); float brick = fract(q.y / 0.0060 + 0.2) > 0.18 ? 1.0 : 0.55;
    c = mix(c, float4((float3(0.060, 0.026, 0.020) * (0.6 + 0.7 * grain) * brick + sky * 0.012 + blue * 0.02) * (0.55 + 0.45 * smoothstep(0.012, -0.012, q.x - 0.026)), 1), smoothstep(px, -px, max(ch.x - 0.0125, ch.y)) * step(0.15, q.y));
    c = mix(c, float4(blue * 0.34 + snow * 0.32 + sky * 0.16, 1), smoothstep(px, -px, max(ch.x - 0.0140, max(-ch.y - 0.0010 - 0.0020 * lumps, ch.y - 0.0085 * sqrt(saturate(1 - pow(ch.x / 0.0145, 4.0)))))));
    float ic = q.x / 0.0072, own = hash11(floor(ic) + 3), hangs = slope - q.y, long1 = 0.004 + 0.026 * own * own * own, thick = 0.0022 * (1 - hangs / long1), tip = abs(fract(ic) - 0.5) * 0.0072;
    if (hangs > 0 && hangs < long1 && a < 0.136) c = mix(c, float4(blue * 0.30 + sky * 0.25 + snow * (0.12 + 0.5 * smoothstep(0.0012, 0.0, abs(tip - thick * 0.4))) + warm * 0.20 * exp(-away * 12) * lit, 1), smoothstep(px, -px, tip - thick) * 0.8);
    float deep = (0.026 + 0.016 * lumps) * sqrt(saturate((0.146 - a) / 0.032)), lay = (q.y - slope + 0.002) / max(1e-4, deep), lid = smoothstep(px, -px, abs(q.y - slope + 0.002 - deep * 0.5) - deep * 0.5) * step(a, 0.146);
    float2 dent = q * float2(2.6, 5.0); float soft = noise.sample(smooth_repeat, dent, level(0)).r - noise.sample(smooth_repeat, dent + float2(0.03, 0.06), level(0)).r;
    float top = smoothstep(-0.05, 1.0, saturate(lay) + soft * 0.55); float2 g = f.view.w > 0.55 ? glint(q, 210, 0.28, f.time.x * 0.12 + f.eye.x * 8, f) : 0;
    c = mix(c, float4(blue * mix(0.30, 0.42, top) + sky * 0.10 + (snow * 0.40 + sky * 0.22) * top * top + warm * 0.10 * (1 - lay) * exp(-away * 9) * lit + g.x * prism(g.y * 9) * 1.1 * top, 1), lid);
    c.rgb += glows * c.a * (0.55 + 0.9 * lid);
    return c;
}

// MARK: - The comet

/// It climbs, dips and climbs again like a sleigh, with small lights running ahead of it and gold dust behind.
inline float3 comet(float2 q, float u, float flip, float px, constant Frame &f) {
    if (u <= 0 || u >= 1) return 0;
    q.x *= flip;
    float2 v = q - float2(0.04, -0.30); float far = length(v);
    if (abs(far - 0.66) > 0.085) return 0;
    float a = atan2(v.y, v.x), head = mix(2.35, 0.55, u), behind = (a - head) * 0.66, off = far - 0.66 - 0.010 * sin(a * 12);
    float3 gold = f.colours[3].rgb, white = f.colours[4].rgb, c = 0; float t = f.time.x;
    if (behind > 0) {
        float wide = 0.0016 + 0.013 * behind, fade = exp(-behind * 7);
        c += mix(white, gold, saturate(0.25 + behind * 9)) * exp(-off * off / (wide * wide)) * fade * 1.5 + gold * exp(-abs(off) / (0.004 + 0.05 * behind)) * fade * 0.28;
        // Dust that stays where it was lost, sinks and goes out. Two sizes.
        for (int k = f.view.w > 0.55 ? 0 : 2; k < 2; k++) {
            float cells = k ? 260 : 140, sunk = off + behind * behind * 0.10 + behind * 0.012 * k;
            float2 g = turn(0.5 + k) * float2(a * 0.66, sunk) * cells, i = floor(g); float3 h = hash23(i + 9 + k * 30);
            float grain = smoothstep(0.34, 0.05, length(fract(g) - 0.5 - (h.xy - 0.5) * 0.4)) * step(h.z, 0.30) * (0.35 + 1.3 * h.x * h.x) * exp(-pow(sunk / (0.004 + 0.075 * behind), 2.0));
            c += mix(gold, white, 0.25 * h.y) * grain * exp(-behind * 4.6) * (1 + 0.9 * sin(t * (6 + 7 * h.x) + h.y * 6.28)) * (k ? 1.6 : 2.2);
        }
    }
    float d2 = behind * behind + off * off;
    c += white * exp(-d2 / 1.1e-5) * 6 + gold * exp(-d2 / 1.0e-4) * 1.6 + gold * exp(-sqrt(d2) * 55) * 0.35;
    for (int i = 1; i < 5; i++) {
        float2 o = float2(behind + 0.008 + 0.0088 * i, off - 0.0020 * sin(t * 15 + i * 1.7));
        c += (gold * 0.7 + white * 0.4) * exp(-dot(o, o) / max(2.4e-6, px * px * 0.5)) * 2.2;
    }
    return c * smoothstep(0.0, 0.08, u) * smoothstep(1.0, 0.9, u);
}

/// Stars, a hundred faint ones for every bright one, in clusters. x light, y a number of its own.
inline float2 night(float2 p, float px, float t) {
    float2 q = p * 34, i = floor(q); float3 h = hash23(i + 17); float crowd = 0.5 + 0.5 * sin(i.x * 0.37 + 2.1 * sin(i.y * 0.23 + 1.3)) * sin(i.y * 0.31 + 1.7 * sin(i.x * 0.19));
    if (h.z > 0.12 + 0.55 * crowd * crowd) return 0;
    float own = fract(h.z * 91.7), bright = 0.05 + 0.22 * own * own + 0.8 * pow(own, 20.0), size = max(px * 0.8, 0.0007 + 0.0010 * bright); float2 o = (q - i - 0.5 - (h.xy - 0.5) * 0.7) / 34;
    return float2(exp(-dot(o, o) / (size * size)) * bright * (1 - 0.35 * (0.5 + 0.5 * sin(t * (1 + h.x * 3) + h.y * 6.28))) * 1.6, h.x);
}

// MARK: - Behind the dancer

float4 back(float2 p, constant Frame &f, texture2d<float> noise) {
    float t = f.time.x, px = f.view.y * 2, s = since(f), hush = f.mood.w, rich = f.view.w > 0.55 ? 1 : 0;
    float3 deep = f.colours[0].rgb, blue = f.colours[1].rgb, ice = f.colours[2].rgb, warm = f.colours[3].rgb, snow = f.colours[4].rgb;

    // The globe. Snow and lamps are looser than the glass: they follow later, so for a moment they lean the other way.
    float tilt = shake(f, s, 0), sway = tilt * 10, loose = shake(f, s, 0.10) - tilt, dangle = shake(f, s, 0.16) - tilt, drop = f.mood.z;
    float2 g = turn(tilt) * (layer(p, 1.7, f) - MIDDLE - float2(0.30 * tilt, 0.05 * abs(tilt)));
    float r = length(g), x = r / GLASS, in = smoothstep(px, -px, r - GLASS), x4 = x * x * x * x, x16 = x4 * x4 * x4 * x4;
    float2 toward = g / max(r, 1e-4), o = mix(p * 1.02, p - toward * GLASS * 0.16 * x16, in) + float2(0.15 * tilt, 0);

    // The light of the drop leaves from the star on the tallest tree and runs over everything else.
    float2 top1 = g - float2(0.232 + 0.0033 * sin(t * 0.8 + 3) - dangle * 0.20, FLAT + 0.321); float r1 = length(top1);
    float here = s < 20 ? smoothstep(0.0, 0.10, s - 0.36 * r1) : 1, bang = drop * drop * drop * here, energy = s < 20 ? mix(min(f.mood.x, 0.40), f.mood.x, here) : f.mood.x;

    // The snow on the ground: a disc seen from a little above, and the snow under it that lies against the glass.
    const float flat = FLAT, wide = 0.3765;
    float across = g.x / wide, bow = sqrt(max(0.0, 1 - across * across));
    float hills = 0.010 * sin(g.x * 11 + 0.6) + 0.006 * sin(g.x * 23 + 2), top = flat + 0.062 * bow + hills * bow - loose * g.x + 0.05 * abs(loose), front = flat - 0.080 * bow;
    float ground = smoothstep(-px, px, top - g.y) * in;

    // Night, darker towards the bottom, with northern light in two soft folds. Nobody sees it where the snow lies.
    float2 a = layer(o, 24, f);
    float3 c = deep * (0.9 + 0.8 * a.y) + blue * 0.09 * smoothstep(-0.4, 0.5, a.y);
    float fold = noise.sample(smooth_repeat, float2(a.x * 0.36 + t * 0.004, t * 0.003), level(0)).r - 0.5;
    float north = (0.31 + 0.20 * energy + 0.18 * bang) * (1 - 0.6 * hush), hue = tone(p, f) + 0.20 + a.x * 0.36 + t * 0.006 + 0.25 * fold, lit = (1.0 + 0.5 * bang) * (1 - 0.72 * hush);
    float3 sky = polar(hue + 0.10) * (0.35 + 0.65 * north);

    // Light in the air: gold around the window, which flickers like a fireplace and stays lit when everything else holds its breath.
    All all1 = everybody(f); float4 mids = (all1.leftX + all1.rightX) * 0.5; float middle = dot(mids, all1.sure) / max(0.01, dot(all1.sure, float4(1))), room = dot(abs(mids - middle), all1.sure) / max(1.0, dot(all1.sure, float4(1)));
    float2 v = (p - float2(middle + 0.03, f.dancer.y - 0.02)) / float2(0.24 + 0.5 * room, 0.40), sun = WINDOW - MIDDLE, toSun = (g - sun) * float2(1, 1.15);
    float halo = exp(-dot(v, v) * 1.5) * f.dancer.w, away1 = length(toSun), home = (0.92 + 0.05 * sin(t * 2.3) * sin(t * 3.7 + 1) + 0.03 * sin(t * 7.9) + 0.18 * bang) * (1 + 0.10 * hush);
    float beams1 = rich > 0 && away1 < 0.30 ? noise.sample(smooth_repeat, toSun / max(away1, 1e-3) * 0.21 + float2(0.3, 0.13 + t * 0.004), level(0)).r * smoothstep(0.30, 0.18, away1) : 0.0, gold = exp(-away1 * mix(11.5, 6.5, beams1)) * home;
    float shines = (0.26 + 0.34 * smoothstep(0.45, 0.9, energy) + 1.2 * bang) * (1 - 0.85 * hush);
    // Firs at the far edge, and the cabin in front of them.
    float4 near1 = 0;
    if (in > 0 && g.y < 0.090 && g.y > top - 0.03 && abs(g.x) > 0.075) {
        bool busy = rich == 0 || (s > 0.15 && s < 2.5), left = g.x < 0;   // nobody counts boughs in a storm
        int tiers = rich == 0 ? 2 : busy ? 3 : 4; float near = exp(-away1 * 5.5) * home;
        // The star on the tallest tree is cut like glass, with a light inside.
        if (r1 < 0.018) {
            float a1 = atan2(top1.x, top1.y) / 1.2566371 + 0.5, k = (fract(a1) - 0.5) * 1.2566371, edge1 = 0.0125 * 0.42 / (0.42 * cos(k) + 1.15 * abs(sin(k)) * 0.98), facet = (fract(a1) > 0.5 ? 1.0 : 0.62) + 0.6 * exp(-r1 * r1 / 1.2e-5);
            float is = smoothstep(px * 0.8, -px * 0.8, r1 - edge1); near1 = float4(is * (warm * float3(1, 0.86, 0.52) * (0.75 + 1.5 * shines) + snow * 0.35 * shines) * facet, is);
        }
        near1 += (1 - near1.a) * tree(left ? 1 : 3, g, px, tiers, near, dangle, sky, f, noise);
        // The cabin stands between the two trees on the left.
        if (left && near1.a < 0.99) near1 += (1 - near1.a) * cabin(g - float2(sun.x, flat + 0.047), px * 0.8, home, sky, f, noise);
        if (near1.a < 0.99) near1 += (1 - near1.a) * tree(left ? 0 : 2, g, px, tiers, near, dangle, sky, f, noise);
    }

    if (ground < 1 && near1.a < 0.995) {
        float4 w = village(layer(p, 4.5, f) - float2(0.184, 0.324), 0.050, px, lit, sky, f, noise);
        if (w.a < 0.999) {
            float fold2 = 0.16 * sin(a.x * 13 - t * 0.06) + 0.10 * sin(a.x * 29 + t * 0.09 + fold * 6), height = a.y - 0.09 - 0.34 * fold - 0.06 * fold2 + 0.4 * a.x * a.x, second = height - 0.17 + 0.30 * fold2;
            if (height > -0.055) {
                float rays = noise.sample(smooth_repeat, float2((a.x + 0.4 * fold) * 1.9 + t * 0.006, a.y * 0.07), level(0)).r;
                float fine = rich > 0 ? noise.sample(smooth_repeat, float2((a.x + 0.4 * fold) * 4.6 - t * 0.008, 0.7 + a.y * 0.05), level(0)).r : 0.5, beams = rays * rays * (0.45 + 1.1 * fine);
                float curtain = smoothstep(-0.055, 0.045, height) * exp(-max(0.0, height) * 8.5) * (0.16 + 1.7 * beams), veil = smoothstep(-0.08, 0.06, second) * exp(-max(0.0, second) * 9) * (0.15 + 1.2 * beams);
                c += north * (curtain * polar(hue + 0.05 + 1.05 * max(0.0, height)) + veil * 0.62 * polar(hue + 0.34 + 1.2 * max(0.0, second)));
            }
            // Stars, warm and cold ones, and a few that flash in a pure colour.
            float2 far = rich == 0 ? 0 : night(layer(o, 60, f) + 3.1, px * 1.1, t);
            if (far.x > 0.004) c += (1 - 0.9 * smoothstep(0.86, 0.97, x) * in) * far.x * 1.6 * mix(starlight(far.y), prism(far.y * 7), 0.25);
            // Other worlds are only lights, far away. The comet passes in front of them.
            float2 l1 = layer(o, 14, f); float3 l2 = float3(length_squared(l1 - float2(-0.205, 0.225)), length_squared(l1 - float2(-0.105, 0.345)), length_squared(l1 - float2(-0.232, 0.105)));
            c += warm * lit * dot(exp(-l2 * float3(1.04e5, 1.56e5, 3.1e5)) * 1.6 + exp(-sqrt(l2) * float3(120, 170, 220)) * 0.30, float3(1));
            float every = 9.5, trip = f.time.y / every + 0.86, number = floor(trip), run = fract(trip) * every / 3.4;
            float2 track = layer(o, 9, f);
            if (s < 20) c += comet(track + float2(0, 0.03), s / 3.2 + 0.05, 1, px, f) * 1.3 * smoothstep(0.0, 0.12, drop);
            else c += comet(track + float2(0, 0.07 * hash11(number + 8) - 0.02), run, hash11(number + 3) > 0.5 ? 1 : -1, px, f);
        }
        c = c * (1 - w.a) + w.rgb;
    }

/// A little cold light behind the dancer, kept softer right behind faces so bloom never veils skin.
    float fClear = in > 0 ? face_clear(p, f, 1.0, 2.1) : 1.0;
    c += in * halo * (0.55 + 0.45 * fClear) * (blue * 0.42 + ice * 0.05) * (0.45 + 0.12 * energy + 0.24 * bang) * (1 - 0.5 * hush);

    c += in * warm * float3(1, 0.76, 0.52) * gold * 0.42;
    float2 rises = g - float2(sun.x + 0.026, flat + 0.047 + 0.216);
    if (rises.y > 0 && rises.y < 0.30 && abs(rises.x) < 0.14 && in > 0) {
        float bend = 0.10 * rises.y + 0.012 * sin(rises.y * 19 - t * 0.5) * smoothstep(0.0, 0.1, rises.y) + loose * rises.y * 4, wide1 = 0.0045 + 0.080 * rises.y, k = (rises.x - bend) / wide1;
        if (abs(k) < 2.4) { float puffs = noise.sample(smooth_repeat, float2(rises.x * 1.6, rises.y * 1.5 - t * 0.024), level(0)).r, a1 = exp(-k * k) * smoothstep(0.18, 0.85, puffs) * exp(-rises.y * 9) * smoothstep(0.0, 0.015, rises.y) * 0.62; c = mix(c, blue * 0.45 + sky * 0.22 + snow * 0.08 + warm * 0.42 * exp(-rises.y * 24) * home, a1); }
    }
    c = c * (1 - near1.a) + near1.rgb;
    c += in * warm * shines * (0.50 * exp(-r1 * 34) + 0.8 * (exp(-abs(top1.x) * 420 - abs(top1.y) * 20) + exp(-abs(top1.y) * 420 - abs(top1.x) * 26)) + 0.16 * exp(-r1 * 13));
    c += in * warm * float3(1, 0.80, 0.62) * gold * 0.10;
    // Mist where the trees stand.
    c = mix(c, blue * 0.42 + sky * 0.14 + warm * 0.30 * gold, 0.42 * in * exp(-pow((g.y - top - 0.004) / 0.028, 2.0)) * smoothstep(0.04, 0.16, abs(g.x)));
    if (ground > 0) {
        float2 m = float2(g.x * 0.9, (g.y - flat) * 2.6);
        float dune = noise.sample(smooth_repeat, m * 0.42, level(0)).r, slope = rich == 0 ? (dune - 0.5) * 0.5 : (dune - noise.sample(smooth_repeat, m * 0.42 + float2(0.030, -0.045), level(0)).r) * 1.7;
        float2 under = (p - float2(middle, -0.29)) / float2(0.21 + 0.5 * room, 0.080);
        float pool = exp(-dot(under, under)), edge = smoothstep(0.035, 0.0, top - g.y);
        float light = saturate(0.40 + slope + 0.30 * edge);
        float3 cover = blue * mix(0.40, 0.85, light) + (snow * 0.26 + ice * 0.10) * light * light + (snow * 0.18 + ice * 0.08) * pool * (0.8 + 0.8 * slope) * (1 - 0.35 * hush) + (snow * 0.25 + ice * 0.12) * bang * 0.6;
        cover += polar(hue + 0.12) * 0.075 * north * (0.4 + 1.4 * light) + LAMPS[4] * 0.020 * (1 - light);
        // Gold from the window: all around it, and the four panes themselves, thrown across the snow towards the dancer.
        float panes = 0, down = (flat + 0.036 - g.y) / 0.074;
        if (rich > 0 && down > -0.1 && down < 1.2) {
            float across1 = (g.x - sun.x - 0.024 - 0.085 * down) / (0.040 + 0.030 * down) + 1.1 * slope, soft = 0.12 + 0.34 * saturate(down);
            float2 bars = abs(float2(across1, down * 2 - 1));
            panes = smoothstep(1 + soft, 1 - soft, bars.x) * smoothstep(1.08, 0.75, bars.y) * (1 - 0.6 * exp(-across1 * across1 / (soft * soft * 0.30))) * (1 - 0.5 * exp(-pow((down - 0.46) / (0.05 + 0.4 * soft), 2.0)));
        }
        cover += warm * float3(1, 0.86, 0.70) * (0.62 * panes * (0.75 + 1.6 * slope) * mix(1.15, 0.45, saturate(down)) + 0.85 * exp(-length(toSun * float2(1, 1.5)) * 8.0) * (0.55 + 1.2 * light * light)) * home;
        // Everybody keeps that light from the snow behind them. Only these shadows follow the feet.
        float4 castX = p.x - mids - 0.060, castY = p.y - min(all1.leftY, all1.rightY) + 0.022, longX = (castX * 0.955 + castY * 0.296) * 10, longY = (castY * 0.955 - castX * 0.296) * 41.7;
        cover *= 1 - float3(0.36, 0.33, 0.26) * min(1.0, dot(exp(-longX * longX - longY * longY), all1.sure));
        float4 footA = (p.x - all1.leftX) * 21.7, footB = (p.y - all1.leftY + 0.018) * 83, footC = (p.x - all1.rightX) * 21.7, footD = (p.y - all1.rightY + 0.018) * 83;
        cover *= 1 - 0.60 * min(1.0, dot(exp(-footA * footA - footB * footB) + exp(-footC * footC - footD * footD), all1.sure));
        float2 rests = (p - f.juju.xy + float2(0, 0.40 * f.juju.z)) / max(0.02, f.juju.z * float2(0.62, 0.16)); cover *= 1 - 0.45 * exp(-dot(rests, rests)) * step(0.001, f.juju.w);
        // Under the front edge it lies pressed against the glass and sinks into the dark.
        float sinks = saturate((front - g.y) / 0.115), below = smoothstep(0.022, -0.016, g.y - front);
        cover *= mix(1.0, mix(0.70, 0.14, sqrt(sinks)), below);
        // The glass splits the light and throws a rainbow across the snow. It runs along when the globe swings.
        float2 disc = float2(g.x - 0.05 - 0.10 * sway, (g.y - flat - 0.006) * 3.7); float bow1 = (length(disc) - 0.235 - 0.018 * (dune - 0.5)) / 0.052;
        if (abs(bow1) < 1) cover += mix(ice * 0.8 + blue * 0.4, warm * 0.8 + snow * 0.4, 0.5 + 0.5 * bow1) * pow(1 - bow1 * bow1, 1.5) * smoothstep(-0.25, 0.8, dot(normalize(disc), float2(-0.62, -0.78))) * (0.16 + 0.16 * bang) * (0.5 + light) * (1 - below);
        // It glitters.
        if (rich > 0) { float2 gl = glint(float2(g.x, g.y * 1.7), 105, 0.30, f.eye.x * 9 + t * 0.16, f); cover += gl.x * mix(snow, prism(gl.y * 9), 0.70) * (0.25 + 2.4 * smoothstep(0.45, 0.75, dune) + 1.2 * pool); }
        c = mix(c, cover, ground);
    }

    // Snow in the air, behind everybody. Hands that move fast stir up more of it. While the storm lasts, the storm takes it along.
    if (in > 0) {
        float3 wind = air(p, f, rich); float2 b = p + wind.xy; float stir = wind.z, quiet = s < 20 ? max(smoothstep(0.12, 0.04, s), smoothstep(1.4, 3.2, s)) : 1;
        float many = 0.28 + 0.32 * f.mood.x + 0.60 * stir;
        float2 two = quiet > 0 && rich > 0 ? flakes(turn(0.12) * layer(b, 2.4, f), 21, 1.5, (many + 0.04) * quiet, 0.0032, 0.8, 23, f) : 0;
        float2 three = quiet > 0 ? flakes(turn(-0.10) * layer(b, 1.6, f), 9.5, 0.95, many * 0.8 * quiet, 0.0062, 0.9, 37, f) : 0;
        if (two.x + three.x > 0) {
            float3 lit1 = mix(mix(ice, snow, 0.6), warm * 1.5, saturate(gold * 1.7));
            c += in * (two.x * 0.60 * flash(lit1, two.y, f) + three.x * 0.55 * flash(lit1, three.y, f)) * (0.55 + 0.5 * halo + 0.15 * energy + 1.5 * stir + 1.4 * gold);
        }
        if (stir > 0.02 && rich > 0) c += in * stir * pow(noise.sample(smooth_repeat, b * 1.1 + float2(0, t * 0.05), level(0)).r, 2.5) * (ice * 0.22 + snow * 0.26);
    if (s < 20) {
        // A wave of light runs out from the star through all the hues.
        float from = r1, front1 = s * 0.80 - 0.02, d1 = from - front1;
        c += in * (0.65 + 0.35 * fClear) * (exp(-d1 * d1 / 0.0011) * 0.26 + 0.05 * exp(min(0.0, d1) * 9) * smoothstep(0.01, -0.01, d1)) * polar(from * 1.1 + 0.1) * exp(-s * 1.3) * smoothstep(0.0, 0.05, s);
        // Powder flies up in torn sheets from the feet, then the flakes.
        float whirl = in * smoothstep(0.0, 0.06, s) * sqrt(drop), round = asin(clamp(g.x / GLASS, -0.99, 0.99)), run = (1 - exp(-s * 0.55)) * 5.2;
        float up = smoothstep(0.0, 0.28, s * 1.7 - 0.30 - p.y) * exp(-s * 0.85) * (0.45 + 0.55 * fClear);
        if (whirl * up > 0.01) {
            float2 sheet = float2((run * 0.9 - round) * 0.16, b.y * 0.55 - (1 - exp(-s * 1.4)) * 0.30 + 0.10 * round);
            float powder = noise.sample(smooth_repeat, sheet, level(0)).r * (rich > 0 ? 0.65 : 1.0) + (rich > 0 ? noise.sample(smooth_repeat, sheet * float2(2.3, 3.1) + 0.3, level(0)).r * 0.35 : 0.0);
            c += whirl * up * pow(smoothstep(0.38, 0.95, powder), 1.4) * (ice * 0.22 + snow * 0.30 + blue * 0.5 + polar(hue + 0.3 + p.y) * 0.16) * 1.05;
        }
        if (whirl > 0) { float2 flies = storm(b, s, 0.42, 64, 0.0042, 3, rich > 0); c += whirl * (0.65 + 0.35 * fClear) * (mix(ice, snow, 0.4) * flies.x * 0.75 + snow * flies.y * 0.95); }
    }
    }

    // The glass itself.
    float cold = pow(saturate(dot(toward, normalize(float2(-0.55, 0.83)))), 3.0), low = pow(saturate(dot(toward, normalize(float2(0.62, -0.78)))), 4.0), all = 0.16 + cold + 0.55 * low;
    float3 split = float3(r) - GLASS + float3(0.0008, 0, -0.0008), lip = exp(-split * split / 4.0e-6) * 0.9 + exp(-pow(split + 0.011, 2.0) / 7.0e-6) * 0.22;
    c *= 1 - 0.45 * in * smoothstep(0.90, 0.995, x);
    if (x > 0.80 && x < 1.10) {
        c += lip * (0.30 + all) * mix(ice, snow, 0.80) * (1.15 + 0.6 * bang) + in * (blue * 0.55 + ice * 0.35) * x16 * x4 * 0.30 * (0.25 + 0.75 * all) * (0.95 + 0.5 * bang);
        // One short piece of spectrum where the light comes in. It runs along the edge when the globe swings.
        float along = (atan2(toward.y, toward.x) - 2.22 - 1.5 * tilt) / 0.30, deep1 = (GLASS - r) / 0.030;
        if (abs(along) < 1 && deep1 > -0.2 && deep1 < 1) c += prism(0.02 + 0.76 * saturate(deep1 * 0.85 + 0.10 + 0.10 * along)) * pow(1 - along * along, 2.0) * smoothstep(-0.12, 0.10, deep1) * smoothstep(1.0, 0.55, deep1) * (0.85 + 0.6 * bang);
    }
    // Frost grows from the edge inwards, further while the song holds its breath.
    if (x > 0.80 && x < 1) {
        float ring = atan2(g.y, g.x), v0 = GLASS - r, uneven = 0.5 + 0.28 * sin(ring * 5 + 1.3) + 0.22 * sin(ring * 13 + 0.4);
        float grows = (0.35 + 1.1 * uneven) * (0.8 + 0.5 * hush - 0.25 * bang) * (0.5 + 0.5 * smoothstep(0.0, 6.0, f.time.y)), leaf = rich == 0 ? 0 : ferns(g, v0, -toward, 0.110, 0.118 * grows, 0.95, 0.3, px * 0.66, 211).x;
        if (rich > 0 && (s < 0.1 || s > 3)) leaf = max(leaf, 0.85 * ferns(g, v0, -toward, 0.042, 0.058 * grows, 1.0, 0.9, px * 0.56, 307).x);
        float grain = noise.sample(smooth_repeat, g * 2.3, level(0)).g, bed = smoothstep(0.060 * grows, 0.0, v0 - 0.020 * (grain - 0.5));
        float glint = 0.5 + 0.5 * sin(t * 0.9 + g.x * 30 + g.y * 22);
        c = mix(c, blue * 0.35 + ice * 0.12, bed * 0.35);
        c += (leaf * (0.26 + 0.24 * glint) * smoothstep(0.12, 0.02, v0) + bed * bed * (0.06 + 0.22 * grain * grain)) * mix(ice, snow, 0.45) * (0.45 + 0.8 * all + 0.7 * bang);
    }
    return float4(max(c, 0.0), 1);
}

// MARK: - On the body

/// How much snow lies on people, 0…1. It takes its time, and the drop throws it off.
inline float settled(constant Frame &f) {
    float grown = smoothstep(0.8, 7.0, f.time.y) * (1 - 0.18 * f.mood.y), k = 1 - f.mood.z;
    return f.mood.z > 0 ? grown * max(smoothstep(0.07, 0.02, k), 0.9 * smoothstep(0.30, 1.0, k) + 0.1 * smoothstep(0.9, 1.0, k)) : grown;
}

/// Fast 4-chord capsule check around hand `hand`'s 1.6s path: returns (d2, age, speed) in one float4 op.
/// At full quality this rejects >98.8% of pixels before calling kit `ink(p, f, h)`; at low quality (hot phone) it draws the ribbon directly.
inline float3 chords(float2 p, constant Frame &f, int hand, float pad) {
    constant float4 *at = f.trail + hand * 16;
    float4 a = at[0]; if (a.z < 0) return float3(9, 0, 0);
    float4 b = at[4], c = at[8], d = at[12], e = at[15];
    if (max(max(a.w, b.w), max(c.w, max(d.w, e.w))) <= 0.15) return float3(9, 0, 0);
    b = b.z < 0 ? a : b; c = c.z < 0 ? b : c; d = d.z < 0 ? c : d; e = e.z < 0 ? d : e;
    float2 lo = min(min(a.xy, b.xy), min(c.xy, min(d.xy, e.xy))), hi = max(max(a.xy, b.xy), max(c.xy, max(d.xy, e.xy)));
    if (any(p < lo - pad) || any(p > hi + pad)) return float3(9, 0, 0);
    float4 ax = float4(a.x, b.x, c.x, d.x), ay = float4(a.y, b.y, c.y, d.y);
    float4 bx = float4(b.x, c.x, d.x, e.x), by = float4(b.y, c.y, d.y, e.y);
    float4 vx = bx - ax, vy = by - ay, ox = p.x - ax, oy = p.y - ay;
    float4 t = saturate((ox * vx + oy * vy) / (vx * vx + vy * vy + 1e-8));
    ox -= vx * t; oy -= vy * t;
    float4 spd = mix(float4(a.w, b.w, c.w, d.w), float4(b.w, c.w, d.w, e.w), t);
    float4 age = mix(float4(a.z, b.z, c.z, d.z), float4(b.z, c.z, d.z, e.z), t);
    float4 d2 = ox * ox + oy * oy + step(spd, float4(0.15)) * 9.0;
    int i = d2.y < d2.x ? 1 : 0, j = d2.w < d2.z ? 3 : 2, best = d2[j] < d2[i] ? j : i;
    return float3(d2[best], saturate(age[best] / 1.55), spd[best]);
}

/// Hands write in the falling snow via kit `ink(p, f, h)` for up to 4 dancers (`hands(f)` = 2..8).
inline float4 snow_ink(float2 p, float rich, constant Frame &f, texture2d<float> noise) {
    if (p.y < -0.35) return 0;
    float4 wrote = 0;
    int np = people(f);
    float pad = rich > 0 ? 0.032 : 0.026, pad2 = pad * pad;
    for (int n = 0; n < np; n++) {
        float4 hd = n == 0 ? float4(f.head.xyz, f.dancer.w) : f.heads[n];
        if (hd.w < 0.05) continue;
        float4 st = n == 0 ? f.feet : f.steps[n];
        float footY = min(st.y, st.w), size = max(0.14, hd.y - footY);
        if (abs(p.x - hd.x) > size * 0.82 + 0.08 || p.y < footY + size * 0.02 || p.y > hd.y + size * 0.88) continue;
        for (int h = n * 2; h < n * 2 + 2; h++) {
            float3 ch = chords(p, f, h, pad);
            if (ch.x > pad2) continue;
            float3 k;
            if (rich > 0) {
                k = ink(p, f, h);
            } else {
                float w = 0.003 + 0.014 * ch.y, fast = smoothstep(0.15, 0.85, ch.z);
                k = float3(exp(-ch.x / (w * w)) * fast * (1 - ch.y) * 1.4, ch.y, 0);
            }
            if (k.x + k.z > 0.010) {
                float3 ice = f.colours[2].rgb, snow = f.colours[4].rgb, blue = f.colours[1].rgb, warm = f.colours[3].rgb;
                float fClear = face_clear(p, f, 1.35, 2.65);
                float grains = (rich > 0 && k.x > 0.02) ? (0.45 + 0.90 * noise.sample(smooth_repeat, p * 2.4 + float2(0, 0.08 * f.time.x), level(0)).r) : 0.85;
                float3 fresh = warm * float3(1.0, 0.88, 0.62) + snow * 0.22;
                float3 mid = mix(mix(float3(0.92, 0.66, 0.78), ice, 0.35 + 0.18 * float(n & 1)), LAMPS[(n + 1) % 5], 0.18);
                float3 old = ice * 0.75 + blue * 0.50;
                float3 hue = mix(mix(fresh, mid, smoothstep(0.08, 0.42, k.y)), old, smoothstep(0.45, 0.92, k.y));
                float3 spk = mix(snow, prism(k.y * 5.0 + h * 1.7) * 1.8, 0.45);
                float body = min(k.x, 1.45) * 0.30 * grains;
                float mask = 0.10 + 0.90 * fClear;
                wrote.rgb += (hue * body + spk * k.z * 1.85) * mask;
                wrote.a = max(wrote.a, saturate(body * 0.22 + k.z * 0.32) * mask);
            }
        }
    }
    return wrote;
}

float4 aura(float d, float2 edge, float2 p, constant Frame &f, texture2d<float> noise) {
    float2 slope = float2(dfdx(d) / dfdx(p.x), dfdy(d) / dfdy(p.y));
    if (d < -0.012) return 0;
    float rich = f.view.w > 0.55 ? 1 : 0, t = f.time.x, s = since(f);

    // Body frost, snow caps, and drop snow puff — runs only within 0.074 of the outline, releasing all body registers before hand ink.
    float3 c = 0; float a = 0;
    if (d < 0.074) {
        int whoIdx = nearest_one(edge, f);
        float fClear = face_clear(p, f, 1.15, 2.25);
        float hold = 9, puff = 0, bare = 1;
        for (int h = whoIdx * 2; h < whoIdx * 2 + 2; h++) {
            float4 now = f.trail[h * 16]; if (now.z < 0) continue;
            float2 v = p - now.xy; float off = length(v); hold = min(hold, off);
            if (off < 0.28) {
                float2 pv = (v - float2(0, 0.02)) / float2(0.085, 0.060);
                puff += saturate(1 - dot(pv, pv) * 0.45) * smoothstep(0.5, 1.7, now.w) * 0.72;
                bare *= (1 - smoothstep(0.28, 0.10, off) * smoothstep(0.35, 1.3, now.w)) * smoothstep(0.040, 0.078, off);
            }
        }
        puff *= smoothstep(1.5, 5.0, f.time.y) * (0.10 + 0.90 * fClear);
        bool dropPuff = s < (rich > 0 ? 1.75 : 1.25);
        if (d < 0.060 || puff > 0.015 || dropPuff) {
            float px = f.view.y * 2, bang = f.mood.z * f.mood.z;
            float3 ice = f.colours[2].rgb, snow = f.colours[4].rgb, blue = f.colours[1].rgb, warm = f.colours[3].rgb;
            One who = person(whoIdx, f); float2 way = p - edge, sun = WINDOW; float sure = saturate(abs(d) / 0.003);
            float2 out = normalize(mix(slope, way / max(abs(d), 1e-5) * (d < 0 ? -1.0 : 1.0), sure) + 1e-5), q = p - who.mid;
            if (d < 0.060) {
                float gold = facing(d, edge, p, sun, f), cold = facing(d, edge, p, float2(0.30, 0.42), f);
                float home = 0.93 + 0.30 * bang;
                float2 nm = noise.sample(smooth_repeat, q * 1.15 + 0.3, level(0)).rg;
                float patches = nm.r;
                float3 light = warm * float3(1, 0.86, 0.66) * 1.20 * gold * home + mix(polar(tone(p, f) + 0.30 + q.y * 1.3 - t * 0.05 + 0.4 * nm.g), snow, 0.25) * (0.22 + 0.78 * cold) * 0.92;
                float climbs = mix(min(who.feet.y, who.feet.w) + 0.02, who.head.y - 0.8 * who.head.z, 1 - exp(-max(0.0, f.time.y - 0.8) / 4.5)) + 0.06 * (nm.g - 0.5);
                float high = (edge.y - who.mid.y) / who.tall, aside = abs(edge.x - who.mid.x) / who.tall;
                float outside = max(smoothstep(-0.05, 0.45, out.x * sign(edge.x - who.mid.x)), smoothstep(0.35, 0.80, out.y) * smoothstep(0.0, 0.12, high)), waist = exp(-pow((high + 0.06) / 0.10, 2.0)) * smoothstep(0.17, 0.12, aside);
                float open = smoothstep(climbs + 0.02, climbs - 0.09, p.y) * fClear * smoothstep(0.045, 0.085, hold);
                open *= outside * smoothstep(-0.45, -0.05, out.y) * (1 - waist) * smoothstep(0.12, 0.50, patches + 0.25 * smoothstep(0.0, 0.2, high)) * mix(0.70, 1.0, smoothstep(-0.1, 0.1, high));
                float tallest = (0.85 + 0.20 * f.mood.x + 0.35 * bang + 0.25 * f.mood.w) * open, frost = 0, own = 0;
                float maxF = (rich > 0 && !(s > 0.04 && s < 1.8)) ? 0.060 : 0.044;
                if (d > -0.003 && d < maxF && tallest > 0.05) {
                    float2 a1 = ferns(q, d, out, 0.062, 0.062 * tallest, 0.90, 0.2, px * 0.62, 31);
                    if (rich > 0 && !(s > 0.04 && s < 2.2)) {
                        float2 a2 = ferns(q, d, out, 0.033, 0.040 * tallest, 0.85, 0.7, px * 0.52, 57); a2.x *= 0.85;
                        if (a2.x > a1.x) a1 = a2;
                    }
                    frost = a1.x; own = a1.y;
                }
                float2 cf = d < 0.03 ? noise.sample(smooth_repeat, q * 2.6, level(0)).ga : float2(0.5);
                float crust = cf.x, fine = rich > 0 ? cf.y : 0.5;
                float near = exp(-max(0.0, d) * 70), rim = exp(-abs(d) * mix(460.0, 190.0, crust * crust));
                float rime = smoothstep(0.0, -0.0035, d - 0.0075 * tallest * crust * crust * (0.2 + 1.3 * fine) * smoothstep(0.35, 0.75, patches)) * step(-0.002, d);
                float3 split = mix(float3(1), prism(own * 3 + q.y * 1.5 + 0.03 * t) * 1.7, 0.30);
                float3 icy = mix(light, (0.35 * light + 0.65 * snow) * (0.35 + 0.45 * max(gold, cold)), 0.55);
                float rimMask = 0.06 + 0.94 * fClear;
                c = icy * split * (frost * (0.70 + 0.55 * near + 0.4 * bang) + rime * (0.25 + 0.75 * fine) * 0.60) + light * rimMask * (rim * 0.16 + near * 0.10 * smoothstep(-0.004, 0.004, d));
                a = saturate(frost * 0.50 + rime * 0.70 + rim * 0.22 * rimMask);
                if (rich > 0 && !(s > 0.02 && s < 2.2) && d < 0.045 && d > -0.002 && (frost + rime + 0.25 * open) > 0.06) {
                    float2 gl = glint(q, 125, 0.42, t * 0.45 + f.eye.x * 10, f);
                    c += gl.x * mix(snow, prism(gl.y * 9), 0.8) * saturate(frost + rime + 0.25 * open) * smoothstep(0.045, 0.0, d) * (1.9 + 2.0 * f.sound.z + 1.8 * bang);
                }
                float lies = d < 0.022 ? settled(f) * bare : 0;
                if (lies > 0.01) {
                    float ups = smoothstep(0.52, 0.92, out.y) * smoothstep(-0.02, 0.05, edge.y - who.mid.y);
                    float2 hair = (edge - who.head.xy) / max(0.01, who.head.z); ups *= mix(1.0, smoothstep(0.45, 0.85, hair.y), smoothstep(2.0, 1.5, length(hair)));
                    if (ups > 0.02) {
                        float bumps = nm.r, tall = 0.0128 * lies * ups * (0.65 + 0.7 * bumps);
                        if (tall > 0.0008 && d > -0.004 && d < tall + px) {
                            float cap = smoothstep(px * 0.6, -px * 0.6, d - tall), v = saturate(d / tall);
                            float onHead = smoothstep(2.2, 1.25, length(hair));
                            float3 white = (blue * 0.35 * (1 - v) + ice * 0.10 + snow * mix(0.42, 0.84, v) * (0.75 + 0.25 * cold) + warm * float3(1, 0.86, 0.66) * 0.38 * gold * home) * mix(1.0, 0.56, onHead);
                            float2 g = (rich > 0 && onHead < 0.4) ? glint(q, 170, 0.35, t * 0.35 + f.eye.x * 8, f) : 0;
                            c = mix(c, white + g.x * prism(g.y * 9) * 1.4 * v, cap); a = max(a, cap);
                        }
                    }
                }
            }
            if (dropPuff) {
                float after = s - 0.04 - 0.42 * saturate((edge.y - min(who.feet.y, who.feet.w)) / who.tall);
                if (after > 0) puff += smoothstep(0.0, 0.07, after) * exp(-after * 3.4) * exp(-max(0.0, d) / (0.010 + 0.046 * after)) * (0.35 + 0.65 * smoothstep(-0.4, 0.8, out.y)) * mix(0.08, 1.0, fClear) * 1.45;
            }
            if (puff > 0.018 && d > 0) {
                float2 n2 = noise.sample(smooth_repeat, float2(q.x * 1.1, q.y * 0.8 + t * 0.12), level(0)).rg;
                float dust = n2.r * (0.35 + 1.3 * n2.g);
                float cloud1 = saturate(puff * dust * 1.25) * smoothstep(0.0, 0.004, d) * smoothstep(0.074, 0.042, d);
                float2 g = (rich > 0 && d < 0.048 && cloud1 > 0.10) ? glint(p, 110, 0.45, t * 0.8, f) : 0;
                c = mix(c, mix(ice, snow, 0.5) * 0.66 + warm * 0.22 * exp(-length(p - sun) * 4) + polar(q.x * 2 + 0.4) * 0.10 + g.x * prism(g.y * 7) * 2.0, cloud1); a = max(a, cloud1);
            }
        }
    }
    float4 wrote = (d > 0 && a < 0.98) ? snow_ink(p, rich, f, noise) : 0;
    return (float4(c, a) + wrote * (1 - a)) * f.dancer.w;
}

// MARK: - In front of everybody

float4 front(float2 p, constant Frame &f, texture2d<float> noise) {
    float s = since(f), t = f.time.x, px = f.view.y * 2, rich = f.view.w > 0.55 ? 1 : 0;
    float3 ice = f.colours[2].rgb, warm = f.colours[3].rgb, snow = f.colours[4].rgb;
    // A gust moves these as a whole, so that they stay round.
    float2 b = p + float2(0.05 * sin(t * 0.37) + 0.03 * sin(t * 0.83 + 1), 0.02 * sin(t * 0.53));
    float many = 0.36 + 0.26 * f.mood.x + 0.2 * f.mood.z;
    float2 four = flakes(turn(0.07) * layer(b, 0.8, f), 5.2, 0.82, many, 0.0125, 0.95, 51, f);
    float3 c = four.x * 0.44 * flash(mix(snow, ice, four.y * 0.5), four.y, f);
    float a = four.x * 0.20;
    if (rich > 0) {
        Flake big = flake(turn(-0.05) * layer(b, 0.45, f), 2.1, 0.55, many * 1.15, 77, f);
        if (big.there > 0) {
            float size = 0.0175 * (0.55 + 0.75 * big.chance.x), away = length(big.way);
            float five = big.there * smoothstep(size, size * 0.68, away) * (0.22 + 1.05 * smoothstep(size * 0.38, size * 0.88, away));
            if (five > 0) {
                int own5 = int(big.chance.y * 60);
                float3 tint = own5 % 4 < 3 ? mix(snow, ice, 0.45) * 0.20 : warm * 0.24;
                c += five * (0.75 + 0.25 * big.chance.y) * tint;
                a += five * 0.04;
            }
        }
    }
    // Two strings of lamps hang so close to the lens that they're delicate out-of-focus rings of colour with bright rims.
    float2 near1 = turn(1.3 * shake(f, s, 0.16)) * layer(p, 0.55, f);
    bool above = near1.y > 0; float row = above ? (near1.x + 0.36) / 0.108 : (near1.x + 0.325) / 0.050; int first = int(floor(row));
    if (near1.y > 0.38 || (near1.x < -0.08 && near1.y < -0.28)) for (int k = 0; k < 2; k++) {
        int i = first + k; if (i < 0 || i > (above ? 7 : 3)) continue; i += above ? 0 : 8; float3 h = hash23(float2(i, 7.7));
        float2 at = above ? float2(-0.36 + 0.108 * i + 0.055 * (h.x - 0.5), 0.482 - 0.045 * h.z + 0.004 * sin(t * 0.9 + i)) : float2(-0.325 + 0.050 * (i - 8) + 0.02 * h.z, -0.380 - 0.030 * (i - 8) + 0.030 * h.x + 0.004 * sin(t * 0.7 + i));
        float r = 0.0062 + 0.0110 * h.y * h.y + 0.0022 * h.x, away = length((near1 - at) * float2(1, 1 + 0.12 * h.z)), blur = mix(0.50, 0.26, h.y), halo = saturate(1 - away / (r * 2.8)); if (halo <= 0) continue;
        c += lamp(i + 1) * burns(i, f) * (smoothstep(r, r * (1 - blur), away) * (0.12 + 0.62 * smoothstep(r * 0.40, r * 0.88, away)) * mix(1.35, 1.0, h.y) + 0.065 * halo * halo);
    }
    // A few are close enough to see what snow is made of. They tumble.
    if (rich > 0) {
        Flake gem = flake(turn(0.12) * layer(b, 0.62, f), 3.1, 0.66, (0.15 + 0.10 * f.mood.x) * (s < 20 ? max(smoothstep(0.12, 0.0, s), smoothstep(1.8, 3.0, s)) : 1.0), 133, f);
        if (gem.there > 0 && dot(gem.way, gem.way) < 0.0016) {
            float r = 0.022 + 0.014 * gem.chance.x, turns = t * (0.3 + 0.5 * gem.chance.y) + gem.chance.x * 6.28, wide = 0.40 + 0.60 * abs(cos(turns));
            float2 way = turn(turns * 0.35) * gem.way; way.x /= wide;
            float ice1 = 0.72 * crystal(way, r, px * 1.0, gem.chance.y), shine = 0.65 + 0.9 * pow(abs(sin(turns)), 12.0);
            c += (ice1 * 0.80 * shine + 0.05 * smoothstep(r * 1.1, 0.0, length(way))) * mix(mix(ice, snow, 0.65), film(wide, 0.4 + 0.3 * gem.chance.z) * 1.9, 0.28) * gem.there; a += ice1 * 0.45 * gem.there;
        }
    }
    if (s < 20) { float w = storm(p, s, 0.50, 21, 0.0128, 21, false).y * 0.45 * smoothstep(0.0, 0.06, s) * sqrt(f.mood.z); c += w * snow; a += w * 0.45; }
    // The light on the curved glass, right in front of us.
    if (rich > 0) {
        float2 l = turn(-0.66) * (layer(p, 1.7, f) - MIDDLE); float r = length(l), bow = (r - GLASS * 0.875) / 0.020;
        if (abs(bow) < 1 && l.y > 0) c += mix(ice, snow, 0.6) * 0.11 * pow(1 - bow * bow, 1.5) * smoothstep(0.24, 0.05, abs(l.x)) * smoothstep(-1.0, 0.9, bow);
    }
    if (c.r + c.g + c.b + a <= 1e-4) return 0;
    float clear = face_clear(p, f, 0.95, 1.95);
    int n = people(f);
    for (int i = 0; i < n; i++) { One who = person(i, f); float2 v = (p - who.mid) / float2(0.13, 0.30); clear = min(clear, 1 - 0.58 * exp(-dot(v, v)) * who.sure); }
    float2 mate = (p - f.juju.xy) / max(0.02, 0.46 * f.juju.z); float close = dot(mate, mate); clear *= 1 - 0.92 * exp(-close * close);   // Juju has a face too
    return float4(c, a) * clear;
}

} }
SPACE_WORLD(snowglobe)
