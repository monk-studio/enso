"""Builds Enso's logo in Blender: an ensō, the circle drawn in one stroke and left open.

Meaning: the brush is seven bristles that start as one solid body and end as separate lines of light. That is what
the framework does: one TypeScript codebase, drawn once, and what moves afterwards are the single signals.

Run, from the repo:
  blender --background --factory-startup --python design/logo-3d/build_logo.py [-- draft]
It writes next to this script: logo.png, the whole picture, and icon.png, the same with an app icon's round
corners, for the README. "draft" is small and quick, and writes only logo-draft.png.
"""
import math
import os
import sys

import bpy
import numpy as np
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
DRAFT = "draft" in sys.argv
SIZE = 512 if DRAFT else 1024

# From white porcelain to amber light: position along the stroke, and the colour there (linear)
STOPS = [(0.0, (0.88, 0.87, 0.85)), (0.44, (0.93, 0.89, 0.80)), (0.66, (1.0, 0.68, 0.22)), (0.84, (1.0, 0.40, 0.035)), (1.0, (1.0, 0.50, 0.08))]
LIGHT = (0.04, 1.5)  # how much the stroke shines at its head and at its tail

R = 2.3
START, TURN = math.radians(-84), math.radians(-334)  # from just right of the bottom, with the clock
BEGINS = [0.020, 0.009, 0.002, 0.0, 0.002, 0.009, 0.020]  # where each bristle touches down and lifts off, from the inside out
ENDS = [0.79, 0.90, 0.86, 1.0, 0.925, 0.965, 0.83]

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


def link(o):
    scene.collection.objects.link(o)
    return o


# ---------- the stroke ----------
smooth = lambda t: (lambda c: c * c * (3 - 2 * c))(np.clip(t, 0, 1))


def bristle(i, begin, end, sides=48):
    """A rod with round ends. Along the stroke the seven move apart, get thinner and lift towards the viewer"""
    u = 2 * i / (len(ENDS) - 1) - 1  # -1 inside, 1 outside
    radius = lambda t: R + u * (0.40 + 0.05 * np.sin(math.pi * t) + 0.09 * smooth((t - 0.5) / 0.5)) + 0.010 * np.sin(2 * math.pi * (1.5 * t + 0.37 * i)) * t
    front = lambda t: 0.10 + 0.20 * (1 - u * u) * (1 - 0.55 * t) + 0.07 * math.sin(2.4 * i) * t + 0.30 * smooth((t - 0.45) / 0.55)
    thick = lambda t: 0.098 - 0.040 * smooth((t - 0.25) / 0.75)

    length = abs(TURN) * R * (end - begin)
    c0, c1 = float(thick(begin)), float(thick(end))
    q = np.linspace(0, math.pi / 2, 24)
    s = np.concatenate([c0 * (1 - np.cos(q)), np.linspace(c0, length - c1, 420)[1:-1], (length - c1 * (1 - np.cos(q)))[::-1]])
    ends = np.sqrt(1 - np.clip(1 - s / c0, 0, 1) ** 2) * np.sqrt(1 - np.clip(1 - (length - s) / c1, 0, 1) ** 2)
    t = begin + (end - begin) * s / length
    a, r = START + TURN * t, (thick(t) * ends)[:, None]
    phi = np.linspace(0, 2 * math.pi, sides, endpoint=False)
    out, near = radius(t)[:, None] + r * np.cos(phi), front(t)[:, None] + r * np.sin(phi)
    at = np.stack([out * np.cos(a)[:, None], -near, out * np.sin(a)[:, None]], -1).reshape(-1, 3)
    n = np.arange(len(at)).reshape(-1, sides)
    m = np.roll(n, -1, 1)
    quads = np.stack([n[:-1], n[1:], m[1:], m[:-1]], -1).reshape(-1, 4)

    mesh = bpy.data.meshes.new(f"Bristle{i + 1}")
    mesh.from_pydata(at.tolist(), [], quads.tolist())
    mesh.update()
    mesh.polygons.foreach_set("use_smooth", np.ones(len(quads), bool))
    mesh.attributes.new("along", "FLOAT", "POINT").data.foreach_set("value", np.repeat(t, sides).astype(np.float32))
    return link(bpy.data.objects.new(mesh.name, mesh))


def stroke_material():
    m = bpy.data.materials.new("Stroke")
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    new = lambda kind: nt.nodes.new("ShaderNode" + kind)

    along, ramp, body = new("Attribute"), new("ValToRGB"), new("Mix")
    along.attribute_name = "along"
    e = ramp.color_ramp.elements
    e[0].position, e[0].color = STOPS[0][0], (*STOPS[0][1], 1)
    e[1].position, e[1].color = STOPS[-1][0], (*STOPS[-1][1], 1)
    for place, colour in STOPS[1:-1]:
        e.new(place).color = (*colour, 1)
    body.data_type, body.blend_type = "RGBA", "MULTIPLY"
    body.inputs["Factor"].default_value = 1
    body.inputs[7].default_value = (0.85, 0.85, 0.85, 1)
    nt.links.new(along.outputs["Fac"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], body.inputs[6])
    nt.links.new(body.outputs[2], b.inputs["Base Color"])
    nt.links.new(ramp.outputs["Color"], b.inputs["Emission Color"])

    # It shines more towards the tail, and less where one looks along the surface, so the rods stay round
    grow, facing, edge, shine = new("MapRange"), new("LayerWeight"), new("MapRange"), new("Math")
    grow.interpolation_type = "SMOOTHSTEP"
    grow.inputs["To Min"].default_value, grow.inputs["To Max"].default_value = LIGHT
    facing.inputs["Blend"].default_value = 0.35
    edge.inputs["To Min"].default_value, edge.inputs["To Max"].default_value = 0.8, 0.03
    shine.operation = "MULTIPLY"
    nt.links.new(along.outputs["Fac"], grow.inputs["Value"])
    nt.links.new(facing.outputs["Facing"], edge.inputs["Value"])
    nt.links.new(grow.outputs[0], shine.inputs[0])
    nt.links.new(edge.outputs[0], shine.inputs[1])
    nt.links.new(shine.outputs[0], b.inputs["Emission Strength"])

    # A glaze over a fine grain
    b.inputs["Roughness"].default_value = 0.42
    b.inputs["Coat Weight"].default_value = 0.35
    b.inputs["Coat Roughness"].default_value = 0.2
    at, noise, bump = new("TexCoord"), new("TexNoise"), new("Bump")
    noise.inputs["Scale"].default_value = 90
    noise.inputs["Detail"].default_value = 3
    bump.inputs["Strength"].default_value = 0.10
    bump.inputs["Distance"].default_value = 0.004
    nt.links.new(at.outputs["Object"], noise.inputs["Vector"])
    nt.links.new(noise.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], b.inputs["Normal"])
    return m


material = stroke_material()
bristles = [bristle(i, begin, end) for i, (begin, end) in enumerate(zip(BEGINS, ENDS))]
for o in bristles:
    o.data.materials.append(material)

# ---------- the floor: dark, and just wet enough to show what stands on it ----------
bpy.ops.mesh.primitive_plane_add(size=4000, location=(0, 0, -R - 0.62))
water = bpy.data.materials.new("Floor")
b = water.node_tree.nodes["Principled BSDF"]
for k, v in {"Base Color": (0.035, 0.035, 0.042, 1), "Roughness": 0.38, "Coat Weight": 0.5, "Coat Roughness": 0.3}.items():
    b.inputs[k].default_value = v
bpy.context.object.data.materials.append(water)

# ---------- light ----------
world = bpy.data.worlds.new("World")
scene.world = world
world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.028, 0.028, 0.032, 1)


def area(name, loc, energy, size, colour):
    d = bpy.data.lights.new(name, "AREA")
    d.energy, d.size, d.color = energy, size, colour
    o = link(bpy.data.objects.new(name, d))
    o.location = loc
    o.rotation_euler = (-Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    o.visible_camera = o.visible_glossy = False  # its square would show in the floor


area("Top", (0, -4, 10), 260, 9, (0.92, 0.9, 1.0))
area("Key", (-7, -5, 7), 700, 3, (1.0, 0.92, 0.84))
area("Low", (-3, -8, -1.2), 90, 3, (0.8, 0.86, 1.0))  # the head of the stroke, which the key does not reach
area("Rim", (0, 9, 5), 300, 8, (0.7, 0.72, 1.0))

# ---------- camera ----------
lens = bpy.data.cameras.new("Camera")
lens.lens = 100
cam = link(bpy.data.objects.new("Camera", lens))
target, up = Vector((0, 0, 0)), math.radians(12)
cam.location = target + 21.3 * Vector((0, -math.cos(up), math.sin(up)))
cam.rotation_euler = (target - cam.location).to_track_quat("-Z", "Y").to_euler()
scene.camera = cam

# The stroke sits exactly in the middle: as much space above as below, and to the left as to the right
scene.render.resolution_x = scene.render.resolution_y = SIZE
bpy.context.view_layer.update()
seen = np.array([world_to_camera_view(scene, cam, v.co)[:2] for o in bristles for v in o.data.vertices])
lens.shift_x, lens.shift_y = (seen.min(0) + seen.max(0)) / 2 - 0.5

# ---------- render ----------
scene.render.engine = "CYCLES"
scene.cycles.samples = 48 if DRAFT else 160
scene.cycles.use_denoising = True
prefs = bpy.context.preferences.addons["cycles"].preferences
prefs.compute_device_type = "METAL"
prefs.get_devices()
for d in prefs.devices:
    d.use = True
scene.cycles.device = "GPU"
scene.render.image_settings.color_mode = "RGB"
scene.view_settings.view_transform = "Khronos PBR Neutral"
scene.view_settings.look = "None"

# A little bloom around what is bright
tree = bpy.data.node_groups.new("Comp", "CompositorNodeTree")
scene.compositing_node_group = tree
layers, glare, end = (tree.nodes.new(k) for k in ("CompositorNodeRLayers", "CompositorNodeGlare", "NodeGroupOutput"))
tree.interface.new_socket("Image", in_out="OUTPUT", socket_type="NodeSocketColor")
for k, v in {"Type": "Bloom", "Quality": "High", "Threshold": 0.35, "Strength": 0.6, "Size": 0.7}.items():
    glare.inputs[k].default_value = v
tree.links.new(layers.outputs["Image"], glare.inputs["Image"])
tree.links.new(glare.outputs["Image"], end.inputs[0])

picture = os.path.join(HERE, "logo-draft.png" if DRAFT else "logo.png")
scene.render.filepath = picture
bpy.ops.render.render(write_still=True)

if not DRAFT:
    side = SIZE // 2
    image = bpy.data.images.load(picture)
    image.scale(side, side)
    rgba = np.array(image.pixels[:], dtype=np.float32).reshape(side, side, 4)
    corner = 0.225 * side
    y, x = np.abs(np.mgrid[:side, :side] + 0.5 - side / 2) - (side / 2 - corner)  # how far beyond where the corners begin
    rgba[..., 3] = np.clip(corner - np.hypot(np.maximum(x, 0), np.maximum(y, 0)) + 0.5, 0, 1)
    icon = bpy.data.images.new("icon", side, side, alpha=True)
    icon.pixels[:] = rgba.ravel()
    icon.filepath_raw = os.path.join(HERE, "icon.png")
    icon.file_format = "PNG"
    icon.save()
