#pragma once
#include "Companion.h"

// What the auras and the dance throw into the air, and the fire under both.
namespace stereo {
static inline float dither(float2 p) {
    return fract(52.9829189*fract(dot(p,float2(0.06711056,0.00583715))))-0.5;
}

// Every colour here is premultiplied and ready for display.
static inline float4 over(float4 a, float4 b) { return a+b*(1-a.a); }
static inline float4 ink(float3 c, float a) { a = saturate(a); return float4(saturate(c)*a,a); }

// Heat above a root line at y = 0. Tongues are as wide as they are tall, so
// the caller scales the plane instead of stretching the flame. Two swirls bend
// the column more the higher it climbs, and the fuel runs out until only the
// hottest licks tear off.
static inline float blaze(texture2d<float> noise, float2 q, float height, float seed, float t) {
    float h = q.y/max(height,0.04);
    if (h > 1.8 || h < -0.3 || height < 0.03) return -1;
    float climb = saturate(h);
    float2 w = noise.sample(tiles,float2(q.x*0.24+seed,q.y*0.42-0.50*t),level(0.4)).gr-0.5;
    q.x += w.x*0.60*height*(0.05+climb);
    float v = noise.sample(tiles,float2(q.x*0.62-seed,q.y*0.92-1.20*t),level(0.4)).g-0.5;
    q.x += v*0.24*height*(0.10+climb);
    float big = noise.sample(tiles,float2(q.x*1.30+seed*3,q.y*0.26-0.62*t),level(0.4)).g-0.5;
    float small = noise.sample(tiles,float2(q.x*2.10-seed,q.y*0.62-1.36*t),level(1)).r-0.5;
    float streak = noise.sample(tiles,float2(q.x*1.9+seed,q.y*0.40-1.05*t),level(1)).b;
    float heat = 0.80-0.95*h-0.30*h*h + big*1.70*(0.40+0.55*climb) + small*1.05*(0.40+0.65*climb);
    return heat*(0.62+0.72*streak);
}

// From a dim red skin to a pale yellow heart. `cool` lets a root sink into the
// floor: it reddens first and only then lets go.
static inline float4 flame(float heat, float body, float cool) {
    float k = saturate(heat)*(1-0.85*cool);
    float3 c = mix(float3(0.72,0.05,0.0),float3(1,0.24,0.015),ramp(k,0.0,0.20));
    c = mix(c,float3(1,0.50,0.035),ramp(k,0.14,0.42));
    c = mix(c,float3(1,0.76,0.18),ramp(k,0.36,0.70));
    c = mix(c,float3(1,0.95,0.66),ramp(k,0.66,1.0));
    return ink(c,ramp(heat,0.0,0.15)*body*(1-cool*cool));
}

constant uint spark = 0, star = 1, feather = 2, bar = 3, lamp = 4, note = 5, petal = 6, ray = 7, disc = 8;

// `p` runs from -1 to 1 over the shape itself and further over its glow.
static inline float4 shape(uint kind, float2 p, float4 ink_, float heat, float night, float clock) {
    float3 c = ink_.rgb;
    float d = length(p);
    if (kind == spark) {
        float core = 1-smoothstep(0.55,1.05,d);
        return ink(mix(c,float3(1,0.97,0.86),saturate(heat)*core),(core+0.42*exp(-d*1.35))*ink_.a*ramp(3.2,d,d+1.0));
    }
    if (kind == star) {
        float2 q = abs(p);
        float arms = exp(-1.25*(q.x+q.y)-13*min(q.x,q.y));
        float core = exp(-9*d*d);
        return ink(mix(c,float3(1),saturate(core+0.5*arms)),(1.15*arms+core)*ink_.a*ramp(3.2,d,d+1.2));
    }
    if (kind == lamp) {
        float core = 1-smoothstep(0.50,1.02,d);
        return ink(mix(c,float3(1,0.99,0.88),0.85*core),(core+0.46*exp(-d*1.15))*ink_.a*ramp(3.2,d,d+1.4));
    }
    if (kind == feather) {
        // A curved quill in a soft vane. One side of it lies under the next
        // feather and stays in shade, which is what makes a wing read.
        float y = p.y*0.5+0.5, flip = heat < 0 ? -1 : 1, lit_ = abs(heat);
        float bend = p.x-0.20*flip*sin(y*M_PI_F);
        float w = 1.22*pow(saturate(y*1.02),0.30)*pow(saturate(1.0-y),0.36);
        w *= bend*flip > 0 ? 0.72 : 1.0;
        float x = abs(bend)/max(w,0.03);
        float aa = 1.3*fwidth(bend)/max(w,0.08);
        float vane = (1-smoothstep(1-aa,1+aa,x))*step(abs(p.y),1.0);
        float barbs = sin(52*(y-0.30*abs(bend)))*ramp(aa,0.30,0.05);
        float quill = exp(-sq(bend/0.055))*(1-ramp(y,0.60,0.98));
        float side = saturate(0.5+0.5*bend*flip/max(w,0.03));
        float3 pale = mix(float3(1,0.95,0.90),float3(1,0.92,0.78),night);
        float3 v = mix(c,pale,saturate(mix(0.30,0.12,night)+0.80*ramp(y,0.10,0.95)*lit_+0.30*lit_));
        v *= mix(float3(1),mix(float3(0.95,0.68,0.68),float3(0.72,0.60,0.58),night),sq(1-side)*(1-0.6*quill));
        v = mix(v,pale,0.55*quill+0.45*ramp(x,0.80,1.0)*side);
        v *= 1+0.035*barbs;
        return ink(v,vane*0.97*ramp(y,0.0,0.08)*ink_.a);
    }
    if (kind == ray) {
        // A carved wedge with a ridge down the middle.
        float y = p.y*0.5+0.5;
        float2 q = float2(p.x+0.10*sin(5.5*p.y-8.0*clock+heat*9)*y,y);
        float w = sqrt(saturate(q.y*9))*(1-q.y);
        float x = q.x/max(w,0.02);
        float aa = 1.2*fwidth(q.x)/max(w,0.05);
        float shape = (1-smoothstep(1-aa,1+aa,abs(x)))*step(0.0,q.y);
        float facet = ramp(x*0.5+0.5,0.5-aa,0.5+aa);
        float3 v = c*mix(mix(1.10,0.74,heat),mix(0.74,1.10,heat),facet);
        v = mix(v,sqrt(c)*float3(1,0.98,0.85),0.45*exp(-sq(q.y/0.24)));
        return ink(v,shape*ink_.a);
    }
    if (kind == disc) {
        float aa = 1.2*fwidth(d);
        // Bands of heat sink through the lower half.
        float wave = 0.5+0.5*sin(p.y*26+5.0*clock+1.2*sin(p.x*5+3*clock));
        float3 v = mix(float3(1,0.22,0.05),float3(1,0.80,0.14),ramp(p.y,-0.75,0.70));
        v = mix(v,float3(1,0.95,0.62),0.75*exp(-sq((d-1)/0.075))+0.35*ramp(p.y,0.4,1.0));
        v = mix(v,float3(1,0.52,0.10),0.40*wave*ramp(-p.y,-0.15,0.75)*(1-ramp(d,0.85,1.0)));
        return ink(v,(1-smoothstep(1-aa,1+aa,d))*ink_.a);
    }
    if (kind == bar) {
        float2 q = abs(p);
        float r = length(float2(q.x,max(0.0,q.y-heat+1)));
        float core = 1-smoothstep(0.80,1.12,r);
        float hot = exp(-sq(p.x*1.7))*core;
        return ink(mix(c,float3(1,0.96,1),0.72*hot),(core+0.55*exp(-max(0.0,r-0.8)*1.5)*ramp(3.4,r,r+1.6))*ink_.a);
    }
    if (kind == note) {
        // A tilted head, a stem and a flag.
        float2 h = rotate2(-0.42)*(p-float2(-0.24,-0.62));
        float head = length(h/float2(0.40,0.27))-1;
        float2 st = abs(p-float2(0.12,0.14))-float2(0.030,0.76);
        float stem = max(st.x,st.y)/0.3;
        float2 fl = p-float2(0.12,0.86);
        float flag = max(abs(fl.y+0.95*sqrt(max(0.0,fl.x))*0.62+0.05)-0.13*(1-fl.x*1.6),max(-fl.x,fl.x-0.52))/0.3;
        float e = min(head,min(stem,flag));
        float aa = 1.4*fwidth(e);
        float body = 1-smoothstep(-aa,aa,e);
        float bloom = exp(-max(0.0,e)*2.6)*0.38*ramp(1.35,d,d+0.35);
        return ink(mix(c,float3(1,0.96,0.78),saturate(0.45*heat)*body),(body+bloom)*ink_.a);
    }
    float leaf = length(float2(p.x/(1.02-0.42*p.y*p.y),p.y));
    float aa = fwidth(leaf);
    return ink(c*(0.80+0.24*heat)+0.10,(1-smoothstep(1-aa,1+aa,leaf))*ink_.a);
}
}
