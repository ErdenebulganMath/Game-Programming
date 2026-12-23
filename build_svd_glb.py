#!/usr/bin/env python3
"""Builds assets/svd/svd_dragunov.glb from tools/svd_reference_sheet.png.
Units: metres. -Z = muzzle, +Y = up, +X = shooter's right. Origin: bore axis at the rear of the receiver.
All coordinates below are pixels of the sheet's FIRST view (muzzle to the right, 1 px ~ 1 mm)."""
import json, struct, io, math, os
import numpy as np, mapbox_earcut as earcut
from PIL import Image, ImageFilter
from scipy import ndimage

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
S = 1.14 / (1285 - 283)          # muzzle lands on z = -1.14
OX, OY = 283.0, 125.0            # rear of receiver, bore axis
W, H = 1344.0, 756.0

# ---------------------------------------------------------------- texture: bleed the gun colours into the black
src = np.array(Image.open(os.path.join(ROOT, "tools/svd_reference_sheet.png")).convert("RGB"))
mask = ndimage.binary_opening(src.max(axis=2) > 24, iterations=1)
idx = ndimage.distance_transform_edt(~mask, return_distances=False, return_indices=True)
tex = Image.fromarray(src[idx[0], idx[1]]).resize((2688, 1512), Image.LANCZOS)
tex = tex.filter(ImageFilter.UnsharpMask(1.6, 60, 2))
buf = io.BytesIO(); tex.save(buf, "JPEG", quality=93); TEX = buf.getvalue()

# ---------------------------------------------------------------- mesh collection
MATS = {"wood": (0.34, 0.0), "steel": (0.42, 0.45), "scope": (0.48, 0.35), "rubber": (0.85, 0.0), "leather": (0.75, 0.0)}
parts = {}                        # (node, material) -> [positions, normals, uvs]

def P(px, py, x=0.0):
    return np.array([x * S, (OY - py) * S, -(px - OX) * S])

def uv_for(p, n):
    """planar projection from the view of the sheet that the face looks towards"""
    px, py, x = OX - p[2] / S, OY - p[1] / S, p[0] / S
    if abs(n[0]) >= 0.5 * abs(n[1]):
        if n[0] >= 0: u, v = px, py                    # right flank: 1st view
        else:         u, v = 1342 - px, py + 222       # left flank: 2nd view (muzzle left)
    elif n[1] > 0:    u, v = px, 554 + x               # 3rd view (top)
    else:             u, v = px, 686 - x               # 4th view (bottom)
    return (u / W, v / H)

def tri(node, mat, a, b, c, na=None, nb=None, nc=None, out=None, uv=None):
    fn = np.cross(b - a, c - a)
    L = np.linalg.norm(fn)
    if L < 1e-12: return
    ref = out if out is not None else (na + nb + nc if na is not None else fn)
    if np.dot(fn, ref) < 0:
        b, c, nb, nc, fn = c, b, nc, nb, -fn
        if uv is not None: uv = [uv[0], uv[2], uv[1]]
    fn = fn / L
    if na is None: na = nb = nc = fn
    d = parts.setdefault((node, mat), [[], [], []])
    for i, (p, n) in enumerate(((a, na), (b, nb), (c, nc))):
        d[0].append(p); d[1].append(n / np.linalg.norm(n))
        if mat == "rubber":  d[2].append((282 / W, 66 / H))           # plain dark rubber
        else:                d[2].append(uv[i] if uv is not None else uv_for(p, fn))

# ---------------------------------------------------------------- bevelled side-profile extrusion
def area(r):
    x, y = r[:, 0], r[:, 1]
    return 0.5 * np.sum(x * np.roll(y, -1) - np.roll(x, -1) * y)

def inset(r, d):
    """moves a ring d px into the solid (outer rings have +area, holes -area)"""
    e = np.roll(r, -1, 0) - r
    e /= np.linalg.norm(e, axis=1)[:, None] + 1e-9
    n = np.stack([-e[:, 1], e[:, 0]], 1)             # inward for +area
    m = n + np.roll(n, 1, 0)
    m /= np.linalg.norm(m, axis=1)[:, None] + 1e-9
    k = 1.0 / np.clip(np.sum(m * n, 1), 0.5, 1.0)
    return r + m * (d * k)[:, None]

def slab(node, mat, outer, hw, holes=(), bevel=3.0, x=0.0):
    rings = []
    for i, r in enumerate([outer, *holes]):
        r = np.array(r, float)
        if (area(r) > 0) != (i == 0): r = r[::-1]
        rings.append(r)
    b = min(bevel, hw * 0.8)
    steps = 3 if b > 0 else 0
    levels = [(math.sin(a) * b, math.cos(a) * b) for a in np.linspace(0, math.pi / 2, steps + 1)] if steps else [(0, 0)]
    # (lateral offset from the flat face, inset): flat face has inset b and lateral hw
    prof = [(hw - b + math.cos(t) * b, b - math.sin(t) * b) for t in np.linspace(0, math.pi / 2, steps + 1)] if steps else [(hw, 0.0)]
    cap = [inset(r, prof[0][1]) if prof[0][1] else r for r in rings]
    v2 = np.vstack(cap)
    ends = np.cumsum([len(r) for r in cap]).astype(np.uint32)
    f = earcut.triangulate_float64(v2, ends)
    for side in (-1.0, 1.0):
        out = np.array([side, 0, 0.0])
        for i in range(0, len(f), 3):
            tri(node, mat, *[P(*v2[j], x + side * prof[0][0]) for j in f[i:i + 3]], out=out)
    seq = [(-l, d) for l, d in prof] + [(l, d) for l, d in prof[::-1]]
    for r in rings:
        loops = [np.array([P(*q, x + lat) for q in (inset(r, d) if d else r)]) for lat, d in seq]
        e = np.roll(r, -1, 0) - r
        deep = [inset(r, 4 + 7 * j / max(1, len(loops) - 1)) for j in range(len(loops))]
        uvs = [[(q[0] / W, q[1] / H) for q in dr] for dr in deep]
        for j, (l0, l1) in enumerate(zip(loops, loops[1:])):
            for k in range(len(r)):
                k2 = (k + 1) % len(r)
                ex, ey = e[k] / (np.linalg.norm(e[k]) + 1e-9)
                lat = (l0[k][0] + l1[k][0]) / 2 / S - x
                out = np.array([np.clip(lat / hw, -1, 1) * 0.6, ex, ey])   # outward = (-inward) in (y, z)
                u0, u1 = uvs[j], uvs[j + 1]
                tri(node, mat, l0[k], l0[k2], l1[k2], out=out, uv=[u0[k], u0[k2], u1[k2]])
                tri(node, mat, l0[k], l1[k2], l1[k], out=out, uv=[u0[k], u1[k2], u1[k]])

def box(node, mat, x0, y0, x1, y1, hw, x=0.0, bevel=1.2):
    slab(node, mat, [(x0, y0), (x1, y0), (x1, y1), (x0, y1)], hw, bevel=bevel, x=x)

# ---------------------------------------------------------------- lofts and cylinders
def loft(node, mat, sections, seg=32, power=2.0, caps=True):
    """sections: (px, centre_py, half_height, half_width) along the barrel; power > 2 = squarer section"""
    rings = []
    for px, cy, ry, rx in sections:
        t = np.linspace(0, 2 * math.pi, seg, endpoint=False)
        c, s = np.cos(t), np.sin(t)
        xs = np.sign(s) * np.abs(s) ** (2 / power) * rx
        ys = np.sign(c) * np.abs(c) ** (2 / power) * ry
        rings.append(np.array([P(px, cy - yy, xx) for xx, yy in zip(xs, ys)]))
    for i in range(len(rings) - 1):
        a, b = rings[i], rings[i + 1]
        def normals(r, o):
            tang = np.roll(r, -1, 0) - np.roll(r, 1, 0)
            n = np.cross(o - r, tang)
            ctr = (r.mean(0) + o.mean(0)) / 2
            flip = np.sign(np.sum(n[:, :2] * (r - ctr)[:, :2], 1)); flip[flip == 0] = 1
            return n * flip[:, None]
        step = abs(sections[i + 1][0] - sections[i][0]) < 0.5
        na, nb = normals(a, b), -normals(b, a)
        nb = np.where(np.sum(na * nb, 1)[:, None] < 0, -nb, nb)
        for k in range(seg):
            k2 = (k + 1) % seg
            if step:
                grow = sections[i + 1][2] > sections[i][2]
                o = np.array([0, 0, 1.0 if grow else -1.0])
                tri(node, mat, a[k], b[k], b[k2], out=o); tri(node, mat, a[k], b[k2], a[k2], out=o)
            else:
                tri(node, mat, a[k], b[k], b[k2], na[k], nb[k], nb[k2])
                tri(node, mat, a[k], b[k2], a[k2], na[k], nb[k2], na[k2])
    if caps:
        for r, z in ((rings[0], 1.0), (rings[-1], -1.0)):
            c = r.mean(0)
            for k in range(seg):
                tri(node, mat, c, r[k], r[(k + 1) % seg], out=np.array([0, 0, z]))

def lathe(node, mat, cy, prof, seg=28):
    loft(node, mat, [(px, cy, r, r) for px, r in prof], seg)

def cyl(node, mat, p0, p1, r, seg=16):
    """cylinder between two (px, py, x) points, any direction"""
    a, b = P(*p0), P(*p1); r *= S
    d = (b - a) / np.linalg.norm(b - a)
    u = np.cross(d, [0, 1, 0] if abs(d[1]) < 0.9 else [1, 0, 0]); u /= np.linalg.norm(u); v = np.cross(d, u)
    n = [math.cos(t) * u + math.sin(t) * v for t in np.linspace(0, 2 * math.pi, seg, endpoint=False)]
    for k in range(seg):
        k2 = (k + 1) % seg
        tri(node, mat, a + n[k] * r, b + n[k] * r, b + n[k2] * r, n[k], n[k], n[k2])
        tri(node, mat, a + n[k] * r, b + n[k2] * r, a + n[k2] * r, n[k], n[k2], n[k2])
        tri(node, mat, a, a + n[k] * r, a + n[k2] * r, out=-d)
        tri(node, mat, b, b + n[k] * r, b + n[k2] * r, out=d)

def A(*pts):   # points read on the 2.958x zoom of the rear half
    return [(50 + u / 2.958, 30 + v / 2.958) for u, v in pts]

# ---------------------------------------------------------------- stock, grip, cheek rest
slab("Body", "wood",
     A((42,296),(70,288),(400,289),(692,289),(712,318),(800,350),(876,372),(872,452),(826,462),(808,500),(797,540),(793,590),
       (735,600),(680,592),(645,578),(630,545),(596,526),(470,532),(330,546),(230,562),(150,578),(66,586),(56,470)),
     17, holes=[
        A((92,378),(100,356),(128,347),(245,347),(270,362),(276,385),(273,448),(252,462),(130,461),(108,452),(95,425)),
        A((422,353),(440,370),(470,355),(660,352),(700,372),(708,405),(694,450),(672,488),(640,496),(520,500),(445,503),(422,462))], bevel=4)
slab("Body", "rubber", A((34,292),(50,286),(74,586),(58,590),(44,480)), 19, bevel=2)    # butt plate (plain dark)
cyl("Body", "steel", (50+158/2.958, 30+345/2.958, 0), (50+168/2.958, 30+468/2.958, 0), 3.5)
slab("Body", "rubber", A((640,576),(680,588),(735,597),(793,588),(790,606),(730,610),(650,594)), 18, bevel=2)
slab("Body", "leather", A((283,268),(296,254),(320,250),(525,250),(546,258),(552,285),(530,297),(290,300),(281,292)), 23, bevel=9)
box("Body", "steel", *A((370,300))[0], *A((422,338))[0], 20)

# ---------------------------------------------------------------- receiver
slab("Body", "steel",
     A((694,272),(718,232),(750,200),(775,192),(1250,194),(1578,198),(1578,345),(1510,352),(1470,370),(1200,400),(876,402),
       (870,372),(800,350),(712,318),(694,295)), 17, bevel=5)
loft("Body", "steel", [(312, 100, 3, 8), (330, 96, 8, 13), (360, 96, 9, 14.5), (583, 97, 9, 14.5)], seg=24, power=2.6)  # dust cover
box("Body", "steel", 581, 93, 600, 143, 22, bevel=3)                                    # rear hand-guard ferrule
box("Body", "steel", *A((1228,213))[0], *A((1552,296))[0], 3, x=17, bevel=2)            # bolt carrier
cyl("Body", "steel", (525, 108, 17), (525, 108, 31), 4.5)                               # charging handle
slab("Body", "steel", A((945,335),(965,318),(1045,322),(1095,303),(1180,315),(1182,332),(1100,325),(1055,350),(970,360),(945,352)),
     1.8, x=18.2, bevel=1)                                                              # safety lever
for q in ((965,343), (1196,382), (720,285)):
    u, v = A(q)[0]; cyl("Body", "steel", (u, v, 16), (u, v, 20.5), 3.5, 12)
# trigger guard, trigger, magazine catch
slab("Body", "steel", A((876,400),(892,400),(894,450),(915,474),(945,481),(1005,481),(1032,462),(1045,430),(1060,400),(1076,400),
                        (1052,445),(1042,472),(1010,494),(935,494),(898,478),(877,448)), 6, bevel=1.5)
slab("Trigger", "steel", A((930,400),(946,400),(938,428),(940,450),(950,468),(936,462),(927,440),(926,420)), 4, bevel=1)
slab("Body", "steel", A((1162,400),(1205,400),(1198,445),(1184,475),(1180,445),(1164,440)), 7, bevel=1.5)

# ---------------------------------------------------------------- magazine (separate node for reloading)
MAG = A((1218,365),(1478,358),(1481,430),(1492,510),(1510,578),(1400,605),(1248,648),(1232,590),(1220,480),(1214,400))
slab("Magazine", "steel", MAG, 13, bevel=3)
for side in (-13.4, 13.4):
    for q in ([(1262,398),(1274,398),(1300,578),(1288,580)], [(1302,398),(1314,398),(1334,570),(1322,572)],
              [(1256,398),(1352,394),(1353,406),(1257,411)], [(1258,480),(1358,470),(1360,482),(1260,492)],
              [(1416,400),(1428,400),(1446,540),(1434,542)], [(1400,468),(1462,460),(1464,471),(1402,480)],
              [(1244,600),(1496,546),(1500,562),(1248,618)]):
        slab("Magazine", "steel", A(*q), 1.6, x=side, bevel=1.2)

# ---------------------------------------------------------------- hand-guard, rear sight, gas system, barrel
loft("Body", "wood", [(598,119,29,21),(601,119,31,23),(650,119,31,23.5),(700,118,28,23),(800,116,26.5,22),(873,116,26.5,22),(876,116,25,20.5)],
     seg=40, power=2.7)
loft("Body", "steel", [(875,117,29,21),(884,117,29,21)], seg=32, power=2.7)            # front ferrule
for side in (-1, 1):                                                                    # cooling slots
    for cx, cy in ((735,113),(790,113),(846,113),(709,127),(764,127),(819,127)):
        x = side * (22.9 if cx < 750 else 22.2)
        slab("Body", "rubber", [(cx-12,cy-2),(cx-9,cy-3.4),(cx+9,cy-3.4),(cx+12,cy-2),(cx+12,cy+2),(cx+9,cy+3.4),(cx-9,cy+3.4),(cx-12,cy+2)],
             0.7, x=x, bevel=0)
box("Body", "steel", 588, 83, 642, 90, 7)                                               # rear sight base / leaf
box("Body", "steel", 590, 79, 598, 85, 9)
lathe("Body", "steel", 104, [(883,6.5),(905,6.5),(905,8.5),(912,8.5),(912,7),(955,7)], 18)
slab("Body", "steel", [(950,97),(962,97),(968,115),(982,119),(982,132),(952,132),(952,118),(960,115)], 10, bevel=2)   # gas block
lathe("Body", "steel", 125, [(596,11),(884,10.5),(884,8),(1163,7.6),(1163,10),(1200,10),(1200,8),(1205,8)], 24)
lathe("Body", "steel", 125, [(1205,8),(1208,11.5),(1279,11.5),(1280,9.5),(1285,9.5)], 24)                             # flash hider
for t in range(5):                                                                      # flash hider slots
    a = t * 2 * math.pi / 5 + math.pi / 2
    cyl("Body", "rubber", (1218, 125 - 10.4 * math.sin(a), 10.4 * math.cos(a)), (1270, 125 - 10.4 * math.sin(a), 10.4 * math.cos(a)), 1.8, 8)
lathe("Body", "steel", 125, [(1164,12),(1188,12)], 24)                                  # front sight collar
slab("Body", "steel", [(1166,116),(1174,100),(1186,100),(1188,116)], 4, bevel=1)
box("Body", "steel", 1167, 133, 1174, 142, 4)
ring = lambda r, n=20: [(1180 + r * math.cos(t), 92 + r * math.sin(t)) for t in np.linspace(0, 2 * math.pi, n, endpoint=False)]
for t in np.linspace(0, 2 * math.pi, 24, endpoint=False):                               # sight hood (seen from behind)
    t2 = t + 2 * math.pi / 24
    cyl("Body", "steel", (1180, 92 - 9 * math.sin(t), 9 * math.cos(t)), (1180, 92 - 9 * math.sin(t2), 9 * math.cos(t2)), 2.2, 8)
cyl("Body", "steel", (1180, 101, 0), (1180, 89, 0), 1.3, 8)                             # front post

# ---------------------------------------------------------------- leather strap and folded bipod
loft("Bipod", "leather", [(815,117,30,24.5),(833,117,30,24.5)], seg=40, power=2.7)
slab("Bipod", "steel", [(810,143),(838,143),(838,154),(826,160),(826,184),(810,184)], 14, bevel=2)
for side in (-22, 22):
    y = 176
    cyl("Bipod", "steel", (814, y, side), (968, y + 3, side), 6)
    cyl("Bipod", "steel", (965, y + 3, side), (1026, y + 4, side), 4.5)
    cyl("Bipod", "steel", (936, y + 2.5, side), (946, y + 2.6, side), 7.5)
    slab("Bipod", "steel", [(1022,166),(1028,162),(1032,178),(1031,192),(1024,196),(1021,184)], 6, x=side, bevel=1.5)
    slab("Bipod", "steel", [(932,185),(958,189),(962,194),(936,192)], 2.5, x=side, bevel=1)
cyl("Bipod", "steel", (818, 176, -26), (818, 176, 26), 5)

# ---------------------------------------------------------------- PSO-1 scope
SC = 65
lathe("Scope", "rubber", SC, [(241,17),(244,26),(250,21),(253,23),(256,19),(259,22),(262,19),(265,22)], 36)
lathe("Scope", "rubber", SC, [(262,21),(297,21.5),(298,19.5),(323,18.5)], 36)
lathe("Scope", "scope", SC, [(323,18),(329,17.5),(349,11),(381,10),(382,19),(392,20),(442,20),(444,18),(478,17.5),(482,14.5),(535,14.5),(537,13)], 36)
lathe("Scope", "rubber", SC, [(536.5,11.5),(537.5,11.5)], 28)                           # objective glass
cyl("Scope", "scope", (425, 50, 0), (425, 38, 0), 9, 20)                                # elevation turret
cyl("Scope", "steel", (425, 38, 0), (425, 33, 0), 7, 20)
cyl("Scope", "scope", (422, 66, -14), (422, 66, -31), 10, 20)                           # windage drum
cyl("Scope", "steel", (423, 67, 15), (423, 67, 22), 9, 20)
cyl("Scope", "scope", (1342-964, 317-222, -25), (1342-975, 317-222, -25), 12.5, 20)     # reticle lamp / battery housing
cyl("Scope", "scope", (1342-975, 317-222, -25), (1342-996, 317-222, -25), 10, 20)
# side mount on the left flank (measured on the 2nd view)
L = lambda *q: [(1342 - u, v - 222) for u, v in q]
slab("Scope", "scope", L((852,362),(875,354),(975,354),(975,372),(940,377),(880,373),(852,368)), 4, x=-22, bevel=1.5)
for u0, u1 in ((854, 875), (938, 961)):
    slab("Scope", "scope", L((u0,300),(u1,300),(u1,373),(u0,368)), 3, x=-25, bevel=1.5)
    slab("Scope", "scope", L((u0,296),(u1,296),(u1,305),(u0,305)), 11, x=-16, bevel=2)   # arm under the tube
    for v in (357, 367):
        u = (u0 + u1) / 2; cyl("Scope", "steel", (1342-u, v-222, -27), (1342-u, v-222, -30.5), 3.6, 12)
slab("Scope", "scope", L((858,311),(886,311),(886,340),(858,340)), 6, x=-27, bevel=2)
slab("Scope", "scope", L((910,357),(936,357),(936,378),(910,378)), 3, x=-27, bevel=1)
slab("Scope", "scope", [(353,80),(410,80),(410,95),(353,95)], 9, x=-9, bevel=2)

# ---------------------------------------------------------------- write GLB
bin_ = bytearray(); views = []; accs = []
def view(data, target=None):
    while len(bin_) % 4: bin_.append(0)
    v = {"buffer": 0, "byteOffset": len(bin_), "byteLength": len(data)}
    if target: v["target"] = target
    views.append(v); bin_.extend(data); return len(views) - 1
def acc(a, typ):
    a = np.asarray(a, np.float32)
    d = {"bufferView": view(a.tobytes(), 34962), "componentType": 5126, "count": len(a), "type": typ}
    if typ == "VEC3": d["min"] = a.min(0).tolist(); d["max"] = a.max(0).tolist()
    accs.append(d); return len(accs) - 1

names = list(MATS)
materials = [{"name": n, "pbrMetallicRoughness": {"baseColorTexture": {"index": 0},
              "baseColorFactor": {"rubber": [0.3, 0.3, 0.3, 1], "leather": [0.72, 0.68, 0.66, 1]}.get(n, [1, 1, 1, 1]),
              "roughnessFactor": r, "metallicFactor": m}} for n, (r, m) in MATS.items()]
nodes, meshes = [{"name": "SVD_Dragunov", "children": []}], []
for node in ("Body", "Scope", "Magazine", "Trigger", "Bipod"):
    prims = [{"attributes": {"POSITION": acc(d[0], "VEC3"), "NORMAL": acc(d[1], "VEC3"), "TEXCOORD_0": acc(d[2], "VEC2")},
              "material": names.index(m)} for (n, m), d in parts.items() if n == node]
    meshes.append({"name": node, "primitives": prims})
    nodes[0]["children"].append(len(nodes)); nodes.append({"name": node, "mesh": len(meshes) - 1})
img = view(TEX)
while len(bin_) % 4: bin_.append(0)
g = {"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": [0]}], "nodes": nodes, "meshes": meshes,
     "materials": materials, "textures": [{"source": 0, "sampler": 0}], "samplers": [{"magFilter": 9729, "minFilter": 9987, "wrapS": 33071, "wrapT": 33071}],
     "images": [{"bufferView": img, "mimeType": "image/jpeg", "name": "svd_albedo"}],
     "accessors": accs, "bufferViews": views, "buffers": [{"byteLength": len(bin_)}]}
js = json.dumps(g).encode(); js += b" " * (-len(js) % 4)
out = os.path.join(ROOT, "assets/svd/svd_dragunov.glb")
with open(out, "wb") as f:
    f.write(struct.pack("<III", 0x46546C67, 2, 28 + len(js) + len(bin_)))
    f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
    f.write(struct.pack("<II", len(bin_), 0x004E4942) + bytes(bin_))
print(out, os.path.getsize(out), "triangles:", sum(len(d[0]) for d in parts.values()) // 3)
