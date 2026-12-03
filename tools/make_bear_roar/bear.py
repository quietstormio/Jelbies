"""Roar thought-bubble pictures, one per bear, modelled in headless Blender (no emoji glyphs, no Apple art) and rendered to transparent 512 px PNGs:
  teddy  a warm brown round face, round brown ears with lighter inner ears, a tan oval muzzle, black nose, dot eyes, a little smile (like the brown bear emoji)
  tiger  a round orange face with black forehead + cheek stripes, round orange ears with cream inner ears, a white muzzle, a pink-black nose, dot eyes, a little smile (like the tiger emoji)
  panda  a white round face, black round ears, black oval eye patches tilted outward with white shines, a small black nose, a tiny smile (like the panda emoji)
Front-facing, round, bold and simple so it reads at a glance at phone size. Run from the repo root:

  B=/Applications/Blender.app/Contents/MacOS/Blender
  $B -b -P tools/make_bear_roar/bear.py -- BobV1/Assets.xcassets/bear_roar_teddy.imageset/bear_roar_teddy.png teddy
  $B -b -P tools/make_bear_roar/bear.py -- BobV1/Assets.xcassets/bear_roar_panda.imageset/bear_roar_panda.png panda
  $B -b -P tools/make_bear_roar/bear.py -- BobV1/Assets.xcassets/bear_roar_tiger.imageset/bear_roar_tiger.png tiger

Blender z up, the bear looks toward -y; the camera is in front (orthographic), 512 x 512, film transparent.
"""
import bpy, sys, math
from mathutils import Vector

args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
out = args[0] if args else "/tmp/bear_roar_bubble.png"
variant = args[1] if len(args) > 1 else "teddy"
assert variant in ("teddy", "panda", "tiger")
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


INK = mat("ink", (0.07, 0.05, 0.05), 0.35, 0.3)
WHITE = mat("white", (1, 1, 1), 0.5, 0.2)
if variant == "teddy":
    FUR = mat("fur", (0.56, 0.33, 0.16), 0.8, 0.1)
    EAR_IN = mat("ear_in", (0.80, 0.58, 0.36), 0.8, 0.1)
    MUZ = mat("muzzle", (0.93, 0.76, 0.52), 0.8, 0.1)
    ball("head", (0, 0, 0), (1.0, 0.88, 0.92), FUR, 64)
    for s in (-1, 1):
        ball("ear", (0.70 * s, 0.05, 0.76), (0.34, 0.26, 0.34), FUR, 40)
        ball("ear_in", (0.70 * s, -0.14, 0.76), (0.21, 0.13, 0.21), EAR_IN, 32)
        ball("eye", (0.37 * s, -0.78, 0.18), (0.10, 0.06, 0.12), INK, 32)
        ball("eye_hi", (0.35 * s, -0.835, 0.23), (0.034, 0.02, 0.038), WHITE, 16)
    ball("muzzle", (0, -0.70, -0.20), (0.44, 0.24, 0.34), MUZ, 48)
    ball("nose", (0, -0.91, -0.06), (0.14, 0.07, 0.095), INK, 32)
    ball("nose_hi", (-0.04, -0.965, -0.03), (0.04, 0.02, 0.028), WHITE, 16)
elif variant == "tiger":
    FUR = mat("tfur", (0.96, 0.52, 0.12), 0.8, 0.1)
    EAR_IN = mat("tear_in", (0.99, 0.86, 0.66), 0.8, 0.1)
    MUZ = mat("tmuzzle", (0.99, 0.97, 0.92), 0.8, 0.1)
    NOSE = mat("tnose", (0.86, 0.36, 0.40), 0.5, 0.3)
    ball("head", (0, 0, 0), (1.0, 0.88, 0.92), FUR, 64)
    for s in (-1, 1):
        ball("ear", (0.70 * s, 0.05, 0.76), (0.34, 0.26, 0.34), FUR, 40)
        ball("ear_in", (0.70 * s, -0.14, 0.76), (0.21, 0.13, 0.21), EAR_IN, 32)
        ball("eye", (0.37 * s, -0.78, 0.18), (0.10, 0.06, 0.12), INK, 32)
        ball("eye_hi", (0.35 * s, -0.835, 0.23), (0.034, 0.02, 0.038), WHITE, 16)
        # cheek stripes: three short black bars on each cheek, angled in toward the muzzle
        for k, (cx, cz, ang) in enumerate([(0.80, -0.02, 18), (0.78, -0.17, 4), (0.70, -0.32, -12)]):
            bpy.ops.mesh.primitive_uv_sphere_add(segments=32, ring_count=16, location=(cx * s, -0.62 + 0.05 * k, cz))
            st = bpy.context.active_object; st.name = "cheek_stripe"; st.scale = (0.17, 0.05, 0.034); st.rotation_euler = (0, math.radians(ang * s), 0)
            bpy.ops.object.shade_smooth(); st.data.materials.append(INK)
    # forehead stripes: a centre bar and two slanted ones
    for (fx, fz, rot, sl) in [(0.0, 0.56, 0, 0.30), (-0.22, 0.52, 22, 0.24), (0.22, 0.52, -22, 0.24)]:
        bpy.ops.mesh.primitive_uv_sphere_add(segments=32, ring_count=16, location=(fx, -0.80, fz))
        st = bpy.context.active_object; st.name = "brow_stripe"; st.scale = (0.045, 0.05, sl); st.rotation_euler = (0, math.radians(rot), 0)
        bpy.ops.object.shade_smooth(); st.data.materials.append(INK)
    ball("muzzle", (0, -0.70, -0.20), (0.44, 0.24, 0.34), MUZ, 48)
    ball("nose", (0, -0.91, -0.06), (0.14, 0.07, 0.095), NOSE, 32)
    ball("nose_hi", (-0.04, -0.965, -0.03), (0.04, 0.02, 0.028), WHITE, 16)
else:
    SKIN = mat("skin", (0.99, 0.98, 0.96), 0.7, 0.1)
    ball("head", (0, 0, 0), (1.0, 0.88, 0.92), SKIN, 64)
    for s in (-1, 1):
        ball("ear", (0.72 * s, 0.05, 0.76), (0.34, 0.26, 0.34), INK, 40)
        # the eye patch: a black oval tilted outward (the low end toward the cheeks), a white shine on the eye
        bpy.ops.mesh.primitive_uv_sphere_add(segments=48, ring_count=24, location=(0.40 * s, -0.74, 0.12))
        pt = bpy.context.active_object; pt.name = "patch"; pt.scale = (0.25, 0.10, 0.34); pt.rotation_euler = (0, math.radians(-28 * s), 0)
        bpy.ops.object.shade_smooth(); pt.data.materials.append(INK)
        ball("eye_hi", (0.40 * s + 0.02 * s, -0.84, 0.12), (0.062, 0.03, 0.075), WHITE, 24)
        ball("eye_dot", (0.40 * s, -0.835, 0.10), (0.03, 0.02, 0.036), INK, 12) if False else None
    ball("nose", (0, -0.88, -0.14), (0.15, 0.07, 0.10), INK, 32)
    ball("nose_hi", (-0.045, -0.94, -0.11), (0.042, 0.02, 0.028), WHITE, 16)
# a little smile: a short curved tube under the nose
sy = -0.92 if variant in ("teddy", "tiger") else -0.90
sz = -0.215 if variant in ("teddy", "tiger") else -0.27
cu = bpy.data.curves.new("smile", "CURVE"); cu.dimensions = "3D"; cu.bevel_depth = 0.026; cu.bevel_resolution = 6
xs = [x * 0.02 for x in range(-8, 9)]
sp = cu.splines.new("POLY"); sp.points.add(len(xs) - 1)
for p, x in zip(sp.points, xs): p.co = (x * 0.95, sy, sz - 0.07 * (1 - (x / 0.16) ** 2), 1)
smile = bpy.data.objects.new("smile", cu); sc.collection.objects.link(smile); smile.data.materials.append(INK)

# light + camera
bpy.ops.object.light_add(type="AREA", location=(-1.6, -3.0, 2.6)); L = bpy.context.active_object; L.data.energy = 150; L.data.size = 3.5
L.rotation_euler = (math.radians(60), 0, math.radians(-25))
bpy.ops.object.light_add(type="AREA", location=(2.2, -2.2, 0.4)); F = bpy.context.active_object; F.data.energy = 35; F.data.size = 3
F.rotation_euler = (math.radians(80), 0, math.radians(40))
w = bpy.data.worlds.new("w"); w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (1, 0.96, 0.92, 1); w.node_tree.nodes["Background"].inputs[1].default_value = 0.5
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
