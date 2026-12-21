"""Renders the header images of over-ear headphones: one PNG per model and color.

Original models (no logos) shaped like the WH-1000XM3, XM4, XM5 and XM6.
Run:  blender -b -P scripts/render-headphones.py -- <output dir> [model-color ...]
Writes <output dir>/headphones-<model>-<color>.png; color names match ModelColor.
"""
import math
import sys

import bpy
from mathutils import Vector

XM6_COLORS = {"green": "5d6552", "brown": "8d7f77", "pink": "d8b7b6", "black": "2a2a2c", "blue": "2b3954",
              "silver": "d9d9d3"}
MODELS = {
    # cup: thickness, width, height, squareness (2 = ellipse); band: profile size; colors: ModelColor name -> sRGB
    "xm6": dict(cup=(4.0, 8.2, 10.0, 3.2), band=(1.45, 0.62), stalk=0.42, clip=True, ring=True, panel=3.0, yoke=False,
                colors=XM6_COLORS),
    "xm5": dict(cup=(3.8, 7.8, 10.2, 2.3), band=(1.05, 0.42), stalk=0.2, clip=False, ring=False, panel=2.8, yoke=False,
                colors={k: XM6_COLORS[k] for k in ("blue", "black", "silver", "pink")}),
    "xm4": dict(cup=(4.0, 8.2, 10.0, 2.6), band=(1.25, 0.6), stalk=0, clip=False, ring=False, panel=0, yoke=True,
                colors={"black": "2a2a2c", "silver": "d8d3c6", "blue": "2b3954"}),
    "xm4c": dict(cup=(4.0, 8.2, 10.0, 2.6), band=(1.25, 0.6), stalk=0, clip=False, ring=False, panel=0, yoke=True,
                 colors={"black": "2a2a2c", "blue": "3d5bb5", "green": "b9dccb", "white": "eaeae6", "pink": "e8cfd5",
                         "red": "d9686a"}),
    "xm3": dict(cup=(4.0, 8.0, 10.0, 2.9), band=(1.3, 0.6), stalk=0, clip=False, ring=False, panel=0, yoke=True,
                colors={"black": "2b2b2b", "silver": "d4cfc2"}),
}

args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
out_dir = args[0] if args else "."
wanted = args[1:] or [f"{m}-{c}" for m, spec in MODELS.items() for c in spec["colors"]]


def linear(hex_color):
    def channel(c):
        c = int(c, 16) / 255
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    return [channel(hex_color[i:i + 2]) for i in (0, 2, 4)] + [1]


def material(name, color=(0.5, 0.5, 0.5, 1), rough=0.55, metal=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    return m


def finish(o, mat, bevel, segments=8):
    if bevel:
        b = o.modifiers.new("bevel", "BEVEL")
        b.width = bevel
        b.segments = segments
        b.limit_method = "ANGLE"
    o.data.use_auto_smooth = True
    o.data.auto_smooth_angle = math.radians(35)
    bpy.ops.object.shade_smooth()
    o.data.materials.append(mat)
    return o


def disc(name, thick, width, height, squareness, location, mat, bevel):
    """A rounded disc facing along X: an ellipse (squareness 2) up to a rounded square."""
    bpy.ops.mesh.primitive_cylinder_add(vertices=128, radius=1, depth=thick, location=location,
                                        rotation=(0, math.pi / 2, 0))
    o = bpy.context.object
    o.name = name
    n = squareness
    for v in o.data.vertices:
        a = math.atan2(v.co.y, v.co.x)
        if abs(v.co.x) < 1e-6 and abs(v.co.y) < 1e-6:
            continue
        r = (abs(math.cos(a)) ** n + abs(math.sin(a)) ** n) ** (-1 / n)
        v.co.x = math.cos(a) * r * height / 2
        v.co.y = math.sin(a) * r * width / 2
    return finish(o, mat, bevel)


def rod(name, radius, depth, location, mat):
    bpy.ops.mesh.primitive_cylinder_add(vertices=48, radius=radius, depth=depth, location=location)
    o = bpy.context.object
    o.name = name
    return finish(o, mat, radius * 0.3, 3)


def block(name, size, location, mat, bevel):
    bpy.ops.mesh.primitive_cube_add(location=location)
    o = bpy.context.object
    o.name = name
    o.scale = [s / 2 for s in size]
    bpy.ops.object.transform_apply(scale=True)
    return finish(o, mat, bevel, 5)


def tube(name, points, profile_size, mat):
    bpy.ops.curve.primitive_bezier_circle_add(radius=1)
    profile = bpy.context.object
    profile.scale = (*profile_size, 1)
    profile.hide_render = True
    curve = bpy.data.curves.new(name, "CURVE")
    curve.dimensions = "3D"
    spline = curve.splines.new("BEZIER")
    spline.bezier_points.add(len(points) - 1)
    for bp, co in zip(spline.bezier_points, points):
        bp.co = co
        bp.handle_left_type = bp.handle_right_type = "AUTO"
    curve.bevel_mode = "OBJECT"
    curve.bevel_object = profile
    curve.use_fill_caps = True
    curve.resolution_u = 32
    o = bpy.data.objects.new(name, curve)
    bpy.context.scene.collection.objects.link(o)
    o.data.materials.append(mat)
    return o


def build(spec, body, panel, cushion, metal):
    t, w, h, n = spec["cup"]
    half = 8.6
    parts = []
    for side in (-1, 1):
        x = side * half
        parts.append(disc(f"cup{side}", t, w, h, n, (x, 0, 0), body, 1.2))
        parts.append(disc(f"cushion{side}", 1.8, w * 0.86, h * 0.86, n, (x - side * (t / 2 + 0.6), 0, 0), cushion, 0.7))
        if spec["panel"]:
            # Flat round panel on the outside, set low and back like the real cups.
            parts.append(disc(f"panel{side}", 0.4, spec["panel"] * 2, spec["panel"] * 2, 2,
                              (x + side * (t / 2 - 0.05), 0.45, -0.9), panel, 0.12))
        top = h / 2
        if spec["yoke"]:
            # Folding yoke around the top of the cup, then a flat slider.
            parts.append(tube(f"yoke{side}", [(x, -w / 2 - 0.3, 0.8), (x, -w / 2 + 0.7, top - 0.3), (x, 0, top + 0.8),
                                              (x, w / 2 - 0.7, top - 0.3), (x, w / 2 + 0.3, 0.8)], (0.32, 0.5), body))
            parts.append(block(f"slider{side}", (0.8, 1.6, 2.6), (x, 0, top + 1.9), body, 0.3))
            band_x, band_y, band_z = x, 0, top + 3.0
        else:
            stalk_y = 1.4 if spec["clip"] else 0.9
            if spec["clip"]:
                parts.append(block(f"clip{side}", (1.2, 1.0, 1.6), (x + side * 0.2, stalk_y, top + 0.1), body, 0.35))
            parts.append(rod(f"stalk{side}", spec["stalk"], 3.0, (x + side * 0.2, stalk_y, top + 1.6), body))
            if spec["ring"]:
                parts.append(rod(f"ring{side}", spec["stalk"] + 0.03, 0.16, (x + side * 0.2, stalk_y, top + 1.0), metal))
            band_x, band_y, band_z = x + side * 0.2, stalk_y, top + 3.0
        if side == -1:
            left = (band_x, band_y, band_z)
        else:
            right = (band_x, band_y, band_z)
    lx, ly, lz = left
    rx, ry, rz = right
    parts.append(tube("band", [(lx, ly, lz), (lx + 0.5, ly * 0.8, lz + 4.8), (0, 0.5, lz + 8.4),
                               (rx - 0.5, ry * 0.8, rz + 4.8), (rx, ry, rz)], spec["band"], body))
    return parts


def setup_scene():
    scene = bpy.context.scene
    bpy.ops.object.camera_add(location=(0, -60, 9))
    cam = bpy.context.object
    cam.data.lens = 62
    cam.rotation_euler = (Vector((0, 0, 5.5)) - cam.location).to_track_quat("-Z", "Y").to_euler()
    scene.camera = cam
    for loc, energy, size in [((-20, -25, 30), 9000, 18), ((25, -20, 5), 3500, 14), ((5, 30, 25), 5000, 12)]:
        bpy.ops.object.light_add(type="AREA", location=loc)
        light = bpy.context.object
        light.data.energy = energy
        light.data.size = size
        light.rotation_euler = (Vector((0, 0, 4)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    world = bpy.data.worlds.new("world")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.6, 0.6, 0.6, 1)
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.6
    scene.world = world
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 256
    scene.cycles.use_denoising = False  # the Ubuntu build has no OpenImageDenoise
    scene.render.film_transparent = True
    scene.render.resolution_x = 520
    scene.render.resolution_y = 480
    scene.view_settings.view_transform = "Standard"


for model in sorted({w.split("-")[0] for w in wanted}):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    setup_scene()
    body = material("body")
    panel = material("panel", rough=0.45)
    cushion = material("cushion", rough=0.75)
    metal = material("metal", (0.8, 0.78, 0.74, 1), rough=0.2, metal=1.0)
    parts = build(MODELS[model], body, panel, cushion, metal)
    bpy.ops.object.empty_add()
    root = bpy.context.object
    for o in parts:
        o.parent = root
    # 3/4 view: the right cup's outside towards the camera, the left cup's cushion visible.
    root.rotation_euler = (math.radians(10), math.radians(4), math.radians(-50))

    for name in [w for w in wanted if w.startswith(model + "-")]:
        color = linear(MODELS[model]["colors"][name.split("-")[1]])
        bsdf = lambda m: m.node_tree.nodes["Principled BSDF"].inputs["Base Color"]
        bsdf(body).default_value = color
        bsdf(panel).default_value = [c * 0.88 for c in color[:3]] + [1]
        bsdf(cushion).default_value = [c * 0.7 for c in color[:3]] + [1]
        bpy.context.scene.render.filepath = f"{out_dir}/headphones-{name}.png"
        bpy.ops.render.render(write_still=True)
