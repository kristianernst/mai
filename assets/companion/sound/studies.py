"""Six single-piece sound shapes. Run headless in Blender, see README."""
import math
from pathlib import Path
import sys
import bpy
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import kit as K
import sculpt as S
from sculpt import block, cone

pink = "#FF397E"
cream = "#FFFAEC"
black = "#15151C"

def mirror(p):
    q = p.copy()
    q[..., 0] = abs(q[..., 0])
    return q


def m(p):
    z = p[..., 2]
    base = cone(mirror(p), (.348, 0, .246), (.255, 0, .736), .245, .296)
    toe = block(p, (0, 0, .351), (.206, .275, .35), 2.2)
    belly = block(p, (0, 0, .49), (.478, .358, .33), 2.25)
    lower = K.smin(K.smin(base, toe, .072), belly, .127)

    # Sweep one continuous crown over the feet. The offset dip fades out
    # above the eyes, leaving no vertical seam down the forehead.
    q = p.copy()
    x = p[..., 0] - .067 * K.step(.55, 1.05, z)
    dip = .145 * np.exp(-((x - .022) / .162)**2)
    slope = .21*x + .013*np.sin(10.9*x + .1)
    q[..., 0] = x
    q[..., 2] += (dip + slope) * K.step(.55, .88, z)
    upper = block(q, (0, 0, .49), (.542, .35, .508), 4.1)
    return lower + (upper - lower) * K.step(.4, .76, z)


def skip(p):
    base = block(p, (0, 0, .505), (.526, .39, .393), 2.28)
    left = cone(p, (-.21, 0, .749), (-.318, .022, 1.174), .158, .124)
    right = cone(p, (.21, 0, .771), (.45, -.02, .961), .145, .131)
    return K.smin(K.smin(base, left, .124), right, .11)

def chirp(p):
    base = block(p, (0, 0, .555), (.49, .448, .455), 2.15)
    wing = cone(p, (.03, .17, .46), (.403, .477, .764), .36, .061)
    curl = cone(p,(0,0,.901),(.126,.071,1.077),.139,.049)
    return K.smin(K.smin(base, wing, .1), curl, .053)

def nova(p):
    center = (0, 0, .62)
    d = block(p,center,(.444,.348,.425),2)
    for i,angle in enumerate([8,80,152,224,296]):
        a = math.radians(angle)
        d = K.smin(d, cone(p, center, (.506*math.sin(a),0,.62+.552*math.cos(a)),.313,.145),.118)
    return d

def quaver(p):
    base = block(p,(0,0,.436),(.48,.375,.327),2.21)
    stem = cone(p,(.198,0,.555),(.218,0,1.171),.249,.108)
    flag = cone(p, (.21,0,1.178), (.549,0,1.014), .101, .148)
    return K.smin(K.smin(base,stem,.118),flag,.072)

def hush(p):
    q = mirror(p)
    d = block(p, (0,0,.537),(.607,.39,.518),2.24)
    return K.smin(d, cone(q, (.39,0,.389),(.455,0,.158),.201,.15),.13)

# field, body, eye x and z, feet, ear pads, focus, camera span
forms = {
    "stereo": (m, cream, .179, .481, None, (.56, -.035, .492, .138), .51, 1.82),
    "skip": (skip, cream, .165, .478, pink, None, .64, 1.81),
    "chirp": (chirp, "#262536", .163, .607, pink, None, .56, 1.64),
    "nova": (nova, "#FFCA32", .150, .626, None, None, .657, 1.86),
    "quaver": (quaver, pink, .16, .431, black, None, .65, 1.8),
    "hush": (hush, cream, .174, .488, None, (.594, -.046, .496, .108), .555, 1.84),
}

def pebble(name, c, r, mat, tilt=0, power=2.0):
    d, f = K.cube_sphere(17)
    v = np.sign(d)*np.abs(d)**(2/power) * r
    a, b = math.cos(tilt), math.sin(tilt)
    return K.mesh(name, np.asarray(c)+v @ np.array([[a,0,-b],[0,1,0],[b,0,a]]), f, mat)

def groom(root):
    """Comb the pile down and out from the face. Neighbours lean together."""
    rng = np.random.default_rng(42)
    field = rng.uniform(-1, 1, (64, 64, 64))

    def noise(points):
        # A smooth 3D field keeps the direction continuous across the crown.
        cell = np.floor(points).astype(int)
        x, y, z = (cell % 64).T
        a, b, c = K.step(0, 1, points - cell).T

        def row(j, k):
            return (1-a)*field[x, j, k] + a*field[(x+1) % 64, j, k]

        def plane(k):
            return (1-b)*row(y, k) + b*row((y+1) % 64, k)

        return (1-c)*plane(z) + c*plane((z+1) % 64)

    x, _, z = root.T
    sweep = .54*np.tanh(5*x) + .17*K.step(.68, 1, z)
    clump = noise(root * 11)
    grain = noise(root * [41, 31, 29] + clump[:, None])
    lean = sweep + .62*clump + .49*grain + rng.normal(0, .14, len(root))
    tufts = noise(root * [63, 48, 36] + lean[:, None]*.32)
    return lean, tufts*.67 + grain*.24 + clump*.16


def pile_light(root, normal, direction, length):
    """Integrate fibre density over a short path to the sky at each tip."""
    # Accumulate the curves on a 3D grid using trilinear weights.
    pitch = .006
    # Include the longest curve and one interpolation cell past its tip.
    pad = np.max(length[:, 0] * np.linalg.norm(direction + .56*normal, axis=1)) + .013 + pitch
    origin = root.min(axis=0) - pad
    size = np.ceil((root.max(axis=0) + pad - origin)/pitch).astype(int)
    density = np.zeros(size.prod(), dtype=np.float32)
    strides = np.array([size[1]*size[2], size[2], 1])

    def weights(xyz):
        xyz = (xyz - origin)/pitch
        cell = xyz.astype(int)
        fx, fy, fz = (xyz-cell).T
        base = cell @ strides
        for i, x in enumerate((1-fx, fx)):
            for j, y in enumerate((1-fy, fy)):
                for k, z in enumerate((1-fz, fz)):
                    yield base + i*strides[0] + j*strides[1] + k, x*y*z

    def point(t):
        return root + length*(normal*(.56*t) + direction*t**1.45)

    for t in (.23, .48, .70, .88, 1):
        for index, value in weights(point(t)):
            np.add.at(density, index, value)
    cover = np.zeros(len(root))
    for distance in (.001, .007, .013):
        sample = point(.72) + distance*normal
        for index, value in weights(sample):
            cover += density[index] * value
    return np.clip(np.exp(-.043*(cover-4)), .70, 1.15)


def velvet(p, n, f, color, count, plush=False, draw=True):
    # Share the exact same roots and comb direction between Blender and Metal.
    corners, w = S.scatter(p, f, np.ones(len(p)), count)
    root = np.sum(p[corners]*w[..., None], axis=1)
    normal = K.norm(np.sum(n[corners]*w[..., None], axis=1))
    rng = np.random.default_rng(42)
    if plush:
        lean, tufts = groom(root)
        fall = np.column_stack((lean, np.full(count, -.12), np.full(count, -.83)))
        length = rng.uniform(.020, .033, (count, 1)) * (1 + .43*tufts[:, None])
        rise = .56
    else:
        fall = rng.normal(size=root.shape)*.32 + [0, -.08, -.42]
        length = rng.uniform(.009, .024, (count, 1))
        rise = 1
    fall -= normal * np.sum(fall * normal, axis=1, keepdims=True)
    if draw:
        t = np.linspace(0, 1, 4)[None, :, None]
        hair = root[:, None, :] + length[:, None, :]*(rise*normal[:, None, :]*(t-.06) + fall[:, None, :]*t**1.45)
        S.hair("Nap", hair, S.fur_material("Cotton", color, color, rough=.52), thick=.0019 if plush else .0023, taper=.14)
    if plush:
        return root, normal, lean, pile_light(root, normal, fall, length), corners, w


def study(name, count=0, voxel=.017):
    sdf,color,ex,ez,feet,pads,_,_ = forms[name]
    coat = K.material("Brushed felt",color,rough=.74,sheen=.33,sss=.022)
    ink = K.material("Ink",black,rough=.22,coat=.44,coat_rough=.11,ior=1.36)
    eye = K.material("Porcelain",cream,rough=.3,coat=.28,coat_rough=.15) if name=="chirp" else ink
    gum = K.material("Guava",pink,rough=.29,coat=.22,coat_rough=.14,sss=.032)
    p,n,f,_ = S.polygonise(sdf,(-.84,-.64,-.10),(.84,.72,1.407),voxel)
    K.mesh("Body",p,f,coat)
    if count: velvet(p, n, f, color, count, plush=name in ("stereo", "chirp"))
    for side in (-1,1):
        x,z = np.array([ex*side]),np.array([ez])
        y = K.surface_depth(sdf,x,z)[0]
        pebble("Eye",(ex*side,y-.016,ez),(.046,.029,.081),eye,power=2.38)
        if feet:
            pebble("Step",(.219*side,-.053,.091),(.138,.179,.091),gum if feet==pink else ink, -.09*side, 2.22)
        if pads:
            x,y,z,r = pads
            pebble("Ear",(x*side,y,z),(.096,.155,r),gum,-.11*side,2.4)
        if name=="hush":
            pebble("Horn",(.235*side,0,1.019),(.048,.053,.112),ink,.31*side)
    if name=="chirp":
        pebble("Bill",(0,-.463,.529),(.128,.116,.048),gum)
    if name=="hush":
        path = [[.622*math.sin(a),.04,.498+.57*math.cos(a)] for a in np.linspace(-1.55,1.55,88)]
        K.tube("Band",path,.015,gum)
    return p,n,f

def render(name,folder,size,samples,count,dark,angle=-12):
    sc=K.reset()
    K.studio(dark,paper="#F3EFE8")
    before=set(bpy.data.objects)
    study(name,count)
    turn=bpy.data.objects.new("Turn",None)
    sc.collection.objects.link(turn)
    for obj in set(bpy.data.objects)-before-{turn}:
        obj.parent=turn
    turn.rotation_euler.z=math.radians(angle)
    height,span=forms[name][-2:]
    K.camera(target=(0,0,height),distance=7.5,height=.60,lens=270/span)
    sc.cycles_curves.shape="RIBBONS"
    K.render(str(folder/(name+("-d" if dark else "-l")+".png")),(size,size),samples,exposure=-.38)

if __name__=="__main__":
    folder,size,samples,count,mode,*names=sys.argv[sys.argv.index("--")+1:]
    for name in names or forms:
        render(name,Path(folder),int(size),int(samples),int(count),mode=='dark')
