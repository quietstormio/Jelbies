"""Roar thought-bubble picture: a simple cute bear head (round face, round ears with pink inners, cream muzzle, dot eyes, brown nose, tiny smile) modelled and
rendered in headless Blender to a transparent PNG. Run from the repo root:

  /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/make_bear_roar/bear.py -- BobV1/Assets.xcassets/bear_roar_bubble.imageset/bear_roar_bubble.png

Blender z up, the bear looks toward -y; the camera is in front (orthographic), 512 x 512, film transparent.
"""
import bpy, sys, math
from mathutils import Vector

out = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "/tmp/bear_roar_bubble.png"
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene

def mat(name, rgb, rough=0.55, spec=0.35):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Roughness"].default_value = rough
    for k in ("Specular IOR Level", "Specular"):
        if k in b.inputs: b.inputs[k].default_value = spec
    return m

def ball(name, loc, scale, m, seg=48):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=seg, ring_count=seg // 2, location=loc)
    o = bpy.context.active_object; o.name = name; o.scale = scale
    bpy.ops.object.shade_smooth(); o.data.materials.append(m); return o

FUR = mat("fur", (0.62, 0.40, 0.22), 0.7, 0.2)
FUR_D = mat("fur_dark", (0.50, 0.31, 0.16), 0.7, 0.2)
CREAM = mat("cream", (0.98, 0.88, 0.70), 0.65, 0.2)
PINK = mat("pink", (0.95, 0.62, 0.62), 0.6, 0.2)
INK = mat("ink", (0.10, 0.06, 0.05), 0.25, 0.8)
NOSE = mat("nose", (0.20, 0.11, 0.08), 0.3, 0.7)
WHITE = mat("white", (1, 1, 1), 0.3, 0.6)

# the head: a wide, slightly flat sphere; ears; muzzle; face
ball("head", (0, 0, 0), (1.0, 0.86, 0.9), FUR, 64)
for s in (-1, 1):
    ball("ear", (0.70 * s, 0.05, 0.74), (0.33, 0.24, 0.33), FUR, 40)
    ball("ear_in", (0.70 * s, -0.12, 0.74), (0.19, 0.12, 0.19), PINK, 32)
    ball("cheek", (0.56 * s, -0.66, -0.24), (0.15, 0.04, 0.10), PINK, 24)
    ball("eye", (0.36 * s, -0.78, 0.20), (0.095, 0.06, 0.12), INK, 32)
    ball("eye_hi", (0.34 * s, -0.835, 0.25), (0.032, 0.02, 0.036), WHITE, 16)
ball("muzzle", (0, -0.70, -0.20), (0.40, 0.22, 0.31), CREAM, 48)
ball("nose", (0, -0.90, -0.06), (0.125, 0.07, 0.085), NOSE, 32)
ball("nose_hi", (-0.035, -0.955, -0.03), (0.036, 0.02, 0.026), WHITE, 16)
# a tiny smile: a short curved tube under the nose
pts = [(math.sin(a) * 0.15, -0.905, -0.20 - 0.07 * (1 - math.cos(a) * 1.0) * 0 - 0.06 * math.cos(a) + 0.06) for a in [x * 0.12 for x in range(-8, 9)]]
cu = bpy.data.curves.new("smile", "CURVE"); cu.dimensions = "3D"; cu.bevel_depth = 0.022; cu.bevel_resolution = 6
sp = cu.splines.new("POLY"); sp.points.add(len(pts) - 1)
for p, c in zip(sp.points, pts): p.co = (c[0], c[1], c[2] - 0.04 * (1 - (c[0] / 0.15) ** 2) * -1 - 0.0, 1)
smile = bpy.data.objects.new("smile", cu); sc.collection.objects.link(smile); smile.data.materials.append(INK)
# lift the centre of the smile down (a "u"): z = base - 0.07 * (1 - (x/.15)^2)
for p in sp.points: p.co.z = -0.215 - 0.06 * (1 - (p.co.x / 0.15) ** 2)

# light + camera
bpy.ops.object.light_add(type="AREA", location=(-1.6, -3.0, 2.6)); L = bpy.context.active_object; L.data.energy = 130; L.data.size = 3.5
L.rotation_euler = (math.radians(60), 0, math.radians(-25))
bpy.ops.object.light_add(type="AREA", location=(2.2, -2.2, 0.4)); F = bpy.context.active_object; F.data.energy = 35; F.data.size = 3
F.rotation_euler = (math.radians(80), 0, math.radians(40))
w = bpy.data.worlds.new("w"); w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (1, 0.96, 0.92, 1); w.node_tree.nodes["Background"].inputs[1].default_value = 0.35
sc.world = w
bpy.ops.object.camera_add(location=(0, -6, 0.0), rotation=(math.radians(90), 0, 0)); cam = bpy.context.active_object
cam.data.type = "ORTHO"; cam.data.ortho_scale = 2.55; cam.location.z = 0.12; sc.camera = cam
sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = 96; sc.cycles.use_denoising = True
sc.render.film_transparent = True
sc.render.resolution_x = 512; sc.render.resolution_y = 512
sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_mode = "RGBA"
sc.view_settings.view_transform = "Standard"
sc.render.filepath = out
bpy.ops.render.render(write_still=True)
print("wrote", out)
