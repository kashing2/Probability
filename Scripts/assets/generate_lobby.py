"""The hangar behind the main menu: geometry in one file, light and reflections baked into pictures.

The camera of the lobby hardly moves, so reflections are baked as seen from where it stands. At run time the hangar costs
four unlit draw calls.

    python generate_lobby.py --out StrikeAR/Resources/Lobby
    python generate_lobby.py --draft hangar.png      # only a quick picture
"""
import argparse
import math
import os
import random
import sys

import bpy
import bmesh
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

# Metres. x to the right, y away from the camera, z up. The player stands at the origin.
CAMERA = Vector((0.0, -4.3, 1.45))
LOOK_AT = Vector((0.0, 0.0, 1.12))
SUN = Vector((-2.6, 24.0, 4.2))
HALF_WIDTH, BACK, FRONT, HEIGHT = 7.5, 10.0, -6.0, 6.2
DOOR_HALF, DOOR_HEIGHT = 4.6, 4.7

MATERIALS = {
    # base, second, roughness, metal, noise scale, bump
    "concrete": ((0.115, 0.113, 0.110), (0.050, 0.050, 0.052), 0.55, 0.0, 1.3, 0.10),
    "wall": ((0.050, 0.058, 0.068), (0.026, 0.028, 0.031), 0.60, 0.3, 2.0, 0.05),
    "steel": ((0.090, 0.095, 0.102), (0.040, 0.036, 0.032), 0.42, 0.8, 5.0, 0.05),
    "dark": ((0.022, 0.024, 0.027), (0.045, 0.040, 0.035), 0.50, 0.5, 6.0, 0.05),
    "olive": ((0.070, 0.076, 0.042), (0.034, 0.030, 0.021), 0.62, 0.1, 4.0, 0.06),
    "sand": ((0.250, 0.195, 0.125), (0.120, 0.090, 0.058), 0.70, 0.0, 4.0, 0.06),
    "orange": ((0.620, 0.170, 0.018), (0.190, 0.060, 0.020), 0.50, 0.1, 5.0, 0.05),
    "white": ((0.420, 0.420, 0.400), (0.170, 0.160, 0.150), 0.60, 0.0, 7.0, 0.03),
    "wood": ((0.190, 0.115, 0.058), (0.085, 0.052, 0.030), 0.75, 0.0, 6.0, 0.10),
    "rubber": ((0.014, 0.014, 0.015), (0.040, 0.036, 0.032), 0.85, 0.0, 9.0, 0.10),
    "glass": ((0.010, 0.014, 0.020), (0.020, 0.024, 0.028), 0.08, 0.0, 2.0, 0.0),
}
LIGHTS = {"lamp": ((1.0, 0.86, 0.66), 26), "amber": ((1.0, 0.42, 0.06), 9), "screen": ((0.18, 0.55, 1.0), 5), "red": ((1.0, 0.05, 0.02), 6)}


def ramp(nodes, links, source, stops):
    node = nodes.new("ShaderNodeValToRGB")
    elements = node.color_ramp.elements
    while len(elements) < len(stops):
        elements.new(0.5)
    for element, (at, color) in zip(elements, stops):
        element.position, element.color = at, (*color, 1)
    links.new(source, node.inputs[0])
    return node.outputs[0]


def surface(name):
    base, second, rough, metal, scale, bump = MATERIALS[name]
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    nodes, links = material.node_tree.nodes, material.node_tree.links
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    place = nodes.new("ShaderNodeNewGeometry").outputs["Position"]

    def noise(size, detail, distortion=0.0):
        node = nodes.new("ShaderNodeTexNoise")
        node.inputs["Scale"].default_value, node.inputs["Detail"].default_value, node.inputs["Distortion"].default_value = size, detail, distortion
        links.new(place, node.inputs["Vector"])
        return node.outputs[0]

    color = ramp(nodes, links, noise(scale, 9, 0.6), [(0.34, second), (0.56, base), (0.80, tuple(min(1, c * 1.35) for c in base))])
    links.new(color, bsdf.inputs["Base Color"])
    bsdf.inputs["Metallic"].default_value = metal
    # The floor has shallow puddles.
    low = 0.04 if name == "concrete" else max(0.05, rough - 0.18)
    gray = ramp(nodes, links, noise(0.55 if name == "concrete" else scale * 1.7, 5, 0.4),
                [(0.42 if name == "concrete" else 0.2, (low,) * 3), (0.52 if name == "concrete" else 0.8, (min(1, rough + 0.1),) * 3)])
    links.new(gray, bsdf.inputs["Roughness"])
    if bump:
        node = nodes.new("ShaderNodeBump")
        node.inputs["Strength"].default_value, node.inputs["Distance"].default_value = bump, 0.02
        links.new(noise(scale * 9, 6), node.inputs["Height"])
        links.new(node.outputs[0], bsdf.inputs["Normal"])
    return material


def light_material(name):
    color, strength = LIGHTS[name]
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    bsdf = next(n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = bsdf.inputs["Emission Color"].default_value = (*color, 1)
    bsdf.inputs["Emission Strength"].default_value = strength
    return material


def sky_material():
    """An evening behind the door: sun low over a ridge."""
    material = bpy.data.materials.new("sky")
    material.use_nodes = True
    nodes, links = material.node_tree.nodes, material.node_tree.links
    nodes.clear()
    out, emission = nodes.new("ShaderNodeOutputMaterial"), nodes.new("ShaderNodeEmission")
    links.new(emission.outputs[0], out.inputs[0])
    place = nodes.new("ShaderNodeNewGeometry").outputs["Position"]
    axes = nodes.new("ShaderNodeSeparateXYZ")
    links.new(place, axes.inputs[0])

    def calc(op, a, b=None, c=None):
        node = nodes.new("ShaderNodeMath")
        node.operation = op
        for i, v in enumerate((a, b, c)):
            if isinstance(v, (int, float)):
                node.inputs[i].default_value = v
            elif v is not None:
                links.new(v, node.inputs[i])
        return node.outputs[0]

    def noise(size, stretch, detail=6):
        mapping, node = nodes.new("ShaderNodeMapping"), nodes.new("ShaderNodeTexNoise")
        mapping.inputs["Scale"].default_value = stretch
        links.new(place, mapping.inputs["Vector"])
        links.new(mapping.outputs[0], node.inputs["Vector"])
        node.inputs["Scale"].default_value, node.inputs["Detail"].default_value = size, detail
        return node.outputs[0]

    height = calc("DIVIDE", axes.outputs["Z"], 16.0)
    clouds = calc("MULTIPLY", calc("SUBTRACT", noise(0.28, (0.35, 1, 1.9)), 0.5), 0.34)
    sky = ramp(nodes, links, calc("ADD", height, clouds), [(0.02, (1.00, 0.46, 0.15)), (0.20, (0.86, 0.36, 0.17)), (0.42, (0.36, 0.25, 0.27)), (0.80, (0.09, 0.13, 0.21))])
    away = calc("SQRT", calc("ADD", calc("POWER", calc("SUBTRACT", axes.outputs["X"], SUN.x), 2.0), calc("POWER", calc("SUBTRACT", axes.outputs["Z"], SUN.z), 2.0)))

    def blend(factor, a, b):
        mix = nodes.new("ShaderNodeMix")
        mix.data_type = "RGBA"
        links.new(factor, mix.inputs[0])
        for socket, v in ((mix.inputs[6], a), (mix.inputs[7], b)):
            if isinstance(v, tuple):
                socket.default_value = (*v, 1)
            else:
                links.new(v, socket)
        return mix.outputs[2]

    picture = blend(calc("POWER", 2.718, calc("MULTIPLY", away, -0.42)), sky, (2.6, 1.25, 0.45))
    picture = blend(calc("LESS_THAN", away, 0.42), picture, (9.0, 6.0, 3.2))
    for low, high, size, color in ((1.3, 2.6, 0.16, (0.42, 0.20, 0.13)), (0.5, 2.3, 0.27, (0.16, 0.085, 0.075))):
        ridge = calc("ADD", low, calc("MULTIPLY", noise(size, (1, 0, 0), 9), high))
        picture = blend(calc("LESS_THAN", axes.outputs["Z"], ridge), picture, color)
    links.new(picture, emission.inputs[0])
    emission.inputs[1].default_value = 1.55
    return material


class Set:
    """Collects shapes. Everything in a group shares one picture."""

    def __init__(self):
        self.materials = {n: surface(n) for n in MATERIALS} | {n: light_material(n) for n in LIGHTS} | {"sky": sky_material()}
        self.groups = {}

    def add(self, group, mesh_or_bm, material, matrix=Matrix(), smooth=False):
        if isinstance(mesh_or_bm, bmesh.types.BMesh):
            mesh = bpy.data.meshes.new("shape")
            mesh_or_bm.to_mesh(mesh)
            mesh_or_bm.free()
        else:
            mesh = mesh_or_bm
        mesh.materials.clear()
        mesh.materials.append(self.materials[material])
        if smooth:
            mesh.shade_smooth()
        obj = bpy.data.objects.new("shape", mesh)
        obj.matrix_world = matrix
        bpy.context.scene.collection.objects.link(obj)
        self.groups.setdefault(group, []).append(obj)
        return obj

    def box(self, group, center, size, material, bevel=0.012, turn=0.0, tilt=(0, 0)):
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1)
        bmesh.ops.scale(bm, vec=size, verts=bm.verts)
        if bevel:
            bmesh.ops.bevel(bm, geom=list(bm.edges), offset=min(bevel, min(size) * 0.3), segments=1, affect="EDGES")
        return self.add(group, bm, material, Matrix.Translation(center) @ Matrix.Rotation(turn, 4, "Z") @ Matrix.Rotation(tilt[0], 4, "X") @ Matrix.Rotation(tilt[1], 4, "Y"))

    def cylinder(self, group, center, radius, depth, material, axis="Z", sides=20, top=None, bevel=0.01):
        bm = bmesh.new()
        bmesh.ops.create_cone(bm, cap_ends=True, segments=sides, radius1=radius, radius2=radius if top is None else top, depth=depth)
        if bevel:
            rims = [e for e in bm.edges if len(e.link_faces) == 2 and any(len(f.verts) > 4 for f in e.link_faces)]
            bmesh.ops.bevel(bm, geom=rims, offset=bevel, segments=1, affect="EDGES")
        turn = {"Z": Matrix(), "X": Matrix.Rotation(math.pi / 2, 4, "Y"), "Y": Matrix.Rotation(math.pi / 2, 4, "X")}[axis]
        obj = self.add(group, bm, material, Matrix.Translation(center) @ turn, smooth=True)
        obj.data.set_sharp_from_angle(angle=math.radians(40))
        return obj

    def prism(self, group, outline, width, material, matrix, bevel=0.02):
        """A side profile (y, z) pulled out along x."""
        bm = bmesh.new()
        sides = [[bm.verts.new((s * width / 2, y, z)) for y, z in outline] for s in (-1, 1)]
        bm.faces.new(sides[0])
        bm.faces.new(sides[1][::-1])
        for i in range(len(outline)):
            j = (i + 1) % len(outline)
            bm.faces.new((sides[0][i], sides[1][i], sides[1][j], sides[0][j]))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        if bevel:
            bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=1, affect="EDGES")
        return self.add(group, bm, material, matrix)

    def text(self, group, words, center, size, material, facing=0.0):
        curve = bpy.data.curves.new("text", "FONT")
        curve.body, curve.size, curve.align_x, curve.align_y, curve.extrude = words, size, "CENTER", "CENTER", 0.004
        holder = bpy.data.objects.new("text", curve)
        bpy.context.scene.collection.objects.link(holder)
        bpy.context.view_layer.update()
        mesh = bpy.data.meshes.new_from_object(holder)
        bpy.data.objects.remove(holder)
        self.add(group, mesh, material, Matrix.Translation(center) @ Matrix.Rotation(facing, 4, "Z") @ Matrix.Rotation(math.pi / 2, 4, "X"))


def hangar(s):
    rng = random.Random(7)
    depth, middle = BACK - FRONT, (BACK + FRONT) / 2
    # Floor slabs with joints between them.
    size = 2.5
    for i in range(int(HALF_WIDTH * 2 / size)):
        for j in range(int(depth / size) + 1):
            s.box("floor", (-HALF_WIDTH + size * (i + 0.5), FRONT + size * (j + 0.5), -0.05), (size - 0.012, size - 0.012, 0.1), "concrete", bevel=0.006)
    s.box("floor", (0, middle, -0.09), (HALF_WIDTH * 2, depth, 0.05), "dark", bevel=0)
    for x in (-3.4, 3.4):
        s.box("floor", (x, 3.4, 0.0015), (0.11, 13, 0.003), "orange", bevel=0)
    for i in range(12):
        s.box("floor", (-DOOR_HALF + 0.42 + i * 0.76, 9.2, 0.0015), (0.38, 0.62, 0.003), "orange", bevel=0)
    # Outside.
    s.box("floor", (0, BACK + 7, -0.06), (26, 14, 0.1), "concrete", bevel=0)
    s.box("sky", (0, BACK + 14, 7), (44, 0.1, 18), "sky", bevel=0)

    # Side walls: posts, panels, a lit rail.
    for side in (-1, 1):
        wall = side * HALF_WIDTH
        s.box("walls", (wall + side * 0.1, middle, HEIGHT / 2), (0.1, depth, HEIGHT), "wall", bevel=0)
        y = FRONT + 0.4
        while y < BACK:
            s.box("walls", (wall - side * 0.14, y, HEIGHT / 2), (0.30, 0.20, HEIGHT), "steel")
            s.box("walls", (wall - side * 0.30, y, HEIGHT / 2), (0.03, 0.30, HEIGHT), "steel")
            for k in range(9):
                s.box("walls", (wall, y + 0.32 + k * 0.225, 3.0), (0.09, 0.115, 5.9), "wall", bevel=0.02)
            s.box("walls", (wall - side * 0.10, y + 1.25, 0.55), (0.06, 2.1, 1.05), "dark")
            s.box("walls", (wall - side * 0.15, y + 1.25, 1.12), (0.05, 2.1, 0.045), "amber", bevel=0)
            y += 2.5
        s.cylinder("walls", (wall - side * 0.42, middle, 4.55), 0.11, depth, "steel", "Y")
        s.cylinder("walls", (wall - side * 0.36, middle, 4.25), 0.055, depth, "orange", "Y", sides=12)

    # Back wall around the door, and the door itself pulled half up.
    for side in (-1, 1):
        width = HALF_WIDTH - DOOR_HALF
        s.box("walls", (side * (DOOR_HALF + width / 2), BACK, HEIGHT / 2), (width, 0.3, HEIGHT), "wall", bevel=0)
        for k in range(12):
            s.box("walls", (side * (DOOR_HALF + 0.30 + k * 0.24), BACK - 0.17, HEIGHT / 2), (0.12, 0.09, HEIGHT), "wall", bevel=0.02)
        s.box("walls", (side * (DOOR_HALF + 0.05), BACK - 0.22, DOOR_HEIGHT / 2), (0.34, 0.30, DOOR_HEIGHT), "orange")
        for k in range(8):
            s.box("walls", (side * (DOOR_HALF + 0.05), BACK - 0.376, 0.35 + k * 0.6), (0.345, 0.01, 0.20), "dark", bevel=0, tilt=(0, 0.6))
    s.box("walls", (0, BACK, (HEIGHT + DOOR_HEIGHT) / 2), (DOOR_HALF * 2 + 0.4, 0.34, HEIGHT - DOOR_HEIGHT), "wall")
    for k in range(5):
        s.box("walls", (0, BACK - 0.08, DOOR_HEIGHT - 0.24 - k * 0.27), (DOOR_HALF * 2, 0.07, 0.25), "steel", bevel=0.03)
    s.box("walls", (0, BACK - 0.10, DOOR_HEIGHT - 1.50), (DOOR_HALF * 2, 0.12, 0.10), "orange")
    s.text("walls", "HANGAR 07", (0, BACK - 0.19, 5.42), 0.78, "white")
    for x in (-3.0, 3.0):
        s.cylinder("walls", (x, BACK - 0.28, 5.42), 0.10, 0.12, "red", "Y", bevel=0)

    # Roof: beams, lattice, lamps.
    s.box("walls", (0, middle, HEIGHT + 0.12), (HALF_WIDTH * 2, depth, 0.1), "dark", bevel=0)
    y = FRONT + 0.4
    while y < BACK:
        s.box("walls", (0, y, HEIGHT - 0.12), (HALF_WIDTH * 2, 0.20, 0.10), "steel")
        s.box("walls", (0, y, HEIGHT - 0.78), (HALF_WIDTH * 2, 0.16, 0.09), "steel")
        for k in range(12):
            x = -HALF_WIDTH + 0.65 + k * 1.24
            s.box("walls", (x, y, HEIGHT - 0.45), (0.055, 0.055, 0.88), "steel", bevel=0, tilt=(0, 0.72 if k % 2 else -0.72))
        y += 2.5
    for x in (-3.6, 3.6):
        for y in (-0.8, 3.0, 6.8):
            s.box("walls", (x, y, 4.96), (0.36, 1.8, 0.12), "dark")
            s.box("walls", (x, y, 4.885), (0.24, 1.66, 0.03), "lamp", bevel=0)
            for d in (-0.7, 0.7):
                s.cylinder("walls", (x, y + d, 5.3), 0.012, 0.6, "dark", sides=6, bevel=0)

    platform(s)
    truck(s, Matrix.Translation((4.15, 5.3, 0)) @ Matrix.Rotation(math.radians(205), 4, "Z"))
    stores(s, rng)


def platform(s):
    """The plate the squad stands on."""
    def slab(half_x, half_y, cut, low, high, material, bevel):
        bm = bmesh.new()
        outline = [(-half_x + cut, -half_y), (half_x - cut, -half_y), (half_x, -half_y + cut), (half_x, half_y - cut),
                   (half_x - cut, half_y), (-half_x + cut, half_y), (-half_x, half_y - cut), (-half_x, -half_y + cut)]
        face = bm.faces.new([bm.verts.new((x, y, low)) for x, y in outline])
        top = bmesh.ops.extrude_face_region(bm, geom=[face])
        bmesh.ops.translate(bm, vec=(0, 0, high - low), verts=[v for v in top["geom"] if isinstance(v, bmesh.types.BMVert)])
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        if bevel:
            bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=1, affect="EDGES")
        s.add("floor", bm, material)
    slab(2.75, 1.30, 0.55, 0.0, 0.055, "dark", 0.01)
    slab(2.70, 1.25, 0.54, 0.055, 0.070, "amber", 0)
    slab(2.62, 1.17, 0.52, 0.055, 0.100, "steel", 0.012)
    for x in (-1.75, -0.875, 0.0, 0.875, 1.75):
        s.box("floor", (x, 0, 0.1005), (0.012, 2.1, 0.002), "dark", bevel=0)
    for i in range(7):
        s.box("floor", (-0.36 + i * 0.12, -1.02, 0.1015), (0.055, 0.13, 0.003), "orange", bevel=0)


def truck(s, where):
    """A made-up armoured car."""
    def put(shape):
        shape.matrix_world = where @ shape.matrix_world

    def box(center, size, material, **more):
        put(s.box("props", center, size, material, **more))
    hull = [(-2.35, 0.62), (-2.45, 1.02), (-2.2, 1.28), (-1.0, 1.42), (-0.55, 2.02), (1.9, 2.10), (2.35, 1.55), (2.35, 0.70), (1.9, 0.52), (-1.9, 0.52)]
    put(s.prism("props", hull, 1.92, "olive", Matrix(), bevel=0.03))
    put(s.prism("props", [(-0.92, 1.45), (-0.56, 1.94), (-0.52, 1.92), (-0.86, 1.44)], 1.60, "glass", Matrix.Translation((0, -0.035, 0.01)), bevel=0))
    for side in (-1, 1):
        for y in (-1.45, 1.45):
            put(s.cylinder("props", (side * 0.92, y, 0.50), 0.50, 0.34, "rubber", "X", sides=28, bevel=0.05))
            put(s.cylinder("props", (side * 1.095, y, 0.50), 0.24, 0.03, "olive", "X", sides=16, bevel=0.01))
            put(s.cylinder("props", (side * 1.11, y, 0.50), 0.09, 0.05, "dark", "X", sides=10, bevel=0.01))
            box((side * 0.99, y, 1.10), (0.24, 1.24, 0.06), "olive", bevel=0.02)
            box((side * 0.99, y - 0.61, 0.98), (0.24, 0.06, 0.26), "olive", bevel=0.02, tilt=(0.5, 0))
            box((side * 0.99, y + 0.61, 0.98), (0.24, 0.06, 0.26), "olive", bevel=0.02, tilt=(-0.5, 0))
        for y, width in ((-0.05, 0.72), (0.95, 0.72)):
            box((side * 0.975, y, 1.66), (0.03, width, 0.34), "glass", bevel=0.01)
            box((side * 0.98, y, 1.10), (0.04, width + 0.12, 0.62), "olive", bevel=0.02)
            box((side * 1.01, y + 0.24, 1.26), (0.03, 0.15, 0.035), "dark", bevel=0.005)
        box((side * 0.72, -2.40, 0.98), (0.24, 0.10, 0.15), "dark")
        box((side * 0.72, -2.455, 0.98), (0.17, 0.02, 0.09), "lamp", bevel=0)
        box((side * 1.12, -0.85, 1.52), (0.16, 0.07, 0.24), "dark")
    box((0, -2.47, 0.70), (1.95, 0.16, 0.22), "dark")
    for k in range(6):
        box((-0.40 + k * 0.16, -2.44, 1.02), (0.07, 0.05, 0.26), "dark", bevel=0.005)
    box((0, 0.75, 2.17), (1.55, 1.9, 0.05), "dark")
    for k in range(3):
        box((-0.45 + k * 0.45, 0.55, 2.33), (0.40, 0.62, 0.28), "sand" if k != 1 else "olive", bevel=0.03)
    put(s.cylinder("props", (0.35, 1.45, 2.36), 0.33, 0.20, "rubber", sides=24, bevel=0.05))
    put(s.cylinder("props", (-0.80, 1.85, 2.75), 0.010, 1.4, "dark", sides=6, bevel=0))
    box((0, -0.62, 2.10), (1.3, 0.10, 0.07), "dark")
    for k in range(4):
        box((-0.45 + k * 0.30, -0.68, 2.11), (0.20, 0.03, 0.05), "lamp", bevel=0)


def crate(s, x, y, z, size, material, turn, band="dark"):
    where = Matrix.Translation((x, y, z)) @ Matrix.Rotation(turn, 4, "Z")
    w, d, h = size
    for center, box, kind in [((0, 0, h / 2), (w, d, h), material), ((0, 0, h * 0.72), (w + 0.02, d + 0.02, 0.03), band), ((0, 0, 0.03), (w + 0.02, d + 0.02, 0.06), band)] + \
            [((i * w * 0.33, 0, h / 2), (0.05, d + 0.03, h + 0.015), band) for i in (-1, 1)] + [((i * w * 0.33, -d / 2 - 0.02, h * 0.68), (0.08, 0.03, 0.12), "steel") for i in (-1, 1)]:
        shape = s.box("props", center, box, kind, bevel=0.012)
        shape.matrix_world = where @ shape.matrix_world


def stores(s, rng):
    # Left: crates, drums, a bench with screens.
    crate(s, -4.9, 3.4, 0.14, (1.5, 1.0, 0.85), "olive", 0.15)
    crate(s, -4.75, 3.45, 1.0, (1.1, 0.8, 0.6), "sand", -0.12)
    crate(s, -3.75, 4.9, 0.14, (1.2, 0.9, 0.7), "olive", -0.25)
    crate(s, -6.1, 5.2, 0.14, (1.4, 1.2, 1.3), "wood", 0.05)
    crate(s, -6.2, 5.3, 1.45, (1.1, 0.9, 0.7), "olive", 0.35)
    crate(s, -5.2, 7.4, 0.14, (1.8, 1.2, 1.1), "sand", 0.1)
    for x, y, turn in ((-4.9, 3.4, 0.15), (-3.75, 4.9, -0.25), (-6.1, 5.2, 0.05), (-5.2, 7.4, 0.1)):
        for k in range(5):
            shape = s.box("props", (-0.72 + k * 0.36, 0, 0.115), (0.16, 1.25, 0.03), "wood", bevel=0.004)
            shape.matrix_world = Matrix.Translation((x, y, 0)) @ Matrix.Rotation(turn, 4, "Z") @ shape.matrix_world
        for k in (-1, 0, 1):
            shape = s.box("props", (0, k * 0.55, 0.05), (1.6, 0.09, 0.10), "wood", bevel=0.004)
            shape.matrix_world = Matrix.Translation((x, y, 0)) @ Matrix.Rotation(turn, 4, "Z") @ shape.matrix_world
    for x, y, material in ((-3.05, 6.6, "orange"), (-3.60, 7.2, "dark"), (-2.95, 7.4, "olive"), (5.9, 1.9, "orange"), (6.35, 2.5, "dark")):
        s.cylinder("props", (x, y, 0.44), 0.29, 0.88, material, sides=26, bevel=0.018)
        for z in (0.30, 0.60):
            s.cylinder("props", (x, y, z), 0.303, 0.03, material, sides=26, bevel=0.01)
    s.box("props", (-6.35, 0.9, 0.90), (1.0, 2.6, 0.06), "steel")
    for y in (-0.3, 2.1):
        for x in (-6.78, -5.92):
            s.box("props", (x, y, 0.44), (0.06, 0.06, 0.88), "steel")
    s.box("props", (-6.40, 0.9, 0.34), (0.86, 2.4, 0.04), "steel")
    for y, turn in ((0.25, 0.5), (1.15, 0.2)):
        s.box("props", (-6.55, y, 1.30), (0.05, 0.78, 0.48), "dark", turn=turn - 0.35)
        s.box("props", (-6.522, y, 1.30), (0.008, 0.70, 0.41), "screen", bevel=0, turn=turn - 0.35)
        s.box("props", (-6.57, y, 1.0), (0.07, 0.10, 0.18), "dark")
    crate(s, -6.35, 1.95, 0.93, (0.5, 0.34, 0.24), "olive", 1.4)
    crate(s, -6.40, 0.6, 0.36, (0.8, 0.5, 0.34), "sand", 1.57)
    # Right: tyres, jerrycans, tool chest.
    for k in range(4):
        s.cylinder("props", (5.0 + rng.uniform(-0.03, 0.03), 1.45 + rng.uniform(-0.03, 0.03), 0.14 + k * 0.265), 0.43, 0.26, "rubber", sides=28, bevel=0.06)
    s.box("props", (6.55, 0.2, 0.55), (0.62, 1.15, 0.98), "orange", bevel=0.02)
    for k in range(5):
        s.box("props", (6.225, 0.2, 0.20 + k * 0.175), (0.03, 1.05, 0.15), "dark", bevel=0.008)
        s.box("props", (6.20, 0.2, 0.245 + k * 0.175), (0.03, 0.80, 0.02), "steel", bevel=0)
    for k in range(3):
        s.box("props", (5.75 + k * 0.05, -0.55 + k * 0.42, 0.24), (0.18, 0.34, 0.46), "olive", bevel=0.03, turn=0.1 * k)
    # Sandbags in front of the door.
    for row in range(3):
        for k in range(5 - row):
            bag = s.box("props", (-1.15 + (k + row * 0.5) * 0.50, 8.3 + rng.uniform(-0.03, 0.03), 0.09 + row * 0.155), (0.52, 0.30, 0.17), "sand", bevel=0.06, turn=rng.uniform(-0.07, 0.07))
            bag.data.shade_smooth()


def lights():
    scene = bpy.context.scene
    world = bpy.data.worlds.new("w")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.10, 0.12, 0.16, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.35
    scene.world = world

    def lamp(kind, location, target, energy, color, size=1.0):
        data = bpy.data.lights.new("l", kind)
        data.energy, data.color = energy, color
        if kind == "SUN":
            data.angle = 0.02
        else:
            data.size = size
        obj = bpy.data.objects.new("l", data)
        obj.location = location
        obj.rotation_euler = (Vector(target) - Vector(location)).to_track_quat("-Z", "Y").to_euler()
        obj.visible_camera = False
        scene.collection.objects.link(obj)
    # The evening sun reaches deep into the hangar.
    lamp("SUN", SUN, (0, 0, 0), 4.6, (1.0, 0.50, 0.22))
    lamp("AREA", (0, BACK + 1.0, 3.2), (0, 0, 0.5), 420, (1.0, 0.60, 0.36), 7.0)
    lamp("AREA", (-2.5, -4.6, 4.6), (0, 0, 0.6), 150, (0.72, 0.84, 1.0), 2.5)
    for x in (-3.6, 3.6):
        for y in (-0.8, 3.0, 6.8):
            lamp("AREA", (x, y, 4.8), (x, y, 0), 70, (1.0, 0.86, 0.66), 1.2)


def camera():
    data = bpy.data.cameras.new("c")
    data.sensor_fit, data.angle = "HORIZONTAL", math.radians(66)
    obj = bpy.data.objects.new("c", data)
    obj.location = CAMERA
    obj.rotation_euler = (LOOK_AT - CAMERA).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.collection.objects.link(obj)
    bpy.context.scene.camera = obj


def joined(objects, name):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    obj.name = obj.data.name = name
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return obj


def cull(objects):
    """Drops what the camera cannot see from anywhere it goes: turned away, out of the picture, or behind something."""
    points, polygons = [], []
    for obj in objects:
        first = len(points)
        points += [v.co.copy() for v in obj.data.vertices]
        polygons += [[first + i for i in p.vertices] for p in obj.data.polygons]
    tree = BVHTree.FromPolygons(points, polygons)
    places = [CAMERA] + [CAMERA + Vector((x, y, z)) for x in (-0.6, 0.6) for y in (0, 1.2) for z in (-0.5, 0.5)]
    ahead = (LOOK_AT - CAMERA).normalized()

    def is_seen(point, normal):
        for place in places:
            way = point - place
            distance = way.length
            way /= distance
            if way.dot(normal) >= 0 or way.dot(ahead) < 0.45:
                continue
            hit = tree.ray_cast(place, way, distance - 0.004)
            if hit[0] is None:
                return True
        return False
    for obj in objects:
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        bmesh.ops.triangulate(bm, faces=bm.faces)
        # Large faces are cut so that their hidden parts can go as well.
        for _ in range(3):
            long = [e for e in bm.edges if e.calc_length() > 1.6 and obj.name == "floor" and min(v.co.y for v in e.verts) < BACK]
            bmesh.ops.subdivide_edges(bm, edges=long, cuts=1)
            bmesh.ops.triangulate(bm, faces=bm.faces)
        gone = []
        for face in bm.faces:
            a, b, c = (v.co for v in face.verts)
            steps = max(2, min(9, int((face.calc_area() ** 0.5) / 0.12)))
            samples = (a + (b - a) * ((i + 0.34) / steps) + (c - a) * ((j + 0.33) / steps) for i in range(steps) for j in range(steps - i))
            if not any(is_seen(p, face.normal) for p in samples):
                gone.append(face)
        bmesh.ops.delete(bm, geom=gone, context="FACES")
        bm.to_mesh(obj.data)
        bm.free()


def spread(obj):
    """Texture space goes to what is close to the camera."""
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(50), island_margin=0.0, scale_to_bounds=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    layer = bm.loops.layers.uv.active
    seen = set()
    for first in bm.faces:
        if first.index in seen:
            continue
        # Faces that share corners in the picture form an island.
        island, queue = [], [first]
        seen.add(first.index)
        while queue:
            face = queue.pop()
            island.append(face)
            for loop in face.loops:
                other = loop.link_loop_radial_next
                if other.face.index not in seen and (loop[layer].uv - other.link_loop_next[layer].uv).length < 1e-5 and (loop.link_loop_next[layer].uv - other[layer].uv).length < 1e-5:
                    seen.add(other.face.index)
                    queue.append(other.face)
        distance = min((v.co - CAMERA).length for f in island for v in f.verts)
        factor = 6 / max(1.5, distance)
        if all(v.co.y > BACK + 6 for f in island for v in f.verts):
            factor *= 0.8
        for face in island:
            for loop in face.loops:
                loop[layer].uv *= factor
    bm.to_mesh(obj.data)
    bm.free()
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(rotate=True, margin=0.0016, margin_method="FRACTION", scale=True)
    bpy.ops.object.mode_set(mode="OBJECT")


def bake(obj, path, size, samples):
    scene = bpy.context.scene
    image = bpy.data.images.new(obj.name, size, size, float_buffer=True)
    image.colorspace_settings.name = "Linear Rec.709"
    for slot in obj.material_slots:
        nodes = slot.material.node_tree.nodes
        node = nodes.new("ShaderNodeTexImage")
        node.image = image
        nodes.active = node
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    scene.cycles.samples = samples
    scene.render.bake.margin = 6
    scene.render.bake.view_from = "ACTIVE_CAMERA"
    bpy.ops.object.bake(type="COMBINED")
    print("baked", obj.name, flush=True)
    # The film look belongs into the picture, because the phone shows it as it is.
    image.filepath_raw = path + ".exr"
    image.file_format = "OPEN_EXR"
    image.save()
    return path + ".exr"


def develop(source, path):
    """Removes grain and applies the film look."""
    scene = bpy.data.scenes.new("develop")
    image = bpy.data.images.load(source)
    image.colorspace_settings.name = "Linear Rec.709"
    scene.view_settings.view_transform, scene.view_settings.look = "AgX", "AgX - Medium High Contrast"
    scene.render.image_settings.file_format, scene.render.image_settings.quality = "JPEG", 88
    scene.render.image_settings.color_mode = "RGB"
    scene.view_settings.exposure = -0.25
    image.save_render(path, scene=scene)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default="StrikeAR/Resources/Lobby")
    parser.add_argument("--draft", help="only render this picture")
    parser.add_argument("--only", nargs="+", help="bake only these groups; the geometry is always written")
    parser.add_argument("--samples", type=int, default=64)
    parser.add_argument("--size", type=int, default=2048)
    options = parser.parse_args()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = Set()
    hangar(s)
    lights()
    camera()
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.max_bounces = 5
    scene.cycles.sample_clamp_indirect = 4
    scene.view_settings.view_transform, scene.view_settings.look = "AgX", "AgX - Medium High Contrast"
    if options.draft:
        for shape in s.groups["sky"]:
            shape.visible_shadow = False
        scene.cycles.samples, scene.cycles.use_denoising = 24, True
        scene.render.resolution_x, scene.render.resolution_y = 1200, 554
        scene.render.filepath = os.path.abspath(options.draft)
        bpy.ops.render.render(write_still=True)
        return
    os.makedirs(options.out, exist_ok=True)
    objects = [joined(shapes, name) for name, shapes in sorted(s.groups.items())]
    cull(objects)
    for obj in objects:
        # The sun shines through it.
        obj.visible_shadow = obj.name != "sky"
        spread(obj)
    for obj in objects:
        if not options.only or obj.name in options.only:
            path = os.path.abspath(os.path.join(options.out, f"hangar_{obj.name}"))
            is_sky = obj.name == "sky"
            source = bake(obj, path, options.size // 2 if is_sky else options.size, 4 if is_sky else options.samples)
            develop(source, path + ".jpg")
            os.remove(source)
    for obj in objects:
        obj.data.materials.clear()
        print(obj.name, sum(len(p.vertices) - 2 for p in obj.data.polygons), "triangles")
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    path = os.path.abspath(os.path.join(options.out, "hangar.usdz"))
    bpy.ops.wm.usd_export(filepath=path, selected_objects_only=True, export_materials=False, convert_orientation=True,
                          export_global_forward_selection="NEGATIVE_Z", export_global_up_selection="Y", export_animation=False,
                          triangulate_meshes=True, root_prim_path="/HANGAR")
    print(os.path.getsize(path) / 1e6, "MB")


if __name__ == "__main__":
    main()
