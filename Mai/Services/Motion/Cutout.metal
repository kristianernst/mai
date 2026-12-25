// From Vision's rough mask to a calm outline: snapped to the edges in the picture, carried along by the joints,
// and quiet wherever nothing moves. Works in the picture's own space, u to the right and v down, never mirrored.
#include <metal_stdlib>
using namespace metal;

namespace cutout {

/// A bone in the last picture and in this one. Places are uv, times the picture's aspect in x.
struct Bone { float2 oldA, oldB, newA, newB; float reach, sure, trunk, loose; };

struct Setup {
    float aspect;     // width over height
    float grain;      // how much the picture trembles by itself, more in the dark
    float hold;       // how much of the last outline stays where nothing moved
    float presence;   // 1 somebody's there, 0 the last of them has gone
    uint bones;
    uint fresh;       // 0 when there's no new mask for this picture
    uint isColour;    // 1 for BGRA, 0 for the camera's two planes
    uint free;
};

constexpr sampler soft(coord::normalized, address::clamp_to_edge, filter::linear);
constexpr sampler exact(coord::normalized, address::clamp_to_edge, filter::nearest);

inline float3 see(texture2d<float> bright, texture2d<float> tint, float2 uv, uint isColour) {
    if (isColour) {
        float3 c = bright.sample(soft, uv).rgb;
        return float3(dot(c, float3(0.2126, 0.7152, 0.0722)), (c.b - c.g) * 0.5, (c.r - c.g) * 0.5);
    }
    return float3(bright.sample(soft, uv).r, tint.sample(soft, uv).rg - 0.5);
}

/// The same without grain, over about a hundredth of the picture.
inline float3 wide(texture2d<float> bright, texture2d<float> tint, float2 uv, constant Setup &s) {
    float3 sum = see(bright, tint, uv, s.isColour);
    for (int i = 0; i < 8; i++) sum += see(bright, tint, uv + float2(cos(i * M_PI_4_F) / s.aspect, sin(i * M_PI_4_F)) * (i & 1 ? 0.005 : 0.0028), s.isColour);
    return sum / 9;
}
inline float3 from_room(float4 c) { return float3(c.r, c.gb - 0.5); }

/// Where this place was in the last picture. Every bone takes its surroundings along, near ones more.
inline float2 before(float2 p, constant Bone *bones, uint count) {
    float2 sum = 0; float all = 0.0;
    for (uint i = 0; i < count; i++) {
        constant Bone &b = bones[i];
        float2 now = b.newB - b.newA, then = b.oldB - b.oldA, q = p - b.newA;
        float size = max(dot(now, now), 1e-6), along = saturate(dot(q, now) / size), d = length(q - now * along) / b.reach;
        // Turn and stretch from one to the other, as one complex number.
        float2 turn = float2(dot(then, now), then.y * now.x - then.x * now.y) / size;
        turn *= clamp(length(turn), 0.75, 1.33) / max(length(turn), 1e-4);
        float w = b.sure / (0.02 + d * d * d * d);
        sum += w * (b.oldA + float2(turn.x * q.x - turn.y * q.y, turn.y * q.x + turn.x * q.y) - p);
        all += w;
    }
    // Far away from everybody the room stands still.
    return p + sum / (all + 0.02);
}

/// How close to a bone this is, 1 inside of a limb and 0 outside. y is the same for the middle of the body only.
/// z is how many limbs wide the way to the nearest one is, where clothes count as part of a leg but not of an arm,
/// and `inside` the nearest place in the middle of it.
inline float3 near(float2 p, constant Bone *bones, uint count, thread float2 &inside) {
    float3 most = float3(0, 0, 99);
    for (uint i = 0; i < count; i++) {
        constant Bone &b = bones[i];
        float2 line = b.newB - b.newA, q = p - b.newA;
        float along = dot(q, line) / max(dot(line, line), 1e-6), d = length(q - line * saturate(along)) / b.reach;
        // The spine without the neck, which is too thin for this.
        float core = length(q - line * clamp(along, 0.25, 0.95)) / b.reach;
        most.xy = max(most.xy, b.sure * float2(smoothstep(1.5, 0.8, d), b.trunk * smoothstep(0.62, 0.40, core)));
        if (d / b.loose < most.z) { most.z = d / b.loose; inside = b.newA + line * saturate(along); }
    }
    return most;
}

/// The last outline, moved to where the joints are now. x is the outline, y how long it has been kept against Vision's word.
kernel void carry(texture2d<float> last [[texture(0)]], texture2d<float, access::write> out [[texture(1)]],
                  constant Setup &s [[buffer(0)]], constant Bone *bones [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    float2 uv = (float2(id) + 0.5) / float2(out.get_width(), out.get_height()), one = float2(s.aspect, 1);
    out.write(last.sample(soft, before(uv * one, bones, s.bones) / one), id);
}

/// The rough mask, asked only where the picture has the same colour, and then calmed.
kernel void refine(texture2d<float> bright [[texture(0)]], texture2d<float> tint [[texture(1)]], texture2d<float> rough [[texture(2)]], texture2d<float> carried [[texture(3)]],
                   texture2d<float, access::write> out [[texture(4)]], texture2d<float, access::write> memory [[texture(5)]], texture2d<float> islands [[texture(6)]], texture2d<float> room [[texture(7)]], constant Setup &s [[buffer(0)]], constant Bone *bones [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    float2 uv = (float2(id) + 0.5) / float2(out.get_width(), out.get_height());
    float2 cell = 1 / float2(512 * s.aspect, 512);
    float counts = s.fresh ? islands.sample(soft, uv).r : 1;
    float2 last = carried.sample(soft, uv).rg;
    float middle = rough.sample(soft, uv).r, held = last.x, doubt = last.y, seen = middle, high = middle, low = middle, peak = middle;
    for (int i = 0; i < 8; i++) {
        float2 way = float2(cos(i * M_PI_4_F), sin(i * M_PI_4_F));
        float r = rough.sample(soft, uv + cell * 2.6 * way).r; high = max(high, r); low = min(low, r);
        peak = max(peak, max(r, rough.sample(soft, uv + cell * 6 * way).r));
    }
    // In the dark Vision is hardly sure of an arm. Where the joints say there is one, its own strongest place nearby counts as full.
    float2 inside = 0;
    float3 limb = near(uv * float2(s.aspect, 1), bones, s.bones, inside);
    float trust = mix(1.0, clamp(0.95 / max(peak, 0.01), 1.0, 3.2), limb.x * smoothstep(0.08, 0.25, peak));
    auto ask = [&](float2 at) { return min(1.0, rough.sample(soft, at).r * trust); };
    middle = min(1.0, middle * trust);
    float m = middle;
    // Most of the picture is plainly room or plainly person.
    if (high - low > 0.04) {
        float3 own = see(bright, tint, uv, s.isColour);
        float sum = 0, all = 0, blur = 1 / (2 * s.grain * s.grain);
        for (int y = -2; y <= 2; y++) for (int x = -2; x <= 2; x++) {
            float2 at = uv + cell * float2(x, y) * 1.15;
            float3 d = see(bright, tint, at, s.isColour) - own;
            float w = exp(-float(x * x + y * y) * 0.30 - (d.x * d.x + 2.5 * dot(d.yz, d.yz)) * blur);
            sum += w * ask(at); all += w;
        }
        m = sum / all;
        // Tightens what the wide look has softened, around the same middle.
        m = smoothstep(0.12, 0.88, m);
    }
    // A small difference is trembling, a large one is movement.
    float still = s.fresh ? s.hold * (1 - smoothstep(0.10, 0.42, abs(m - held))) : 0;
    m = mix(m, held, still);
    // An arm or a leg doesn't vanish between two pictures. While the joints still see it and Vision isn't plainly
    // against it, the last outline stays for up to eight of them.
    float kept = limb.x * smoothstep(0.45, 0.75, held) * smoothstep(0.01, 0.05, max(seen, peak * 0.3)) * smoothstep(1.0, 0.7, doubt) * (1 - smoothstep(0.45, 0.80, peak)) * held;
    doubt = s.fresh && kept > m + 0.15 ? min(1.0, doubt + 0.125) : max(0.0, doubt - 0.34 * s.fresh);
    m = max(m * counts, kept);
    // Nobody has a hole in the chest.
    m = max(m, limb.y * smoothstep(0.02, 0.12, max(m, held)));
    // A lamp behind a hand isn't part of it. What looks just like the room did before is the room, if it's away from every
    // bone, or if it's close to one and looks nothing like it. Something they hold doesn't look like the room, and stays.
    if (m > 0.02 && s.bones > 0 && limb.z > 0.55) {
        float4 empty = room.sample(soft, uv);
        float3 here = wide(bright, tint, uv, s), d = abs(here - from_room(empty)), e = abs(here - wide(bright, tint, inside / float2(s.aspect, 1), s));
        float same = smoothstep(0.35, 0.7, empty.a) * (1 - smoothstep(0.07, 0.15, d.x)) * (1 - smoothstep(0.025, 0.06, max(d.y, d.z)));
        float other = max(smoothstep(0.12, 0.24, e.x), smoothstep(0.045, 0.09, max(e.y, e.z)));
        m *= 1 - same * max(smoothstep(1.15, 1.45, limb.z), other * smoothstep(0.55, 0.85, limb.z));
    }
    // Nothing faint stays behind.
    m = smoothstep(0.05, 0.95, m);
    memory.write(float4(m, doubt, 0, 0), id);
    out.write(m * s.presence, id);
}

/// What the room looks like where nobody is. Small, blurred and never leaves the graphics chip. a is how well it's known.
kernel void remember(texture2d<float> bright [[texture(0)]], texture2d<float> tint [[texture(1)]], texture2d<float> rough [[texture(2)]], texture2d<float> matte [[texture(3)]],
                     texture2d<float> old [[texture(4)]], texture2d<float, access::write> out [[texture(5)]], constant Setup &s [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    float2 uv = (float2(id) + 0.5) / float2(out.get_width(), out.get_height());
    float who = max(rough.sample(soft, uv).r, matte.sample(soft, uv).r);
    for (int i = 0; i < 8; i++) { float2 at = uv + float2(cos(i * M_PI_4_F) / s.aspect, sin(i * M_PI_4_F)) * 0.016; who = max(who, max(rough.sample(soft, at).r, matte.sample(soft, at).r)); }
    float4 known = old.sample(exact, uv);
    if (who < 0.04) {
        float3 now = wide(bright, tint, uv, s);
        known = float4(mix(from_room(known), now, max(0.10, 1 - known.a * 1.6)) + float3(0, 0.5, 0.5), min(1.0, known.a + 0.12));
    }
    out.write(known, id);
}

}
