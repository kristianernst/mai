// name: Eclipse
// for: rap, trap, drill
// colours: #05020C #5A20E6 #FF3D9C #FFA53C #D2E9FF
// ground: none
// echoes: 0
#include "Space.h"

namespace space { namespace eclipse {

// A black hole of mass 1, seen from 24 away and a few degrees above its disc. Light paths there stay in one plane, so
// every ray meets the disc at angles we know beforehand, and u = 1 / r along it follows u'' = 3u² - u. No marching through space.
// SHADOW is the radius of the black in heights of the view, EDGE the tangent of the angle where light just escapes.
constant float FAR = 24, SHADOW = 0.172, EDGE = 0.21189, INNER = 5.7, OUTER = 17, TURN = 6.2831853;

// MARK: - Clocks

/// Beats since the drop, 99 when there was none. The drop is gone after eight.
inline float since(constant Frame &f) { return f.mood.z > 0.001 ? (1 - f.mood.z) * 8 : 99; }
/// Space leans towards the dancer for one beat: in fast, out slowly, a little too far, and still.
inline float lean(constant Frame &f) {
    float x = since(f);
    return x > 3 ? 0 : smoothstep(0.0, 0.32, x) * exp(-max(0.0, x - 0.35) * 2.6) * cos(max(0.0, x - 0.35) * 2.4);
}
/// The flare of the drop: up within a twelfth of a beat, then down, and a third of it stays for a bar.
inline float flare(constant Frame &f, float late = 0) { float x = since(f) - late; return x > 9 || x < 0 ? 0 : smoothstep(0.0, 0.12, x) * (0.70 * exp(-x * 0.75) + 0.30 * smoothstep(8.0, 4.0, x)); }
/// Every eight bars the hole takes a star. Beats since it came into sight: torn from 7, swallowed at 15 on the first beat of the next eight bars, all gone at 21.
inline float meal(constant Frame &f) { return fract((f.beat.y - 17) / 32) * 32; }
/// The disc flares when the star arrives.
inline float feast(constant Frame &f) { float x = meal(f) - 15; return x < 0 ? 0 : smoothstep(0.0, 0.2, x) * exp(-x * 0.42) * (0.35 + 0.65 * f.mood.x); }
/// The key of colour. It moves on with every star the hole has taken, and a loud part has another one than a quiet part.
inline float key(constant Frame &f) { float n = (f.beat.y) / 32; return 0.17 * (floor(n) + smoothstep(0.0, 0.10, fract(n))) + 0.30 * smoothstep(0.45, 0.90, f.mood.x); }

inline float2 centre(constant Frame &f) { return float2(f.eye.x * 0.5, 0.108 + f.eye.y * 0.3); }
inline float tilt(constant Frame &f) { return -0.19 + f.eye.z + 0.02 * sin(f.time.x * 0.11); }
/// Things with weight follow a beat: they get going late, are furthest a third of a beat later, and lie still before the next one.
inline float heavy(constant Frame &f, float seconds) { float x = fract(f.beat.x - seconds * f.beat.w); return smoothstep(0.0, 0.36, x) * smoothstep(1.0, 0.36, x) * f.sound.w; }
/// How bright the light burns. Loud songs burn, the held breath nearly puts it out, the drop and every star make it flare. It starts at the hole and
/// travels: late is how many beats it takes to get here.
inline float fire(constant Frame &f, float late = 0) {
    float bass = 0.5 * f.sound.x + 0.5 * f.sound.w * (0.35 + 0.65 * exp(-6 * fract(f.beat.x - late)));
    return (0.16 + 0.22 * f.mood.x + 0.50 * f.sound.w + 0.36 * bass) * (1 - 0.80 * f.mood.w) * (1 + 1.6 * flare(f, late) + 1.1 * feast(f));
}

// MARK: - Everybody

struct Body { float2 middle; float4 head; float tall, low; };
inline Body body_of(int i, constant Frame &f) {
    if (i == 0) return { f.dancer.xy, f.head, max(0.2, f.dancer.z), f.veil.w };
    float4 head = f.heads[i], feet = f.steps[i]; float low = min(feet.y, feet.w), tall = max(0.2, head.y + head.z - low);
    return { float2(mix(head.x, (feet.x + feet.z) * 0.5, 0.35), head.y - 0.30 * tall), head, tall, low };
}
/// Where a hand is. z is 0 without one.
inline float3 hand_of(int h, constant Frame &f) { float4 a = f.trail[h * 16]; return a.z >= 0 ? float3(a.xy, 1) : h < 2 ? float3(f.hands[h].xy, 1) : float3(9, 9, 0); }

// MARK: - Colour

/// Light that runs away from us is stretched to gold and ember, light that comes towards us is squeezed to blue and white. 0 leaves, 1 comes.
inline float3 tone(float h, constant Frame &f) {
    float3 gold = f.colours[3].rgb, rose = f.colours[2].rgb, violet = f.colours[1].rgb, ice = f.colours[4].rgb;
    float3 ember = mix(rose, gold, 0.62), blue = mix(violet, ice, 0.36); ember *= sqrt(ember) * 0.70; blue *= sqrt(blue) * 1.35;
    float3 c = mix(ember, gold, smoothstep(0.02, 0.19, h));
    c = mix(c, rose, smoothstep(0.20, 0.40, h));
    c = mix(c, violet * 1.25, smoothstep(0.38, 0.57, h));
    c = mix(c, blue, smoothstep(0.56, 0.76, h));
    return mix(c, ice, smoothstep(0.76, 1.10, h));
}
/// The same light where it's broad. This world is black and white: blue-white where it comes, gold-white where it leaves. Every hue is still there, in hairs.
inline float3 pale(float h, constant Frame &f) {
    float3 ice = f.colours[4].rgb, warm = mix(ice, f.colours[3].rgb, 0.74); return mix(warm, ice, smoothstep(0.10, 0.58, h)) * mix(0.58, 1.05, smoothstep(0.0, 0.9, h));
}
inline float3 hair_of(float h, float hue, float much, constant Frame &f) { return mix(pale(h, f), tone(hue, f), much); }
/// The world's own colours as a wheel, for everything that plays in the key of the moment.
inline float3 wheel(float x, constant Frame &f) { float3 w = 0.5 + 0.5 * cos(TURN * (x + float3(0.0, 0.33, 0.67))); w *= w; return f.colours[1].rgb * w.x * 1.1 + f.colours[2].rgb * w.y + f.colours[3].rgb * w.z * 0.8; }
inline float4 round_to_whole(float4 x) { return floor(x + 0.5); }
/// Fine bands of colour, where light is bent so hard that it splits.
inline float3 bands(float x) { return 0.5 + 0.5 * cos(TURN * (x + float3(0.0, 0.33, 0.67))); }

/// How far white comes apart into its colours: always a little, wider on the hats, and a little more at the drop.
inline float apart(constant Frame &f) {
    float x = since(f), hat = exp(-fract(f.beat.y * 2) * 5) * f.sound.z;
    return 1 + 1.1 * hat + (x > 3 ? 0 : 0.7 * smoothstep(0.0, 0.16, x) * smoothstep(1.7, 0.7, x)) + 0.8 * feast(f);
}

// MARK: - The disc

/// Streaks on the disc: around is a whole number, so they close after one turn, and blur fades what is finer than a pixel.
inline float lane(float a, float r, float around, float fine, float blur) {
    float show = saturate(1.8 - fine * blur * 3.8);
    if (show <= 0) return 0.5;
    float2 q = float2(a * around, r * fine), i = floor(q), k = q - i; k = k * k * (3 - 2 * k);
    float x = i.x - around * floor(i.x / around), y = x + 1 >= around ? 0 : x + 1;
    float n = mix(mix(hash21(float2(x, i.y)), hash21(float2(y, i.y)), k.x), mix(hash21(float2(x, i.y + 1)), hash21(float2(y, i.y + 1)), k.x), k.y);
    return mix(0.5, n, show);
}

struct Gas { float3 light; float cover; };

/// The disc at one place. r and az say where, spin is the light's own turn about the axis, blur how much of r one pixel sees,
/// ahead is 1 on our side of the hole, where the outer gas runs on below the dancer's feet, and split how hard the light was bent on its way.
inline Gas disc(float r, float az, float spin, float blur, float px, float ahead, float feet, float split, constant Frame &f, texture2d<float> noise) {
    Gas g = { 0, 0 };
    if (r < INNER * 0.95 || r > (ahead > 0 ? 23 : OUTER)) return g;
    bool full = f.view.w > 0.5;
    float x = INNER / r, turns = pow(r, -1.5);
    // What comes towards us is brighter and bluer, what leaves us dimmer and redder: Doppler and gravity together.
    float shift = sqrt(max(0.05, 1 - 3 / r)) / max(0.3, 1 + spin * turns);
    // The gas turns, the inside faster than the outside, and winds itself up into arms. Two copies fade into each other before they get too tight.
    float knots = 0, lit = 0, soft = 0, hair = 0, fine = 0, web = 0, near_ = ahead * smoothstep(7.5, 10.5, r) * smoothstep(0.30, 0.12, blur); float3 sparks = 0, grains = 0;
    float az_px = 1, r_px = 1;
    if (full && near_ > 0) {
        // Half-res-safe footprints on the disc so grains and sparks never flicker when the eye moves.
        az_px = max(blur * 0.42, px * 1.25 * max(3.5, FAR - r * 0.88));
        r_px = max(blur, az_px);
    }
    for (int i = 0; i < 2; i++) {
        float life = f.time.z / 3.2 + 0.5 * i, age = fract(life), own = floor(hash11(fmod(floor(life), 320.0) + 40.0 * i) * 50) * 7, w = 1 - abs(age * 2 - 1);
        float gone = (age + 0.15) * 6.4, a = az / TURN - turns * gone;                    // how far it has turned
        float strand = lane(a, r + own + 11, 8, full ? 4.3 : 3.2, blur); hair += w * strand;
        soft += w * (full ? lane(a, r + own + 3, 5, 1.3, blur) : strand);                  // a hot phone gets one kind of streak instead of three
        fine += w * (full ? lane(a, r + own + 23, 13, 10.5, blur) : 0.5);
        if (near_ <= 0) { knots += w * (full ? lane(a, r + own, 31, 0.6, blur) : 0.5); continue; }
        // Close to us the gas shows what it's made of: clumps and gaps, threads between them, and light on the side towards the hole.
        float2 at = float2(a * 15, r * 0.042) + own * 0.13; float4 here = noise.sample(smooth_repeat, at, level(0));
        knots += w * here.r; web += w * here.g; lit += w * (full ? noise.sample(smooth_repeat, at + float2(0, 0.020), level(0)).r - here.r : 0.08);
        if (!full) continue;
        // Right in front of the lens a few flakes of rock tumble along, sharp, one side lit. They catch the light for a moment.
        if (blur < 0.05) {
            float2 g0 = float2(a * 240, (r + own) * 1.9), c0 = floor(g0), o0 = g0 - c0 - 0.5; float3 h0 = hash23(float2(c0.x - 240 * floor(c0.x / 240), c0.y + 7));
            if (h0.z > 0.66) {
                o0 -= (h0.xy - 0.5) * 0.5; float2 place = turn(h0.x * TURN) * float2(o0.x / 240 * TURN * r / az_px, o0.y / 1.9 / r_px); float big = (h0.z - 0.66) / 0.34; big = 1.35 + 2.0 * big * big;
                float shape = saturate((big + 1.0 - max(length(place), abs(place.x * 0.9 + place.y * 0.7) * 1.15)) / 2.2), flash = 0.5 + 0.5 * sin(f.time.x * (2 + 4 * h0.y) + h0.x * 40); flash *= flash; flash *= flash;
                grains += w * shape * mix(0.10, 1.0, smoothstep(-0.7, 0.7, place.x)) * (0.05 + 2.1 * flash) * mix(float3(1), bands(h0.y), 0.45) * smoothstep(0.05, 0.03, blur);
            }
        }
        // Hundreds of sparks ride on it, so one sees it turn. Never smaller than a half-res pixel.
        float2 q = float2(a * 110, (r + own) * 1.25), c = floor(q), o = q - c - 0.5; float3 h = hash23(float2(c.x - 110 * floor(c.x / 110), c.y)); if (h.z < 0.45) continue; o -= (h.xy - 0.5) * 0.6;
        float2 far = float2(o.x / 110 * TURN * r / az_px, o.y / 1.25 / r_px); float size = h.z * h.z;
        sparks += w * exp(-dot(far, far) / (2.6 + 5.0 * size * size)) * size * (0.25 + 0.75 * pow(0.5 + 0.5 * sin(f.time.x * (1.5 + 3 * h.x) + h.y * TURN), 3.0)) * mix(float3(1), bands(h.x), 0.55);
    }
    // Two copies laid over each other lose contrast, this gives it back.
    float even = 1 / sqrt(0.5 + 0.5 * pow(abs(fract(f.time.z / 1.6) * 2 - 1), 2.0));
    knots = 0.5 + (knots - 0.5) * even; soft = 0.5 + (soft - 0.5) * even; hair = 0.5 + (hair - 0.5) * even; fine = 0.5 + (fine - 0.5) * even; web = 0.6 + (web - 0.6) * even;
    // Arms, never alike, that trail behind the turn.
    float arm = az + 1.1 * log(r) - f.time.z * TURN * 41 / 1024, arms = 0.5 + 0.30 * sin(3 * arm + 2.6 * (knots - 0.5)) + 0.20 * sin(7 * arm + 1.3 + 3 * (soft - 0.5));
    float thick = smoothstep(0.34, 0.74, knots * 0.78 + 0.24 * arms), core = smoothstep(0.62, 0.92, knots) * thick;
    float lanes = smoothstep(0.30, 0.72, soft * 0.55 + hair * 0.45) * (0.10 + 1.25 * hair * hair + 0.75 * fine) * (0.50 + 0.85 * thick);
    float inside = smoothstep(INNER * 0.97, INNER * 1.05, r), outside = smoothstep(OUTER, OUTER * 0.42, r);
    float3 rim = exp(-pow((r - INNER * 1.09 - 0.11 * min(3.0, apart(f)) * float3(1, 0, -1)) / max(0.36, blur * 1.15), 2.0));     // the last orbit burns by itself, and its edge splits
    float hero = mix(0.42 * (1 - 0.55 * min(1.0, flare(f))), 1.0, ahead);          // the line in front burns brightest
    float3 power = (pow(x, 3.6) * outside * lanes * 1.6 + rim * (0.12 + 1.0 * lanes)) * hero;
    float ground = thick * (0.05 + 0.9 * web * web * web + 2.2 * saturate(lit * 2.6 + 0.05) + 0.25 * hair) + 1.2 * core * core;
    float floor_ = ahead * smoothstep(8.0, 13.0, r) * smoothstep(23.0, 18.5, r) * (1 + feet) * pow(12 / max(12.0, r), 1.3);
    float h = (shift * pow(x, 0.55) - 0.27) / 0.95, bright = pow(shift, 1.9);
    float3 own = hair_of(h, h + 0.9 * (hair - 0.5), 0.10 + 0.85 * smoothstep(0.56, 0.78, fine) * smoothstep(0.02, 0.12, r / INNER - 1.1), f);     // single threads carry a hue
    g.light = own * power * bright * mix(float3(1), 1.7 * bands(r * 0.62 + 0.1 * soft), split);
    // The floor plays in the key of the moment, and its thickest knots glow from inside.
    float3 low = mix(pale(h + 0.05 + 0.3 * core, f) * 0.80, wheel(key(f) + 0.035 * r + 0.22 * knots, f), 0.20), tiny = wheel(key(f) + 0.3 * r, f);
    g.light += floor_ * (low * ground * 0.036 + (tiny + 0.5 * own) * sparks * 0.24 * (0.35 + thick) * (0.7 + 0.8 * f.sound.z) + (low * 0.6 + 0.4) * grains * 0.20);
    // The kick runs outwards through the gas. The drop and every star send a wave through all the hues, all the way under the feet.
    float kick = exp(-pow((r - INNER - f.beat.x * 8) / 1.0, 2.0)) * exp(-f.beat.x * 2.6) * f.sound.x;
    g.light *= 1 + 1.4 * kick;
    float x0 = min(since(f), meal(f) >= 15 ? meal(f) - 15 : 99);
    if (x0 < 4.5) {
        float back_ = (INNER + x0 * 5.5 - r) / (1.5 + 0.5 * x0);                                        // 0 at the front of the wave, 1 at its end
        float wave = smoothstep(-0.10, 0.06, back_) * smoothstep(1.25, 0.2, back_) * exp(-x0 * 0.30);
        g.light += hair_of(0.9, 0.95 - 0.95 * saturate(back_), 0.15 + 0.75 * smoothstep(0.55, 0.85, back_), f) * wave * (0.25 + 1.2 * ground + 0.5 * lanes * x) * (0.05 + 0.40 * x * x * hero);
    }
    // Three glowing spots go round and round, one on every beat in turn. Bent light shows each of them up to three times.
    if (r < 10.6) {
        for (int i = 0; i < 3; i++) {
            float at = 6.9 + 1.25 * i; if (abs(r - at) > 1.0) continue;
            float turned = f.time.z * TURN * (188 - 43 * i) / 1024 + 2.1 * i, behind = turned - az; behind -= TURN * floor(behind / TURN);   // how far behind the spot we are
            float tail = exp(-behind * 2.1) + exp(-(TURN - behind) * (TURN - behind) * r * r * 1.6), beat = f.beat.y - i; beat = fract(beat / 3) * 3;
            g.light += hair_of(0.8, i == 0 ? 0.98 : i == 1 ? 0.36 : 0.14, 0.40, f) * exp(-pow((r - at) / 0.40, 2.0)) * tail * (0.22 + 0.9 * exp(-beat * 1.6) * f.sound.w) * mix(0.55, 1.0, ahead) * (0.5 + 0.5 * bright);
        }
    }
    g.light *= inside;
    g.cover = saturate(inside * (outside * (0.25 + 1.5 * lanes) + smoothstep(INNER * 1.8, INNER * 1.3, r)));
    return g;
}

/// The second image of the disc, the arc below the hole. It has seen half the disc from underneath, and needs only streaks and its burning edge.
inline Gas arc(float r, float az, float spin, float blur, constant Frame &f) {
    Gas g = { 0, 0 }; if (r < INNER * 0.95 || r > OUTER) return g;
    float x = INNER / r, turns = pow(r, -1.5), shift = sqrt(max(0.05, 1 - 3 / r)) / max(0.3, 1 + spin * turns), hair = 0;
    for (int i = 0; i < 2; i++) {
        float life = f.time.z / 3.2 + 0.5 * i, age = fract(life), own = floor(hash11(fmod(floor(life), 320.0) + 40.0 * i) * 50) * 7;
        hair += (1 - abs(age * 2 - 1)) * lane(az / TURN - turns * (age + 0.15) * 6.4, r + own + 11, 8, 3.4, blur);
    }
    float lanes = smoothstep(0.26, 0.74, hair) * (0.35 + 1.2 * hair * hair), inside = smoothstep(INNER * 0.97, INNER * 1.05, r), outside = smoothstep(OUTER, OUTER * 0.42, r);
    float3 rim = exp(-pow((r - INNER * 1.09 - 0.11 * float3(1, 0, -1)) / max(0.36, blur * 1.15), 2.0));
    float h = (shift * pow(x, 0.55) - 0.27) / 0.95; g.light = hair_of(h, h + 0.8 * (hair - 0.5), 0.16 + 0.5 * smoothstep(0.62, 0.80, hair), f) * (pow(x, 3.6) * outside * lanes * 1.6 + rim * (0.12 + lanes)) * inside * 0.42 * pow(shift, 1.9) * mix(float3(1), 1.7 * bands(r * 0.62), 0.22);
    g.cover = saturate(inside * (outside * (0.25 + 1.5 * lanes) + smoothstep(INNER * 1.8, INNER * 1.3, r)));
    return g;
}

// MARK: - The sky

/// Stars behind the hole. near and wide say how much sky one pixel sees outwards and around, so a star turns into an arc and never flickers.
/// split pulls its colours apart where the light is bent.
inline float3 lensed(float2 s, float2 out, float near, float wide, float px, float cells, float share, float size, float split, constant Frame &f) {
    float2 q = s * cells, i = floor(q), o = (q - i - 0.5);
    float3 h = hash23(i + cells);
    if (h.z > share) return 0;
    o = (o - (h.xy - 0.5) * 0.6) / cells;
    float a = dot(o, out), b = dot(o, float2(-out.y, out.x)), big = h.z / share;
    float k = size * (0.6 + 0.6 * big * big), sa = length(float2(k, max(near, px) * 0.95)), sb = length(float2(k, max(wide, px) * 0.95));
    float3 apart = a + split * float3(-1, 0, 1);
    float3 light = exp(-0.5 * (apart * apart / (sa * sa) + b * b / (sb * sb))) * k * k / (sa * sb) * smoothstep(0.16, 0.06, sa * cells);
    float hue = fract(h.x * 7.3 + h.y * 3.1);
    return light * mix(f.colours[4].rgb, tone(hue, f), 0.75 * smoothstep(0.2, 0.9, h.x)) * (0.25 + 2.4 * big * big * big);
}

/// Where the star is on its way in: an angle that starts at the upper right and runs over the top, slow at first, then faster and faster.
inline float path(float x) { return 0.12 + 1.0 * x + 13 * x * x * x * x * x; }

/// A star comes too close, is drawn out into a thread of light and winds into the disc. q is the place around the hole.
inline float3 thread_of(float2 q, float d, float px, bool full, constant Frame &f, texture2d<float> noise) {
    float w = meal(f), x = w / 15;
    if (w > 21 || d > 0.62) return 0;
    float torn = smoothstep(0.42, 0.85, x), head = path(x + 0.05 * smoothstep(0.40, 0.60, x)), tail = path(x - 0.30 * torn), turned = atan2(q.y, q.x) - 0.66, span = max(0.02, head - tail);
    turned -= TURN * floor((turned + 0.6) / TURN);
    float3 c = 0;
    if (torn > 0) for (int k = 0; k < 3; k++) {
        float a = turned + TURN * k, along = (a - tail) / span;
        if (along < -0.1 || along > 1.1) continue;
        // Never a neat spiral: it wanders, frays, and carries knots.
        float knot = noise.sample(smooth_repeat, float2(a * 0.11 - x * 0.35, 0.37), level(0)).r;
        float fray = full ? noise.sample(smooth_repeat, float2(a * 0.23 - x * 0.5, 0.71), level(0)).r : 0.5;
        float fall = 0.24 * exp(-a * 0.62), R = 0.178 + fall, off = (d - R - 0.030 * (knot - 0.5) * smoothstep(0.0, 1.5, a) * exp(-a * 0.22)) * R / length(float2(R, 0.62 * fall));
        float body = smoothstep(-0.02, 0.35, along) * smoothstep(1.02, 0.72, along) * smoothstep(13.0, 8.0, a), thin = max(px * 1.15, 0.0014 + 0.0034 * body * body * fray);
        float light = exp(-pow(off / thin, 2.0)) * body * (0.25 + 1.5 * knot * knot);
        float second = full ? exp(-pow((off - 0.010 * (fray - 0.35)) / max(px * 1.15, 0.0014), 2.0)) * body * 0.35 * fray : 0;     // a second strand that leaves and comes back
        // Its front falls fastest and is the hottest, the end of it glows out in gold.
        c += hair_of(0.10 + 0.95 * along, 0.10 + 0.95 * along + 0.2 * (fray - 0.5), 0.45, f) * light * 10 + pale(0.10 + 0.95 * along, f) * exp(-abs(off) / 0.012) * body * 0.70 + tone(0.45, f) * second * 9;
    }
    c *= torn / sqrt(1 + 0.25 * span);
    // While it is still a star: a hard small point that is pulled long.
    if (x < 0.75) {
        float a = mix(tail, head, 0.6), R = 0.178 + 0.24 * exp(-a * 0.62); a += 0.66; float2 on = float2(cos(a), sin(a)), ahead = float2(-on.y, on.x), to = q - R * on;
        float pulled = 1 + 5 * smoothstep(0.30, 0.55, x), far = length(float2(dot(to, ahead) / pulled, dot(to, on))), whole = smoothstep(0.0, 0.06, x) * smoothstep(0.72, 0.48, x);
        float core_s2 = max(0.000014, px * px * 2.2);
        c += (f.colours[4].rgb * (exp(-far * far / core_s2) * 5 + 0.12 * exp(-far / 0.010)) + pale(0.2, f) * exp(-far / 0.022) * 0.16 + pale(0.7, f) * exp(-far / 0.050) * 0.06) * whole;
    }
    return c * (1 - 0.7 * f.mood.w) * (0.45 + 0.55 * f.mood.x);
}

float4 back(float2 p, constant Frame &f, texture2d<float> noise) {
    float dpy = abs(dfdy(p.y)), px = max(dpy, f.view.y * 2.0), fw_scale = px / max(1e-6, dpy);
    float t = f.time.x, torn = 0; int all = hands(f) / 2; bool full = f.view.w > 0.5;
    float2 p0 = p;
    float lean_ = lean(f);
    if (lean_ != 0 && f.dancer.w > 0.001) {
        float2 hips = f.dancer.xy;
        if (all > 1) {
            for (int i = 1; i < all; i++) hips += float2(f.heads[i].x, f.heads[i].y - 0.18);
            hips /= float(all);
        }
        float2 away = p - hips + float2(0, 0.07);                                 // at the hips: the line and the floor give way, the arch stays above the head
        float d2 = dot(away, away);
        if (d2 < 0.28) p += away * lean_ * 0.52 * exp(-d2 / 0.052) * f.dancer.w;
    }
    if (abs(p.y - f.veil.w) < 0.18 && f.dancer.w > 0.001) {
        for (int i = 0; i < all; i++) {                                           // the floor gives way under everybody's feet
            float2 ft = i == 0 ? float2(f.dancer.x, f.veil.w) : float2(f.heads[i].x, min(f.steps[i].y, f.steps[i].w));
            if (abs(p.x - ft.x) > 0.36) continue;
            float2 stood = p - ft, k = stood / float2(0.16, 0.10);
            float d2 = dot(k, k); if (d2 < 5.5) p += stood * float2(0.25, 0.62) * exp(-d2) * f.dancer.w;
        }
    }
    // Raised hands have a pull of their own, everybody's: light bends around them as around a small mass, just short of folding.
    float2 hole = centre(f);
    if (f.dancer.w > 0.001 && p.y > -0.08 && abs(p.x - hole.x) < 0.48) {
        float pull = 0.066 * (1 + 0.10 * heavy(f, 0.03)); pull *= pull;
        float lim = all > 2 ? 0.036 : 0.0625;
        int nh = 2 * all;
        for (int h = 0; h < nh; h++) {
            float4 a = f.trail[h * 16]; float2 hp = a.z >= 0 ? a.xy : (h < 2 ? f.hands[h].xy : float2(9, 9));
            float top = h < 2 ? f.head.y : f.heads[h / 2].y;
            if (hp.y <= top - 0.10 || hp.x > 4.0) continue;
            float2 to = p - hp; float l2 = dot(to, to); if (l2 > lim) continue;
            float up = smoothstep(top - 0.10, top + 0.05, hp.y) * f.dancer.w;
            float bend = up * pull / (l2 + pull * 1.15) * smoothstep(lim, 0.008, l2); p -= to * bend; torn = max(torn, bend);
        }
    }

    // It swells while the song holds its breath, and a little after every beat, slowly, as something this heavy does.
    float2 q = turn(-tilt(f)) * (p - hole) / (1 + 0.09 * f.mood.w + 0.013 * heavy(f, 0.07) + 0.20 * lean_); float d = max(1e-4, length(q)); float2 way = q / d;
    float step = max(px, length(float2(dfdx(d), dfdy(d))) * fw_scale);            // how much one pixel sees here, where hands bend space it's more
    float burn = fire(f, 0.35 * d * f.beat.w);                                    // a third of a second from the hole to the far edge
    float elevation = 0.078 + f.eye.y * 0.25 + 0.010 * sin(t * 0.13), se = sin(elevation), ce = cos(elevation);
    float tangent = d * EDGE / SHADOW, sine = tangent / sqrt(1 + tangent * tangent), impact = FAR * sine / sqrt(1 - 2 / FAR);

    // The path of the light: half turns between one meeting with the plane of the disc and the next.
    float first = atan2(se, -way.y * ce), u = 1 / FAR, v = u / tangent * sqrt(1 - 2 / FAR), a = 3 * u * u - u;
    float hits[2] = { 0, 0 }, leaves = -1; bool caught = false;
    for (int leg = 0; leg < 3 && !caught && leaves < 0; leg++) {
        int steps = full ? (leg == 0 ? 9 : 12) : (leg == 0 ? 5 : 6);
        float h = (leg == 0 ? first : M_PI_F) / steps, from = leg == 0 ? 0 : first + (leg - 1) * M_PI_F;
        for (int i = 0; i < steps; i++) {
            float half_v = v + 0.5 * h * a, next = u + h * half_v;
            if (next <= 0) { leaves = from + i * h + atan2(u, -v); break; }           // far out the path is a plain sine
            if (next > 0.45) { caught = true; break; }
            a = 3 * next * next - next; v = half_v + 0.5 * h * a; u = next;
        }
        if (!caught && leaves < 0 && leg < 2) hits[leg] = u;
    }

    // The sky behind it, pulled around the hole.
    float3 c = 0;
    float flat = atan(tangent), bent = M_PI_F - leaves, to = mix(flat, bent, 0.88), ring = d - SHADOW;
    float near = min(1.0, abs(fwidth(to)) * 0.7071 * fw_scale), wide = abs(to) / d * px;
    if (leaves >= 0 && ring > 0) {
        float open = smoothstep(0.0, 0.05, ring), split = 0.0016 * smoothstep(0.30, 0.02, ring) + 0.004 * torn;
        float2 s = way * to + f.eye.xy * 0.12 + float2(1, 0.3) * (t * 0.0045 + f.time.z * 0.008) + f.time.w * 3;
        c += lensed(s, way, near, wide, px, 10, 0.24, 0.0009, split, f) * 2.8 * open;
        if (full) c += lensed(s + 5.3, way, near, wide, px, 27, 0.42, 0.0006, split, f) * 1.7 * open;
        // Far gas in two colours, dark enough to be felt more than seen.
        float4 far = noise.sample(smooth_repeat, s * 0.33, level(0)); float gas = far.r * 0.6 + (full ? noise.sample(smooth_repeat, s * 0.9 + 0.3, level(0)).r : 0.5) * 0.4, other = far.b;
        c += mix(pale(0.7, f) * 0.45, wheel(key(f) + 0.45 + 0.5 * other, f), 0.40) * pow(gas, 3.8) * 0.085 * open;
        // The glow of the disc in the dust around it, blue on one side, gold on the other.
        c += pale(0.5 - way.x * 0.6, f) * exp(-abs(ring - 0.050) / 0.040) * 0.055 * burn * (0.4 + gas);
    }
    // What we meet last comes first: the far image of the disc, the thin ring, then the disc itself.
    float spin = impact * way.x * ce;
    float3 star = thread_of(q, d, px, full, f, noise);
    float r1 = hits[1] > 0 ? 1 / hits[1] : 99, blur1 = min(9.0, fwidth(r1) * fw_scale), clear1 = smoothstep(1.3, 0.45, blur1) * smoothstep(-0.04, -0.12, way.y) * (1 - 0.88 * smoothstep(-0.35, 0.75, way.x));
    float r = hits[0] > 0 ? 1 / hits[0] : 99, blur = min(9.0, fwidth(r) * fw_scale), clear = smoothstep(2.4, 0.8, blur);
    if (clear1 > 0 && full) {
        float angle = first + M_PI_F; Gas g = arc(r1, atan2(way.x * sin(angle), cos(angle) * ce - way.y * sin(angle) * se), spin, blur1, f);
        c = c * (1 - g.cover * clear1) + g.light * clear1 * 4.2 * burn;
    }
    if (ring > -0.030 && ring < 0.075) {
        // Light that went around once more. Knots of the disc run through it too, thick and bright where it comes towards us, thin and gold on the
        // other side, and so hard bent that its colours come apart at both edges. Inside it, on the very edge, the hairline of the light that went
        // around twice. The hats step along it, with a roll on the last beat.
        float turned = atan2(q.x, q.y) / TURN + 0.5, side = pow(0.70 / max(0.34, 1 + way.x * 0.60), 1.5), run = f.time.z * 52 / 1024, x = since(f);
        float lump = full ? (0.6 * lane(turned + run, f.time.z * 0.21, 7, 1, 0) + 0.4 * lane(turned + run * 2, f.time.z * 0.34 + 5, 17, 1, 0)) : lane(turned + run, f.time.z * 0.21, 7, 1, 0);
        lump = smoothstep(0.25, 0.85, lump);
        float round = fract(atan2(p.x - hole.x, p.y - hole.y) / TURN + 1) * 32, step_ = floor(round), own = hash11(step_ + 3 * floor(f.beat.y / 4)), age = fract((f.beat.z * 32 - step_) / 32) * 32;
        float tick = (fmod(step_, 2.0) < 0.5 || step_ >= 24 ? 1 : 0) * exp(-age * 0.75) * exp(-pow((fract(round) - 0.5) / (0.12 + 0.13 * own), 2.0)) * f.sound.z * (0.6 + 2.6 * own) * (0.30 + 0.70 * min(1.0, side));
        float white = x > 4 ? 0 : smoothstep(0.0, 0.14, x) * exp(-x * 0.9), open = (0.0008 + 0.0008 * lump) * apart(f), wide_ = max(max(step * 1.15, open * 0.92), 0.0012 + 0.0030 * lump * min(1.4, side)) * (1 + 0.5 * white);
        float3 off = ring - 0.0052 - max(0.0, open - 0.002) + open * float3(-1, 0, 1);
        float3 outer = exp(-pow(off / select(float3(wide_), float3(max(wide_ * 0.65 + step * 0.35, step * 1.20)), off < 0), 2.0)) * side * (0.05 + 0.25 * white + 1.6 * lump); outer = mix(outer, float3(dot(outer, float3(0.33))), 0.22);
        float inner = exp(-pow((ring - 0.0010) / max(step * 1.15, 0.0012), 2.0)) * (0.06 + 0.34 * side);
        c += mix(hair_of(0.55 - way.x * 0.55 + tick, 0.62 - way.x * 0.58, 0.14, f), f.colours[4].rgb, 0.7 * white) * ((outer * 1.25 + inner) * (0.35 + 0.65 * min(1.0, burn)) * (1 + 1.2 * white) + exp(-pow((ring - 0.0040) / max(step * 1.15, 0.0016), 2.0)) * tick * 2.2);
        // At the drop, colours tear off it in four places, never alike, outwards, like flames that the turning pulls along.
        if (white > 0.01 && ring > 0) {
            float o = max(0.0, ring - 0.005), at = turned + 0.9 * o - 0.012 * x; float4 gap = at - float4(0.205, 0.405, 0.655, 0.930); gap -= round_to_whole(gap);
            float tear = dot(exp(-pow(gap / float4(0.050, 0.022, 0.034, 0.045), 2.0)), float4(1.0, 0.75, 0.62, 0.85));
            float rough = full ? noise.sample(smooth_repeat, float2(turned * 3, o * 5 - t * 0.7), level(0)).r : 0.45 + 0.35 * lump;             // they lick at the arch and end before it
            float k = o / (0.003 + 0.036 * tear * smoothstep(0.0, 0.7, x));
            c += tone(1.08 - 1.05 * saturate(k * 0.85), f) * tear * smoothstep(0.10 + 0.55 * k, 0.45 + 0.55 * k, rough + 0.25) * exp(-k * 0.9) * white * 4.2 * smoothstep(0.060, 0.030, o);
        }
    }
    float ours = cos(first) * ce - way.y * sin(first) * se, ahead = smoothstep(0.0, 6.0, ours * r); Gas g = { 0, 0 };
    if (clear > 0) {
        float stand = 0;
        if (ahead > 0 && r > 8.0 && abs(p0.y - f.veil.w) < 0.08 && f.dancer.w > 0.001) {
            for (int i = 0; i < all; i++) {
                float2 ft = i == 0 ? float2(f.dancer.x, f.veil.w + 0.005) : float2(f.heads[i].x, min(f.steps[i].y, f.steps[i].w) + 0.005);
                if (abs(p0.x - ft.x) > 0.36) continue;
                float2 under = (p0 - ft) / float2(0.15, 0.030);
                float d2 = dot(under, under); if (d2 < 6.0) stand += exp(-d2);
            }
            stand = min(1.0, stand) * 4 * f.dancer.w * (0.5 + 0.7 * f.sound.x);
        }
        g = disc(r, atan2(way.x * sin(first), ours), spin, blur, px, ahead, stand, min(0.30, 1.2 * torn), f, noise);
    }
    c += star * ahead;                                                             // in front of the arches, behind the line
    c = c * (1 - g.cover * clear) + g.light * clear * 4.2 * burn + star * (1 - ahead);
    // The flare of the drop runs out along the edge of the disc, thin as a blade.
    float x = since(f);
    if (x < 3) {
        float blade = smoothstep(0.0, 0.12, x) * exp(-x * 1.5), off = abs(q.y + 0.016 + 0.25 * q.x * q.x);
        c += (f.colours[4].rgb * exp(-off / max(0.0040, px * 1.2)) * 2.6 + pale(0.55 - q.x * 2.4, f) * exp(-off / 0.026) * 0.24) * blade * smoothstep(0.75, 0.1, d);
    }
    // Keep a calm dark pocket directly behind every face so drop glare never washes out facial contrast.
    if (f.dancer.w > 0.001 && p0.y > 0.06 && p0.y < 0.45) {
        float calm_head = 1;
        for (int i = 0; i < all; i++) {
            float4 hd = i == 0 ? f.head : f.heads[i];
            if (i > 0 && hd.w < 0.05) continue;
            if (abs(p0.x - hd.x) > 0.15 || abs(p0.y - hd.y) > 0.15) continue;
            float2 v = (p0 - hd.xy) / max(0.01, hd.z);
            float d2 = dot(v, v);
            if (d2 < 5.52) calm_head = min(calm_head, mix(0.24, 1.0, smoothstep(0.90, 5.52, d2)));
        }
        c *= calm_head;
    }
    c = max(0.0, c);
    c /= 1 + max(c.r, max(c.g, c.b)) / 4.5;
    return float4(c, 1);
}

// MARK: - Oil on black

/// The hole as polished metal shows it, small: the line, the ring, the arch above, the floor below, and black.
inline float3 mirrored(float2 v, constant Frame &f) {   // v is 0 in the middle of the hole
    float R = length(v), above = smoothstep(-0.25, 0.25, v.y);
    float line = exp(-pow((v.y + 0.02) / 0.060, 2.0)) * smoothstep(1.5, 0.5, abs(v.x)) * 2.6, ring = exp(-pow((R - 0.46) / 0.050, 2.0)) * (0.25 + 0.65 * smoothstep(0.5, -0.5, v.x)), arch = exp(-pow((R - 0.62) / 0.10, 2.0)) * above * 0.45;
    float3 c = hair_of(0.55 - v.x * 0.55, 0.62 - v.x * 0.55, 0.20, f) * (line + ring + arch) * (0.75 - 0.35 * clamp(v.x, -1.0, 1.0)) * min(1.7, 0.35 + 0.8 * fire(f));
    return c + shades(f, key(f) + 0.3 * R) * smoothstep(0.05, -0.8, v.y) * 0.035;
}
/// A ball of black oil: the hole in it, and a film of colour that is strongest where we look at it flat.
inline float3 ball(float3 n, float2 p, float flow, constant Frame &f) {
    float2 v = turn(-tilt(f)) * (1.25 * n.z * n.xy + (p - centre(f)) * 0.9);
    return mirrored(v, f) + film(n.z, 0.44 + 0.22 * flow) * pow(saturate(1 - n.z), 3.0) * 1.2 * (0.35 + 0.65 * min(1.3, fire(f)));
}

/// Where the arm has its elbow, guessed from hand and shoulder. z how sure.
inline float3 elbow(float2 hand, Body b) {
    float side = clamp((hand.x - b.middle.x) / 0.05, -1.0, 1.0); float2 shoulder = float2(b.middle.x + side * 0.10 * b.tall, b.head.y - 1.9 * b.head.z), arm = hand - shoulder;
    float l = max(0.02, length(arm)), bow = sqrt(max(0.0, 0.0272 * b.tall * b.tall - l * l * 0.25)); float2 out = float2(-arm.y, arm.x) / l; float to = dot(out, float2(side, -0.5));
    return float3(shoulder + arm * 0.5 + out * sign(to) * bow, smoothstep(0.05, 0.30, abs(to)));
}
/// Where a hand was so many seconds ago.
inline float2 was(int hand, float ago, constant Frame &f) {
    float k = clamp(ago / 0.1, 0.0, 14.0); int i = int(k); float4 a = f.trail[hand * 16 + i], b = f.trail[hand * 16 + i + 1];
    return a.z < 0 ? hand_of(hand, f).xy : b.z < 0 ? a.xy : mix(a.xy, b.xy, k - i);
}

/// Distance, age, and speed to one hand's ribbon. Ultra-lean coarse-chord cull + local-segment refinement.
/// Returns (d2, age, speed); d2 = 9 when outside reach. Shading runs ONCE in aura() for the winning hand.
inline float3 ribbon_hit(float2 p, int h, float2 hole, float reach2, int max_seg, bool full, constant Frame &f) {
    constant float4 *at = f.trail + h * 16;
    float4 a = at[0]; if (a.z < 0) return float3(9, 0, 0);
    if (max_seg <= 4) {
        // Party mode (3-4 dancers): crisp 0.4 s ribbon evaluated in one 2-chord pass (3 loads total).
        float4 b = at[2], c = at[4];
        if (b.z < 0) return float3(9, 0, 0);
        float2 v0 = b.xy - a.xy, o0 = p - a.xy;
        float t0 = saturate(dot(o0, v0) / max(1e-6, dot(v0, v0)));
        o0 -= v0 * t0; float best = dot(o0, o0); float2 info = mix(a.zw, b.zw, t0);
        if (c.z >= 0) {
            float2 v1 = c.xy - b.xy, o1 = p - b.xy;
            float t1 = saturate(dot(o1, v1) / max(1e-6, dot(v1, v1)));
            o1 -= v1 * t1; float d1 = dot(o1, o1);
            if (d1 < best) { best = d1; info = mix(b.zw, c.zw, t1); }
        }
        return best < reach2 ? float3(best, info) : float3(9, 0, 0);
    }
    // Stage 1: Coarse chords (stride 4) reject >92% of pixels inside f.reach[h].
    float coarse = 9, est_old = 0, best_t = 0, fast_max = a.w; int best_g = 0;
#pragma clang loop unroll(disable)
    for (int g = 0; g < max_seg; g += 4) {
        int next_i = min(max_seg, g + 4);
        float4 b = at[next_i];
        if (b.z < 0) break;
        fast_max = max(fast_max, b.w);
        float2 v = b.xy - a.xy, o = p - a.xy;
        float t = saturate(dot(o, v) / max(1e-6, dot(v, v)));
        o -= v * t; float d2 = dot(o, o);
        if (d2 < coarse) { coarse = d2; best_g = g; best_t = t; est_old = mix(a.z, b.z, t); }
        a = b;
    }
    float pad2 = full ? 0.0036 : 0.0014;
    if (coarse > pad2 || fast_max < 0.08) return float3(9, 0, 0);
    float time = f.time.x;
    float2 q = full ? (p + (p - hole) * (0.08 * est_old * est_old) + 0.011 * est_old * float2(sin(p.y * 36 + time * 1.3), sin(p.x * 32 - time * 1.1))) : p;
    // Stage 2: Fine check on only the 3 local segments around best_t.
    int sub = clamp(int(best_t * 4.0), 0, 3);
    int k0 = max(0, best_g + sub - 1), k1 = min(max_seg - 1, best_g + sub + 1);
    float best = reach2; float2 info = 0;
    float4 prev = at[k0];
#pragma clang loop unroll(disable)
    for (int k = k0; k <= k1; k++) {
        float4 next = at[k + 1];
        if (prev.z >= 0 && next.z >= 0) {
            float2 v = next.xy - prev.xy, o = q - prev.xy;
            float t = saturate(dot(o, v) / max(1e-6, dot(v, v)));
            o -= v * t; float d2 = dot(o, o);
            if (d2 < best) { best = d2; info = mix(prev.zw, next.zw, t); }
        }
        prev = next;
    }
    return float3(best, info);
}

float4 aura(float d, float2 edge, float2 p, constant Frame &f, texture2d<float> noise) {
    float px = max(abs(dfdy(p.y)), f.view.y * 2.0);                               // before the way out: on its border the neighbours are gone and this would be nonsense
    bool full = f.view.w > 0.5;
    float t = f.time.x; float3 ink = 0; int nh = hands(f), all = nh / 2;
    float2 hole = centre(f);
    // Fast hands write with light, everybody's. In a crowded party (3-4 people) ribbons stay shorter & crisper so the frame stays readable and fast.
    int max_seg = all <= 1 ? 15 : (all == 2 ? 12 : 4);
    float trail_reach = full ? (all <= 2 ? 0.030 : 0.020) : 0.018, reach2 = trail_reach * trail_reach;
    float aabb_pad = full ? (all <= 2 ? 0.048 : 0.022) : 0.020;
    float best_d2 = reach2; float2 best_info = 0; int best_h = -1;
#pragma clang loop unroll(disable)
    for (int h = 0; h < nh; h++) {
        float4 box = f.reach[h];
        if (any(box != 0)) {
            if (box.z < box.x || any(p < box.xy - aabb_pad) || any(p > box.zw + aabb_pad)) continue;
        }
        float3 hit = ribbon_hit(p, h, hole, best_d2, max_seg, full, f);
        if (hit.x < best_d2) { best_d2 = hit.x; best_info = hit.yz; best_h = h; if (best_d2 < 4e-6) break; }
    }
    if (best_h >= 0) {
        float max_age = max_seg * 0.1;
        float age = saturate(best_info.x / max_age), fast = smoothstep(0.12, 0.80, best_info.y), left = 1 - age;
        if (fast * left > 0.001) {
            float dist = sqrt(best_d2);
            float grain = full ? noise.sample(smooth_repeat, p * 2.9 + float2(0.02 * t, 0.3 * best_h), level(0)).r : 0.65;
            float thin = max(px * 0.90, 0.0010 + 0.0060 * age * (0.35 + grain));
            float whole = full ? smoothstep(1.42 * age - 0.38, 1.42 * age - 0.10, grain) : smoothstep(1.0, 0.22, age);
            float hot = exp(-age * 8.0);
            float3 k = best_d2 / (thin * thin * float3(1.7, 1.0, 0.60));
            float3 core = exp(-k) * (0.9 * grain + 0.35 + 3.2 * hot);
            float halo = full ? exp(-dist / 0.009) * (0.05 + 0.40 * hot) * smoothstep(0.024, 0.010, dist) : 0;
            ink = hair_of(1 - age, 0.9 - 0.9 * age - 0.13 * (best_h / 2), 0.12 + 0.30 * age, f) * (core + halo) * fast * fast * left * left * whole * (1 - 0.7 * f.mood.w);
        }
    }
    float max_d = full ? 0.115 : 0.044;
    if (d < -0.006 || d > max_d) return float4(max(0.0, ink), 0) * f.dancer.w;
    float2x2 rot = turn(tilt(f));
    float2 sun = hole + rot * float2(-0.23, 0.0), dusk = hole + rot * float2(0.27, 0.0), out = (p - edge) / max(1e-4, abs(d)) * (d < 0 ? -1.0 : 1.0);
    // Oil on the side that faces the disc. It lies on the body, a thin skin with slow swells that travel out along every limb, and ends in nothing.
    float lit = 0, late = 0, burn = 1, calm = 1, run = 0, wave = 0, swell = 0, reach = 0, skin = 9, round_ = 0;
    int near_i = 0; float best_w = -1;
    if (d < 0.048) {                                                              // further out there's only the falling drop and the lightning
        float2 from = 0; float sum = 1e-6;
#pragma clang loop unroll(disable)
        for (int i = 0; i < all; i++) {
            float4 hd = i == 0 ? f.head : f.heads[i];
            float2 mid; float tall;
            if (i == 0) { mid = f.dancer.xy; tall = max(0.2, f.dancer.z); }
            else { float4 ft = f.steps[i]; float low = min(ft.y, ft.w); tall = max(0.2, hd.y + hd.z - low); mid = float2(mix(hd.x, (ft.x + ft.z) * 0.5, 0.35), hd.y - 0.30 * tall); }
            float2 v = (p - mid) * float2(2.4, 1.0) / tall; float w = dot(v, v) + 0.02; w = 1 / (w * w); sum += w; from += v * w;
            if (w > best_w) { best_w = w; near_i = i; }
            if (abs(p.x - hd.x) < 0.16 && abs(p.y - hd.y) < 0.16) {
                float2 hv = (p - hd.xy) / max(0.01, hd.z); float hd2 = dot(hv, hv);
                if (hd2 < 5.52) calm = min(calm, smoothstep(1.69, 5.52, hd2));                                         // and stays away from every face
            }
        }
        from /= sum; float rho = length(from); float2 faces = out * 0.62 + from / max(0.35, rho) * 0.62, to_sun = sun - p, to_dusk = dusk - p;
        lit = smoothstep(0.02, 0.92, dot(faces, to_sun) / (length(to_sun) + 0.03)); late = smoothstep(0.05, 0.95, dot(faces, to_dusk) / (length(to_dusk) + 0.03)) * (1 - lit); burn = fire(f, 0.35 * length(p - hole) * f.beat.w);
        run = rho * 13 - t * 1.25 + 1.2 * sin(p.x * 14 + p.y * 9 + 2); wave = 0.5 + 0.31 * sin(run) + 0.19 * sin(rho * 7 - t * 0.8 + 2.2 * sin(p.y * 12 - 1)); swell = wave * wave;
        reach = (0.0100 + 0.0020 * f.mood.y + 0.0020 * heavy(f, 0.03)) * (0.45 + 1.5 * swell) * smoothstep(0.05, 0.75, lit) * calm; skin = d - reach;
    } else if (full) {
        float best_dx = 1e9;
#pragma clang loop unroll(disable)
        for (int i = 0; i < all; i++) {
            float4 hd = i == 0 ? f.head : f.heads[i]; if (i > 0 && hd.w < 0.05) continue;
            float dx = abs(p.x - hd.x);
            if (dx < best_dx) { best_dx = dx; near_i = i; }
            if (dx < 0.16 && abs(p.y - hd.y) < 0.16) {
                float2 hv = (p - hd.xy) / max(0.01, hd.z); float hd2 = dot(hv, hv);
                if (hd2 < 5.52) calm = min(calm, smoothstep(1.69, 5.52, hd2));
            }
        }
    }
    ink *= mix(0.30, 1.0, calm);
    // Now and then it gathers at a fingertip or an elbow of the nearest dancer, hangs there, lets go, and falls into the hole.
    if (full) {
        int i = near_i;
        float beat = f.beat.y + float(i) * 1.7 + 1, s = fract(beat / 4) * 4, free = max(0.0, s - 2.6);
        if (free > 0 || d < 0.050) {
            float own = hash11(floor(beat / 4) + 9 * i);
            int h = 2 * i + (own < 0.62 ? 0 : 1); Body b = body_of(i, f); float2 hand = was(h, free / max(0.5, f.beat.w), f); bool tip = fract(own * 7.3) < 0.6; float3 at = tip ? float3(hand, 1) : elbow(hand, b);
            float full_s = 0.0100 * (0.7 + 0.6 * fract(own * 13)) * at.z;
            if (d < 0.050) skin -= full_s * smoothstep(0.4, 2.7, s) * smoothstep(3.0, 2.7, s) * glow(length(p - at.xy), 0.050);
            if (free > 0) {
                float k = free / 1.4, fall = k * k * (0.35 + 0.65 * k), size = full_s * smoothstep(0.0, 0.10, k) * pow(1 - k, 0.6), pulled = 1 + 3.5 * fall;
                if (size >= 0.0004) {
                    float2 start = at.xy + normalize(at.xy - float2(b.middle.x, b.head.y - 1.9 * b.head.z) + 1e-4) * (tip ? 0.030 : 0.024), along = normalize(hole - start + 1e-4), to = p - mix(start, hole, fall);
                    if (dot(to, to) <= 0.0036) {
                        float mine = length(float2(dot(to, along) / pulled, dot(to, float2(-along.y, along.x)) * sqrt(pulled))) - size, neck = 0.012 * (1 - k), j = saturate(0.5 + 0.5 * (skin - mine) / max(0.001, neck));
                        skin = mix(skin, mine, j) - neck * j * (1 - j); out = mix(out, to / max(1e-4, length(to)), j); reach = mix(reach, size, j); round_ = max(round_, smoothstep(0.35, 0.8, j));
                    }
                }
            }
        }
    }
    float3 c = 0; float cover = 0;
    if (skin < 0.004 || d < 0.050) {
        float across = saturate(1 + skin / max(0.003, reach)), body = max(0.0, d);                                     // across: 0 at the body, 1 at the outer edge
        float shine = lit * min(1.6, 0.30 + 0.9 * burn) * smoothstep(-0.0035, 0.0010, d), there = smoothstep(0.0015, 0.0060, reach), shore = smoothstep(1.0, 0.45, across) * there;
        // Hot where the disc's line meets the body, then a film that shimmers from violet through teal to green as it flows, then nothing.
        float line = exp(-pow(dot(p - hole, rot * float2(0, 1)) / 0.060, 2.0));
        float flow = full ? 0.5 + 0.5 * sin(run * 0.62 + 4 * swell + 1.4 * sin(p.y * 8 - t * 0.5)) : wave;
        float3 oil = full ? film(1 - 0.45 * across, 0.44 + 0.22 * flow) : mix(f.colours[1].rgb, f.colours[4].rgb, flow) * 0.7;
        float3 hot = pale(0.66 - (p.x - hole.x) * 1.8, f);
        float3 sheet = (hot * exp(-across * across * 9) * (0.35 + 1.2 * line + 0.4 * swell) + oil * oil * (0.55 + 2.1 * exp(-pow((across - 0.52) / 0.20, 2.0)) * (0.4 + swell))) * shore * shine;
        float ball_ = full ? smoothstep(px * 1.1, -px * 1.1, skin) * round_ : 0; float2 leans = out * across;
        c = sheet * (1 - ball_); cover = max(0.45 * shore * lit, ball_);
        if (ball_ > 0) c += ball(normalize(float3(leans, sqrt(max(0.02, 1 - dot(leans, leans))))), p, flow, f) * ball_;
        // Around it a breath of light. On the other side there's no oil, only the last gold of the light that leaves us.
        float ends = smoothstep(0.050, 0.018, d) * (1 - cover) * smoothstep(-0.0035, 0.0010, d);
        c += pale(0.95, f) * (exp(-body / 0.006) * 0.40 + exp(-body / 0.020) * 0.20) * lit * (0.35 + swell) * min(1.5, 0.3 + 0.8 * burn) * ends * (0.20 + 0.80 * calm);
        c += hair_of(0.1, 0.12 + 0.2 * wave, 0.45, f) * (exp(-body / 0.0035) * 0.55 + exp(-body / 0.016) * 0.16) * late * (0.35 + swell) * min(1.4, burn) * ends * (0.15 + 0.85 * calm);
    }

    // Lightning now and then: on the snare of a slow bar, and at the drop. Thin, near one of the bodies, gone at once.
    if (full && d > -0.002 && d < 0.11) {
        float bar = floor(f.beat.y / 4), in_bar = fract(f.beat.y / 4) * 4, x = since(f);
        float since_ = x < 1.5 ? x : hash11(bar + 3.3) < 0.62 && in_bar >= 2 ? in_bar - 2 : 9;
        if (since_ < 1.2) {
            float own = hash11(bar * 1.7 + (x < 1.5 ? 5 : 0)), life = exp(-since_ * 5.5) + 0.7 * exp(-abs(since_ - 0.27) * 22);
            float2 spot = body_of(min(all - 1, int(fract(own * 5.1) * all)), f).middle + float2(own < 0.5 ? -0.09 : 0.09, 0.16 * (fract(own * 7.7) - 0.4));
            float near = glow(length((p - spot) * float2(1, 0.62)), 0.15);
            if (near > 0) {
                float2 s = p * 0.9 + own * 9; float rough = noise.sample(smooth_repeat, s, level(0)).r + 0.35 * noise.sample(smooth_repeat, s * 4.3, level(0)).r;
                float bolt = abs(d - 0.010 - 0.052 * abs(rough - 0.62)), twig = abs(d - 0.105 * abs(noise.sample(smooth_repeat, s * 1.3 + 0.4, level(0)).r - 0.45));
                float core = exp(-bolt / 0.0011) + 0.45 * exp(-twig / 0.0009), halo = exp(-bolt / 0.010) * 0.22;
                c += (mix(tone(0.62, f), f.colours[4].rgb, 0.75) * core * 2.2 + hair_of(0.8, 0.42 + 0.3 * rough, 0.35, f) * halo) * near * life * smoothstep(0.15, 0.55, f.mood.x) * calm;
            }
        }
    }
    return float4(max(0.0, c + ink * (1 - cover)), cover) * f.dancer.w;
}

// MARK: - Close to the lens

float4 front(float2 p, constant Frame &f, texture2d<float> noise) {
    float4 sum = 0; float t = f.time.x;
    bool full = f.view.w > 0.5;
    float2 hole = centre(f), eye_off = f.eye.xy * 0.8;
    int nh = hands(f), all = nh / 2;
    // Embers on their way in, a few of them close and soft. They leave the middle of the picture to the dancer.
    int count = full ? 7 : 4;
#pragma clang loop unroll(disable)
    for (int i = 0; i < count; i++) {
        float3 h = hash23(float2(i, 8.3)); float life = fract(h.z + f.time.z * (18 + floor(22 * h.x)) / 1024), a = h.y * TURN + life * 1.9, far = mix(0.62, 0.20, life * life);
        float2 at = hole + float2(cos(a), sin(a) * 1.15) * far - eye_off;
        float size = mix(0.0085, 0.0014, life) * (0.5 + 0.8 * h.x), lim = size * 1.6;
        float2 dp = p - at; float r2 = dot(dp, dp);
        if (r2 > lim * lim) continue;
        float l = sqrt(r2) / size;
        float soft = mix(0.95, 0.25, life), calm = 1;
        for (int k = 0; k < all; k++) calm = min(calm, smoothstep(0.05, 0.12, abs(at.x - body_of(k, f).middle.x)));
        sum.rgb += tone(0.98 - 0.98 * h.y + 0.1 * sin(t + i), f) * (smoothstep(1.0, 1 - soft, l) * mix(1.0, 0.5 + 0.5 * l * l, life)) * mix(0.10, 0.9, life) * smoothstep(0.0, 0.12, life) * smoothstep(1.0, 0.88, life) * calm * (0.5 + 0.9 * f.sound.z);
    }
    // Now and then a large drop drifts past close to the lens, a little out of focus, with the whole hole in it.
    if (full) {
        float way = f.time.z / 16 + 0.35, trip = fract(way), own = hash11(fmod(floor(way), 64.0) + 5.1), size = 0.040 + 0.022 * fract(own * 9);
        float2 at = float2(-f.view.x * 0.5 - 0.10 + trip * (0.36 + 0.10 * own), 0.24 + 0.42 * trip * trip) - f.eye.xy * float2(0.6, 1.2);     // across the upper left corner, where nobody is
        float2 drop = (p - at) / size; float d2 = dot(drop, drop);
        if (d2 < 1.3225) {
            float shy = 0;                                                                // and melts away when a hand comes close
            for (int h = 0; h < nh; h++) shy = max(shy, smoothstep(0.24, 0.14, length((at - hand_of(h, f).xy) * float2(1, 0.8))) * f.dancer.w);
            for (int k = 1; k < all; k++) shy = max(shy, smoothstep(0.20, 0.12, length(at - f.heads[k].xy)));
            if (shy < 1) {
                float edge = sqrt(d2), cover = smoothstep(1.10, 0.90, edge) * (1 - shy); float2 leans = drop / max(1.0, edge) * 0.97;
                float3 n = normalize(float3(leans, sqrt(max(0.05, 1 - dot(leans, leans))))); float flow = 0.5 + 0.5 * sin(drop.y * 2.6 + 1.3 * sin(drop.x * 2 + t * 0.6) - t * 0.8);
                sum = sum * (1 - cover) + float4(ball(n, p * 0.75 + hole * 0.25, flow, f) * 0.9 * (1 - shy), 1) * cover;
            }
        }
    }
    return float4(max(0.0, sum.rgb), sum.a) * f.dancer.w;
}

} }
SPACE_WORLD(eclipse)
