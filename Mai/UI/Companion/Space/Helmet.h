#pragma once
#include "Starlight.h"
#include "../Spine.h"

// A bubble of glass on a coloured collar, lights that settle in the coat, and the dust Juju kicks up where nothing
// weighs much. Included at the end of Companion.metal, because the lights sit on its hairs.
namespace stereo {
struct Glass {
    float4 position [[position]];
    float3 n, eye;
    float3 rest;    // where on the helmet, before anything moved
    float height;   // 0 at the collar, 1 at the top
};

// From the helmet's own space to the room. It sits on the body, a little late and a little loose.
static float3 seated(float3 p, thread float3 &n, constant Uniforms &s, constant Cosmos &c) {
    float3 size = float3(1+0.34*s.body.x,1-0.86*s.body.x,1+0.34*s.body.x);
    float3 pivot = float3(0,c.neck.y,0);
    float3 q = p-pivot;
    n /= size;
    float2x2 roll = rotate2(c.tilt.x), pitch = rotate2(c.tilt.y);
    q.xy = roll*q.xy; n.xy = roll*n.xy;
    q.yz = pitch*q.yz; n.yz = pitch*n.yz;
    q = (q+pivot)*size-float3(0,0.52,0);
    n = normalize((s.transform*float4(n,0)).xyz);
    q = (s.transform*float4(q,1)).xyz;
    // A long body only wears it on its head.
    if (s.flex.x > 0) n = along(n,ride(q,float3(0,0.55,0),s.flex.z,s),s);
    return q+c.seat.xyz;
}

static float2 grid(uint i, float2 cells) {
    uint tri = i/6, corner = i%6, wide = uint(cells.x);
    float x = float(corner == 1 || corner == 3 || corner == 4), y = float(corner == 2 || corner == 4 || corner == 5);
    return (float2(tri%wide,tri/wide)+float2(x,y))/cells;
}

vertex Glass glassVertex(uint i [[vertex_id]], constant Uniforms &s [[buffer(1)]], constant Cosmos &c [[buffer(4)]]) {
    float2 uv = grid(i,float2(60,24));
    float3 r = c.bowl.xyz;
    float e = c.bowl.w, low = (c.neck.y-c.neck.x)/r.y;
    float end = atan2(pow(1-pow(abs(low),e),1/e),low);
    float a = uv.y*end, b = uv.x*2*M_PI_F;
    float2 ring = float2(cos(a),sin(a));
    ring *= pow(pow(abs(ring.x),e)+pow(abs(ring.y),e),-1/e);
    float3 on = float3(ring.y*cos(b),ring.x,ring.y*sin(b));
    float3 n = float3(pow(ring.y,e-2)*on.x,sign(on.y)*pow(abs(on.y),e-1),pow(ring.y,e-2)*on.z)/r;
    float3 p = on*r;
    // It grows out of the collar. Whatever it overshoots, it also bulges.
    float grown = c.glass.x, h = (p.y-low*r.y)/(r.y*(1-low));
    p.y = low*r.y+(p.y-low*r.y)*grown;
    p.xz *= 1+0.45*(grown-1)*h*(1-0.4*h)*step(1.0,grown);
    n.y /= max(0.15,grown);
    float close = sq(sq(1-h));
    p.xz *= 1-c.pinch.xy*close;
    p.x += c.pinch.z*close;
    p.y += c.neck.x;
    // The collar dips in front, like a necklace.
    p.y -= c.tilt.w*p.z*sq(1-h);
    n.z += c.tilt.w*n.y*sq(1-h);
    Glass out;
    out.rest = p;
    out.height = h;
    float3 q = seated(p,n,s,c);
    out.n = n;
    out.eye = float3(-q.xy,7.5-q.z);
    out.position = project(q,s);
    out.position.xy = roomy(out.position.xy,c);
    return out;
}

static float grain(float2 p) {
    float2 i = floor(p), f = p-i;
    f = f*f*(3-2*f);
    uint2 k = uint2(int2(i)+512);
    auto at = [&](uint x, uint y) { return hash((k.x+x)+(k.y+y)*1031u); };
    return mix(mix(at(0,0),at(1,0),f.x),mix(at(0,1),at(1,1),f.x),f.y);
}

fragment half4 glassColour(Glass a [[stage_in]], constant Uniforms &s [[buffer(1)]], constant Cosmos &c [[buffer(4)]],
                           constant float &isFar [[buffer(5)]]) {
    float3 n = normalize(a.n), v = normalize(a.eye);
    float facing = abs(dot(n,v)), rim = 1-facing;
    float3 L = c.toKey.xyz;
    float3 light = 0;
    float cover = 0;
    if (isFar > 0) {
        // The inside of the far wall. The star comes in on one side and gathers on the other.
        float gather = saturate(dot(n,-L));
        light = c.rim.rgb*(0.10*pow(gather,5.0)+0.55*pow(gather,26.0));
        light += 0.30*sky(reflect(-v,-n),c)*pow(rim,3.0);
        light += 0.10*film(1.1*rim-0.8*a.height-0.05*c.toKey.w,c)*pow(rim,2.0);
        cover = 0.10*pow(rim,2.0);
    } else {
        float mirror = 0.001+0.999*pow(rim,4.6);
        mirror = 2*mirror/(1+mirror);
        float3 r = reflect(-v,n);
        // Nothing gets between you and the face.
        float2 at = (a.rest.xy-s.face.zw)/float2(0.40,0.21);
        float clear = a.rest.z > 0 ? 1-exp(-sq(dot(at,at))) : 1;
        light = sky(r,c)*(mirror+0.004*clear+0.05*clear*smoothstep(0.16,0.55,rim));
        // Glass is thickest where you look along it.
        float edge = smoothstep(0.62,1.0,rim);
        cover = 0.30*edge;
        light += c.key.rgb*0.34*exp(-sq((facing-0.045)/0.022))*(0.35+0.65*saturate(dot(n.xy,L.xy)));
        light += c.rim.rgb*edge*edge*(0.10+0.55*saturate(0.25-1.1*dot(n.xy,L.xy)));
        // Soap: hues that wander over the skin, stronger where you look along it, and hardly there in front of the face.
        float wander = 0.42*sin(2.1*a.rest.x+1.7*a.rest.y+0.37*c.toKey.w)+0.33*sin(3.4*a.rest.y-2.3*a.rest.z-0.51*c.toKey.w+1.9);
        float thick = 0.55*a.height+1.35*rim+wander+0.10*c.toRim.w;
        light += film(thick,c)*clear*(0.016+0.42*smoothstep(0.16,0.95,rim)*(0.40+0.60*a.height));
        // A window bent around the shoulder of the bubble, and its little brother.
        float2 h = normalize(L.xy);
        float far = length(n.xy), turn = atan2(h.x*n.y-h.y*n.x,dot(h,n.xy));
        float2 arc = float2((turn+0.10)*0.78,far-0.800);
        float along = arc.x/0.38;
        float d = length(float2(max(0.0,abs(arc.x)-0.33),arc.y))-0.047*(1-0.45*along*along);
        float dot_ = length(float2((turn-0.565)*0.78,far-0.800))-0.030;
        // Crisp on the outside, where the glass turns away, and soft towards the middle.
        float crisp = mix(0.034,0.008,smoothstep(0.74,0.84,far));
        float window = (1-smoothstep(-crisp,crisp*0.6,d))*(0.30+0.70*smoothstep(0.745,0.845,far))*(1-0.45*sq(saturate(along*0.5+0.5)));
        window = max(window,0.62*(1-smoothstep(-0.010,0.008,dot_)));
        light += c.key.rgb*(0.92*window+0.030*exp(-sq(max(0.0,d)/0.10)));
    }
    float3 shown = displayRGB(light);
    float alpha = saturate(max(cover,max3(shown.r,shown.g,shown.b)));
    if (isFar == 0 && c.glass.z+c.glass.w+c.tilt.z > 0.004) {
        // Breath settles low on the glass, uneven, and highest at the sides. The eyes stay free.
        float2 q = a.rest.xy-float2(0,c.neck.y);
        float soft = grain(q*7+3)*0.65+grain(q*17)*0.35;
        float line = 0.055+0.16*c.glass.z*(0.55+1.5*sq(q.x/0.6))+0.10*(soft-0.5);
        float mist = c.glass.z*(1-smoothstep(line-0.09,line+0.09,q.y));
        float2 mouth = (a.rest.xy-float2(0,s.face.w-0.185))/float2(0.17,0.085)/(0.7+0.5*c.glass.w);
        mist += c.glass.w*exp(-dot(mouth,mouth))*(0.6+0.8*soft);
        float2 blow = (a.rest.xy-float2(0,s.face.w-0.13))/float2(0.33,0.19);
        mist += 1.5*c.tilt.z*c.tilt.z*exp(-dot(blow,blow)*(1+1.4*soft)/(0.25+0.75*c.tilt.z));
        mist *= step(0.0,a.rest.z)*mix(0.40,0.24,s.move.x);
        float3 veil = sqrt(0.30*c.key.rgb+0.55*c.shade.rgb+0.10*c.rim.rgb);
        shown = shown+(1-alpha)*saturate(mist)*min(veil,1.0);
        alpha += (1-alpha)*saturate(mist);
    }
    // It bursts from the top down, like a soap bubble.
    float gone = c.glass.y;
    if (gone > 0) {
        float2 way = normalize(a.rest.xz+1e-4);
        float at = 1-a.height+0.035*sin(5*way.x+4*way.y)+0.03*sin(7*way.y-3*way.x), front = 1.22*gone-0.10;
        float left = smoothstep(front,front+0.012,at), lip = left*exp(-(at-front)/0.030);
        shown = shown*left+sqrt(c.key.rgb)*lip*0.55;
        alpha = max(alpha*left,lip*0.55);
    }
    float born = smoothstep(0.02,0.30,c.glass.x);
    return half4(half3(min(shown,alpha)),half(alpha))*half(born);
}

struct Collar {
    float4 position [[position]];
    float3 n;
    float2 around;   // along the ring and over its back
    float shade;
};

vertex Collar collarVertex(uint i [[vertex_id]], constant Uniforms &s [[buffer(1)]], constant Cosmos &c [[buffer(4)]]) {
    float2 uv = grid(i,float2(84,18));
    float3 r = c.bowl.xyz;
    float e = c.bowl.w, low = (c.neck.y-c.neck.x)/r.y, open = pow(1-pow(abs(low),e),1/e);
    float a = uv.x*2*M_PI_F, b = uv.y*2*M_PI_F;
    // It pops out from under the coat.
    float out_ = c.neck.w, thick = c.neck.z*saturate(out_);
    float3 dir = normalize(float3(cos(a)/r.x,0,sin(a)/r.z));
    float3 centre = float3(cos(a)*r.x,0,sin(a)*r.z)*(open*(0.58+0.42*out_));
    centre.xz *= 1-c.pinch.xy;
    centre.x += c.pinch.z*out_;
    // Rounder outside than on top.
    float3 n = dir*cos(b)+float3(0,sin(b),0);
    float3 p = centre+dir*(thick*0.86*cos(b))+float3(0,c.neck.y+thick*sin(b),0);
    p.y -= c.tilt.w*p.z;
    Collar out;
    float3 q = seated(p,n,s,c);
    out.n = n;
    out.around = float2(uv.x,b);
    out.shade = 0.5+0.5*cos(b);
    out.position = project(q,s);
    out.position.xy = roomy(out.position.xy,c);
    return out;
}

fragment half4 collarColour(Collar a [[stage_in]], constant Uniforms &s [[buffer(1)]], constant Cosmos &c [[buffer(4)]]) {
    float3 n = normalize(a.n);
    float3 accent = s.pads.rgb*s.pads.rgb;
    float over = atan2(sin(a.around.y),cos(a.around.y));
    float soft = 0.48+0.52*dot(n,c.toKey.xyz), rear = saturate(dot(n,c.toRim.xyz)), edge = pow(1-saturate(n.z),2.1);
    float under = 0.35+0.65*smoothstep(-1.5,0.3,over);
    float3 lamp = 1.5*c.shade.rgb+0.06+1.31*soft*soft*c.key.rgb+1.6*sq(rear)*c.rim.rgb;
    float3 v = 2*n.z*n-float3(0,0,1);
    float3 rubber = accent*lamp*under+0.026*soft;
    rubber += (0.05+0.32*edge)*sky(v,c)+0.9*c.key.rgb*pow(saturate(dot(n,normalize(c.toKey.xyz+float3(0,0,1.15)))),180.0);
    // One thin line of light, the only thing about the helmet that keeps the beat.
    float away = abs(over-0.05), line = 1-smoothstep(0.13,0.20,away);
    float3 tube = mix(c.glow.rgb,c.spark.rgb,0.25), lit_ = tube*(0.75+1.6*c.toRim.w);
    rubber *= 1-0.40*exp(-sq((away-0.22)/0.09));
    rubber += (0.10+0.34*c.toRim.w)*tube*sqrt(accent+0.04)*exp(-sq(away/0.62));
    rubber = mix(rubber,lit_,line);
    return half4(half3(displayRGB(rubber)),1);
}

struct Mote {
    float4 position [[position]];
    float2 uv;
    float3 colour [[flat]];
    float light [[flat]];
};

// Tiny lights that come down on the coat, stay for a breath and go out. `i` is a corner, `k` a light.
vertex Mote moteOnFur(uint i [[vertex_id]], uint k [[instance_id]], const device Sample *pile [[buffer(0)]], constant Uniforms &s [[buffer(1)]],
                      constant Cosmos &c [[buffer(4)]], constant uint &roots [[buffer(5)]]) {
    Mote out;
    float pace = 0.20+0.13*hash(k*19u+7u), t = c.toKey.w*pace+hash(k*23u+1u);
    uint turn = uint(t);
    float u = fract(t);
    uint seed = k*7919u+turn*104729u;
    // Somewhere on the front, never on the face.
    Surface at = shape(pile[uint(hash(seed)*float(roots-1))],0,s);
    float2 face = (at.rest.xy-s.face.zw)/float2(0.34,0.17);
    float3 n = float3(at.n);
    float free = smoothstep(1.0,1.5,length(face))*smoothstep(0.10,0.35,n.z);
    float down = 1-pow(1-saturate(u/0.30),3.0), lit_ = smoothstep(0.0,0.10,u)*(1-smoothstep(0.62,1.0,u));
    float2 drift = float2(0.16*sin(5*u+float(k)),0.26)*(1-down)*(1-down);
    float2 corner = float2(i&1,i>>1)*2-1;
    float size = 0.046+0.044*hash(seed+2);
    out.position = at.position;
    out.position.xy = roomy(out.position.xy+(n.xy*0.022+drift+corner*size)*scale(s),c);
    out.position.z -= 0.04*0.39+0.06*(1-down);
    out.uv = corner;
    float pick = hash(seed+3);
    out.colour = sqrt(min(1.0,pick < 0.40 ? c.hue.rgb : pick < 0.75 ? c.rim.rgb : c.spark.rgb));
    out.light = free*lit_*c.shade.w*(0.72+0.28*sin(9*u+pick*40));
    if (out.light < 0.01) out.position = float4(0,0,2,1);
    return out;
}

fragment half4 moteOnFurColour(Mote a [[stage_in]]) {
    float d = length(a.uv), halo = sq(saturate(1-d)), core = exp(-sq(d/0.115));
    float2 q = abs(a.uv);
    float star = exp(-26*min(q.x,q.y)-4.2*(q.x+q.y))*saturate(1-d);
    float3 c = a.colour*(0.42*halo*halo+0.5*star)+float3(1,0.98,0.94)*core;
    float alpha = a.light*saturate(max(core,0.42*halo*halo+0.5*star));
    return half4(half3(min(c*a.light,alpha)),half(alpha));
}

struct Puff {
    float4 position [[position]];
    float2 uv;
    float3 colour [[flat]];
    float light [[flat]], soft [[flat]];
};

constant uint grains = 14, drops = 26;

// What a bubble leaves behind: a few drops that fly off from where the skin just was.
static Puff drop(uint i, uint k, constant Uniforms &s, constant Cosmos &c) {
    Puff out;
    float a = 2.39996*float(k), h = 0.06+0.90*(float(k)+0.5)/float(drops), age = c.seat.w-0.27*(1-h), fast = 0.5+0.5*hash(k*13u+5u);
    float life = 0.30+0.22*hash(k*17u+3u), t = age/life, go = 1-exp(-6*max(0.0,age));
    float ring = sqrt(max(0.0,1-h*h)), low = c.neck.y;
    float3 n = float3(ring*cos(a),h,ring*sin(a)), p = float3(c.bowl.x*n.x,low+(c.neck.x+c.bowl.y-low)*h,c.bowl.z*n.z);
    float3 q = seated(p,n,s,c)+n*(0.22*fast*go)+float3(0,0.10*go,0);
    float2 corner = float2(i&1,i>>1)*2-1;
    out.position = project(q,s);
    out.position.xy = roomy(out.position.xy+corner*(0.010+0.016*sq(hash(k*7u+1u)))*(1-0.6*t)*scale(s),c);
    out.uv = corner;
    out.colour = sqrt(mix(c.key.rgb,c.rim.rgb,0.4*hash(k*3u)));
    out.light = age <= 0 || t >= 1 ? 0 : 0.9*(1-t*t);
    out.soft = 0;
    if (out.light <= 0) out.position = float4(0,0,2,1);
    return out;
}

// Dust that leaves the floor quickly and then has nowhere to be.
vertex Puff puffVertex(uint i [[vertex_id]], uint k [[instance_id]], constant Uniforms &s [[buffer(1)]], constant Cosmos &c [[buffer(4)]]) {
    if (k >= 3*grains) return drop(i,k-3*grains,s,c);
    float4 from = c.puffs[k/grains];
    uint seed = k*7u+uint(abs(from.x)*911+abs(from.y)*577)*31u;
    float a = (float(k%grains)+hash(seed))/float(grains)*2*M_PI_F, fast = 0.35+0.65*hash(seed+1), size = hash(seed+2), age = from.z;
    float life = 0.9+1.1*hash(seed+3), t = age/life;
    float gone = 1-exp(-3.2*age);
    float3 q = float3(from.x,-0.505,from.y)+float3(cos(a),0,0.55*sin(a))*(0.20+0.34*fast*gone);
    q.y += (0.03+0.20*sq(hash(seed+4)))*(gone+0.35*age)+0.012*sin(3*age+a*3);
    q.x += 0.02*sin(1.7*age+a*5)*age;
    Puff out;
    float2 corner = float2(i&1,i>>1)*2-1;
    bool isSpark = size > 0.62;
    float wide = (isSpark ? 0.010+0.007*fast : 0.030+0.045*size)*(isSpark ? 1 : 0.6+0.9*gone)*from.w;
    out.position = project(q,s);
    out.position.xy = roomy(out.position.xy+corner*wide*scale(s),c);
    out.uv = corner;
    out.colour = isSpark ? sqrt(c.spark.rgb) : sqrt(mix(c.rim.rgb,c.key.rgb,0.35)*0.7);
    out.light = t >= 1 || from.w <= 0 ? 0 : from.w*smoothstep(0.0,0.06,age)*sq(1-t)*(isSpark ? 0.95 : 0.26);
    out.soft = isSpark ? 0 : 1;
    if (out.light <= 0) out.position = float4(0,0,2,1);
    return out;
}

fragment half4 puffColour(Puff a [[stage_in]]) {
    float d = length(a.uv), soft = saturate(1-d);
    float light = a.light*mix(smoothstep(1.0,0.35,d),soft*soft*(3-2*soft),a.soft);
    return half4(half3(min(a.colour,1.0))*half(light),half(light));
}
}
