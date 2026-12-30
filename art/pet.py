"""Builds the low-poly pet, saves pet.blend, and renders its frames into the asset catalog.

Run: /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P art/pet.py
The pet faces -Y and stands about 1.8 heads tall. Body measurements are in
reference-sheet pixels, scaled by K.
Timeline: see CLIPS. The landing smoke and cracks live in a second scene, "fx".
"""
import json
import os
import random
from math import cos, pi, radians, sin, tan

import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
ASSETS = os.path.join(HERE, "../macbooksprite/Assets.xcassets")
SIZE = 72           # rendered pixels; PetView.spriteSize must match
ORTHO = 18.3        # world units across the frame
OUTLINE = 0.3
K = 15.5 / 382      # reference-sheet pixels to world units
WALK = 14           # frames per walk cycle; must match PetView.runFrames
STEP = 2            # pixels the pet moves per walk frame; must match PetView.stepPerFrame
YAW = radians(40)   # how far the pet turns toward its walking direction
PITCH = radians(8)  # camera looks down by this much
LIGHT = Vector((-0.4, -0.8, 0.7)).normalized()

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


def rgb(h):
    def lin(c):
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    return tuple(lin(int(h[i:i + 2], 16) / 255) for i in (0, 2, 4)) + (1,)


def toon(name, *stops):
    """Unlit material; each face takes one flat tone from its angle to LIGHT."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    n, l = m.node_tree.nodes, m.node_tree.links
    n.clear()
    out, em = n.new("ShaderNodeOutputMaterial"), n.new("ShaderNodeEmission")
    l.new(em.outputs[0], out.inputs[0])
    if len(stops) == 1:
        em.inputs[0].default_value = rgb(stops[0][1])
        return m
    geo, dot, ramp = (n.new(t) for t in ("ShaderNodeNewGeometry", "ShaderNodeVectorMath", "ShaderNodeValToRGB"))
    dot.operation = "DOT_PRODUCT"
    dot.inputs[1].default_value = LIGHT
    ramp.color_ramp.interpolation = "CONSTANT"
    els = ramp.color_ramp.elements
    while len(els) < len(stops):
        els.new(0.5)
    for e, (pos, col) in zip(els, stops):
        e.position, e.color = pos, rgb(col)
    l.new(geo.outputs["True Normal"], dot.inputs[0])
    l.new(dot.outputs["Value"], ramp.inputs[0])
    l.new(ramp.outputs[0], em.inputs[0])
    return m


def outline_mat():
    """Dark on back faces, invisible on front faces: an inverted-hull outline."""
    m = toon("outline", (0, "4a2c1d"))
    n, l = m.node_tree.nodes, m.node_tree.links
    em = next(x for x in n if x.type == "EMISSION")
    out = next(x for x in n if x.type == "OUTPUT_MATERIAL")
    geo, clear, mix = (n.new(t) for t in ("ShaderNodeNewGeometry", "ShaderNodeBsdfTransparent", "ShaderNodeMixShader"))
    l.new(geo.outputs["Backfacing"], mix.inputs[0])
    l.new(clear.outputs[0], mix.inputs[1])
    l.new(em.outputs[0], mix.inputs[2])
    l.new(mix.outputs[0], out.inputs[0])
    return m


SKIN = toon("skin", (0, "a87d55"), (0.12, "c9a878"), (0.45, "e0cba0"), (0.86, "f3e5c0"))
INK = toon("ink", (0, "2a1712"))
BLUSH = toon("blush", (0, "e39a7c"))
LINE = outline_mat()
METAL = toon("metal", (0, "5b6b86"), (0.3, "8496b3"), (0.7, "b4c3d8"))
COVER = toon("cover", (0, "8f2f2b"), (0.3, "c4473c"), (0.7, "e2685a"))
PAPER = toon("paper", (0, "cfc6b0"), (0.4, "f6f0e0"))
SMOKE = toon("smoke", (0, "a9a3a6"), (0.2, "d3ced0"), (0.55, "f7f5f4"))
ROCK = toon("rock", (0, "5a5058"), (0.3, "857a80"), (0.7, "b3a9ac"))
CHIP = toon("chip", (0, "d9d2cb"))
WHITE = toon("white", (0, "ffffff"))


def link(ob, parent):
    scene.collection.objects.link(ob)
    ob.parent = parent
    return ob


def pivot(name, loc, parent=None):
    ob = link(bpy.data.objects.new(name, None), parent)
    ob.location = loc
    return ob


def outlined(ob):
    hull = link(bpy.data.objects.new(ob.name + "_outline", ob.data.copy()), ob)
    for v, src in zip(hull.data.vertices, ob.data.vertices):
        v.co += src.normal * OUTLINE
    hull.data.materials[0] = LINE
    return ob


def box(name, parent, loc, size, mat, rot=(0, 0, 0)):
    """Outlined box in world units; rot in degrees."""
    me = bpy.data.meshes.new(name)
    me.from_pydata([(x * size[0] / 2, y * size[1] / 2, z * size[2] / 2)
                    for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)], [],
                   [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)])
    me.materials.append(mat)
    ob = link(bpy.data.objects.new(name, me), parent)
    ob.location, ob.rotation_euler = loc, [radians(d) for d in rot]
    return outlined(ob)


def loft(name, parent, loc, rings, seg=10, tilt=0.0):
    """Faceted tube plus outline hull. Rings are (z, half width, front, back, x offset) in sheet pixels."""
    fit = 1 / cos(pi / seg)  # a facet, not a seam, faces front
    verts = []
    for z, rx, front, back, cx in rings:
        for i in range(seg):
            a = 2 * pi * (i + 0.5) / seg
            y = sin(a)
            verts.append(Vector((cx + rx * fit * cos(a), (front if y < 0 else back) * fit * y, z)) * K)
    n = len(rings)
    faces = [(r * seg + i, (r + 1) * seg + i, (r + 1) * seg + (i + 1) % seg, r * seg + (i + 1) % seg)
             for r in range(n - 1) for i in range(seg)]
    faces += [tuple(range(seg)), tuple(reversed(range((n - 1) * seg, n * seg)))]
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], faces)  # rings run top to bottom
    me.materials.append(SKIN)
    ob = link(bpy.data.objects.new(name, me), parent)
    ob.location = Vector(loc) * K
    ob.rotation_euler.y = tilt
    return outlined(ob)


def ball(name, parent, loc, rx, ry, rz, seg=8, tilt=0.0):
    lat = [radians(d) for d in (75, 45, 15, -15, -45, -75)]
    return loft(name, parent, loc, [(rz * sin(a), rx * cos(a), ry * cos(a), ry * cos(a), 0) for a in lat], seg, tilt)


def decal(name, target, x, z, w, h, mat, sides=4):
    """Flat shape sitting on the front of target, at x/z in target space."""
    ok, hit, nrm, _ = target.ray_cast(Vector((x, -50, z)), Vector((0, 1, 0)))
    assert ok, name
    off = pi / 4 if sides == 4 else 0
    k = 2 ** 0.5 if sides == 4 else 1
    verts = []
    for i in range(sides):
        dx = k * w / 2 * cos(off + 2 * pi * i / sides)
        dz = k * h / 2 * sin(off + 2 * pi * i / sides)
        # Slide along the facet's plane so the shape stays undistorted from the front.
        dy = -(nrm.x * dx + nrm.z * dz) / nrm.y
        # Cancel the camera pitch, or level brows render tilted.
        verts.append(hit + nrm * 0.2 + Vector((dx, dy, dz - dy * tan(PITCH))))
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], [range(sides)])
    me.materials.append(mat)
    return link(bpy.data.objects.new(name, me), target)


root = pivot("pet", (0, 0, 0))
HIP = 83 * K
hips = pivot("hips", (0, 0, HIP), root)
loft("torso", hips, (0, 0, 0), [(82, 30, 24, 24, 0), (68, 40, 33, 33, 0), (30, 43, 33, 33, 0),
                               (0, 58, 38, 38, 0), (-22, 50, 34, 34, 0), (-34, 20, 20, 20, 0)])
neck = pivot("neck", (0, 0, 77 * K), hips)
head = loft("head", neck, (0, 0, 0), [
    (220, 30, 30, 30, 0), (212, 61, 57, 62, 0), (184, 97, 104, 102, 0), (123, 110, 114, 115, 0),
    (83, 117, 113, 115, 0), (62, 112, 118, 112, 0), (33, 91, 113, 99, 0), (10, 54, 72, 68, 0),
    (0, 20, 26, 26, 0)], seg=12)
for s in (-1, 1):
    ball("ear", neck, (s * 118, 2, 66), 37, 25, 43, tilt=s * radians(12))
bpy.context.view_layer.update()
open_eyes, shut_eyes = [], []
for s in (-1, 1):
    decal("brow", head, s * 1.9, 4.75, 1.9, 0.7, INK)
    open_eyes.append(decal("eye", head, s * 1.6, 2.85, 0.95, 1.9, INK))
    shut_eyes.append(decal("eye_shut", head, s * 1.6, 2.5, 1.6, 0.55, INK))
    decal("blush", head, s * 2.9, 1.75, 1.4, 0.8, BLUSH, sides=8)

mouth = decal("yawn", head, 0, 0.95, 1.3, 1.2, INK, sides=8)

arms, legs, strides = [], [], []
for s in (-1, 1):
    a = pivot("arm", (s * 34 * K, 0, 64 * K), hips)
    down = -s * radians(52)  # sleeves run diagonally out from the shoulder
    loft("sleeve", a, (0, 0, 0), [(6, 10, 10, 10, 0), (-4, 16, 16, 16, 0), (-58, 24, 22, 22, 0),
                                 (-66, 14, 14, 14, 0)], seg=8, tilt=down)
    ball("hand", a, (s * 66, 0, -49), 34, 32, 34)
    arms.append(a)
    g = pivot("leg", (0, 0, HIP), root)
    loft("leg", g, (0, 0, 0), [(6, 22, 26, 26, s * 32), (-10, 31, 36, 36, s * 35), (-66, 36, 40, 40, s * 51),
                              (-74, 40, 52, 42, s * 52), (-83, 40, 52, 42, s * 52)], seg=8)
    # Slide the sole forward (-Y) by leaning the leg, which keeps the foot flat.
    strides.append([])
    for ob in (g.children[0], g.children[0].children[0]):
        ob.shape_key_add(name="Basis")
        key = ob.shape_key_add(name="stride")
        key.slider_min, key.slider_max = -5, 5
        for pt in key.data:
            pt.co.y += min(pt.co.z, 0) / HIP
        strides[-1].append(key)
    legs.append(g)


laptop = pivot("laptop", (0, -3.9, 3.5), root)
box("base", laptop, (0, 0, 0), (6.4, 3.0, 0.3), METAL)
box("screen", laptop, (0, -1.9, 1.7), (6.4, 0.3, 3.6), METAL, rot=(14, 0, 0))
box("logo", laptop, (0, -2.1, 1.8), (1.1, 0.1, 1.1), WHITE, rot=(14, 0, 0))

book = pivot("book", (0, -5.6, 4.6), root)
for s in (-1, 1):
    box("cover", book, (s * 1.6, 0.5, 0), (3.3, 0.2, 3.8), COVER, rot=(0, 0, s * 18))
    box("pages", book, (s * 1.5, 0.75, 0.25), (3.0, 0.25, 3.8), PAPER, rot=(0, 0, s * 18))
zs = []
for _ in range(2):
    z = pivot("z", (0, 0, 0), root)
    for name, h, w, turn in (("top", 0.75, 1.7, 0), ("slash", 0, 1.7, -45), ("low", -0.75, 1.7, 0)):
        box(name, z, (0, 0, h), (w, 0.3, 0.35), WHITE, rot=(0, turn, 0))
    zs.append(z)

SIT = 41 * K  # how far the hips drop when sitting with legs out in front


def show(obs, on, frame):
    for ob in obs:
        for o in (ob, *ob.children_recursive):
            o.hide_render = o.hide_viewport = not on
            o.keyframe_insert("hide_render", frame=frame)
            o.keyframe_insert("hide_viewport", frame=frame)


def pose(frame, yaw=0.0, bob=0.0, roll=0.0, nod=0.0, look=0.0, tilt=0.0, arm=(0, 0), lift=(0, 0), reach=0.0,
         stride=(0, 0), step=(0, 0), sit=False, shut=False, yawn=False, prop=None, snore=None, squash=1.0):
    """Angles in degrees. reach swings both arms forward, tilt leans the head, snore is a 0..1 phase,
    squash is height relative to normal (width makes up for it)."""
    drop = SIT if sit else 0
    root.rotation_euler.z = radians(yaw)
    root.location.z = 0.6 if sit else 0  # the camera looks down, so feet stuck out in front sit lower
    root.scale = (squash ** -0.3, squash ** -0.3, squash)
    root.keyframe_insert("scale", frame=frame)
    hips.location.z = HIP + bob - drop
    hips.rotation_euler.y = radians(roll)
    neck.rotation_euler = (radians(nod), radians(tilt - roll * 0.4), radians(look))
    for i, s in enumerate((-1, 1)):
        arms[i].rotation_euler = (radians(arm[i]), radians(-s * lift[i]), radians(-s * reach))
        for key in strides[i]:
            key.value = stride[i]
            key.keyframe_insert("value", frame=frame)
        legs[i].rotation_euler.x = radians(-80 if sit else 0)
        legs[i].location.z = HIP + step[i] - drop
    for i, z in enumerate(zs):
        u = ((snore or 0) + i / 2) % 1
        z.location = (6.4 + 0.9 * u + 0.3 * sin(2 * pi * u), -3, 8.8 + 5 * u)
        z.scale = [0.7 + 0.65 * u] * 3
        z.keyframe_insert("scale", frame=frame)
    for ob in (root, hips, neck, *arms, *legs, *zs):
        ob.keyframe_insert("rotation_euler", frame=frame)
        ob.keyframe_insert("location", frame=frame)
    show([laptop], prop == "laptop", frame)
    show([book], prop == "book", frame)
    show(zs, snore is not None, frame)
    show(open_eyes, not shut, frame)
    show(shut_eyes, shut, frame)
    show([mouth], yawn, frame)


# A planted foot must slide back exactly as fast as the pet moves forward on screen.
# Each foot is planted for half the cycle, so REACH is a quarter of the cycle's travel.
REACH = STEP * WALK / 4 / (SIZE / ORTHO) / sin(YAW)


def foot(phase):
    """How far ahead and how high a foot is for a phase in 0..1; planted during the first half."""
    if phase < 0.5:
        return REACH * (1 - 4 * phase), 0.0
    u = phase * 2 - 1
    return -REACH * cos(pi * u), 0.9 * sin(pi * u)


for f in range(WALK):
    p = f / WALK
    t = 2 * pi * p
    (a0, z0), (a1, z1) = foot(p), foot((p + 0.5) % 1)
    pose(f, yaw=YAW * 180 / pi, bob=-0.35 * abs(cos(t)), roll=3 * sin(t), nod=1.5 * cos(2 * t),
         arm=(32 * cos(t), -32 * cos(t)), stride=(a0, a1), step=(z0, z1))
for f in range(8):
    sw = sin(2 * pi * f / 8)
    pose(WALK + f, bob=0.2 * abs(sw), roll=5 * sw, lift=(16 + 24 * sw, 16 - 24 * sw),
         step=(0.6 * max(0, sw), 0.6 * max(0, -sw)))
pose(WALK + 8)

# Clip lengths must match the frame lists in PetView.
CLIPS = {"walk": WALK, "idle": 8, "stand": 1, "type": 8, "read": 16, "sleep": 16, "wake": 12, "fall": 4, "land": 12}
START, total = {}, 0
for clip, n in CLIPS.items():
    START[clip] = total
    total += n

for f in range(8):  # hands tap alternately, one blink
    tap = 1 if f % 2 else -1
    pose(START["type"] + f, yaw=50, sit=True, prop="laptop", reach=80, lift=(50 + 13 * tap, 50 - 13 * tap),
         nod=5 + 1.5 * tap, look=4 * sin(2 * pi * f / 8), shut=f == 5)
for f in range(16):  # eyes follow the lines, then a page turns
    turn = max(0, f - 11) / 4
    pose(START["read"] + f, yaw=-14, sit=True, prop="book", reach=58, lift=(38, 38 + 14 * sin(pi * turn)),
         nod=7, look=6 * cos(2 * pi * f / 8), shut=f == 10)
for f in range(16):  # slow breathing
    b = sin(2 * pi * f / 16)
    pose(START["sleep"] + f, sit=True, shut=True, snore=f / 16, bob=0.15 * b, nod=11 - 3 * b, tilt=-6,
         reach=35, lift=(-8 + 3 * b, -8 + 3 * b))
for f in range(12):  # yawn and stretch, then open eyes
    up = sin(pi * min(f, 11) / 11) ** 0.6
    pose(START["wake"] + f, bob=0.7 * up, nod=-9 * up, lift=(48 * up, 48 * up), roll=3 * sin(2 * pi * f / 6) * up,
         shut=f < 9, yawn=2 <= f <= 8)

for f in range(4):  # flailing on the way down
    w = 1 if f % 2 else -1
    pose(START["fall"] + f, squash=1.03, lift=(56 + 10 * w, 56 - 10 * w), stride=(1.2 * w, -1.2 * w), nod=-6,
         roll=3 * w, yawn=True)
# Flattened by the slam, springs back past full height, wobbles, then shakes it off.
for f, (sq, lift, roll) in enumerate([(0.5, 34, 0), (0.42, 40, 0), (0.45, 38, 0), (0.55, 30, 0), (0.85, 20, 0),
                                      (1.05, 10, 0), (1.02, 4, 5), (0.95, 0, -6), (1, 0, 5), (1, 0, -4),
                                      (1, 0, 2), (1, 0, 0)]):
    pose(START["land"] + f, squash=sq, lift=(lift, lift), roll=roll, look=-3 * roll, shut=f < 9)


def studio(sc, width, height):
    """Camera and crisp-pixel render settings, at the same pixels-per-unit for every scene."""
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    sc.collection.objects.link(cam)
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = ORTHO * max(width, height) / SIZE
    cam.data.clip_end = 1000
    cam.location = Vector((0, 0, 7.8)) + Vector((0, -cos(PITCH), sin(PITCH))) * 300
    cam.rotation_euler.x = pi / 2 - PITCH
    sc.camera = cam
    sc.render.engine = "CYCLES"
    sc.cycles.samples = 1                 # one hard sample per pixel = no anti-aliasing
    sc.cycles.use_adaptive_sampling = False
    sc.cycles.use_denoising = False
    sc.cycles.pixel_filter_type = "BOX"
    sc.cycles.filter_width = 0.01
    sc.cycles.transparent_max_bounces = 64
    sc.render.resolution_x, sc.render.resolution_y = width, height
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    sc.view_settings.view_transform = "Standard"


def render(sc, name):
    d = os.path.join(ASSETS, name + ".imageset")
    os.makedirs(d, exist_ok=True)
    sc.render.filepath = os.path.join(d, name + ".png")
    bpy.ops.render.render(write_still=True, scene=sc.name)
    with open(os.path.join(d, "Contents.json"), "w") as fh:
        json.dump({"images": [{"filename": name + ".png", "idiom": "universal", "scale": "1x"}],
                   "info": {"author": "xcode", "version": 1}}, fh, indent=2)


studio(scene, SIZE, SIZE)
scene.frame_start, scene.frame_end = 0, total - 1
# Check: a planted foot plus the pet's own movement must stay put on screen.
soles = [[], []]
for f in range(WALK):
    scene.frame_set(f)
    dg = bpy.context.evaluated_depsgraph_get()
    for i, g in enumerate(legs):
        ob = g.children[0].evaluated_get(dg)
        low = [ob.matrix_world @ v.co for v in ob.data.vertices[-8:]]
        soles[i].append((sum(v.x for v in low) / 8 * SIZE / ORTHO + f * STEP, min(v.z for v in low)))
for i, first in enumerate((0, WALK // 2)):
    xs, zs = zip(*soles[i][first:first + WALK // 2])
    print("SLIP px", i, max(xs) - min(xs), "sole height", min(zs), max(zs))
    assert max(xs) - min(xs) < 0.01 and max(map(abs, zs)) < 0.01, "planted foot slides"

names = [f"pet3d_{clip}{i if n > 1 else ''}" for clip, n in CLIPS.items() for i in range(n)]
for f, name in enumerate(names):
    scene.frame_set(f)
    render(scene, name)

# --- Landing effects. Same camera framing, so PetView centers them on the landing spot. ---
FX_W, FX_H, SMOKE_FRAMES = 240, 120, 16  # must match PetView
pet_scene = scene
scene = bpy.data.scenes.new("fx")        # link() puts new objects here
bpy.context.window.scene = scene
studio(scene, FX_W, FX_H)
PX = SIZE / ORTHO
rng = random.Random(7)


def ground(u, v, up=0.0):
    """Point on the ground that lands u right and v up from the feet, in pixels."""
    return Vector((u / PX, v / PX / sin(PITCH), up))


def crack_mesh(name, mat, dv, up, grow):
    verts, faces = [], []

    def strip(points, width):
        base = len(verts)
        for k, (u, v) in enumerate(points):
            pu, pv = points[max(k - 1, 0)]
            nu, nv = points[min(k + 1, len(points) - 1)]
            du, dvv = nu - pu, nv - pv
            n = max((du * du + dvv * dvv) ** 0.5, 1e-6)
            w = width * (1 - k / (len(points) - 1)) / 2 + 0.35
            verts.append(ground(u - dvv / n * w, v + du / n * w + dv, up))
            verts.append(ground(u + dvv / n * w, v - du / n * w + dv, up))
        faces.extend((base + 2 * k, base + 2 * k + 1, base + 2 * k + 3, base + 2 * k + 2)
                     for k in range(len(points) - 1))

    for path, width in CRACKS:
        strip([(u * grow, v * grow) for u, v in path], width)
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], faces)
    me.materials.append(mat)
    return link(bpy.data.objects.new(name, me), None)


CRACKS = []
for i in range(11):
    a = 2 * pi * (i + rng.uniform(-0.3, 0.3)) / 11
    far = rng.uniform(62, 104)
    path = [(0, 0)]
    for k in range(1, 6):
        q = a + rng.uniform(-0.28, 0.28)
        path.append((far * k / 5 * cos(q), 0.25 * far * k / 5 * sin(q)))
    CRACKS.append((path, 6.5))
    fu, fv = path[3]
    q = a + rng.choice((-0.8, 0.8))
    CRACKS.append(([(fu, fv), (fu + 12 * cos(q), fv + 4 * sin(q)), (fu + 24 * cos(q + 0.3), fv + 7 * sin(q + 0.3))], 3))

cracks = [[crack_mesh("crack", INK, 0, 0.05, g), crack_mesh("crack_edge", CHIP, -1.2, 0, g)] for g in (0.4, 0.75, 1)]

puffs = []  # (object, direction, reach, height, size, delay)
for i in range(18):
    a = 2 * pi * (i + rng.uniform(-0.25, 0.25)) / 18
    ob = ball("puff", None, (0, 0, 0), 60, 60, 54, seg=8)
    ob.data.materials[0] = SMOKE
    puffs.append((ob, a, rng.uniform(52, 92), rng.uniform(6, 34), rng.uniform(0.75, 1.25), rng.uniform(0, 0.12)))
rocks = []
for i in range(9):
    ob = box("rock", None, (0, 0, 0), (1.3, 1.1, 1.0), ROCK)
    rocks.append((ob, rng.choice((-1, 1)) * rng.uniform(25, 100), rng.uniform(45, 85), rng.uniform(0.6, 1.3)))


def only(*groups):
    keep = {o for g in groups for ob in g for o in (ob, *ob.children)}
    for o in scene.objects:
        if o.type == "MESH":
            o.hide_render = o not in keep


for i, group in enumerate(cracks):
    only(group)
    render(scene, f"pet3d_crack{i}")
for f in range(SMOKE_FRAMES):
    p = f / SMOKE_FRAMES
    for ob, a, far, high, size, late in puffs:
        q = min(max((p - late) / (1 - late), 0), 1)
        out = 1 - (1 - q) ** 3
        ob.location = ground((16 + far * out) * cos(a), 9 * sin(a) * out) + Vector((0, 0, (6 + high * q) / PX))
        ob.scale = [max(size * (0.55 + 1.2 * q ** 0.5) * (1 - q ** 2.5), 0.001)] * 3
        ob.rotation_euler = (0, a + q, a)
    for ob, side, jump, size in rocks:
        ob.location = ground(side * p, -6) + Vector((0, 0, max(4 * jump * p * (1 - p), 0) / PX))
        ob.scale = [size * (1 if p < 0.85 else 0.5)] * 3
        ob.rotation_euler = (9 * p, 7 * p, side)
    back = [x[0] for x in puffs if sin(x[1]) >= 0]
    front = [x[0] for x in puffs if sin(x[1]) < 0]
    only(back)
    render(scene, f"pet3d_smokeback{f}")
    only(front, [x[0] for x in rocks])
    render(scene, f"pet3d_smokefront{f}")

for sc in (scene, pet_scene):
    sc.render.filepath = "//render_"
only(cracks[-1], [x[0] for x in puffs], [x[0] for x in rocks])
bpy.context.window.scene = pet_scene
pet_scene.frame_set(0)
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "pet.blend"))
