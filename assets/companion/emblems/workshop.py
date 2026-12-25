"""Small instruments for Mai. Work in a unit circle, +Y up, +Z towards the lens."""
from contextlib import contextmanager
from math import cos, sin, tau, pi, sqrt, exp
from mathutils import Matrix, Vector
import bmesh
import bpy

# IDs are shared with the materials in Companion.metal.
GOLD, SILVER, INK, MILK, RUBBER, BRASS, RED, CYAN, PINK, BLUE, HONEY, PLUM, GREEN, GLASS, LED, WINE, MESH, WOOD, TEAL, ROSE = range(20)
colors = ['f6b743','c6d3e2','24232f','fff2d6','343341','b7641a','fe3124','62eeff','fb4099','305afa',
          'fe9225','9d65fb','8bff3a','0b1225','f3ffff','920f39','c0c5d0','9b4922','0cafa7','ff9c8d']
materials = []
matrix = Matrix.Identity(4)
part = 0


def start(title):
    global collection
    collection = bpy.data.collections.new(title)
    bpy.context.scene.collection.children.link(collection)
    if not materials:
        for i, hexcode in enumerate(colors):
            m = bpy.data.materials.new(f'{i:02} · {hexcode}')
            m.diffuse_color = [*(pow(v/255,2.2) for v in bytes.fromhex(hexcode)), 1]
            m.metallic = 1 if i in (0,1,5,16,19) else 0
            m.roughness = .24 if i != RUBBER else .57
            materials.append(m)


@contextmanager
def local(x=0, y=0, z=0, roll=0, pitch=0, yaw=0, size=1, joint=None):
    global matrix, part
    saved = matrix, part
    matrix = (matrix @ Matrix.Translation((x,y,z)) @ Matrix.Rotation(roll,4,'Z')
              @ Matrix.Rotation(yaw,4,'Y') @ Matrix.Rotation(pitch,4,'X') @ Matrix.Scale(size,4))
    if joint is not None:
        part = joint
    try:
        yield
    finally:
        matrix, part = saved


def surface(name, vertices, faces, material, bevel=0, smooth=True):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([matrix @ Vector(v) for v in vertices], [], faces)
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.000015)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    if bevel:
        # Keep broad lacquer panels flat and roll only hard edges.
        bm.normal_update()
        edges = [e for e in bm.edges if e.calc_face_angle(0) > .42]
        bmesh.ops.bevel(bm, geom=edges, offset=bevel*matrix.to_scale().x, segments=4,
                        profile=.5, affect='EDGES', clamp_overlap=True)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.normal_update()
    for f in bm.faces:
        f.smooth = smooth
    for e in bm.edges:
        e.smooth = e.calc_face_angle(0) < .84
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()
    mesh.materials.append(materials[material])
    obj = bpy.data.objects.new(name, mesh)
    obj['part'] = part
    collection.objects.link(obj)
    return obj


def loft(name, rows, material, closed=False, smooth=True):
    n = len(rows[0])
    faces = []
    for i in range(len(rows) if closed else len(rows)-1):
        for j in range(n):
            a, b = i*n, (i+1)%len(rows)*n
            k = (j+1)%n
            faces.append((a+j,a+k,b+k,b+j))
    if not closed:
        for row, index in [(rows[0],0),(rows[-1],len(rows)-1)]:
            if (Vector(row[1])-Vector(row[0])).length > .0001:
                faces.append(tuple(index*n+j for j in range(n)))
    return surface(name,[p for row in rows for p in row],faces,material,smooth=smooth)


def spin(x,y,z,profile,m,n=32,aspect=1,closed=False,smooth=True):
    rows = [[(x+r*cos(tau*i/n), y+r*sin(tau*i/n)*aspect, z+h) for i in range(n)] for r,h in profile]
    return loft('Turned',rows,m,closed,smooth)


def disc(x,y,z,r,d,m,b=None,n=32):
    b = min(.44*d,.18*r) if b is None else b
    profile = [(r-b,-d/2),(r-.28*b,-d/2+.24*b),(r,-d/2+b),(r,d/2-b),(r-.28*b,d/2-.24*b),(r-b,d/2)]
    spin(x,y,z,profile,m,n)


def hoop(x,y,z,r,w,m,n=40,aspect=1):
    spin(x,y,z,[(r+w*cos(tau*i/10),w*sin(tau*i/10)) for i in range(10)],m,n,aspect,True)


def bead(x,y,z,r,m,aspect=1,depth=1,n=20):
    k = n//2
    spin(x,y,z,[(r*sin(pi*i/k),r*depth*cos(pi*i/k)) for i in range(k+1)],m,n,aspect)


def prism(points,z,d,m,b=0):
    n = len(points)
    faces = [(i,(i+1)%n,(i+1)%n+n,i+n) for i in range(n)] + [tuple(range(n)),tuple(range(n,2*n))]
    surface('Cast',[(x,y,h) for h in (z-d/2,z+d/2) for x,y in points],faces,m,b)


def box(x,y,z,w,h,d,m,b=.015):
    prism([(x+w*i*.5,y+h*j*.5) for i,j in [(-1,-1),(1,-1),(1,1),(-1,1)]],z,d,m,min(b,d*.49,h*.49,w*.49))


def cubic(points,n=5):
    """Catmull-Rom interpolation through the bent tube's centre line."""
    p = [Vector(v) for v in points]
    out = []
    for i in range(len(p)-1):
        a,b,c,d = p[max(0,i-1)],p[i],p[i+1],p[min(len(p)-1,i+2)]
        for j in range(n):
            t = j/n
            out.append(.5*(2*b+(-a+c)*t+(2*a-5*b+4*c-d)*t*t+(-a+3*b-3*c+d)*t*t*t))
    return out+[p[-1]]


def tube(points,m,n=14,steps=1):
    path = cubic(points,steps) if steps > 1 else [Vector(p) for p in points]
    rows = []
    axis = Vector((0,0,1))
    for i,p in enumerate(path):
        tangent = (path[min(len(path)-1,i+1)].xyz-path[max(0,i-1)].xyz).normalized()
        if abs(axis.dot(tangent))>.97:
            axis = tangent.orthogonal()
        lateral = tangent.cross(axis).normalized()
        axis = lateral.cross(tangent)
        rows.append([p.xyz + (cos(tau*j/n)*lateral + sin(tau*j/n)*axis)*p.w for j in range(n)])
    loft('Bent',rows,m)


def plume(points,m,n=16,steps=6):
    # A flat blade with a rounded back. The w of each point is its half width.
    path = cubic(points,steps)
    rows = []
    for i,p in enumerate(path):
        t = (path[min(len(path)-1,i+1)].xyz-path[max(0,i-1)].xyz).normalized()
        side = Vector((-t.y,t.x,0)).normalized()
        rows.append([p.xyz+side*(p.w*cos(tau*j/n))+Vector((0,0,.62*p.w*sin(tau*j/n)+.30*p.w*cos(tau*j/n))) for j in range(n)])
    loft('Plume',rows,m)


def rod(a,b,r,m,n=12):
    tube([(*a,r),(*b,r)],m,n)


def glint(x,y,z,r,m=MILK,aspect=1):
    # Four curved, concave sides.
    row = []
    for i in range(24):
        t = i*tau/24
        row.append((x+r*cos(t)**3,y+r*aspect*sin(t)**3,z))
    loft('Glint',[[(x+(a-x)*s,y+(b-y)*s,h+depth*r) for a,b,h in row]
                  for s,depth in [(.01,-.3),(.94,-.09),(1,0),(.93,.09),(.001,.42)]],m)


def sax():
    # Soft J bend and gooseneck. Bell, lip and inside flare share an axis.
    with local(-.02,-.015,.15,roll=-.20,size=.97):
        tube([(-.704,.603,.04,.049),(-.58,.72,.04,.061),(-.396,.742,.04,.077),
              (-.305,.64,.04,.085),(-.297,.41,.04,.092),(-.302,-.265,.04,.136),
              (-.256,-.481,.05,.155),(-.107,-.597,.068,.168),(.111,-.584,.101,.18),
              (.239,-.456,.117,.19),(.282,-.254,.139,.201),(.3,-.08,.16,.205)], GOLD,26,6)
        tube([(-.795,.544,.04,.032),(-.71,.603,.04,.064),(-.6,.705,.04,.07)],INK,16)
        rod((-.633,.675,.04),(-.596,.708,.04),.079,GOLD)
        for y in (.455,.405,-.315):
            with local(-.30,y,.04,pitch=pi/2):
                hoop(0,0,0,.139 if y<0 else .094,.018,BRASS,24)
        with local(.297,-.165,.156,roll=-.12,pitch=-.89):
            spin(0,0,0,[(.201,-.047),(.203,.057),(.218,.16),(.27,.238),(.348,.284),
                        (.395,.303),(.408,.323),(.398,.346),(.366,.35),(.295,.295),(.175,.18),(.132,.067)],GOLD,48)
            # The lining is a closed sheet, so its front faces out of the horn.
            lining = [(.372,.349),(.318,.324),(.230,.262),(.158,.160),(.104,.050),(.002,.010)]
            spin(0,0,0,lining+[(r,h-.012) for r,h in reversed(lining)],BRASS,48,closed=True)
            hoop(0,0,.34,.384,.029,GOLD,48)
        rod((-.423,.306,.141),(-.43,-.353,.202),.016,BRASS)
        for i in range(4):
            with local(-.302,.263-i*.168,.157+i*.012,joint=1+i):
                rod((-.13,0,0),(-.04,0,.034),.014,GOLD)
                disc(0,0,.033,.072,.054,BRASS,n=20)
                bead(0,0,.065,.053,MILK,depth=.46,n=16)
        for x,y in [(.148,-.436),(.063,-.528)]:
            disc(x,y,.274,.056,.042,BRASS,n=16)
            bead(x,y,.295,.042,GOLD,depth=.46,n=12)


def boom():
    with local(0,-.055,.15,roll=.03):
        for side in (-1,1):
            box(side*.397,.536,.06,.105,.27,.15,INK,.037)
        box(0,.632,.062,.885,.107,.15,INK,.043)
        box(0,.67,.085,.682,.05,.126,SILVER,.02)
        box(0,0,.02,1.63,.982,.318,INK,.112)
        box(0,0,.081,1.64,.961,.292,RED,.104)
        box(0,-.074,.227,1.525,.717,.102,WINE,.048)
        box(0,-.074,.252,1.48,.68,.092,INK,.045)
        box(-.141,.342,.233,.94,.13,.042,GLASS)
        for i in range(16):
            box(-.56+.055*i,.343,.26,.014,.078 if i%4==0 else .044,.012,MILK,.003)
        with local(joint=1):
            box(-.19,.343,.267,.034,.111,.023,HONEY,.005)
        for side in (-1,1):
            x = side*.391
            disc(x,-.072,.313,.324,.09,SILVER)
            disc(x,-.072,.351,.303,.047,RUBBER)
            hoop(x,-.072,.366,.238,.042,INK)
            with local(x,-.072,.347,joint=2):
                spin(0,0,0,[(.236,.008),(.233,.046),(.194,.046),(.133,.008),(.1,0),(.001,0)],RUBBER,36)
                bead(0,0,.02,.119,SILVER,depth=.78,n=24)
                hoop(0,0,.02,.124,.013,BRASS,24)
            disc(.50+.094*side,.338,.257,.069,.062,SILVER,n=20)
            disc(.50+.094*side,.338,.292,.05,.017,INK,n=16)
            box(.50+.094*side,.362,.302,.015,.05,.01,MILK)
        for i in range(3):
            box(.443+i*.084,.497,.085,.061,.084,.161,INK)
        with local(joint=3):
            box(-.548,.508,.097,.192,.095,.154,SILVER,.024)


def mic():
    with local(.048,-.058,.277,roll=-.63):
        # The grille weave is shaded in its own local coordinates.
        with local(0,.468,0,joint=1):
            bead(0,0,0,.397,MESH,aspect=1.04,n=48)
            with local(pitch=pi/2):
                disc(0,0,.00,.412,.092,INK,n=40)
                hoop(0,0,-.045,.395,.016,SILVER)
                hoop(0,0,.045,.395,.016,SILVER)
                hoop(0,0,0,.409,.012,PLUM)
        with local(pitch=pi/2):
            spin(0,0,0,[(.227,-.25),(.257,-.212),(.264,-.118),(.198,.002),
                        (.145,.79),(.127,.823)],INK)
            disc(0,0,-.134,.275,.093,GOLD)
            disc(0,0,-.02,.224,.081,PLUM)
            disc(0,0,.75,.162,.083,GOLD)
            disc(0,0,.81,.128,.081,RUBBER)
        with local(0,-.371,.188,pitch=.073):
            box(0,0,0,.112,.44,.041,RUBBER,.019)
            for i in range(5):
                with local(joint=i+2):
                    box(0,.134-.066*i,.022,.066,.029,.012,CYAN)
            bead(0,-.107,.023,.04,GOLD,depth=.46,n=16)


def lyre():
    with local(0,-.004,.138):
        rod((-.46,.48,.05),(.46,.48,.05),.058,GOLD,20)
        for i in range(-2,3):
            x = i*.119
            with local(joint=i+3):
                tube([(x,-.418+.0565*i,.03,.021) for i in range(17)],MILK,10)
            bead(x,.486,.103,.038,BRASS,n=12)
        for side in (-1,1):
            tube([(side*x,y,z,r) for x,y,z,r in [
                 (.02,-.568,.065,.132),(.32,-.51,.062,.141),(.51,-.293,.062,.128),
                 (.537,-.018,.048,.125),(.451,.334,.059,.079),(.437,.592,.052,.09),
                 (.529,.7,.047,.107),(.631,.652,.04,.067),(.666,.502,.031,.009)]],GOLD,20,5)
            tube([(side*x,y,z,r) for x,y,z,r in [
                 (.245,-.53,.174,.017),(.454,-.345,.183,.037),(.537,-.08,.165,.05),
                 (.497,.151,.157,.028),(.452,.355,.141,.005)]],TEAL,12,4)
            bead(side*.511,.64,.117,.086,TEAL,depth=.74)
            hoop(side*.511,.64,.168,.075,.014,GOLD,n=20)
        with local(pitch=-pi/2):
            spin(0,-.048,0,[(.387,-.824),(.391,-.76),(.317,-.748),(.225,-.688),(.192,-.52)],GOLD,40,aspect=.5)
        bead(0,-.546,.197,.165,GOLD,depth=.37,n=24)
        bead(0,-.546,.226,.13,TEAL,depth=.6,n=24)
        glint(0,-.544,.314,.065,GOLD)


def bolt():
    with local(.012,0,.145,roll=-.135):
        cut = [(.012,.839),(.501,.839),(.127,.176),(.624,.176),(-.32,-.926),
               (-.126,-.118),(-.606,-.118)]
        prism(cut,0,.198,SILVER,.078)
        with local(size=.886):
            prism(cut,.126,.184,BLUE,.056)
        with local(size=.807,joint=1):
            prism(cut,.223,.126,CYAN,.052)


def fretboard(base,end,m):
    box(0,(end+base)/2,.245,.178,end-base,.089,WOOD,.025)
    box(0,(end+base)/2,.282,.159,end-base,.057,INK,.015)
    for i in range(8):
        y = base+.051+(end-base-.088)*((i/7)**1.25)
        box(0,y,.315,.166,.017,.017,m,.005)
        if i in (2,4,6):
            bead(0,y-.045,.315,.017,MILK,n=10)
    for i in (-1,0,1):
        with local(joint=i+2):
            tube([(.038*i,-.495+(end+.624)*k/12,.337,.008) for k in range(13)],m,8)


def skull():
    # A single sculpt. Two deep sockets share a softened brow with the
    # cheekbones, and two intersecting cuts form the nose.
    import numpy as np
    import openvdb

    def sculpt(p):
        x,y,z = p
        x = abs(x)
        def oval(a,b,c,rx,ry,rz,angle=0):
            u,v = x-a,y-b
            dx,dy = u*cos(angle)+v*sin(angle),v*cos(angle)-u*sin(angle)
            return (np.sqrt((dx/rx)**2+(dy/ry)**2+((z-c)/rz)**2)-1)*min(rx,ry,rz)
        def union(a,b,k):
            h = np.clip(.5+.5*(b-a)/k,0,1)
            return b+(a-b)*h-k*h*(1-h)
        head = oval(0,.1,0,.617,.526,.414)
        head = union(head,oval(.377,-.119,.095,.189,.178,.234),.092)
        head = union(head,oval(0,-.249,.134,.33,.204,.241),.076)
        eye = oval(.263,.007,.341,.212,.176,.198,.249)
        nose = oval(.041,-.191,.355,.053,.098,.12,.343)
        return -union(-head,np.minimum(eye,nose),.036)

    size = .023
    bounds = np.array([-.73,-.60,-.50])
    p = np.mgrid[0:65,0:60,0:45]*size+bounds[:,None,None,None]
    grid = openvdb.FloatGrid(4*size)
    grid.copyFromArray(np.clip(sculpt(p),-4*size,4*size).astype('f'))
    verts,tris,quads = grid.convertToPolygons(isovalue=0.0,adaptivity=0.0)
    with local(0,-.238,.28,size=.944):
        surface('Ivory',verts*size+bounds,list(tris)+list(quads),MILK)
        for side in (-1,1):
            with local(.263*side,.007,.264,roll=side*.249):
                bead(0,0,0,.187,GLASS,aspect=.837,depth=.46,n=28)
                glint(0,-.01,.094,.082,LED,1.35)
            with local(side*.638,.037,-.014,roll=side*.074,yaw=side*1.1):
                disc(0,0,-.041,.268,.231,INK,.09)
                disc(0,0,.065,.243,.151,RED,.06)
                hoop(0,0,.125,.186,.018,GOLD)
                disc(0,0,.126,.159,.074,WINE)
                glint(0,0,.174,.098,GOLD)
        for i in (-1,1):
            with local(i*.038,-.197,.312,roll=.341*i):
                bead(0,0,0,.047,INK,aspect=1.72,n=16)
        with local(joint=1):
            box(0,-.412,.18,.569,.194,.199,INK,.087)
            for i in range(4):
                x = (i-1.5)*.136
                box(x,-.488+.67*x*x,.258-.80*x*x,.134,.198,.14,MILK,.059)
        arch = [(.70*cos(pi*i/32),.036+.638*sin(pi*i/32),-.027,.061) for i in range(33)]
        tube(arch,INK,n=16)
        tube([(x,y,z+.037,.036) for x,y,z,r in arch],RED,n=12)


def disco():
    with local(-.037,-.046,.246,roll=-.21):
        # A soft pink shell under short, flat mirrored tiles. The shader
        # turns the sphere and panels together about the local spindle.
        with local(joint=1):
            bead(0,0,0,.642,WINE,n=40)
            r = .683
            verts,faces = [],[]
            for i in range(12):
                a = pi*(i-5.5)/12
                n = max(4,round(24*cos(a)))
                for j in range(n):
                    for u,v in [(-1,-1),(1,-1),(1,1),(-1,1)]:
                        phi,theta = a+u*.465*pi/12,(j+v*.464)*tau/n
                        verts.append((r*cos(phi)*cos(theta),r*sin(phi),r*cos(phi)*sin(theta)))
                    h = len(verts)
                    faces.append((h-4,h-1,h-2,h-3))
            surface('Mirror tiles',verts,faces,PINK,smooth=False)
        with local(pitch=pi/2):
            disc(0,0,-.681,.147,.108,SILVER,n=24)
        hoop(0,.779,.012,.087,.033,SILVER,n=24)
    with local(joint=2):
        glint(.603,.461,.422,.206,MILK,1.31)
    with local(joint=3):
        glint(-.611,-.356,.482,.149,GOLD,1.35)


def moon():
    # A crescent with rounded horns and a small orbiting ringed planet.
    with local(-.053,-.002,.097,roll=.03):
        tube([(.171,.799,0,.002),(-.149,.672,.068,.103),(-.413,.42,.142,.186),
              (-.499,.103,.224,.253),(-.374,-.262,.232,.303),(-.036,-.474,.214,.303),
              (.395,-.473,.17,.204),(.674,-.32,.08,.096),(.827,-.112,0,.003)], MILK,28,6)
        glint(-.526,.065,.491,.111,GOLD,1.3)
        glint(-.252,-.434,.552,.068,GOLD,1.2)
    with local(.317,.288,.381,roll=.39,joint=1):
        bead(0,0,0,.285,PLUM,n=36)
        with local(pitch=-1.342):
            spin(0,0,0,[(.318,-.016),(.477,-.016),(.484,.012),(.322,.016)],SILVER,n=48,closed=True)
            hoop(0,0,0,.504,.011,GOLD,n=48)
    glint(-.132,.547,.428,.121,MILK,1.33)
    glint(.628,-.135,.391,.089,MILK,1.3)


def heart():
    # Match the character's love pose. The seam fades out before
    # reaching the broad, uninterrupted front surface.
    # Five flight feathers a side with a short row over their roots.
    for sign in (-1,1):
        with local(joint=(1 if sign<0 else 2)):
            for count,length,width,z in [(6,.74,.070,.085),(5,.40,.062,.160)]:
                for i in range(count):
                    a, k = (66-(96/(count-1))*i)*pi/180, length*(1-.088*i)
                    x, y = .36, .150-.062*i
                    def at(t,turn,w):
                        return (sign*(x+t*k*cos(a+turn)),y+t*k*sin(a+turn),z-.013*i+.03*t,w*width)
                    plume([at(0,0,.55),at(.30,-.24,.95),at(.66,-.10,1),at(.90,.07,.60),at(1.0,.14,.04)],GOLD)
    with local(0,-.032,.301,joint=3):
        rows = []
        for i in range(33):
            a = (i-16)*pi/32
            y = sin(a)
            t = max(0,min(1,(y-.08)/.84))
            w = t*t*(3-2*t)
            row = []
            for j in range(52):
                x,z = cos(a)*cos(tau*j/52),cos(a)*sin(tau*j/52)
                k = w*exp(-17*x*x)
                row.append((x*(.58+.224*y-.062*y*y), .584*y+.063*x*x-.25*k,
                            z*(.365+.035*y-.102*k)))
            rows.append(row)
        loft('Candy',rows,PINK)


def acoustic():
    with local(0,.061,.042,roll=-.696):
        # A pinched waist, dark binding and a spruce top.
        curve = [(.008,.102),(.172,.069),(.239,-.062),(.215,-.218),(.265,-.314),(.353,-.411),
                 (.383,-.546),(.312,-.731),(.164,-.817),(.012,-.833)]
        outline = [(x,y) for x,y in cubic(curve,4)]
        outline += [(-x,y) for x,y in reversed(outline)]
        prism(outline,.088,.194,WOOD,.034)
        prism(outline,.192,.047,MILK,.011)
        with local(size=.947,y=-.022):
            prism(outline,.222,.056,HONEY,.011)
        disc(0,-.225,.249,.137,.025,BRASS)
        disc(0,-.225,.263,.114,.028,GLASS)
        hoop(0,-.225,.276,.138,.011,MILK)
        box(0,-.511,.274,.312,.097,.083,WOOD,.025)
        box(0,-.493,.314,.237,.025,.021,MILK,.008)
        box(0,.731,.231,.201,.321,.112,WOOD,.039)
        for i in range(3):
            for side in (-1,1):
                y = .66+.088*i
                rod((side*.083,y,.235),(side*.139,y,.235),.018,GOLD)
                bead(side*.142,y,.235,.034,MILK,n=12)
        fretboard(-.089,.598,GOLD)


def maracas():
    for side in (-1,1):
        with local(side*.320,.028,.232,roll=-side*.265,size=.945,joint=1 if side<0 else 2):
            with local(pitch=pi/2):
                spin(0,0,0,[(.046,.021),(.096,.12),(.074,.583),(.091,.719),(.07,.782),(.001,.81)],WOOD,24)
                disc(0,0,.728,.102,.049,GOLD,n=20)
                disc(0,0,.191,.122,.121,GOLD,n=24)
            bead(0,.296,0,.344,TEAL if side>0 else RED,aspect=1.28,n=36)
            with local(0,.296,0,pitch=pi/2):
                spin(0,0,0,[(.33,-.148),(.35,-.056),(.35,.051),(.33,.148)],HONEY,36)
                for k in (-1,1):
                    hoop(0,0,.127*k,.333,.022,MILK,32)
                for i in range(11):
                    with local(roll=tau*i/11):
                        bead(.346,0,0,.044,WINE,n=12)
