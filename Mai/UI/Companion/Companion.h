#pragma once
#include <metal_stdlib>
using namespace metal;

// Shared by the character in Companion.metal and the light around it in Aura.metal.
namespace stereo {
struct Uniforms {
    float4x4 transform, stage, left, middle, right;
    float4 trunk, orbs;
    float4 forms, voice, gesture, detail;
    float4 body, pads, light, face, ground, move;
    float4 emblem;
    float4 deck;
    float4 sneakers;
    float4 aura;
    float4 strokes[5];
    float4 halves[2], neck, rump;
    float4 flex, ahead;      // how much it's bent, how soft it lies, the size of its head, hands that grow with the arms. Where the face looks, how much more room the picture has
    float4x4 root;           // the whole body, before it bends
    float4 spine[16], girth[16];  // place and pitch, then heading, twist and how wide and deep it is
    float4 bend;             // limbo: how far over backwards, how flat, how far the camera looks down, smoke from the candle
    float4 barFrom, barTo;   // the ends of the bar, how much of it is there, how far it's lit
    float4 fire;             // how high it burns, how hot, sparks and where along the bar
    float4 ember;            // where the bar is going, a clock
    float4 wick;             // the top of the head, and how large a flame is on it
};

enum Theme : uint { unmarked, jazz, hipHop, rap, classical, electronic, rock, pop, ambient, soul, folk, percussion };

// The colour of each miniature's own light, in display space.
constant float3 auraLight[] = {
    {0,0,0},{1,.67,.16},{1,.34,.09},{.88,.32,1},{1,.78,.30},{.20,.88,1},
    {1,.36,.04},{1,.31,.81},{.24,1,.66},{1,.55,.50},{1,.80,.24},{1,.70,.10}
};

// The coat only looks for coloured light while an aura is out.
constant bool lit [[function_constant(0)]];
// And for the light and the wind of the dance while there is some.
constant bool warmed [[function_constant(1)]];
constant bool shines = lit || warmed;
// The C-walk, the worm, the limbo and the twerk give Juju another shape. That makes for a much larger shader, so there's
// one without them for the rest of the time.
constant bool poses [[function_constant(2)]];

constexpr sampler tiles(filter::linear, mip_filter::linear, address::repeat);
constexpr sampler soft(filter::linear, mip_filter::linear, address::clamp_to_edge);

constant float3 keyLight = float3(-0.724,0.612,0.319);
constant float3 stripLight = float3(0.838,0.458,-0.294);
constant float3 peach = float3(1.0,0.902,0.79);
constant float3 pearl = float3(0.70,0.82,1.0);

static inline float sq(float x) { return x*x; }
static inline float3 sq(float3 x) { return x*x; }
static inline float ramp(float x, float a, float b) { return smoothstep(a,b,x); }
static inline float bell(float2 p, float2 size) { float2 q = p/size; return exp(-dot(q,q)); }
static inline float2x2 rotate2(float a) { return float2x2(cos(a),sin(a),-sin(a),cos(a)); }
static inline float hash(uint n) {
    n = (n<<13)^n;
    n = n*(n*n*15731u+789221u)+1376312589u;
    return float(n&0x7fffffffu)/2147483648.0;
}

static inline float3 displayRGB(float3 rgb) {
    // Roll the shoulder off gradually so the brightest hairs keep colour.
    float hi = max(max(rgb.r,rgb.g),rgb.b);
    float extra = max(0.0,hi-0.64);
    rgb *= (hi-extra+extra/(1.0+2.6*extra))/max(hi,0.00001);
    return sqrt(max(0.0,rgb));
}

// The camera pulls back while an aura needs the room.
static inline float lens(constant Uniforms &s) { return (1.15 + 0.035 * s.move.x) * (1 - 0.068*s.detail.y); }
static inline float scale(constant Uniforms &s) { return lens(s) * (1 - 0.17*s.aura.x) / (1 + s.ahead.w); }

// Follow the gaze while keeping the feet and their shadows together.
static inline float2 shift(constant Uniforms &s) {
    return float2(-0.179,-0.092)*s.emblem.y + float2(0.085,-0.085)*s.aura.x;
}
static inline float2 frame(float2 clip, constant Uniforms &s) { return clip + shift(s); }

// Everything fades out before the edge of the surface.
static inline float room(float2 clip) {
    float2 q = clip*clip;
    return 1-smoothstep(0.70,0.985,sqrt(sqrt(dot(q,q))));
}

static inline float4 project(float3 q, constant Uniforms &s) {
    q.y -= 0.026 + 0.027*s.move.x;
    float zoom = scale(s) * 7.5 / (7.5-q.z);
    return float4(frame(q.xy*zoom,s), 0.5-q.z*0.39, 1);
}

// Model and light follow the same arc. The small second lift eases
// the weight of the object into its final orientation.
struct Pose {
    float3x3 tilt;
    float3 center;
    float radius;
};

static inline Pose reveal(constant Uniforms &s) {
    float t = s.emblem.y, age = s.emblem.w;
    float approach = 1.0-t;
    float settle = exp(-sq((age-0.44)*8.0));
    float roll = -0.035+0.075*sin(4*age)-0.58*approach;
    float yaw = -0.115+0.20*sin(3.4*age+2.6)-1.13*approach+0.22*settle;
    float pitch = 0.095+0.14*cos(5*age);
    uint id = uint(s.emblem.x);
    if (id==rock) pitch += .119*sq(sin(7.7*age))*t;
    if (id==rap || id==folk) roll += .109*sin(6.7*age)*t;
    if (id==percussion) roll += .049*sin(19*age)*t;
    float3x3 tilt = float3x3(float3(cos(yaw),0,-sin(yaw)),float3(0,1,0),float3(sin(yaw),0,cos(yaw)))
        * float3x3(float3(1,0,0),float3(0,cos(pitch),sin(pitch)),float3(0,-sin(pitch),cos(pitch)))
        * float3x3(float3(cos(roll),sin(roll),0),float3(-sin(roll),cos(roll),0),float3(0,0,1));
    float radius = 0.249*t*(1.0+0.052*settle);
    return {tilt,float3(s.aura.yz,0.69),radius};
}

static inline float4 projectEmblem(float3 p,constant Uniforms &s) {
    float zoom = lens(s)*7.5/(7.5-p.z);
    return float4(p.xy*zoom,0.5-p.z*0.39,1);
}

static inline float2 crest(constant Uniforms &s) { return projectEmblem(float3(s.aura.yz,0.69),s).xy; }

// Where the emblem floats, in the space the character stands in.
static inline float3 anchor(constant Uniforms &s) {
    float2 q = (crest(s)-shift(s))/(scale(s)*7.5/(7.5-0.55));
    return float3(q.x,q.y+0.026+0.027*s.move.x,0.55);
}

// A loose shell around either character, for things that wrap and crawl.
static inline float3 shell(constant Uniforms &s) { return mix(float3(0.67,0.50,0.52),float3(0.56,0.53,0.52),s.move.x); }

// What the floor and the air do to the coat during a dance.
struct Warmth {
    float4 dye;      // the genre's light, and a clock
    float4 power;    // warm ground, a flash, the wind from above
};

static inline float3 warmGlow(float3 q, float3 n, constant Warmth &w) {
    float3 dye = w.dye.rgb*w.dye.rgb;
    float up = max(0.0,q.y+0.52), below = sq(saturate(0.42-0.66*n.y)), rim = sq(1-saturate(n.z));
    float breath = 0.88+0.12*sin(5.1*w.dye.w+4*q.x)*sin(3.3*w.dye.w-3*q.x);
    float3 c = dye*(w.power.x*breath*(1.25*below*exp(-2.6*up)+0.34*rim*exp(-1.1*up)));
    return c + dye*(w.power.y*(0.22+0.55*below+0.62*rim)*exp(-0.7*up));
}

// The bar of the limbo burns in every colour once it's hot. They wander along it.
static inline float3 barHue(float x, float clock) {
    float h = 0.215+0.185*sin(2.8*x-0.9*clock)+0.045*sin(7*x+1.7*clock);
    float3 c = 0.5+0.5*cos(2*M_PI_F*(h+float3(0,0.33,0.67)));
    return mix(c,float3(dot(c,float3(0.33))),-0.35)+0.03;
}

// Its light on the coat, from the nearest stretch of it that burns.
static inline float3 barGlow(float3 q, float3 n, constant Uniforms &s) {
    float3 candle = s.wick.xyz+float3(0,0.10,0.06)-q;
    float far = length(candle);
    float3 small = float3(1,0.40,0.08)*(s.wick.w*0.016*sq(saturate(0.3+0.7*dot(n,candle/far)))/(0.012+far*far));
    if (s.barFrom.w <= 0) return small;
    float3 way = s.barTo.xyz-s.barFrom.xyz;
    float clock = s.ember.w, u = clamp(dot(q-s.barFrom.xyz,way)/dot(way,way),0.5-0.5*s.barTo.w,0.5+0.5*s.barTo.w);
    float3 to = s.barFrom.xyz+u*way+float3(0,0.05,0)-q;
    float r = length(to), x = 1.4*(u-0.5);
    float3 dye = mix(float3(1,0.36,0.055),sq(barHue(x,clock)),s.fire.y);
    float flicker = 0.92+0.08*sin(8.3*clock+3*x)*sin(5.1*clock-2*x);
    float near = exp(-sq((x-0.7*s.fire.w)/0.22))*s.fire.z;
    return small+dye*(s.barFrom.w*(0.15+0.85*min(1.7,s.fire.x)+1.4*near)*flicker*sq(saturate(0.28+0.72*dot(n,to/r)))*0.105/(0.028+r*r));
}

// MARK: Paths. The strands follow them and the coat is lit from them.

// A stave spirals down from the lyre and runs off at the floor.
static inline float3 stave(float u, float line, constant Uniforms &s) {
    float age = s.emblem.w;
    float a = 0.62 - u*2*M_PI_F*1.42;
    float3 r = shell(s)*float3(1.24,1,1.26);
    float y = 0.50 - 0.93*u + 0.035*sin(13*u-4.1*age);
    float3 p = float3(r.x*sin(a),y,r.z*cos(a));
    float twist = 0.55*sin(7.5*u-1.9*age);
    p += (line*0.041)*float3(sin(a)*sin(twist),cos(twist),cos(a)*sin(twist));
    return mix(anchor(s)+float3(0,line*0.03,0),p,ramp(u,0,0.17));
}
static inline float2 staveSpan(float age) { return float2(1.16*ramp(age,1.52,2.42)-0.05,1.16*ramp(age,0.30,1.34)-0.03); }

// Fireflies loop around at their own pace.
static inline float3 firefly(uint i, float age, constant Uniforms &s) {
    float a = hash(i*7u+1u)*6.28, k = hash(i*7u+2u), m = hash(i*7u+3u);
    float w = (i&1u ? 1 : -1)*(0.95+0.75*k);
    float3 r = shell(s)*float3(1.10+0.17*m,1,1.16);
    return float3(r.x*sin(a+w*age),
                  -0.30+0.80*m + 0.13*sin(2.3*age+a*3)+0.05*sin(5.1*age+a),
                  r.z*cos(a+w*age)) + 0.05*float3(sin(4.3*age+a),0,cos(3.7*age+2*a));
}

// Kicks: two hard ones with an answer after each.
constant float4 kicks = float4(0.42,0.90,1.18,1.66);
static inline float kick(float age) {
    float4 t = age-kicks;
    return dot(select(exp(-t*7.0),float4(0),t<0),float4(1,0.62,1,0.62));
}

// The arcs may crackle, but the whole picture never flashes more than three
// times a second. Faster than that can trigger a seizure.
constant float flashes = 2.7;
static inline float strike(float age) {
    float t = fract(age*flashes);
    return (0.62+0.38*hash(uint(age*flashes)+31u))*exp(-3.4*t)*ramp(t,0.0,0.07);
}

// Beams leave the mirror ball through its facets. The same grid falls on the
// wall behind, the floor and the coat.
static inline float4 facets(float3 to, float age) {
    float3 d = normalize(to);
    float2x2 lean = rotate2(0.21), spin = rotate2(0.72*age);
    d.xy = lean*d.xy;
    d.xz = spin*d.xz;
    float lat = asin(clamp(d.y,-1.0,1.0))*7.0;
    float row = floor(lat);
    float n = max(3.0,round(38*cos((row+0.5)/7.0)));
    float lon = (atan2(d.z,d.x)/(2*M_PI_F)+0.5)*n;
    float2 cell = float2(floor(lon),row), at = float2(fract(lon),fract(lat))-0.5;
    uint seed = uint(cell.x+cell.y*61.0+977.0);
    float on = step(0.42,hash(seed));
    float r = length(at*float2(1.0,1.12));
    float dot_ = on*(1-smoothstep(0.17,0.37,r));
    float c = hash(seed+5000u);
    float3 ink = c<0.34 ? float3(1,0.20,0.62) : c<0.6 ? float3(1,0.72,0.24) : c<0.82 ? float3(0.20,0.82,1) : float3(0.63,0.36,1);
    return float4(ink,dot_);
}

// The aura as light. Each root of the coat looks a little way out along its
// normal, so whatever burns there arrives on that side.
static inline float3 glow(float3 q, float3 n, float2 clip, constant Uniforms &s,
                          texture2d<float> back, texture2d<float> front) {
    uint id = uint(s.emblem.x);
    float age = s.emblem.w, wrap = s.aura.x;
    float2 uv = clip*float2(0.5,-0.5)+0.5;
    float2 out = n.xy*float2(0.5,-0.5);
    float side = 1-saturate(n.z);
    float3 near = back.sample(soft,uv+0.20*out,level(5.0)).rgb;
    float3 far = back.sample(soft,uv+0.40*out,level(6.3)).rgb;
    float3 ahead = s.aura.w > 0 ? front.sample(soft,uv+0.06*out,level(5.0)).rgb : 0;
    float3 c = 3.8*near*near*sq(side) + 2.3*far*far*(0.10+side) + 2.4*ahead*ahead;
    // Keep the hue of the genre. Mixed colours turn grey in a coat.
    float3 dye = auraLight[id]*auraLight[id], weight = float3(0.35,0.45,0.20);
    c = mix(c,dye*(dot(c,weight)/dot(dye,weight)),0.35);
    // The miniature is a lamp of its own.
    float3 lamp = anchor(s)-q;
    float d = length(lamp);
    c += dye*(0.62*s.emblem.y*sq(saturate(0.25+0.75*dot(n,lamp)/d))/(0.35+2.6*d*d));
    if (id == pop) {
        float4 f = facets(q-anchor(s)-float3(0,0,0.55),age);
        float3 to = normalize(anchor(s)+float3(0,0,0.55)-q);
        c += f.rgb*f.rgb*(f.w*1.5*wrap*saturate(0.1+1.3*dot(n,to)));
    } else if (id == hipHop) {
        float r = length(clip-crest(s));
        for (int i = 0; i < 4; i++) {
            float t = age-kicks[i];
            if (t<0) continue;
            float w = (r-0.16-1.9*t+0.42*t*t)/0.085;
            c += float3(1,0.13,0.035)*(0.95*exp(-w*w)*exp(-1.3*t)*(0.25+0.75*side)*(i&1 ? 0.6 : 1));
        }
    } else if (id == electronic) {
        c *= 0.55+1.5*strike(age);
        c += float3(0.05,0.35,1)*(0.42*wrap*strike(age)*(0.15+side*side));
    } else if (id == rap) {
        float y = q.y+0.03+0.40*q.z;
        float a = atan2(q.x,q.z);
        float bar = 0.55+0.45*sin(a*9-7*age);
        c += mix(float3(0.62,0.05,1),float3(0.04,0.48,1),0.5+0.5*sin(a+2.2*age))*(0.62*wrap*bar*exp(-sq(y/0.17)));
    }
    return c;
}
}
