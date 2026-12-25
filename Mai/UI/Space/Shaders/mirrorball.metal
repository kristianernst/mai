// name: Mirrorball
// for: pop, disco, dance pop, funk
// colours: #0A0620 #1C3CE0 #FF2E86 #FFB45E #FFF3EA
// ground: none
// echoes: 0
#include "Space.h"

// One geometry for everything. The moon is a grid of flat mirrors, and every spot of light in the gas and on the floor
// is found backwards: which mirror would throw a lamp's light right here? So the spots keep the rows of the tiles, turn
// with them, and run faster the further out they are, without anybody animating them. Every row throws its own hue, so the
// rainbow lies in good order on everything the light touches: gas, floor and dancer.
namespace space { namespace mirrorball {

constant float EYE = 4.4;                                  // how far away we are, in radii of the moon
constant int SHELLS = 4;
constant float EDGE[4] = { 2.18, 3.62, 6.50, 14.36 };      // no tile of a shell shows further out than this, in radii of the moon, squared
constant float OUT[4] = { 0.26, 0.62, 1.10, 1.80 };        // how far each shell of loose tiles goes

// MARK: - What the seed of the song decides

struct Look {
    float rows, step;      // rows of tiles from pole to pole, and the angle of one
    float turn;            // how fast it turns and which way, in whole turns before the flight wraps, so it never jumps
    float tilt, roll;      // how the moon leans, so its rows are never level
    float side, radius;    // on which side it hangs: -1 left, 1 right
    float lead, span;      // the hue that leads, and how much of the rainbow lies between the poles
    float coated;          // silver or coloured glass
    float square;          // round spots or slightly square ones
    int opens;             // at the drop: 0 rings in and out in turn, 1 like Saturn, 2 like an hourglass
};
inline Look look(constant Frame &f) {
    float3 a = hash23(float2(f.time.w * 913.7, 3.1)), b = hash23(float2(f.time.w * 577.3, 8.9)), c = hash23(float2(f.time.w * 331.9, 21.7));
    Look l;
    l.rows = 28 + 2 * floor(a.x * 4.99); l.step = M_PI_F / l.rows;
    l.turn = 2 * M_PI_F * floor(mix(36.0, 54.0, a.y)) / 1024 * (a.z < 0.5 ? -1 : 1);
    l.tilt = mix(0.18, 0.42, b.x); l.roll = mix(0.10, 0.34, b.y) * (c.z < 0.5 ? -1 : 1);
    l.side = b.z < 0.45 ? -1 : 1; l.radius = mix(0.130, 0.144, c.x);
    l.lead = floor(c.y * 6.99) / 7; l.span = mix(0.95, 1.90, fract(c.x * 7.3)); l.coated = mix(0.50, 0.80, fract(c.y * 9.1));
    l.square = smoothstep(0.6, 0.9, fract(a.x * 17.7)) * 0.7; l.opens = min(2, int(fract(a.y * 13.3) * 3));
    return l;
}
inline float3 lean(float3 v, Look l) { v.yz = turn(l.tilt) * v.yz; v.xy = turn(l.roll) * v.xy; return v; }
inline float3 unlean(float3 v, Look l) { v.xy = turn(-l.roll) * v.xy; v.yz = turn(-l.tilt) * v.yz; return v; }
/// Up and to one side, a little out of the picture, with air between it and the dancer, also with the arms up. It makes way when they come closer.
inline float2 moon(Look l, constant Frame &f) { return float2((0.5 * f.view.x - 0.072) * l.side + 0.7 * f.eye.x, 0.426); }
/// Where the one big white lamp is.
inline float3 lampside(Look l) { return float3(-0.42 * l.side, 0.60, 0.681); }

// MARK: - The beat and the drop

/// The beat as a push: up within a tenth of a beat, down over the rest, and it meets itself at the end.
inline float push(constant Frame &f) { float b = f.beat.x; return b < 0.1 ? mix(0.06, 1.0, smoothstep(0.0, 0.1, b)) : mix(1.0, 0.06, 1 - exp(-3.2 * (b - 0.1)) * (1 - smoothstep(0.7, 1.0, b))); }
/// Softens per-beat swings in fast songs (>= 140 BPM) so even > 180 BPM stays safely below 3 flashes a second.
inline float bpm_calm(constant Frame &f) { return mix(0.22, 1.0, smoothstep(2.9, 2.05, f.beat.w)); }
/// Beats since the drop, 9 without one.
inline float dropped(constant Frame &f) { return f.mood.z > 0 ? (1 - f.mood.z) * 8 : 9.0; }
/// How far the tiles of a shell are out. They leave like something with weight, the inner ones first and 60 ms apart, fly a
/// tenth too far, hang, and come home one shell after the other. The last one lands on the ninth beat.
inline float opened(int j, constant Frame &f) {
    float s = dropped(f) - j * 0.06 * f.beat.w, k = 1 - f.mood.z, late = 0.03 * (3 - j); if (s <= 0 || s > 8) return 0;
    return (1 - exp(-3.2 * s) * (cos(4.2 * s) + 0.762 * sin(4.2 * s))) * smoothstep(1.0 - late, 0.55 - late, k);
}
/// The room at the drop: full of light for one beat, then it lets go. s is how many beats ago the light got here.
inline float blaze(float s) { return s > 0 && s < 8.5 ? smoothstep(0.0, 0.14, s) * exp(-max(0.0, s - 1) * 0.75) : 0.0; }
/// How far the moon has turned. A planet with a hum in its step: 0.7 to 1.3 times its speed, fastest shortly after the beat.
/// After the drop it stands still for most of a beat, gets going softly, `late` beats later for the outer rings, and makes up
/// for it over the next five. How far we fly in that time is a guess, a slightly wrong one only turns it a little.
inline float spin(Look l, constant Frame &f, float late = 0) {
    float s = dropped(f), held = 0, pace = (0.25 + 0.9 * f.mood.x) / max(0.5, f.beat.w);
    if (s < 8) {
        float x = saturate((s - 0.6 - late) / 0.8), u = min(s, 0.6 + late) + 0.8 * (x - 0.5 * x * x);
        // In the first 300 ms the held breath still slows the flight down.
        float k = saturate(s / max(0.5, f.beat.w) / 0.3), slowed = 1.21 * k * (1 - k * k * (1 - 0.5 * k));
        held = ((1.1 * u + 3.4 * 8 / 3 * (1 - pow(max(0.0f, 1 - u / 8), 3.0f))) / max(0.5, f.beat.w) - slowed) * (1 - smoothstep(1.0, 6.5, s));
    }
    return (f.time.z - held + 0.3 * pace / (2 * M_PI_F) * sin(2 * M_PI_F * (f.beat.x - 0.18)) * (1 - f.mood.w) * smoothstep(1.5, 4.0, s)) * l.turn;
}
/// While the song holds its breath the spots creep back towards the moon, furthest on the first beat of a bar.
inline float creep(constant Frame &f) { return 1 + 0.06 * f.mood.w * (0.5 + 0.5 * cos(2 * M_PI_F * f.beat.z)); }

// MARK: - Everybody who dances

inline int many(constant Frame &f) { return clamp(int(f.people.x + 0.5), 1, 4); }
/// What the joints say about one of them. The first one is known best, the others from head and feet.
struct Dancer { float2 middle, neck, hip, head; float4 feet; float tall, headR, floor, sure; };
inline Dancer dancer(int i, constant Frame &f) {
    Dancer a; a.feet = i == 0 ? f.feet : f.steps[i]; float4 head = f.heads[i]; float2 top = i == 0 ? f.head.xy : head.xy, low = (a.feet.xy + a.feet.zw) * 0.5;
    a.head = top; a.headR = max(0.045, i == 0 ? f.head.z : head.z);
    a.tall = i == 0 ? f.dancer.z : max(0.2, top.y + 0.065 - min(a.feet.y, a.feet.w)); a.sure = i == 0 ? f.dancer.w : head.w;
    a.neck = top - float2(0, 0.15 * a.tall); a.hip = i == 0 ? 2 * f.dancer.xy - a.neck : mix(low, top, 0.56); a.middle = (a.neck + a.hip) * 0.5;
    a.floor = i == 0 ? f.veil.w : min(a.feet.y, a.feet.w) - 0.02;
    return a;
}

// MARK: - Seven hues in one harmony (register-only, no array indexing to avoid GPU stack spills)

/// Pink, coral, amber, mint, turquoise, blue, violet: the three colours of the cover, and what lies between them on the way
/// around the wheel. All of them equally strong. A cover without colour gives mother-of-pearl.
struct Hues { float3 a, b, c, d, e, f, g; };
inline Hues hues(constant Frame &f) {
    float3 p = to_lab(f.colours[2].rgb), a = to_lab(f.colours[3].rgb), b = to_lab(f.colours[1].rgb);
    float cp = length(p.yz), ca = length(a.yz), cb = length(b.yz), strong = clamp((cp + ca + cb) / 0.50, 0.30, 1.08);
    float hp = cp > 0.03 ? atan2(p.z, p.y) : 0.08, ha = ca > 0.03 ? atan2(a.z, a.y) : hp + 1.10, hb = cb > 0.03 ? atan2(b.z, b.y) : hp - 1.75;
    const float whole = 2 * M_PI_F; auto far = [&](float x) { return x - whole * floor(x / whole); };
    float near = far(ha - hp), way = near < M_PI_F ? 1 : -1, one = far((ha - hp) * way), two = far((hb - ha) * way), three = whole - one - two;
    // If the colours of the cover lie the other way round or on top of each other, spread them evenly.
    if (three < 0.7 || two < 1.2 || one < 0.35) { one = 1.10; two = 3.30; three = whole - 4.40; }
    auto light = [&](float angle, float l, float c) { angle = hp + angle * way; return max(0.0, from_lab(float3(l, cos(angle) * c * strong, sin(angle) * c * strong))); };
    return { light(0, 0.66, 0.245), light(one * 0.5, 0.71, 0.205), light(one, 0.80, 0.165), light(one + two * 0.50, 0.79, 0.160),
             light(one + two * 0.74, 0.73, 0.150), light(one + two, 0.56, 0.245), light(one + two + three * 0.48, 0.60, 0.240) };
}
/// Fast register-only wheel lookup: pure select/mix, 1 smoothstep, zero local-memory spills.
inline float3 wheel(Hues h, float x) {
    x = clamp(x, 0.0f, 6.9999f);
    int i = int(x);
    float t = smoothstep(0.12f, 0.88f, x - float(i));
    float3 c0 = i < 3 ? (i == 0 ? h.a : (i == 1 ? h.b : h.c)) : (i < 5 ? (i == 3 ? h.d : h.e) : (i == 5 ? h.f : h.g));
    float3 c1 = i < 3 ? (i == 0 ? h.b : (i == 1 ? h.c : h.d)) : (i < 5 ? (i == 3 ? h.e : h.f) : (i == 5 ? h.g : h.a));
    return mix(c0, c1, t);
}
inline float3 hue(Hues h, float t) { return wheel(h, fract(t) * 7); }
/// Light that gets faint slides towards violet, the warm hues through red and the cool ones through blue. So nothing turns brown.
inline float3 fades(Hues h, float t, float faint) { float x = fract(t) * 7; x += faint * (2.6 * (smoothstep(2.0, 4.0, x) - smoothstep(4.4, 7.0, x)) - 1.5); return wheel(h, x < 0 ? x + 7 : x >= 7 ? x - 7 : x); }

/// Lightweight cover-reactive 7-hue palette for aura/front without Oklab pow() overhead.
inline float3 quick_hue(constant Frame &f, float t) {
    float x = fract(t) * 6.0f;
    int i = int(x);
    float s = smoothstep(0.12f, 0.88f, x - float(i));
    float3 p = f.colours[2].rgb, g = f.colours[3].rgb, b = f.colours[1].rgb;
    float3 coral = mix(p, g, 0.55f);
    float3 mint = max(float3(0.05f), float3(g.r * 0.22f + b.r * 0.15f, max(g.g, b.g) * 0.92f + 0.16f, max(b.b, g.b) * 0.85f + 0.12f));
    float3 violet = mix(b, p, 0.45f) * 1.15f;
    float3 c0 = i < 3 ? (i == 0 ? p : (i == 1 ? coral : g)) : (i == 3 ? mint : (i == 4 ? b : violet));
    float3 c1 = i < 3 ? (i == 0 ? coral : (i == 1 ? g : mint)) : (i == 3 ? b : (i == 4 ? violet : p));
    return mix(c0, c1, s);
}

/// Beats since the key of the colours last moved, at a place `far` from the moon in heights. It moves every four bars.
inline float turned(float far, constant Frame &f) { float b = f.beat.y - 8 - far * 2.4; return b - 16 * floor(b / 16); }
/// After the drop one wave runs through all seven hues, 0 to 1. It sets out right with the light so gold and turquoise arrive early.
inline float wave(float far, constant Frame &f) { float s = dropped(f); return s < 9 ? smoothstep(0.0, 1.0, saturate((s + 0.35 - far * 1.15) / 3.8)) : 0.0; }
/// The key itself. It also moves for good when the song opens up, and after the drop one wave runs through all seven hues.
/// Every change starts at the moon and runs outwards.
inline float key(float far, Look l, constant Frame &f) {
    float b = f.beat.y - 8 - far * 2.4, n = floor(b / 16);
    return l.lead + (n + 1 + smoothstep(0.0, 3.0, b - n * 16)) * 9 / 64 + 0.36 * smoothstep(0.45, 0.85, f.mood.x) + wave(far, f);
}
/// Which hue belongs to a row of tiles.
inline float rung(float row, Look l) { return row * l.step / M_PI_F * l.span; }

// MARK: - The tiles

struct Tile { float2 id, uv; float3 middle; };
inline float columns(float row, Look l) { return max(3.0, round(cos((row + 0.5 - l.rows / 2) * l.step) * 2 * l.rows)); }
inline float shift(float row) { return hash11(row + 3) * 6.28; }
inline Tile tile(float3 q, float angle, Look l) {
    float up = asin(clamp(q.y, -1.0, 1.0)) / l.step + l.rows / 2, row = clamp(floor(up), 0.0, l.rows - 1), mid = (row + 0.5 - l.rows / 2) * l.step;
    float count = columns(row, l), start = shift(row);
    float across = (atan2(q.x, q.z) + angle + start) / (2 * M_PI_F) * count, i = floor(across), at = (i + 0.5) / count * 2 * M_PI_F - angle - start;
    Tile o;
    o.id = float2(row, i - count * floor(i / count));
    o.uv = float2(across - i, up - row) - 0.5;
    o.middle = float3(cos(mid) * sin(at), sin(mid), cos(mid) * cos(at));
    return o;
}
/// How much of a tile one pixel covers, along its row and across. Tiles near the edge of the moon are seen from the side.
inline float2 footprint(float3 middle, float3 ray, float size, Look l) {
    float3 m = lean(middle, l), r = lean(ray, l), east = float3(m.z, 0, -m.x) / max(0.05, length(m.xz)); float slant = max(0.07, abs(dot(m, r)));
    float2 along = float2(dot(r, east), dot(r, cross(m, east))) / slant;
    return size / l.step * 0.62 * sqrt(1 + along * along);
}

/// Every second row comes loose at the drop, so the moon opens into rings. Which shell a row goes to makes the shape.
inline bool loose(float2 id) { return int(id.x) & 1; }
inline int shell(float row, Look l) {
    if (l.opens == 0) return (int(row) / 2 * 3 + 1) % SHELLS;
    int out = clamp(int((1 - abs(row + 0.5 - l.rows / 2) / (l.rows / 2)) * 4.4), 0, 3);
    return l.opens == 1 ? out : 3 - out;
}
/// One tile of every second loose row is a stray. It leaves by itself, circles for seven bars and lands on the first beat of
/// the eighth: one in every bar, so in a loud song the moon is never quite finished.
constant float LANDS[8] = { 0, 12, 24, 4, 16, 28, 8, 20 };      // for the rows 1, 5, 9 ...
inline float seat(float row, float count) { return floor(hash11(row * 1.7 + 9) * count); }
/// x how far out a stray is, y its flight from 0 to 1, from the beats since it last landed.
inline float2 flight(float since, float open, float loud) {
    float up = 1 - saturate((since - 4) / 2.5), down = saturate((since - 29.2) / 2.8);
    return float2(1 - (1 - open) * (1 - (1 - up * up * up) * (1 - down * down * down) * loud), saturate((since - 4) / 28));
}
inline bool away_from_home(float2 id, float open, float loud, Look l, constant Frame &f) {
    if (open > 0.001) return true;
    if ((int(id.x) & 3) != 1) return false;
    float since = f.beat.y - LANDS[int(id.x) / 4 & 7]; since -= 32 * floor(since / 32);
    return id.y == seat(id.x, columns(id.x, l)) && flight(since, open, loud).x > 0.001;
}
/// The row whose stray landed last.
inline float landed(constant Frame &f) { return fmod(floor(f.beat.y / 4) * 3, 8.0) * 4 + 1; }
/// Where the stray of this row sits on the moon.
inline float3 home(float row, float angle, Look l) {
    float c, s = sincos((row + 0.5 - l.rows / 2) * l.step, c), count = max(3.0, round(c * 2 * l.rows));
    float x, y = sincos((seat(row, count) + 0.5) / count * 2 * M_PI_F - angle - shift(row), x);
    return float3(c * y, s, c * x);
}

// MARK: - Light

/// What a mirror sees in this direction: lit gas behind the moon, a dark hall in front of it with one big white lamp, three
/// coloured ones that sway with the bars, and many small lights.
inline float3 hall(float3 r, float now, Hues h, Look l, constant Frame &f, texture2d<float> noise) {
    float3 warm = f.colours[3].rgb, white = f.colours[4].rgb;
    float2 map = r.xy / (1.25 + abs(r.z)) + (r.z > 0 ? 0.0 : 0.37) + f.time.w;
    float4 wide = noise.sample(smooth_repeat, map * 0.30 + 0.1, level(0)), n = noise.sample(smooth_repeat, map * 0.55, level(0));
    float behind = smoothstep(0.35, -0.75, r.z), silver = smoothstep(0.40, 0.75, wide.r) * smoothstep(-0.75, 0.55, r.y + 0.35 * r.z);
    float3 c = f.colours[0].rgb * 0.35 + mix(white, warm, 0.2) * silver * silver * 0.55;
    float sway = 0.38 * sin(f.beat.y * M_PI_F / 4); float3 q = r; q.xz = turn(sway) * r.xz;
    c += hue(h, now) * (smoothstep(0.45, 0.95, dot(q, float3(-0.885, -0.10, 0.455))) * 1.6 + behind * smoothstep(0.25, -0.75, r.x) * 0.80);
    c += hue(h, now - 0.286) * (smoothstep(0.42, 0.95, dot(q, float3(0.820, -0.42, 0.389))) * 1.9 + behind * smoothstep(-0.25, 0.75, r.x) * 0.90);
    c += hue(h, now + 0.43) * smoothstep(0.66, 0.98, dot(q, float3(0.25, -0.72, 0.647))) * 1.5;
    c *= 0.20 + 1.35 * n.r * n.r;
    c *= mix(0.35, 1.0, smoothstep(-0.10, 0.02, r.y + 0.25 + 0.1 * r.x));                  // the dark floor
    float lit = saturate(dot(r, lampside(l))), k = pow(lit, 22.0), k2 = pow(lit, 260.0);
    c += mix(warm, white, 0.4) * k * 0.70 + white * k2 * 18;
    float lamp = smoothstep(0.26, 0.08, n.b) * smoothstep(0.55, 0.72, wide.g);
    return c + white * lamp * (1 + 8 * wide.r * wide.r);
}
/// The mirrors are coated like opera glasses: every row throws back its own hue most strongly, and like on soap film it
/// slides through its neighbours as the tile turns away.
inline float3 coat(float row, float chance, float slant, float now, Hues h, Look l) {
    float s = saturate(slant);
    float3 own = hue(h, rung(row, l) + now + (1 - s) * 0.30 + (chance - 0.5) * 0.10) * 1.9;
    return mix(float3(1), own * (0.55 + 0.9 * film(s, 0.30 + 0.35 * chance)), l.coated);
}

/// The spot of light on something that lies this way from the moon. x light, y a number of the tile it came from, z its row.
/// `soft` is 0 for a sharp one close to the moon and 1 for one that has come a long way.
inline float3 spot(float3 way, float3 lamp, float angle, float size, float soft, Look l) {
    float3 w = way / max(1e-4f, length(way));
    float3 halfv = w + lamp;
    Tile m = tile(lean(halfv / max(1e-4f, length(halfv)), l), angle, l);
    float3 h = hash23(m.id + 5); float2 o = m.uv + (h.xy - 0.5) * 0.12;
    float d = mix(length(o), max(abs(o.x), abs(o.y)) * 1.12, l.square) * (0.80 + 0.75 * h.x * h.x);
    return float3(smoothstep(size, size * mix(0.55, -0.15, soft), d) * (0.10 + 1.35 * h.z * h.z), h.z, m.id.x);
}
/// Its colour: white hot in the heart of a strong one, its own hue around it, and towards violet where it's faint.
inline float3 shed(float3 s, float here, float core, Hues h, Look l, float3 white) {
    return mix(fades(h, rung(s.z, l) + here, 0.75 * (1 - saturate(s.x * 1.4))), white, core * saturate(s.x) * s.y) * s.x;
}

/// Dust that sparkles where light falls on it. Every grain flashes for a moment, in its own time.
inline float glitter(float2 p, float cells, float t, float fine) {
    float2 q = p * cells, i = floor(q); float3 h = hash23(i + cells);
    float turn = sin(t * (0.7 + 1.9 * h.z) + h.x * 40); turn *= turn; turn *= turn; turn *= turn;
    float d = length(q - i - 0.5 - (h.xy - 0.5) * 0.8) / cells, size = fine * (0.55 + 0.9 * h.z * h.z);
    return exp(-d * d / (size * size)) * turn * (0.3 + 1.6 * h.y * h.y);
}

// MARK: - Behind the dancer

float4 back(float2 p, constant Frame &f, texture2d<float> noise) {
    Look l = look(f); Hues h7 = hues(f);
    float t = f.time.x, px = f.view.y * 2, fine = f.view.y * 1.3, angle = spin(l, f), s = dropped(f), creeps = creep(f);
    float open = max(opened(0, f), opened(3, f));
    float3 deep = f.colours[0].rgb, white = f.colours[4].rgb;
    bool full = f.view.w > 0.6; float loud = full ? smoothstep(0.42, 0.60, f.mood.x) : 0.0, burst = blaze(s), stays = 0.30 * smoothstep(0.45, 0.85, f.mood.x);
    float2 C = moon(l, f), g = layer(p, 14, f), m = layer(p, 4.5, f) - C;
    float round = length(m), now = key(0, l, f), here = key(round, l, f);
    // At the drop the lamp hits the moon first. From there the light needs a quarter of a second for one height of the view, and
    // where it hasn't been yet, the held breath goes on.
    float since = s < 9 ? s - round * 0.25 * f.beat.w : 9.0, reached = blaze(since), hush = f.mood.w;
    if (s < 1.5) hush = saturate(f.mood.w / max(0.12, 1 - smoothstep(0.0, 0.3, s / max(0.5, f.beat.w)))) * (1 - smoothstep(0.0, 0.14, since)) * 1.12;
    float gentle = bpm_calm(f), beatPush = push(f) * f.mood.x * gentle;
    float power = (0.52 + 0.40 * f.sound.w + 0.08 * beatPush) * (1 - 0.78 * hush);
    // Every beat sends a soft ring of light outwards, over gas, floor and spots, and every new key a stronger one.
    float ring = exp(-pow((round - 0.10 - f.beat.x * 1.15) * 5.0, 2.0)) * (1 - f.beat.x) * f.mood.x * (1 - hush) * gentle;
    float fresh = exp(-pow((turned(round, f) - 0.9) * 1.5, 2.0)) * (0.3 + 0.7 * f.mood.x), shine = 1 + stays + 1.10 * reached + 0.65 * ring + 0.75 * fresh;

    // The dancers have the calmest place in the picture, above all a dark velvet halo around head and shoulders.
    float still = 0, quiet = 0; int np = many(f);
    for (int i = 0; i < np; i++) {
        Dancer a = dancer(i, f);
        float2 near = (p - a.middle) / float2(0.20, 0.55 * a.tall + 0.05);
        still = max(still, a.sure * exp(-dot(near, near) * 1.4));
        float2 face = (p - a.head + float2(0, 0.03 * a.tall)) / (float2(0.40, 0.36) * a.tall);
        quiet = max(quiet, a.sure * exp(-dot(face, face) * 1.05));
    }
    float calm = (1 - 0.58 * still) * (1 - 0.94 * quiet);
    float gasCalm = 1 - 0.84 * quiet;

    float horizon = f.veil.z; float3 ball = float3(C.x * 5, (C.y - horizon) * 5, -5);
    float2 low = layer(p, 2.4, f); float down = horizon - low.y, solid = smoothstep(0.0, 0.14, down);
    float across = smoothstep(-0.34, 0.34, g.x * l.side + 0.35 * g.y - 0.02), hues_at = here + mix(0.06, -0.44, across) + 0.04 * sin(f.beat.y * M_PI_F / 8);
    float3 wash = hue(h7, hues_at) * 0.85, c = 0;
    // Nobody sees the sky behind the moon or under the floor.
    if (solid < 1 && round > l.radius * 0.96) {
        // Gas, far away, lit by the moon: where it thins out towards the light, it shines. The leading hue lies opposite the
        // moon, its neighbours follow, and light changes its hue as it fades.
        float2 at = g * float2(0.34, 0.40) + float2(t * 0.0012, f.time.w * 3), dg = C - g, to = dg / max(1e-4f, length(dg)) * 0.035;
        float bend = noise.sample(smooth_repeat, at * 0.8 + 0.3, level(0)).r - 0.5;
        float gas = cloud(at + bend * 0.12, noise, full ? 3 : 2), ahead = full ? cloud(at + to + bend * 0.12, noise, 2) : gas;
        if (full) { float wisp = noise.sample(smooth_repeat, turn(0.5) * at * float2(2.6, 1.7) + bend * 0.35, level(0)).g; gas += (wisp - 0.62) * 0.42 * smoothstep(0.30, 0.60, gas); }
        float thick = smoothstep(0.36, 0.80, gas), edge = saturate(0.32 + (gas - ahead) * 2.6), lit = 1 / (1 + round * round * 9);
        wash = hue(h7, hues_at + (gas - 0.5) * 0.18) * 0.85;
        c = deep * (0.16 + 0.12 * lit) + (wash + white * lit * lit * 0.10) * thick * (0.08 + 1.25 * edge * edge) * (0.16 + 0.90 * lit) * power * (0.85 + 0.28 * shine) * gasCalm;

        if (full) {
            float2 star = stars(layer(p, 60, f), 42, 0.6, fine, t);
            c += star.x * starlight(star.y) * 1.45 * (1 - 0.9 * thick) * gasCalm;
        }

        // Spots on the gas: a far wall and a nearer veil. All of it stands in one hall, with the moon five steps away.
        float2 w = layer(p, 8, f), v = layer(p, 5.5, f); w.y -= horizon; v.y -= horizon;
        float3 wall = float3(w, -1) * 7.0 - ball, veil = float3(v, -1) * 6.2 - ball; wall.xy *= creeps; veil.xy *= creeps;
        float far = saturate(round * 1.5);
        float carry = 0.14 + 0.95 * thick, falls = carry * calm / (1 + dot(wall, wall) * 0.035) * power * shine;
        if (falls > 0.025) { float3 a = spot(wall, float3(-0.548, 0.10, -0.830), angle, 0.33, far, l); if (a.x > 0) c += shed(a, here, 0.25, h7, l, white) * 2.1 * falls; }
        falls = calm * (0.3 + 0.7 * thick) / (1 + dot(veil, veil) * 0.06) * power * shine;
        if (full && falls > 0.025) { float3 e = spot(veil, float3(0.20, 0.05, -0.978), angle, 0.24, far, l); if (e.x > 0) c += shed(e, here, 0.30, h7, l, white) * 1.35 * falls; }
    }

    // The floor: low mist over black lacquer. It carries the same spots, in perspective.
    if (down > 0) {
        float z = 0.5 / (down + 0.012); float3 on = float3(low.x * z, -0.5, -z) - ball; on.xz *= creeps;
        float mist = cloud(float2((low.x * z) * 0.16, -z * 0.20 + f.time.z * 0.0625), noise, full ? 2 : 1), softer = smoothstep(0.0, 0.35, down);
        float3 u = spot(on, float3(-0.507, -0.25, -0.826), angle, 0.33, 0.4 + 0.6 * softer, l), o = !full ? float3(0) : spot(on, float3(0.619, -0.10, -0.779), angle, 0.33, 0.4 + 0.6 * softer, l);
        float dim = exp(-dot(on.xz, on.xz) * 0.022) * mix(1.0, 0.40, smoothstep(0.18, 0.40, down)), wet = 0.25 + 1.0 * smoothstep(0.35, 0.75, mist);
        float3 floor = mix(hue(h7, hues_at), h7.g, 0.65) * 0.09 * smoothstep(0.35, 0.85, mist) * (0.3 + dim) + ((u.x > 0 ? shed(u, here, 0.26, h7, l, white) : float3(0)) + (o.x > 0 ? shed(o, here, 0.18, h7, l, white) : float3(0))) * 1.15 * wet * dim * shine;
        // The moon again, upside down in the lacquer, and a pool of light under everybody.
        float2 r = float2(low.x - C.x + (mist - 0.5) * 0.035, 2 * horizon - C.y - low.y) / l.radius; r.y *= 0.82; float back2 = 1 - dot(r, r);
        if (back2 > 0 && full) {
            float3 u = float3(r, sqrt(back2)); Tile i = tile(lean(u, l), angle, l); float3 h = hash23(i.id + 5); float2 e = smoothstep(0.54, 0.26, abs(i.uv));
            floor += hue(h7, rung(i.id.x, l) + now + (1 - u.z) * 0.30) * (0.20 + 0.75 * h.y * h.y + 1.6 * smoothstep(0.90, 1.0, h.z)) * (0.45 + 0.55 * e.x * e.y) * smoothstep(0.0, 0.5, back2) * (0.34 - 0.20 * mist);
        }
        float lies = 0; for (int i = 0; i < np; i++) { Dancer a = dancer(i, f); float2 pool = (p - float2(a.middle.x, a.floor)) / float2(0.17, 0.035); lies = max(lies, a.sure * exp(-dot(pool, pool))); }
        floor += mix(wash, white, 0.35) * lies * 0.30;
        c = mix(c, deep * 0.06 + floor * power, solid);
    }

    // The moon's ray setup — check disc early so sky-only effects skip pixels hidden behind the solid moon.
    float2 q = m / l.radius; float3 from = float3(0, 0, EYE), ray = normalize(float3(q, -EYE));
    float along = -dot(from, ray), reach = along * along - EYE * EYE, inside = reach + 1, size = px / l.radius;
    float miss = sqrt(max(0.0, -reach)), disc = smoothstep(1 + size * 0.5, 1 - size * 0.5, miss);

    if (disc < 0.995) {
        // A few very large, very soft bokeh spots close to the lens (calm around head & shoulders).
        if (full && solid < 0.90 && calm > 0.14) {
            float2 v = layer(p, 1.8, f);
            float3 big = spot(float3(v.x, v.y - horizon, -1) * 1.45 - ball, float3(0.35, 0.25, 0.90), angle, 0.54, 1.0, l);
            float bAmt = big.x * smoothstep(0.56, 0.86, big.y);
            if (bAmt > 0.002) c += fades(h7, rung(big.z, l) + here, 0.20) * bAmt * 0.28 * calm * power * shine * (1 - solid * 0.7);
        }

        // Light on its way: beams through the haze, a fan of hues around the moon. The ones in front run one way, the ones
        // behind the other. Glitter hangs in them, at two depths.
        float around = atan2(m.y, m.x) / (2 * M_PI_F), drift = angle / (2 * M_PI_F);
        float beams = smoothstep(0.42, 1.0, noise.sample(smooth_repeat, float2(around * 2 + drift * 2, 0.31 + round * 0.02), level(0)).r) + (full ? 1 : 0) * smoothstep(0.42, 1.0, noise.sample(smooth_repeat, float2(around * 3 - drift * 2, 0.73 + round * 0.02), level(0)).r);
        float thins = exp(-round * 3.0); float3 fan = fades(h7, around * 2 + here, 0.9 * (1 - thins));
        c += fan * beams * thins * (0.28 + 0.45 * stays + 0.70 * reached + 0.22 * ring) * power * calm * (1 - 0.92 * solid);
        float dust = glitter(layer(p, 6.5, f) + float2(0, t * 0.0045), 46, t, fine * 1.0) * 0.85;
        if (full) dust += glitter(layer(p, 2.4, f) + float2(5, t * 0.0115), 22, t, fine * 1.55) * 1.05;
        c += mix(fan, white, 0.35) * dust * (0.24 + 1.2 * beams + 0.7 * ring + 1.4 * reached) * (0.25 + 2.0 * thins) * power * (0.6 + 0.8 * f.mood.x) * (1 - 0.7 * solid) * gasCalm;
        c += (white * 0.07 + wash * 0.26) * exp(-max(0.0, miss - 1) * 3.2) * power * (1 - disc) * gasCalm;
    }

    // Open, it shows what burns inside. The light comes out between the rings as sheets, each in the hue of its row.
    float burns = saturate(open * 1.4) * (0.60 + 0.38 * burst);
    // The heart: white-hot only in the very middle and open gaps, then gold, turquoise/coral and magenta along the wave.
    float3 heat = hue(h7, (2.2 - 2.2 * smoothstep(0.10, 0.90, miss)) / 7 + wave(0, f));
    float3 heart = white * 2.2 * exp(-miss * miss * 55) + heat * (1.20 * exp(-miss * miss * 3.2) + 0.12);
    if (open > 0.001 && disc < 1) {
        float2 way = q / max(1e-3, length(q)); float up = asin(clamp(lean(float3(way * 0.985, 0.17), l).y, -1.0, 1.0)) / l.step + l.rows / 2, row = floor(up), h = hash11(row * 3.1 + 2);
        float sheet = (int(row) & 1) ? smoothstep(0.50, 0.0, abs(up - row - 0.5)) * (0.10 + 1.5 * h * h) * smoothstep(0.15, 0.55, cos((row + 0.5 - l.rows / 2) * l.step)) : 0.0;
        sheet *= 0.55 + 0.9 * noise.sample(smooth_repeat, float2(miss * 0.05 - t * 0.04 + h, h * 7), level(0)).r;
        c += mix(hue(h7, rung(row, l) + here), white, 0.12 * exp(-(miss - 1) * 1.5)) * sheet * exp(-max(0.0, miss - 1) * 0.62) * smoothstep(0.98, 1.10, miss) * burns * 0.90 * power * calm * (1 - disc) * (1 - 0.95 * solid);
    }
    if (disc > 0) {
        float3 u = normalize(from + ray * (along - sqrt(max(0.0, inside))));
        Tile i = tile(lean(u, l), angle, l); float3 h = hash23(i.id + 5);
        float3 n = normalize(mix(unlean(i.middle, l), u, 0.12) + (h - 0.5) * 0.17); float slant = -dot(u, ray);
        float2 fp = footprint(u, ray, size, l), e = 1 - smoothstep(0.462 - fp, 0.462 + fp * 0.3, abs(i.uv));
        float3 mirror = min(hall(reflect(ray, n), now, h7, l, f, noise) * (0.45 + 0.85 * h.z), mix(0.9, 16.0, smoothstep(0.08, 0.45, slant))) * coat(i.id.x, h.x, -dot(n, ray), now, h7, l);
        mirror *= 1 + 0.45 * (smoothstep(0.30, 0.44, i.uv.y) - smoothstep(0.30, 0.44, -i.uv.y));
        mirror *= 1 + 1.1 * beatPush * (1 - hush) * smoothstep(0.72, 0.92, fract(h.y * 7 + 0.31 * floor(f.beat.y)));
        bool gone = loose(i.id) && away_from_home(i.id, opened(shell(i.id.x, l), f), loud, l, f);
        // With a new key, light runs over the moon from pole to pole, row by row.
        float runs = turned(0, f) / 2.6, passes = runs < 1.3 ? exp(-pow((i.id.x / l.rows - 1.1 + runs) * 8, 2.0)) * (0.35 + 0.65 * loud) * (1 - hush) : 0.0;
        mirror += hue(h7, rung(i.id.x, l) + now) * passes * (0.5 + 1.4 * h.y);
        // A stray clicks into place: it lights up, and a ring of light in its hue runs from tile to tile.
        float row = landed(f), late = fmod(f.beat.y, 4.0), away = acos(clamp(dot(i.middle, home(row, angle, l)), -1.0, 1.0));
        float click = row < l.rows ? (smoothstep(0.05, 0.03, away) * 5 * exp(-late * 3.5) + exp(-pow((away - late * 0.75) * 7, 2.0)) * 1.2 * exp(-late * 2.6)) * loud * (1 - open) : 0.0;
        mirror += mix(hue(h7, rung(row, l) + now), white, 0.4) * click;
        // The tiles in front of the heart stay dark against it, with crisp lit rims from the white-hot light in the gaps.
        float against = burns * exp(-miss * miss * 1.15);
        float rim = smoothstep(0.32, 0.47, max(abs(i.uv.x), abs(i.uv.y)));
        mirror = mirror * (1 - 0.88 * against) + (heat * 1.45 + white * 0.25) * rim * against;
        // Rich indigo grout floor so dark tile seams never drop to dead zero pixels.
        float3 grout = deep * 0.60 + wash * 0.025;
        float3 gap = grout + heart * max(burns, 0.14 * loud);
        float3 tileCol = mirror * (e.x * e.y) + (grout + heart * burns * 0.35) * (1 - e.x * e.y);
        c = mix(c, (gone ? gap : tileCol) * power * 1.18, disc);
    }
    // Loose tiles: the same grid on wider and wider shells, a row on each. So they hang in rings, every ring in its own hue,
    // and find their way home.
    if (open > 0.001 && miss < 3.15) {
        float flash = smoothstep(0.0, 0.2, s) * exp(-max(0.0, s - 1) * 1.5); float3 white_lamp = lampside(l);
        for (int j = 0; j < SHELLS; j++) {
            if (miss >= 1 + 1.15 * OUT[j]) continue;
            float op = opened(j, f), wide = 1 + op * OUT[j], hit = reach + wide * wide, bow = op * (j - 1.5) * 0.16;
            if (hit <= 0 || op < 0.001) continue;
            float turned = spin(l, f, j * 0.06 * f.beat.w) + op * (j * 0.35 - 0.5);
            for (int side = 1; side >= -1; side -= 2) {
                if (side > 0 && disc > 0.5) continue;
                float way = along + side * sqrt(hit); if (way < 0.3) continue;
                float3 u = (from + ray * way) / wide, o = lean(u, l); o.yz = turn(bow) * o.yz;
                float row = clamp(floor(asin(clamp(o.y, -1.0, 1.0)) / l.step + l.rows / 2), 0.0, l.rows - 1);
                if (!(int(row) & 1) || shell(row, l) != j) continue;
                Tile i = tile(o, turned, l);
                if (full && (int(row) & 3) == 1 && i.id.y == seat(row, columns(row, l))) {   // a stray on its own flight comes later, the others stay in their ring
                    float since = f.beat.y - LANDS[int(row) / 4 & 7]; since -= 32 * floor(since / 32); if (since >= 4) continue;
                }
                float3 h = hash23(i.id + 5), mid = i.middle;
                // Once a beat a flip runs around the ring. Half a turn, and a mirror looks the same again.
                float aroundRing = atan2(mid.x, mid.z) / (2 * M_PI_F) + 0.5, flip = M_PI_F * smoothstep(0.0, 0.42, f.beat.x - aroundRing * 0.55) * smoothstep(0.55, 0.85, op) * smoothstep(1.4, 2.4, s);
                mid.yz = turn(-bow) * mid.yz; mid = unlean(mid, l);
                float2 e = i.uv * wide; float thin = cos(flip); e.y /= max(0.07, abs(thin));
                float2 fp = footprint(u, ray, size * way / EYE, l); fp.y /= max(0.07, abs(thin)); float2 cover = 1 - smoothstep(0.462 - fp, 0.462 + fp, abs(e));
                float area = cover.x * cover.y; if (area <= 0) continue;
                float3 cr = cross(float3(0, 1, 0), mid); float crLen = length(cr);
                float3 east = crLen > 1e-4f ? cr / crLen : float3(1, 0, 0);
                float3 n = mid * thin + cross(mid, east) * sin(flip);
                n = normalize(mix(n, normalize(white_lamp - ray), flash * 0.65) + (h - 0.5) * 0.17 * (1 - flash * 0.65) + float3(e * 0.03, 0));
                float3 mirror = min(hall(reflect(ray, n), now, h7, l, f, noise) * (0.54 + 1.02 * h.z), 2.4) * coat(i.id.x, h.x, abs(dot(n, ray)), now, h7, l);
                // The far half looks at us with the side that faces the heart; the near half stays dark against the heart with crisp lit rims.
                mirror += hue(h7, rung(i.id.x, l) + now) * burns * (side > 0 ? 0.85 : 0.10) / (wide * wide);
                mirror = mix(mirror, mix(hue(h7, rung(i.id.x, l) + now), white, 0.06) * (0.85 + 0.8 * h.z * h.z), flash * 0.48);
                if (side < 0) {
                    float against = burns * disc * exp(-miss * miss * 1.0);
                    float rim = smoothstep(0.32, 0.45, max(abs(e.x), abs(e.y)));
                    mirror = mirror * (1 - 0.88 * against) + (heat * 1.45 + white * 0.22) * rim * against;
                }
                mirror *= 1 + 0.45 * (smoothstep(0.30, 0.44, e.y) - smoothstep(0.30, 0.44, -e.y));
                c = mix(c, mirror * power * (side > 0 ? 0.65 : 1.0), area);
            }
        }
    }
    // The strays, as real little plates that turn in the air.
    float far2 = dot(q, q);
    if (full && (open > 0.001 || loud > 0) && far2 < EDGE[3]) {
        float3x3 rotBack = float3x3(unlean(float3(1, 0, 0), l), unlean(float3(0, 1, 0), l), unlean(float3(0, 0, 1), l));
        for (int n = 0; n < 8; n++) {
            float row = n * 4 + 1; int j = shell(row, l); if (far2 > EDGE[j] || row >= l.rows) continue;
            float since = f.beat.y - LANDS[n]; since -= 32 * floor(since / 32); if (since < 4) continue;
            float op = opened(j, f);
            float2 fly = flight(since, op, loud); if (fly.x < 0.001) continue;
            float free = smoothstep(0.0, 0.5, fly.x), lap = (fly.y - rint(fly.y)) * 2 * M_PI_F * free, wide = 1 + fly.x * OUT[j];
            float3 mid = home(row, spin(l, f, op > 0.001 ? j * 0.06 * f.beat.w : 0.0) + fly.x * (j * 0.35 - 0.5) + lap, l), place = rotBack * mid * wide;
            float close = EYE / (EYE - place.z); if (length_squared(q - place.xy * close) > close * close * l.step * l.step * 0.62) continue;
            float3 rawE = float3(mid.z, 0, -mid.x); float rawEL = length(rawE);
            float3 east = rotBack * (rawEL > 1e-4f ? rawE / rawEL : float3(1, 0, 0)), up = place / wide, north = cross(up, east);
            float tumble = M_PI_F * 6 * fly.y * free; float3 face = up * cos(tumble) + north * sin(tumble); north = north * cos(tumble) - up * sin(tumble);
            float slant = dot(ray, face); slant = abs(slant) < 0.05 ? (slant < 0 ? -0.05 : 0.05) : slant;
            float way = dot(place - from, face) / slant; if (way < 0.3 || (disc > 0.5 && way > along)) continue;
            float3 hit = from + ray * way - place; float2 e = float2(dot(hit, east), dot(hit, north)) / l.step;
            float2 fp = size * way / EYE / l.step * 0.62 * sqrt(1 + pow(float2(dot(ray, east), dot(ray, north)) / slant, 2.0)), cover = 1 - smoothstep(0.462 - fp, 0.462 + fp, abs(e));
            float area = cover.x * cover.y; if (area <= 0) continue;
            float3 mirror = min(hall(reflect(ray, normalize(face + float3(e * 0.04, 0))), now, h7, l, f, noise) * 1.5, 5.0) * coat(row, 0.5, abs(slant), now, h7, l);
            c = mix(c, (mirror + hue(h7, rung(row, l) + now) * 0.18) * power * 1.15, area);
        }
    }
    return float4(max(float3(0.0), c), 1);
}

// MARK: - Around the dancer

/// Fast local-segment trail query: finds nearest coarse point in 6 taps, then refines only the segments around it.
/// Uses `continue` (never `break`) across tracking gaps so trails stay continuous, while avoiding full 16-segment cubic Hermite overhead.
inline float3 fast_trail(float2 p, constant float4 *at, bool full, bool crowd) {
    float least = 1e9, maxSpd = 0; int best = -1;
    int step = full ? 3 : 5;
    for (int i = 0; i < 16; i += step) {
        float4 a = at[i]; if (a.z < 0) continue;
        float d2 = length_squared(p - a.xy);
        if (d2 < least) { least = d2; best = i; }
        maxSpd = max(maxSpd, a.w);
    }
    if (best < 0 || maxSpd < 0.14f || least > 0.18f) return float3(9, 0, 0);
    int lo = max(0, best - (crowd ? 2 : 3)), hi = min(14, best + ((full && !crowd) ? 2 : 1));
    float minD2 = 1e9, age = 0, spd = 0;
    for (int i = lo; i <= hi; i++) {
        float4 a = at[i], b = at[i + 1]; if (a.z < 0 || b.z < 0) continue;
        float2 v = b.xy - a.xy, o = p - a.xy;
        float t = saturate(dot(o, v) / max(1e-7f, dot(v, v)));
        float d2 = length_squared(o - v * t);
        if (d2 < minD2) { minD2 = d2; age = mix(a.z, b.z, t); spd = mix(a.w, b.w, t); }
    }
    return float3(sqrt(minD2), age, spd);
}

/// Hands write with tapered, crumbling mirror-dust ink: hot and thin at the hand, wider and torn into flipping tiles with age.
inline float4 written(float2 p, float now, constant Frame &f, texture2d<float> noise, bool full) {
    float3 c = 0; float cover = 0; float3 white = f.colours[4].rgb;
    int all = many(f), np = full ? all : 1;
    bool crowd = all > 1;
    for (int who = 0; who < np; who++) {
        Dancer a = dancer(who, f);
        float2 far = abs(p - a.middle - float2(0, 0.12 * a.tall)) / (float2(0.56, 0.74) * a.tall);
        float within = smoothstep(1.0f, 0.80f, max(far.x, far.y));
        if (a.sure < 0.05 || within <= 0.0f) continue;
        float theirs = 0.13 * who;
        for (int k = 0; k < 2; k++) {
            int hand = who * 2 + k;
            float3 w = fast_trail(p, f.trail + hand * 16, full, crowd);
            if (w.x > (full ? 0.055f : 0.036f)) continue;
            float age = saturate(w.y / 1.55f), fast = smoothstep(0.14f, 0.85f, w.z), left = 1.0f - age;
            if (fast * left <= 0.01f) continue;
            if (!full) {
                float u = w.x / max(0.0028f + 0.012f * age, f.view.y);
                float light = (exp(-u * u) * (1.2f - 0.8f * age) + exp(-pow(w.x / 0.0024f, 2.0f)) * exp(-age * 3.5f) * 2.2f) * fast * left * within;
                if (light < 0.01f) continue;
                float3 own = quick_hue(f, now + 0.10f + w.y * 0.45f);
                c += mix(own, white, 0.45f * smoothstep(1.0f, 3.0f, light)) * light * 0.34f;
                continue;
            }
            float2 q = p + float2(0.009f * sin(w.y * 3.0f + p.y * 28.0f), -0.032f * w.y) * age;
            float torn = noise.sample(smooth_repeat, q * 1.9f + float2(hand * 0.23f, f.time.w), level(0)).r;
            float width = (0.0024f + 0.0145f * pow(age, 0.75f)) * (0.65f + 0.55f * fast) * (0.55f + 0.90f * torn);
            float u = w.x / max(width, f.view.y * 0.9f);
            float body = exp(-u * u) * smoothstep(age * 0.90f - 0.24f, age * 0.90f + 0.16f, torn + 0.12f);
            float core = exp(-pow(w.x / 0.0022f, 2.0f)) * exp(-age * 3.5f);
            float light = ((body * (0.45f + 1.85f * exp(-age * 2.4f)) + core * 2.9f) * fast * smoothstep(0.0f, 0.35f, left)
                        + exp(-w.x * mix(150.0f, 60.0f, age)) * 0.20f * fast * left * left) * within;
            if (light < 0.008f) continue;
            float3 own = quick_hue(f, now + 0.10f + theirs + w.y * 0.45f);
            c += mix(own, white, 0.50f * smoothstep(1.2f, 3.4f, light)) * light * 0.32f;
            float2 cell = q * 46.0f, j = floor(cell), e = cell - j - 0.5f; float3 h = hash23(j + hand * 31);
            float turns = f.time.x * (2.5f + 3.0f * h.x) + h.y * 6.28f, thin = cos(turns);
            e = turn((h.z - 0.5f) * 1.6f) * (e - (h.xy - 0.5f) * 0.3f); e.y /= max(0.12f, abs(thin));
            float s = 0.24f * smoothstep(0.015f, 0.10f, light * (0.5f + h.z)), fp = f.view.y * 46.0f;
            float2 m = 1.0f - smoothstep(s - fp, s + fp, abs(e));
            float tile = m.x * m.y * step(h.z, 0.74f) * smoothstep(0.02f, 0.08f, s);
            float sheen = pow(0.5f + 0.5f * sin(turns * 2.0f + h.y * 5.0f + e.x), 5.0f);
            c = c * (1.0f - tile) + (quick_hue(f, now + theirs + h.y * 0.5f + w.y * 0.45f) * (0.35f + 0.7f * abs(thin)) + white * 2.2f * sheen) * tile;
            cover = max(cover, tile);
        }
    }
    return float4(max(float3(0.0), c), saturate(cover));
}

float4 aura(float d, float2 edge, float2 p, constant Frame &f, texture2d<float> noise) {
    if (f.dancer.w < 0.005) return float4(0);
    bool full = f.view.w > 0.6;
    float outerD = full ? 0.095f : 0.045f;
    float maxD = full ? 0.48f : 0.16f;
    // Fast global exit: fades smoothly well before the stage's 0.6 cutoff so long hand trails never clip harshly.
    if (d > maxD || d < -0.014f) return float4(0);

    Look l = look(f); float2 C = moon(l, f);
    float3 warm = f.colours[3].rgb, white = f.colours[4].rgb;
    float t = f.time.x, gentle = bpm_calm(f);
    float power = (0.70 + 0.28 * f.sound.w + 0.09 * push(f) * f.mood.x * gentle) * (1 - 0.55 * f.mood.w) * (1 + 0.14 * f.mood.z);
    float now = key(length(p - C), l, f);

    float4 hands_light = (full || d < 0.16f) ? written(p, now, f, noise, full) : float4(0);
    float edgeFade = smoothstep(maxD, maxD - (full ? 0.10f : 0.06f), d);
    hands_light *= edgeFade;
    bool onBody = (d <= outerD && d >= -0.012f);
    if (!onBody && hands_light.a <= 0.0f && (hands_light.r + hands_light.g + hands_light.b) <= 0.001f) return float4(0);

    // Keep the head calm so bloom never washes haze over the face.
    float headCalm = 1.0; int np = full ? many(f) : 1;
    for (int i = 0; i < np; i++) {
        Dancer a = dancer(i, f);
        float2 fh = (p - a.head) / (a.headR * float2(2.6, 2.5));
        headCalm = min(headCalm, 1 - 0.90 * a.sure * exp(-dot(fh, fh) * 0.90));
    }

    float handCalm = mix(0.45f, 1.0f, headCalm);
    hands_light.rgb *= power * handCalm;
    hands_light.a = saturate(hands_light.a * handCalm);
    if (!onBody) return float4(max(float3(0.0), hands_light.rgb), hands_light.a) * f.dancer.w;

    float2 out = edge / max(1e-4, length(edge));
    // The rim is the moon's light on the edge of the body. Hues flow up through it, strong on the side of the moon. On the other
    // side the opposite hue only shimmers, like the edge of a soap bubble.
    float faces = facing(d, edge, p, C, f), shine = faces * faces;
    float dim = full ? noise.sample(smooth_repeat, float2(edge.x * 0.3 + p.x * 1.1, p.y * 1.1 - t * 0.03), level(0)).r : 0.55f;
    float flows = now + (full ? 0.13 * whose(p, f) : 0.0f) + (p.y - f.dancer.y) * 0.95 - t * 0.0625 + d * 3.5;
    float3 tint = quick_hue(f, flows + (dim - 0.5) * 0.4), other = quick_hue(f, flows + 0.45 + dim * 0.5);
    float inside = smoothstep(-0.012, -0.003, d), core = smoothstep(0.0075, -0.0015, d) * inside;
    float halo = exp(-max(0.0, d) * 34) * inside * smoothstep(outerD, outerD * 0.45f, d);
    float shimmer = (1 - faces) * smoothstep(0.35, 0.75, dim) * 0.55;
    float glintSpot = full ? smoothstep(0.55, 0.92, noise.sample(smooth_repeat, (p - C) * 4.5 + float2(t * 0.14, -t * 0.09), level(0)).g) : 0.0;
    float3 c = tint * (halo * 0.36 + core * 0.56) * shine + mix(tint, white, 0.7) * core * (0.88 + 0.45 * glintSpot) * shine * faces;
    c += other * shimmer * (core * 0.50 + halo * 0.15);
    c *= power * headCalm;
    float a = saturate((core * 0.82 * max(shine, shimmer) + halo * 0.14 * shine) * headCalm);

    // Small mirrors that flip on their way up (smoothly faded in as energy rises so they never pop between frames).
    if (full && d > 0.015) {
        float2 q = float2(p.x, p.y - t * 0.0625) * 28, i = floor(q); float3 h = hash23(i);
        float share = 0.05 + 0.15 * f.mood.x;
        if (h.z < share) {
            float2 e = fract(q) - 0.5 - (h.xy - 0.5) * 0.36; float there = d - dot(e / 28, out);
            float appear = smoothstep(0.0, 0.08, share - h.z);
            float shown = smoothstep(0.020, 0.035, there) * smoothstep(0.092, 0.046, there) * appear;
            if (shown > 0.005) {
                float flip = t * (1.6 + 1.6 * h.x) + h.y * 6.28, thin = cos(flip);
                e = turn((h.x - 0.5) * 1.2) * e; e.y /= max(0.08, abs(thin));
                float s = 0.215 * smoothstep(0.0, 0.45, shown), fp = f.view.y * 28;
                float2 k = 1 - smoothstep(s - fp, s + fp, abs(e));
                float cover = saturate(k.x * k.y * shown * headCalm);
                float sheen = pow(0.5 + 0.5 * sin(flip * 2 + e.x * 2.2 + e.y * 1.2 + h.y * 4), 6.0);
                float3 tileC = (quick_hue(f, h.y * 1.4 + now + thin * 0.25) * (0.25 + 0.6 * abs(thin)) + mix(warm, white, 0.6) * (0.06 + 2.4 * sheen)) * power;
                c = mix(c, tileC, cover);
                a = max(a, cover);
            }
        }
    }
    float3 outRgb = max(float3(0.0), c * (1 - hands_light.a) + hands_light.rgb) * f.dancer.w;
    float outA = saturate(max(a, hands_light.a) * f.dancer.w);
    return float4(outRgb, outA);
}

// MARK: - In front of the dancer

/// Geometric coverage of torso and legs (below the neck) so we can skip skin lighting on empty background pixels.
inline float body_depth(float2 p, constant Frame &f, thread Dancer &who) {
    who = dancer(whose(p, f), f); float tall = who.tall; float2 neck = who.neck, hip = who.hip;
    if (who.sure < 0.01 || abs(p.x - who.middle.x) > 0.38 * tall || p.y > neck.y - 0.01) return 0;
    auto limb = [&](float2 a, float2 b, float r) { float2 v = b - a; float h = saturate(dot(p - a, v) / max(1e-5, dot(v, v))); return saturate(1 - length(p - a - v * h) / r); };
    float body = limb(neck - float2(0, 0.06 * tall), hip, 0.11 * tall), one = who.feet.x < who.feet.z ? -1.0 : 1.0;
    auto leg = [&](float2 foot, float out) {
        float2 a = hip + float2(0.055 * out, -0.05) * tall, v = foot + float2(0, 0.03 * tall) - a; float h = saturate(dot(p - a, v) / max(1e-5, dot(v, v)));
        return saturate(1 - length(p - a - v * h - float2(0.10 * out * h * (1 - h) * tall, 0)) / (mix(0.055, 0.036, h) * tall));
    };
    return max(body, max(leg(who.feet.xy, one), leg(who.feet.zw, -one)));
}

/// Two or three soft mirror spots glide gently over the dancer's torso and legs, bending with the body and staying clear of face and Juju.
inline float3 skin(float2 p, float deep, Dancer who, Look l, constant Frame &f) {
    float neckFade = smoothstep(who.neck.y - 0.01f, who.neck.y - 0.07f * who.tall, p.y);
    float there = smoothstep(0.0, 0.40, deep) * neckFade;
    float pal = f.juju.w > 0 ? smoothstep(0.62, 0.80, length((p - f.juju.xy) / max(0.05, f.juju.z))) : 1.0;
    if (there * pal <= 0.001) return 0;
    float2 C = moon(l, f); float3 white = f.colours[4].rgb;
    float3 way = float3(p - C, 0.34 + 0.10 * sqrt(deep));
    float3 a = spot(way, float3(0.32, 0.22, 0.92), spin(l, f), 0.46, 0.82, l);
    float keep = smoothstep(0.42, 0.80, a.y);
    if (a.x * keep <= 0.001) return 0;
    float now = key(length(p - C), l, f);
    float3 light = mix(quick_hue(f, rung(a.z, l) + now), white, 0.20 * saturate(a.x) * a.y) * a.x * keep * 0.95;
    float s = dropped(f);
    return light * there * pal * who.sure * (0.55 + 0.45 * f.sound.w) * (1 - 0.8 * f.mood.w) * (1 + 0.35 * (s < 9 ? blaze(s - length(p - C) * 0.25 * f.beat.w) : 0.0));
}

float4 front(float2 p, constant Frame &f, texture2d<float> noise) {
    // Loose mirrors that fly past the lens, large and out of focus. They start wide of the dancer and leave at the sides.
    float2 q = p + f.eye.xy * 1.9; float wide = 0.5 * f.view.x;
    bool full = f.view.w > 0.6;
    int tiles = full ? 4 : 2;

    // Quick geometric hit test before computing look(f), so ~83% of pixels exit immediately.
    uint tileMask = 0;
    for (int i = 0; i < tiles; i++) {
        float go = f.time.z * float(26 + i * 5) / 256 + i * 0.618, life = fract(go);
        float3 h = hash23(float2(i, floor(go)) + f.time.w * 50);
        float2 way = float2(cos(h.x * 6.283), sin(h.x * 6.283)), at = way * mix(0.8, 1.5, life * life) * float2(wide, 0.40) + float2(0, 0.02);
        float s = mix(0.010, 0.046, life * life) * (0.7 + 0.6 * h.y);
        if (length_squared(q - at) <= s * s * 5.2) tileMask |= (1u << i);
    }
    Dancer who;
    float deep = body_depth(p, f, who);
    if (tileMask == 0 && deep <= 0.001) return float4(0);

    Look l = look(f);
    float3 warm = f.colours[3].rgb, white = f.colours[4].rgb, c = 0; float cover = 0, now = key(0, l, f);
    if (tileMask != 0) {
        int np = many(f); float2 C = moon(l, f);
        for (int i = 0; i < tiles; i++) {
            if (!(tileMask & (1u << i))) continue;
            float go = f.time.z * float(26 + i * 5) / 256 + i * 0.618, life = fract(go);
            float3 h = hash23(float2(i, floor(go)) + f.time.w * 50);
            float2 way = float2(cos(h.x * 6.283), sin(h.x * 6.283)), at = way * mix(0.8, 1.5, life * life) * float2(wide, 0.40) + float2(0, 0.02);
            float s = mix(0.010, 0.046, life * life) * (0.7 + 0.6 * h.y), turns = f.time.x * (0.5 + 0.7 * h.z) + h.y * 6.283;
            float thin = cos(turns); float2 e = turn(h.z * 6.283 + f.time.x * 0.15) * (q - at); e.y /= max(0.16, abs(thin)); e /= s;
            float2 k = smoothstep(1.35, 0.55, abs(e)); float2 pal = (at - f.juju.xy) / max(0.05, f.juju.z);
            float free = 1; for (int j = 0; j < np; j++) { Dancer a = dancer(j, f); free = min(free, mix(1.0, smoothstep(0.8, 1.35, length((at - a.middle) / float2(0.15, max(0.1, 0.5 * a.tall)))), a.sure)); }
            free *= smoothstep(0.62, 0.95, length(pal)) * smoothstep(1.05, 1.5, length(at - C) / l.radius);
            float shown = k.x * k.y * smoothstep(0.0, 0.25, life) * smoothstep(1.0, 0.85, life) * free * smoothstep(0.0, 1.0, 1.5 + f.mood.x * 6 - i);
            float sheen = pow(0.5 + 0.5 * sin(turns * 2 + e.x * 0.7 + e.y * 0.4), 5.0);
            float3 mirror = quick_hue(f, h.x * 1.3 + now + thin * 0.3 + e.x * 0.06) * (0.18 + 0.40 * abs(thin)) + mix(warm, white, 0.5) * sheen * 1.3;
            float a = shown * 0.62; c = c * (1 - a) + mirror * a; cover = cover * (1 - a) + a;
        }
    }
    float power = (0.5 + 0.5 * f.sound.w) * (1 - 0.6 * f.mood.w) * (1 + 0.6 * f.mood.z);
    float3 bodySpots = deep > 0.001 ? skin(p, deep, who, l, f) : float3(0);
    return float4(max(float3(0.0), c * power + bodySpots * (1 - cover)), saturate(cover));
}

} }
SPACE_WORLD(mirrorball)
