#include "../Shapes.h"

// Light, dust and confetti for the dance. Every moment worth it leaves a trace, and
// everything that flies, rolls or glows is worked out from the age of that trace.
//
// Lengths are measured in heights of the picture, y up. A dancer has a space of its
// own on top of that: one unit is about its height, and the floor is at -0.52.
namespace stereo {
namespace effects {
struct Stage {
    float4 view;        // width of the picture, size of a pixel, how dark the room is, clock
    float4 mood;        // genre, beat, how much there may be, how far the floor tilts
    float4 layer;       // 0 behind Juju, 1 in front; is a person there; thickness of a leg; does it fade at the edge
    float4 faces[2];    // centre and reach
    float4 limbs[6];
};

struct Trace {
    float4 time;        // age, how far along, seconds since it ended, strength
    float4 look;        // kind, genre, seed, side
    float4 frame;       // where the dancer's space begins, length of its unit, whose it is
    float4 from, to;    // in the dancer's space
};

enum Kind : uint { takeOff, land, stomp, spin, helicopter, slide, drop, clap, wave, cheer, freeze, pose, rain, hearth };

constant float sole = -0.52;

constant float3 dyes[12][3] = {
    {{1,.84,.56},{1,.46,.66},{.56,.78,1}},
    {{1,.70,.22},{.30,.52,1},{1,.88,.58}},
    {{1,.50,.10},{1,.30,.42},{1,.78,.26}},
    {{.64,.22,1},{1,.26,.76},{.16,.70,1}},
    {{1,.70,.20},{1,.88,.60},{1,.56,.12}},
    {{.18,.80,1},{.46,.24,1},{.70,.94,1}},
    {{1,.56,.10},{1,.40,.05},{1,.82,.34}},
    {{1,.24,.66},{.18,.80,1},{1,.74,.22}},
    {{.30,1,.70},{.62,.48,1},{.76,.90,1}},
    {{1,.52,.50},{1,.76,.48},{1,.90,.80}},
    {{1,.78,.22},{.52,.76,.20},{1,.56,.14}},
    {{1,.72,.06},{1,.24,.10},{.08,.70,.30}}
};
// How the material of a genre flies: drag, speed at which it sinks, flutter, glow.
constant float4 flight[12] = {
    {2.2,0.40,0.10,1},{2.6,0.10,0.10,1},{2.4,1.10,0.00,1},{2.4,1.30,0.00,1},{2.6,0.16,0.08,1},{1.8,1.80,0.00,1},
    {2.2,-.34,0.12,1},{2.0,0.62,0.05,1},{3.0,0.10,0.05,1},{3.0,0.34,0.26,0},{2.6,0.30,0.20,0},{2.2,0.62,0.16,0}
};

constant uint puff = 9, facet = 10, dots = 11, zap = 12, paper = 13, gust = 14;

static float3 dye(uint genre, float r) { return dyes[genre][r < 0.42 ? 0 : (r < 0.74 ? 1 : 2)]; }

static float2 seen(float3 q, constant Trace &t, constant Stage &g) {
    float near = 7.5/(7.5-q.z);
    return t.frame.xy + t.frame.z*near*float2(q.x,q.y-g.mood.w*q.z);
}
static float4 placed(float2 v, float z, constant Stage &g) {
    return float4(v.x/g.view.x*2-1,v.y*2-1,clamp(0.5-z*0.39,0.001,0.96),1);
}

// Light adds to a dark room. In a bright one it has to cover to show at all.
static float4 lay(float4 c, constant Stage &g) { c.a *= mix(1.0,0.42,g.view.z); return c; }

// Faces stay free, whatever flies past them.
static float clear(float2 v, constant Stage &g, float juju) {
    float2 a = (v-g.faces[0].xy)/g.faces[0].zw, b = (v-g.faces[1].xy)/g.faces[1].zw;
    float edge = g.layer.w > 0 ? room(v*2-1) : 1;
    return edge*ramp(length(a),0.95,1.45)*(1-juju*(1-ramp(length(b),0.70,1.30)));
}

// Whether a point behind the person is hidden by a leg or the body.
static float hidden(float2 v, constant Stage &g) {
    if (g.layer.y == 0) return 0;
    float d = 1;
    for (int i = 0; i < 6; i++) {
        float2 a = g.limbs[i].xy, b = g.limbs[i].zw-a, q = v-a;
        float r = i == 0 ? 2.1 : 1;
        d = min(d,length(q-b*saturate(dot(q,b)/max(dot(b,b),1e-6)))-g.layer.z*r);
    }
    return 1-smoothstep(-0.004,0.006,d);
}

// MARK: Bits

struct Bit { float3 at; float2 axis, size; float4 tint; float heat; uint kind; };

struct Flake {
    float4 position [[position]];
    float2 uv, view;
    float4 tint;
    float heat;
    uint kind [[flat]];
    float behind [[flat]];
};

// The material a genre throws about.
static Bit material(uint genre, uint n, float t) {
    float a = hash(n*13u+5u), b = hash(n*13u+6u), c = hash(n*13u+7u);
    Bit m;
    m.at = 0; m.heat = 1;
    m.axis = float2(sin(6.28*a+3*t*(b-0.5)),cos(6.28*a+3*t*(b-0.5)));
    m.tint = float4(dye(genre,b),1);
    m.kind = lamp; m.size = 0.016*(0.6+0.8*c);
    switch (genre) {
        case jazz: m.kind = c > 0.72 ? star : lamp; m.size = m.kind == star ? 0.060*(0.6+0.6*a) : 0.015*(0.6+0.8*a); break;
        case hipHop: m.kind = dots; m.size = 0.030*(0.5+0.9*c); break;
        case rap: m.kind = bar; m.size = float2(0.0125,0.020+0.055*c); m.axis = float2(0.12*(a-0.5),1); break;
        case classical: m.kind = c > 0.45 ? note : lamp; m.size = m.kind == note ? 0.080*(0.75+0.5*a) : 0.013; m.axis = float2(0.35*sin(3*t+6*a),1); break;
        case electronic: m.kind = c > 0.66 ? zap : spark; m.size = m.kind == zap ? float2(0.034,0.085)*(0.7+0.6*a) : float2(0.0065,0.030); break;
        case rock: m.kind = spark; m.size = float2(0.0085,0.019)*(0.6+0.9*c); m.heat = 1.2; break;
        case pop: m.kind = facet; m.size = 0.026*(0.65+0.8*c); m.heat = sin(9*t*(0.6+a)+6.28*b); break;
        case ambient: m.kind = c > 0.5 ? star : lamp; m.size = m.kind == star ? 0.062*(0.5+0.8*a) : 0.011; break;
        case soul: m.kind = feather; m.size = float2(0.034,0.082)*(0.7+0.5*c); m.heat = 0.95; m.axis = normalize(float2(1.1*cos(3.4*t+6.28*a),0.5+0.35*sin(3.4*t+6.28*a))); break;
        case folk: m.kind = c > 0.55 ? lamp : petal; m.size = m.kind == lamp ? float2(0.019) : float2(0.013+0.012*abs(sin(5*t+6*a)),0.030);
                   m.tint.rgb = m.kind == lamp ? dyes[folk][0] : mix(dyes[folk][1],dyes[folk][2],b); m.heat = sin(5*t+6*a); break;
        case percussion: m.kind = petal; m.size = float2(0.012+0.012*abs(sin(8*t+6*a)),0.030)*(0.8+0.5*c); m.heat = sin(8*t+6*a); break;
        default: m.kind = c > 0.5 ? star : lamp; m.size = m.kind == star ? 0.050 : 0.015; break;
    }
    return m;
}

// Where something thrown is by now. Drag slows it, then it sinks at its own pace.
static float3 thrown(float3 from, float3 v, float4 how, float t, float seed) {
    float k = how.x, sink = how.y, e = (1-exp(-k*t))/k;
    float3 p = from+v*e;
    p.y -= sink*(t-e);
    p.x += how.z*sin(4.1*t+6.28*seed)*ramp(t,0.1,0.6);
    return p;
}

// Paper turns as it falls and stays where it lands.
static Bit scrap(uint genre, uint n, float3 from, float3 v, float t, float floor_, float stays) {
    float a = hash(n*17u+1u), b = hash(n*17u+2u), c = hash(n*17u+3u);
    float k = 2.3, sink = 0.52+0.26*b, e = (1-exp(-k*t))/k;
    float rise = (v.y+sink)/k, down = max(0.15,(from.y-floor_+rise)/sink);
    float s = min(t,down), es = (1-exp(-k*s))/k;
    Bit m;
    m.at = from+v*es;
    m.at.y = max(floor_,from.y+(v.y+sink)*e-sink*t);
    m.at.x += 0.075*sin(3.3*s+6.28*a)*ramp(s,0.15,0.7);
    float lying = ramp(t,down-0.10,down+0.05);
    float turn = 6.28*a+s*(5.5+5*c), flip = cos(7.5*s*(0.7+0.6*b)+6.28*c);
    float2 long_ = float2(cos(turn),sin(turn));
    // Flat on the floor it's seen at a slant.
    long_ = normalize(mix(long_,float2(cos(turn),0.34*sin(turn)),lying));
    m.axis = long_;
    m.size = float2(max(0.12,abs(mix(flip,0.42,lying)))*0.021,0.032)*(0.8+0.5*c);
    float3 tint = dyes[genre][n%3u];
    m.tint = float4(tint,ramp(t,0,0.05)*ramp(down+stays+0.5*a-t,0.0,0.45));
    m.heat = mix(flip,0.45,lying);
    m.kind = paper;
    return m;
}

static Bit dust(uint n, float3 at, float grown, float amount) {
    Bit m;
    float a = hash(n*19u+3u);
    m.at = at;
    m.axis = float2(cos(6.28*a),sin(6.28*a));
    m.size = grown;
    m.tint = float4(0.86,0.81,0.75,amount);
    m.heat = a;
    m.kind = puff;
    return m;
}

static Bit piece(uint i, uint n, constant Trace &t, constant Stage &g) {
    uint kind = uint(t.look.x), genre = uint(t.look.y), seed = uint(t.look.z)*977u+i;
    float age = t.time.x, over_ = t.time.z, power = t.time.w, side = t.look.w, clock = g.view.w;
    float a = hash(seed*7u+1u), b = hash(seed*7u+2u), c = hash(seed*7u+3u), d = hash(seed*7u+4u);
    float share = (float(i)+0.5)/float(n), round_ = 6.28318*(share+0.13*a);
    float2 out = float2(cos(round_),sin(round_));
    Bit m;
    m.tint = 0; m.at = 0; m.axis = float2(0,1); m.size = 0.01; m.heat = 1; m.kind = lamp;
    float4 how = flight[genre];
    switch (kind) {
    case takeOff: case land: case stomp: {
        // Every third piece is dust, the rest is what the genre is made of.
        float hard = kind == takeOff ? 0.42*power : power;
        if (i%3u == 0) {
            float speed = (0.7+1.1*b)*(0.5+hard), e = (1-exp(-4.6*age))/4.6;
            float3 p = t.from.xyz+float3(out.x*(0.20+speed*e),0.035+0.16*hard*b*(1-exp(-3*age)),out.y*(0.20+speed*e));
            return dust(seed,p,(0.05+0.18*(1-exp(-2.6*age)))*(0.55+0.7*hard)*(0.7+0.6*c),0.42*hard*ramp(age,0,0.05)*exp(-2.7*age));
        }
        m = material(genre,seed,age);
        float up = kind == stomp ? 0.9+1.0*b : 1.1+1.9*b;
        m.at = thrown(t.from.xyz+float3(0.22*out.x,0.03,0.22*out.y),float3((0.6+1.5*c)*out.x,up,(0.6+1.5*c)*out.y)*(0.45+0.85*hard),how,age,d);
        m.at.y = max(m.at.y,sole+0.01);
        float life = 0.75+0.75*d;
        m.tint.a = hard*ramp(age,0,0.05)*ramp(life-age,0,0.4);
        return m;
    }
    case helicopter: {
        // Air goes down, meets the floor and runs outwards for as long as it flies.
        float rate = 0.9+0.5*b, clock_ = age*rate+a, u = fract(clock_), born = age-u/rate;
        float on = step(0,born)*step(over_,(1-u)/rate*0+u/rate+1e-3)*power;
        uint life = seed+uint(clock_)*131u;
        float turn = 6.28*hash(life*3u+1u);
        out = float2(cos(turn),sin(turn));
        float carried = ramp(t.time.y,0.10,0.36)*(over_ > 0 ? 1 : ramp(1-t.time.y,0.0,0.08));
        if (i%4u == 0) {
            // Streaks of wind beside the body.
            m.kind = gust;
            float x = (0.62+0.42*b)*(out.x < 0 ? -1 : 1);
            m.at = float3(x+0.20*x*u,0.46-0.92*u,0.55*out.y);
            m.axis = normalize(float2(0.22*x,-1));
            m.size = float2(0.0095,0.12+0.08*c);
            m.tint = float4(mix(float3(1),dye(genre,c),0.35),0.62*carried*on*ramp(u,0,0.2)*ramp(1-u,0,0.35));
            return m;
        }
        float r = 0.30+1.35*(1-exp(-2.4*u));
        if (i%4u != 3) return dust(life,float3(r*out.x,sole+0.04+0.10*u*c,r*out.y)+float3(t.to.x,0,0),(0.05+0.17*u)*(0.7+0.6*c),0.34*carried*on*ramp(u,0,0.1)*ramp(1-u,0,0.7));
        // The tip flings some of its material off on the way round.
        m = material(genre,life,age);
        m.at = thrown(t.to.xyz+float3(0.40*out.x,0.10*out.y,0.1),float3(1.5*out.x,0.35+0.5*b,0.7*out.y),how,u/rate,d);
        m.tint.a = carried*on*ramp(u,0,0.08)*ramp(1-u,0,0.45);
        return m;
    }
    case spin: {
        // Shaken out of the coat on the way round.
        float born = 0.62*share, u = age-born;
        float turn = side*6.28*share*1.5+6.28*0.2*a;
        out = float2(sin(turn),cos(turn));
        m = material(genre,seed,age);
        m.at = thrown(float3(0.66*out.x,-0.34+0.72*b,0.62*out.y),float3(1.15*out.x+0.5*side*out.y,0.35+0.7*c,1.15*out.y)*(0.5+0.6*power),how,max(0.0,u),d);
        m.tint.a = step(0,u)*power*ramp(u,0,0.06)*ramp(0.8+0.4*d-u,0,0.4);
        return m;
    }
    case slide: {
        // Left behind along the way, one after the other.
        float born = 0.85*share*max(0.12,age-over_), u = age-born;
        float3 at = mix(t.from.xyz,t.to.xyz,share*0.96);
        if (i%2u == 0) return dust(seed,at+float3(-0.10*side*u,0.03+0.05*u,0.12*(b-0.5)),0.05+0.15*(1-exp(-2.6*u)),0.32*power*step(0,u)*ramp(u,0,0.06)*exp(-2.6*u));
        m = material(genre,seed,age);
        m.at = thrown(at+float3(0,0.02,0.2*(b-0.5)),float3(-side*(0.3+0.6*c),0.5+0.7*d,0),how,max(0.0,u),a);
        m.at.y = max(m.at.y,sole+0.01);
        m.tint.a = 0.9*power*step(0,u)*ramp(u,0,0.06)*ramp(0.75-u,0,0.4);
        return m;
    }
    case drop: {
        // The front lifts everything it passes.
        float r = 0.35+2.3*b, u = age-(r-0.3)/2.5;
        m = material(genre,seed,age);
        m.at = thrown(float3(r*out.x,sole+0.02,0.8*r*out.y),float3(0.25*out.x,1.0+1.1*c,0.2*out.y),how,max(0.0,u),d);
        m.tint.a = power*step(0,u)*ramp(u,0,0.08)*ramp(0.95-u,0,0.5);
        return m;
    }
    case clap: {
        float turn = 6.28*share+0.5*a;
        out = float2(cos(turn),sin(turn));
        if (i == 0) {
            // The pop itself.
            m.kind = star;
            m.at = t.from.xyz+float3(0,0,0.08);
            m.size = 0.34*(0.6+0.4*power)*ramp(age,-0.03,0.04);
            m.tint = float4(mix(dyes[genre][0],float3(1),0.45),t.from.w*ramp(0.22-age,0,0.18));
            return m;
        }
        if (i%2u == 0) {
            m.kind = spark;
            m.tint = float4(dye(genre,c),1);
            m.axis = out;
            float e = (1-exp(-9*age))/9;
            m.at = t.from.xyz+float3(out*(0.05+(1.9+1.4*b)*e),0.05);
            m.size = float2(0.0075,0.042*(1-0.7*ramp(age,0.05,0.3)));
            m.tint.a = power*ramp(0.34-age,0,0.2);
            return m;
        }
        m = material(genre,seed,age);
        m.at = thrown(t.from.xyz,float3(out*(1.0+1.3*b),0.3),how,age,d);
        m.tint.a = power*ramp(age,0,0.04)*ramp(0.62-age,0,0.35);
        return m;
    }
    case wave: {
        float rate = 1.4+0.6*b, clock_ = age*rate+a, u = fract(clock_), born = age-u/rate;
        uint life = seed+uint(clock_)*131u;
        m = material(genre,life,age);
        m.at = thrown(t.to.xyz+0.12*float3(hash(life)-0.5,hash(life+1u)-0.5,0),float3(0.9*(hash(life+2u)-0.5),0.45,0.1),how,u/rate,d);
        m.tint.a = 0.85*power*step(0,born)*step(over_,u/rate+1e-3)*ramp(u,0,0.12)*ramp(1-u,0,0.5);
        return m;
    }
    case cheer: {
        // Out of both sides, up and over.
        float x = i&1u ? 1 : -1, wait = 0.10*b;
        float3 v = float3(x*(0.35+1.5*c),2.5+1.9*a,1.5*(d-0.45))*(0.72+0.42*power);
        if (i%4u == 3) {
            m = material(genre,seed,age);
            m.at = thrown(float3(0.50*x,0.10,0),v*0.9,how,max(0.0,age-wait),d);
            m.tint.a = step(wait,age)*ramp(1.5+0.6*b-age,0,0.5);
            return m;
        }
        m = scrap(genre,seed,float3(0.50*x,0.10,0),v,max(0.0,age-wait),sole+0.004,0.7);
        m.tint.a *= step(wait,age);
        return m;
    }
    case freeze: {
        // Shaken off in the last movement, and there it hangs.
        float turn = 6.28*hash(seed+9u), up = -0.42+1.05*b, e = 1-exp(-9*age);
        m = material(genre,seed,age);
        m.at = float3((0.62+0.62*c*e)*sin(turn),up*(0.6+0.4*e)+0.02*sin(clock*1.3+6*a),(0.50+0.35*c*e)*cos(turn));
        if (over_ > 0) m.at.y -= 0.9*over_*over_*(how.y > 0 ? 1 : -0.4);
        m.size *= 1.25;
        m.tint.a = power*ramp(age,0,0.12)*ramp(0.8-over_,0,0.5);
        return m;
    }
    case pose: {
        float at = 0.09*float(i%6u), u = age-at;
        m.kind = star;
        float turn = 6.28*share+0.7*a;
        m.at = float3(0.68*sin(turn),0.05+0.50*cos(turn),0.35);
        m.size = 0.10*(0.6+0.7*b)*sin(3.14159*saturate(u/0.42));
        m.tint = float4(mix(dye(genre,b),float3(1),0.35),power*step(0,u)*step(u,0.42));
        return m;
    }
    case rain: {
        // Over the whole picture, from above the top of it. This one lives in the picture's own space.
        float wait = 1.15*b, u = max(0.0,age-wait);
        float x = g.view.x*(-0.04+1.08*share+0.05*(a-0.5));
        m = scrap(genre,seed,float3((x-t.frame.x)/t.frame.z,(1.04-t.frame.y)/t.frame.z,0),float3(0.5*(c-0.5),-0.6-0.8*d,0),u*2.1,sole-0.30*a+0.26*(d-0.3),0.9);
        m.size *= 0.80+0.75*a;
        m.tint.a *= step(wait,age);
        return m;
    }
    default: {
        // What rises from warm ground.
        float rate = 0.42+0.35*b, clock_ = clock*rate+a*3, u = fract(clock_);
        uint life = seed+uint(clock_)*131u;
        float turn = 6.28*hash(life*3u+1u), r = 0.42+0.52*sqrt(hash(life*3u+2u));
        m = material(genre,life,clock);
        float rise = how.y < 0 ? 1.0 : 0.62;
        m.at = float3(r*sin(turn)+0.06*sin(3*clock+6*a),sole+0.02+rise*u*(0.45+0.6*c),0.75*r*cos(turn));
        // The hotter it gets, the more of them dare to come out.
        m.tint.a = ramp(power,0.30+0.45*share,0.55+0.45*share)*ramp(u,0,0.15)*ramp(1-u,0,0.45);
        m.size *= 0.9;
        return m;
    }
    }
}

vertex Flake bitVertex(uint v [[vertex_id]], uint i [[instance_id]], constant Stage &g [[buffer(0)]],
                       constant Trace &t [[buffer(1)]], constant uint &n [[buffer(2)]]) {
    Bit m = piece(i,n,t,g);
    bool theirs = t.frame.w == 1, front = !theirs && (m.at.z >= 0 || uint(t.look.x) == rain);
    if (m.tint.a < 0.004 || front != (g.layer.x == 1)) return {float4(0,0,2,1),0,0,0,0,0,0};
    float2 corner = float2(v&1,v>>1)*2-1;
    float pad = m.kind == bar || m.kind == note || m.kind == feather || m.kind == petal ? 1.35
              : (m.kind == puff || m.kind == paper || m.kind == gust ? 1.0 : (m.kind == facet || m.kind == dots ? 2.0 : 3.2));
    float unit = t.frame.z*7.5/(7.5-m.at.z);
    // Nothing gets thinner than a pixel. It fades instead of flickering.
    float2 size = m.size*unit, thin = max(size,0.75*g.view.y);
    m.tint.a *= min(1.0,size.x*size.y/(thin.x*thin.y));
    float2 reach = m.kind == bar ? thin+0.030*unit : thin*pad, axis = normalize(m.axis);
    float2 at = seen(m.at,t,g)+float2(axis.y,-axis.x)*(corner.x*reach.x)+axis*(corner.y*reach.y);
    float2 uv = m.kind == bar ? corner*reach/(0.0115*unit) : corner*pad;
    if (m.kind == bar) m.heat = m.size.y/0.0115;
    return {placed(at,m.at.z,g),uv,at,m.tint,m.heat,m.kind,float(theirs && m.at.z < 0)};
}

fragment float4 bitColour(Flake a [[stage_in]], constant Stage &g [[buffer(0)]], texture2d<float> noise [[texture(0)]]) {
    float2 p = a.uv;
    float d = length(p), night = g.view.z;
    a.tint.a *= clear(a.view,g,0.85);
    if (a.behind > 0) a.tint.a *= 1-hidden(a.view,g);
    if (a.kind == puff) {
        // A small cloud, lit from above and torn by the noise.
        float2 w = noise.sample(tiles,p*0.16+a.heat*7+float2(0,-0.03*g.view.w)).rg;
        float body = ramp(1.02-d-0.75*(w.x-0.38),0.0,0.62);
        float3 c = a.tint.rgb*(0.70+0.24*p.y*0.5+0.22*w.y)*mix(1.0,0.62,night);
        return ink(c,body*a.tint.a);
    }
    if (a.kind == facet) {
        // A small mirror. It flashes when it turns the right way.
        float2 q = abs(p);
        float side = max(q.x,q.y), aa = fwidth(side), body = 1-smoothstep(1-aa,1+aa,side);
        float glint = pow(saturate(a.heat),6.0);
        float3 c = mix(a.tint.rgb*(0.72+0.30*a.heat),float3(1,0.98,0.95),0.85*glint);
        float halo = exp(-1.9*d)*glint*0.8*ramp(2.0,d,d+0.7);
        return ink(mix(a.tint.rgb,c,body),(body*(0.72+0.28*abs(a.heat))+halo)*a.tint.a);
    }
    if (a.kind == dots) {
        float aa = 1.3*fwidth(d), body = 1-smoothstep(1-aa,1+aa,d);
        return lay(ink(mix(a.tint.rgb,float3(1,0.92,0.66),0.35*body*(1-d)),(0.96*body+0.30*exp(-2.1*max(0.0,d-1))*ramp(2.0,d,d+0.8)*(1-body))*a.tint.a),g);
    }
    if (a.kind == zap) {
        // A tiny bolt.
        float y = p.y*0.5, kink = abs(fract(y*1.7+0.25)-0.5)*1.5-0.375;
        float e = abs(p.x-kink), taper = ramp(1-abs(p.y),0.0,0.5);
        float core = 1-smoothstep(0.10,0.24,e);
        return lay(ink(mix(a.tint.rgb,float3(0.95,0.99,1),0.85*core),(core+0.6*exp(-3.0*e))*taper*a.tint.a),g);
    }
    if (a.kind == paper) {
        float2 q = abs(p), aa = max(fwidth(p),0.02);
        float body = (1-smoothstep(1-aa.x,1.0,q.x))*(1-smoothstep(1-aa.y,1.0,q.y));
        float3 c = a.tint.rgb*(0.82+0.24*a.heat)+0.34*pow(saturate(a.heat),9.0);
        return ink(c*mix(1.0,0.90,night),body*a.tint.a);
    }
    if (a.kind == gust) {
        float body = exp(-3.2*p.x*p.x)*ramp(1-abs(p.y),0.0,0.6);
        return lay(ink(a.tint.rgb,body*a.tint.a),g);
    }
    return lay(shape(a.kind,p,a.tint,a.heat,night,g.view.w),g);
}

// MARK: Floor

struct Ground { float4 position [[position]]; float2 floor_, view; };

vertex Ground groundVertex(uint v [[vertex_id]], constant Stage &g [[buffer(0)]], constant Trace &t [[buffer(1)]]) {
    uint kind = uint(t.look.x);
    float wide = kind == drop ? 3.6 : (kind == hearth ? 1.55 : 2.5);
    float2 centre = kind == slide ? 0.5*(t.from.xz+t.to.xz) : (kind == hearth || kind == spin ? float2(t.to.x,0) : t.from.xz);
    float2 q = centre+(float2(v&1,v>>1)*2-1)*wide;
    float2 at = t.frame.xy+t.frame.z*float2(q.x,sole-0.026-g.mood.w*q.y);
    return {placed(at,-1.1,g),q,at};
}

// One line of a ring in the hand of its genre. `d` counts line widths from its front.
static float2 stroke(uint genre, float d, float turn, float r, float clock, float seed, texture2d<float> noise) {
    float around = turn/6.28318;
    float n = noise.sample(tiles,float2(around*3+seed*0.37,0.31+0.12*clock),level(1)).r-0.5;
    float line = exp(-d*d), tail = d < 0 ? exp(0.52*d) : exp(-3*d*d);
    switch (genre) {
        case jazz: d += 2.0*n; return float2(exp(-0.6*d*d)*(0.55+0.9*(n+0.5)),0.55*tail);
        case hipHop: {
            // Speaker mesh on the floor.
            float2 q = r*float2(cos(turn),sin(turn))*15;
            q.x += 0.5*fmod(abs(floor(q.y)),2.0);
            float e = length(fract(q)-0.5), size = 0.52*sqrt(saturate(exp(-0.32*d*d)));
            return float2(0.95*(1-smoothstep(size-0.10,size+0.06,e)),0.16*tail);
        }
        case rap: {
            float k = around*64, e = abs(fract(k)-0.5)*2, tall = 1.2+2.4*hash(uint(floor(k)+64)+uint(seed));
            return float2((1-smoothstep(0.42,0.62,e))*(1-smoothstep(tall-0.3,tall+0.3,abs(d))),0.30*tail);
        }
        case classical: { float e = d*0.62, band = exp(-0.55*e*e); return float2(band*(0.50+0.50*exp(-sq((fract(e+0.5)-0.5)/0.16))),0.26*tail); }
        case electronic: {
            float jag = (noise.sample(tiles,float2(around*9+seed*0.7,0.35*clock),level(0)).a-0.5)*5;
            return float2(0.80*exp(-sq((d-jag)*0.8))+0.35*exp(-sq((d+0.7*jag)*1.1)),0.55*tail);
        }
        case rock: { float e = d+3.4*n; return float2(e < 0 ? exp(0.62*e) : exp(-2.2*e*e),0.50*tail); }
        case pop: {
            float2 q = float2(around*46,d*0.62+0.5), f = abs(fract(q)-0.5)*2;
            float on = step(0.36,hash(uint(floor(q.x)+64)*7u+uint(floor(q.y)+8)*131u+uint(seed)));
            return float2(on*(1-smoothstep(0.66,0.82,max(f.x,f.y)))*step(abs(d),2.4),0.32*tail);
        }
        case soul: { float e = d+0.9*abs(sin(turn*8)); return float2(exp(-0.8*e*e),0.60*tail); }
        case folk: { float e = abs(fract(around*30+0.18*d)-0.5)*2; return float2(exp(-0.5*d*d)*(1-smoothstep(0.45,0.75,e)),0.36*tail); }
        case percussion: { float e = d+1.5*(abs(fract(around*22)-0.5)*2-0.5); return float2(exp(-1.4*e*e),0.40*tail); }
        default: return float2(line,0.45*tail);
    }
}

// Ground that has been danced warm. It starts as a glow, and at full heat the genre
// draws on the floor: embers, tiles of light, ripples, a web of charge.
static float4 warm(uint genre, float2 q, float heat, float beat, float clock, texture2d<float> noise) {
    float r = length(q), turn = atan2(q.x,q.y), around = turn/6.28318;
    float glow = ramp(heat,0.05,0.36), real = ramp(heat,0.42,0.95);
    float edge = ramp(1.42-r,0.0,0.75);
    float n = noise.sample(tiles,q*0.42+float2(0.03*clock,-0.02*clock)).r;
    float pulse = 0.82+0.18*cos(6.28318*beat);
    float3 a = dyes[genre][0], b = dyes[genre][1], c = dyes[genre][2];
    float4 base = ink(a,(0.12+0.24*glow)*glow*exp(-1.5*r*r)*(0.75+0.5*n)*pulse);
    float mark = 0;
    float3 tint = a;
    switch (genre) {
        case jazz: {
            float2 w = noise.sample(tiles,q*0.30+0.05*clock).gr-0.5;
            float s = noise.sample(tiles,float2(around+0.30*log(r+0.2)+0.05*clock,r*0.8)+0.25*w,level(1)).g;
            mark = 0.80*ramp(s,0.46,0.86); tint = mix(b,c,ramp(s,0.62,0.95)); break;
        }
        case hipHop: {
            float2 g = q*13; g.x += 0.5*fmod(abs(floor(g.y)),2.0);
            float wave = 0.5+0.5*cos(6.28318*(r*1.15-beat)), size = 0.46*sqrt(wave)*edge;
            mark = 1-smoothstep(size-0.10,size+0.05,length(fract(g)-0.5)); tint = mix(b,a,edge); break;
        }
        case rap: {
            float k = around*40, tall = 0.18+0.26*abs(sin(floor(k)*2.4+5*clock)*sin(floor(k)*0.7+2.1*clock));
            mark = (1-smoothstep(0.40,0.60,abs(fract(k)-0.5)*2))*(1-smoothstep(tall-0.03,tall+0.02,abs(r-0.98)));
            tint = mix(a,mix(b,c,step(0.5,fract(around*2+0.1*clock))),0.5+0.5*sin(turn+clock)); break;
        }
        case classical: {
            float twist = r-0.96-0.07*sin(3*turn-0.7*clock), e = twist*13;
            mark = exp(-0.16*e*e)*(0.30+0.70*exp(-sq((fract(e+0.5)-0.5)/0.13))*step(abs(e),2.5)); tint = mix(a,b,0.5+0.5*sin(2*turn+2*clock)); break;
        }
        case electronic: {
            // A few long arcs that creep over the floor, each with a glow of its own.
            float2 w = noise.sample(tiles,q*0.55+float2(0.07*clock,-0.05*clock)).gr-0.5;
            float2 at = q*0.17+0.050*w+float2(0.013*clock,0.008*clock);
            float one = abs(noise.sample(tiles,at).g-0.5), two = abs(noise.sample(tiles,at*1.3+0.37-0.016*clock).g-0.5);
            float line = exp(-sq(one/0.0105))+0.7*exp(-sq(two/0.0090)), haze = exp(-one/0.055)+0.7*exp(-two/0.045);
            mark = (0.80*line+0.42*haze)*(0.84+0.16*sin(2.6*clock+9*n)); tint = mix(mix(a,b,n),float3(0.93,0.99,1),saturate(line)); break;
        }
        case rock: {
            // Cracks in the floor with a fire below.
            float2 w = noise.sample(tiles,q*0.20).gr-0.5;
            float crack = abs(noise.sample(tiles,q*0.34+0.30*w).g-0.5), breath = 0.82+0.18*sin(1.6*clock+9*n);
            float seam = exp(-sq(crack/0.030)), heat_ = exp(-crack/0.075);
            mark = breath*(0.85*seam+0.50*heat_); tint = mix(b,c,ramp(seam*breath,0.45,1.0)); break;
        }
        case pop: {
            // A dance floor. The tiles change on the bar, softly.
            float2 g = q*2.9, f = abs(fract(g)-0.5)*2; uint cell = uint(floor(g.x)+16)*37u+uint(floor(g.y)+16)*101u;
            float bar_ = beat/4, k = ramp(fract(bar_),0.0,0.22);
            uint now = uint(bar_);
            float x = mix(hash(cell+(now-1u)*977u),hash(cell+now*977u),k);
            mark = 0.82*(1-smoothstep(0.80,0.92,max(f.x,f.y)))*ramp(x,0.35,0.75); tint = mix(a,mix(b,c,step(0.5,hash(cell+9u))),step(0.34,hash(cell+3u))); break;
        }
        case ambient: {
            float2 w = noise.sample(tiles,q*0.24+0.03*clock).gr-0.5;
            float s = 0.5+0.5*sin(9*r-1.6*clock+7*w.x);
            mark = 0.62*pow(s,3.0); tint = mix(a,b,0.5+0.5*sin(turn+3*w.y+0.4*clock)); break;
        }
        case soul: {
            float leaf_ = abs(sin(turn*6+0.18*clock)), e = r-(0.62+0.42*leaf_);
            mark = 0.55*exp(-sq(e/0.10))+0.34*ramp(-e,0.0,0.5)*exp(-1.5*r); tint = mix(b,a,r); break;
        }
        case folk: {
            float s = noise.sample(tiles,q*0.75+0.02*clock).a;
            mark = 0.55*ramp(s,0.62,0.86)*exp(-0.6*r); tint = mix(b,a,n); break;
        }
        case percussion: {
            float k = around*16+0.10*clock, e = abs(fract(k)-0.5)*2, reach_ = 1.16+0.10*pulse;
            float w = 0.74*ramp(reach_-r,0.0,0.72);
            mark = 0.86*(1-smoothstep(w-0.10,w+0.04,e))*ramp(r,0.42,0.56); int which = (int(floor(k))+64)%4; tint = which%2 == 0 ? a : (which == 1 ? b : c); break;
        }
        default: mark = 0.5*exp(-sq((r-0.85)/0.09)); break;
    }
    return over(ink(tint,mark*real*edge*(0.65+0.35*pulse)),base);
}

fragment float4 groundColour(Ground a [[stage_in]], constant Stage &g [[buffer(0)]], constant Trace &t [[buffer(1)]],
                             texture2d<float> noise [[texture(0)]]) {
    uint kind = uint(t.look.x), genre = uint(t.look.y);
    float age = t.time.x, over_ = t.time.z, power = t.time.w, clock = g.view.w, seed = t.look.z;
    float2 q = a.floor_-(kind == hearth || kind == spin ? float2(t.to.x,0) : t.from.xz);
    float r = length(q), turn = atan2(q.x,q.y);
    float3 c0 = dyes[genre][0], c1 = dyes[genre][1], c2 = dyes[genre][2];
    float4 c = 0;
    switch (kind) {
    case takeOff: case land: case stomp: case drop: {
        float size, front, fade, w;
        if (kind == drop) { front = 0.30+2.65*(1-exp(-1.35*age))+0.35*age; w = 0.105+0.05*age; fade = exp(-1.15*age); }
        else {
            size = kind == stomp ? 0.75+0.60*power : 0.85+1.0*power;
            front = 0.26+size*(1-exp(-(kind == stomp ? 5.2 : 3.6)*age)); w = 0.050+0.045*power*exp(-2*age); fade = exp(-(kind == stomp ? 3.4 : 2.5)*age);
        }
        if (kind == takeOff) { fade *= 0.45; }
        float2 s = stroke(genre,(r-front)/w,turn,r,clock,seed,noise);
        float far = ramp(kind == drop ? 3.5 : 2.4,r,r+0.6);
        c = ink(mix(c0,mix(c2,float3(1,0.97,0.90),0.4),saturate(s.x*0.7*fade)),(s.x*0.95+s.y*0.55)*fade*power*t.from.w*ramp(age,0,0.09)*far);
        // Where the foot came down.
        if (kind != drop) c = over(c,ink(c1,0.50*power*t.from.w*ramp(age,0,0.09)*exp(-4.5*age)*exp(-7*r*r)));
        break;
    }
    case helicopter: {
        // The wind draws spirals on its way out.
        float carried = ramp(t.time.y,0.12,0.38)*(over_ > 0 ? exp(-4*over_) : ramp(1-t.time.y,0.0,0.06))*power;
        float arms = 0.5+0.5*sin(3*turn*t.look.w-9*sqrt(r)*1.6+7*clock), n = noise.sample(tiles,q*0.6-float2(0.2*clock)).r;
        c = ink(mix(c0,float3(1),0.25),carried*(0.22+0.78*arms*arms)*(0.25+0.50*n)*ramp(r,0.25,0.55)*ramp(1.75-r,0.0,1.0)*0.95);
        c = over(c,ink(c0,0.34*carried*exp(-1.9*r*r)));
        break;
    }
    case slide: {
        float2 u = t.from.xz, v = t.to.xz-u, p = a.floor_-u;
        float along = saturate(dot(p,v)/max(dot(v,v),1e-5)), d = length((p-v*along)*float2(1,1.0));
        float w = 0.085*(0.35+0.65*along), body = exp(-sq(d/w));
        float dash = genre == classical ? exp(-sq((fract(d/w*1.3+0.5)-0.5)/0.18)) : 1;
        c = ink(mix(c1,mix(c0,float3(1),0.35*body),along),power*(body*dash*0.85+0.35*exp(-sq(d/(3*w))))*ramp(along,0.0,0.5)*exp(-2.6*over_)*ramp(age,0,0.08));
        break;
    }
    case spin: {
        float k = ramp(age,0,0.15)*(over_ > 0 ? exp(-3.5*over_) : 1)*power;
        // Two arcs run after each other, bright at the front.
        float behind = fract((1.35*6.28318*ramp(age,0.0,0.62)*t.look.w-turn)*t.look.w/3.14159);
        c = ink(mix(c0,float3(1),0.4*exp(-6*behind)),k*(0.85*exp(-sq((r-0.70)/(0.052*(1-0.6*behind))))*exp(-2.2*behind)*ramp(behind,0.0,0.03)+0.24*exp(-2.2*r*r)));
        break;
    }
    case hearth: c = warm(genre,q,power,g.mood.y,clock,noise); break;
    default: return 0;
    }
    c *= clear(a.view,g,0);
    // The person stands on this floor, so their legs are in front of what's behind them.
    c *= 1-hidden(a.view,g)*(t.frame.w == 1 ? 1.0 : step(sole*t.frame.z+t.frame.y,a.view.y));
    c = lay(c*g.mood.z,g);
    c += dither(a.position.xy)/255*ramp(c.a,0,0.02);
    return saturate(c);
}

// Flames, haze or curtains that stand up from hot ground. Behind the dancer they
// may be tall, in front they stay below the knees.
struct Wall { float4 position [[position]]; float2 q, view; };

vertex Wall riseVertex(uint v [[vertex_id]], constant Stage &g [[buffer(0)]], constant Trace &t [[buffer(1)]]) {
    bool front = t.look.w < 0;
    float2 q = float2((float(v&1)*2-1)*1.45+t.to.x,mix(-0.95,front ? -0.05 : 0.55,float(v>>1)));
    float2 at = t.frame.xy+t.frame.z*q;
    return {placed(at,front ? 1.0 : -1.05,g),float2(q.x-t.to.x,q.y),at};
}

fragment float4 riseColour(Wall a [[stage_in]], constant Stage &g [[buffer(0)]], constant Trace &t [[buffer(1)]],
                           texture2d<float> noise [[texture(0)]]) {
    uint genre = uint(t.look.y);
    bool front = t.look.w < 0;
    float heat = ramp(t.time.w,0.50,1.0), clock = g.view.w;
    float2 q = a.q;
    float x = q.x/0.98, bow = sqrt(max(0.0,1-x*x)), foot = sole-0.026+(front ? -1.0 : 1.0)*0.98*0.80*g.mood.w*bow;
    float edge = ramp(1.06-abs(x),0.0,0.35), up = q.y-foot;
    float3 c0 = dyes[genre][0], c1 = dyes[genre][1];
    float4 c = 0;
    if (genre == rock) {
        float tall = (front ? 0.13+0.12*x*x : 0.36+0.16*x*x)*heat*edge;
        float size = front ? 1.9 : 1.25;
        float f = blaze(noise,float2(q.x*size+(front ? 9 : 2),up*size),tall*size,front ? 0.17 : 0.61,clock*(front ? 0.38 : 0.34));
        c = flame(f*(front ? 0.95 : 0.80),0.92*ramp(heat,0.0,0.3),ramp(-up,-0.11,0.03));
        // Amber, because large red light mustn't flicker. A steady glow below calms the rest.
        c.g = max(c.g,0.53*c.r);
        c = over(c,ink(float3(1,0.54,0.12),0.72*heat*edge*exp(-sq(max(0.0,up)/(front ? 0.10 : 0.20)))*ramp(up,-0.05,0.02)));
    } else if (genre == ambient && !front) {
        float fold = noise.sample(tiles,float2(q.x*0.30+0.03*clock,0.2)).g-0.5;
        float rays = noise.sample(tiles,float2((q.x+0.8*fold)*1.5+0.02*clock,0.4)).a;
        float y = up-0.10*fold;
        c = ink(mix(c0,c1,ramp(y,0.05,0.5)),0.62*heat*edge*(0.2+pow(rays,1.6))*ramp(y,-0.02,0.05)*exp(-max(0.0,y)*3.4));
    } else if (genre == jazz) {
        float s = noise.sample(tiles,float2(q.x*0.45+0.05*clock,up*0.55-0.10*clock)).g, s2 = noise.sample(tiles,float2(q.x*0.9-0.04*clock,up*1.1-0.16*clock)+0.3*s).r;
        c = ink(mix(c1,float3(0.72,0.84,1),s2),(front ? 0.42 : 0.60)*heat*edge*ramp(0.6*s+0.5*s2,0.45,0.95)*ramp(up,-0.10,0.06)*exp(-max(0.0,up)*(front ? 6.0 : 3.2)));
    } else if (genre == electronic) {
        // Short arcs jump from the floor. The thin lines may crackle, they're small.
        float cell = floor(clock*2.6), k = floor(q.x*5+16), jag = (noise.sample(tiles,float2(up*1.4+cell*0.31,k*0.17),level(0)).a-0.5)*0.17;
        float on = step(0.72,hash(uint(k)*31u+uint(cell)*977u+(front ? 5u : 0u))), tall = (front ? 0.14 : 0.42)*(0.5+0.5*hash(uint(k)+uint(cell)*7u));
        float d = abs((fract(q.x*5+16)-0.5)/5-jag), fade = on*ramp(tall-up,0.0,0.10)*ramp(up,-0.02,0.02)*ramp(fract(clock*2.6),0.0,0.15)*exp(-2.6*fract(clock*2.6))*heat*edge;
        c = ink(mix(c0,float3(0.95,1,1),0.8*exp(-sq(d/0.007))),fade*(exp(-sq(d/0.007))+0.45*exp(-d/0.030)));
    } else {
        c = ink(c0,0.20*heat*edge*ramp(up,-0.06,0.05)*exp(-max(0.0,up)*(front ? 11.0 : 5.0)));
    }
    c *= clear(a.view,g,1)*g.mood.z;
    if (!front) c *= 1-hidden(a.view,g);
    return saturate(lay(c,g));
}

// MARK: Ribbons

struct Silk {
    float4 position [[position]];
    float2 uv, view;     // along from 0 at the head, across from -1 to 1
    float light, width, near;
};

struct Path { float4 look; float4 points[28]; };   // genre, seed, kind; x, y, width, light

static float4 between(constant Path &p, float u) {
    float x = u*27; int i = min(26,int(x)); float f = x-float(i);
    float4 a = p.points[max(0,i-1)], b = p.points[i], c = p.points[i+1], d = p.points[min(27,i+2)];
    return 0.5*(2*b+(c-a)*f+(2*a-5*b+4*c-d)*f*f+(3*b-a-3*c+d)*f*f*f);
}

vertex Silk trailVertex(uint v [[vertex_id]], constant Stage &g [[buffer(0)]], constant Path &p [[buffer(1)]]) {
    float u = float(v>>1)/96, side = (v&1) ? 1 : -1;
    float4 at = between(p,u);
    float2 along = between(p,min(1.0,u+0.022)).xy-between(p,max(0.0,u-0.022)).xy;
    float l = length(along);
    along = l > 1e-5 ? along/l : float2(1,0);
    float2 q = at.xy+float2(-along.y,along.x)*(side*max(0.0,at.z));
    return {placed(q,0.9,g),float2(u,side),q,at.w,at.z,1};
}

// Two ribbons that wind around a turn, then slip off over the head.
vertex Silk windVertex(uint v [[vertex_id]], uint k [[instance_id]], constant Stage &g [[buffer(0)]], constant Trace &t [[buffer(1)]]) {
    float u = float(v>>1)/96, side = (v&1) ? 1 : -1, age = t.time.x, over_ = t.time.z;
    float head = 1.25*ramp(age,0.0,0.62), tail = 1.25*ramp(over_ > 0 ? over_ : 0.0,0.0,0.55);
    float s = mix(head,tail,u), turn = t.look.w*(6.28318*1.35*s)+3.14159*float(k)-0.6;
    float r = (t.frame.w == 1 ? 0.60 : 0.86)+0.05*sin(9*s), y = t.frame.w == 1 ? -0.42+0.62*s : -0.44+0.74*s;
    float3 q = float3(r*sin(turn),y,0.80*r*cos(turn));
    float near = ramp(q.z,-0.03,0.03), twist = 0.35+0.65*abs(cos(turn*0.5+2.2*s+float(k)));
    float w = 0.078*twist*sin(3.14159*pow(saturate(u),0.7))*t.frame.z;
    float2 at = seen(q,t,g)+float2(0,side*w);
    float light = t.time.w*ramp(head-tail,0.02,0.2)*(t.frame.w == 1 ? 1 : (g.layer.x == 1 ? near : 1-near))*(0.62+0.38*near);
    return {placed(at,q.z,g),float2(u,side),at,light,w,near};
}

// The cloth of a genre, seen along `u` from the head and `v` across. `weave` is where
// its pattern lies, which on a wheel isn't the same.
static float4 cloth(uint genre, float u, float v, float weave, float light, float clock, texture2d<float> noise) {
    float3 a = dyes[genre][0], b = dyes[genre][1], c = dyes[genre][2];
    float fade = ramp(u,0.0,0.05)*pow(saturate(1-u),1.25), e = abs(v), core = exp(-sq(v/0.20)), silk = exp(-sq(v/0.52))*ramp(1-e,0.0,0.3);
    switch (genre) {
        case jazz: {
            float n = noise.sample(tiles,float2(weave+0.3*clock,v*0.16+0.3)).g, s = noise.sample(tiles,float2(weave*2+0.4*clock,v*0.3)+0.2*n).r;
            return ink(mix(b,mix(c,float3(1),0.3),ramp(s,0.35,0.8)),fade*light*ramp(1-e,0.0,0.7)*ramp(s*0.7+n*0.5,0.42,0.9));
        }
        case hipHop: {
            float2 q = float2(weave*30,v*2.4); q.x += 0.5*fmod(abs(floor(q.y)),2.0);
            float size = 0.47*sqrt(saturate(fade*light*(1-0.55*e)));
            return ink(mix(a,b,u),(1-smoothstep(size-0.10,size+0.05,length(fract(q)-0.5)))+0.16*silk*fade*light);
        }
        case rap: {
            float tube = exp(-sq((e-0.36)/0.11)), hot = exp(-sq((e-0.36)/0.05));
            return ink(mix(mix(v > 0 ? b : c,a,u),float3(1),0.7*hot),fade*light*(tube+0.30*silk));
        }
        case classical: {
            float s = v*2.6+0.35*sin(9*u-5*clock), line = exp(-sq((fract(s+0.5)-0.5)/0.13))*step(abs(s),2.45);
            return ink(mix(a,b,0.5+0.5*sin(26*u+7*clock)),fade*light*(line+0.16*silk));
        }
        case electronic: {
            float n = noise.sample(tiles,float2(weave*2,0.20*clock),level(0)).a-0.5, m = noise.sample(tiles,float2(weave*3+0.4,0.17*clock),level(0)).a-0.5;
            float d = abs(v-1.5*n*ramp(u,0.0,0.15)), f = abs(v+1.7*m*ramp(u,0.0,0.15));
            float line = exp(-sq(d/0.125))+0.6*exp(-sq(f/0.085));
            return ink(mix(mix(a,b,u),float3(0.94,0.99,1),saturate(0.85*line)),fade*light*(line+0.42*exp(-d/0.26)*ramp(1-e,0,0.4)));
        }
        case rock: {
            float n = noise.sample(tiles,float2(u*1.7+0.9*clock,v*0.22+0.5)).g-0.5, m = noise.sample(tiles,float2(u*4.0+1.6*clock,v*0.40)).r-0.5;
            float heat = (0.95-1.05*u)-0.85*e+1.05*n*(0.3+u)+0.75*m*(0.25+u);
            float4 f = flame(heat*light,1.0,0);
            f.g = max(f.g,0.42*f.r);
            return f;
        }
        case pop: {
            float2 q = float2(weave*34-2*clock,v*2.6), f = abs(fract(q)-0.5)*2; uint cell = uint(floor(q.x)+512)*7u+uint(floor(q.y)+8)*131u;
            float on = step(0.30+0.5*u,hash(cell)), flash = 0.5+0.5*sin(8*clock+6.28*hash(cell+1u)), h = hash(cell+5u);
            float3 t = mix(h < 0.4 ? a : (h < 0.7 ? b : c),float3(1),0.7*pow(flash,5.0));
            return ink(t,fade*light*(on*(1-smoothstep(0.62,0.80,max(f.x,f.y)))*(0.80+0.20*flash)*ramp(1-e,0,0.25)+0.40*silk));
        }
        case ambient: {
            float rays = noise.sample(tiles,float2(u*3.4+0.10*clock,0.3)).a;
            return ink(mix(a,b,0.5+0.5*v),1.7*fade*light*(0.30+1.0*pow(rays,1.5))*ramp(v,-1.0,-0.7)*exp(-1.35*(v+0.8)));
        }
        case folk: return ink(mix(a,b,u),fade*light*(core+0.30*silk*(0.6+0.4*sin(40*u-9*clock))));
        case percussion: {
            float s = (v+0.12*sin(12*u-6*clock))*1.5+1.5; int k = clamp(int(s),0,2);
            float gap = abs(fract(s)-0.5)*2;
            return ink(k == 0 ? c : (k == 1 ? a : b),0.96*fade*light*(1-smoothstep(0.78,0.94,gap))*ramp(1-e,0.0,0.12));
        }
        default: return ink(mix(mix(a,b,u),float3(1,0.96,0.90),0.62*core*(1-u)),fade*light*(0.55*core+0.72*silk));
    }
}

fragment float4 silkColour(Silk a [[stage_in]], constant Stage &g [[buffer(0)]], constant Path &p [[buffer(1)]],
                           texture2d<float> noise [[texture(0)]]) {
    float4 c = cloth(uint(p.look.x),a.uv.x,a.uv.y,a.uv.x,a.light,g.view.w,noise);
    return saturate(lay(c*(clear(a.view,g,0.9)*g.mood.z*ramp(a.width,0.5*g.view.y,2*g.view.y)),g));
}

fragment float4 windColour(Silk a [[stage_in]], constant Stage &g [[buffer(0)]], constant Trace &t [[buffer(1)]],
                           texture2d<float> noise [[texture(0)]]) {
    float4 c = cloth(uint(t.look.y),a.uv.x,a.uv.y,a.uv.x,a.light,g.view.w,noise);
    float covered = t.frame.w == 1 ? (1-a.near)*hidden(a.view,g) : 0;
    return saturate(lay(c*(clear(a.view,g,0.9)*g.mood.z*(1-covered)),g));
}

// The wheel a circling trunk drives. It turns behind Juju in step with the tip.
struct Rotor { float4 position [[position]]; float2 q, view; };

vertex Rotor rotorVertex(uint v [[vertex_id]], constant Stage &g [[buffer(0)]], constant Trace &t [[buffer(1)]]) {
    float2 q = (float2(v&1,v>>1)*2-1)*1.25, at = t.from.xy+q*t.from.zw;
    return {placed(at,-1.0,g),q,at};
}

fragment float4 rotorColour(Rotor a [[stage_in]], constant Stage &g [[buffer(0)]], constant Trace &t [[buffer(1)]],
                            texture2d<float> noise [[texture(0)]]) {
    uint genre = uint(t.look.y);
    float r = length(a.q), turn = atan2(a.q.x,-a.q.y), speed = t.time.w, side = t.look.w, blurred = ramp(speed,0.25,0.85);
    float4 c = 0;
    // The rim licks and frays at its own slow pace, however fast the blades go.
    float2 rag = noise.sample(tiles,float2(turn/6.28318*3-0.10*side*g.view.w,0.30*r-0.22*g.view.w)).rg-0.5;
    float fray = noise.sample(tiles,float2(turn/6.28318*7-0.16*side*g.view.w,0.9*r-0.35*g.view.w)).r-0.5;
    r -= speed*(0.10*rag.y+0.055*fray)*(genre == rock ? 0.85 : (genre == hipHop || genre == classical || genre == pop || genre == percussion ? 0.35 : 1.0));
    // Two blades of the genre's cloth, each trailing behind its tip, with a finer one inside.
    for (int k = 0; k < 3; k++) {
        float behind = fract((t.to.x-turn)*side/6.28318+0.5*float(k)), ring = k < 2 ? 0.96-0.10*behind*(1-blurred) : 0.66;
        float w = t.time.y*(k < 2 ? 0.17 : 0.10)*(1-0.45*behind*(1-blurred)), length_ = mix(0.25,1.0,speed);
        if (behind > length_ || abs(r-ring) > w*1.3) continue;
        float along = behind/length_;
        // Fast blades melt into one ring. A strobe is the last thing anybody needs.
        c = over(c,cloth(genre,mix(along,0.22+0.07*sq(sin(3.14159*along))+0.30*rag.x,blurred),(r-ring)/w,mix(along,turn/6.28318*(k < 2 ? 2.0 : 1.0)-0.06*side*g.view.w,blurred),k < 2 ? 1.15 : 0.75,g.view.w,noise));
    }
    // Air that's being pulled round.
    float streaks = noise.sample(tiles,float2(r*1.1,fract(turn*side/6.28318-t.to.x*side/6.28318)*2),level(1)).r;
    c = over(c,ink(mix(dyes[genre][0],float3(1),0.3),0.26*ramp(r,0.30,0.95)*ramp(1.12-r,0.0,0.2)*(0.35+streaks)));
    float covered = g.layer.y > 0 ? hidden(a.view,g) : 0;
    return saturate(lay(c*(ramp(speed,0.0,0.45)*clear(a.view,g,0)*g.mood.z*(1-covered)),g));
}
}
}
