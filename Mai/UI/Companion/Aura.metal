#include "Companion.h"
#include "Shapes.h"

// One idea per genre. A half-size picture holds the fire, smoke and haze, in a
// layer behind the character and one in front. Strands and motes are real
// geometry, so they can pass behind an ear and come back around.
namespace stereo {
struct Canvas {
    float4 position [[position]];
    float2 clip;     // -1 to 1, y up
    float2 body;     // the character's space
    float2 crest;    // the emblem's, one unit to its edge
};

vertex Canvas canvasVertex(uint i [[vertex_id]], constant Uniforms &s [[buffer(1)]]) {
    float2 p = float2(i&1,i>>1)*2-1;
    Pose pose = reveal(s);
    float2 centre = crest(s);
    float radius = max(0.001,pose.radius*lens(s)*7.5/(7.5-pose.center.z));
    float2 body = (p-shift(s))/scale(s) + float2(0,0.026+0.027*s.move.x);
    return {float4(p,0,1),p,body,rotate2(0.035)*(p-centre)/radius};
}

struct Layers {
    float4 back [[color(0)]];
    float4 front [[color(1)]];
};

static Layers finish(float4 back, float4 front, Canvas a, constant Uniforms &s) {
    float edge = room(a.clip);
    float d = dither(a.position.xy)/255;
    back *= edge; front *= edge;
    back += d*ramp(back.a,0,0.02);
    front += d*ramp(front.a,0,0.02);
    return {saturate(back),saturate(front)};
}

// MARK: Fire

fragment Layers fireField(Canvas a [[stage_in]], constant Uniforms &s [[buffer(1)]], texture2d<float> noise [[texture(0)]]) {
    float age = s.emblem.w, wrap = s.aura.x, show = s.emblem.y;
    float2 p = a.body, e = a.crest;
    // Fire runs round the floor from the miniature's side. It burns out from
    // the root, so the last tongues lift off.
    float x = p.x/0.86;
    float bow = sqrt(max(0.0,1-x*x));
    float spread = ramp(1.65*wrap-0.30*(1-p.x),0.0,0.72);
    // Flames cool towards the edge of the surface. Fading them turns yellow to mud.
    float cold = 1.1*(1-room(a.clip*0.97)), gone = 1.5*ramp(age,1.74,2.42)+cold;
    float edge = ramp(1.10-abs(x),0.0,0.42);
    float foot = -0.50+0.13*bow;
    float tall = (1.04-0.20*x*x)*spread*edge;
    float far = blaze(noise,float2(p.x*0.60+5,(p.y-foot)*0.60),tall*0.68,0.31,age*0.62)-gone;
    float mid = blaze(noise,float2(p.x*0.80,(p.y-foot)*0.80),tall*0.72,0.73,age*0.80)-gone;
    float root = ramp(foot-p.y,-0.16,0.06);
    float4 back = flame(far*0.60,0.80,root);
    back = over(flame(mid*0.95,0.96,root),back);

    float sill = -0.55-0.15*bow;
    float low = (0.27+0.36*x*x*x*x)*spread*edge;
    float near = blaze(noise,float2(p.x*1.35+9,(p.y-sill)*1.35),low*1.35,0.17,age*1.05)-gone;
    float4 front = flame(near,0.95,ramp(sill-p.y,-0.13,0.03));
    float ground = exp(-sq((p.y+0.52)*4.6)-sq(p.x*1.15))*wrap;
    float air = exp(-dot(p*float2(1.0,0.9),p*float2(1.0,0.9))*1.5)*wrap;
    back = over(back,ink(float3(1,0.25,0.03),(0.50*ground+0.30*air)*(1-0.6*saturate(gone))));

    // The skull's own flames, rooted along the crown.
    float dome = -0.30+0.62*sqrt(max(0.0,1-sq(e.x/0.86)));
    float lick = (1.22-0.62*e.x*e.x)*show*ramp(age,0.12,0.42)*ramp(1.10-abs(e.x),0,0.45);
    float2 up = float2(e.x,e.y-dome+0.24)*0.50;
    float behind = blaze(noise,up*0.85+float2(3,0),lick*0.50,0.52,age*0.80)-cold;
    float crown = blaze(noise,up+float2(1,-0.03),lick*0.45,0.88,age*1.00)-cold;
    float low_ = ramp(-e.y,0.20,0.72);
    float4 skull = over(flame(crown,0.97,low_),flame(behind*0.62,0.84,low_));
    float2 o = e*float2(0.86,0.70)-float2(0,0.18);
    skull = over(skull,ink(float3(1,0.24,0.02),0.50*exp(-dot(o,o)*1.05)*show*(0.86+0.14*sin(19*age))));
    back = over(skull,back);
    // A few tongues curl up in front of the jaw and the cups.
    float jaw = -0.86+0.24*e.x*e.x;
    float cuff = blaze(noise,float2(e.x+7,e.y-jaw)*0.62,(0.13+0.42*e.x*e.x)*show*ramp(1.0-abs(e.x),0,0.35),0.41,age)-cold;
    front = over(front,flame(cuff,0.95,ramp(jaw-e.y,-0.20,0.04)));
    return finish(back,front,a,s);
}

// MARK: Smoke

// Smoke stretched along a slow turn around Mai, so it coils instead of boiling.
static float smoke(texture2d<float> noise, float2 p, float t, float seed) {
    float2 w = noise.sample(tiles,p*0.24+float2(seed,-0.06*t)).gr-0.5;
    p += w*0.42;
    float turn = atan2(p.y,p.x)/(2*M_PI_F), r = length(p);
    float2 q = float2(turn+0.34*log(r+0.12)+0.060*t+seed,r*0.72-0.05*t);
    float body = noise.sample(tiles,q*float2(1,1.7),level(0.5)).g;
    float curl = noise.sample(tiles,q*float2(2,2.6)+0.6*w+0.37,level(0.8)).r;
    float wisp = noise.sample(tiles,q*float2(3,6.5)+1.1*w,level(1.2)).b;
    return ramp(body*0.62+curl*0.46+0.16*(wisp-0.5),0.40,0.96);
}

fragment Layers smokeField(Canvas a [[stage_in]], constant Uniforms &s [[buffer(1)]], texture2d<float> noise [[texture(0)]]) {
    float age = s.emblem.w, wrap = s.aura.x, show = s.emblem.y, night = s.light.w;
    float2 p = a.body-float2(0.02,0.02), e = a.crest;
    // It pours from the bell and fills the room from there.
    float r = length(p*float2(0.92,1.0));
    float2 horn = a.body-anchor(s).xy;
    float reach = ramp(2.55*wrap-length(horn),0.0,0.95);
    float around = ramp(r,0.10,0.46)*(1-ramp(r,0.66,1.06))*reach;
    // Compared with the smoke a step closer to the horn, a fold is either lit
    // by it or lies in the shade of another.
    float2 lamp = -normalize(horn+1e-4)*0.075;
    float d = smoke(noise,p,age,0.20);
    float form = saturate(0.44+0.95*(d-smoke(noise,p+lamp,age,0.20)));
    float warm = exp(-dot(horn,horn)*2.6);
    float3 shade = mix(float3(0.30,0.40,0.90),float3(0.07,0.13,0.56),night);
    float3 lit_ = mix(float3(0.55,0.74,1),float3(1,0.80,0.50),warm);
    float4 back = ink(mix(shade,lit_,form*form*(3-2*form)),0.92*d*around);
    back = over(back,ink(float3(0.10,0.18,0.82),mix(0.10,0.30,night)*exp(-sq((r-0.50)/0.34))*reach));
    // Breath out of the horn.
    float2 b = e-float2(0.40,0.30);
    float2 h = b+float2(0.16*sin(2.1*b.y-2.6*age)*saturate(b.y),0);
    float n = noise.sample(tiles,h*float2(0.42,0.20)+float2(0.1,-0.34*age)).b;
    float plume = exp(-sq(h.x/(0.17+0.24*max(0.0,b.y))))*ramp(b.y,-0.10,0.25)*ramp(1.7-b.y,0,1.4);
    back = over(ink(mix(float3(1,0.76,0.36),float3(0.52,0.70,1),ramp(b.y,0.1,1.2)),plume*show*(0.20+0.85*n*n)),back);
    back = over(back,ink(float3(1,0.52,0.12),0.46*show*exp(-dot(e,e)*1.05)));
    float veil = smoke(noise,p*0.94+float2(0.05,-0.04),age*1.25,0.63)*ramp(p.y,-0.08,-0.36)*around;
    float4 front = ink(mix(shade,lit_,saturate(0.30+0.75*veil)),0.62*veil);
    return finish(back,front,a,s);
}

// MARK: Bass

// Pressure drawn in speaker mesh. Each kick swells the dots as it passes.
fragment Layers shockField(Canvas a [[stage_in]], constant Uniforms &s [[buffer(1)]], texture2d<float> noise [[texture(0)]]) {
    float age = s.emblem.w, wrap = s.aura.x, show = s.emblem.y;
    float2 g = rotate2(0.52)*a.clip*17.0;
    // Offset rows, like punched steel.
    g.x += 0.5*fmod(abs(floor(g.y)),2.0);
    float2 cell = floor(g)+0.5, d = g-cell;
    float2 centre = cell;
    centre.x -= 0.5*fmod(abs(floor(g.y)),2.0);
    float r = length(rotate2(-0.52)*centre/17.0-crest(s));
    float wave = 0, hot = 0;
    for (int i = 0; i < 4; i++) {
        float t = age-kicks[i];
        if (t < 0) continue;
        float w = (r-0.16-1.9*t+0.42*t*t);
        float power = exp(-1.05*t)*(i&1 ? 0.62 : 1);
        wave += power*(exp(-sq(w/0.105))+0.40*exp(-sq((w+0.24)/0.10)));
        hot += power*exp(-sq(w/0.055));
    }
    wave = min(wave,1.05)*show;
    float size = 0.50*sqrt(saturate(wave));
    float dot_ = 1-smoothstep(size-0.09,size+0.05,length(d));
    dot_ *= ramp(wave,0.02,0.12);
    float3 c = mix(float3(1,0.07,0.30),float3(1,0.34,0.05),ramp(r,1.35,0.35));
    c = mix(c,float3(1,0.86,0.44),saturate(hot*0.85));
    float4 back = ink(c,0.95*dot_);
    back = over(back,ink(float3(1,0.16,0.12),0.30*wave));
    float2 e = a.crest;
    back = over(back,ink(float3(1,0.22,0.07),(0.30+0.42*kick(age))*show*exp(-dot(e,e)*0.72)));
    back = over(back,ink(float3(1,0.13,0.14),0.42*wrap*exp(-sq((a.body.y+0.52)*4.6)-sq(a.body.x*1.2))*(0.4+kick(age))));
    return finish(back,0,a,s);
}

// MARK: Voice

fragment Layers voiceField(Canvas a [[stage_in]], constant Uniforms &s [[buffer(1)]], texture2d<float> noise [[texture(0)]]) {
    float age = s.emblem.w, wrap = s.aura.x, show = s.emblem.y;
    float2 p = a.body, e = a.crest;
    float haze = 0.72+0.56*noise.sample(tiles,p*float2(0.34,0.22)+float2(0.06*age,-0.09*age)).g;
    // Two follow spots swing in and cross on Mai.
    float4 back = 0;
    for (int k = -1; k <= 1; k += 2) {
        float swing = (0.40-0.62*(1-wrap))*k+0.07*sin(2.3*age+k);
        float2 q = p-float2(-0.92*k,1.62);
        q = rotate2(-swing)*q;
        float across = q.x/(-0.215*q.y);
        float cone = exp(-pow(abs(across),3.2))*(0.55+0.45*exp(-sq(across*2.1)));
        float fall = ramp(p.y,-0.60,-0.20)*(0.50+0.50*ramp(q.y,-2.1,-0.7));
        back = over(back,ink(k<0 ? float3(0.74,0.22,1) : float3(0.14,0.46,1),0.62*wrap*haze*cone*fall));
    }
    float pool = exp(-sq((p.y+0.53)*6.2)-sq(p.x*1.30));
    back = over(ink(mix(float3(0.78,0.22,1),float3(0.22,0.50,1),saturate(0.5+0.9*p.x)),0.66*pool*wrap),back);
    back = over(back,ink(float3(0.62,0.24,1),0.62*show*exp(-dot(e,e)*1.10)));
    return finish(back,0,a,s);
}

// MARK: Stave

fragment Layers staveField(Canvas a [[stage_in]], constant Uniforms &s [[buffer(1)]], texture2d<float> noise [[texture(0)]]) {
    float age = s.emblem.w, wrap = s.aura.x, show = s.emblem.y;
    float2 p = a.body, e = a.crest;
    float haze = 0.75+0.5*noise.sample(tiles,p*0.5+float2(0,-0.12*age)).r;
    float4 back = ink(float3(1,0.58,0.15),0.46*wrap*exp(-dot(p,p)*2.0)*haze);
    back = over(back,ink(float3(1,0.58,0.12),0.56*show*exp(-dot(e,e)*1.15)));
    return finish(back,0,a,s);
}

// MARK: Storm

fragment Layers stormField(Canvas a [[stage_in]], constant Uniforms &s [[buffer(1)]], texture2d<float> noise [[texture(0)]]) {
    float age = s.emblem.w, wrap = s.aura.x, show = s.emblem.y;
    float2 p = a.body, e = a.crest;
    float flash = strike(age);
    // Charged air. Every strike lights a different side of it.
    float2 w = noise.sample(tiles,p*0.26+float2(0.05*age,0.08*age)).rg-0.5;
    float cloud = noise.sample(tiles,p*0.36+0.16*w+float2(0,0.10*age)).g;
    float turn = 6.28*hash(uint(age*flashes)+77u);
    float lean = 0.5+0.5*dot(normalize(p+1e-4),float2(cos(turn),sin(turn)));
    float r = length(p*float2(0.92,1.04));
    float d = exp(-sq((r-0.34)/0.46))*(0.55+0.60*ramp(cloud,0.15,0.90));
    float power = 0.34+1.15*flash*lean;
    float3 c = mix(float3(0.30,0.12,0.98),float3(0.10,0.58,1),saturate(0.10+0.9*flash*lean+0.35*p.y));
    float4 back = ink(c,0.72*wrap*d*power);
    back = over(back,ink(float3(0.08,0.44,1),show*(0.50+0.36*flash)*exp(-dot(e,e)*1.05)));
    back = over(back,ink(float3(0.12,0.40,1),(0.20+0.55*flash)*wrap*exp(-sq((p.y+0.53)*5.6)-sq(p.x*1.25))));
    return finish(back,0,a,s);
}

// MARK: Mirror ball

fragment Layers mirrorField(Canvas a [[stage_in]], constant Uniforms &s [[buffer(1)]], texture2d<float> noise [[texture(0)]]) {
    float age = s.emblem.w, wrap = s.aura.x, show = s.emblem.y;
    float2 e = a.crest, p = a.body;
    float r = length(e), v = atan2(e.y,e.x)/(2*M_PI_F);
    float haze = 0.45+1.0*noise.sample(tiles,p*0.42+float2(0.10*age,-0.05*age)).r;
    // Shafts in the haze: two sets of facets turning against each other.
    float n = noise.sample(tiles,float2(v*3.0+0.050*age,0.31),level(0.5)).a;
    float m = noise.sample(tiles,float2(v*4.0-0.034*age,0.77),level(0.5)).a;
    float shaft = pow(saturate(n*0.86+m*0.50-0.24),5.0)*3.4;
    float hue = fract(v*4.0+0.12*age);
    float3 c = 0.5+0.5*cos(2*M_PI_F*(hue+float3(0.0,0.62,0.30)));
    c = mix(float3(1,0.26,0.72),c,0.62);
    float fall = ramp(r,0.55,0.95)*exp(-r*0.17)*ramp(1.15*wrap*7.0-r,0.0,2.4);
    float4 back = ink(c,saturate(shaft)*haze*fall*0.80);
    // The same facets land on the wall and the floor.
    float3 from = anchor(s)+float3(0,0,0.55);
    float3 wall = float3(p.x*1.16,p.y*1.16,-1.15);
    if (p.y < -0.42) wall = float3(p.x,-0.55,mix(0.9,-1.15,ramp(p.y,-0.78,-0.42)));
    float4 f = facets(wall-from,age);
    f.w *= ramp(abs(p.y+0.42),0.0,0.10);
    back = over(ink(f.rgb,f.w*0.80*wrap*(p.y < -0.42 ? 0.8 : 1)),back);
    back = over(back,ink(float3(1,0.30,0.78),0.54*show*exp(-dot(e,e)*0.72)));
    float star = exp(-abs(e.x*e.y)*26-r*0.85);
    back = over(ink(float3(1,0.86,0.96),0.62*star*show*(0.7+0.3*sin(9*age))),back);
    return finish(back,0,a,s);
}

// MARK: Aurora

fragment Layers auroraField(Canvas a [[stage_in]], constant Uniforms &s [[buffer(1)]], texture2d<float> noise [[texture(0)]]) {
    float age = s.emblem.w, wrap = s.aura.x, show = s.emblem.y;
    float2 p = a.body, e = a.crest;
    float4 back = 0;
    for (int i = 0; i < 3; i++) {
        float k = float(i), t = age*0.34+k*3.7;
        // A hanging curtain. Its hem wanders, and the pleats follow the hem.
        float fold = noise.sample(tiles,float2(p.x*0.21+0.045*t+k*0.37,0.13*k+0.03*t)).g-0.5;
        float hem = -0.34+0.31*k+0.82*fold+0.07*sin(p.x*3.1+1.9*t+k);
        float x = p.x+1.15*fold;
        float rays = noise.sample(tiles,float2(x*1.35+0.05*t,0.5+0.018*p.y+0.21*k)).a;
        rays = 0.30+1.25*pow(rays,1.7);
        float y = p.y-hem;
        float tall = 0.42+0.34*rays;
        float sheet = ramp(y,-0.035,0.065)*exp(-max(0.0,y)/tall*1.55);
        float3 c = mix(float3(0.10,1,0.52),float3(0.10,0.72,0.96),ramp(y,0.05,0.36));
        c = mix(c,float3(0.55,0.22,1),ramp(y,0.24,0.74));
        c = mix(c,float3(0.90,1,0.90),0.55*exp(-sq(y/0.06))*rays);
        float grow = ramp(wrap*2.1-0.30*k-0.35*abs(p.x-0.2),0.0,0.9);
        back = over(back,ink(c,sheet*rays*grow*(0.86-0.17*k)));
    }
    float2 m = e+float2(0.18,0.0);
    back = over(back,ink(float3(0.46,0.55,1),0.52*show*exp(-dot(m,m)*0.80)));
    back = over(back,ink(float3(0.09,0.70,0.60),0.34*wrap*exp(-sq((p.y+0.52)*5.5)-sq(p.x*1.25))));
    return finish(back,0,a,s);
}

// MARK: Wings

fragment Layers wingsField(Canvas a [[stage_in]], constant Uniforms &s [[buffer(1)]], texture2d<float> noise [[texture(0)]]) {
    float age = s.emblem.w, wrap = s.aura.x, show = s.emblem.y;
    float2 p = a.body-float2(0,0.05), e = a.crest;
    float r = length(p), v = atan2(p.y,p.x)/(2*M_PI_F);
    float beat = exp(-sq((age-0.86)*8))+0.7*exp(-sq((age-1.14)*8))+0.8*exp(-sq((age-1.72)*8));
    float rays = noise.sample(tiles,float2(v*3+0.020*age,0.43),level(1)).r*noise.sample(tiles,float2(v*5-0.028*age,0.11),level(1)).a;
    float halo = exp(-sq(r/0.64))*(0.70+0.95*rays)+0.9*exp(-sq((r-0.60)/0.26))*rays;
    float3 c = mix(float3(1,0.76,0.42),float3(1,0.30,0.42),ramp(r,0.35,1.0));
    float4 back = ink(c,wrap*halo*(0.60+0.20*beat));
    back = over(back,ink(float3(1,0.22,0.36),(0.52+0.20*beat)*show*exp(-dot(e,e)*1.10)));
    return finish(back,0,a,s);
}

// MARK: Meadow

fragment Layers meadowField(Canvas a [[stage_in]], constant Uniforms &s [[buffer(1)]], texture2d<float> noise [[texture(0)]]) {
    float age = s.emblem.w, wrap = s.aura.x, show = s.emblem.y;
    float2 p = a.body, e = a.crest;
    // Dusk settles low, with mist drifting through it.
    float mist = noise.sample(tiles,p*float2(0.22,0.62)+float2(0.09*age,0.03*age)).g;
    mist *= 0.6+0.8*noise.sample(tiles,p*float2(0.40,0.95)-float2(0.07*age,0)).r;
    float low = exp(-sq((p.y+0.42)*2.3)-sq(p.x*1.02));
    float3 c = mix(float3(1,0.60,0.12),float3(0.36,0.66,0.18),ramp(p.y,-0.40,0.22));
    float4 back = ink(c,wrap*low*(0.30+0.55*mist));
    back = over(back,ink(float3(1,0.58,0.12),0.56*show*exp(-dot(e,e)*1.10)));
    return finish(back,0,a,s);
}

// MARK: Sun

static float sunrise(constant Uniforms &s) { return -0.40+0.56*s.aura.x; }

fragment Layers sunField(Canvas a [[stage_in]], constant Uniforms &s [[buffer(1)]], texture2d<float> noise [[texture(0)]]) {
    float age = s.emblem.w, wrap = s.aura.x, show = s.emblem.y;
    float2 p = a.body, e = a.crest;
    // Hot air rises in flat waves around the sun.
    float r = length(p-float2(0,sunrise(s)));
    float air = noise.sample(tiles,p*float2(0.18,0.62)+float2(0.02*age,-0.36*age)).g;
    air = 0.74+0.50*air;
    float3 c = mix(float3(1,0.62,0.12),float3(1,0.26,0.06),ramp(r,0.5,1.1));
    float4 back = ink(c,0.86*wrap*exp(-sq(max(0.0,r-0.56*ramp(wrap,0.0,0.85))/0.27))*air);
    back = over(back,ink(float3(1,0.34,0.06),0.50*wrap*exp(-sq((p.y+0.53)*5.0)-sq(p.x*1.2))));
    back = over(back,ink(float3(1,0.56,0.10),0.50*show*exp(-dot(e,e)*1.05)));
    return finish(back,0,a,s);
}

// MARK: On the stage

struct Sheet { float4 position [[position]]; float2 uv; };

vertex Sheet sheetVertex(uint i [[vertex_id]]) {
    float2 p = float2(i&1,i>>1)*2-1;
    return {float4(p,0.985,1),p*float2(0.5,-0.5)+0.5};
}

fragment float4 sheetColour(Sheet a [[stage_in]], texture2d<float> layer [[texture(0)]]) {
    float4 c = layer.sample(soft,a.uv,level(0));
    c += dither(a.position.xy)/255*ramp(c.a,0,0.02);
    return saturate(c);
}

// MARK: Strands

static float room(float4 position, constant Uniforms &s) {
    return room(position.xy*(s.ground.w/0.84)-1);
}

struct Strand {
    float4 position [[position]];
    float2 uv;
    float4 ink;
    float core;
};

// Some parts keep their own time. When the reveal is cut short they still have
// to go with it.
static float leaving(constant Uniforms &s) { return s.emblem.y*ramp(s.aura.x,0.0,0.25); }

struct Bead { float3 at; float width, light, heat; float3 ink; };

// Where a random point on the shell lies. Most of them face the camera.
static float3 landing(uint seed, constant Uniforms &s) {
    float a = (hash(seed)-0.5)*4.4, b = (hash(seed+1)-0.40)*2.0;
    return shell(s)*float3(sin(a)*cos(b),sin(b),cos(a)*cos(b))*0.985+float3(0,-0.03,0);
}

// A point on the shell, a step along the coat from another.
static float3 creep(float3 p, float a, float far, constant Uniforms &s) {
    float3 r = shell(s), n = normalize(p/r), side = normalize(cross(float3(0,1,0.01),n));
    return normalize(n+far*(cos(a)*side+sin(a)*cross(n,side)))*r;
}

static float crackle(float u, uint seed, float cells) {
    float x = u*cells, i = floor(x);
    return mix(hash(seed+uint(i)),hash(seed+uint(i)+1u),x-i)-0.5;
}

static float3 bolt(float3 from, float3 to, float3 bow, float u, uint seed, float jag) {
    float3 j = float3(crackle(u,seed+40,6),crackle(u,seed+80,6),0)
             + 0.30*float3(crackle(u,seed+140,15),crackle(u,seed+190,15),0)
             + 0.09*float3(crackle(u,seed+240,30),crackle(u,seed+320,30),0);
    return mix(from,to,u) + bow*(4*u*(1-u)) + j*(2*jag*saturate(7*u)*saturate(7*(1-u)));
}

constant uint blades = 60;

static Bead strand(uint id, uint k, float u, constant Uniforms &s) {
    float age = s.emblem.w, wrap = s.aura.x;
    Bead b;
    b.light = 0; b.width = 0; b.heat = 0; b.ink = 1; b.at = 0;
    if (id == classical) {
        float2 span = staveSpan(age);
        float line = float(k)-2;
        b.at = stave(u,line,s);
        float on = ramp(u,span.x-0.02,span.x+0.11)*ramp(span.y+0.01-0.006*abs(line),u,u+0.05);
        float glint = exp(-sq((fract(u*1.6-1.25*age+0.02*line)-0.5)*7));
        float tip = exp(-sq((u-span.y)*13));
        b.width = 0.0052*(1+0.8*tip);
        b.heat = 0.30+0.75*glint+1.2*tip;
        b.light = on*(0.74+0.26*ramp(b.at.z,-0.5,0.4))*ramp(u,0.0,0.05)*leaving(s);
        b.ink = float3(1,0.62,0.14);
    } else if (id == electronic) {
        // A strike lives for a few frames, then finds another way down. Three
        // leap from the miniature, three fork off them, the rest crawl the coat.
        uint main = k < 6 ? k%3u : k;
        float clock = age*(6.0+1.7*hash(main+71u))+hash(main+9u), t = fract(clock);
        uint seed = main*131u+uint(clock)*977u;
        float jag = 0.100*(1+0.4*t);
        if (k < 6) {
            float3 from = anchor(s)+float3(main == 2 ? 0.02 : -0.05,-0.06,0);
            float3 to = main == 2 ? float3(0.98-0.35*hash(seed),-0.60,0.30)
                                  : shell(s)*normalize(float3(0.9-1.5*hash(seed+1u),0.95,0.55))*0.96;
            float3 bow = float3(0.14*(hash(seed+2u)-0.3),0.10,0.12);
            b.at = bolt(from,to,bow,u,seed,jag);
            b.width = 0.0105*(1-0.45*u)*(1-0.5*t)*(0.75+0.5*hash(seed+uint(u*30)+900u));
            if (k >= 3) {
                float3 root = bolt(from,to,bow,0.42+0.3*hash(seed+4u),seed,jag);
                float3 tip = root+float3(0.65*(hash(seed+6u)-0.35),-0.20-0.34*hash(seed+7u),0.1);
                b.at = bolt(root,tip,0,u,seed+500u,0.048);
                b.width = 0.0068*(1-0.75*u)*(1-0.5*t);
            }
        } else {
            float3 from = landing(seed,s), to = creep(from,6.28*hash(seed+5u),0.75+0.5*hash(seed+8u),s);
            b.at = bolt(from,to,0.09*normalize(from+to),u,seed,0.060);
            b.width = 0.0066*(1-0.7*abs(2*u-1))*(1-0.5*t);
        }
        float flicker = 0.75+0.25*sin(95*age+k);
        b.light = (k < 6 ? 2.6 : 1.9)*exp(-3.2*t)*flicker*wrap*step(hash(seed+17u),0.90);
        b.light *= ramp(1.0-u,-0.1,0.06)*ramp(12*t,u-0.35,u);
        b.heat = 1.4;
        b.ink = mix(float3(0.04,0.46,1),float3(0.42,0.16,1),k < 6 ? 0.20 : hash(seed+23u))*mix(0.86,1.0,s.light.w);
    } else if (id == hipHop) {
        // The kick rolls out over the floor.
        float t = age-kicks[k], a = u*2*M_PI_F;
        float grow = t<0 ? 0 : 1-exp(-2.1*t);
        float r = 0.40+0.92*grow;
        b.at = float3(r*sin(a),-0.515-0.20*r*cos(a),0.62*r*cos(a));
        b.light = t<0 ? 0 : exp(-1.9*t)*(k&1u ? 0.6 : 1.0)*ramp(t,0,0.06)*leaving(s);
        b.width = 0.0135*(1-0.5*grow);
        b.heat = 0.55;
        b.ink = mix(float3(1,0.40,0.06),float3(1,0.06,0.26),grow);
    } else if (id == folk && k < blades) {
        // Long grass, rooted in a ring and leaning with the breeze.
        float a = (float(k)+0.8*hash(k+3u))/float(blades)*2*M_PI_F;
        float ring_ = 1.0+0.42*hash(k+100u);
        float3 root = float3(0.66*ring_*sin(a),0,0.50*ring_*cos(a));
        root.y = -0.525-0.20*root.z;
        float tall = (0.34+0.46*hash(k+200u))*mix(1.0,0.42,ramp(root.z,-0.1,0.35));
        float grow = ramp(wrap*1.7-0.7*hash(k+300u),0.0,0.95);
        float wind = 0.17*sin(2.1*age+2.4*root.x+k*0.3)+0.09*sin(3.7*age+k);
        float bend = (0.16*(hash(k+400u)-0.5)*2+wind)*u*u;
        b.at = root+tall*grow*float3(bend,u*(1-0.10*abs(bend)),0.10*bend);
        // Half of them carry an ear of barley.
        float ear = (k&1u) ? exp(-sq((u-0.90)/0.085)) : 0;
        b.width = 0.0095*(1-0.82*u)+0.014*ear*(0.72+0.28*cos(u*150));
        b.heat = -0.6;
        b.light = 0.95*ramp(grow,0.0,0.2)*ramp(u,-0.02,0.16);
        b.ink = mix(mix(float3(0.10,0.36,0.14),float3(0.52,0.72,0.16),u),float3(1,0.74,0.24),max(ear,0.55*u*u));
    } else if (id == folk) {
        uint i = k-blades;
        b.at = firefly(i,age-0.42*(1-u),s);
        b.width = 0.0062*u*(1+1.6*ramp(u,0.86,1.0));
        b.heat = 0.5*u;
        b.light = wrap*u*u*0.9;
        b.ink = float3(1,0.76,0.16);
    }
    return b;
}

vertex Strand strandVertex(uint i [[vertex_id]], uint k [[instance_id]], constant Uniforms &s [[buffer(1)]],
                           constant uint2 &span [[buffer(2)]]) {
    uint id = uint(s.emblem.x);
    float u = float(i>>1)/float(span.x), side = (i&1) ? 1 : -1;
    float step_ = 1/float(span.x);
    Bead b = strand(id,k,u,s);
    float4 here = project(b.at,s);
    float2 a = project(strand(id,k,max(0.0,u-step_),s).at,s).xy, c = project(strand(id,k,min(1.0,u+step_),s).at,s).xy;
    float2 along = c-a;
    along *= rsqrt(max(dot(along,along),1e-10));
    float w = max(b.width,0.0)*scale(s), reach = w+1.5*s.ground.w;
    here.xy += float2(-along.y,along.x)*reach*side;
    // The first draw shows the far half, the second the near one.
    float near = ramp(b.at.z,-0.012,0.012);
    b.light *= span.y ? near : 1-near;
    here.z = max(here.z,0.001);
    return {here,float2(side*reach,w),float4(b.ink,b.light),b.heat};
}

fragment float4 strandColour(Strand a [[stage_in]], constant Uniforms &s [[buffer(1)]]) {
    float d = abs(a.uv.x), w = a.uv.y, aa = 0.8*s.ground.w;
    a.ink.a *= room(a.position,s);
    float body = 1-smoothstep(w-aa,w+aa,d);
    if (a.core < 0) return ink(a.ink.rgb*(0.80+0.35*a.uv.x/max(w,0.0001)),body*a.ink.a);
    // A white core shows against the night. By day it needs the colour.
    float hot = saturate(a.core)*mix(a.core > 1 ? 0.8 : 0.30,1.0,s.light.w)*(1-0.5*sq(d/max(w,0.0001)));
    return ink(mix(a.ink.rgb,float3(1,0.98,0.93),saturate(hot)),body*a.ink.a);
}

struct Bloom {
    float4 position [[position]];
    float2 at, clip;
    float4 size [[flat]];  // length, width, share in front, white core
    float4 ink [[flat]];
};

constant uint links = 30;

// The glow of a strand, painted into the field as a chain of capsules. The
// brightest wins where they meet, so the joints don't show.
vertex Bloom bloomVertex(uint i [[vertex_id]], uint k [[instance_id]], constant Uniforms &s [[buffer(1)]]) {
    uint id = uint(s.emblem.x);
    float u = float(k%links)/links;
    Bead a = strand(id,k/links,u,s), b = strand(id,k/links,u+1.0/links,s);
    float2 from = project(a.at,s).xy, to = project(b.at,s).xy;
    float2 along = to-from;
    float reach = length(along), light = 0.5*(a.light+b.light), w = 0.5*(a.width+b.width)*scale(s);
    if (a.heat < 0 || light < 0.004) return {float4(0,0,2,1),0,0,0,0};
    along /= max(reach,1e-5);
    // A firefly lights up the air around its head.
    if (id == folk) w *= 1+2.4*ramp(u,0.84,0.96);
    float skirt = 11*w;
    float2 at = float2((i&1) ? reach+skirt : -skirt,(i>>1) ? skirt : -skirt);
    float2 p = from+along*at.x+float2(-along.y,along.x)*at.y;
    float near = ramp(0.5*(a.at.z+b.at.z),-0.03,0.03);
    return {float4(p,0,1),at,p,float4(reach,w,near,a.heat > 1 ? mix(0.88,1.0,s.light.w) : 0),float4(a.ink,min(light,1.6)*(0.45+0.55*saturate(a.heat)))};
}

fragment Layers bloomColour(Bloom a [[stage_in]]) {
    float2 q = float2(a.at.x-clamp(a.at.x,0.0,a.size.x),a.at.y);
    float d = length(q)/a.size.y;
    a.ink.a *= room(a.clip);
    float4 c = ink(a.ink.rgb,(0.72*exp(-d*0.62)+0.40*exp(-d*0.24))*ramp(11.0,d,d+6.0)*a.ink.a);
    c = max(c,ink(mix(a.ink.rgb,float3(0.96,0.99,1),a.size.w),(1-smoothstep(0.45,1.15,d))*a.ink.a)*float(a.size.w > 0));
    return {c*(1-a.size.z),c*a.size.z};
}

// MARK: Motes

struct Mote {
    float4 position [[position]];
    float2 uv;
    float4 ink;
    float heat;
    uint kind [[flat]];
};

vertex Mote moteVertex(uint i [[vertex_id]], uint k [[instance_id]], constant Uniforms &s [[buffer(1)]],
                       constant uint2 &span [[buffer(2)]]) {
    uint id = uint(s.emblem.x);
    float age = s.emblem.w, wrap = s.aura.x;
    float2 corner = float2(i&1,i>>1)*2-1;
    float a = hash(k*11u+1u), b = hash(k*11u+2u), c = hash(k*11u+3u), d = hash(k*11u+4u);
    float3 at = 0;
    float2 axis = float2(0,1), size = 0.01;
    float4 ink_ = float4(1);
    float heat = 1;
    uint kind = spark;
    if (id == rock) {
        // Embers ride the updraft, cooling as they go.
        float rate = 0.62+0.75*b, clock = age*rate+a*3, t = fract(clock);
        uint life = uint(clock)*53u+k;
        float turn = hash(life+7u)*2*M_PI_F;
        bool small = k%4u == 0;
        float3 from = small ? anchor(s)+float3(0.30*(hash(life)-0.5),0.10,-0.1) : float3(0.78*sin(turn),-0.46,0.58*cos(turn));
        float h = (small ? 0.45 : 1.25)*t*(1.35-0.35*t)*(0.55+0.6*c);
        float swirl = 6.0*t+6.28*d+1.2*age;
        float2 drift = float2(0.13*sin(swirl)+0.05*sin(2.7*swirl),0.10*cos(swirl))*(0.35+t);
        at = from+float3(drift.x,h,drift.y);
        axis = normalize(float2(0.13*cos(swirl)*6*(0.35+t),1.25));
        size = float2(0.0058,0.0145)*(0.55+0.95*c)*(1-0.55*t);
        ink_ = float4(mix(float3(1,0.64,0.14),float3(1,0.13,0.01),t),ramp(t,0,0.08)*ramp(1-t,0,0.4)*(small ? s.emblem.y : wrap)*(0.62+0.38*sin(31*age+k)));
        heat = 1.3*(1-t);
    } else if (id == jazz) {
        // Gold dust stirred by the smoke.
        float turn = a*6.28+(0.34+0.42*b)*age;
        at = float3((0.55+0.42*c)*sin(turn),-0.42+1.02*d+0.07*sin(1.7*age+k)+0.05*age,(0.50+0.3*c)*cos(turn));
        float twinkle = pow(0.5+0.5*sin((5+4*b)*age+k*2.1),3.0);
        kind = k%5u == 0 ? star : lamp;
        size = kind == star ? 0.046*(0.6+0.6*c) : 0.0125*(0.55+0.8*c);
        ink_ = float4(1,0.68,0.20,wrap*(0.14+0.86*twinkle));
    } else if (id == ambient) {
        // Star dust falls so slowly it seems to hang.
        float fall = fract(a+0.055*age*(0.6+b));
        at = float3(1.75*(b-0.5),0.86-1.5*fall,1.3*(c-0.5));
        float twinkle = 0.30+0.70*sq(sin((1.6+2.2*d)*age+k*1.7));
        kind = k%4u == 0 ? star : lamp;
        size = kind == star ? 0.050*(0.45+0.9*d) : 0.0085*(0.6+0.9*d);
        ink_ = float4(mix(float3(0.70,0.80,1),float3(0.62,1,0.86),c),wrap*twinkle*ramp(fall,0,0.12)*ramp(1-fall,0,0.2));
    } else if (id == electronic) {
        // Sparks thrown off where the arcs land.
        float rate = 2.2+1.6*b, clock = age*rate+a, t = fract(clock);
        uint life = uint(clock)*53u+k;
        float3 from = landing(life*3u,s);
        float3 v = normalize(from)*0.55+float3(0.5*(hash(life)-0.5),0.55*hash(life+2u),0.2);
        at = from+v*t*0.62-float3(0,0.62*t*t,0);
        axis = normalize(v.xy*0.62-float2(0,1.24*t)+1e-4);
        size = float2(0.0042,0.019)*(1-0.7*t);
        ink_ = float4(mix(float3(0.62,0.95,1),float3(0.42,0.34,1),t),wrap*(1-t)*step(c,0.8));
    } else if (id == rap) {
        // A voice print around the body, low in front and high behind.
        float turn = (float(k)+0.5)/float(72)*2*M_PI_F;
        float3 r = shell(s)*float3(1.27,1,1.30);
        at = float3(r.x*sin(turn),-0.02-0.36*cos(turn),r.z*cos(turn));
        float phrase = turn*2.0-5.2*age;
        float talk = 0.5+0.5*sin(phrase*2.3)*sin(phrase*0.9+1.3);
        float level_ = 0.18+0.82*talk*(0.55+0.45*sin(k*2.4+13*age))*(0.7+0.3*sin(9*age));
        float on = ramp(1.9*wrap-0.9*(0.5-0.5*cos(turn-1.1)),0.0,0.8);
        size = float2(0.0115,0.013+0.170*sq(saturate(level_))*on);
        kind = bar;
        float3 hue = mix(float3(0.62,0.16,1),float3(1,0.20,0.74),ramp(sin(turn+1.4*age),-0.7,0.6));
        hue = mix(hue,float3(0.12,0.70,1),ramp(sin(turn+2.4+1.4*age),0.35,1.0));
        ink_ = float4(hue,on*(0.66+0.34*ramp(at.z,-0.5,0.4)));
        heat = 0.35+0.5*level_;
    } else if (id == soul) {
        if (k < 56) {
            // Wings of light. Flight feathers hang from the arm and fan out at
            // the hand, with a short, bright row laid over the bone.
            float side = k < 28 ? -1 : 1;
            uint j = k%28u;
            float open = ramp(wrap*1.30-0.010*float(j),0.0,0.92);
            float beat = 0.085*sin(4.4*age-0.9)*open;
            float2 shoulder = float2(0.27,0.02), wrist = float2(0.27+0.23*open,0.02+(0.43+beat)*open), hand = wrist+float2(0.05,0.13)*open;
            float2 root;
            float v, reach, f;
            if (j < 10) {
                f = float(j)/9;
                root = mix(wrist,hand,f);
                v = mix(0.30,1.46,f)+0.8*beat;
                reach = 0.38+0.16*sin(M_PI_F*saturate(0.10+0.72*f));
            } else if (j < 19) {
                f = float(j-10)/8;
                root = mix(shoulder,wrist,f);
                v = mix(-1.02,0.20,f)+0.5*beat;
                reach = 0.31+0.08*f;
            } else {
                f = float(j-19)/8;
                root = f < 0.7 ? mix(shoulder,wrist,f/0.7) : mix(wrist,hand,(f-0.7)/0.3);
                v = mix(-0.92,1.26,f*f)+0.6*beat;
                reach = 0.21;
            }
            v = mix(-1.35,v,open);
            axis = float2(side*cos(v),sin(v));
            root.x *= side;
            size = float2(j < 19 ? 0.052 : 0.044,0.5*reach*(0.45+0.55*open));
            at = float3(root+axis*size.y,-0.34);
            kind = feather;
            float3 tone = mix(float3(1,0.66,0.32),float3(1,0.45,0.48),j < 10 ? f : 0.3*f);
            ink_ = float4(tone,0.96*ramp(wrap,0.02,0.35));
            heat = side*(j < 19 ? 0.55 : 0.95);
        } else {
            // A few come loose and rock their way down.
            float t = saturate((age-0.72-0.5*a)/(1.75+0.3*b));
            float rockabye = sin(5.2*age+6.28*c);
            at = float3((k&1u ? 1 : -1)*(0.38+0.42*b)+0.15*rockabye,0.58-0.98*t,(d-0.35)*1.3);
            axis = normalize(float2(1.1*cos(5.2*age+6.28*c),0.45+0.35*rockabye));
            size = float2(0.030,0.072)*(0.75+0.5*d);
            kind = feather;
            ink_ = float4(1,0.80,0.70,ramp(t,0,0.10)*ramp(1-t,0,0.25)*wrap);
            heat = 0.95;
        }
    } else if (id == folk) {
        at = firefly(k,age,s);
        float blink = 0.55+0.45*sin(3.1*age+k*1.9);
        kind = lamp;
        size = 0.021*(0.8+0.3*blink);
        ink_ = float4(1,0.80,0.22,wrap*(0.55+0.45*blink));
    } else if (id == classical) {
        // Notes ride the stave.
        float2 run = staveSpan(age);
        float u = 0.17+0.77*(float(k)+0.35*a)/11;
        float line = float(int(b*5))-2;
        at = stave(u,line,s);
        axis = float2(0.10,1);
        kind = note;
        float on = ramp(run.y-u,0.0,0.07)*ramp(u-run.x,0.0,0.10);
        size = 0.082*(0.6+0.4*on);
        ink_ = float4(1,0.60,0.12,on*(0.70+0.30*ramp(at.z,-0.5,0.3))*leaving(s));
        heat = 0.7+exp(-sq((run.y-u-0.06)*14));
    } else if (id == percussion) {
        if (k < 25) {
            // A carved sun comes up behind Mai. Its rays step out on the clave.
            float clave = exp(-sq((age-0.80)*9))+exp(-sq((age-1.06)*9))+exp(-sq((age-1.42)*9));
            float round_ = 0.58*ramp(wrap,0.0,0.85);
            at = float3(0,sunrise(s),-0.62);
            ink_ = float4(1,1,1,ramp(wrap,0.03,0.30));
            kind = disc;
            size = round_;
            if (k < 24) {
                float v = float(k)/24*2*M_PI_F+0.10*age;
                axis = float2(cos(v),sin(v));
                bool longer = (k&1u) == 0;
                float out = ramp(wrap*1.5-0.4*hash(k+3u),0.1,1.0);
                size = float2(longer ? 0.070 : 0.062,(longer ? 0.165 : 0.110)*out);
                at.xy += axis*(round_+0.035+0.035*clave+size.y);
                ink_.rgb = longer ? float3(1,0.70,0.06) : (k&2u) ? float3(1,0.17,0.10) : float3(0.06,0.62,0.27);
                // The lowest rays are still below the horizon.
                ink_.a *= ramp(at.y,-0.62,-0.34);
                kind = ray;
                heat = ramp(axis.x*0.7-axis.y*0.7,-0.5,0.5);
            }
        } else {
            // Seeds and paper shaken loose on the clave.
            float shot = float(k%3u);
            float t = (age-0.62-0.32*shot-0.10*a)/(1.05+0.35*b);
            float v = (a-0.5)*3.0+0.35, power = 0.62+0.5*c;
            at = anchor(s)+float3(sin(v)*power*t*1.3-0.55*t,(0.75+0.35*d)*t-1.75*t*t,(d-0.6)*0.9*t);
            float flip = sin(13*age*(0.7+0.5*b)+k);
            axis = float2(cos(5*age+k),sin(5*age+k));
            kind = petal;
            size = float2(0.011+0.010*abs(flip),0.024)*(0.8+0.5*d);
            float pick = hash(k*11u+9u);
            ink_ = float4(pick<0.36 ? float3(1,0.74,0.06) : pick<0.70 ? float3(1,0.16,0.10) : float3(0.06,0.66,0.26),
                          t<0 || t>1 ? 0 : ramp(t,0,0.06)*ramp(1-t,0,0.3)*s.emblem.y);
            heat = flip;
        }
    }
    float4 p = project(at,s);
    float grow = scale(s)*7.5/(7.5-at.z);
    float pad = kind == bar || kind == note || kind == feather || kind == petal ? 1.35 : 3.2;
    float2 half_ = size*grow;
    if (kind == ray || kind == disc) pad = 1.12;
    if (kind == bar) half_ += 0.030*grow;
    else half_ *= pad;
    p.xy += float2(axis.y,-axis.x)*(corner.x*half_.x)+axis*(corner.y*half_.y);
    if ((at.z >= 0 ? 1u : 0u) != span.y || ink_.a < 0.004) p = float4(0,0,2,1);
    p.z = max(p.z,0.001);
    float2 uv = kind == bar ? corner*(size+0.030)/0.0115 : corner*pad;
    if (kind == bar) heat = size.y/0.0115;
    return {p,uv,ink_,heat,kind};
}

fragment float4 moteColour(Mote a [[stage_in]], constant Uniforms &s [[buffer(1)]]) {
    a.ink.a *= room(a.position,s);
    return shape(a.kind,a.uv,a.ink,a.heat,s.light.w,s.emblem.w);
}
}
