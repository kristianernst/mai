"""Bake the original Blender miniatures to a single indexed buffer, with the noise their auras are drawn from."""
import math
import struct
import sys
import time
from pathlib import Path
import bpy
import numpy as np
from mathutils.bvhtree import BVHTree

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
sys.path.insert(0,str(HERE))
import workshop as w

NAMES = ['sax','boom','mic','lyre','bolt','skull','disco','moon','heart','acoustic','maracas']
SIZE = 256
VEC = struct.Struct('<8e')
DRAFT = '--draft' in sys.argv


def shade(points, triangles, normals, fast):
    # Short cosine-weighted rays see into the bell and under the hardware.
    bvh = BVHTree.FromPolygons(points,triangles,all_triangles=True)
    count = 6 if fast else 32
    rays = [(math.sin(2.399963*i)*math.sqrt((i+.5)/count),math.cos(2.399963*i)*math.sqrt((i+.5)/count),
             math.sqrt(1-(i+.5)/count)) for i in range(count)]
    def sample(p,n):
        s = 0
        a = n.orthogonal().normalized()
        b = a.cross(n)
        origin = p+n*.003
        for x,y,z in rays:
            d = bvh.ray_cast(origin,a*x+b*y+n*z,.36)[3]
            if d is not None:
                s += (1-d/.36)**2
        return max(.16,1-.94*s/count)
    return [sample(p,n) for p,n in zip(points,normals)]


def noise():
    """Four tileable fields: billows, slow swirls, ridges and grain."""
    rng = np.random.default_rng(23)
    t = np.arange(SIZE)/SIZE

    def lattice(cells):
        a = rng.uniform(0,math.tau,(cells,cells))
        g = np.stack([np.cos(a),np.sin(a)],-1)
        y,x = np.meshgrid(t*cells,t*cells,indexing='ij')
        i,j = y.astype(int),x.astype(int)
        v,u = y-i,x-j
        def corner(di,dj):
            k = g[(i+di)%cells,(j+dj)%cells]
            return k[...,0]*(u-dj)+k[...,1]*(v-di)
        fu,fv = [f*f*f*(f*(f*6-15)+10) for f in (u,v)]
        a,b = [corner(d,0)*(1-fu)+corner(d,1)*fu for d in (0,1)]
        return a*(1-fv)+b*fv

    def layer(cells,octaves,gain=.5,ridge=False):
        n = sum(gain**o*((.32-abs(lattice(cells<<o))) if ridge else lattice(cells<<o)) for o in range(octaves))
        # Spread the values evenly, so a threshold in the shader means what it says.
        return 1/(1+np.exp(-1.7*(n-n.mean())/n.std()))

    tile = np.stack([layer(4,5),layer(4,2),layer(5,5,.52,True),layer(12,4,.62)],-1)
    return (tile*65535+.5).astype('<u2').tobytes()


def build(title):
    w.start(title)
    getattr(w,title)()
    vertices,normals,attrs,triangles = [],[],[],[]
    for ob in w.collection.objects:
        mesh = ob.data
        mesh.calc_loop_triangles()
        lookup = {}
        material = w.materials.index(mesh.materials[0])
        cn = [c.vector.copy() for c in mesh.corner_normals]
        for face in mesh.loop_triangles:
            triangle = []
            for v,loop in zip(face.vertices,face.loops):
                n = cn[loop]
                key = (v,*(round(f,4) for f in n))
                if key not in lookup:
                    lookup[key] = len(vertices)
                    vertices.append(mesh.vertices[v].co.copy())
                    normals.append(n)
                    attrs.append(material+ob['part']*32)
                triangle.append(lookup[key])
            triangles.append(triangle)
    light = shade(vertices,triangles,normals,DRAFT)
    assert 0 < len(vertices) < 65536
    assert min(min(t) for t in triangles) >= 0 and max(max(t) for t in triangles) < len(vertices)
    assert all(v.xy.length <= 1.24 and abs(v.z) <= 1.1 for v in vertices)
    assert all(abs(n.length-1)<.01 for n in normals)
    data = b''.join(VEC.pack(*v,a,*n,l) for v,a,n,l in zip(vertices,attrs,normals,light))
    indices = np.array(triangles,dtype='<u2').tobytes()
    print(f'{title:10}  {len(vertices):5} vertices  {len(triangles):5} tris   extent {max(v.xy.length for v in vertices):.3f}',flush=True)
    return data,indices


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    args = sys.argv[sys.argv.index('--')+1:]
    destination = Path(args[0])
    started = time.monotonic()
    blocks = {}
    for i,title in enumerate(NAMES):
        blocks[title] = build(title)
        for obj in w.collection.objects:
            obj.location = ((i%4-1.5)*2.5,(1-i//4)*2.5,0)
    # Local 16-bit indices let the encoder bind just one theme. Align
    # every offset to 16 bytes, even after an odd number of triangles.
    blob = bytearray(b'MIE2'+bytes(12))
    blob.extend(bytes(len(NAMES)*16))
    spans = {}
    for title,(vertices,indices) in blocks.items():
        voff = len(blob)
        blob.extend(vertices)
        ioff = len(blob)
        blob.extend(indices)
        blob.extend(bytes(-len(blob)%16))
        spans[title] = (voff,ioff,len(indices)//2,0)
    for i,title in enumerate(NAMES):
        struct.pack_into('<4I',blob,16*(i+1),*spans[title])
    struct.pack_into('<3I',blob,4,len(NAMES),SIZE,len(blob))
    blob.extend(noise())
    destination.write_bytes(blob)
    if not DRAFT and '--mesh-only' not in sys.argv:
        # View all eleven designs face-on when the source file opens.
        from mathutils import Quaternion
        for area in bpy.context.screen.areas:
            if area.type == 'VIEW_3D':
                space = area.spaces.active
                space.region_3d.view_rotation = Quaternion((1,0,0,0))
                space.region_3d.view_distance = 9.5
                space.region_3d.view_perspective = 'ORTHO'
                space.overlay.show_overlays = False
                space.shading.color_type = 'MATERIAL'
        bpy.context.scene.render.engine = 'CYCLES'
        bpy.ops.wm.save_as_mainfile(filepath=str(HERE/'emblems.blend'),compress=True)
    print(f'{len(blob):,} bytes in {time.monotonic()-started:.1f} s')


if __name__ == '__main__':
    main()
