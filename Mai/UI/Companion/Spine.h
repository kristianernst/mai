#pragma once
#include "Companion.h"

// A body that bends. Sixteen places from the shoes to the neck, or for Chirp from the tail, each with its angles and its
// girth. The head goes straight on from there. Spine.swift works them out. None of this runs while s.flex.x is 0.
namespace stereo {
// The body where it's cut across: how it lies there, and how that changes along the way.
struct Slice {
    float3 at, along;
    float3 x, t, n;          // to the side, towards the head, towards the belly
    float3 turning;          // of those three
    float2 girth, swelling;  // to the side and front to back
};

// How far along the body a place is, and how far in front of its middle line. Chirp lies on its belly, so its line runs level.
static inline float2 spot(float3 p, constant Uniforms &s) { return s.move.x > 0 ? float2(p.z+0.54,0.55-p.y) : p.yz; }

static Slice slice(float place, constant Uniforms &s) {
    float size = s.move.x > 0 ? 0.50 : 0.36, held = clamp(place,0.0,size), f = held*15/size;
    int i = min(14,int(f));
    float k = f-i;
    float4 p[2], d[2];
    for (int row = 0; row < 2; row++) {
        constant float4 *v = row ? s.girth : s.spine;
        float4 b = v[i], c = v[i+1], a = i > 0 ? v[i-1] : 2*b-c, e = i < 14 ? v[i+2] : 2*c-b;
        float4 one = c-a, two = 2*a-5*b+4*c-e, three = 3*(b-c)+e-a;
        p[row] = b+0.5*k*(one+k*(two+k*three));
        d[row] = (0.5*one+k*(two+1.5*k*three))*(15/size);
    }
    Slice o;
    o.along = d[0].xyz;
    o.at = p[0].xyz+o.along*(place-held);
    float3 up = float3(0,1,0), ahead = float3(sin(p[1].x),0,cos(p[1].x)), side = float3(ahead.z,0,-ahead.x);
    float cp = cos(p[0].w), sp = sin(p[0].w), ct = cos(p[1].y), st = sin(p[1].y);
    o.t = up*cp+ahead*sp;
    float3 belly = ahead*cp-up*sp;
    o.x = side*ct+belly*st;
    o.n = belly*ct-side*st;
    o.turning = place == held ? side*d[0].w+up*d[1].x-o.t*d[1].y : 0;
    o.girth = p[1].zw;
    o.swelling = place == held ? d[1].zw : 0;
    return o;
}

static inline float3x3 rooted(constant Uniforms &s) { return float3x3(s.root[0].xyz,s.root[1].xyz,s.root[2].xyz); }

// Stereo's three legs side by side turn into one round body.
static inline void merge(thread float3 &p, thread float3 &n, constant Uniforms &s) {
    float v = 1-min(1.0,p.y/0.42), as = s.flex.x*smoothstep(0.02,0.09,p.y)*(1-smoothstep(0.18,0.44,p.y));
    float2 size = 0.93*float2(0.59-0.13*v*v*v,0.36-0.23*v*v), r = p.xz/size;
    float far = max(0.3,length(r));
    p.xz *= mix(1.0,1/far,0.9*as);
    n = normalize(mix(n,normalize(float3(r.x/size.x,0,r.y/size.y)),as));
}

// The way something points that grows out of this slice.
static inline float3 along(float3 v, Slice o, constant Uniforms &s) {
    float3x3 root = rooted(s);
    v = v*root;
    return root*(o.x*v.x+(s.move.x > 0 ? o.t*v.z-o.n*v.y : o.t*v.y+o.n*v.z));
}

// Bends what stands upright, with everything around it. `d` are the partials of `q`.
static Slice bend(thread float3 &q, thread float3x3 &d, constant Uniforms &s) {
    float3x3 root = rooted(s);
    float3 u = (q-s.root[3].xyz)*root;
    float2 w = spot(u,s);
    Slice o = slice(w.x,s);
    float across = u.x*o.girth.x, deep = w.y*o.girth.y;
    float3 out = o.x*across+o.n*deep;
    float3 on = o.along+cross(o.turning,out)+o.x*(u.x*o.swelling.x)+o.n*(w.y*o.swelling.y);
    float3x3 local = s.move.x > 0 ? float3x3(o.x*o.girth.x,-o.n*o.girth.y,on) : float3x3(o.x*o.girth.x,on,o.n*o.girth.y);
    q = s.root[3].xyz+root*(o.at+out);
    d = root*local*transpose(root)*d;
    // Whatever lies on the floor gets flat there. That's where the weight is.
    float h = q.y+0.52, soft = s.flex.y, edge = sqrt(h*h+soft*soft), slope = mix(1.0,0.5+0.5*h/max(edge,1e-5),s.flex.x);
    q.y += s.flex.x*0.5*(edge-h);
    d[0].y *= slope; d[1].y *= slope; d[2].y *= slope;
    return o;
}

// Keeps its shape and rides along: headphones, a beak, a wing, a helmet. `on` is where it sits on somebody who stands.
static Slice ride(thread float3 &q, float3 on, float size, constant Uniforms &s) {
    float2 w = spot(on,s);
    Slice o = slice(w.x,s);
    float3x3 root = rooted(s);
    float3 off = q-(s.root[3].xyz+root*on);
    q = s.root[3].xyz+root*(o.at+o.x*(on.x*o.girth.x)+o.n*(w.y*o.girth.y))+along(off,o,s)*size;
    return o;
}

// Which way the face looks. The eyes and their light need to know.
static inline float2 facing(constant Uniforms &s) { return s.flex.x > 0 ? s.ahead.xy : s.transform[2].xy; }
}
