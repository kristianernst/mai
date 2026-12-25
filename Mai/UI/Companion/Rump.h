#pragma once
#include "Companion.h"

// What only the twerk needs: a peach in soft fur where the legs were, a head above it that can turn all the way round, two
// small feet and a fan of tail feathers. None of it runs while `s.rump.x` is 0.
namespace stereo {
static inline float3 turned(float3 v, float4 neck, float k) {
    float a = neck.w*k, c = cos(a);
    return v*c + cross(neck.xyz,v)*sin(a) + neck.xyz*(dot(neck.xyz,v)*(1-c));
}

static inline float3 spun(float3 v, float a) { return float3(v.x*cos(a)+v.z*sin(a),v.y,v.z*cos(a)-v.x*sin(a)); }

// Which way the face looks in the room.
static inline float3 ahead(constant Uniforms &s) {
    return s.rump.x > 0 ? (s.transform*float4(turned(spun(float3(0,0,1),s.rump.y),s.neck,1),0)).xyz : s.transform[2].xyz;
}

// How far it is from the middle to the skin of an egg around `centre`. The middle is always inside.
static inline float skin(float3 middle, float3 way, float3 centre, float3 radii) {
    float3 o = (middle-centre)/radii, d = way/radii;
    float a = dot(d,d), b = dot(o,d);
    return (sqrt(max(0.0,b*b-a*(dot(o,o)-1)))-b)/a;
}

// 1 where two shapes are equally far out, 0 where one of them is further than `k`, and the further one of both, with a soft
// join instead of an edge.
static inline float meeting(float a, float b, float k) { return max(0.0,k-abs(a-b))/k; }
static inline float joined(float a, float b, float k) { return max(a,b)+0.25*k*sq(meeting(a,b,k)); }

// The head gets narrower, rounder and higher, and turns. Everything below becomes one skin over two round halves. `peach`
// says how much of the light on a point belongs to them, and `shade` is the little less of it in the valley between.
static float3 ripened(float3 p, uint material, constant Uniforms &s, thread float &peach, thread float &shade) {
    float bird = s.move.x, size = saturate(s.halves[0].w), head = material == 0 ? smoothstep(mix(0.21,0.27,bird),mix(0.42,0.52,bird),p.y) : 1;
    float slim = mix(0.20,0.13,bird)*size*head;
    float3 h = p;
    // Pads keep their shape and only come along.
    if (material == 1) h.x -= sign(p.x)*0.56*slim;
    else if (material == 0) h.xz *= float2(1-slim,1+mix(0.12,0.0,bird)*size*head);
    h.y += mix(0.17,0.11,bird)*size*head;
    // The coat slides round on a shape that stays where it is, so nothing gets wrung.
    h = spun(h,s.rump.y*head);
    peach = material == 0 ? size*(1-smoothstep(mix(0.23,0.24,bird),mix(0.47,0.57,bird),p.y)) : 0;
    // Stereo is a box, so the round shape has to reach up to its shoulders, or its hips would end in a point.
    float round = bird > 0 || material != 0 ? peach : size*(1-smoothstep(0.50,0.68,h.y));
    // Its light goes just as high, except below the eyes.
    if (bird == 0 && material == 0) peach = size*(1-smoothstep(0.0,0.16,p.y-mix(0.40,0.24,smoothstep(0.05,0.22,p.z))));
    if (round > 0) {
        float3 middle = float3(0,0.36,-0.07), way = normalize(h-middle), radii = mix(float3(0.335,0.280,0.390),float3(0.345,0.300,0.410),bird);
        float3 centre = float3(mix(0.256,0.250,bird),mix(0.320,0.350,bird),-0.115);
        float l = skin(middle,way,float3(-centre.x,centre.yz)+s.halves[0].xyz,radii), r = skin(middle,way,centre+s.halves[1].xyz,radii);
        // The valley is broad at the back and fades out above. In front there's only a round belly.
        float k = 0.18+0.27*smoothstep(0.30,0.90,way.y), near = meeting(l,r,k), both = joined(l,r,k);
        float belly = skin(middle,way,float3(0,0.350,-0.03),float3(0.600,0.310,0.360));
        both = mix(both,joined(both,belly,0.24),smoothstep(-0.30,0.45,way.z));
        // One curve from the shoulders down.
        float neck = skin(middle,way,float3(0,0.74,0),mix(float3(0.470,0.540,0.432),float3(0.450,0.480,0.480),bird));
        h = mix(h,middle+way*mix(max(both,neck),joined(both,neck,mix(0.28,0.40,bird)),smoothstep(-0.5,0.1,way.y)),round);
        shade = 1-mix(0.36,0.30,bird)*round*near*near*smoothstep(0.10,-0.60,way.z)*smoothstep(0.95,0.45,abs(way.y));
    }
    float3 pivot = float3(0,0.52,0);
    return turned(h-pivot,s.neck,smoothstep(0.42,0.66,h.y))+pivot;
}
}
