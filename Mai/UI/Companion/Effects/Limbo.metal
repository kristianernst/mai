#include "../Shapes.h"

// The burning bar of the limbo. A charred pole with embers in its cracks, flames that lag behind
// when it moves, sparks that drip off it, and its light on the floor. What it throws on the coat is in Companion.h.
namespace stereo {
namespace limbo {
constant float half_ = 0.70, thick = 0.021, sole = -0.52;

struct Bar { float3 middle, along; float light, spread, blaze, heat, flare, spot, clock; float3 speed; };
static Bar bar(constant Uniforms &s) {
    float3 way = s.barTo.xyz-s.barFrom.xyz;
    return {0.5*(s.barFrom.xyz+s.barTo.xyz),normalize(way),s.barFrom.w,s.barTo.w,s.fire.x,s.fire.y,s.fire.z,s.fire.w,s.ember.w,s.ember.xyz};
}

// The same camera as Juju's, in a picture that may have more room around it.
static float4 seen(float3 q, constant Uniforms &s, float margin) {
    float4 p = project(q,s);
    p.xy = (p.xy+float2(0,0.6))/margin-float2(0,0.6);
    return p;
}
// Only a spark gets this far. Whatever does is gone before the picture ends.
static float inside(float2 clip) { float2 q = clip*clip; return 1-smoothstep(0.92,1.0,sqrt(sqrt(dot(q,q)))); }

// Heat runs along the bar from its middle to both ends.
static float hotness(float x, constant Uniforms &s) { return ramp(1.75*s.fire.y-1.1*abs(x)/half_,0.0,0.6); }

// MARK: The pole

struct Pole { float4 position [[position]]; float3 n; float2 at; float cap; };

vertex Pole poleVertex(uint i [[vertex_id]], constant Uniforms &s [[buffer(1)]], constant float &margin [[buffer(2)]]) {
    Bar b = bar(s);
    uint tri = i/6, corner = i%6;
    float2 uv = (float2(tri%64,tri/64)+float2(corner == 1 || corner == 3 || corner == 4,corner == 2 || corner == 4 || corner == 5))/float2(64,14);
    // Rounded ends, a knob on each of them, and it grows from the middle.
    float x = uv.x*2-1, side = sign(x), tip = saturate((abs(x)-0.94)/0.06), a = uv.y*2*M_PI_F;
    float knob = ramp(abs(x),0.90,0.935), swell = sqrt(max(0.0,1-tip*tip));
    float r = mix(thick,0.036,knob)*swell*ramp(b.light,0.0,0.4)*mix(0.6,1.0,ramp(b.blaze,0.0,0.35));
    float3 up = normalize(float3(0,1,0)-b.along*b.along.y), out_ = cross(b.along,up), ring = up*cos(a)+out_*sin(a);
    Pole p;
    p.position = seen(b.middle+b.along*(x*half_*b.spread)+ring*r,s,margin);
    p.n = normalize(ring*swell+b.along*(side*tip*1.4));
    p.at = float2(x*half_*b.spread,a);
    p.cap = knob;
    return p;
}

fragment half4 poleColour(Pole a [[stage_in]], constant Uniforms &s [[buffer(1)]], texture2d<float> noise [[texture(0)]]) {
    Bar b = bar(s);
    float3 n = normalize(a.n);
    float key = saturate(0.45+0.55*dot(n,keyLight)), rim = sq(1-saturate(n.z));
    // A branch that's nearly coal, with embers breathing in its cracks.
    float2 uv = float2(a.at.x,a.at.y*0.07);
    float bark = noise.sample(tiles,uv*float2(2.1,2.6)).r, vein = noise.sample(tiles,uv*float2(1.5,1.7)+0.31).g;
    float crack = exp(-sq((vein-0.5)/0.045)), ember = ramp(noise.sample(tiles,uv*float2(0.8,0.9)+0.7).r+0.10*sin(2.1*b.clock+8*a.at.x),0.42,0.72);
    float burns = min(1.0,b.blaze);
    float3 hot = mix(float3(1,0.27,0.025),barHue(a.at.x,b.clock),hotness(a.at.x,s));
    float3 c = float3(0.040,0.028,0.026)*(0.35+1.3*bark)*(0.35+1.3*key)+0.075*pearl*rim;
    c += hot*burns*(1.5*crack*(0.25+0.75*ember)+0.22*ember+0.42*sq(saturate(0.25+0.75*n.y)));
    // Caps in the colour of the headphones.
    float3 accent = s.pads.rgb*s.pads.rgb;
    float3 cap = accent*(0.16+1.2*sq(key))+0.9*peach*pow(saturate(dot(n,normalize(float3(-0.535,0.53,1.12)))),60.0)+0.25*rim*pearl+0.5*hot*min(1.0,b.blaze)*saturate(0.2+0.8*n.y);
    c = mix(c,cap,a.cap);
    // Until it has burned in, it's a line of light.
    float young = 1-ramp(b.blaze,0.0,0.35);
    c = mix(c,float3(2.4,2.0,1.15),young);
    return half4(half3(displayRGB(c)),1);
}

// MARK: The flames

struct Fire { float4 position [[position]]; float2 q, clip; };

// How far up the sheet goes that the fire is painted on.
static float ceiling(float blaze) { return 0.64+0.68*max(0.0,blaze-1); }

vertex Fire fireVertex(uint i [[vertex_id]], constant Uniforms &s [[buffer(1)]], constant float &margin [[buffer(2)]]) {
    Bar b = bar(s);
    // A grid from below the pole to above the tips. It bends when the bar moves, and its far end is smaller.
    uint tri = i/6, corner = i%6;
    float2 uv = (float2(tri%12,tri/12)+float2(corner == 1 || corner == 3 || corner == 4,corner == 2 || corner == 4 || corner == 5))/float2(12,10);
    float x = (uv.x*2-1)*(half_+0.26), y = mix(-0.26,ceiling(b.blaze),uv.y);
    float3 q = b.middle+b.along*x+float3(0,y,0);
    // Fire stays behind. The higher up, the longer it takes.
    float h = saturate(y/(0.34*max(1.0,b.blaze)));
    q -= clamp(b.speed*0.085,-0.22,0.22)*h*(0.35+0.65*h);
    Fire f;
    f.position = seen(q,s,margin);
    // Right behind the front of the pole, so you see what burns.
    f.position.z -= 0.002;
    f.q = float2(x,y);
    f.clip = f.position.xy;
    return f;
}

// A dim skin, a body full of colour and a heart that's nearly white.
static float4 lick(float v, float x, float hot, float clock, float body) {
    float k = saturate(v);
    float4 plain = flame(v,body,0);
    if (hot <= 0) return plain;
    float3 hue = barHue(x+0.12*k,clock), deep = hue*hue*float3(0.80,0.60,0.90);
    float3 c = mix(deep,hue,ramp(k,0.0,0.34));
    c = mix(c,mix(hue,float3(1),0.30),ramp(k,0.34,0.70));
    c = mix(c,float3(1,0.98,0.95),0.85*ramp(k,0.70,1.05));
    // The front of it is white with heat.
    float4 both = mix(plain,ink(c,ramp(v,0.0,0.15)*body),hot);
    return mix(both,float4(1,0.94,0.90,1)*both.a,3.2*hot*(1-hot)*ramp(k,0.0,0.5));
}

fragment half4 fireColour(Fire a [[stage_in]], constant Uniforms &s [[buffer(1)]], texture2d<float> noise [[texture(0)]]) {
    Bar b = bar(s);
    float2 q = a.q;
    float t = b.clock, reach = half_*b.spread, wall = max(0.0,b.blaze-1);
    float x = q.x, hot = hotness(x,s);
    float edge = ramp(reach+0.05-abs(x),0.0,0.16);
    // Taller where the wind takes it, and where somebody came too close.
    float gust = noise.sample(tiles,float2(0.31*x-0.21*t,0.13*t),level(2)).g;
    float close = b.flare*exp(-sq((x-b.spot*half_)/0.17));
    float tall = (0.13+0.15*gust)*min(1.0,b.blaze)*(0.40+0.60*edge)*(1+0.25*hot)+0.16*close+wall*(0.24+0.26*gust)*edge;
    float root = q.y+0.012;
    // Its light in the air. All of it is gone before the sheet ends.
    float d = length(float2(max(0.0,abs(x)-reach),q.y-0.03));
    float3 hue = mix(float3(1,0.52,0.12),barHue(x,t),hot);
    float4 c = ink(hue,(0.34*exp(-d*10.0)+0.15*exp(-d*4.4))*min(1.2,0.25+b.blaze)*sq(ramp(0.25,d,d+0.17))*ramp(b.spread,0.0,0.2));
    if (tall > 0.03) {
        // Small flames are quick and fine, tall ones slower and wider, or they'd only be stretched.
        float fine = pow(1+1.7*wall,-0.78), quick = sqrt(fine);
        float far = blaze(noise,float2(x*2.0+5,root*2.0)*fine,tall*2.5*fine,0.31,t*0.72*quick);
        float mid = blaze(noise,float2(x*2.7,root*2.7)*fine,tall*2.7*fine,0.73,t*0.95*quick);
        float near = blaze(noise,float2(x*3.8+9,(root+0.02)*3.8)*fine,tall*2.4*fine,0.17,t*1.25*quick);
        float low = ramp(root,-0.045,-0.005)*edge;
        // Up there every flame gets thinner and ends in a tip. None of them reaches the end of the sheet.
        float high = ceiling(b.blaze), thin = 1.1*sq(ramp(q.y,0.50*high,high));
        far -= thin; mid -= thin; near -= thin;
        c = over(lick(far*0.62,x,hot,t,0.78*low),c);
        c = over(lick(mid*0.92,x+0.1,hot,t,0.94*low),c);
        c = over(lick(near*0.92,x,hot,t,0.88*low),c);
    }
    // While it's being drawn, the two ends are the brightest thing in the room.
    float young = 1-ramp(b.blaze,0.1,0.8), tip = length(float2(abs(x)-reach,q.y)), line = length(float2(max(0.0,abs(x)-reach),q.y));
    c = over(ink(float3(1,0.50,0.07),young*(0.85*exp(-line*24)+0.30*exp(-line*8))*sq(ramp(0.25,line,line+0.17))),c);
    c = over(ink(float3(1,0.95,0.74),young*exp(-sq(line/0.015))),c);
    float2 cross_ = abs(float2(abs(x)-reach,q.y));
    float flash = exp(-sq(tip/0.034))+0.7*exp(-cross_.y*70-cross_.x*11)+0.6*exp(-cross_.x*70-cross_.y*11);
    c = over(ink(float3(1,0.93,0.66),young*ramp(b.spread,1.0,0.93)*flash),c);
    // The near miss.
    float2 m = float2(x-b.spot*half_,q.y);
    float star = exp(-length(m)*13)+0.9*exp(-abs(m.y)*60-abs(m.x)*5.5)+0.7*exp(-abs(m.x)*60-abs(m.y)*6.5);
    c = over(ink(float3(1,0.97,0.84),b.flare*star),c);
    return half4(c*(b.light*inside(a.clip)));
}

// MARK: Sparks

struct Spark { float4 position [[position]]; float2 uv; float3 colour [[flat]]; float light [[flat]]; };
constant uint dripping = 40, bursting = 50;

// Some drip off the bar, some fly where it was nearly touched, and at the end it's a waterfall.
vertex Spark sparkVertex(uint i [[vertex_id]], uint k [[instance_id]], constant Uniforms &s [[buffer(1)]], constant float &margin [[buffer(2)]]) {
    Bar b = bar(s);
    bool burst = k >= dripping && k < dripping+bursting, falls = k >= dripping+bursting;
    float life = (burst ? 0.30 : 0.55)+(burst ? 0.38 : 0.60)*hash(k*11u+3u), turn = b.clock/life+hash(k*17u+5u);
    uint seed = k*7919u+uint(turn)*104729u;
    float age = fract(turn)*life, u = fract(turn), young = 1-ramp(b.spread,0.6,1.0);
    float x = burst ? b.spot*half_+0.03*(hash(seed)-0.5) : (hash(seed)*2-1)*half_*b.spread;
    // While the line is being drawn they come off its two ends.
    if (young > hash(seed+6u) && !burst) x = half_*b.spread*(k&1u ? 1 : -1);
    bool rises = !burst && !falls && hash(seed+9u) < 0.45;
    float a = 2*M_PI_F*hash(seed+1u);
    float3 v = burst ? float3(cos(a)*2.1,0.65+1.35*sin(a),0.5)*(0.30+0.70*hash(seed+2u)) : float3(0.35*(hash(seed+1u)-0.5),rises ? 0.30+0.35*hash(seed+2u) : 0.10*hash(seed+2u),0.30*(hash(seed+3u)-0.5));
    // The waterfall opens towards the floor.
    if (falls) v = float3(0.30*x/half_+0.16*(hash(seed+1u)-0.5),0.25*hash(seed+2u),0.20*(hash(seed+3u)-0.5));
    float fall = rises ? -0.10 : burst ? 3.4 : 1.7;
    // It leaves from where the bar was then.
    float3 q = b.middle-clamp(b.speed,-1.6,1.6)*age*0.85+b.along*x+v*age;
    q.y -= 0.5*fall*age*age;
    q.x += rises ? 0.035*sin(9*age+a) : 0;
    float3 going = v; going.y -= fall*age;
    // Once off the floor, not as high again.
    if (q.y < sole+0.008) { q.y = sole+0.008+0.35*(sole+0.008-q.y); going.y *= -0.35; }
    float2 way = going.xy; float fast = length(way); way = fast > 1e-4 ? way/fast : float2(0,1);
    float2 corner = float2(i&1,i>>1)*2-1;
    float wide = (0.0046+0.0042*hash(seed+4u))*(burst || falls ? 1.45 : 1.0), long_ = wide*(1+min(9.0,fast*(burst || falls ? 5.0 : 3.2)));
    float2 side = float2(way.y,-way.x);
    Spark p;
    p.position = seen(q,s,margin);
    p.position.xy += (side*(corner.x*wide*2.6)+way*(corner.y*(long_+wide*1.6)))*scale(s)/margin;
    p.position.z -= 0.014;
    p.uv = corner*float2(2.6,1+1.6*wide/long_);
    float hot = mix(1.0,1-u,0.6);
    float3 plain = mix(float3(1,0.36,0.04),float3(1,0.86,0.44),hot);
    p.colour = mix(plain,mix(barHue(x+0.6*(hash(seed+5u)-0.5),b.clock),float3(1,0.95,0.85),0.35*hot),hotness(x,s)*(burst ? 0.55 : 0.80));
    p.light = b.light*ramp(u,0.0,0.05)*(1-sq(u))*(burst ? saturate(1.7*b.flare) : falls ? ramp(b.blaze,1.0,1.3) : max(ramp(b.blaze,0.3,0.9),ramp(young,0.0,0.3)));

    p.light *= inside(p.position.xy);
    if (p.light < 0.01) p.position = float4(0,0,2,1);
    return p;
}

fragment half4 sparkColour(Spark a [[stage_in]]) {
    // Bright in front, and a tail that cools.
    float tail = saturate(0.5+0.5*a.uv.y), wide = max(0.12,0.75*tail);
    float d = length(float2(a.uv.x/wide,1.5*max(0.0,abs(a.uv.y)-0.62))), core = (1-smoothstep(0.45,1.0,d))*(0.25+0.75*tail);
    float haze = 0.34*exp(-1.3*length(float2(a.uv.x,1.6*max(0.0,abs(a.uv.y)-0.4))))*tail*ramp(2.6,abs(a.uv.x),abs(a.uv.x)+1.0);
    return half4(ink(mix(a.colour,float3(1,0.97,0.84),0.85*core*tail*tail),a.light*(core+haze)));
}

// MARK: The candle

// One flame stayed on Juju's head. Later it's a thread of smoke.
struct Candle { float4 position [[position]]; float2 q; };

vertex Candle candleVertex(uint i [[vertex_id]], constant Uniforms &s [[buffer(1)]], constant float &margin [[buffer(2)]]) {
    float2 q = float2(float(i&1)*2-1,i>>1)*float2(0.15,0.62)-float2(0,0.06);
    Candle c;
    c.position = seen(s.wick.xyz+float3(q,0),s,margin);
    c.position.z -= 0.10;
    c.q = q;
    return c;
}

fragment half4 candleColour(Candle a [[stage_in]], constant Uniforms &s [[buffer(1)]], texture2d<float> noise [[texture(0)]]) {
    float t = s.ember.w, size = s.wick.w, gone = s.bend.w;
    float2 q = a.q;
    float4 c = 0;
    if (gone > 0) {
        // It goes up straight, then it curls and comes apart.
        float up = q.y/0.50, out_ = saturate(up);
        float curl = 0.050*out_*sin(8.5*out_-5.2*t)+0.030*out_*out_*sin(15*out_-7.1*t+1), wide = 0.009+0.026*out_;
        float light = (exp(-sq((q.x-curl)/wide))+0.45*exp(-sq((q.x-0.55*curl-0.02*out_)/(1.6*wide))))*ramp(1.6*sqrt(gone)-up,0.0,0.3)*ramp(up-1.3*gone+0.30,0.0,0.45);
        light *= ramp(up,-0.03,0.05)*ramp(1.0-gone,0.0,0.45)*ramp(1.05-up,0.0,0.4)*(1-0.45*out_);
        c = ink(mix(float3(0.36,0.34,0.40),float3(0.84,0.84,0.90),s.light.w),0.75*light);
    }
    if (size > 0) {
        // A drop of fire that dances on its spot.
        float high = 0.19*size, h = (q.y+0.012)/high;
        float bend = (noise.sample(tiles,float2(0.7*t,0.3),level(1)).g-0.5)*0.10*saturate(h)*saturate(h)*size+0.012*sin(17*t)*saturate(h)*size;
        float w = 0.040*size*pow(saturate(h+0.02),0.45)*pow(saturate(1.04-h),0.75)*1.75;
        float d = abs(q.x-bend)/max(0.002,w);
        float v = (1-smoothstep(0.45,1.0,d))*step(0.0,h+0.02)*step(h,1.04);
        float core = (1-smoothstep(0.0,0.62,d))*ramp(h,0.92,0.30);
        float3 f = mix(float3(1,0.30,0.02),float3(1,0.62,0.06),v);
        f = mix(f,float3(1,0.93,0.55),core);
        f = mix(f,float3(0.35,0.50,1),0.55*ramp(h,0.20,-0.02));
        float r = length((q-float2(0,0.42*high))/float2(1,1.35));
        c = over(ink(f,0.96*v),over(ink(float3(1,0.56,0.14),size*(0.50*exp(-r*26)+0.12*exp(-r*11))*ramp(0.13,r,r+0.05)),c));
    }
    return half4(c);
}

// MARK: The floor

struct Pool { float4 position [[position]]; float2 q, clip; };

vertex Pool poolVertex(uint i [[vertex_id]], constant Uniforms &s [[buffer(1)]], constant float &margin [[buffer(2)]]) {
    Bar b = bar(s);
    float2 q = (float2(i&1,i>>1)*2-1)*float2(1.25,0.30);
    float3 at = float3(b.middle.x+q.x,sole-0.026-0.085*b.middle.z+q.y,0);
    Pool p;
    p.position = seen(at,s,margin);
    p.position.z = 0.955;
    p.q = q;
    p.clip = p.position.xy;
    return p;
}

fragment half4 poolColour(Pool a [[stage_in]], constant Uniforms &s [[buffer(1)]]) {
    Bar b = bar(s);
    float high = b.middle.y-sole, near = 1/(1+5*high*high);
    float breath = 0.93+0.07*sin(7.1*b.clock)*sin(4.3*b.clock+1);
    float2 size = float2(0.62*b.spread+0.12*high,0.060+0.075*high);
    float3 hue = mix(float3(1,0.50,0.12),barHue(a.q.x,b.clock),hotness(a.q.x,s));
    float light = b.light*min(1.6,b.blaze)*breath*near*(0.62*bell(a.q,size)+0.30*bell(a.q,size*float2(1.25,2.2)));
    light *= ramp(1.25-abs(a.q.x),0.0,0.35)*ramp(0.30-abs(a.q.y),0.0,0.12)*inside(a.clip);
    return half4(ink(hue,0.62*light));
}
}
}
