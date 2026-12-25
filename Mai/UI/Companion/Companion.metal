#include "Space/Starlight.h"
#include "Rump.h"
#include "Spine.h"

namespace stereo {
constant uint fibre = 4;

struct Sample { half4 point, normal; };

struct Surface {
    float4 position [[position]];
    float3 rest;
    half3 n;
    half light;
    half grain;
    half coverage;
    uint material [[flat]];
    float3 glow [[function_constant(shines)]];  // carries the position until the light is known
};

// Section radius, length along the bend, then their two derivatives.
// Hermite joins keep a round tip, a narrow shaft and a tangent at the cheek.
constant float4 profile[] = {
    {0,      0.258, 0.066,  0},
    {0.053,  0.226, 0.018, -0.066},
    {0.064,  0.129, 0.012, -0.110},
    {0.081,  0.025, 0.041, -0.078},
    {0.138,  0,     0.0345, 0}
};

// Offsets are measured in head space. Add their partials to the pose
// Jacobian so a hair and the surface it grows from travel together.
static void trunk(float3 p, constant Uniforms &s, thread float3 &q,
                  thread float3 &dx, thread float3 &dy, bool bends = true) {
    float2 xy = p.xy - float2(0,0.395);
    float2 radii = float2(0.126, xy.y < 0 ? 0.133 : 0.150);
    float2 uv = xy / radii;
    float r2 = dot(uv, uv);
    float falloff = max(0.0, 1.0 - r2);
    float cube = falloff*falloff*falloff;
    float3 delta = float3(0, -0.046, 0.107) * s.move.y;
    float2 gradient = -2.0*cube*(0.6 + 17.0*r2)*uv/radii;
    float3 move = delta*(falloff*cube*(1.0 + 3.4*r2));
    float3 du = delta*gradient.x, dv = delta*gradient.y;

    float reach = s.trunk.z;
    float2 p0 = p.xy - float2(0,0.341);
    float r = max(0.00001,length(p0));
    if (r < 0.138 && reach > 0) {
        float a = r/0.0345;
        int i = min(3,int(a));
        float t = a - float(i);
        float4 start = profile[i], end = profile[i+1];
        float2 diff = end.xy - start.xy;
        float2 A = start.zw + end.zw - 2*diff;
        float2 B = 3*diff - 2*start.zw - end.zw;
        float2 rz = start.xy + t*(start.zw + t*(B + t*A));
        float2 dr = (start.zw + t*(2*B + 3*t*A))/0.0345;

        // Bend the shaft along a circular arc. A side bow in the
        // direction of motion gives the base a slight lead over the tip.
        // Its endpoints stay fixed as the angular velocity changes.
        float2 axis = s.trunk.xy;
        float3 lead = float3(axis.y,-axis.x,0)*(0.024*s.trunk.w*reach);
        float u = rz.y/0.258;
        float2 dir = p0/r;
        // Relax the bend as the trunk retracts. In particular it can be
        // pointing up when a new state interrupts the flourish.
        float radius = 0.170 + 0.25*(1-reach);
        float theta = rz.y / radius;
        float sn = sin(theta), cs = cos(theta);
        float remaining = radius - rz.x * dot(dir,axis);
        float3 arc = float3(axis*(1-cs),sn);
        float3 target = float3(dir*(rz.x-r),0) + arc*remaining;
        float3 along = float3(axis*sn,cs) * (remaining*dr.y/radius);
        target += lead*(4*u*(1-u));
        along += lead*(4*(1-2*u)*dr.y/0.258);
        float2 gx = float2(rz.x/r-1,0) + dir*(dr.x-rz.x/r)*dir.x;
        float2 gy = float2(0,rz.x/r-1) + dir*(dr.x-rz.x/r)*dir.y;
        float3 fx = float3(gx,0) + along*dir.x - arc*(dot(gx,axis)+axis.x);
        float3 fy = float3(gy,0) + along*dir.y - arc*(dot(gy,axis)+axis.y);
        move = mix(move,target,reach);
        du = mix(du,fx,reach);
        dv = mix(dv,fy,reach);
    } else {
        move *= 1-reach;
        du *= 1-reach;
        dv *= 1-reach;
    }
    float3x3 rotation(s.transform[0].xyz,s.transform[1].xyz,s.transform[2].xyz);
    if (bends && s.flex.x > 0) {
        Slice o = slice(0.41,s);
        for (int i = 0; i < 3; i++) rotation[i] = along(rotation[i],o,s)*s.flex.z;
    }
    q += rotation*move;
    dx += rotation*du;
    dy += rotation*dv;
}

// Lets the light of the dance find the tip, whatever shape the trunk has.
kernel void trunkProbe(uint i [[thread_position_in_grid]], const device float4 *points [[buffer(0)]],
                       constant Uniforms &s [[buffer(1)]], device float4 *moved [[buffer(2)]]) {
    float3 q = 0, dx = 0, dy = 0;
    trunk(points[i].xyz,s,q,dx,dy);
    moved[i] = float4(q,0);
}

// Map a sphere onto a soft capsule. Its equator stays wide while the
// shoulders rise with the voice. The derivative keeps the highlight round.
static float3 capsule(float3 axis, float radius, float height, thread float3 &normal) {
    float a = axis.y*axis.y;
    float extend = height*(1.5-0.5*a);
    float slope = radius + 1.5*height*(1-a);
    normal = normalize(float3(axis.x,axis.y*radius/slope,axis.z));
    return axis*float3(radius,radius+extend,radius);
}

// Sweep a plush heart around the same sphere. The upper notch blends
// into the cheek before it reaches the face. The tip is softly rounded.
static float3 valentine(float3 a, thread float3 &normal) {
    // Two rounded shoulders roll towards a recessed seam, with a much
    // softer crease on the front than on the outline.
    float x = a.x, y = a.y;
    float width = 0.536 + 0.215*y - 0.072*y*y;
    float t = saturate((y-0.08)/0.84);
    float w = t*t*(3-2*t);
    float dw = (6/0.84)*t*(1-t);
    float notch = exp(-17*x*x);
    float depth = 0.373 + 0.035*y - 0.102*w*notch;
    float3 dx = float3(width,0.126*x+8.432*x*notch*w,3.468*x*notch*w*a.z);
    float3 dy = float3(x*(0.215-0.144*y),0.499-0.248*notch*dw,(0.035-0.102*dw*notch)*a.z);
    float3 dz = float3(0,0,depth);
    normal = normalize(cross(dy,dz)*a.x + cross(dz,dx)*a.y + cross(dx,dy)*a.z);
    return float3(x*width,0.499*y + 0.063*x*x - 0.248*notch*w,a.z*depth);
}

// Where Stereo's sneakers have their ankle and the ball of the foot, from the middle of the leg.
constant float sneakerAnkle = -0.055, sneakerBall = 0.095;

static float3 partAxis(float3 p, uint material, float bird) {
    if (material == 1) return normalize(p-float3(0.56*sign(p.x),0.492,0.035));
    if (material == 2) return normalize(p-float3(0.219*sign(p.x),0.091,0.053));
    return normalize(p-float3(0,mix(0.49,0.555,bird),0));
}

// The limbo. From the knees up everything follows an arc over backwards and gets flatter.
// What's stiff rides along on the spot it's fixed to. `m` takes a step on the surface to a step in the room.
static float3 arch(float3 p, float3 on, bool stiff, float3 size, constant Uniforms &s, thread float3x3 &m) {
    float all = s.bend.x, flat_ = s.bend.y, from = 0.2, long_ = 0.7, radius = long_/all;
    float3 soft_ = size*float3(1+0.12*flat_,1+0.10*flat_,1-flat_);
    float3 c = (stiff ? on : p)*soft_;
    float a = all*saturate((c.y-from)/long_), sn = sin(a), cs = cos(a), over_ = max(0.0,c.y-from-long_);
    float3 along = float3(0,cs,-sn), front = float3(0,sn,cs);
    float3 q = float3(c.x,min(c.y,from),0)+radius*float3(0,sn,cs-1)+over_*along+c.z*front;
    if (stiff) {
        float3 d = (p-on)*size;
        // A beak that sticks up wouldn't fit. It folds down on the belly.
        if (on.x == 0) d.yz = rotate2(1.25*ramp(flat_,0.10,0.50))*d.yz;
        q += float3(d.x,0,0)+along*d.y+front*d.z;
        soft_ = size;
    } else if (a > 0 && a < all) along *= 1+c.z/radius;
    float3x3 turn = float3x3(s.transform[0].xyz,s.transform[1].xyz,s.transform[2].xyz);
    m = turn*float3x3(float3(soft_.x,0,0),along*soft_.y,front*soft_.z);
    if (stiff && on.x == 0) {
        float fold = 1.25*ramp(flat_,0.10,0.50);
        m = float3x3(m[0],m[1]*cos(fold)+m[2]*sin(fold),m[2]*cos(fold)-m[1]*sin(fold));
    }
    return q;
}

// Where a point of the body is in the middle of a twerk, planted feet, trunk and tuft included. Whatever comes before or
// after may have it bent over backwards or lying down for a moment.
static float3 twerked(float3 p, float3 rest, uint material, constant Uniforms &s, thread float3 &comb, thread float &peach, thread float &shade) {
    float3 size = float3(1 + 0.34*s.body.x, 1 - s.body.x, 1 + 0.34*s.body.x), r = ripened(p,material,s,peach,shade), n = float3(0,1,0);
    float3x3 as = float3x3(1);
    float bird = s.move.x, x = sign(rest.x);
    if (poses && s.flex.x > 0 && bird == 0 && material == 0) merge(r,n,s);
    float3 local = s.bend.x > 0 ? arch(r,material == 1 ? float3(0.56*x,0.492,0.035) : float3(0,0.529,0.36),material != 0,size,s,as) : r*size;
    float3 q = (s.transform*float4(local-float3(0,0.52,0),1)).xyz;
    if (material != 0) {
        if (poses && s.flex.x > 0) ride(q,material == 1 ? float3(0.56*x,0.492,0.035) : float3(0,0.529,0.40),s.flex.z,s);
        return q;
    }
    if (bird == 0 && p.y < 0.56) {
        // The same three legs as in shape(), until there's a peach. That goes with the hips.
        float dance = s.detail.y * (1-smoothstep(0.0,0.68,s.move.y));
        float2 band = mix(float2(0.146,0.381),float2(0.196,0.528),dance);
        float a = smoothstep(0.0,1.0,(abs(p.x)-mix(0.098,0.073,dance))/band.x), b = smoothstep(0.0,1.0,(p.y-mix(0.049,0.032,dance))/band.y);
        float3 inner = (s.middle*float4(r,1)).xyz, outer = mix(((x < 0 ? s.left : s.right)*float4(r,1)).xyz,inner,s.sneakers.x);
        q = mix(mix(inner,outer,a),q,b+(1-b)*saturate(s.halves[0].w));
    } else if (bird > 0 && p.y > 0.869) {
        float h = (p.y-0.869)/0.22;
        q += (s.transform[0].xyz*(-0.19*s.body.y) + s.transform[2].xyz*(0.21*s.body.z))*h*h;
    }
    if (poses && s.flex.x > 0) comb = along(comb,bend(q,as,s),s);
    if (bird == 0 && s.move.y > 0 && p.z > 0.16 && abs(p.x) < 0.14 && abs(p.y-0.378) < 0.19) {
        float3 dx = 0, dy = 0;
        trunk(p,s,q,dx,dy);
    }
    return q;
}

// An arm or a wing goes where the spot it grows from goes.
static void carried(float3 p, float3 n, float3 on, constant Uniforms &s, thread float3 &q, thread float3 &normal) {
    float3x3 m = float3x3(s.transform[0].xyz,s.transform[1].xyz,s.transform[2].xyz);
    if (poses && s.bend.x > 0) p = arch(p+float3(0,0.52,0),on,true,1,s,m)-float3(0,0.52,0);
    normal = m*n;
    q = (s.transform*float4(p,1)).xyz;
}

// The gaps between the legs are gone in a body that lies down. Under it, it's dark.
static void lies(thread Sample &sample, float3 p, float y, constant Uniforms &s, thread float &shade) {
    sample.point.w = half(mix(float(sample.point.w),max(float(sample.point.w),0.86),s.flex.x*(1-smoothstep(0.14,0.30,spot(p,s).x))));
    shade *= mix(1.0,0.62+0.38*smoothstep(-0.02,0.26,y+0.52),s.flex.x);
}

// Keep the rest coordinates for the face, colour and comb direction. `comb` turns along with the coat.
static Surface shape(Sample sample, uint material, constant Uniforms &s, thread float3 &comb) {
    float3 p = float3(sample.point.xyz), n = float3(sample.normal.xyz);
    float3 rest = p;
    float x = sign(p.x);
    if (material == 1) {
        float3 c = float3(0.56*x, 0.492, 0.035);
        p += (p-c)*s.pads.w + float3(0.022*x*s.move.y,0,0);
        p.y += 0.19*x*s.body.y;
        p.z += 0.114*s.body.z;
    } else if (material == 3) {
        p.y += (p.y-0.529)*s.move.w*0.48 - 0.02*s.move.w;
        n.y /= 1 + s.move.w*0.48;
    }
    float bird = s.move.x, round = s.orbs.x, peach = 0, shade = 1;
    float3 q;
    if (poses && s.rump.x > 0 && material != 2) {
        // Two neighbours on the surface tell which way it faces, whatever bent it.
        float3 u = normalize(cross(n,abs(n.y) < 0.9 ? float3(0,1,0) : float3(1,0,0))), v = cross(n,u);
        float3 hair = comb;
        float on = 0, dark = 1;
        q = twerked(p,rest,material,s,comb,peach,shade);
        n = cross(twerked(p+0.004*u,rest,material,s,hair,on,dark)-q,twerked(p+0.004*v,rest,material,s,hair,on,dark)-q);
        if (poses && s.flex.x > 0 && material == 0) lies(sample,p,q.y,s,shade);
    } else if (material == 2) {
        float4x4 foot = x < 0 ? s.left : s.right;
        if (poses && s.sneakers.x > 0) {
            // Slimmer and longer, so that you see which way it points.
            float3 size = mix(float3(1),float3(0.84,0.92,1.12),s.sneakers.x), middle = float3(0.219*x,0,0.053);
            p = middle+(p-middle)*size;
            n /= size;
        }
        q = (foot*float4(p,1)).xyz;
        n = (foot*float4(n,0)).xyz;
    } else {
        if (poses && s.flex.x > 0 && bird == 0 && material == 0) merge(p,n,s);
        // Only compress on a press or at takeoff and landing.
        float3 size = float3(1 + 0.34*s.body.x, 1 - s.body.x, 1 + 0.34*s.body.x);
        float3 local = p*size - float3(0,0.52,0);
        float3x3 torso = float3x3(s.transform[0].xyz*size.x,s.transform[1].xyz*size.y,s.transform[2].xyz*size.z);
        if (poses && s.bend.x > 0) {
            float3 on = material == 1 ? float3(0.56*x,0.492,0.035) : float3(0,0.529,0.36);
            local = arch(p,on,material != 0,size,s,torso) - float3(0,0.52,0);
        }
        q = (s.transform*float4(local,1)).xyz;
        float3 dx = torso[0], dy = torso[1], dz = torso[2];
        if (bird == 0 && p.y < 0.56 && material == 0) {
            // Skin the three lobes into their own planted toes. Use the
            // derivative of the weights so the pile follows the actual slope.
            float4x4 outside = x < 0 ? s.left : s.right;
            // On legs all three lobes are tucked up, and the shoes go where they like.
            if (poses && s.sneakers.x > 0) for (int i = 0; i < 4; i++) outside[i] = mix(outside[i],s.middle[i],s.sneakers.x);
            // Spread a dancing foot's weight over the hip. The base of
            // the trunk keeps its original support throughout the solo.
            float dance = s.detail.y * (1-smoothstep(0.0,0.68,s.move.y));
            float2 band = mix(float2(0.146,0.381),float2(0.196,0.528),dance);
            float t = saturate((abs(p.x)-mix(0.098,0.073,dance))/band.x);
            float a = t*t*(3-2*t);
            float u = saturate((p.y-mix(0.049,0.032,dance))/band.y);
            float b = u*u*(3-2*u);
            float3 inner = (s.middle*float4(p,1)).xyz;
            float3 outer = (outside*float4(p,1)).xyz;
            float3 foot = mix(inner,outer,a);
            dx = mix(s.middle[0].xyz,outside[0].xyz,a) + (outer-inner)*(x*t*(1-t)*6/band.x);
            dy = mix(s.middle[1].xyz,outside[1].xyz,a);
            dz = mix(s.middle[2].xyz,outside[2].xyz,a);
            dx = mix(dx,torso[0],b);
            dy = mix(dy,torso[1],b) + (q-foot)*(u*(1-u)*6/band.y);
            dz = mix(dz,torso[2],b);
            q = mix(foot,q,b);
        } else if (bird > 0 && p.y > 0.869) {
            // Chirp's soft tuft trails the rotation of the head.
            float h = (p.y-0.869)/0.22;
            float3 trail = s.transform[0].xyz*(-0.19*s.body.y) + s.transform[2].xyz*(0.21*s.body.z);
            q += trail*h*h;
            dy += trail*(2*h/0.22);
        }
        if (poses && s.flex.x > 0 && material == 0) {
            float3x3 d(dx,dy,dz);
            comb = along(comb,bend(q,d,s),s);
            (dx = d[0], dy = d[1], dz = d[2]);
            lies(sample,p,q.y,s,shade);
        } else if (poses && s.flex.x > 0) {
            Slice o = ride(q,material == 1 ? float3(0.56*x,0.492,0.035) : float3(0,0.529,0.40),s.flex.z,s);
            (dx = along(dx,o,s), dy = along(dy,o,s), dz = along(dz,o,s));
        }
        if (bird == 0 && s.move.y > 0 && material == 0 && p.z > 0.16 &&
            abs(p.x) < 0.14 && abs(p.y-0.378) < 0.19) {
            trunk(p,s,q,dx,dy,poses);
        }
        n = cross(dy,dz)*n.x + cross(dz,dx)*n.y + cross(dx,dy)*n.z;
    }
    n = normalize(n);
    // Keep the original material coordinates when the body changes form.
    // The bill follows the face. The two pads or feet follow their own arcs.
    float love = s.forms.x, nest = s.forms.y, listen = s.forms.z;
    if (listen > 0) {
        float3 size = float3(0.87,0.776,0.88);
        q = mix(q, q*size-float3(0,0.116,0),listen);
        n = normalize(n/mix(float3(1),size,listen));
    }
    if (nest > 0) {
        float3 a = partAxis(rest,material,bird);
        float3 pillow, normal;
        if (material == 0) {
            float3 size = float3(0.552,0.341,0.437);
            float slope = 1.0 - 0.15*a.y;
            pillow = a*size;
            pillow.x *= slope;
            normal = normalize(float3(a.x/slope, a.y+0.15*a.x*a.x/slope,a.z)/size);
        } else if (material == 1) {
            pillow = float3(x*0.52,0.008,0.055)+a*float3(0.081,0.114,0.132);
            normal = normalize(a/float3(0.081,0.114,0.132));
        } else if (material == 2) {
            pillow = float3(x*0.178,-0.232,0.195)+a*float3(0.12,0.08,0.174);
            normal = normalize(a/float3(0.12,0.08,0.174));
        } else {
            pillow = (p-float3(0,0.529,0.463))*0.82 + float3(0,-0.055,0.44);
            normal = float3(sample.normal.xyz);
        }
        float3 dream = (s.transform*float4(pillow,0)).xyz;
        dream.y += -0.18 + s.transform[3].y*0.37;
        q = mix(q,dream,nest*0.90);
        n = normalize(mix(n,(s.transform*float4(normal,0)).xyz,nest*0.90));
    }
    if (love > 0) {
        float3 a = partAxis(rest,material,bird);
        float3 target, normal;
        if (material == 0) {
            target = valentine(a,normal);
        } else if (material == 3) {
            target = (p-float3(0,0.529,0.463))*0.82+float3(0,-0.036,0.378);
            normal = float3(sample.normal.xyz);
        } else if (material == 1) {
            target = float3(x*0.552,0.154,0.01)+a*float3(0.076,0.117,0.118);
            normal = normalize(a/float3(0.076,0.117,0.118));
        } else {
            target = float3(x*0.149,-0.335,0.121)+a*float3(0.104,0.081,0.125);
            normal = normalize(a/float3(0.104,0.081,0.125));
        }
        float3 position = (s.transform*float4(target*(0.936 + 0.076*s.gesture.x),1)).xyz;
        position.y += 0.031;
        q = mix(q,position,love);
        n = normalize(mix(n,(s.transform*float4(normal,0)).xyz,love));
    }
    if (round > 0) {
        float3 axis = partAxis(rest,material,bird);
        float talk = s.voice.x;
        float3 ball, normal;
        if (material == 1 || material == 2) {
            float height = mix(s.voice.z,s.voice.w,0.5+0.42*x);
            float3 bead = capsule(axis,mix(0.145,0.083,talk),talk*(0.074+0.224*height),normal);
            float3 centre = float3(mix(0.468,0.35,talk)*x,x < 0 ? s.orbs.y : s.orbs.w,0.014);
            ball = (s.stage*float4(centre+bead,1)).xyz;
            normal = (s.stage*float4(normal,0)).xyz;
        } else if (material == 3) {
            normal = n;
            float3 bill = (p-float3(0,0.529,0.463))*0.56 + float3(0,-0.030,mix(0.243,0.195,talk));
            ball = (s.transform*float4(bill,0)).xyz + float3(0,s.orbs.z,0);
        } else {
            float3 core = capsule(axis,mix(0.242,0.194,talk),talk*(0.077+0.205*s.voice.y),normal);
            ball = (s.transform*float4(core,0)).xyz + float3(0,s.orbs.z,0);
            normal = (s.transform*float4(normal,0)).xyz;
        }
        q = mix(q,ball,round);
        n = normalize(mix(n,normal,round));
    }
    Surface out;
    out.position = project(q,s);
    if (shines) out.glow = q;
    out.n = half3(n);
    // Its light doesn't care where the coat came from: no pads, no eyes and no floor of long ago.
    out.rest = mix(rest,float3(0,q.y+0.52,-1.50),peach);
    // The shadows between the legs don't belong on a peach.
    out.light = peach > 0 ? half(mix(float(sample.point.w),0.97,peach)*shade) : sample.point.w*half(shade);
    out.grain = 0;
    out.coverage = 1;
    out.material = material;
    return out;
}
static Surface shape(Sample sample, uint material, constant Uniforms &s) {
    float3 comb = 0;
    return shape(sample,material,s,comb);
}

// Draw the paired parts from one parametric surface. Solids use a latitude
// grid. The coat is sampled on the same surface with stable random roots.
static float3 spherePoint(uint index, bool hair) {
    float2 uv;
    if (hair) {
        uint h = index*747796405u + 2891336453u;
        h = ((h >> ((h>>28u)+4u)) ^ h) * 277803737u;
        h = (h >> 22u) ^ h;
        uv = float2(h&65535u,h>>16u)*(1.0/65536);
    } else {
        uint tri = index/6, corner = index%6;
        float x = float(corner == 1 || corner == 3 || corner == 4);
        float y = float(corner == 2 || corner == 4 || corner == 5);
        uv = (float2(tri%48,tri/48)+float2(x,y))/float2(48,36);
        uv.y = 0.5 - 0.5*cos(M_PI_F*uv.y);
    }
    float y = uv.y*2-1;
    float r = sqrt(max(0.0,1-y*y));
    return float3(r*cos(uv.x*2*M_PI_F),y,r*sin(uv.x*2*M_PI_F));
}

constant uint ear = 5, wing = 6, sneaker = 7, plume = 8;

// A chunky low-top around the ankle, by height (0 under the sole, 1 inside) and by angle.
// The toes stay on the floor when the heel comes up.
static float3 sneakerAt(float v, float a, float bend) {
    float2 d = float2(cos(a),sin(a));
    float2 e = d*pow(pow(abs(d.x),2.6)+pow(abs(d.y),2.6),-1/2.6);
    float2 edge = float2(e.x*mix(0.088,0.116,smoothstep(-0.9,0.4,e.y)), e.y*(e.y > 0 ? 0.262 : 0.172));
    float front = smoothstep(0.0,0.9,d.y), row = v*36;
    float2 collar = float2(0.083*d.x,sneakerAnkle+0.092*d.y);
    float top = 0.158+0.020*front+0.012*smoothstep(0.5,1.0,-d.y);
    float3 p;
    if (row < 5) {
        p = float3(edge*0.94*(row/5),0).xzy;
    } else if (row < 13) {
        float t = (row-5)/8;
        p = float3(edge*(1-0.06*pow(abs(2*t-1),3.0)),0.060*t).xzy;
    } else if (row < 31) {
        float t = (row-13)/18;
        float up = 1-sq(1-t), toe = 0.50*(1-sq(1-saturate(t/0.38)))+0.50*smoothstep(0.25,1.0,t);
        p = float3(mix(edge*0.925,collar,pow(t,mix(1.8,1.25,front))),0.056+(top-0.056)*mix(up,toe,front)).xzy;
    } else {
        float t = (row-31)/5;
        p = float3(mix(collar,float2(0,sneakerAnkle),t),top+0.010*sin(M_PI_F*min(1.0,t*2.5))-0.07*smoothstep(0.2,1.0,t)).xzy;
    }
    p.y += 0.030*sq(smoothstep(0.12,0.27,p.z));
    float flex = bend*smoothstep(-0.05,0.06,p.z-sneakerBall), c = cos(flex), n = sin(flex), z = p.z-sneakerBall;
    return float3(p.x,p.y*c+z*n,sneakerBall+z*c-p.y*n);
}

template <bool away>
static Surface paired(uint index, uint instance, bool hair, constant Uniforms &s) {
    float3 axis = spherePoint(index,hair);
    float side = (instance & 1) ? -1 : 1;
    float3 q, normal;
    uint kind;
    if (instance <= 2) {
        kind = ear;
        // Ears unfold from behind the crown, then turn towards the sound.
        float listening = s.forms.z;
        float open = listening;
        float perk = side < 0 ? s.gesture.y : s.gesture.z;
        float t = 0.5 + 0.5*axis.y;
        float height = 0.086 + open*(0.477 + 0.056*side + 0.055*perk);
        float width = 0.113 + 0.022*t;
        float angle = 0.134 - 0.047*side - 0.178*perk;
        float curl = 0.054 - 0.063*side - 0.114*perk;
        float3 p = float3(side*(0.224 + angle*t) + width*axis.x,
                          -0.055 + 0.163*listening + height*t,
                          -0.111 + curl*t*t + 0.099*axis.z);
        p.x -= s.body.y*t*t*0.14;
        p.z += s.body.z*t*t*0.16;
        float ridge = exp(-4.3*axis.x*axis.x-2.2*axis.y*axis.y);
        float hollow = ridge*0.036*smoothstep(0.0,0.5,axis.z);
        p.z -= hollow;
        float3 dx = float3(width,0,8.6*hollow*axis.x);
        float3 dy = float3(0.5*angle*side + 0.012*axis.x - s.body.y*t*0.14,
                            0.5*height,curl*t + 4.4*hollow*axis.y + s.body.z*t*0.16);
        float3 dz = float3(0,0,0.099);
        float3 n = normalize(cross(dy,dz)*axis.x + cross(dz,dx)*axis.y + cross(dx,dy)*axis.z);
        normal = (s.transform*float4(n,0)).xyz;
        q = (s.transform*float4(p,1)).xyz;
    } else if (poses && instance > 10) {
        // Chirp's tail opens like a hand of cards.
        kind = plume;
        float i = float(instance)-14, t = 0.5+0.5*axis.y, open = saturate(1.35*s.rump.z);
        // It leaves room for the face that looks past it.
        float a = i*0.34*s.rump.z+s.rump.w*(0.35+0.65*t)-0.16*s.rump.y, reach = (0.47-0.012*i*i)*open*(0.40+0.60*s.rump.z);
        float3 up = normalize(float3(0,0.86,-0.51)), out_ = float3(0,-up.z,up.y);
        float3 along = float3(sin(a),0,0)+up*cos(a), across = float3(cos(a),0,0)-up*sin(a);
        float wide = mix(0.030,0.108,t*(1.6-0.6*t))*open, thick = 0.028*open;
        float3 p = float3(0.022*i-0.04*s.rump.y,0.040,-0.400+0.32*sq(1-open))+along*(reach*t)+across*(wide*axis.x);
        p -= out_*(thick*axis.z+0.013*fmod(abs(i),2.0)-0.05*t*t*open);
        float3 n = across*(axis.x/max(wide,0.001))-out_*(axis.z/max(thick,0.001))+along*(axis.y*2/max(reach,0.01));
        carried(p,normalize(n+1e-4),float3(0,0.56,-0.40),s,q,normal);
    } else if (poses && instance <= 4 && s.move.x == 0 && s.halves[0].w > 0.62) {
        // Two small feet peek out below the peach. They stand where its legs stood.
        kind = wing;
        float4x4 foot = side < 0 ? s.left : s.right;
        float out_ = smoothstep(0.62,0.97,s.halves[0].w);
        float3 radii = float3(0.128,0.082,0.150)*out_;
        q = (foot*float4(float3(side*0.255,0.170-0.090*out_,-0.130)+axis*radii,1)).xyz;
        normal = (foot*float4(normalize(axis/max(radii,0.001)+1e-4),0)).xyz;
    } else if ((away || poses) && instance <= 4 && s.move.x == 0) {
        // Stereo's arms are two mittens. They grow out of its sides and go up in front of the headphones.
        kind = wing;
        float open = s.gesture.w, t = 0.5+0.5*axis.y;
        float from = -0.45+0.80*open, bend = 0.12+0.98*open, a = from+bend*t, reach = 0.84*open/bend*(poses ? 1-0.42*s.flex.x : 1.0);
        float3 along = float3(side*cos(a),sin(a),0), up = float3(-side*sin(a),cos(a),0);
        // In the limbo the hands grow with the arms, so nothing pops out of the coat.
        float fist = mix(0.052,0.074+0.040*t*t,saturate(1.6*open))*(poses ? (1+0.45*s.flex.x)*mix(1.0,ramp(open,0.0,0.14),s.flex.w) : 1.0);
        float3 p = float3(side*(0.44+reach*(sin(a)-sin(from))),-0.30+reach*(cos(from)-cos(a)),0.19+0.10*open*t*(2-t));
        p += up*(fist*axis.x);
        p.z += fist*axis.z;
        float3 n = up*axis.x+float3(0,0,axis.z)+along*(axis.y*smoothstep(0.55,1.0,t));
        carried(p,normalize(n+1e-4),float3(0.44*side,0.22,0.19),s,q,normal);
    } else if (instance <= 4) {
        kind = wing;
        // Pivot under the shoulder. The outermost feathers trail the beat.
        float open = s.gesture.w;
        float flap = s.ground.z;
        float t = 0.5 + 0.5*axis.y;
        float theta = -1.02 + open*(1.12+0.69*flap);
        float3 along = float3(side*cos(theta),sin(theta),0);
        float3 up = float3(-side*sin(theta),cos(theta),0);
        float span = 0.165 + 0.129*open;
        float width = 0.126-0.037*t;
        float3 p = float3((0.224+0.14*open)*side,0.008,0.071) + along*(span*t);
        p += up*width*axis.x;
        p.z += 0.136*axis.z - 0.092*t*t;
        float3 n = up*(axis.x/width)+float3(0,0,axis.z/0.136);
        n += along*((axis.y*2 + 0.037*axis.x*axis.x/width + 0.184*t*n.z)/span);
        carried(p,normalize(n),float3((0.224+0.14*open)*side,0.528,0.071),s,q,normal);
    } else if (poses && instance > 8) {
        // A short leg from under the body into the shoe. The knee gives when it comes down. Chirp's are a bird's.
        float bird = s.move.x;
        kind = bird > 0 ? 3 : wing;
        float4x4 foot = side < 0 ? s.left : s.right;
        float t = 0.5+0.5*axis.y, on = s.sneakers.x;
        float3 ankle = (foot*float4(mix(float3(0.348*side,0.10,sneakerAnkle),float3(0.219*side,0.13,0.01),bird),1)).xyz;
        float3 hip = (s.transform*float4(mix(0.27,0.15,bird)*side,mix(-0.27,-0.34,bird),-0.02,1)).xyz;
        float3 knee = 0.5*(ankle+hip)+max(0.0,0.17-0.8*distance(ankle,hip))*(s.middle[0].xyz*side*0.6+s.middle[2].xyz*0.8);
        float3 middle = mix(mix(ankle,knee,t),mix(knee,hip,t),t);
        float2 round = normalize(axis.xz+1e-5);
        float cap = sqrt(max(0.0,1-pow(abs(axis.y),6.0)));
        float3 out = s.middle[0].xyz*round.x+s.middle[2].xyz*round.y;
        q = middle+out*(on*cap*mix(mix(0.074,0.105,t*t),0.021+0.012*sq(1-t),bird));
        normal = normalize(out-0.22*s.middle[1].xyz);
        axis = bird > 0 ? float3(0,0.5,0.56) : float3(axis.x,0.30-1.9*t,axis.z);
    } else if (poses && instance > 6) {
        kind = sneaker;
        float4x4 foot = side < 0 ? s.left : s.right;
        float v = 1-acos(clamp(axis.y,-1.0,1.0))/M_PI_F, a = length_squared(axis.xz) < 1e-9 ? 0 : atan2(axis.z,axis.x), bend = max(0.0,asin(clamp(-foot[2].y,-1.0,1.0)));
        float3 p = sneakerAt(v,a,bend);
        float3 along = sneakerAt(min(1.0,v+0.004),a,bend)-sneakerAt(max(0.0,v-0.004),a,bend), around = sneakerAt(v,a+0.01,bend)-sneakerAt(v,a-0.01,bend);
        float3 n = cross(around,along);
        n = v < 0.13 ? float3(0,-1,0) : dot(n,n) < 1e-14 ? float3(0,1,0) : -normalize(n);
        q = (foot*float4(float3(0.348*side,0,0)+p*(s.sneakers.x*(1+0.55*sin(M_PI_F*s.sneakers.x))),1)).xyz;
        normal = (foot*float4(n,0)).xyz;
        axis = sneakerAt(v,a,0);
    } else {
        // The small outer bars separate from the pads. Keep them inside the
        // pads until there is room on each side of the centre capsule.
        kind = 1;
        float open = smoothstep(0.49,0.96,s.voice.x*s.orbs.x);
        float height = mix(s.voice.w,s.voice.z,0.5+0.5*side);
        float3 bar = capsule(axis,0.061*sqrt(open),(0.028+0.12*height)*open,normal);
        q = (s.stage*float4(bar + float3(side*(0.35+0.184*open),0,-0.072*(1-open)),1)).xyz;
        normal = (s.stage*float4(normal,0)).xyz;
    }
    if (poses && s.flex.x > 0 && (kind == plume || kind == wing && (s.move.x > 0 || s.halves[0].w <= 0.62))) {
        // The arms belong to the chest, however long the belly gets, and a fan to the back.
        Slice o = ride(q,kind == plume ? float3(0,0.56,-0.40) : s.move.x > 0 ? float3(side*0.36,0.528,0.071) : float3(side*0.46,0.36,0.10),s.flex.z,s);
        normal = along(normal,o,s);
    }
    Surface out;
    out.position = project(q,s);
    if (shines) out.glow = q;
    out.n = half3(normal);
    out.rest = kind == 1 ? float3(side,0,0) : axis;
    // The colour of a feather comes with its length.
    out.light = !poses ? 1 : kind == sneaker ? half(1-acos(clamp(spherePoint(index,hair).y,-1.0,1.0))/M_PI_F) : kind == plume ? half(saturate(1.6*s.rump.z)) : 1;
    out.grain = 0;
    out.coverage = 1;
    out.material = kind;
    return out;
}

template <bool away>
static Surface surfaceVertexOf(uint index, uint instance, const device Sample *mesh, constant Uniforms &s,
                             texture2d<float> back,
                             texture2d<float> front,
                             constant Warmth &warmth, constant Cosmos *cosmos) {
    Sample v = mesh[index];
    // The pads sit on the outside of the helmet.
    if (away && uint(v.normal.w) == 1) v.point.x += half(sign(float(v.point.x))*cosmos->frame.w);
    Surface out = instance != 0 ? paired<away>(index,instance,false,s) : shape(v, uint(v.normal.w), s);
    if (lit) out.glow = glow(out.glow,float3(out.n),out.position.xy,s,back,front);
    else if (warmed) out.glow = warmGlow(out.glow,float3(out.n),warmth) + (poses && s.barFrom.w+s.wick.w > 0 ? barGlow(out.glow,float3(out.n),s) : 0);
    if (away) out.position.xy = roomy(out.position.xy,*cosmos);
    return out;
}
vertex Surface surfaceVertex(uint index [[vertex_id]], uint instance [[instance_id]], const device Sample *mesh [[buffer(0)]], constant Uniforms &s [[buffer(1)]],
                             texture2d<float> back [[texture(0), function_constant(lit)]],
                             texture2d<float> front [[texture(1), function_constant(lit)]],
                             constant Warmth &warmth [[buffer(3), function_constant(warmed)]]) {
    return surfaceVertexOf<false>(index,instance,mesh,s,back,front,warmth,nullptr);
}
vertex Surface spaceSurfaceVertex(uint index [[vertex_id]], uint instance [[instance_id]], const device Sample *mesh [[buffer(0)]], constant Uniforms &s [[buffer(1)]],
                             texture2d<float> back [[texture(0), function_constant(lit)]],
                             texture2d<float> front [[texture(1), function_constant(lit)]],
                             constant Warmth &warmth [[buffer(3), function_constant(warmed)]],
        constant Cosmos &cosmos [[buffer(4)]]) {
    return surfaceVertexOf<true>(index,instance,mesh,s,back,front,warmth,&cosmos);
}

static float3 combed(float lean, float2 jitter, constant Uniforms &s) {
    return (s.transform*float4(lean+0.29*jitter.x,-0.83+0.29*jitter.y,0.12,0)).xyz;
}

// Short, combed fibres anchored to the surface. The group direction and
// small variations are fixed in the undeformed coat so they follow the pose.
template <bool away>
static Surface pileVertexOf(uint index, uint instance, const device Sample *pile, constant Uniforms &s,
                          texture2d<float> back,
                          texture2d<float> front,
                          constant Warmth &warmth, constant Cosmos *cosmos) {
    uint root = index / 3, corner = index % 3;
    // The sample order is shuffled once at bake time. Changing the density
    // preserves the lengths and roughness of all the remaining guard hairs.
    uint seed = root*2654435761u;
    float h = float(seed >> 16) / 65536.0;
    float gloss = float(seed & 65535) / 65536.0;
    float2 jitter = fract(float2(h*23.42,gloss*12.23)) - 0.5;
    Surface out;
    float3 comb;
    if (instance) {
        out = paired<away>(root,instance,true,s);
        comb = combed(-0.52*out.rest.x,jitter,s);
    } else {
        Sample v = pile[root];
        comb = combed(float(v.normal.w),jitter,s);
        out = shape(v,0,s,comb);
    }
    float3 p = out.rest;
    float3 n = float3(out.n);
    if (n.z < (away ? -0.09 : -0.15)) {
        out.position = float4(0,0,2,1);
        return out;
    }
    float3 place = 0;
    if (shines) place = out.glow;
    if (lit) out.glow = glow(place,n,out.position.xy,s,back,front);
    else if (warmed) out.glow = warmGlow(place,n,warmth) + (poses && s.barFrom.w+s.wick.w > 0 ? barGlow(place,n,s) : 0);
    float3 along = comb - n*dot(comb,n);
    // A very small amount of drag at the tips on a quick change of direction.
    along += (0.72*s.body.y*n.y - 0.51*s.body.z*n.z) * float3(1,0,0);
    float3 rise = n * (0.44 + 0.62*h*h);
    if (warmed && warmth.power.z > 0) {
        // The wind from above lays the coat down and runs through it in waves.
        float gusts = 0.75 + 0.45*sin(17*place.y + 5*place.x + 21*warmth.dye.w) * (0.4 + 0.6*jitter.x + 0.3);
        float press = warmth.power.z * saturate(0.35 + 0.65*n.y + 0.4*n.z) * gusts;
        along += press * 1.5 * (float3(1.3*place.x,-1.0,0.3*place.z) - n*dot(float3(1.3*place.x,-1.0,0.3*place.z),n));
        rise *= 1 - 0.62*saturate(press);
    }
    if (away) {
        // Nothing weighs the coat down. It stands off the skin a little and sways like grass under water.
        float3 sway = cosmos->drift.xyz+float3(0.34,-0.17,0)*sin(5.1*p.y+3.3*p.x+1.3*cosmos->toKey.w+2.1*jitter.x);
        along = mix(along,0.42*along,cosmos->frame.z)+cosmos->frame.z*(sway-n*dot(sway,n));
        rise *= 1+0.22*cosmos->frame.z;
    }
    float3 tangent = normalize(along + rise);
    float face = smoothstep(0.06,0.67,n.z);
    float exposed = smoothstep(0.42,0.74,float(out.light));
    float clump = smoothstep(0.63,1.04,float(out.light));
    float sole = 0.04 + 0.17*s.move.x;
    float trim = exposed * mix(0.48,1.0,smoothstep(sole,sole+0.14,p.y));
    // Keep a soft, backlit edge. The pile tapers under the pads and feet.
    float strand = mix(away ? 0.021 : 0.016,0.033,face) * mix(0.21,1.0,trim) * (0.45+0.4*clump+0.38*h);
    strand *= 1 - 0.42*s.orbs.x;
    strand *= 1 + s.detail.z*(0.6 + 1.9*h*h);
    if (instance) strand *= 0.68;
    float2 d = mix(n.xy*0.71+0.27*jitter+0.41*along.xy,tangent.xy,face);
    float2 width = float2(-d.y,d.x) * rsqrt(max(dot(d,d),0.015));
    if (away) strand *= 1+0.09*cosmos->frame.z;
    float2 offset = corner == 2 ? d*strand : width * (corner == 1 ? 1 : -1) * max(0.00155,0.59*s.ground.w);
    if (instance == 0 && p.z > 0.16 && abs(p.x) < 0.4) {
        float2 at = abs(p.xy-s.face.zw);
        float inset = smoothstep(0.065,0.20,at.y) + smoothstep(0.225,0.355,at.x);
        offset *= mix(0.65,1.0,saturate(inset));
        out.rest.xy += offset;
    }
    out.position.xy += offset*scale(s);
    if (away) out.position.xy = roomy(out.position.xy,*cosmos);
    out.position.z -= (corner == 2 ? strand * max(0.10,tangent.z) : 0.0007) * 0.39;
    out.coverage = half(smoothstep(-0.15,0.08,n.z) * mix(0.53,0.94,face)
                        * (corner == 2 ? mix(0.18,0.56,face) : 1.0));
    float softness = smoothstep(0.0012,0.0065,s.ground.w);
    float sheen = dot(tangent,float3(-0.49,0.64,0.58));
    float brightness = 0.134*(gloss-0.5) + 0.036*sheen + (corner == 2 ? 0.136 : -0.045);
    out.grain = half(brightness * (1-0.58*softness));
    if (!instance) out.material = fibre;
    return out;
}
vertex Surface pileVertex(uint index [[vertex_id]], uint instance [[instance_id]], const device Sample *pile [[buffer(0)]], constant Uniforms &s [[buffer(1)]],
                          texture2d<float> back [[texture(0), function_constant(lit)]],
                          texture2d<float> front [[texture(1), function_constant(lit)]],
                          constant Warmth &warmth [[buffer(3), function_constant(warmed)]]) {
    return pileVertexOf<false>(index,instance,pile,s,back,front,warmth,nullptr);
}
vertex Surface spacePileVertex(uint index [[vertex_id]], uint instance [[instance_id]], const device Sample *pile [[buffer(0)]], constant Uniforms &s [[buffer(1)]],
                          texture2d<float> back [[texture(0), function_constant(lit)]],
                          texture2d<float> front [[texture(1), function_constant(lit)]],
                          constant Warmth &warmth [[buffer(3), function_constant(warmed)]],
        constant Cosmos &cosmos [[buffer(4)]]) {
    return pileVertexOf<true>(index,instance,pile,s,back,front,warmth,&cosmos);
}

static float heart(float2 p) {
    p /= 0.139;
    p.x = abs(p.x);
    p.y += 0.56;
    float d;
    if (p.y + p.x > 1) d = length(p - float2(0.25, 0.75)) - 0.35355339;
    else {
        float2 a = p - float2(0, 1), b = p - 0.5 * max(p.x + p.y, 0.0);
        d = sqrt(min(dot(a, a), dot(b, b))) * sign(p.x - p.y);
    }
    return (d - 0.03) * 0.139;
}

static float wrap(float x) { return saturate(x*0.78+0.22); }

// Reflection of the same three studio cards on the resin and the eyes.
// The light rotates across the curved surface as the character turns.
static float3 cards(float3 n, float rough, Lamp l = studio()) {
    float3 r = 2.0*n.z*n - float3(0,0,1);
    float3 a = r-l.to;
    float3 b = r-l.behind;
    float3 c = r-float3(-0.93,0.15,-0.335);
    float k = 0.53*exp(-dot(a,a)*5.0) + 2.2*exp(-dot(a,a)*(47.0/rough));
    float strip = exp(-dot(b*b,float3(32,4,30))/rough);
    float edge = exp(-dot(c*c,float3(42,4,36))/rough);
    return k*l.key + (1.24*strip+0.37*edge)*l.rim;
}

// The world in the eyes: its gas and its star, and two that twinkle.
static float3 starryEyes(float3 n, float2 q, constant Cosmos &c) {
    float3 light = 0.20*sky(2*n.z*n-float3(0,0,1),c);
    float2 a = q-float2(0.30,-0.36), b = q-float2(-0.16,-0.58);
    float blink = c.toKey.w;
    light += c.spark.rgb*(0.85*(0.7+0.3*sin(2.3*blink))*bell(a,float2(0.085,0.052))+0.5*(0.7+0.3*sin(3.1*blink+2))*bell(b,float2(0.060,0.037)));
    return c.shade.w*light;
}

// Where the eyes point, on a head that has turned, in a body that lies down, or both for a moment.
static float2 gaze(constant Uniforms &s) {
    if (!poses) return s.transform[2].xy;
    return s.rump.x > 0 ? mix(ahead(s).xy,s.ahead.xy,s.flex.x) : facing(s);
}

template <bool away>
static float3 expression(float2 p, float3 coat, constant Uniforms &s, Lamp l, constant Cosmos *cosmos, bool pile, thread half &alpha) {
    float distance = 1;
    float2 eye = 0;
    float gleam = 0;
    // The projected dome and its contact shadow use the same moving outline
    // through every transition, including the merge into a heart.
    for (uint i = 0; i < 5; ++i) {
        float4 mark = s.strokes[i];
        if (min(mark.z,mark.w) < 0.001) continue;
        float relief = min(0.028,min(mark.z,mark.w)*0.315);
        float2 q = p-mark.xy-relief*gaze(s);
        float grin = smoothstep(0.25,0.97,s.forms.x);
        float bend = min(1.0,sq(q.x/max(0.001,mark.z*0.48)));
        q.y += (grin-s.detail.x)*(bend-0.43)*0.035;
        q.y += sign(mark.x)*q.x*s.forms.w*0.56;
        float r = min(mark.z,mark.w)*0.46;
        float2 edge = abs(q)-mark.zw*0.5+r;
        float d = min(max(edge.x,edge.y),0.0)+length(max(edge,0.0))-r;
        float2 uv = 2*q/mark.zw;
        float opening = smoothstep(0.06,0.15,mark.w)*(1.0-s.face.y);
        if (opening > 0) {
            float2 v = abs(uv);
            float roundness = (pow(pow(v.x,2.4)+pow(v.y,2.4),1.0/2.4)-1.0)*r;
            d = mix(d,roundness,opening);
        }
        if (s.face.x > 0 && i != 2) d = mix(d,heart(q),s.face.x);
        if (d < distance) {
            distance = d;
            eye = mix(uv,q/float2(0.094,0.102),s.face.x);
            gleam = smoothstep(0.05,0.14,mark.w);
        }
    }
    float bird = s.move.x;
    float aa = max(0.00145, s.ground.w*0.72);
    float seat = exp(-max(distance,0.0)*143);
    float cast = exp(-max(distance,0.0)*57);
    float under = saturate(0.42+0.30*eye.x-0.46*eye.y);
    coat *= (1.0 - 0.33*seat) * (1.0 - (0.03+0.23*under)*cast);
    if (pile) {
        alpha *= half(smoothstep(-0.002,0.008,distance));
        return coat;
    }
    if (distance > aa) return coat;

    float2 uv = clamp(eye,-1.0,1.0);
    float3 normal = normalize(float3(uv*float2(0.82,0.61),sqrt(max(0.02,1-dot(uv,uv)))));
    normal = normalize(normal + 0.33*float3(gaze(s),0));
    float fresnel = pow(1-saturate(normal.z),3.0);
    float fill = wrap(dot(normal,l.to));
    float3 glass = float3(0.0012,0.0010,0.0019) + float3(0.014,0.012,0.018)*sq(fill);
    float2 q = eye + 0.52*gaze(s);
    float2 r = q-float2(-0.296,0.424);
    if (away) r.x = q.x-0.296*clamp(2.0*l.to.x,-1.0,1.0);
    float glint = 1-smoothstep(0.66,1.24,length(r/float2(0.176,0.101)));
    float catchLight = 0.51*bell(q-float2(0.087,0.55),float2(0.071,0.051));
    float window = bell(r,float2(0.27,0.21));
    glass += float3(0.019,0.017,0.028)*bell(q-float2(0.11,-0.66),float2(0.62,0.17));
    glass += 0.023*fresnel*l.rim + 0.013*smoothstep(0.09,0.52,q.y);
    float3 milk = float3(1.0,0.935,0.82)*(0.35+0.86*fill) + l.rim*0.054*fresnel;
    milk += 0.056*saturate(-normal.y)*s.pads.rgb;
    milk *= 0.83+0.17*smoothstep(0.0,0.022,-distance);
    float3 bead = mix(glass,milk,bird);
    float3 ruby = float3(1.0,0.018,0.088)*(0.55+0.78*fill);
    ruby += 0.075*l.key*exp(min(0.0,distance*178));
    bead = mix(bead,ruby,s.face.x);
    bead += (1.65*glint+catchLight+0.074*window)*gleam*(1-0.67*s.face.x);
    bead += cards(normal,1.0,l)*mix(0.039,0.085,bird)*gleam;
    if (away) bead += starryEyes(normal,q,*cosmos)*mix(1.0,0.30,bird)*gleam*(1-0.67*s.face.x);
    return mix(coat,displayRGB(bead),1-smoothstep(-aa,aa,distance));
}

// Black canvas, white rubber, a gum sole. No brand and no colour that says anything.
template <bool away>
static float3 canvas(float3 p, float3 n, float v, constant Uniforms &s, Lamp l, constant Cosmos *cosmos) {
    float row = v*36, aa = max(0.0010,s.ground.w*0.8), r = max(0.04,fwidth(row));
    float3 rubber = float3(0.83,0.81,0.77), cloth = float3(0.026,0.025,0.031);
    float upper = smoothstep(13-r,13+r,row), inside = smoothstep(30.5-r,30.5+r,row), under = 1-smoothstep(5-r,5+r,row);
    float cap = smoothstep(-aa,aa,p.z-0.158+1.6*p.x*p.x), tab = smoothstep(-aa,aa,-p.z-0.128)*smoothstep(-aa,aa,p.y-0.098);
    // Four laces over the instep.
    float lace = (p.z-0.030)/0.030, bar = abs(lace-round(lace))*0.030;
    float laces = (1-smoothstep(0.0075-aa,0.0075+aa,bar))*(1-smoothstep(0.050-aa,0.050+aa,abs(p.x)))*step(-0.5,lace)*step(lace,3.5);
    float3 shoe = mix(cloth,rubber,max(max(cap,0.92*tab),laces)*(1-inside));
    float line = 1-smoothstep(0.8,0.8+r,abs(row-10.2));
    float3 side = mix(rubber,cloth*1.6,0.92*line);
    float tread = smoothstep(-0.35,0.35,sin(150*(p.z+0.55*abs(p.x))));
    float3 gum = float3(0.60,0.31,0.115)*(0.62+0.38*tread);
    float3 albedo = mix(mix(side,shoe,upper),gum,under), shine = max(cap*upper,1-upper)*(1-under)*(1-line);
    float soft = 0.48+0.52*dot(n,l.to), rear = saturate(dot(n,l.behind)), edge = pow(1-saturate(n.z),2.1), night = s.light.w;
    // The body overhangs the heels.
    float open = mix(0.52,1.0,smoothstep(-0.10,0.12,p.z));
    float3 fill = mix(float3(0.205,0.212,0.235),float3(0.105,0.122,0.165),night);
    if (away) fill = cosmos->fill.rgb+0.45*n.y*cosmos->shade.rgb;
    float3 lamp = fill+l.key*(soft*soft*1.20*open)+l.rim*sq(rear)*1.25+0.10*sq(saturate(n.z));
    float3 c = albedo*lamp;
    c += (0.020+0.10*edge)*(0.35+0.65*open)*l.rim*(1-shine);
    c += cards(n,1.5,l)*shine*0.20*open;
    return c*mix(1.0,0.35,inside);
}

template <bool away>
static half4 surfaceColourOf(Surface a, constant Uniforms &s, constant Cosmos *cosmos) {
    Lamp l = studio();
    if (away) l = star(*cosmos);
    half alpha = saturate(a.coverage);
    float3 n = normalize(float3(a.n));
    float night = s.light.w, bird = s.move.x;
    float3 p = a.rest;
    float key = smoothstep(-0.42,1.12,dot(n,l.to));
    if (away) {
        key = saturate(dot(n,l.to)*cosmos->key.w+cosmos->side.w);
        key *= key*(3-2*key);
    }
    float rear = saturate(dot(n,l.behind));
    float glow = saturate(dot(n,l.side));
    float edge = pow(1-saturate(n.z),2.1);
    float bounce = saturate(-n.y);
    float3 accent = s.pads.rgb*s.pads.rgb;
    float3 colour;
    if (poses && a.material == sneaker) {
        colour = displayRGB(canvas<away>(p,n,float(a.light),s,l,cosmos)+(shines ? 0.30*a.glow : float3(0)));
    } else if (a.material >= 1 && a.material <= 3) {
        // A satin polymer with soft internal scatter and a thin clear skin.
        float side = sign(p.x);
        float contact = saturate((float(a.light)-0.719)*3.56);
        float keyVis = 1, rimVis = 1;
        if (a.material == 1) {
            keyVis = 1 - max(side,0.0)*0.68*smoothstep(-0.02,0.15,p.z);
            rimVis = mix(0.13,1.0,smoothstep(-0.26,0.28,n.x));
        } else if (a.material == 2) {
            float kick = max(0.0, -s.move.z*side);
            float top = smoothstep(0.014,0.19,p.y);
            // The body overhangs the feet. Its shadow retreats as a foot lifts.
            keyVis = mix(1.0,0.24,top * (1.0-smoothstep(0.08,0.255,p.z+0.07*kick)));
            rimVis = 0.26+0.34*smoothstep(0.17,0.37,abs(p.x));
            contact *= 0.17+0.83*smoothstep(-0.012,0.057,p.y+kick*0.095+s.body.w);
            contact *= 1-0.67*smoothstep(0.06,0.193,p.y)*(1-smoothstep(0.104,0.265,p.z+0.048*kick));
        } else {
            rimVis = 0.19;
        }
        if (a.material != 3) {
            keyVis = mix(keyVis,1.0,s.orbs.x);
            rimVis = mix(rimVis,1.0,s.orbs.x);
            contact = mix(contact,1.0,s.orbs.x);
        }
        float soft = 0.48+0.52*dot(n,l.to);
        float light = soft*soft*keyVis;
        float3 lamp = 0.102 + light*l.key*1.31 + sq(rear)*l.rim*1.78*rimVis;
        lamp += 0.092*bounce + 0.091*sq(n.z);
        if (away) lamp += 1.3*cosmos->shade.rgb-cosmos->shade.w*(0.002+0.092*bounce+0.091*sq(n.z));
        float3 rubber = accent*lamp + 0.026*light;
        float3 spec = cards(n,1.04,l) * mix(keyVis,rimVis,smoothstep(0.0,0.5,n.x));
        rubber += 0.57*spec + 0.059*edge*l.rim + 0.036*l.key*sq(bounce);
        float3 halfVector = normalize(float3(-0.535,0.53,1.12));
        if (away) halfVector = normalize(l.to+float3(0,0,1.15));
        float hot = pow(saturate(dot(n,halfVector)),340.0);
        rubber += hot*keyVis*l.key*1.76;
        float back = saturate(0.4*edge + rear);
        rubber += back*sqrt(accent)*0.18;
        // A broad softbox and a thin line of reflected light on the outside.
        float card = exp(-sq((n.x-0.8)/0.11)-sq((n.y-0.24)/0.44));
        rubber += card*l.rim*0.57*rimVis;
        if (a.material == 3) {
            float front = smoothstep(0.42,0.565,p.z);
            rubber *= mix(0.66,1.0,front);
            rubber += float3(0.93,0.85,0.77)*bell(n.xy-float2(-0.28,0.39),float2(0.16,0.11));
        }
        if (a.material != 3 && s.orbs.x > 0) {
            float bead = bell(n.xy-float2(0.28,-0.54),float2(0.45,0.23));
            rubber += s.orbs.x*(0.61*bead*sqrt(accent) + 0.19*pow(edge,3.0)*l.rim);
        }
        if (away) {
            // The headphones glow from inside, brightest where the shell is thickest.
            if (a.material == 1) rubber += cosmos->pads.rgb*(0.30+0.70*sq(saturate(n.z*0.35+0.75*abs(n.x))))+0.5*cosmos->pads.w*edge*l.hue;
            rubber += cosmos->shade.w*(0.045+0.30*edge)*sky(2*n.z*n-float3(0,0,1),*cosmos);
        }
        if (shines) {
            rubber *= 1-0.30*s.aura.x;
            rubber += (0.85*sqrt(accent)+0.16+0.5*edge)*a.glow;
        }
        colour = displayRGB(rubber*(0.15+0.85*contact));
    } else {
        float blue = s.move.y*(1-bird);
        float3 albedo = mix(float3(0.937,0.896,0.804),float3(0.264,0.553,0.92),blue);
        albedo = mix(albedo,float3(0.029,0.022,0.053),bird);
        float3 blush = mix(float3(1,0.087,0.176),float3(0.326,0.036,0.127),bird);
        blush *= 0.66 + 0.49*smoothstep(0.03,0.79,p.y);
        albedo = mix(albedo,blush,s.forms.x);
        float3 fill = mix(float3(0.185,0.195,0.223),float3(0.091,0.112,0.16),night);
        if (away) fill = cosmos->fill.rgb+0.45*n.y*cosmos->shade.rgb;
        float3 lamp = fill + l.key*key*1.27 + l.rim*sq(rear)*1.65 + l.hue*sq(glow)*0.67;
        lamp += bounce*float3(0.08,0.063,0.054)*(1-0.74*night);
        if (away) lamp += bounce*cosmos->ground.rgb;
        // A white coat needs more of it, or its own light drowns the colour.
        if (away) lamp += (1-bird)*(1.15*sq(glow)*l.hue-0.34*sq(glow)*key*l.key);
        float3 coat = albedo*lamp;
        // A broad diffused card above the camera opens up the front of the face.
        coat += 0.091*albedo*l.key*sq(saturate(n.z+0.25*n.y));
        float3 fuzz = (sq(rear)*l.rim*(0.29+0.155*bird+0.26*night)+sq(glow)*l.hue*0.28+0.036*edge*l.rim);
        coat += fuzz*(0.57+0.43*s.light.rgb);
        if (away) {
            // One hue of the world from either side. Where the coat ends, the light comes through its tips.
            float3 two = mix(l.hue,l.rim,smoothstep(-0.45,0.45,dot(n,l.behind)-dot(n,l.side)));
            float faces = saturate(1.35*max(rear,glow)), thin = edge*edge*(0.12+0.88*faces);
            coat += two*(cosmos->rim.w*edge*(0.08+0.92*faces)+(a.material == fibre ? cosmos->hue.w : 0.0)*thin);
        }
        if (a.material == ear || a.material == wing || poses && a.material == plume) {
            float base = smoothstep(-0.88,0.20,p.y);
            float3 soft = coat*(0.64+0.36*base);
            if (a.material == ear) {
                float2 uv = (p.xy-float2(0,0.122))/float2(0.56,0.704);
                float inside = (1-smoothstep(0.71,1.07,length(uv)))*smoothstep(0.11,0.53,p.z);
                float3 lining = mix(accent,float3(1,0.64,0.58),0.38);
                soft = mix(soft,lining*lamp*(0.67+0.24*base),inside);
            } else {
                soft += l.rim*(0.019+0.013*p.y);
            }
            // Dipped in the colour of the feet, or nobody would see it against the back.
            if (poses && a.material == plume) soft = mix(soft,accent*lamp*(0.80+0.20*base)+0.10*edge*l.rim,smoothstep(0.28,0.62,p.y)*smoothstep(0.45,1.00,float(a.light)));
            if (shines) soft += (0.7*albedo+0.12)*a.glow;
            colour = displayRGB(soft) + float(a.grain)*0.81;
            return half4(half3(saturate(colour))*alpha,alpha);
        }
        float ground = smoothstep(-0.03,0.245,p.y+s.ground.y+(poses ? s.flex.x : 0.0));
        float shade = float(a.light);
        if (a.material == fibre) {
            // Compress the darkest inter-fibre shadows, keeping light tips.
            shade *= mix(1.16,1.22,bird);
            shade = mix(shade,1.0,0.365*smoothstep(0.36,0.7,shade));
        }
        float3 mirror = float3(abs(p.x),p.y,p.z);
        float spill = 0;
        if (bird > 0) {
            float kick = max(0.0, -s.move.z*sign(p.x));
            float3 foot = float3(0.219+0.05*kick,0.091+0.069*kick*(1.0+0.7*s.move.y),0.053+0.082*kick);
            float3 gap = (mirror-foot)/float3(0.14,0.094,0.18);
            float sole = exp(-max(0.0,length(gap)-1)*2.65)*(poses ? 1-s.flex.x : 1.0);
            shade *= 1.0 - 0.53*sole;
            float3 bill = (p-float3(0,0.52,0.46))/float3(0.16,0.086,0.14);
            spill = 0.052*exp(-dot(bill,bill))+0.026*sole;
            float3 below = (p-float3(0.018,0.48,0.448))/float3(0.134,0.064,0.145);
            shade *= 1.0-0.66*exp(-dot(below,below));
        } else {
            float3 pad = (mirror-float3(0.56,0.492,0.035))/float3(0.16,0.17,0.185);
            spill = 0.37*exp(-dot(pad,pad));
            float3 shadow = (mirror-float3(0.54,0.462,0.058))/float3(0.142,0.131,0.183);
            shade *= 1.0-0.31*exp(-dot(shadow,shadow));
        }
        float detach = saturate(s.orbs.x+s.forms.x+0.7*s.forms.y);
        shade = mix(shade, 0.74 + 0.26*shade,detach);
        ground = mix(ground,1.0,detach);
        coat += spill*accent*(1.0-detach);
        float open = shade*shade*(0.32+0.68*ground);
        coat *= open;
        // Out here the shade is never grey. It has the colour of the sky.
        if (away) coat += 1.5*albedo*cosmos->shade.rgb*(1-saturate(open));
        if (shines) {
            // The room dims a little so the coloured light can do the work.
            coat *= 1-mix(0.36,0.50,night)*s.aura.x*(1-0.35*bird);
            // A white coat has to give way before it can take on a colour.
            if (poses && warmed && s.barFrom.w > 0) coat *= 1-0.52*(1-0.6*bird)*saturate(1.3*max3(a.glow.r,a.glow.g,a.glow.b));
            coat += (0.80*albedo+mix(0.02,0.30,bird))*a.glow*(0.45+0.55*shade);
        }
        colour = displayRGB(coat);
        colour += float(a.grain) * (1-0.34*bird);
        if (p.z > 0.16 && abs(p.x)<0.4) {
            if (blue > 0) {
                float2 q = p.xy - float2(0,0.395);
                float low = bell(q+float2(0,0.072),float2(0.084,0.044));
                float2 centre = q+float2(0,0.054*s.trunk.z);
                float tip = bell(centre+float2(0,0.009),float2(0.022,0.014));
                float shadow = bell(centre-0.107*s.trunk.xy-float2(0.043,-0.047),float2(0.093,0.082));
                colour *= 1.0 - blue*(0.175*low + 0.49*tip + 0.30*s.trunk.z*shadow);
            }
            float2 uv = p.xy-s.face.zw;
            // Keep the eye height independent of the vocal envelope.
            uv.y *= 1 + s.orbs.x*s.voice.x*(0.58+1.62*s.voice.y);
            if (abs(uv.y)<0.245) colour = expression<away>(uv,colour,s,l,cosmos,a.material == fibre,alpha);
        }
    }
    return half4(half3(saturate(colour))*alpha,alpha);
}
fragment half4 surfaceColour(Surface a [[stage_in]], constant Uniforms &s [[buffer(1)]]) {
    return surfaceColourOf<false>(a,s,nullptr);
}
fragment half4 spaceSurfaceColour(Surface a [[stage_in]], constant Uniforms &s [[buffer(1)]],
        constant Cosmos &cosmos [[buffer(4)]]) {
    return surfaceColourOf<true>(a,s,&cosmos);
}

struct MarkVertex { float4 point, normal; };

struct Miniature {
    float4 position [[position]];
    float3 n,local;
    float visibility;
    uint material [[flat]], joint [[flat]];
};

vertex Miniature reliefVertex(uint i [[vertex_id]],const device Sample *verts [[buffer(0)]],constant Uniforms &s [[buffer(1)]]) {
    Sample v = verts[i];
    float3 p = float3(v.point.xyz), n = float3(v.normal.xyz);
    uint code = uint(v.point.w), m = code%32, j = code/32;
    uint id = uint(s.emblem.x);
    float age = s.emblem.w;
    Pose pose = reveal(s);
    if (j>0) {
        if (id==1) {
            float note = age-.48-.134*float(j-1);
            p.z -= .037*exp(-sq(note*15.0));
        } else if (id==2) {
            float bass = .5+.5*cos((age-.5)*23.5);
            if (j==1) p.x += .25*sin(5.8*age);
            if (j==2) p.z += .06*sq(bass);
            if (j==3) p.y -= .038*exp(-sq(11*(age-.45)));
        } else if (id==3 && j==1) {
            p.y += .014*sin(age*16);
        } else if (id==4) {
            float note = age-.421-.083*float(j-1);
            float pluck = max(0.0,note)*28*exp(-max(0.0,note)*12);
            p.x += .034*pluck*sin(61*note)*sin(3.49*(p.y+.418));
        } else if (id==5) {
            p.z += .041*sq(sin(9.8*age));
        } else if (id==6) {
            if (j==1) {
                p.y -= .044*sq(max(0.0,sin(age*15.3)));
            } else {
                float h = smoothstep(.12,1.19,p.y);
                p.x += h*(.065*sin(age*12.1+float(j))+.046*sin(age*18-6*p.y));
                p.y += h*.089*sin(age*11.4+float(j)*2);
            }
        } else if (id==7) {
            if (j==1) {
                float2x2 spin = rotate2(.99*age+.51*smoothstep(.18,.69,age));
                p.xy = rotate2(.21)*(p.xy-float2(-.037,-.046));
                p.z -= .246;
                p.xz = spin*p.xz;
                p.z += .246;
                p.xy = rotate2(-.21)*p.xy+float2(-.037,-.046);
                n.xy = rotate2(.21)*n.xy;
                n.xz = spin*n.xz;
                n.xy = rotate2(-.21)*n.xy;
            } else {
                float2 centre = j==2 ? float2(.603,.461) : float2(-.611,-.356);
                p.xy = centre + (p.xy-centre)*(.82+.21*sin(age*8+float(j)*3));
            }
        } else if (id==8) {
            p.xy += float2(.058*cos(age*4),.088*sin(age*4));
        } else if (id==9) {
            float beat = exp(-sq((age-.54)*12))+.68*exp(-sq((age-.81)*14));
            if (j==3) p *= 1+.12*beat;
            else {
                float fire = (j==1 ? -1.0 : 1.0);
                float2 hinge = float2(fire*.35,-.066);
                float2x2 flap = rotate2(fire*(.19*sin(age*10.8)+.11*beat));
                p.xy = hinge+flap*(p.xy-hinge);
                n.xy = flap*n.xy;
            }
        } else if (id==10) {
            float note = age-.435-.06*float(j);
            float strum = max(0.0,note)*21*exp(-max(0.0,note)*9);
            p.x += .015*strum*sin(81*note)*sin(2.58*(p.y+.4));
        } else if (id==11) {
            float sign = j==1 ? -1 : 1;
            float2 hinge = float2(sign*.239,-.41);
            float2x2 shake = rotate2(.092*sin(18*age+sign*.46));
            p.xy = hinge+shake*(p.xy-hinge);
            n.xy = shake*n.xy;
        }
    }
    float3 local = p;
    p.z += .075*exp(-sq(10*(age-.52)));
    float3 q = pose.center+pose.radius*(pose.tilt*p);
    return {projectEmblem(q,s),pose.tilt*n,local,float(v.normal.w),m,j};
}

constant float3 pigment[] = {
    {1,.56,.117},{.70,.81,.97},{.019,.018,.026},{1,.875,.62},{.068,.064,.089},
    {.56,.191,.018},{.91,.026,.008},{.05,.87,1},{.98,.026,.33},{.032,.088,.88},
    {1,.29,.012},{.39,.086,1},{.33,.91,.025},{.001,.008,.024},{.8,.99,1},
    {.314,.005,.033},{.50,.62,.77},{.255,.049,.008},{.005,.42,.33},{1,.39,.25}
};

fragment half4 reliefColour(Miniature a [[stage_in]],constant Uniforms &s [[buffer(1)]],
                             texture2d<float> back [[texture(0)]]) {
    float3 n = normalize(a.n);
    float3 p = a.local;
    uint id = uint(s.emblem.x), m = a.material;
    float3 base = pigment[m];
    float3 eye = normalize(float3(-.052,-.057,1));
    float3 R = reflect(-eye,n);
    float age = s.emblem.w;
    float3 env = mix(float3(.068,.043,.049),float3(.58,.68,.97),smoothstep(-.3,.73,R.y));
    env += .58*peach*exp(-sq((R.y+.54)*4.0));
    env *= .17+.83*smoothstep(-.29,.013,R.y);
    float studio = 1.35*exp(-sq((R.x+.59)*7.1))*smoothstep(-.47,.07,R.y)
                 + 2.4*exp(-sq((R.x-.79)*14.2)) + 1.65*exp(-sq((R.y-.68)*11.0));
    float3 cardsLight = cards(n,.67);
    float3 bounce = auraLight[id]*.21*sq(1-saturate(n.z)) + .063*peach;
    float3 lamp = .16+1.07*peach*sq(wrap(dot(n,keyLight)))+.63*pearl*sq(saturate(dot(n,stripLight)));
    float3 glaze = float3(.19*studio) + cardsLight;
    float fresnel = pow(1-saturate(dot(eye,n)),3.6);
    float3 c = base*(lamp+bounce) + (.48*glaze+.125*fresnel)*(m==4 ? .19 : 1.0);
    bool polished = m==0 || m==1 || m==5 || m==16 || m==19;
    if (polished) {
        c = base*(env + studio + bounce + .55*lamp) + cardsLight*(.32+.52*base) + .25*fresnel;
        c += .44*sq(saturate(.6+R.y))*exp(-sq(7*(p.x-.45*p.y-2.65*(age-.69))));
    }
    if (id==3 && m==16) {
        // The basket weave wraps in microphone space. Fade it out when
        // a single wire becomes narrower than a screen pixel.
        float2 xy = rotate2(.63)*(p.xy-float2(.048,-.058))-float2(0,.468);
        float2 wire = rotate2(.73)*asin(clamp(xy/float2(.401,.42),-.999,.999))*45;
        float coverage = 1-smoothstep(1.7,3.8,max(fwidth(wire.x),fwidth(wire.y)));
        float2 threads = smoothstep(-.22,.42,sin(wire));
        c *= .3+.55*mix(.65,max(threads.x,threads.y),coverage);
        c += .23*max(sin(wire.x),sin(wire.y))*coverage;
    } else if (id==3 && a.joint>=2) {
        float level = 4+2.35*sin(16.1*age);
        c = mix(float3(.018,.056,.073),float3(.28,.99,1),smoothstep(-.44,.44,level-float(a.joint)));
    } else if (id==5 && m==7) {
        float f = .5+.5*sin(p.x*4.8+p.y*5.3-7*age);
        float cut = smoothstep(-.02,.02,p.x+.43*p.y-.043);
        float3 core = mix(float3(.025,.094,.94),float3(.055,.91,1),f);
        c = core*(.67+.26*lamp+.28*cut)+.28*glaze+fresnel*pearl;
        c += .67*pearl*exp(-sq((p.y+.26*p.x+.8-2.1*(age-.38))*13.0));
    } else if (id==6) {
        if (a.joint>=2) {
            float edge = smoothstep(.08,.98,abs(n.x)+.29*n.y);
            float f = .57*edge+.60*p.y+.113*sin(15*p.x-7*p.y+7*age);
            c = mix(float3(1,.86,.143),float3(1,.095,.003),smoothstep(.0,.63,f));
            c = mix(c,float3(.68,.007,.004),smoothstep(.55,1.04,f));
            c += .11*glaze;
        } else if (m==13) {
            c = float3(.008,.003,.009)+float3(.085,.006,.003)*sq(max(0.0,n.z));
        } else if (m==14) {
            c = float3(1,.26,.012)+float3(.38,.47,.12)*sq(sin(7.7*age));
        } else if (m==6) {
            c += float3(.35,.028,.001);
        } else if (m==3) {
            c += float3(.62,.088,.012)*sq(saturate(n.y));
        }
    } else if (id==7 && m==8) {
        // Flat facets pick up long alternating studio lights as the ball spins.
        float3 r = reflect(float3(0,0,-1),n);
        float prism = .5+.5*sin(5*r.x+4*r.y);
        float3 dye = mix(float3(.35,.065,.69),float3(1,.11,.44),prism);
        float k = .5+.5*sin(9*r.y-3*r.x);
        c = dye*(.42+.47*k+.36*r.y)+pearl*(.09+.18*studio+.86*sq(sq(k)))+.38*cardsLight;
    } else if (id==1 && (m==5 || m==2)) {
        // Every note glows up from inside the horn.
        float breath = 0.40+0.60*sq(sin(6.1*age));
        c += float3(1,0.40,0.06)*(1.7*breath*sq(1-a.visibility)/max(a.visibility,0.25));
    } else if (id==8 && a.joint==1 && m==1) {
        // Fine bands in the planet's ring, with one dark gap.
        float r = length(p-float3(0.317+0.058*cos(age*4),0.288+0.088*sin(age*4),0.381));
        float lines = 0.5+0.5*sin(150*r+2.0*sin(61*r));
        c *= mix(float3(0.42,0.30,0.72),float3(1,0.90,0.78),lines)*(1-0.75*exp(-sq((r-0.425)*90)));
    } else if (id==8 && m==11) {
        float lat = dot(n.xy,float2(-.37,.93));
        c = mix(float3(.22,.047,.61),float3(.51,.28,1),.5+.5*sin(12*lat+sin(25*lat)))*lamp + .38*glaze;
    } else if (id==9 && m==8) {
        c = mix(float3(.84,.001,.038),float3(.99,.037,.19),.55+.44*n.y)*lamp;
        c += .47*glaze + .29*pow(1-saturate(n.z),2.3)*peach;
    } else if (id==10 && m==10) {
        float2 g = rotate2(.696)*(p.xy-float2(0,.061));
        float r = length((g+float2(0,.386))*float2(1.26,1));
        float grain = sin(91*g.x+sin(41*g.x+.9*g.y));
        c = mix(float3(.89,.38,.064),float3(.305,.031,.003),smoothstep(.20,.496,r));
        c = c*lamp*(1+.085*grain)+.27*glaze;
    }
    // The aura burns around the miniature, so its metal mirrors it.
    float2 at = a.position.xy*(s.ground.w/1.68);
    float3 fire = back.sample(soft,at+0.10*R.xy*float2(1,-1),level(3.0)).rgb;
    c += fire*fire*(polished ? 0.95*base+0.10 : 0.55*base+0.05)*(0.35+0.65*sq(1-saturate(n.z)));
    c = max(c,0.0)*sq(a.visibility);
    return half4(half3(displayRGB(c)),1);
}

struct Console {
    float4 position [[position]];
    float3 n, local;
    float2 vinyl;
    float2 left [[flat]], right [[flat]];
    uint finish [[flat]];
};

template <bool away>
static Console deckVertexOf(uint i, const device MarkVertex *vertices,
                          constant Uniforms &s, constant Cosmos *cosmos) {
    MarkVertex v = vertices[i];
    float3 p = v.point.xyz, n = v.normal.xyz;
    uint part = uint(v.normal.w);
    float t = saturate(s.deck.x);
    float pick = smoothstep(0.35,1.0,t);
    // A scratch sweeps an arc on the record. In contact the hand and
    // platter turn through the same angle around the spindle.
    float a = 0.24-0.96*s.deck.z;
    float2 record = float2(-0.215,0);
    float2 vinyl = p.xz-record;
    float2 left = record - 0.17*float2(cos(a),-sin(a));
    float2 right = float2(0.291+0.12*s.deck.w,0.139);
    if (part == 1) {
        float angle = s.deck.y;
        float2x2 spin = float2x2(cos(angle),sin(angle),-sin(angle),cos(angle));
        p.xz = record + spin*vinyl;
        n.xz = spin*n.xz;
    } else if (part == 2) {
        p.x += 0.12*s.deck.w;
    } else if (part >= 3) {
        bool scratch = part == 3;
        float angle = scratch ? -0.29+0.37*s.deck.z : 0.31*s.deck.w;
        float2x2 rot = float2x2(cos(angle),sin(angle),-sin(angle),cos(angle));
        p.xz = rot*p.xz;
        n.xz = rot*n.xz;
        p *= pick;
        p.xz += mix(float2(scratch ? -0.3 : 0.3,-0.175),scratch ? left : right,pick);
        p.y += 0.105 + 0.072*sin(M_PI_F*pick) + (scratch ? 0 : 0.012);
    }
    float3 local = p;
    // The decks roll toward the audience as they rise into place.
    float pitch = 0.568 - 0.30*(1-t);
    float2x2 tilt = float2x2(cos(pitch),sin(pitch),-sin(pitch),cos(pitch));
    p.yz = tilt*p.yz;
    n.yz = tilt*n.yz;
    p *= t;
    p += float3(0,-0.57+0.191*t,0.66);
    float zoom = scale(s)*7.5/(7.5-p.z);
    float2 clip = p.xy*zoom;
    if (away) clip = roomy(clip,*cosmos);
    return { float4(clip,0.5-p.z*0.39,1), n, local, vinyl, left, right, uint(v.point.w) };
}
vertex Console deckVertex(uint i [[vertex_id]], const device MarkVertex *vertices [[buffer(0)]],
                          constant Uniforms &s [[buffer(1)]]) {
    return deckVertexOf<false>(i,vertices,s,nullptr);
}
vertex Console spaceDeckVertex(uint i [[vertex_id]], const device MarkVertex *vertices [[buffer(0)]],
                          constant Uniforms &s [[buffer(1)]],
        constant Cosmos &cosmos [[buffer(4)]]) {
    return deckVertexOf<true>(i,vertices,s,&cosmos);
}

template <bool away>
static half4 deckColourOf(Console a,constant Uniforms &s, constant Cosmos *cosmos) {
    float3 n = normalize(a.n);
    Lamp l = studio();
    if (away) l = star(*cosmos);
    float3 accent = max(float3(0.021),s.pads.rgb*s.pads.rgb);
    float3 palette[] = {float3(0.58,0.59,0.66),float3(0.032,0.031,0.039),float3(0.46,0.45,0.49),
                        float3(0.021,0.019,0.025),accent,float3(0.016,0.012,0.025)};
    float3 base = palette[a.finish];
    float3 lamp = 0.24 + 1.07*l.key*sq(wrap(dot(n,l.to))) + 0.87*l.rim*sq(saturate(dot(n,l.behind)));
    if (away) lamp += 1.5*cosmos->shade.rgb-0.24*cosmos->shade.w;
    float3 spec = cards(n,1.2,l);
    float3 c = base*lamp + spec*(base+0.15);
    float2 p = a.local.xz;
    float aa = max(0.0007,s.ground.w/max(0.03,s.deck.x));
    if (a.finish == 3) {
        float r = length(a.vinyl);
        float b = smoothstep(0.089-aa,0.089+aa,r);
        float2 axis = (p-float2(-0.215,0))/max(0.0001,r);
        float shine = exp(-sq(dot(axis,float2(0.41,0.912))*4));
        float lines = 0.5+0.5*cos(581*r);
        float grain = (1-smoothstep(0.001,0.006,aa))*(lines-0.5);
        float3 groove = l.rim*(0.012 + (0.13+0.11*grain)*shine + 0.012*grain);
        float3 label = 0.96*accent + float3(0.028,0.006,0.011);
        label += float3(0.83,0.76,0.63)*(1-smoothstep(0.01-aa,0.01+aa,length(a.vinyl-float2(0.057,0))));
        c = mix(label,groove,b);
        float strobe = cos(32*atan2(a.vinyl.y,a.vinyl.x));
        // Fade markings as the spacing approaches the pixel grid.
        float contrast = 1-smoothstep(0.005,0.019,aa);
        c += 0.58*contrast*l.rim*(1-smoothstep(0.004-aa,0.004+aa,abs(r-0.238)))*smoothstep(0.18,0.56,strobe);
    } else if (a.finish == 0) {
        float edge = smoothstep(0.12,0.28,p.y);
        float body = exp(-sq((p.y+0.34)*4.4))*exp(-sq(p.x*2));
        c *= (1-0.29*body)*(0.88+0.15*cos(4*p.x)+0.08*edge);
        c += l.rim*(0.053*edge+0.043*sq(sin(8.35*p.x-0.25)));
        c *= 1 - 0.6*exp(-sq(max(0.0,length(p+float2(0.215,0))-0.266)*64));
        if (n.y > 0.5) {
            float2 knob = p - float2(0.305,-0.152);
            knob.x -= 0.102*clamp(round(knob.x/0.102),-1.0,1.0);
            c *= 1 - 0.74*bell(knob,float2(0.048,0.048));
            c *= 1 - 0.73*bell(p-float2(0.089,-0.17),float2(0.053));
            c *= 1 - 0.42*bell(p-float2(0.292,0.142),float2(0.187,0.037));
            float2 uv = p-float2(0.291,-0.017);
            float channel = round(uv.x/0.04);
            float peak = sin(s.emblem.z*4 + channel*0.88 + 1.6*s.deck.w);
            float2 d = abs(uv-float2(0.04*channel,0)) - float2(0.009,0.033+peak*0.013);
            float meter = length(max(d,0.0))+min(0.0,max(d.x,d.y));
            if (abs(channel) < 4) {
                c = mix(c,0.29*c,1-smoothstep(0.006-aa,0.006+aa,meter));
                c = mix(c,accent*(1.12+0.38*peak)+0.02,1-smoothstep(0.003-aa,0.003+aa,meter));
            }
        }
    } else if (a.finish == 2) {
        c += 0.26*l.rim*(0.4+0.6*cos(n.z*11.3));
        c += 0.82*spec;
        if (p.x > 0.14 && a.local.y > 0.066) {
            float knob = round((p.x-0.198)/0.102);
            float2 q = p-float2(0.198+knob*0.102,-0.162);
            float spin = -0.75+0.69*knob+0.19*s.deck.w;
            q = float2x2(cos(spin),sin(spin),-sin(spin),cos(spin))*q;
            float2 tick = q-float2(0,-0.022);
            c *= 1-0.89*bell(tick,float2(0.005,0.013));
        }
    } else if (a.finish == 4) {
        c += (0.18*accent + 0.024*l.rim)*pow(1-saturate(n.z),2.1);
        c += 0.47*spec;
        c += 0.37*l.rim*exp(-sq((n.x+0.36)*9.2)-sq((n.y-0.48)*10.0))*saturate(n.z);
        c *= 0.58+0.46*smoothstep(-0.5,0.65,n.y);
    }
    if (a.local.y < 0.055 && a.finish != 4) {
        float2 arm = p-float2(0.074,0.003);
        arm.x += arm.y*0.18;
        c *= 1-0.64*bell(arm,float2(0.031,0.149));
        c *= 1-0.78*bell(p-float2(-0.027,0.15),float2(0.074,0.036));
        float shadow = bell(p-a.left,float2(0.119,0.134))+bell(p-a.right,float2(0.106,0.131));
        c *= 1-0.9*saturate(shadow)*smoothstep(0.55,0.98,s.deck.x);
        c += 0.042*accent*shadow*smoothstep(0.5,0.98,s.deck.x);
    }
    return half4(half3(displayRGB(c)),1);
}
fragment half4 deckColour(Console a [[stage_in]],constant Uniforms &s [[buffer(1)]]) {
    return deckColourOf<false>(a,s,nullptr);
}
fragment half4 spaceDeckColour(Console a [[stage_in]],constant Uniforms &s [[buffer(1)]],
        constant Cosmos &cosmos [[buffer(4)]]) {
    return deckColourOf<true>(a,s,&cosmos);
}

struct Floor { float4 position [[position]]; float2 uv; };

template <bool away>
static Floor shadowVertexOf(uint i, constant Uniforms &s, constant Cosmos *cosmos) {
    float2 q = float2(i & 1, i >> 1)*2-1;
    float2 uv = q*float2(0.86*(1+0.3*s.flex.x),0.30);
    float2 clip = frame(scale(s)*(uv+float2(s.ground.x,-0.546-0.027*s.move.x)),s);
    if (away) clip = roomy(clip,*cosmos);
    return { float4(clip,0.96,1), uv };
}
vertex Floor shadowVertex(uint i [[vertex_id]], constant Uniforms &s [[buffer(1)]]) {
    return shadowVertexOf<false>(i,s,nullptr);
}
vertex Floor spaceShadowVertex(uint i [[vertex_id]], constant Uniforms &s [[buffer(1)]],
        constant Cosmos &cosmos [[buffer(4)]]) {
    return shadowVertexOf<true>(i,s,&cosmos);
}

// Shadow each foot using its actual pose, including when a foot tucks up.
static float contact(float2 p, float side, float4x4 bone, constant Uniforms &s) {
    float bird = s.move.x;
    float3 foot = float3(mix(0.348,0.219,bird)*side,0,bird*0.053);
    float3 q = (bone*float4(foot,1)).xyz;
    float h = max(0.0,q.y+0.52+q.z*s.bend.z);
    float2 delta = float2(p.x+s.ground.x-q.x,p.y+q.z*(0.085+s.bend.z)-0.005);
    float pool = 0.51*bell(delta,float2(0.166,0.057)+h*0.30);
    float seam = 0.55*bell(delta,float2(0.108,0.012)+h*0.28);
    return pool*exp(-h*12)+seam*exp(-h*39);
}
template <bool away>
static half4 shadowColourOf(Floor a, constant Uniforms &s, constant Cosmos *cosmos) {
    float lift = s.ground.y;
    float2 p = a.uv;
    float broad = 0.157*bell(p-float2(0.07,0.034),float2(0.53,0.108+lift*0.42));
    float ambient = 0.23*bell(p,float2(0.38,0.064+lift*0.4));
    float feet = contact(p,-1,s.left,s)+contact(p,1,s.right,s);
    if (s.move.x == 0) feet += contact(p,0,s.middle,s);
    float fade = 1-smoothstep(0.74,0.999,max(abs(p.x)/(0.86*(1+0.3*s.flex.x)),abs(p.y)/0.30));
    float alpha = broad*exp(-lift*3)+ambient*exp(-lift*7)+feet*0.73;
    // Follow the shoulder and then the crown when a dancer goes
    // upside down. The ordinary foot shadows fall away with height.
    float roll = 1 - s.middle[1].y;
    if (roll > 0.18) {
        float contact = smoothstep(0.18, 1.0, roll);
        float2 at = p + float2(0,0.002);
        alpha += contact * (0.32*bell(at,float2(0.246,0.057)) + 0.46*bell(at,float2(0.126,0.017)));
    }
    if (s.flex.x > 0) {
        // As long as the body, and darkest where it lies.
        float below = 0;
        for (int i = 1; i < 16; i++) {
            float3 q = (s.root*float4(s.spine[i].xyz,1)).xyz;
            float h = max(0.0,q.y+0.52-0.21+q.z*s.bend.z);
            float2 at = float2(p.x+s.ground.x-q.x,p.y+q.z*(0.085+s.bend.z)-0.004);
            below += min(1.0,0.3*i)*0.085*exp(-h*4.5)*bell(at,float2(0.17,0.062)+h*0.25)+min(1.0,0.25*i)*0.15*exp(-h*17)*bell(at,float2(0.10,0.020)+h*0.2);
        }
        alpha = mix(alpha,below,s.flex.x);
    }
    float under = 0.28*bell(p,float2(0.33,0.063));
    alpha = mix(alpha,under*(0.73-0.32*s.body.w),s.forms.x);
    alpha = mix(alpha,1.4*under+0.26*bell(p,float2(0.28,0.022)),s.forms.y);
    if (s.orbs.x > 0) {
        float x = mix(0.468,0.35,s.voice.x)*s.stage[0].x;
        float mist = 0.158*bell(p,float2(0.268,0.077))*exp(-2.6*s.orbs.z);
        mist += 0.093*bell(p+float2(x,0),float2(0.178,0.06))*exp(-3.1*s.orbs.y);
        mist += 0.093*bell(p-float2(x,0),float2(0.178,0.06))*exp(-3.1*s.orbs.w);
        alpha = mix(alpha,mist,smoothstep(0.0,0.73,s.orbs.x));
    }
    if (s.deck.x > 0) {
        float t = saturate(s.deck.x);
        float pitch = 0.568 - 0.30*(1-t);
        float z = 0.66 + t * (0.278*cos(pitch)-0.093*sin(pitch));
        float zoom = 7.5/(7.5-z);
        float y = (-0.57+t*(0.191-0.278*sin(pitch)-0.093*cos(pitch)))*zoom;
        float2 offset = float2(p.x+s.ground.x,p.y-y-0.546-0.027*s.move.x);
        offset.x = max(0.0,abs(offset.x)-0.44*t*zoom);
        float pad = bell(offset+float2(0,0.008),float2(0.132,0.038));
        float pool = bell(offset+float2(0,0.011),float2(0.179,0.094));
        float seam = bell(offset,float2(0.064,0.012));
        alpha += (0.32*pad+0.13*pool+0.27*seam)*t;
    }
    alpha = min(0.91,alpha*(1+0.54*s.light.w))*fade;
    if (away) alpha *= cosmos->frame.y;
    return half4(half3(0.109,0.055,0.098)*(1-half(s.light.w))*half(alpha),half(alpha));
}
fragment half4 shadowColour(Floor a [[stage_in]], constant Uniforms &s [[buffer(1)]]) {
    return shadowColourOf<false>(a,s,nullptr);
}
fragment half4 spaceShadowColour(Floor a [[stage_in]], constant Uniforms &s [[buffer(1)]],
        constant Cosmos &cosmos [[buffer(4)]]) {
    return shadowColourOf<true>(a,s,&cosmos);
}
} // namespace stereo

#include "Space/Helmet.h"
