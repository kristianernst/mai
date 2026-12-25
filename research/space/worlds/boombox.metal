// name: Vinyl Belt
// for: hip hop, boom bap, funk breaks
// colours: #070B24 #0B8A93 #E4521B #FFA033 #FFF0D2
// ground: none
// echoes: 0.35
#include "Space.h"

// A planet that is a record. In a quiet song it hangs top left. The louder the song, the closer it comes, until its label is a halo
// behind the head and the needle plays it. The paint around it was sprayed with the record itself as the stencil.
namespace space { namespace boombox {

constant float FOCAL = 1.25;                       // how far the lens is from the picture, in heights
constant float2 HOME = float2(-0.145, 0.310);      // where the big record hangs, and where the belt comes from
constant float WIND = -1.30, NORM = 1.640;         // the belt is a spiral: how much it winds, and sqrt(1 + WIND^2)
constant float START = -1.60;                      // its angle at a distance of 1
constant float LABEL = 0.335;                      // radius of a label, the record is 1
constant float3 KEY = float3(0.545, 0.650, 0.530), FILL = float3(-0.840, -0.330, 0.430);

// MARK: - Inks

/// Six inks in a circle: violet, teal, acid yellow-green, gold, orange, hot pink. Three are the world's own, three are rotated from them
/// in linear RGB around the neutral axis (zero pow), so a cover that tints the world tints them all.
struct Inks { float3 c[6]; };
inline float3 spin_hue(float3 c, float a, float light, float strong, float lift = 0.0) {
    float y = dot(c, float3(0.2126, 0.7152, 0.0722));
    float3 ch = c - y, k = float3(0.57735027);
    float cs = cos(a), sn = sin(a);
    float3 r = ch * cs - cross(k, ch) * sn + k * dot(k, ch) * (1 - cs);
    return max(0.0, (y + r * strong + lift * y) * light);
}
inline Inks inks(constant Frame &f) {
    float3 teal = f.colours[1].rgb, orange = f.colours[2].rgb, glow = f.colours[3].rgb;
    return { { spin_hue(teal, -1.30, 1.30, 2.00, 0.14), teal * 1.15, spin_hue(glow, -0.70, 0.72, 1.60), glow, orange, spin_hue(orange, 0.50, 1.00, 1.30) } };
}
/// Round the circle, 0 … 1, without a seam.
inline float3 around(thread const Inks &k, float t) { t = fract(t) * 6; int i = min(5, int(t)); return mix(k.c[i], k.c[(i + 1) % 6], smoothstep(0.0, 1.0, t - i)); }

// MARK: - Time

/// Above 135 BPM, blend smoothly into half-time (every 2 beats) so fast songs keep heavy hip-hop bounce and stay well below 3 flashes/s.
inline float halftime(constant Frame &f) { return smoothstep(2.0, 2.5, f.beat.w); }

/// Everything nods: low on the beat, high on the "and", like Juju. Near things first, large and far ones `late` seconds after them.
inline float nod(constant Frame &f, float late) {
    float ht = halftime(f), x = 0.5 + 0.5 * cos(6.28319 * (f.beat.x - late * f.beat.w));
    if (ht > 0.001) { float b = 0.5 + 0.5 * cos(6.28319 * (fract(f.beat.y * 0.5) - late * f.beat.w * 0.5)); x = mix(x, b, ht); }
    return x * sqrt(x) * (0.25 + 0.75 * f.mood.x) * (1 - f.mood.w);
}

/// The light of the beat. Leaves from the middle of the record with a smooth decay (>= 250 ms), smoothly halving rate at fast BPM.
inline float reaches(float far, float k, constant Frame &f) {
    float ht = halftime(f), w = 0;
    if (ht < 0.999) { float x1 = fract(f.beat.y - far * 0.35 * f.beat.w); w = exp(-x1 * k) * smoothstep(0.0, 0.08, x1); }
    if (ht > 0.001) { float x2 = fract(f.beat.y * 0.5 - far * 0.175 * f.beat.w); w = mix(w, exp(-x2 * k) * smoothstep(0.0, 0.06, x2), ht); }
    return w * f.mood.x * (1 - f.mood.w);
}

/// A hand on the record: comes with the held breath, lets go at the drop.
inline float held(constant Frame &f) { return f.mood.z > 0 ? exp(-(1 - f.mood.z) * 26) : smoothstep(0.0, 0.9, f.mood.w); }

/// The hand of the DJ on the snare, two and four: 0 where the record would be, 1 pulled all the way back. Two pulls, then three short ones.
inline float scratch(constant Frame &f) {
    float beat = fmod(floor(f.beat.y), 4.0), x = f.beat.x; if (beat != 1 && beat != 3) return 0;
    float two = smoothstep(0.0, 0.11, x) - smoothstep(0.16, 0.30, x) + 0.7 * (smoothstep(0.40, 0.48, x) - smoothstep(0.52, 0.72, x));
    float three = 0.8 * (smoothstep(0.0, 0.09, x) - smoothstep(0.12, 0.22, x)) + 0.6 * (smoothstep(0.25, 0.32, x) - smoothstep(0.35, 0.45, x)) + smoothstep(0.50, 0.60, x) - smoothstep(0.66, 0.92, x);
    return (beat == 1 ? two : three) * smoothstep(0.25, 0.6, f.mood.x) * (1 - f.mood.w) * mix(1.0, 0.50, halftime(f));
}
/// How far a record has turned at 33 and a third.
inline float spin(constant Frame &f) { return 6.28319 * f.time.x * 569.0 / 1024.0 - 1.3 * scratch(f) - 1.3 * held(f); }

/// On every beat the big record comes a little closer. Heavy, smooth, and half-time on fast tracks.
inline float push(constant Frame &f) {
    float ht = halftime(f), s = sin(3.14159 * pow(f.beat.x, 0.62)); s *= s;
    if (ht > 0.001) { float s2 = sin(3.14159 * pow(fract(f.beat.y * 0.5), 0.62)); s = mix(s, s2 * s2, ht); }
    return s * f.mood.x * (1 - f.mood.w);
}

/// The throw at the drop: from rest, fastest after a tenth of a second, a little too far, and back.
inline float thrown(constant Frame &f) { float s = (1 - f.mood.z) * 8 / max(0.5, f.beat.w); return 1 - exp(-7.2 * s) * (cos(9 * s) + 0.8 * sin(9 * s)); }

/// Every four bars it turns over to its other side and lands on the one. 0 … 1, and it's still while the song holds its breath.
inline float turning(constant Frame &f) { float x = pow(saturate((fmod(f.beat.y, 16.0) - 14.4) / 1.6), 1.5); return x * x * x * (x * (x * 6 - 15) + 10) * (1 - f.mood.w); }

/// Smooth calm zone tight around every active head (0 directly behind face, 1 outside), keeping key lights off to the side untouched.
inline float head_calm(float2 p, float2 scale, float inner, float outer, constant Frame &f) {
    float hr0 = max(0.025, f.heads[0].z);
    float calm = (f.heads[0].w >= 0.05 || f.dancer.w >= 0.05) ? smoothstep(inner, outer, length((p - f.heads[0].xy) / (hr0 * scale))) : 1.0;
    if (f.people.x > 1.5) {
        int nh = clamp(int(f.people.x + 0.5), 1, 4);
        for (int i = 1; i < nh; i++) {
            if (f.heads[i].w < 0.05) continue;
            float hr = max(0.025, f.heads[i].z);
            calm = min(calm, smoothstep(inner, outer, length((p - f.heads[i].xy) / (hr * scale))));
        }
    }
    return calm;
}

// MARK: - A record

constant float LAP = 6.28319 / 1024;               // one turn while the clocks run round once: whole numbers of it never jump

struct Disc { float2 at; float r; float3 n; float id; float turn; };

/// The way a record faces: how far it leans away from us, and to which side.
inline float3 leaning(float lean, float side) { return float3(sin(lean) * cos(side), sin(lean) * sin(side), cos(lean)); }

/// Where the ray through p meets a record. xy the place on it (1 is its rim), z how much of the pixel it covers, w 1 on the thin side of it.
inline float4 meet(float2 p, Disc k, float px) {
    float3 eye = float3(0, 0, FOCAL), centre = float3(k.at, 0), way = float3(p, -FOCAL), n = k.n;
    float3 u = normalize(float3(-n.y, n.x, 1e-5)), v = cross(n, u);
    float thick = 0.022 * k.r, down = dot(way, n), to = dot(centre - eye, n);
    if (abs(down) < 1e-4) return 0;
    float3 a = eye + way * (to / down) - centre, b = eye + way * ((to - thick) / down) - centre;
    float2 q = float2(dot(a, u), dot(a, v)) / k.r, w = float2(dot(b, u), dot(b, v)) / k.r;
    float lean = max(0.02, abs(dot(n, normalize(eye - centre))));
    float dq = length(q), dw = length(w), soft = px / k.r;
    float slope = length(float2(q.x, q.y / lean)) / max(1e-3, dq);
    float face = saturate(0.5 + (1 - dq) / (soft * slope)), side = saturate(0.5 + (1 - dw) / (soft * slope));
    return float4(q, max(face, side), 1 - face);
}

/// What is printed on the label. Five designs in the colours of the world, no words.
inline float3 print(float2 q, float id, float px, constant Frame &f) {
    float kind = fmod(id, 5.0), d = length(q), s = px * 1.2;
    float3 deep = f.colours[0].rgb, teal = f.colours[1].rgb, orange = f.colours[2].rgb, glow = f.colours[3].rgb, cream = mix(glow, f.colours[4].rgb, kind > 2.5 ? 0.42 : 1.0) * (kind > 2.5 ? 0.80 : 1.0), c;
    if (kind < 0.5) {          // a sun that sets behind stripes
        c = mix(orange, mix(glow, cream, 0.25), smoothstep(s, -s, length(q - float2(0, 0.12)) - 0.46));
        float stripe = smoothstep(-s, s, abs(fract(q.y * 4.5) - 0.5) - 0.25);
        c = mix(c, mix(deep, orange, 0.12), stripe * smoothstep(s, -s, q.y));
    } else if (kind < 1.5) {   // rings
        float ring = smoothstep(-0.12, 0.12, sin(d * 15.7) * clamp(q.x / s, -1.0, 1.0));   // the halves swap, so you see it turn
        c = mix(teal * 0.9, cream, ring);
    } else if (kind < 2.5) {   // rays
        float ray = smoothstep(-0.1, 0.1, sin(atan2(q.y, q.x) * 9.0) * d);
        c = mix(glow, orange * 0.55, ray); c = mix(c, cream, smoothstep(s, -s, d - 0.38));
    } else if (kind < 3.5) {   // half and half, with a moon in each
        float h = smoothstep(-s, s, q.x); c = mix(cream, orange, h);
        c = mix(c, orange, smoothstep(s, -s, length(q + float2(0.48, 0)) - 0.20)); c = mix(c, cream, smoothstep(s, -s, length(q - float2(0.48, 0)) - 0.20));
    } else {                   // three stripes across
        float2 r = turn(0.6) * q; c = teal;
        c = mix(c, deep, smoothstep(s, -s, abs(r.y + 0.30) - 0.13)); c = mix(c, glow, smoothstep(s, -s, abs(r.y) - 0.13)); c = mix(c, cream, smoothstep(s, -s, abs(r.y - 0.30) - 0.13));
    }
    return c;
}

/// The light that grooves throw: gold where they run across the light, breaking into rainbow colour at both sides, and
/// turning fans of pure colour that spin with the record and jump back with the scratch. Unrolled for zero dynamic-loop overhead.
inline float4 fans(float2 o, float d, Disc k, float2 p, float jag, thread const Inks &ink, constant Frame &f, bool hi) {
    float3 n = k.n, u = normalize(float3(-n.y, n.x, 1e-5)), v = cross(n, u), along = -o.y * u + o.x * v, h = normalize(KEY + normalize(float3(-p, FOCAL)));
    float flat_ = length(h - n * dot(h, n)), a = dot(along, h) / max(0.05, flat_) + jag, there = smoothstep(0.04, 0.34, flat_);
    float drift = f.time.x * 128 / 1024 - 0.35 * scratch(f), gold = exp(-a * a * 78) * there;
    float3 c = around(ink, 0.50 - a * 1.05 + (d - 0.7) * 0.45 + drift) * exp(-pow(abs(a) - 0.20, 2.0) * 42) * 0.62 * there;
    float cs = cos(k.turn * 0.5), sn = sin(k.turn * 0.5);
    float2 w0 = float2(cs, -sn);
    float b0 = o.x * w0.y - o.y * w0.x + jag * 0.8;
    c += around(ink, b0 * 1.6 + (d - 0.7) * 0.7 - drift) * exp(-b0 * b0 * 70) * (hi ? 0.60 : 0.78);
    if (hi) {
        float2 w1 = turn(1.9) * float2(cs, sn);
        float b1 = o.x * w1.y - o.y * w1.x + jag * 0.8;
        c += around(ink, 0.45 + b1 * 1.6 + (d - 0.7) * 0.7 - drift) * exp(-b1 * b1 * 110) * 0.42;
    }
    return float4(c, gold);
}

/// The light on a record. q is the place on it, sharp how large one pixel is there.
inline float3 vinyl(float2 q, Disc k, float2 p, float sharp, float flare, float3 needle, float headCalm, thread const Inks &ink, constant Frame &f, texture2d<float> noise) {
    bool hi = f.view.w > 0.60;
    float3 n = k.n, u = normalize(float3(-n.y, n.x, 1e-5)), v = cross(n, u);
    float d = length(q), angle = atan2(q.y, q.x) + k.turn; float2 o = q / max(d, 1e-4);
    float3 along = -o.y * u + o.x * v, out = o.x * u + o.y * v, view = normalize(float3(-p, FOCAL));
    float3 h = normalize(KEY + view), g = normalize(FILL + view); float2 l = float2(cos(angle), sin(angle)) * d / LABEL;
    float3 deep = f.colours[0].rgb, teal = f.colours[1].rgb, warm = mix(f.colours[4].rgb, f.colours[3].rgb, 0.38);

    float3 paper = 0; float label = smoothstep(LABEL + sharp, LABEL - sharp, d);
    if (label > 0) {
        // Foil: the print keeps its colours, and a sheen of all the others runs over it as it turns. Calm behind the face.
        float3 dye = print(l, k.id, sharp / LABEL, f);
        float grain = noise.sample(smooth_repeat, l * 0.45 + k.id * 0.13).a, day = (0.20 + 0.85 * saturate(dot(n, KEY))) * mix(1.0, 0.72, smoothstep(0.26, 0.40, k.r)) * mix(0.52, 1.0, headCalm), still = angle - k.turn;
        float dent = smoothstep(0.030, 0.0, abs(length(l) - 0.47)) * dot(out, KEY), sheen = 0.5 + 0.5 * sin(2 * still + k.turn + length(l) * 5.0); sheen *= sheen * sheen;
        float3 irid = around(ink, still / 6.28319 * 2 + length(l) * 0.55 + f.time.x * 96 / 1024 + 0.4 * scratch(f));
        float3 rainbow = hi ? mix(irid, film(saturate(dot(n, view)), 0.45 + 0.35 * sheen + 0.2 * grain) * 1.25, 0.35) : irid;
        float calmSheen = mix(0.22, 1.0, headCalm);
        float3 c = dye * day * (0.86 + 0.20 * grain) * (1 + 0.45 * dent) * (1 - 0.32 * sheen) + rainbow * (0.08 + 0.55 * sheen) * calmSheen * (0.35 + 0.65 * dot(dye, float3(0.4, 0.4, 0.2)));
        if (hi) c += (rainbow + warm) * smoothstep(0.955, 1.0, grain) * (0.12 + 1.4 * sheen) * calmSheen;   // glitter
        c *= smoothstep(1.0, 0.94, length(l)) * 0.6 + 0.4;
        float hole = smoothstep(-sharp, sharp, d - mix(0.024, 0.010, smoothstep(0.24, 0.36, k.r)));
        paper = mix(deep * 0.05, c, hole);
        if (label >= 1) return paper;
    }
    // Grooves: two sizes of fine rings at full quality (one at q0.4) that fade smoothly as the record comes closer, plus louder song bands.
    float size = log2(max(8.0, 1 / sharp) / 420.0), octave = floor(size), between = size - octave, fine = exp2(octave);
    float rings = hi
        ? mix(noise.sample(smooth_repeat, float2(d * fine * 0.5, 0.31 + k.id * 0.07)).a, noise.sample(smooth_repeat, float2(d * fine, 0.31 + k.id * 0.07)).a, between)
        : noise.sample(smooth_repeat, float2(d * fine * 0.75, 0.31 + k.id * 0.07)).a;
    float loud = noise.sample(smooth_repeat, float2(d * 0.9 + k.id * 0.21, angle / 6.28319)).r;
    float x = (d - 0.42) / 0.535 * 5, song = floor(x), gap = abs(x - round(x)) / 5 * 0.535, wax = smoothstep(0.425, 0.415, d) + smoothstep(0.955, 0.962, d);
    float quiet = saturate(smoothstep(0.0060 + sharp, 0.0030, gap) + wax);
    float cut = mix(0.35 + 1.0 * rings + 0.55 * (loud - 0.5), 0.30, quiet) * (0.78 + 0.44 * hash11(song + k.id * 3.1));

    // Light on grooves makes two wedges that point away from the middle; upper-left wedge leads slightly so the world has one clear key side.
    float jag = (rings - 0.5) * 0.11 * (1 - quiet) + (loud - 0.5) * 0.10;
    float flatG = length(g - n * dot(g, n));
    float b = dot(along, g) / max(0.05, flatG) + jag, fill = (exp(-b * b * 26) * 0.34 + exp(-b * b * 5) * 0.06) * smoothstep(0.04, 0.34, flatG);
    float4 light = fans(o, d, k, p, jag, ink, f, hi);
    float keyBias = mix(0.36, 1.72, smoothstep(0.20, -0.22, p.x)) * mix(1.22, 1.0, smoothstep(0.26, 0.38, k.r));
    flare = (flare + 0.28 * reaches(d * k.r, 2.6, f)) * mix(0.18, 1.0, headCalm);
    float3 c = deep * (0.10 + 0.22 * cut);
    c += (warm * light.w * 1.16 * (1.0 + flare) * keyBias + light.rgb * (0.88 + 0.38 * flare) * mix(0.58, 1.42, smoothstep(0.20, -0.22, p.x)) + mix(teal, ink.c[0], smoothstep(-0.3, 0.3, b)) * fill * 0.60) * cut;
    c += warm * smoothstep(0.0035 + sharp, 0.0, abs(gap - 0.004)) * (1 - wax) * light.w * 0.32;
    // Dust on the record lights up when it runs through a fan.
    if (hi) { float speck = smoothstep(0.978, 1.0, noise.sample(smooth_repeat, l * 0.42).a); c += (warm * light.w + light.rgb) * speck * 2.5 * mix(0.25, 1.0, headCalm); }
    if (needle.z > 0) {     // the groove that was just played still glows
        float since = atan2(needle.y, needle.x) - atan2(q.y, q.x); since -= 6.28319 * floor(since / 6.28319);
        float off = d - length(needle.xy), glows = exp(-since * 1.1) * needle.z;
        c += mix(f.colours[2].rgb, f.colours[4].rgb, exp(-since * 3.0)) * glows * (exp(-off * off / (sharp * sharp * 3 + 0.00002)) * 1.35 + exp(-abs(off) * 42) * 0.34 * (0.5 + rings) * smoothstep(0.0, 0.30, since));
    }
    // The rim is round and catches the light once more.
    float bead = smoothstep(0.972, 0.992, d);
    float3 r = normalize(n * 0.45 + out);
    c += bead * (warm * pow(saturate(dot(r, h)), 10.0) * 1.15 + teal * pow(saturate(dot(r, g)), 6.0) * 0.7);
    return mix(c, paper, label);
}
inline float3 rim(float2 q, Disc k, constant Frame &f) {
    float3 n = k.n, u = normalize(float3(-n.y, n.x, 1e-5)), v = cross(n, u); float2 o = normalize(q + 1e-5); float3 out = o.x * u + o.y * v;
    return f.colours[0].rgb * 0.3 + mix(f.colours[4].rgb, f.colours[3].rgb, 0.4) * pow(saturate(dot(out, KEY)), 3.0) * 0.9 + f.colours[1].rgb * pow(saturate(dot(out, FILL)), 2.0) * 0.5;
}

// MARK: - The belt

/// A place seen from where the belt begins. x runs along the belt, y across it, both grow with the distance like things that come closer.
inline float2 belt(float2 q) {
    float far = log(max(1e-3, length(q))), off = atan2(q.y, q.x) - START - WIND * far;
    off -= 6.28319 * round(off / 6.28319);
    return float2((far + WIND * (START + WIND * far + off)) / NORM, off / NORM);
}
/// And back. z is how large things are there.
inline float3 unbelt(float2 s) {
    float far = (s.x - WIND * s.y) / NORM - WIND * START / (NORM * NORM), angle = START + WIND * far + NORM * s.y, r = exp(far);
    return float3(r * cos(angle), r * sin(angle), r);
}

inline float3 deep_stone(constant Frame &f) { return f.colours[0].rgb * 3 + 0.012; }

/// One layer of rocks: solid bodies with flat faces that really tumble. Premultiplied.
inline float4 rocks(float2 q, float2 s, float cells, float share, float wide, float run, float px, thread const Inks &ink, constant Frame &f, texture2d<float> noise) {
    float2 g = float2(s.x - run, s.y) * cells, i = floor(g);
    float2 name = float2(i.x - floor(i.x / (32 * cells)) * 32 * cells, i.y + 40);
    float3 h = hash23(name + cells * 1.7);
    float rad = cells > 10 ? 0.045 + 0.05 * h.x : 0.22 + 0.12 * h.x, across = (i.y + 0.5) / cells;
    if (h.z > share * exp(-across * across / (wide * wide))) return 0;
    float2 at = (i + 0.5 + (hash22(name + 5.3) - 0.5) * max(0.0, 0.90 - 2.35 * rad)) / cells; at.x += run;
    float3 c = unbelt(at); float r = c.z * rad / cells * smoothstep(0.80, 0.55, c.z) * (cells > 10 ? smoothstep(0.08, 0.16, c.z) : smoothstep(0.24, 0.36, c.z)); if (r < px * 0.7) return 0; float2 o = (q - c.xy) / r;
    if (dot(o, o) > 1.35) return 0;
    // Turn the ray instead of the rock, then cut it with six pairs of planes.
    float laps = floor(40 + 80 * h.y), t = f.time.x * LAP * (h.x > 0.5 ? 1 : -1);
    float2x2 A = turn(t * laps + h.y * 40), B = turn(t * floor(laps * 0.61) + h.x * 9);
    float3 from = float3(o, 0), way = float3(0, 0, -1);
    from.xz = A * from.xz; way.xz = A * way.xz; from.yz = B * from.yz; way.yz = B * way.yz;
    float2 bent = (h.yx - 0.5) * 0.7; from.x += from.y * bent.x + from.z * bent.y; way.x += way.y * bent.x + way.z * bent.y;
    from *= float3(1.0, 1.25, 1.12); way *= float3(1.0, 1.25, 1.12);
    const float3 faces[6] = { float3(0, 0.5257, 0.8507), float3(0, 0.5257, -0.8507), float3(0.5257, 0.8507, 0), float3(0.5257, -0.8507, 0), float3(0.8507, 0, 0.5257), float3(0.8507, 0, -0.5257) };
    float in = -9, second = -9, end = 9; float3 face = 0;
    for (int j = 0; j < 6; j++) {
        float no = dot(faces[j], from), nd = dot(faces[j], way), up = 0.44 + 0.62 * fract(h.x * 17 + j * j * 0.382), low = 0.44 + 0.62 * fract(h.y * 13 + j * j * 0.618);
        float side = nd > 0 ? -1 : 1, a = ((nd > 0 ? -low : up) - no) / nd, b = ((nd > 0 ? up : -low) - no) / nd;
        if (a > in) { second = in; in = a; face = faces[j] * side; } else second = max(second, a);
        end = min(end, b);
    }
    float soft = px / r, cover = saturate((end - in) / (soft * 2.5));
    if (cover <= 0) return 0;
    float3 hit = from + way * in, n = face;
    float2 skin = abs(face.z) > 0.6 ? hit.xy : abs(face.x) > 0.6 ? hit.yz : hit.xz;
    float3 grit = noise.sample(smooth_repeat, skin * 0.10 + h.xy).rgb;
    float3 chip = f.view.w > 0.60 ? noise.sample(smooth_repeat, skin * 0.31 + h.yx).rgb : grit.gbr;
    n = normalize(n + 0.85 * (float3(grit.r, chip.r, grit.g) - 0.5));
    n *= float3(1.0, 1.25, 1.12); n.yz += bent * n.x; n = normalize(n);                  // undo the bend and the stretch
    n.yz = n.yz * B; n.xz = n.xz * A;
    float day = saturate(dot(n, KEY)), dusk = saturate(dot(n, FILL)), line = smoothstep(0.0, 0.05 + soft, in - second + 0.10 * (grit.r - 0.5));
    float rough = (0.45 + 1.1 * chip.r) * (0.6 + 0.4 * smoothstep(0.80, 0.62, grit.g));
    float3 light = mix(deep_stone(f), f.colours[2].rgb, 0.10) * 0.16 + mix(f.colours[3].rgb, f.colours[4].rgb, 0.40) * day * sqrt(day) * 0.75 * rough + mix(ink.c[0], ink.c[5], h.y) * dusk * 0.55 * rough;
    light += f.colours[4].rgb * smoothstep(0.05, 0.0, abs(in - second - 0.045)) * 0.10 * day;   // worn edges catch the light, right next to the ink
    light *= mix(0.45, 1.0, line);
    return float4(max(0.0, light), 1) * cover;
}

// MARK: - Paint

/// Runs: paint that was sprayed too thick. They start wide in the paint, grow smoothly from zero, get thin and end in a drop.
/// Three come out of the hard edge above, three out of the wide area below.
inline float3 runs(float2 p, bool below, Disc k, float px, constant Frame &f) {
    float3 best = 0;
    for (int i = 0; i < 3; i++) {
        float x = i * 0.618 + (below ? 0.45 : 0.2) + f.time.z * 18 / 1024, lap = floor(x), life = x - lap;
        float3 h = hash23(float2(i + (below ? 9.1 : 3.3), fmod(lap, 18.0)));
        float a = 0.72 + 0.52 * fract(i * 0.382 + 0.22 * h.x);
        float2 top = below ? float2(-0.235 + 0.075 * i * i * 0.6 + 0.05 * h.x, -0.330 - 0.03 * h.z) : k.at + k.r * float2(cos(a), 0.70 * sin(a) * k.n.z) + float2(0.004, 0.006);
        float fade = smoothstep(0.0, 0.08, life) * smoothstep(1.0, 0.85, life);
        float size = max(0.002, (0.045 + 0.13 * h.y * h.y) * (1 - exp(-life * 6)));
        float thin = (0.0017 + 0.0020 * h.z) * fade;
        if (thin < px * 0.2) continue;
        float2 o = p - top; o.x += 0.0010 * sin(o.y * 80 + i * 2.0); float down = saturate(-o.y / size);
        float wide = thin * (0.9 + 3.2 * exp(-down * size / 0.010) + 1.4 * smoothstep(1 - 0.015 / max(0.016, size), 1 - 0.003 / max(0.016, size), down));
        float d = length(float2(o.x, min(0.0, o.y + size))) - wide, e = smoothstep(px * 0.8, -px * 0.8, d) * smoothstep(0.004, -0.010, o.y) * fade;
        if (e > best.x) best = float3(e, o.x / max(1e-4, wide), down);
    }
    return best;
}

/// What plays the record. The head comes first: an orange shell with a stripe, a lift for the finger and the needle under it. The tube behind it stays dark.
inline float4 arm(float2 p, float2 from, float2 to, float size, float px, constant Frame &f) {
    float2 way = to - from; float far = length(way); way /= max(1e-4, far); float2 side = float2(way.y, -way.x), o = p - from;
    float3 cream = f.colours[4].rgb, deep = f.colours[0].rgb, orange = f.colours[2].rgb, c = 0; float cover = 0;
    float along = dot(o, way), across = dot(o, side), k = saturate(along / max(1e-4, far)), fat = 0.0062 * size * (1.5 - 0.5 * k);
    float tube = across - 0.020 * sin(k * 6.28319) * smoothstep(1.0, 0.8, k), a = smoothstep(px, -px, max(abs(tube) - fat, along - far + 0.070 * size)), x = saturate(tube / fat * 0.5 + 0.5);
    c = (deep * 0.8 + cream * (0.03 + 0.10 * smoothstep(0.2, 0.7, x)) + cream * exp(-pow((x - 0.72) * 9, 2.0)) * 0.42 * k + f.colours[1].rgb * exp(-pow((x - 0.14) * 7, 2.0)) * 0.35) * a; cover = a;
    // From here on in the coordinates of the head: y towards the needle, which is at 0.
    float2 h = turn(0.38) * float2(dot(p - to, side), dot(p - to, way)) / size; float q = px / size;
    float neck = smoothstep(q, -q, max(abs(h.x) - 0.0085, abs(h.y + 0.0735) - 0.0065)); c = mix(c, cream * (0.12 + 0.55 * exp(-pow((h.x - 0.003) * 300, 2.0))), neck); cover = max(cover, neck);
    float2 l = h - float2(clamp(h.x, 0.010, 0.033), -0.024 - 0.10 * pow(max(0.0, h.x - 0.016), 1.3)); float lift = smoothstep(q, -q, length(l) - 0.0021);
    c = mix(c, cream * (0.35 + 0.55 * smoothstep(0.002, -0.002, l.y)), lift); cover = max(cover, lift);
    float2 b = abs(h - float2(0, -0.010)) - float2(0.0088, 0.0105); float cart = smoothstep(q, -q, max(b.x, b.y)), r = saturate(h.x / 0.0088 * 0.5 + 0.5);
    c = mix(c, mix(deep * 1.6, cream * 0.50, r * r), cart); cover = max(cover, cart);
    float taper = 0.0150 - 0.0040 * smoothstep(-0.045, -0.012, h.y); b = abs(h - float2(0, -0.041)) - float2(taper, 0.027) + 0.004;
    float box = length(max(b, 0.0)) + min(max(b.x, b.y), 0.0) - 0.004, shell = smoothstep(q, -q, box); r = saturate(h.x / taper * 0.5 + 0.5);
    float3 paint = mix(orange * (0.35 + 0.70 * r), cream * (0.45 + 0.60 * r), smoothstep(q, -q, abs(h.y + 0.030) - 0.0032));
    paint += cream * exp(-pow((r - 0.80) * 13, 2.0)) * 0.55; paint *= 0.35 + 0.65 * smoothstep(0.0, -0.0022, box);
    float hole = min(length(h - float2(0, -0.050)), length(h - float2(0, -0.058))) - 0.0022; paint = mix(paint, deep * 0.6, smoothstep(q, -q, hole));
    c = mix(c, paint, shell); cover = max(cover, shell);
    float pin = smoothstep(q, -q, max(abs(h.x) - 0.0013, abs(h.y + 0.0005) - 0.0025)); c = mix(c, cream, pin); cover = max(cover, pin);
    return float4(max(0.0, c), cover);
}

// MARK: - Behind the dancer

float4 back(float2 p, constant Frame &f, texture2d<float> noise) {
    float px = f.view.y * 2, t = f.time.x, energy = f.mood.x, drop = f.mood.z, u = 1 - drop, dip = nod(f, 0.09), quality = f.view.w;
    bool hi = quality > 0.60;
    float3 deep = f.colours[0].rgb, teal = f.colours[1].rgb, orange = f.colours[2].rgb, cream = f.colours[4].rgb;
    Inks ink = inks(f);
    float2 bob = float2(0, dip * 0.009), quick = float2(0, nod(f, 0.03) * 0.009), near = f.eye.xy / 2.2;
    float run = f.time.z * 0.125, wound = held(f), pull = scratch(f), over = turning(f);
    float flare = 0.76 * drop * drop * drop - 0.52 * f.mood.w * smoothstep(-0.26, 0.12, p.x);
    // Tight calm pocket directly behind each face so the upper-left record still shines as a strong directional key light!
    float headCalm = head_calm(p, float2(1.35, 1.55), 0.55, 1.50, f);

    // The big record — scalar local struct (no dynamic-indexed Disc array, zero stack spill!).
    float base = smoothstep(0.40, 0.68, energy) * (1 - wound), close = drop > 0 ? mix(base, 1.0, thrown(f) * smoothstep(1.0, 0.75, u)) : base, lands = 0.048 * drop * drop * saturate(close);
    float lean = mix(0.80 + 0.10 * sin(t * 34 * LAP) + 0.10 * wound, 0.66 + 0.05 * sin(t * 27 * LAP), close) - 0.13 * dip, side = mix(1.15 + 0.35 * sin(t * 21 * LAP), 1.50, close);
    float four = fmod(f.beat.y, 16.0); lean += 0.09 * exp(-four * 2.6) * sin(four * 7.0) * energy;
    float3 way = leaning(lean + 3.14159 * over, side); bool flipped = dot(way, float3(0, 0, 1)) < 0;
    const float order[4] = { 2, 0, 4, 1 };
    Disc bigDisc = { mix(HOME - f.eye.xy / 9 - bob * 0.6 + float2(-0.012, 0.016) * wound, float2(f.eye.x * 1.1, 0.165 - near.y) - bob * 1.2, close) + float2(-0.004, 0.002) * pull * close,
                     mix(0.235 - 0.022 * wound, 0.415 + 0.015 * sin(t * 13 * LAP), close) * (1 + 0.036 * push(f) * close) + lands, flipped ? -way : way, order[int(fmod(floor(f.beat.y / 16) + (flipped ? 1 : 0), 4.0))], spin(f) };

    int hit = -1; float4 seen = 0; float air = 0; Disc hitDisc = bigDisc;
    float2 bigO = p - bigDisc.at;
    float4 bigM = meet(p, bigDisc, px); float2 big = bigM.xy;
    if (dot(bigO, bigO) <= bigDisc.r * bigDisc.r * 2.9) {
        air = exp(-max(0.0, (length(big) - 1) * bigDisc.r) * 30) * (0.35 + 0.65 * saturate(dot(normalize(bigO + 1e-5), KEY.xy) + 0.4));
        if (bigM.z > 0) { hit = 2; seen = bigM; hitDisc = bigDisc; }
    }
    // Small belt records (only test if not fully covered by the big record!).
    if (seen.z < 0.999) {
        for (int i = 0; i < 2; i++) {
            if (!hi && i == 1) break;
            float x = float(i) / 2 + run / 3.4595, lap = floor(x), fracX = x - lap, id = i + 1 + 2 * fmod(lap, 37.0); float3 h = hash23(float2(id, 4.1));
            float3 c = unbelt(float2(-0.55 + 3.4595 * fracX, (h.x - 0.5) * 0.12));
            float2 at = c.xy + HOME - f.eye.xy / mix(9.0, 3.0, saturate(c.z)) - bob * (0.4 + 0.6 * c.z); at.x += 1.6 * pow(max(0.0, c.z - 0.42), 1.5);
            float r = c.z * 0.125 * smoothstep(0.0, 0.08, fracX) * smoothstep(1.0, 0.90, fracX);
            float2 o = p - at; if (r < px * 0.5 || dot(o, o) > r * r * 2.9) continue;
            float3 n = leaning(t * LAP * floor(26 + 20 * h.y) + h.z * 6.28 - 0.16 * dip, h.x * 6.28 + t * 11 * LAP);
            Disc sm = { at, r, n * (dot(n, float3(-at, FOCAL)) < 0 ? -1 : 1), id, spin(f) + h.y * 6 };
            float4 m = meet(p, sm, px);
            if (m.z > 0 && (hit < 0 || (hit != 2 && sm.r > hitDisc.r)) && (m.z > 0.5 || hit < 0)) { hit = i; seen = m; hitDisc = sm; }
        }
    }
    // The needle comes down on the first beat after the drop. Smooth blend (no step pop) while lifting and turning over.
    float lifted = max(smoothstep(0.98, 0.80, close), smoothstep(13.6, 14.3, four) + smoothstep(0.9, 0.35, four));
    if (drop > 0) lifted = max(lifted * smoothstep(0.09, 0.15, u), smoothstep(0.115, 0.045, u));
    float playing = smoothstep(0.03, 0.0, lifted); float2 tip = float2(0.158, -0.098) - near - bob * 1.2;
    float3 needle = float3(meet(tip, bigDisc, px).xy, playing * (0.8 + 0.9 * abs(pull)));

    float3 c = 0;
    if (seen.z < 0.999) {
        // Night, with hard stars and sparkling dust.
        float2 far = layer(p + bob * 0.2, 30, f);
        c = deep * (1.05 + 0.9 * far.y + 0.4 * far.x);
        float2 star = stars(far, 26, 0.45, px, t), dust = hi ? glint(layer(p, 12, f) + run * float2(0.04, -0.02), 30, 0.34, t * 0.12 + f.eye.x * 6, f) : float2(0);
        c += star.x * starlight(star.y) * 2.2 + dust.x * around(ink, dust.y) * (1.0 + 1.4 * f.sound.z);
        // Paint, sprayed around the record as a stencil: hard where the record was, soft on the other side. Orange leads, teal & acid green answer.
        Disc mask = { float2(0.0, 0.150), 0.43, leaning(0.66, 1.50), 0, 0 };
        float2 out = normalize(far - mask.at + 1e-5); float d = (length(meet(far, mask, px).xy) - 1) * mask.r;
        float slow = 0.35 * sin(f.time.z * 2 * LAP), puff = cloud(far * 0.30 + float2(slow, -slow * 0.5) + f.time.w, noise, hi ? 2 : 1) - 0.5;
        float grain = hi
            ? noise.sample(smooth_repeat, far * 1.9).a * 0.6 + noise.sample(smooth_repeat, far * 0.83 + 0.4).a * 0.4 - 0.5
            : noise.sample(smooth_repeat, far * 1.5).a - 0.5;
        float2 cell = far * 40, id = floor(cell), at = fract(cell) - 0.5; float3 h = hash23(id + 3.0); float fleck = 0;
        if (hi) { float bigF = 0.04 + 0.22 * h.x * h.x * h.x * h.x; fleck = smoothstep(px * 40, -px * 40, length(at - (hash22(id) - 0.5) * (0.9 - 2 * bigF)) - bigF); }
        float key = 0.38 * close;
        float angle = atan2(out.y, out.x) - key + 0.5 * puff, soft = exp(-pow(max(0.0, d) / (0.18 + 0.12 * puff), 2.0)), all_ = 0, squares = 0, sum = 0; float3 mixed = 0, local = 0;
        const float place[5] = { 2.02, 0.80, 5.72, 4.52, 3.62 }, wide[5] = { 0.48, 0.54, 0.34, 0.56, 0.40 };
        const int which[5] = { 0, 1, 2, 4, 5 };
        float gone = 0.42 + max(0.0, d), ht = halftime(f);
        float phase = (ht > 0.5 ? f.beat.y * 0.5 - gone * 0.175 * f.beat.w : f.beat.y - gone * 0.35 * f.beat.w) + 1024.0;
        float xP = fract(phase), beam_ = exp(-xP * 2.4) * smoothstep(0.0, 0.08, xP) * energy * (1 - f.mood.w);
        float leads = fmod(floor(phase), 4.0);
        int lIdx = leads < 0.5 ? 3 : leads < 1.5 ? 0 : leads < 2.5 ? 4 : 1;
        for (int i = 0; i < 5; i++) {
            float x = angle - place[i]; x -= 6.28319 * round(x / 6.28319);
            float weight = i == 3 ? mix(1.0, 1.15, close) : i == 4 ? mix(0.62, 0.85, close) : i == 0 ? mix(0.62, 0.92, close) : 1.0;
            float a = exp(-x * x / (wide[i] * wide[i])) * soft * weight;
            float thr = fract(h.z * (3.1 + i * 2.7));
            float paint = max(smoothstep(0.18, 0.60, a + grain * 0.50), fleck * smoothstep(thr - 0.05, thr + 0.05, a * 0.45)) * smoothstep(-px, px, d - 0.0035 * i);
            float led = i == lIdx ? beam_ : 0.0;
            float3 dye = ink.c[which[i]]; local += dye * a; sum += a;
            c = mix(c, dye * (0.13 + 0.68 * a * a) * (1 + 0.28 * led + 0.18 * beam_), paint * 0.95);
            a *= paint; all_ += a; squares += a * a; mixed += dye * a;
        }
        c += mixed / max(0.05, all_) * max(0.0, all_ * all_ - squares) * (0.9 + 0.4 * f.sound.x);
        if (hi && p.x > 0.06 && p.y > 0.0) { float3 r = runs(far, false, mask, px, f); c = mix(c, mix(ink.c[1] * 0.75, mix(ink.c[1], ink.c[0], 0.5), r.z) + cream * 0.26 * exp(-pow((r.y - 0.35) * 4, 2.0)) * smoothstep(0.6, 1.0, r.z), r.x); }
        if (hi && p.x < 0.10 && p.y < -0.30) { float3 r = runs(far, true, mask, px, f); c = mix(c, local / max(1e-4, sum) * 0.66 + cream * 0.22 * exp(-pow((r.y - 0.35) * 4, 2.0)) * smoothstep(0.6, 1.0, r.z), r.x * smoothstep(0.05, 0.60, r.z)); }
        // Strong key-to-fill contrast: glowing warm left side, deep moody dark right side so the upper-left key light carves real shading across faces!
        float sideGrade = mix(0.26, 1.34, smoothstep(0.18, -0.18, p.x));
        float hushDim = mix(0.14, 0.74, smoothstep(-0.22, 0.14, p.x)) * f.mood.w;
        c *= (0.84 + 0.18 * energy + 0.08 * f.sound.x - hushDim + 0.30 * drop * drop * drop) * sideGrade;
        // The fans don't stop at the rim, they go on through the haze.
        float past = length(big); if (hi && past < 3.2) {
            float4 beam = fans(big / max(1e-3, past), past, bigDisc, p, 0.10 * puff, ink, f, true);
            c += (beam.rgb + cream * beam.w * 0.5) * exp(-max(0.0, past - 1) * bigDisc.r * 9) * (0.35 + 0.9 * (puff + 0.5)) * (0.30 + 0.26 * flare + 0.20 * reaches(past * bigDisc.r, 2.6, f)) * smoothstep(0.98, 1.02, past) * smoothstep(3.2, 2.4, past) * (1 - 0.7 * f.mood.w);
        }
        // The rocks, small ones first.
        float2 g = p - HOME + f.eye.xy / 7 + quick * 0.7; float2 s = belt(g);
        float4 r = hi ? rocks(g, s, 16, 0.60, 0.16, run * 0.75, px, ink, f, noise) : 0; c = c * (1 - r.a) + r.rgb * 0.6;
        g = p - HOME + f.eye.xy / 4 + quick * 1.2; s = belt(g);
        r = rocks(g, s, 4, 0.72, 0.20, run, px, ink, f, noise); c = c * (1 - r.a) + r.rgb;
    }
    c += (ink.c[0] * 0.35 + teal * 0.25) * air * air * 0.55 * (1 - seen.z);
    if (drop > 0 && u < 0.17) {     // printed shock: starts right on the drop beat (no 6.05 s jump!), swelling orange/gold crest breaking into teal behind
        float cell = 0.027; float2x2 g45 = turn(0.785); float2 mid = (floor(g45 * p / cell) + 0.5) * cell * g45;
        float dist = length(mid - float2(-0.04, 0.12)), frontR = 0.26 + 0.96 * pow(u / 0.17, 0.60);
        float ring = dist - frontR;
        float crest = exp(-ring * ring * (ring > 0 ? 1200 : 140));
        float trailBand = exp(-ring * ring * 44) * smoothstep(-0.34, -0.02, ring) * step(ring, 0.0) * 0.45;
        float dirBias = mix(0.28, 1.32, smoothstep(0.18, -0.20, mid.x));
        float tone = (crest + trailBand) * smoothstep(0.17, 0.08, u) * smoothstep(0.0, 0.026, u) * smoothstep(0.15, 0.25, dist) * mix(0.08, 1.0, headCalm);
        if (tone > 0.005) {
            float rad = cell * (0.12 + 0.58 * pow(tone, 0.90)) * smoothstep(0.005, 0.09, tone);
            float dotAlpha = smoothstep(px, -px, length(p - mid) - rad) * smoothstep(0.005, 0.07, tone);
            float3 ringInk = around(ink, 0.65 + ring * 1.45 - 0.06 * crest);
            c = mix(c, ringInk * (0.58 + 0.32 * crest) * dirBias, dotAlpha);
        }
    }
    if (hit >= 0) {
        float sharp = px / hitDisc.r / max(0.25, hitDisc.n.z);
        float3 v = seen.w < 0.99 ? vinyl(seen.xy, hitDisc, p, sharp, flare, hit == 2 ? needle : float3(0), headCalm, ink, f, noise) : 0; if (seen.w > 0.01) v = mix(v, rim(seen.xy, hitDisc, f), seen.w);
        c = mix(c, v, seen.z);
    }
    if (lifted < 0.99 && p.x > 0.0) {
        // It slides in along its own arm, so the head is the first thing one sees.
        float2 bearing = float2(0.430, 0.430) - near, high = normalize(bearing - tip) * 0.46 * lifted * lifted + float2(-0.030, 0.035) * lifted * (1 - lifted) * 4 + float2(0.004, 0.006) * dip * playing;
        float2 cast = float2(-0.014, -0.018) - float2(0.05, 0.06) * lifted;
        float dark = arm(p - high - cast, bearing, tip, 1.25, 0.006 + 0.016 * lifted, f).w; c *= 1 - 0.62 * dark * (hit == 2 ? seen.z : 0);
        float4 m = arm(p - high, bearing, tip, 1.25, px, f); c = mix(c, m.rgb, m.w);
        float o = length(p - tip); c += (cream * space::glow(o, 0.006) * 1.8 + orange * space::glow(o, 0.045) * 0.45) * playing * (0.6 + 0.4 * f.sound.z + 0.8 * abs(pull));
    }
    // Keep the zone tight behind each face calm and bloom-free without darkening the key light off to the left.
    c = max(0.0, c);
    if (headCalm < 0.999) {
        c *= mix(0.20, 1.0, headCalm);
        float cap = mix(0.16, 4.0, headCalm), top = max(c.r, max(c.g, c.b));
        if (top > cap) c *= (cap + (top - cap) * 0.10) / top;
    }
    return float4(c, 1);
}

// MARK: - What hugs the body

constant float CAN[4] = { 0, 0.50, 0.25, 0.75 };   // everybody's place in the circle of inks, neighbours far apart

float4 aura(float d, float2 edge, float2 p, constant Frame &f, texture2d<float> noise) {
    if (d < -0.005 || f.dancer.w < 0.01) return 0;
    bool nearBody = d < 0.115;
    int nHands = hands(f);
    bool hi = f.view.w > 0.60;

    // Tight coarse AABB per hand — rejects >95% of pixels before touching inks/grid/segments!
    int hitMask = 0;
    bool crowd = nHands > 2;
    if (f.view.w > 0.45) {
        float margin = crowd ? 0.052 : 0.052, dripPad = crowd ? 0.052 : 0.078;
        for (int i = 0; i < nHands; i++) {
            constant float4 *tr = f.trail + i * 16;
            float4 p0 = tr[0]; if (p0.z < 0) continue;
            float2 lo = p0.xy, hiB = p0.xy; float top = p0.w;
            if (crowd) {
                float4 p8 = tr[8];
                if (p8.z >= 0) { lo = min(lo, p8.xy); hiB = max(hiB, p8.xy); top = max(top, p8.w); }
            } else {
                float4 p4 = tr[4], p8 = tr[8], p12 = tr[12];
                if (p4.z >= 0) { lo = min(lo, p4.xy); hiB = max(hiB, p4.xy); top = max(top, p4.w); }
                if (p8.z >= 0) { lo = min(lo, p8.xy); hiB = max(hiB, p8.xy); top = max(top, p8.w); }
                if (p12.z >= 0) { lo = min(lo, p12.xy); hiB = max(hiB, p12.xy); top = max(top, p12.w); }
            }
            if (top < 0.16) continue;
            if (p.x >= lo.x - margin && p.x <= hiB.x + margin && p.y >= lo.y - dripPad && p.y <= hiB.y + margin) hitMask |= (1 << i);
        }
    }
    if (!nearBody && hitMask == 0) return 0;

    float3 orange = f.colours[2].rgb, cream = f.colours[4].rgb;
    Inks ink = inks(f); float px = f.view.y * 2;
    float cell = 0.0150; float2x2 grid = turn(0.42); float2 g = grid * p / cell; float4 c = 0; float whole = 1;
    float headQuiet = nearBody ? head_calm(p, float2(1.55, 1.80), 0.75, 1.60, f) : 1.0;

    if (nearBody) {
        // Light comes from upper right/left; dry marker sits on the lit side and printed halftone dots shade the shadow side.
        float lit = space::facing(d, edge, p, float2(0.46, 0.52), f), side = 1.0 - lit;
        // Printed halftone dots on the shadow side — skip all dot math on the lit side!
        if (side > 0.28 && d > 0.002 && d < 0.110) {
            float reach = (0.038 + 0.018 * f.mood.y + 0.024 * f.sound.x + 0.010 * f.mood.z) * (0.25 + 0.95 * side);
            float2 up = normalize(p - edge + 1e-6);
            float2 mid = (floor(g) + 0.5) * cell * grid;
            float at = d + dot(up, mid - p);
            float swell = noise.sample(smooth_repeat, mid * 0.7 - float2(0, f.time.x * 61 / 1024)).r;
            whole = smoothstep(0.012, 0.020, at);
            float tone = saturate(1 - at / (reach * (0.62 + 0.55 * swell))) * smoothstep(0.30, 0.75, side);
            tone *= smoothstep(0.80, 0.97, length(p - edge) / max(d, 1e-4));
            if (tone > 0.002) {
                int own = whose(mid, f), nh = nHands / 2;
                for (int i = 0; i < nh; i++) tone *= smoothstep(1.35, 1.75, length((mid - f.heads[i].xy) / max(0.01, f.heads[i].z * float2(0.85, 1.1))));
                if (nh > 1) for (int i = 0; i < nh; i++) if (i != own && f.heads[i].w > 0.05 && f.heads[i].x < mid.x) tone *= smoothstep(0.32, 0.42, f.heads[own].x - f.heads[i].x);
                for (int i = 0; i < 2; i++) tone *= mix(1.0, smoothstep(0.045, 0.085, length(mid - f.hands[i].xy)), saturate(f.hands[i].z * 0.8 - 0.4));
                float4 feet = f.steps[own]; float2 low = min(feet.xy, feet.zw), high = max(feet.xy, feet.zw);
                tone *= max(smoothstep(-0.05, -0.02, mid.y - mix(low.y, f.heads[own].y, 0.60)), smoothstep(0.0, 0.015, max(low.x - mid.x, mid.x - high.x)));
                float size = cell * 0.50 * pow(tone, 0.62); tone *= smoothstep(0.010, 0.016, at - size);
                size = min(size, cell * 0.50 * pow(tone, 0.62)); float there = smoothstep(0.0, 0.06, tone);
                float dot1 = smoothstep(px, -px, length(p - mid) - size) * there;
                float hue = 0.80 + CAN[own] + 0.46 * pow(1 - tone, 1.4) + 0.42 * (swell - 0.5);
                c = float4(around(ink, hue) * (0.72 + 0.40 * tone), 1) * dot1;
                if (hi) {
                    float slip = smoothstep(px, -px, length(p - mid - float2(-0.0022, -0.0022)) - size) * there;
                    c += float4(around(ink, hue + 0.45) * 0.36, 1) * slip * (1 - c.a);
                }
            }
        }
        // Dark halo keeps dots readable on anything, and a subtle breath of light on top (calm near faces).
        if (d > 0.0) {
            float shade = saturate(1 - d / 0.080); shade *= shade;
            c += float4(f.colours[0].rgb * 0.26 + orange * 0.06 * shade, 1) * shade * 0.72 * (1 - c.a);
            float flow = hi ? noise.sample(smooth_repeat, edge * 0.8 + float2(0.3, -f.time.x * 102 / 1024)).r : 0.5;
            c.rgb += around(ink, 0.64 + 0.48 * flow + d * 3.5) * (exp(-d * 40) * (0.07 + 0.42 * lit) + exp(-d * 98) * 0.24 * side) * (0.58 + 0.35 * f.sound.x) * (1 - c.a * 0.7) * smoothstep(0.115, 0.072, d) * mix(0.08, 1.0, headQuiet);
        }
        // Dry, streaky marker stroke directly on the edge: half as wide, smooth continuous drift (no 12 Hz pop), fibrous bristles, calm around faces.
        if (d < 0.015) {
            float drift = f.time.x * 16 / 1024;
            float a1 = noise.sample(smooth_repeat, edge * 0.65 + float2(drift, -drift * 0.5)).r - 0.5;
            float bristle = noise.sample(smooth_repeat, edge * 4.2 + float2(-drift * 1.5, drift * 2.0)).a;
            float lift = smoothstep(0.24, 0.34, noise.sample(smooth_repeat, edge * 0.44 + float2(0.71, 0.13) + drift * 0.4).r + 0.06);
            float fat = max(0.0008, (0.0028 + 0.0030 * a1 + 0.0009 * pulse(f, 3.2)) * lit * lit + 0.0009) * lift * mix(0.42, 1.0, headQuiet);
            float off = 0.0003 + 0.0009 * (a1 + 0.5) * lit;
            float distLine = abs(d - off - fat * 0.5);
            float core = smoothstep(px, -px, distLine - fat * 0.32);
            float dryEdge = smoothstep(px, -px, distLine - fat * (0.42 + 0.58 * bristle)) * smoothstep(0.22, 0.72, bristle);
            float stroke = max(core * 0.85, dryEdge);
            float pen = stroke * mix(0.40 * smoothstep(-0.15, 0.15, a1 + 0.4 * (bristle - 0.5)), 1.0, smoothstep(0.12, 0.42, lit)) * mix(0.10, 1.0, headQuiet);
            float3 markCol = mix(mix(ink.c[1], ink.c[0], 0.4 + 0.4 * a1) * 1.10, mix(f.colours[3].rgb, cream, 0.58) * 0.82, smoothstep(0.14, 0.48, lit));
            c = c * (1 - pen) + float4(markCol, 1) * pen;
        }
    }

    // Real spray-can graffiti hand trails: single texture sample (.a grain + .r puff), tight bbox, dense core + wide overspray + one paint drip.
    if (hitMask != 0) {
        for (int i = 0; i < nHands; i++) {
            if ((hitMask & (1 << i)) == 0) continue;
            constant float4 *tr = f.trail + i * 16;
            float bestFar = 1.0; float2 bestZW = float2(1.6, 0.0);
            float4 a = tr[0];
            if (crowd) {
                // Party mode (2-4 people): 2 crisp segments (0->4->8) keep 8-hand party mode clean and under 0.120 ms!
                for (int j = 4; j <= 8; j += 4) {
                    float4 b = tr[j]; if (b.z < 0) break;
                    if (max(a.w, b.w) > 0.16) {
                        float2 v = b.xy - a.xy, o = p - a.xy;
                        float t = saturate(dot(o, v) / max(1e-7, dot(v, v))); o -= v * t;
                        float far = dot(o, o);
                        if (far < bestFar) { bestFar = far; bestZW = mix(a.zw, b.zw, t); }
                    }
                    a = b;
                }
            } else {
                // Solo: 7 smooth segments (0->2->4->6->8->10->12->14), low speed floor so continuous strokes never pinch.
                for (int j = 2; j <= 14; j += 2) {
                    float4 b = tr[j]; if (b.z < 0) break;
                    if (max(a.w, b.w) > 0.14) {
                        float2 v = b.xy - a.xy, o = p - a.xy;
                        float t = saturate(dot(o, v) / max(1e-7, dot(v, v))); o -= v * t;
                        float far = dot(o, o);
                        if (far < bestFar) { bestFar = far; bestZW = mix(a.zw, b.zw, t); }
                    }
                    a = b;
                }
            }
            // One real paint drip hanging down from a recent point along the stroke (solo mode, tiny bbox).
            float drip = 0, dripAge = 0.25, dripRim = 0;
            if (!crowd && tr[4].z >= 0 && tr[4].w > 0.25) {
                float2 od = p - tr[4].xy;
                float dLife = saturate(tr[4].z / 1.25), dLen = 0.026 + 0.044 * dLife * (1.0 - 0.30 * smoothstep(0.5, 2.0, tr[4].w));
                if (abs(od.x) < 0.007 && od.y < 0.003 && od.y > -dLen - 0.007) {
                    float dn = saturate(-od.y / max(0.006, dLen));
                    float dw = 0.0020 * (0.72 + 1.5 * exp(-dn * 8.0) + 1.45 * smoothstep(0.74, 0.96, dn)) * smoothstep(1.0, 0.78, dLife);
                    float dd = length(float2(od.x, min(0.0, od.y + dLen))) - dw;
                    drip = smoothstep(px, -px, dd) * smoothstep(0.003, -0.006, od.y) * smoothstep(0.25, 0.75, tr[4].w) * (1 - dLife * dLife);
                    dripRim = exp(-pow((od.x / max(1e-4, dw) - 0.32) * 3.5, 2.0)) * smoothstep(0.55, 0.95, dn);
                    dripAge = dLife * 0.55;
                }
            }
            if (bestFar > 0.0014 && drip <= 0.005) continue;
            float hq = (!crowd && !nearBody) ? head_calm(p, float2(1.55, 1.80), 0.75, 1.60, f) : headQuiet;

            float age = bestFar <= 0.0014 ? saturate(bestZW.x / (crowd ? 0.95 : 1.55)) : dripAge;
            float fast = smoothstep(0.16, 1.80, bestZW.y), alive = smoothstep(0.14, 0.70, bestZW.y) * (1 - age * age);
            // Single texture fetch gives both fine spray grain (.a) and soft puff cloud (.r)!
            float4 ns = noise.sample(smooth_repeat, p * 2.2 + float2(0.17 * i, -0.11 * i));
            float grain = ns.a - 0.5, puff = ns.r;
            float dist = sqrt(bestFar) + (puff - 0.5) * 0.0035 * (0.4 + age);
            float cWide = mix(0.0092, 0.0055, fast) + 0.0042 * age;
            float mWide = mix(0.0265, 0.0165, fast) + 0.0145 * age;
            float coreField = exp(-(dist * dist) / (cWide * cWide)) * alive * (1 - 0.30 * age);
            float cloudField = exp(-(dist * dist) / (mWide * mWide)) * alive * mix(0.95, 0.65, fast) * (0.55 + 0.85 * puff);
            float corePaint = smoothstep(0.26, 0.72, coreField + grain * 0.45) * smoothstep(0.0, 0.55, 1 - age * 0.92);
            float cloudPaint = crowd
                ? smoothstep(0.18, 0.78, cloudField + grain * 0.82) * smoothstep(0.03, 0.14, cloudField)
                : mix(smoothstep(0.16, 0.78, cloudField + grain * 0.82), smoothstep(-0.08, 0.08, cloudField * 1.48 - length(fract(g) - 0.5) * 1.45 - 0.10) * whole, smoothstep(0.28, 0.64, age)) * smoothstep(0.03, 0.14, cloudField);
            float paint = max(max(corePaint * 0.92, cloudPaint * 0.72), drip) * smoothstep(0.003, 0.012, d) * mix(0.18, 1.0, hq);
            if (paint <= 0.004) continue;
            // Burnt orange / gold on hand 0, electric teal / acid-green on hand 1, shifting naturally across inks with age.
            float baseHue = (i & 1) == 0 ? 0.65 : 0.19;
            float hueShift = crowd ? 0.22 * age : 0.34 * age;
            float3 sprayCol = around(ink, baseHue + CAN[i / 2] - hueShift + 0.16 * (puff - 0.5));
            float3 wet = mix(sprayCol * (0.46 + 0.56 * cloudField), mix(sprayCol, cream, 0.18 * (1 - age)) * (0.78 + 0.32 * (1 - age)), max(corePaint, drip));
            wet += cream * 0.25 * dripRim * drip;
            c = c * (1 - paint * 0.92) + float4(wet, 1) * paint * 0.92;
        }
    }
    return float4(max(0.0, c.rgb), saturate(c.a)) * f.dancer.w;
}

// MARK: - In front of the lens

float4 front(float2 p, constant Frame &f, texture2d<float> noise) {
    if (f.mood.z < 0.45) return 0;
    // Flecks of paint that fly past the lens at the drop, fading smoothly at both ends of their life and staying clear of faces.
    float3 c = 0; float cover = 0, burst = 1 - exp(-(1 - f.mood.z) * 14), flies = smoothstep(0.55, 0.0, 1 - f.mood.z);
    bool hi = f.view.w > 0.60;
    Inks ink = inks(f);
    for (int i = 0; i < 5; i++) {
        if (!hi && i >= 3) break;
        float3 h = hash23(float2(i, 5.1)); float x = h.z + f.time.z * floor(6 + 10 * h.x) / 1024, life = fract(x), angle = i * 2.39996 + 0.6;
        float2 at = float2(cos(angle), sin(angle)) * float2(0.27, 0.44) * (0.85 + 0.35 * life + 0.5 * burst * flies * h.y) - f.eye.xy * (1.2 + h.y) - float2(0, nod(f, 0.0) * 0.02);
        float r = 0.0035 + 0.0110 * h.y * h.y, d = length((p - at) * float2(1.0, 0.92 - 0.3 * h.x)), soft = 0.0015 + r * (0.25 + 0.6 * h.x);
        if (d > r + soft) continue;
        float lifeFade = smoothstep(0.0, 0.14, life) * smoothstep(1.0, 0.86, life);
        float headClear = head_calm(p, float2(1.6, 1.8), 0.9, 1.7, f);
        float a = smoothstep(r + soft, r - soft, d) * saturate(flies * 1.5) * smoothstep(0.0, 0.025, 1 - f.mood.z) * lifeFade * headClear;
        if (a <= 0) continue;
        c = c * (1 - a) + around(ink, 0.62 + i * 0.28) * a; cover = cover * (1 - a) + a;
    }
    return float4(max(0.0, c), saturate(cover));
}

} }
SPACE_WORLD(boombox)
