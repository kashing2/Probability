"""Builds the ten fictional game weapons and exports textured USDZ files.

Purely cosmetic view models: outer shells only, with no internal mechanism.

    pip install bpy==5.1.2 numpy pillow
    python Scripts/assets/generate_weapons.py --out StrikeAR/Resources/Models [--only vx4] [--preview DIR] [--thumbnails DIR]

Blender axes: +Y is forward (muzzle), +Z is up. The origin is the eye point on the sight
line, so the app can place every model the same way. Named nodes used by the app:
Body, Magazine, Bolt, Muzzle.
"""
import argparse
import math
import os
import sys
import tempfile

import bpy
import bmesh
import numpy as np
from mathutils import Vector

TEXTURE_SIZE = 2048
# Width of worn edges in metres.
WEAR_RADIUS = 0.0022

# name: (base colour, roughness, metallic, noise scale, bump, wear colour, wear amount)
SURFACES = {
    "steel": ((0.045, 0.048, 0.054), 0.38, 1.0, 260, 0.05, (0.42, 0.43, 0.45), 0.85),
    "brushed": ((0.105, 0.112, 0.125), 0.32, 1.0, 180, 0.10, (0.55, 0.56, 0.58), 0.7),
    "polymer": ((0.020, 0.021, 0.024), 0.62, 0.0, 700, 0.22, (0.10, 0.10, 0.11), 0.45),
    "panel": ((0.060, 0.068, 0.078), 0.55, 0.0, 600, 0.16, (0.16, 0.17, 0.18), 0.5),
    "rubber": ((0.011, 0.011, 0.012), 0.86, 0.0, 900, 0.35, (0.03, 0.03, 0.03), 0.2),
    "sand": ((0.225, 0.165, 0.098), 0.66, 0.0, 650, 0.20, (0.36, 0.29, 0.20), 0.45),
    "olive": ((0.068, 0.076, 0.046), 0.64, 0.0, 650, 0.20, (0.17, 0.18, 0.13), 0.5),
    "brass": ((0.55, 0.36, 0.12), 0.30, 1.0, 200, 0.03, (0.75, 0.55, 0.25), 0.3),
    "dot": ((0.62, 0.64, 0.58), 0.50, 0.0, 50, 0.0, (0.5, 0.5, 0.5), 0.0),
    "amber": ((0.95, 0.38, 0.04), 0.45, 0.0, 50, 0.0, (0.95, 0.38, 0.04), 0.0),
    "glass": ((0.010, 0.025, 0.045), 0.06, 0.6, 50, 0.0, (0.01, 0.02, 0.04), 0.0),
}


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


# ---------------------------------------------------------------- surfaces

def make_surface(name):
    base, rough, metal, scale, bump, wear_color, wear = SURFACES[name]
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    nodes, links = material.node_tree.nodes, material.node_tree.links
    nodes.clear()
    out = nodes.new("ShaderNodeOutputMaterial")
    bsdf = nodes.new("ShaderNodeBsdfPrincipled")
    emit = nodes.new("ShaderNodeEmission")
    geometry = nodes.new("ShaderNodeNewGeometry")
    coords = nodes.new("ShaderNodeTexCoord")

    def noise(s, detail=4.0, stretch=None):
        node = nodes.new("ShaderNodeTexNoise")
        node.inputs["Scale"].default_value = s
        node.inputs["Detail"].default_value = detail
        source = coords.outputs["Object"]
        if stretch:
            mapping = nodes.new("ShaderNodeMapping")
            mapping.inputs["Scale"].default_value = stretch
            links.new(source, mapping.inputs["Vector"])
            source = mapping.outputs["Vector"]
        links.new(source, node.inputs["Vector"])
        return node.outputs[0]

    def math_node(op, a, b=None, c=None, clamp=False):
        node = nodes.new("ShaderNodeMath")
        node.operation = op
        node.use_clamp = clamp
        for i, v in enumerate((a, b, c)):
            if v is None:
                continue
            if isinstance(v, (int, float)):
                node.inputs[i].default_value = v
            else:
                links.new(v, node.inputs[i])
        return node.outputs[0]

    def mix_color(factor, a, b):
        node = nodes.new("ShaderNodeMix")
        node.data_type = "RGBA"
        links.new(factor, node.inputs[0])
        for socket, v in ((node.inputs[6], a), (node.inputs[7], b)):
            if isinstance(v, tuple):
                socket.default_value = (*v, 1)
            else:
                links.new(v, socket)
        return node.outputs[2]

    # Edge wear: where a wide bevel normal disagrees with the surface normal.
    bevel = nodes.new("ShaderNodeBevel")
    bevel.samples = 8
    bevel.inputs["Radius"].default_value = WEAR_RADIUS
    dot = nodes.new("ShaderNodeVectorMath")
    dot.operation = "DOT_PRODUCT"
    links.new(bevel.outputs[0], dot.inputs[0])
    links.new(geometry.outputs["Normal"], dot.inputs[1])
    edge = math_node("MULTIPLY", math_node("SUBTRACT", 1.0, dot.outputs["Value"]), 9.0, clamp=True)
    breakup = math_node("MULTIPLY", math_node("SUBTRACT", noise(55, 6), 0.42), 5.0, clamp=True)
    worn = math_node("MULTIPLY", math_node("MULTIPLY", edge, breakup), wear, clamp=True)

    occlusion = nodes.new("ShaderNodeAmbientOcclusion")
    occlusion.samples = 8
    occlusion.inputs["Distance"].default_value = 0.02
    shade = math_node("ADD", math_node("MULTIPLY", occlusion.outputs["AO"], 0.55), 0.45)

    mottled = mix_color(noise(9, 5), tuple(c * 0.72 for c in base), tuple(min(1, c * 1.3) for c in base))
    colored = mix_color(worn, mottled, wear_color)
    shaded = nodes.new("ShaderNodeVectorMath")
    shaded.operation = "SCALE"
    links.new(colored, shaded.inputs[0])
    links.new(shade, shaded.inputs["Scale"])

    stretch = (1.0, 0.03, 1.0) if name == "brushed" else None
    grain = noise(scale, 3, stretch)
    smudge = noise(14, 6)
    roughness = math_node("ADD", rough - 0.13, math_node("ADD", math_node("MULTIPLY", grain, 0.12),
                                                         math_node("MULTIPLY", smudge, 0.14)))
    roughness = math_node("SUBTRACT", roughness, math_node("MULTIPLY", worn, 0.12), clamp=True)
    metallic = math_node("MAXIMUM", metal, math_node("MULTIPLY", worn, 1.0 if metal else 0.0), clamp=True)

    bump_node = nodes.new("ShaderNodeBump")
    bump_node.inputs["Strength"].default_value = bump
    bump_node.inputs["Distance"].default_value = 0.0006
    links.new(grain, bump_node.inputs["Height"])
    links.new(bump_node.outputs[0], bsdf.inputs["Normal"])
    links.new(shaded.outputs[0], bsdf.inputs["Base Color"])
    links.new(roughness, bsdf.inputs["Roughness"])
    links.new(metallic, bsdf.inputs["Metallic"])
    links.new(bsdf.outputs[0], out.inputs[0])

    target = nodes.new("ShaderNodeTexImage")
    nodes.active = target
    return {"material": material, "out": out, "bsdf": bsdf, "emit": emit, "target": target,
            "color": shaded.outputs[0], "roughness": roughness, "metallic": metallic}


# ---------------------------------------------------------------- geometry

class Builder:
    """Collects shapes into named parts. Side profiles are (y, z) outlines in metres."""

    def __init__(self):
        self.surfaces = {name: make_surface(name) for name in SURFACES}
        self.order = list(SURFACES)
        self.parts = {}

    def _add(self, part, bm, surface, bevel, segments=2):
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.normal_update()
        if bevel:
            edges = [e for e in bm.edges if e.is_manifold and e.calc_face_angle(0) > math.radians(28)]
            bmesh.ops.bevel(bm, geom=edges, offset=bevel, segments=segments, profile=0.6, affect="EDGES",
                            clamp_overlap=True)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        for face in bm.faces:
            face.material_index = self.order.index(surface)
            face.smooth = True
        mesh = bpy.data.meshes.new("shape")
        bm.to_mesh(mesh)
        bm.free()
        for name in self.order:
            mesh.materials.append(self.surfaces[name]["material"])
        obj = bpy.data.objects.new("shape", mesh)
        bpy.context.scene.collection.objects.link(obj)
        self.parts.setdefault(part, []).append(obj)

    def prism(self, part, outline, width, surface, x=0.0, bevel=0.0015, taper=1.0):
        """Extrudes a side profile along X. `taper` narrows the upper edge."""
        bm = bmesh.new()
        zs = [z for _, z in outline]
        low, high = min(zs), max(zs)

        def half(z):
            t = (z - low) / (high - low) if high > low else 0
            return width / 2 * (1 + (taper - 1) * t)
        left = [bm.verts.new((x - half(z), y, z)) for y, z in outline]
        right = [bm.verts.new((x + half(z), y, z)) for y, z in outline]
        bm.faces.new(left)
        bm.faces.new(reversed(right))
        n = len(outline)
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((left[j], left[i], right[i], right[j]))
        self._add(part, bm, surface, bevel)

    def box(self, part, y0, y1, z0, z1, width, surface, x=0.0, bevel=0.0012):
        self.prism(part, [(y0, z0), (y1, z0), (y1, z1), (y0, z1)], width, surface, x, bevel)

    def tube(self, part, y0, y1, z, radius, surface, x=0.0, sides=40, bevel=0.0008, bore=0.0, radius_end=None):
        """Cylinder along the barrel axis, optionally with a dark recessed bore."""
        bm = bmesh.new()
        end = radius if radius_end is None else radius_end

        def ring(y, r):
            return [bm.verts.new((x + math.cos(a) * r, y, z + math.sin(a) * r))
                    for a in (2 * math.pi * i / sides for i in range(sides))]
        rings = [ring(y0, radius), ring(y1, end)]
        if bore:
            rings += [ring(y1, bore), ring(max(y0 + 0.001, y1 - 0.03), bore * 0.98)]
        for a, b in zip(rings, rings[1:]):
            for i in range(sides):
                j = (i + 1) % sides
                bm.faces.new((a[i], a[j], b[j], b[i]))
        bm.faces.new(reversed(rings[0]))
        bm.faces.new(rings[-1])
        self._add(part, bm, surface, bevel, 1)

    def ring(self, part, y0, y1, z, outer, inner, surface, sides=56):
        """Tube that is open at both ends, to look through."""
        bm = bmesh.new()

        def loop(y, r):
            return [bm.verts.new((math.cos(a) * r, y, z + math.sin(a) * r)) for a in (2 * math.pi * i / sides for i in range(sides))]
        loops = [loop(y0, outer), loop(y1, outer), loop(y1, inner), loop(y0, inner)]
        for a, b in zip(loops, loops[1:] + loops[:1]):
            for i in range(sides):
                j = (i + 1) % sides
                bm.faces.new((a[i], a[j], b[j], b[i]))
        self._add(part, bm, surface, 0.0008, 2)

    def pin(self, part, y, z, width, radius, surface):
        """Short cylinder along X: screws and pivots."""
        bm = bmesh.new()
        rings = []
        for x in (-width / 2, width / 2):
            rings.append([bm.verts.new((x, y + math.cos(a) * radius, z + math.sin(a) * radius))
                          for a in (2 * math.pi * i / 20 for i in range(20))])
        for i in range(20):
            j = (i + 1) % 20
            bm.faces.new((rings[0][i], rings[0][j], rings[1][j], rings[1][i]))
        bm.faces.new(reversed(rings[0]))
        bm.faces.new(rings[1])
        self._add(part, bm, surface, 0.0006, 1)

    def rail(self, part, y0, y1, z, width=0.021, surface="steel"):
        self.box(part, y0, y1, z - 0.004, z, width * 0.72, surface)
        y = y0 + 0.002
        while y + 0.006 < y1:
            self.box(part, y, y + 0.0058, z - 0.001, z + 0.0042, width, surface, bevel=0.0007)
            y += 0.0104

    def ribs(self, part, y0, y1, z0, z1, width, count, surface, lean=0.0, thickness=0.004):
        for i in range(count):
            y = y0 + (y1 - y0) * i / max(1, count - 1)
            self.prism(part, [(y, z0), (y + thickness, z0), (y + thickness + lean, z1), (y + lean, z1)], width,
                       surface, bevel=0.0007)

    def finish(self, muzzle):
        objects = []
        for name, shapes in self.parts.items():
            bpy.ops.object.select_all(action="DESELECT")
            for shape in shapes:
                shape.select_set(True)
            bpy.context.view_layer.objects.active = shapes[0]
            if len(shapes) > 1:
                bpy.ops.object.join()
            obj = bpy.context.view_layer.objects.active
            obj.name = obj.data.name = name
            # Rounded-edge shading without extra geometry.
            obj.modifiers.new("Weighted", "WEIGHTED_NORMAL").keep_sharp = True
            objects.append(obj)
        tip = bpy.data.objects.new("Muzzle", None)
        tip.location = Vector(muzzle)
        bpy.context.scene.collection.objects.link(tip)
        return objects, tip


def reflex_sight(b, y, z, rail_top):
    """Open frame sight. Its window is centred on the sight line (z = 0).

    A part of its own: the app takes it off when the player mounts another sight."""
    b.box("Sight", y - 0.026, y + 0.030, rail_top, rail_top + 0.012, 0.030, "polymer")
    b.pin("Sight", y + 0.015, rail_top + 0.006, 0.036, 0.0045, "brushed")
    b.pin("Sight", y - 0.014, rail_top + 0.006, 0.036, 0.0045, "brushed")
    for side in (-1, 1):
        b.prism("Sight", [(y - 0.012, rail_top + 0.010), (y + 0.022, rail_top + 0.010), (y + 0.026, z + 0.019),
                         (y + 0.004, z + 0.019)], 0.0032, "steel", x=side * 0.0165)
    b.box("Sight", y + 0.002, y + 0.027, z + 0.0165, z + 0.0205, 0.036, "steel")
    b.box("Sight", y - 0.020, y - 0.012, rail_top + 0.012, rail_top + 0.015, 0.010, "rubber")


def ejection_port(b, y0, y1, z0, z1, x, part="Body"):
    """Dark opening on the right with the edge of a cartridge showing. Decoration only."""
    b.box(part, y0 - 0.003, y1 + 0.003, z0 - 0.003, z1 + 0.003, 0.002, "steel", x=x, bevel=0.0007)
    b.box(part, y0, y1, z0, z1, 0.0032, "rubber", x=x, bevel=0.0003)
    middle = (z0 + z1) / 2
    b.box(part, y0 + 0.004, y1 - 0.012, middle - 0.002, middle + 0.0022, 0.0040, "brass", x=x, bevel=0.0008)
    b.box(part, y1 - 0.011, y1 - 0.002, middle - 0.003, middle + 0.0032, 0.0040, "brushed", x=x, bevel=0.0006)


def lever(b, y, z, width):
    """Selector on both sides."""
    b.pin("Body", y, z, width, 0.0048, "steel")
    for side in (-1, 1):
        b.prism("Body", [(y - 0.002, z - 0.003), (y + 0.015, z - 0.0015), (y + 0.015, z + 0.0015), (y - 0.002, z + 0.003)], 0.0024,
                "brushed", x=side * width / 2, bevel=0.0006)


def grip(b, y, z, height, lean, width=0.030, depth=0.044, surface="polymer"):
    """Raked pistol grip with a rubber wrap."""
    b.prism("Body", [(y, z), (y - depth, z), (y - depth - lean, z - height), (y - lean, z - height)], width, surface,
            bevel=0.006)
    b.prism("Body", [(y - 0.006 - lean * 0.18, z - height * 0.2), (y - depth + 0.005 - lean * 0.18, z - height * 0.2),
                     (y - depth + 0.004 - lean * 0.88, z - height * 0.9), (y - 0.006 - lean * 0.88, z - height * 0.9)],
            width + 0.004, "rubber", bevel=0.003)
    for i in range(6):
        t = 0.28 + i * 0.1
        cy, cz = y - lean * t, z - height * t
        b.box("Body", cy - depth + 0.010, cy - 0.012, cz - 0.002, cz + 0.002, width + 0.0065, "rubber", bevel=0.0008)


def trigger_guard(b, y0, y1, z, drop=0.030):
    b.box("Body", y0, y1, z - drop, z - drop + 0.004, 0.012, "polymer")
    b.prism("Body", [(y1 - 0.004, z), (y1, z), (y1 + 0.001, z - drop), (y1 - 0.004, z - drop)], 0.012, "polymer")
    b.prism("Body", [(y0 + 0.022, z), (y0 + 0.028, z), (y0 + 0.021, z - 0.020), (y0 + 0.017, z - 0.019)], 0.007, "brushed",
            bevel=0.001)


# ---------------------------------------------------------------- designs

def build_vx4(b):
    top = -0.036
    b.prism("Body", [(-0.115, top - 0.046), (0.130, top - 0.046), (0.150, top - 0.032), (0.150, top - 0.006),
                     (0.135, top), (-0.100, top), (-0.115, top - 0.012)], 0.040, "steel", taper=0.78, bevel=0.0022)
    b.prism("Body", [(-0.075, top - 0.084), (0.055, top - 0.084), (0.095, top - 0.066), (0.110, top - 0.046),
                     (-0.095, top - 0.046)], 0.036, "polymer", bevel=0.0025)
    for side in (-1, 1):
        b.prism("Body", [(-0.090, top - 0.040), (0.020, top - 0.040), (0.036, top - 0.028), (0.036, top - 0.016),
                         (-0.090, top - 0.016)], 0.003, "panel", x=side * 0.0185)
    for y in (-0.082, 0.046, 0.090):
        b.pin("Body", y, top - 0.056, 0.0385, 0.0042, "brushed")
    b.rail("Body", -0.095, 0.340, top + 0.001)
    ejection_port(b, 0.050, 0.100, top - 0.031, top - 0.017, 0.0178)
    lever(b, -0.040, top - 0.054, 0.041)
    b.box("Body", -0.122, -0.108, top - 0.012, top - 0.004, 0.044, "steel", bevel=0.002)
    # Hexagonal handguard with slanted vents.
    b.prism("Body", [(0.150, top - 0.050), (0.330, top - 0.044), (0.345, top - 0.034), (0.345, top - 0.004), (0.150, top)],
            0.041, "sand", taper=0.62, bevel=0.003)
    b.box("Body", 0.146, 0.153, top - 0.051, top + 0.0005, 0.042, "steel", bevel=0.0015)
    b.ribs("Body", 0.172, 0.300, top - 0.036, top - 0.012, 0.0435, 7, "rubber", lean=0.010, thickness=0.009)
    b.box("Body", 0.160, 0.335, top - 0.054, top - 0.046, 0.022, "polymer")
    b.ribs("Body", 0.168, 0.322, top - 0.058, top - 0.053, 0.020, 14, "polymer", thickness=0.0055)
    b.tube("Body", 0.330, 0.400, top - 0.024, 0.0090, "steel")
    b.tube("Body", 0.392, 0.452, top - 0.024, 0.0138, "steel", bore=0.0080)
    for y in (0.402, 0.416, 0.430):
        b.tube("Body", y, y + 0.006, top - 0.024, 0.0149, "brushed")
    b.tube("Body", 0.350, 0.362, top - 0.024, 0.0125, "steel")
    # Stock, kept short: most of it is behind the camera.
    b.tube("Body", -0.200, -0.110, top - 0.024, 0.0130, "steel")
    b.prism("Body", [(-0.260, top - 0.098), (-0.238, top - 0.098), (-0.160, top - 0.046), (-0.150, top - 0.010),
                     (-0.260, top - 0.004)], 0.032, "sand", bevel=0.004)
    b.box("Body", -0.270, -0.258, top - 0.102, top, 0.034, "rubber", bevel=0.003)
    grip(b, -0.052, top - 0.080, 0.092, 0.030, surface="sand")
    trigger_guard(b, -0.052, 0.008, top - 0.082)
    reflex_sight(b, 0.030, 0.0, top + 0.004)
    # Folded front sight, well below the sight line.
    b.box("Body", 0.292, 0.318, top + 0.004, top + 0.010, 0.018, "steel")
    b.box("Body", 0.296, 0.306, top + 0.010, top + 0.018, 0.005, "steel")
    b.prism("Magazine", [(0.016, top - 0.076), (0.066, top - 0.076), (0.080, top - 0.150), (0.098, top - 0.200),
                         (0.048, top - 0.212), (0.028, top - 0.150)], 0.025, "steel", bevel=0.0025)
    b.ribs("Magazine", 0.050, 0.074, top - 0.180, top - 0.105, 0.0268, 3, "rubber", lean=-0.018)
    b.prism("Magazine", [(0.046, top - 0.205), (0.099, top - 0.193), (0.102, top - 0.204), (0.047, top - 0.219)], 0.029, "rubber")
    # Pressed grooves along the curve.
    for y in (0.030, 0.056):
        b.prism("Magazine", [(y, top - 0.092), (y + 0.005, top - 0.092), (y + 0.017, top - 0.150), (y + 0.034, top - 0.194),
                             (y + 0.029, top - 0.195), (y + 0.012, top - 0.150)], 0.0262, "brushed", bevel=0.0005)
    b.box("Bolt", 0.040, 0.058, top - 0.028, top - 0.018, 0.058, "brushed", bevel=0.002)
    b.box("Bolt", 0.044, 0.056, top - 0.030, top - 0.016, 0.064, "rubber", bevel=0.002)
    return (0, 0.452, top - 0.024)


def build_k9(b):
    top = -0.034
    # One continuous wedge shell with the magazine inside the grip.
    b.prism("Body", [(-0.110, top - 0.050), (0.120, top - 0.058), (0.185, top - 0.040), (0.190, top - 0.010), (0.160, top),
                     (-0.095, top), (-0.110, top - 0.016)], 0.044, "panel", taper=0.7, bevel=0.004)
    b.prism("Body", [(-0.100, top - 0.018), (0.176, top - 0.018), (0.176, top - 0.008), (-0.100, top - 0.008)], 0.041, "steel")
    for side in (-1, 1):
        for i in range(5):
            y = 0.070 + i * 0.020
            b.prism("Body", [(y, top - 0.046), (y + 0.010, top - 0.046), (y + 0.018, top - 0.024), (y + 0.008, top - 0.024)],
                    0.002, "rubber", x=side * 0.0195, bevel=0.0006)
        b.prism("Body", [(-0.086, top - 0.044), (-0.020, top - 0.046), (-0.010, top - 0.034), (-0.086, top - 0.032)], 0.002,
                "polymer", x=side * 0.0195, bevel=0.0005)
    ejection_port(b, 0.006, 0.044, top - 0.036, top - 0.023, 0.0186)
    lever(b, -0.006, top - 0.043, 0.046)
    b.rail("Body", -0.080, 0.150, top + 0.001)
    b.tube("Body", 0.180, 0.232, top - 0.024, 0.0170, "steel", bore=0.0095)
    for a in range(4):
        b.tube("Body", 0.192 + a * 0.009, 0.196 + a * 0.009, top - 0.024, 0.0180, "brushed")
    # Handguard with a raked foregrip and a small light housing.
    b.prism("Body", [(0.062, top - 0.052), (0.172, top - 0.048), (0.178, top - 0.056), (0.170, top - 0.070), (0.062, top - 0.074)],
            0.034, "polymer", bevel=0.004)
    b.ribs("Body", 0.082, 0.158, top - 0.068, top - 0.056, 0.0355, 6, "rubber", lean=0.004, thickness=0.006)
    b.prism("Body", [(0.084, top - 0.070), (0.118, top - 0.070), (0.108, top - 0.132), (0.080, top - 0.132)], 0.028, "polymer",
            bevel=0.006)
    b.ribs("Body", 0.080, 0.080, top - 0.128, top - 0.080, 0.030, 1, "rubber", lean=0.006, thickness=0.024)
    b.tube("Body", 0.150, 0.196, top - 0.060, 0.0095, "steel", bore=0.0080)
    grip(b, -0.020, top - 0.048, 0.088, 0.018, width=0.033, depth=0.050)
    trigger_guard(b, -0.020, 0.040, top - 0.052)
    # Folding wire stock.
    for side in (-1, 1):
        b.tube("Body", -0.225, -0.100, top - 0.020, 0.0038, "steel", x=side * 0.0175, sides=16)
    b.box("Body", -0.236, -0.222, top - 0.070, top - 0.008, 0.043, "rubber", bevel=0.003)
    # Open sight: a closed tube would hide the target while aiming.
    reflex_sight(b, 0.0, 0.0, top + 0.004)
    b.prism("Magazine", [(-0.030, top - 0.126), (-0.066, top - 0.126), (-0.084, top - 0.190), (-0.048, top - 0.190)], 0.024,
            "steel", bevel=0.002)
    b.prism("Magazine", [(-0.044, top - 0.186), (-0.088, top - 0.186), (-0.091, top - 0.198), (-0.046, top - 0.198)], 0.032, "rubber")
    b.box("Bolt", 0.052, 0.070, top - 0.016, top - 0.008, 0.056, "brushed", bevel=0.002)
    return (0, 0.232, top - 0.024)


def build_raptor(b):
    top = -0.052
    b.prism("Body", [(-0.130, top - 0.040), (0.170, top - 0.040), (0.190, top - 0.024), (0.180, top - 0.004), (0.160, top),
                     (-0.120, top), (-0.130, top - 0.010)], 0.038, "steel", taper=0.7, bevel=0.0025)
    # Chassis flows into a skeletal stock.
    b.prism("Body", [(-0.140, top - 0.070), (0.090, top - 0.072), (0.330, top - 0.054), (0.345, top - 0.030),
                     (-0.140, top - 0.032)], 0.040, "olive", bevel=0.004)
    ejection_port(b, -0.028, 0.040, top - 0.027, top - 0.012, 0.0166)
    lever(b, -0.092, top - 0.050, 0.043)
    b.ribs("Body", 0.180, 0.300, top - 0.052, top - 0.036, 0.0425, 5, "rubber", lean=0.012, thickness=0.012)
    b.prism("Body", [(-0.300, top - 0.018), (-0.130, top - 0.014), (-0.130, top - 0.034), (-0.300, top - 0.040)], 0.030, "olive",
            bevel=0.004)
    b.prism("Body", [(-0.300, top - 0.108), (-0.280, top - 0.112), (-0.130, top - 0.070), (-0.130, top - 0.054),
                     (-0.300, top - 0.092)], 0.026, "olive", bevel=0.003)
    b.box("Body", -0.312, -0.298, top - 0.116, top - 0.010, 0.034, "rubber", bevel=0.003)
    b.prism("Body", [(-0.250, top - 0.018), (-0.150, top - 0.014), (-0.160, top + 0.006), (-0.240, top + 0.004)], 0.030, "rubber",
            bevel=0.005)
    # Long fluted barrel and wide brake.
    b.tube("Body", 0.180, 0.560, top - 0.020, 0.0115, "steel", radius_end=0.0095)
    for i in range(6):
        b.tube("Body", 0.360 + i * 0.026, 0.374 + i * 0.026, top - 0.020, 0.0122, "brushed")
    b.prism("Body", [(0.556, top - 0.034), (0.618, top - 0.032), (0.618, top - 0.008), (0.556, top - 0.006)], 0.036, "steel",
            bevel=0.004)
    for y in (0.568, 0.584, 0.600):
        b.prism("Body", [(y, top - 0.030), (y + 0.007, top - 0.030), (y + 0.010, top - 0.010), (y + 0.003, top - 0.010)], 0.0368,
                "rubber", bevel=0.0005)
    b.tube("Body", 0.612, 0.6195, top - 0.020, 0.0098, "rubber", bore=0.0085)
    b.rail("Body", -0.100, 0.150, top + 0.001)
    # Large optic with a hollow eyepiece, see optic().
    b.ring("Body", -0.106, -0.062, 0, 0.0208, 0.0172, "rubber")
    b.tube("Optic", -0.100, -0.097, 0, 0.0170, "glass")
    b.tube("Optic", -0.092, 0.120, 0, 0.0150, "polymer")
    b.tube("Optic", 0.110, 0.150, 0, 0.0150, "polymer", radius_end=0.0235)
    b.tube("Optic", 0.150, 0.196, 0, 0.0235, "polymer", bore=0.0210)
    b.tube("Optic", 0.166, 0.170, 0, 0.0212, "glass")
    b.tube("Optic", 0.186, 0.192, 0, 0.0243, "rubber")
    b.box("Optic", 0.018, 0.042, 0.014, 0.026, 0.016, "brushed", bevel=0.003)
    b.box("Optic", 0.022, 0.038, -0.008, 0.008, 0.046, "brushed", bevel=0.003)
    for y in (-0.040, 0.078):
        b.box("Body", y, y + 0.018, top + 0.002, -0.020, 0.024, "steel")
        b.box("Optic", y, y + 0.018, -0.020, -0.010, 0.024, "steel")
        b.tube("Optic", y, y + 0.018, 0, 0.0172, "steel")
    grip(b, -0.070, top - 0.064, 0.090, 0.016)
    trigger_guard(b, -0.070, -0.008, top - 0.070)
    # Folded bipod under the fore-end.
    b.box("Body", 0.292, 0.322, top - 0.066, top - 0.052, 0.030, "steel", bevel=0.002)
    for side in (-1, 1):
        b.tube("Body", 0.110, 0.306, top - 0.070, 0.0052, "steel", x=side * 0.0135, sides=16)
        b.tube("Body", 0.098, 0.124, top - 0.070, 0.0068, "rubber", x=side * 0.0135, sides=16)
    b.prism("Magazine", [(0.012, top - 0.066), (0.082, top - 0.066), (0.080, top - 0.116), (0.014, top - 0.120)], 0.026, "steel",
            bevel=0.0025)
    b.prism("Magazine", [(0.008, top - 0.114), (0.086, top - 0.110), (0.086, top - 0.122), (0.008, top - 0.127)], 0.030, "rubber")
    b.box("Bolt", -0.052, -0.040, top - 0.024, top - 0.012, 0.070, "brushed", bevel=0.003)
    b.tube("Bolt", -0.055, -0.037, top - 0.018, 0.0085, "rubber", x=0.039, bevel=0.003)
    return (0, 0.619, top - 0.020)


def build_p12(b):
    top = -0.014
    b.prism("Body", [(-0.082, top - 0.052), (0.118, top - 0.052), (0.126, top - 0.044), (0.126, top - 0.030), (-0.082, top - 0.030)],
            0.029, "sand", bevel=0.002)
    b.box("Body", 0.054, 0.120, top - 0.056, top - 0.050, 0.020, "sand")
    b.ribs("Body", 0.060, 0.112, top - 0.060, top - 0.055, 0.019, 5, "sand", thickness=0.0055)
    b.tube("Body", 0.110, 0.137, top - 0.019, 0.0088, "brushed", bore=0.0066)
    grip(b, -0.028, top - 0.048, 0.096, 0.026, width=0.030, depth=0.050, surface="sand")
    trigger_guard(b, -0.028, 0.040, top - 0.050, drop=0.032)
    b.pin("Body", 0.030, top - 0.042, 0.031, 0.0035, "brushed")
    b.pin("Body", -0.052, top - 0.042, 0.031, 0.0035, "brushed")
    # The slide is the moving part on the sidearm.
    b.prism("Bolt", [(-0.088, top - 0.031), (0.122, top - 0.031), (0.130, top - 0.022), (0.126, top - 0.002), (0.120, top), (-0.082, top),
                     (-0.088, top - 0.008)], 0.028, "steel", taper=0.74, bevel=0.0018)
    b.ribs("Bolt", -0.076, -0.042, top - 0.027, top - 0.004, 0.0275, 6, "rubber", lean=0.005, thickness=0.0032)
    b.ribs("Bolt", 0.086, 0.106, top - 0.027, top - 0.006, 0.0272, 4, "rubber", lean=0.005, thickness=0.0032)
    ejection_port(b, 0.012, 0.046, top - 0.018, top - 0.006, 0.0114, part="Bolt")
    b.box("Body", -0.010, 0.012, top - 0.036, top - 0.032, 0.0310, "steel", bevel=0.0006)
    b.box("Bolt", -0.092, -0.087, top - 0.022, top - 0.008, 0.009, "steel", bevel=0.001)
    for x in (-0.0065, 0.0065):
        b.box("Bolt", -0.078, -0.070, top - 0.001, 0.000, 0.0058, "steel", x=x, bevel=0.0006)
        b.box("Bolt", -0.0788, -0.0778, -0.0062, -0.0036, 0.0024, "dot", x=x, bevel=0.0)
    b.box("Bolt", 0.110, 0.116, top - 0.001, 0.0, 0.0096, "steel", bevel=0.0005)
    b.box("Bolt", 0.1093, 0.1102, -0.0066, -0.0022, 0.0044, "amber", bevel=0.0)
    b.prism("Magazine", [(-0.040, top - 0.132), (-0.080, top - 0.132), (-0.084, top - 0.148), (-0.038, top - 0.146)], 0.032, "rubber",
            bevel=0.002)
    b.prism("Magazine", [(-0.036, top - 0.070), (-0.066, top - 0.070), (-0.078, top - 0.140), (-0.048, top - 0.140)], 0.021, "steel")
    return (0, 0.137, top - 0.019)


def optic(b, y0, y1, z, rail_top, radius=0.0135, front=0.0190):
    """Tube sight on two rings, centred on the sight line.

    The eyepiece is a hollow ring of the body. Everything in front of it is the part "Optic", which the app
    hides while the player looks through the ring."""
    b.ring("Body", y0, y0 + 0.032, z, radius + 0.0042, radius + 0.0012, "rubber")
    b.tube("Optic", y0 + 0.004, y0 + 0.007, z, radius + 0.0011, "glass")
    b.tube("Optic", y0 + 0.012, y1 - 0.040, z, radius, "polymer")
    b.tube("Optic", y1 - 0.050, y1 - 0.024, z, radius, "polymer", radius_end=front)
    b.tube("Optic", y1 - 0.024, y1, z, front, "polymer", bore=front - 0.0024)
    b.tube("Optic", y1 - 0.016, y1 - 0.013, z, front - 0.0022, "glass")
    middle = (y0 + y1) / 2
    b.box("Optic", middle - 0.010, middle + 0.010, z + radius - 0.002, z + radius + 0.009, 0.014, "brushed", bevel=0.003)
    for y in (y0 + 0.036, y1 - 0.066):
        b.box("Body", y, y + 0.015, rail_top + 0.002, z - radius - 0.004, 0.022, "steel")
        b.box("Optic", y, y + 0.015, z - radius - 0.004, z - radius + 0.004, 0.022, "steel")
        b.tube("Optic", y, y + 0.015, z, radius + 0.0022, "steel")


def build_triad(b):
    # Compact burst rifle: the magazine sits behind the grip.
    top = -0.036
    b.prism("Body", [(-0.235, top - 0.092), (-0.150, top - 0.080), (-0.050, top - 0.066), (0.120, top - 0.058), (0.170, top - 0.040),
                     (0.170, top - 0.008), (0.150, top), (-0.215, top), (-0.235, top - 0.014)], 0.044, "olive", taper=0.66, bevel=0.004)
    b.box("Body", -0.247, -0.233, top - 0.096, top - 0.004, 0.040, "rubber", bevel=0.004)
    for side in (-1, 1):
        b.prism("Body", [(-0.200, top - 0.060), (-0.120, top - 0.052), (-0.106, top - 0.030), (-0.200, top - 0.030)], 0.003, "polymer",
                x=side * 0.0205)
        for i in range(4):
            y = 0.052 + i * 0.024
            b.prism("Body", [(y, top - 0.044), (y + 0.013, top - 0.044), (y + 0.021, top - 0.022), (y + 0.008, top - 0.022)], 0.0025,
                    "rubber", x=side * 0.0195, bevel=0.0006)
    b.rail("Body", -0.120, 0.160, top + 0.001)
    ejection_port(b, -0.108, -0.066, top - 0.026, top - 0.013, 0.0182)
    lever(b, -0.030, top - 0.050, 0.044)
    # Angled fore-end with a hand stop.
    b.prism("Body", [(0.060, top - 0.058), (0.160, top - 0.050), (0.166, top - 0.064), (0.150, top - 0.080), (0.070, top - 0.076)], 0.034,
            "polymer", bevel=0.004)
    b.ribs("Body", 0.078, 0.140, top - 0.074, top - 0.062, 0.0355, 5, "rubber", lean=0.004, thickness=0.007)
    b.tube("Body", 0.165, 0.250, top - 0.024, 0.0095, "steel")
    b.tube("Body", 0.236, 0.300, top - 0.024, 0.0145, "steel", bore=0.0085)
    for y in (0.250, 0.264, 0.278):
        b.prism("Body", [(y, top - 0.036), (y + 0.006, top - 0.036), (y + 0.010, top - 0.012), (y + 0.004, top - 0.012)], 0.0300, "rubber",
                bevel=0.0005)
    grip(b, 0.004, top - 0.060, 0.086, 0.022)
    trigger_guard(b, 0.004, 0.058, top - 0.060)
    reflex_sight(b, 0.010, 0.0, top + 0.004)
    b.prism("Magazine", [(-0.150, top - 0.074), (-0.098, top - 0.068), (-0.092, top - 0.140), (-0.082, top - 0.186), (-0.134, top - 0.194),
                         (-0.145, top - 0.140)], 0.025, "steel", bevel=0.0025)
    b.ribs("Magazine", -0.132, -0.104, top - 0.170, top - 0.100, 0.0268, 3, "rubber", lean=-0.010)
    b.prism("Magazine", [(-0.138, top - 0.186), (-0.080, top - 0.178), (-0.078, top - 0.190), (-0.137, top - 0.200)], 0.030, "rubber")
    b.box("Bolt", 0.020, 0.040, top - 0.018, top - 0.009, 0.056, "brushed", bevel=0.002)
    return (0, 0.300, top - 0.024)


def build_breach(b):
    # Heavy short-range shotgun with a box magazine and a ribbed sliding fore-end.
    top = -0.038
    b.prism("Body", [(-0.120, top - 0.054), (0.120, top - 0.054), (0.140, top - 0.038), (0.140, top - 0.006), (0.126, top), (-0.100, top),
                     (-0.120, top - 0.016)], 0.046, "steel", taper=0.8, bevel=0.003)
    for side in (-1, 1):
        b.prism("Body", [(-0.095, top - 0.046), (0.010, top - 0.046), (0.022, top - 0.030), (-0.095, top - 0.030)], 0.003, "panel",
                x=side * 0.0220)
        for i in range(4):
            b.tube("Body", -0.070 + i * 0.026, -0.052 + i * 0.026, top - 0.014, 0.0050, "brass", x=side * 0.0240, sides=18)
            b.tube("Body", -0.052 + i * 0.026, -0.048 + i * 0.026, top - 0.014, 0.0051, "rubber", x=side * 0.0240, sides=18)
    ejection_port(b, 0.040, 0.100, top - 0.034, top - 0.016, 0.0216)
    lever(b, -0.030, top - 0.050, 0.047)
    b.rail("Body", -0.080, 0.130, top + 0.001)
    b.tube("Body", 0.130, 0.400, top - 0.018, 0.0135, "steel", bore=0.0105)
    b.tube("Body", 0.130, 0.360, top - 0.047, 0.0120, "steel")
    b.tube("Body", 0.352, 0.372, top - 0.047, 0.0135, "brushed")
    b.box("Body", 0.340, 0.356, top - 0.052, top - 0.010, 0.018, "steel", bevel=0.002)
    for i in range(9):
        b.box("Body", 0.150 + i * 0.021, 0.163 + i * 0.021, top - 0.005, top - 0.001, 0.012, "steel", bevel=0.0006)
    b.prism("Body", [(0.170, top - 0.070), (0.300, top - 0.066), (0.312, top - 0.052), (0.306, top - 0.030), (0.170, top - 0.030)], 0.040,
            "sand", bevel=0.005)
    b.ribs("Body", 0.184, 0.290, top - 0.064, top - 0.034, 0.0425, 9, "rubber", lean=0.003, thickness=0.006)
    b.prism("Body", [(-0.270, top - 0.110), (-0.250, top - 0.112), (-0.120, top - 0.056), (-0.110, top - 0.008), (-0.270, top - 0.018)], 0.034,
            "sand", bevel=0.005)
    b.box("Body", -0.284, -0.268, top - 0.114, top - 0.014, 0.036, "rubber", bevel=0.004)
    grip(b, -0.056, top - 0.050, 0.094, 0.030, width=0.033, surface="sand")
    trigger_guard(b, -0.056, 0.006, top - 0.054)
    reflex_sight(b, 0.010, 0.0, top + 0.004)
    b.prism("Magazine", [(0.034, top - 0.050), (0.112, top - 0.050), (0.116, top - 0.150), (0.038, top - 0.156)], 0.032, "polymer", bevel=0.003)
    b.ribs("Magazine", 0.046, 0.094, top - 0.140, top - 0.070, 0.0338, 4, "rubber", thickness=0.006)
    b.prism("Magazine", [(0.030, top - 0.148), (0.121, top - 0.142), (0.121, top - 0.156), (0.030, top - 0.163)], 0.037, "rubber")
    b.box("Bolt", 0.060, 0.080, top - 0.030, top - 0.020, 0.064, "brushed", bevel=0.002)
    b.box("Bolt", 0.064, 0.077, top - 0.032, top - 0.018, 0.070, "rubber", bevel=0.002)
    return (0, 0.400, top - 0.018)


def build_atlas(b):
    # Support weapon: deep receiver, shrouded barrel and a large ammunition box.
    top = -0.040
    b.prism("Body", [(-0.140, top - 0.070), (0.150, top - 0.070), (0.170, top - 0.050), (0.170, top - 0.006), (0.156, top), (-0.120, top),
                     (-0.140, top - 0.020)], 0.050, "steel", taper=0.78, bevel=0.003)
    b.prism("Body", [(-0.100, top + 0.001), (0.060, top + 0.001), (0.078, top - 0.010), (-0.112, top - 0.010)], 0.044, "panel", bevel=0.002)
    for side in (-1, 1):
        b.prism("Body", [(-0.110, top - 0.060), (0.030, top - 0.060), (0.046, top - 0.036), (-0.110, top - 0.036)], 0.003, "panel",
                x=side * 0.0245)
        for y in (-0.096, 0.020):
            b.pin("Body", y, top - 0.048, 0.054, 0.0036, "brushed")
    ejection_port(b, 0.060, 0.116, top - 0.036, top - 0.020, 0.0226)
    lever(b, -0.050, top - 0.064, 0.051)
    b.rail("Body", -0.080, 0.300, top + 0.003)
    b.prism("Body", [(0.170, top - 0.058), (0.330, top - 0.052), (0.345, top - 0.040), (0.345, top - 0.004), (0.170, top - 0.001)], 0.046, "olive",
            taper=0.7, bevel=0.003)
    b.ribs("Body", 0.188, 0.312, top - 0.044, top - 0.014, 0.0480, 6, "rubber", lean=0.012, thickness=0.011)
    b.tube("Body", 0.340, 0.520, top - 0.026, 0.0130, "steel", radius_end=0.0115)
    for i in range(7):
        b.tube("Body", 0.356 + i * 0.017, 0.364 + i * 0.017, top - 0.026, 0.0150, "brushed")
    b.tube("Body", 0.505, 0.566, top - 0.026, 0.0165, "steel", radius_end=0.0195, bore=0.0120)
    # Folded legs and a side handle.
    for side in (-1, 1):
        b.tube("Body", 0.190, 0.350, top - 0.066, 0.0055, "steel", x=side * 0.0165, sides=16)
        b.tube("Body", 0.178, 0.204, top - 0.066, 0.0072, "rubber", x=side * 0.0165, sides=16)
    b.box("Body", 0.330, 0.352, top - 0.072, top - 0.046, 0.044, "steel", bevel=0.002)
    b.prism("Body", [(-0.300, top - 0.112), (-0.280, top - 0.114), (-0.140, top - 0.068), (-0.130, top - 0.010), (-0.300, top - 0.012)], 0.036,
            "olive", bevel=0.005)
    b.box("Body", -0.315, -0.298, top - 0.118, top - 0.008, 0.038, "rubber", bevel=0.004)
    grip(b, -0.066, top - 0.066, 0.092, 0.026, width=0.032, surface="olive")
    trigger_guard(b, -0.066, -0.006, top - 0.070)
    reflex_sight(b, 0.020, 0.0, top + 0.006)
    b.prism("Magazine", [(0.012, top - 0.068), (0.120, top - 0.068), (0.128, top - 0.084), (0.128, top - 0.172), (0.118, top - 0.182),
                         (0.012, top - 0.182), (0.004, top - 0.172), (0.004, top - 0.084)], 0.066, "olive", bevel=0.005)
    b.box("Magazine", 0.018, 0.114, top - 0.160, top - 0.100, 0.069, "polymer", bevel=0.003)
    b.ribs("Magazine", 0.028, 0.096, top - 0.154, top - 0.106, 0.0705, 5, "rubber", thickness=0.007)
    # The start of a belt, showing that the box is loaded.
    for i in range(5):
        b.tube("Magazine", 0.040, 0.082, top - 0.066 + i * 0.0095, 0.0042, "brass", x=-0.0275 + i * 0.0006, sides=14)
    b.box("Bolt", 0.034, 0.054, top - 0.028, top - 0.018, 0.070, "brushed", bevel=0.002)
    return (0, 0.566, top - 0.026)


def build_lynx(b):
    # Slim marksman rifle with a mid-power sight.
    top = -0.046
    b.prism("Body", [(-0.120, top - 0.044), (0.130, top - 0.044), (0.148, top - 0.030), (0.148, top - 0.005), (0.136, top), (-0.106, top),
                     (-0.120, top - 0.012)], 0.038, "brushed", taper=0.76, bevel=0.0022)
    b.prism("Body", [(-0.080, top - 0.078), (0.050, top - 0.078), (0.088, top - 0.062), (0.104, top - 0.044), (-0.096, top - 0.044)], 0.034,
            "polymer", bevel=0.0025)
    for y in (-0.082, 0.044, 0.088):
        b.pin("Body", y, top - 0.054, 0.0365, 0.0040, "steel")
    ejection_port(b, 0.046, 0.098, top - 0.030, top - 0.016, 0.0172)
    lever(b, -0.042, top - 0.052, 0.039)
    b.rail("Body", -0.095, 0.330, top + 0.001)
    b.prism("Body", [(0.148, top - 0.044), (0.350, top - 0.038), (0.366, top - 0.030), (0.366, top - 0.004), (0.148, top)], 0.036, "sand",
            taper=0.66, bevel=0.003)
    for side in (-1, 1):
        for i in range(5):
            y = 0.168 + i * 0.036
            b.prism("Body", [(y, top - 0.030), (y + 0.022, top - 0.030), (y + 0.028, top - 0.014), (y + 0.006, top - 0.014)], 0.003, "rubber",
                    x=side * 0.0160, bevel=0.0007)
    b.tube("Body", 0.360, 0.500, top - 0.022, 0.0088, "steel")
    b.prism("Body", [(0.492, top - 0.033), (0.544, top - 0.031), (0.544, top - 0.013), (0.492, top - 0.011)], 0.028, "steel", bevel=0.004)
    for y in (0.502, 0.516, 0.530):
        b.prism("Body", [(y, top - 0.030), (y + 0.005, top - 0.030), (y + 0.008, top - 0.014), (y + 0.003, top - 0.014)], 0.0288, "rubber",
                bevel=0.0005)
    b.tube("Body", 0.538, 0.546, top - 0.022, 0.0092, "rubber", bore=0.0078)
    b.tube("Body", -0.180, -0.110, top - 0.022, 0.0125, "steel")
    b.prism("Body", [(-0.275, top - 0.100), (-0.255, top - 0.102), (-0.170, top - 0.052), (-0.140, top - 0.044), (-0.140, top - 0.010),
                     (-0.275, top - 0.006)], 0.030, "sand", bevel=0.004)
    b.prism("Body", [(-0.236, top - 0.008), (-0.160, top - 0.010), (-0.166, top + 0.008), (-0.230, top + 0.008)], 0.028, "rubber", bevel=0.004)
    b.box("Body", -0.288, -0.273, top - 0.106, top - 0.002, 0.033, "rubber", bevel=0.003)
    grip(b, -0.054, top - 0.074, 0.090, 0.026)
    trigger_guard(b, -0.054, 0.006, top - 0.076)
    optic(b, -0.075, 0.130, 0, top + 0.004)
    b.prism("Magazine", [(0.014, top - 0.070), (0.074, top - 0.070), (0.082, top - 0.148), (0.022, top - 0.154)], 0.025, "steel", bevel=0.0025)
    b.ribs("Magazine", 0.030, 0.060, top - 0.138, top - 0.090, 0.0266, 3, "rubber", lean=-0.005, thickness=0.006)
    b.prism("Magazine", [(0.016, top - 0.146), (0.086, top - 0.140), (0.087, top - 0.152), (0.017, top - 0.160)], 0.029, "rubber")
    b.box("Bolt", 0.034, 0.050, top - 0.026, top - 0.016, 0.058, "steel", bevel=0.002)
    return (0, 0.546, top - 0.022)


def build_magnus(b):
    # Oversized sidearm with a slab-sided slide.
    top = -0.016
    b.prism("Body", [(-0.090, top - 0.062), (0.146, top - 0.062), (0.158, top - 0.050), (0.158, top - 0.036), (-0.090, top - 0.036)], 0.034,
            "polymer", bevel=0.0025)
    b.box("Body", 0.066, 0.150, top - 0.068, top - 0.060, 0.024, "polymer")
    b.ribs("Body", 0.074, 0.140, top - 0.073, top - 0.067, 0.022, 6, "polymer", thickness=0.006)
    b.tube("Body", 0.140, 0.176, top - 0.022, 0.0120, "brushed", bore=0.0088)
    grip(b, -0.030, top - 0.058, 0.102, 0.028, width=0.034, depth=0.054)
    trigger_guard(b, -0.030, 0.046, top - 0.060, drop=0.034)
    for y in (0.034, -0.058):
        b.pin("Body", y, top - 0.050, 0.036, 0.0040, "brushed")
    b.box("Body", -0.014, 0.012, top - 0.042, top - 0.037, 0.0360, "steel", bevel=0.0006)
    b.prism("Bolt", [(-0.096, top - 0.037), (0.152, top - 0.037), (0.164, top - 0.026), (0.160, top - 0.003), (0.150, top), (-0.088, top),
                     (-0.096, top - 0.010)], 0.033, "brushed", taper=0.62, bevel=0.0022)
    b.ribs("Bolt", -0.082, -0.044, top - 0.033, top - 0.005, 0.0326, 6, "rubber", lean=0.006, thickness=0.0036)
    for side in (-1, 1):
        for i in range(3):
            y = 0.066 + i * 0.026
            b.prism("Bolt", [(y, top - 0.026), (y + 0.014, top - 0.026), (y + 0.020, top - 0.012), (y + 0.006, top - 0.012)], 0.003, "rubber",
                    x=side * 0.0128, bevel=0.0006)
    ejection_port(b, 0.006, 0.048, top - 0.022, top - 0.008, 0.0128, part="Bolt")
    b.box("Bolt", -0.101, -0.095, top - 0.026, top - 0.008, 0.011, "steel", bevel=0.001)
    for x in (-0.0072, 0.0072):
        b.box("Bolt", -0.084, -0.074, top - 0.001, 0.000, 0.0064, "steel", x=x, bevel=0.0006)
        b.box("Bolt", -0.0848, -0.0838, -0.0066, -0.0038, 0.0026, "dot", x=x, bevel=0.0)
    b.box("Bolt", 0.140, 0.148, top - 0.001, 0.0, 0.0108, "steel", bevel=0.0005)
    b.box("Bolt", 0.1393, 0.1402, -0.0058, -0.0030, 0.0026, "dot", bevel=0.0)
    b.prism("Magazine", [(-0.044, top - 0.148), (-0.090, top - 0.148), (-0.094, top - 0.166), (-0.042, top - 0.164)], 0.037, "rubber", bevel=0.003)
    b.prism("Magazine", [(-0.040, top - 0.080), (-0.074, top - 0.080), (-0.088, top - 0.156), (-0.054, top - 0.156)], 0.024, "steel")
    return (0, 0.176, top - 0.022)


def build_wasp(b):
    # Tiny automatic sidearm with a long magazine and a front grip.
    top = -0.028
    b.prism("Body", [(-0.090, top - 0.048), (0.100, top - 0.050), (0.124, top - 0.036), (0.124, top - 0.006), (0.112, top), (-0.080, top),
                     (-0.090, top - 0.012)], 0.036, "steel", taper=0.74, bevel=0.003)
    for side in (-1, 1):
        b.prism("Body", [(-0.072, top - 0.040), (0.020, top - 0.041), (0.032, top - 0.024), (-0.072, top - 0.022)], 0.0025, "sand",
                x=side * 0.0160)
        for i in range(3):
            y = 0.050 + i * 0.020
            b.prism("Body", [(y, top - 0.036), (y + 0.010, top - 0.036), (y + 0.016, top - 0.018), (y + 0.006, top - 0.018)], 0.0025, "rubber",
                    x=side * 0.0156, bevel=0.0005)
    ejection_port(b, 0.000, 0.034, top - 0.020, top - 0.009, 0.0150)
    lever(b, -0.040, top - 0.040, 0.037)
    b.rail("Body", -0.060, 0.100, top + 0.001)
    b.tube("Body", 0.118, 0.150, top - 0.022, 0.0080, "steel")
    b.tube("Body", 0.140, 0.184, top - 0.022, 0.0128, "steel", bore=0.0072)
    for y in (0.150, 0.160, 0.170):
        b.tube("Body", y, y + 0.004, top - 0.022, 0.0137, "brushed")
    b.prism("Body", [(0.058, top - 0.048), (0.090, top - 0.048), (0.082, top - 0.104), (0.056, top - 0.104)], 0.025, "sand", bevel=0.005)
    b.box("Body", 0.060, 0.082, top - 0.098, top - 0.060, 0.028, "rubber", bevel=0.003)
    grip(b, -0.022, top - 0.044, 0.084, 0.018, width=0.030, depth=0.046, surface="sand")
    trigger_guard(b, -0.022, 0.036, top - 0.048)
    # Folded brace.
    b.box("Body", -0.104, -0.088, top - 0.044, top - 0.004, 0.030, "rubber", bevel=0.003)
    for side in (-1, 1):
        b.tube("Body", -0.096, 0.040, top - 0.046, 0.0032, "steel", x=side * 0.0195, sides=14)
    reflex_sight(b, 0.000, 0.0, top + 0.004)
    b.prism("Magazine", [(-0.030, top - 0.110), (-0.062, top - 0.110), (-0.084, top - 0.214), (-0.052, top - 0.214)], 0.021, "steel", bevel=0.002)
    b.ribs("Magazine", -0.074, -0.056, top - 0.196, top - 0.140, 0.0225, 3, "rubber", lean=0.006, thickness=0.004)
    b.prism("Magazine", [(-0.047, top - 0.208), (-0.088, top - 0.208), (-0.091, top - 0.220), (-0.049, top - 0.220)], 0.028, "rubber")
    b.box("Bolt", 0.020, 0.034, top - 0.012, top - 0.004, 0.048, "brushed", bevel=0.002)
    return (0, 0.184, top - 0.022)


DESIGNS = {"vx4": build_vx4, "k9": build_k9, "raptor": build_raptor, "p12": build_p12, "triad": build_triad, "breach": build_breach,
           "atlas": build_atlas, "lynx": build_lynx, "magnus": build_magnus, "wasp": build_wasp}


# ---------------------------------------------------------------- baking and export

def unwrap(objects):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.003, scale_to_bounds=False)
    bpy.ops.object.mode_set(mode="OBJECT")


def bake(builder, objects, folder):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.render.bake.margin = 4
    images = {}
    for channel in ("color", "roughness", "metallic", "normal"):
        image = bpy.data.images.new(channel, TEXTURE_SIZE, TEXTURE_SIZE)
        image.colorspace_settings.name = "sRGB" if channel == "color" else "Non-Color"
        for surface in builder.surfaces.values():
            surface["target"].image = image
            links = surface["material"].node_tree.links
            if channel == "normal":
                links.new(surface["bsdf"].outputs[0], surface["out"].inputs[0])
            else:
                links.new(surface[channel], surface["emit"].inputs[0])
                links.new(surface["emit"].outputs[0], surface["out"].inputs[0])
        scene.cycles.samples = 12 if channel == "color" else 4
        bpy.ops.object.bake(type="NORMAL" if channel == "normal" else "EMIT")
        image.filepath_raw = os.path.join(folder, f"{channel}.jpg")
        image.file_format = "JPEG"
        scene.render.image_settings.quality = 92
        image.save(quality=92)
        images[channel] = image
    return images


def baked_material(name, images):
    material = bpy.data.materials.new(f"{name}_surface")
    material.use_nodes = True
    nodes, links = material.node_tree.nodes, material.node_tree.links
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    uv = nodes.new("ShaderNodeUVMap")
    uv.uv_map = "UVMap"

    def texture(channel):
        node = nodes.new("ShaderNodeTexImage")
        node.image = images[channel]
        links.new(uv.outputs[0], node.inputs[0])
        return node.outputs["Color"]
    links.new(texture("color"), bsdf.inputs["Base Color"])
    links.new(texture("roughness"), bsdf.inputs["Roughness"])
    links.new(texture("metallic"), bsdf.inputs["Metallic"])
    normal = nodes.new("ShaderNodeNormalMap")
    normal.uv_map = "UVMap"
    links.new(texture("normal"), normal.inputs["Color"])
    links.new(normal.outputs[0], bsdf.inputs["Normal"])
    return material


def render_preview(path, camera_location, look_at, lens):
    scene = bpy.context.scene
    world = bpy.data.worlds.new("w")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.035, 0.04, 0.05, 1)
    scene.world = world
    for location, energy, size, color in (((0.7, 0.3, 0.8), 14, 0.5, (1, 0.9, 0.78)), ((-0.9, 0.1, 0.3), 9, 0.7, (0.6, 0.75, 1)),
                                          ((0.1, -0.6, 0.7), 6, 0.4, (1, 1, 1))):
        light = bpy.data.lights.new("l", "AREA")
        light.energy, light.size, light.color = energy, size, color
        obj = bpy.data.objects.new("l", light)
        obj.location = location
        obj.rotation_euler = (Vector((0, 0.1, -0.05)) - Vector(location)).to_track_quat("-Z", "Y").to_euler()
        scene.collection.objects.link(obj)
    camera = bpy.data.objects.new("c", bpy.data.cameras.new("c"))
    camera.data.lens = lens
    camera.data.clip_start = 0.005
    camera.location = camera_location
    camera.rotation_euler = (Vector(look_at) - Vector(camera_location)).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(camera)
    scene.camera = camera
    scene.render.resolution_x, scene.render.resolution_y = 1100, 560
    scene.cycles.samples = 48
    scene.cycles.use_denoising = False
    scene.view_settings.view_transform = "AgX"
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)


def render_thumbnail(path, objects):
    """Side view on a transparent background, for the weapon lists. Muzzle to the right."""
    scene = bpy.context.scene
    world = bpy.data.worlds.new("w")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.32, 0.35, 0.40, 1)
    scene.world = world
    for location, energy, size in (((1.0, 0.0, 1.0), 26, 0.6), ((0.8, 0.9, -0.2), 10, 0.5), ((0.6, -0.9, 0.3), 10, 0.5)):
        light = bpy.data.objects.new("l", bpy.data.lights.new("l", "AREA"))
        light.data.energy, light.data.size = energy, size
        light.location = location
        light.rotation_euler = (Vector((0, 0.1, -0.06)) - Vector(location)).to_track_quat("-Z", "Y").to_euler()
        scene.collection.objects.link(light)
    corners = [obj.matrix_world @ Vector(c) for obj in objects for c in obj.bound_box]
    ys, zs = [c.y for c in corners], [c.z for c in corners]
    camera = bpy.data.objects.new("c", bpy.data.cameras.new("c"))
    camera.data.type = "ORTHO"
    # A shared minimum scale keeps a pistol smaller than a rifle.
    camera.data.ortho_scale = max(0.62, (max(ys) - min(ys)) * 1.03, (max(zs) - min(zs)) * 2.5 * 1.05)
    camera.location = (2, (min(ys) + max(ys)) / 2, (min(zs) + max(zs)) / 2)
    camera.rotation_euler = (math.pi / 2, 0, math.pi / 2)
    scene.collection.objects.link(camera)
    scene.camera = camera
    scene.render.resolution_x, scene.render.resolution_y = 600, 240
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.cycles.samples = 64
    scene.cycles.use_denoising = False
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)


def generate(name, out, preview, thumbnails):
    reset()
    builder = Builder()
    muzzle = DESIGNS[name](builder)
    objects, tip = builder.finish(muzzle)
    unwrap(objects)
    with tempfile.TemporaryDirectory() as folder:
        images = bake(builder, objects, folder)
        material = baked_material(name, images)
        for obj in objects:
            obj.data.materials.clear()
            obj.data.materials.append(material)
            for polygon in obj.data.polygons:
                polygon.material_index = 0
        root = bpy.data.objects.new(name.upper(), None)
        bpy.context.scene.collection.objects.link(root)
        for obj in (*objects, tip):
            obj.parent = root
        triangles = sum(len(p.vertices) - 2 for o in objects for p in o.data.polygons)
        os.makedirs(out, exist_ok=True)
        path = os.path.abspath(os.path.join(out, f"{name}.usdz"))
        bpy.ops.wm.usd_export(filepath=path, export_textures_mode="NEW", export_materials=True,
                              generate_preview_surface=True, convert_orientation=True,
                              export_global_forward_selection="NEGATIVE_Z", export_global_up_selection="Y",
                              export_animation=False, export_lights=False, export_cameras=False,
                              triangulate_meshes=True, root_prim_path="/" + name.upper())
        print(f"{name}: {triangles} triangles, {os.path.getsize(path) / 1e6:.1f} MB")
        if thumbnails:
            os.makedirs(thumbnails, exist_ok=True)
            render_thumbnail(os.path.abspath(os.path.join(thumbnails, f"thumb_{name}.png")), objects)
        if preview:
            os.makedirs(preview, exist_ok=True)
            render_preview(os.path.join(preview, f"{name}_side.png"), (0.95, 0.35, 0.12), (0, 0.09, -0.075), 38)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default="StrikeAR/Resources/Models")
    parser.add_argument("--only", choices=DESIGNS)
    parser.add_argument("--preview")
    parser.add_argument("--thumbnails", help="folder for the side views in the weapon lists")
    parser.add_argument("--texture-size", type=int, default=TEXTURE_SIZE)
    options = parser.parse_args()
    TEXTURE_SIZE = options.texture_size
    for design in [options.only] if options.only else DESIGNS:
        generate(design, options.out, options.preview, options.thumbnails)
