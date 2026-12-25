#pragma once
#include "../Companion.h"

// The light of a world on Juju, and what its shiny parts mirror.
namespace stereo {
// Mirrors SpaceLight in CompanionRig.swift, which has already mixed the room with the world.
// Nothing in here knows how far the flight has come.
struct Cosmos {
    float4 key;     // the light of the world, and how quickly it falls into shade
    float4 rim;     // the light from behind, and how much of it the edge catches
    float4 fill;    // what the shade gets from everywhere
    float4 shade;   // the colour of the sky in it, and how much of the room is gone
    float4 side;    // towards the light that grazes the coat, and where the shade begins
    float4 hue;     // the colour of that light, the other hue of the world, and how much shines through the tips
    float4 pads;    // the colour the headphones glow in, already on the beat
    float4 ground;  // what shines up from the floor
    float4 toKey;   // towards the light, and a clock
    float4 toRim;   // towards the light behind, and the beat: 1 on it, then falling
    float4 deep, body, accent, glow, spark;
    float4 frame;   // how much larger the surface is, the shadow on the floor, how loose the coat hangs, how far out the pads sit
    float4 drift;   // which way the coat floats
    float4 glass;   // blown up, burst, fog, breath
    float4 bowl;    // three radii and how square it is
    float4 neck;    // height of the middle, height of the collar, how thick it is, how far it has opened
    float4 pinch;   // how much narrower the bubble gets towards the collar, across and front to back, and how far it moves aside for a leg
    float4 seat;    // how far the helmet lags behind the head, and seconds since it burst
    float4 tilt;    // the same as angles: roll and pitch. Then what a sneeze left on the glass, and how far the collar dips in front
    float4 puffs[3];  // where on the floor, seconds since, how hard
};

// The lamps of a studio, or the star of a world.
struct Lamp {
    float3 to, key, behind, rim, side, hue;
};
static inline Lamp studio() { return {keyLight,peach,stripLight,pearl,float3(-0.90,0.19,-0.38),peach}; }
static inline Lamp star(constant Cosmos &c) { return {c.toKey.xyz,c.key.rgb,c.toRim.xyz,c.rim.rgb,c.side.xyz,c.hue.rgb}; }

// Juju stays as large as it was. The surface grows around its feet.
static inline float2 roomy(float2 clip, constant Cosmos &c) { return (clip+float2(0,0.6))/c.frame.x-float2(0,0.6); }

// A film as thin as light is long. Its colour runs through every hue as it gets thicker, and leans towards the world's own.
static inline float3 film(float thick, constant Cosmos &c) {
    float3 bow = 0.5+0.5*cos(2*M_PI_F*(thick+float3(0,0.33,0.67)));
    float turn = 0.5+0.5*sin(2*M_PI_F*thick*0.5);
    return mix(bow*bow,mix(c.rim.rgb,c.hue.rgb,turn),0.42);
}

// What a mirror sees around Juju: a dark dome, one lane of gas across it, the star, and its glow on the other side.
static inline float3 sky(float3 r, constant Cosmos &c) {
    float up = 0.5+0.5*r.y;
    float3 light = mix(c.deep.rgb,0.42*c.body.rgb,up*up);
    float lane = 0.80*r.y+0.60*r.x-0.05-0.17*sin(2.6*r.x+1.1);
    light += 0.75*c.accent.rgb*exp(-sq(lane/0.27))+0.34*c.glow.rgb*exp(-sq((lane-0.07)/0.12));
    float sun = dot(r,c.toKey.xyz)-1;
    light += c.key.rgb*(2.6*exp(46*sun)+0.34*exp(6*sun));
    light += 0.30*c.hue.rgb*exp(-sq((lane+0.52)/0.20));
    return light+0.30*c.rim.rgb*exp(4*(dot(r,float3(-c.toKey.x,-0.8*c.toKey.y,c.toKey.z))-1));
}
}
