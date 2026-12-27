"""Builds the raid enemies and exports textured USDZ files with separately movable parts.

    pip install bpy==5.1.2 numpy pillow
    python Scripts/assets/generate_monsters.py --out StrikeAR/Resources/Models [--only drone] [--thumbnails DIR]

Blender axes: +Y is where the enemy looks, +Z is up, the origin is the centre of its body (see
MonsterKind.traits for how high above the floor that is). Every part turns around its own origin.
Parts whose names start with "Glow" are recoloured by the app while an enemy winds up an attack.
Machines and made-up creatures only: nothing that looks like a person, and nothing that bleeds.
"""
import argparse
import math
import os
import sys
import tempfile

import bpy
import bmesh
from mathutils import Matrix, Quaternion, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import generate_weapons as shared

SURFACES = {
    "hull": ((0.125, 0.135, 0.150), 0.42, 0.0, 240, 0.08, (0.42, 0.43, 0.45), 0.8),
    "dark": ((0.030, 0.032, 0.037), 0.40, 1.0, 200, 0.06, (0.32, 0.33, 0.35), 0.8),
    "rust": ((0.30, 0.045, 0.018), 0.50, 0.0, 200, 0.12, (0.30, 0.26, 0.23), 0.9),
    "steel": ((0.20, 0.21, 0.23), 0.30, 1.0, 220, 0.05, (0.55, 0.56, 0.58), 0.7),
    "white": ((0.52, 0.55, 0.57), 0.35, 0.0, 240, 0.05, (0.20, 0.21, 0.22), 0.7),
    "chitin": ((0.040, 0.030, 0.075), 0.26, 0.15, 90, 0.35, (0.16, 0.11, 0.24), 0.8),
    "membrane": ((0.17, 0.045, 0.15), 0.45, 0.0, 70, 0.55, (0.30, 0.10, 0.25), 0.4),
    "bone": ((0.42, 0.37, 0.27), 0.50, 0.0, 120, 0.25, (0.55, 0.50, 0.40), 0.5),
}
MACHINE, CREATURE, CARE = (1.0, 0.22, 0.05), (0.35, 1.0, 0.15), (0.15, 0.85, 1.0)


class Sculptor(shared.Builder):
    """Adds round and organic shapes to the box-and-tube builder of the weapons."""

    def __init__(self):
        shared.SURFACES = SURFACES
        super().__init__()
        self.pivots = {}
        self.glows = {}

    def pivot(self, part, point):
        self.pivots[part] = Vector(point)

    def ball(self, part, center, radii, surface, u=36, v=22, rotation=None):
        radii = (radii,) * 3 if isinstance(radii, (int, float)) else radii
        bm = bmesh.new()
        bmesh.ops.create_uvsphere(bm, u_segments=u, v_segments=v, radius=1)
        matrix = Matrix.Translation(center) @ (rotation.to_matrix().to_4x4() if rotation else Matrix.Identity(4)) @ Matrix.Diagonal((*radii, 1))
        bmesh.ops.transform(bm, matrix=matrix, verts=bm.verts)
        self._add(part, bm, surface, 0)

    def limb(self, part, points, surface, sides=14, bevel=0.0):
        """Tube through points given as (position, radius)."""
        bm = bmesh.new()
        rings = []
        for i, (p, r) in enumerate(points):
            p = Vector(p)
            before, after = Vector(points[max(0, i - 1)][0]), Vector(points[min(len(points) - 1, i + 1)][0])
            turn = Vector((0, 0, 1)).rotation_difference((after - before).normalized())
            rings.append([bm.verts.new(p + turn @ Vector((math.cos(a) * r, math.sin(a) * r, 0)))
                          for a in (2 * math.pi * k / sides for k in range(sides))])
        for a, b in zip(rings, rings[1:]):
            for i in range(sides):
                j = (i + 1) % sides
                bm.faces.new((a[i], a[j], b[j], b[i]))
        bm.faces.new(reversed(rings[0]))
        bm.faces.new(rings[-1])
        self._add(part, bm, surface, bevel, 2)

    def curve(self, part, points, surface, steps=10, sides=14):
        """A smooth limb: Catmull-Rom through the points."""
        result = []
        for i in range(len(points) - 1):
            p = [Vector((*points[max(0, min(len(points) - 1, k))][0], points[max(0, min(len(points) - 1, k))][1])) for k in range(i - 1, i + 3)]
            for s in range(steps):
                t = s / steps
                q = 0.5 * (2 * p[1] + (p[2] - p[0]) * t + (2 * p[0] - 5 * p[1] + 4 * p[2] - p[3]) * t * t + (3 * p[1] - p[0] - 3 * p[2] + p[3]) * t ** 3)
                result.append((q.xyz, max(0.0012, q.w)))
        result.append((Vector(points[-1][0]), points[-1][1]))
        self.limb(part, result, surface, sides)

    def hoop(self, part, center, axis, radius, thickness, surface, start=0.0, end=1.0, width=None, steps=64, bevel=0.002):
        """Flat ring or arc around `axis`; angles in turns."""
        turn = Vector((0, 0, 1)).rotation_difference(Vector(axis).normalized())
        width = width or thickness
        bm = bmesh.new()
        closed = end - start >= 0.999
        n = max(3, int(steps * (end - start)))
        loops = []
        for i in range(n if closed else n + 1):
            a = 2 * math.pi * (start + (end - start) * i / n)
            loops.append([bm.verts.new(Vector(center) + turn @ Vector((math.cos(a) * (radius + dr), math.sin(a) * (radius + dr), dz)))
                          for dr, dz in ((-thickness / 2, -width / 2), (thickness / 2, -width / 2), (thickness / 2, width / 2), (-thickness / 2, width / 2))])
        pairs = zip(loops, loops[1:] + ([loops[0]] if closed else []))
        for a, b in pairs:
            for i in range(4):
                j = (i + 1) % 4
                bm.faces.new((a[i], a[j], b[j], b[i]))
        if not closed:
            bm.faces.new(reversed(loops[0]))
            bm.faces.new(loops[-1])
        self._add(part, bm, surface, bevel, 2)

    def shell(self, part, center, radius, thickness, longitude, latitude, surface, axis=(0, 1, 0), steps=16, bevel=0.003, squash=(1, 1, 1)):
        """Curved armour plate: a patch of a sphere. Angles in degrees around `axis`; latitude 90 is the pole."""
        turn = Vector((0, 0, 1)).rotation_difference(Vector(axis).normalized())
        bm = bmesh.new()

        def point(i, j, r):
            lon = math.radians(longitude[0] + (longitude[1] - longitude[0]) * i / steps)
            lat = math.radians(latitude[0] + (latitude[1] - latitude[0]) * j / steps)
            v = turn @ Vector((math.cos(lat) * math.cos(lon), math.cos(lat) * math.sin(lon), math.sin(lat))) * r
            return Vector(center) + Vector((v.x * squash[0], v.y * squash[1], v.z * squash[2]))
        outer = [[bm.verts.new(point(i, j, radius + thickness)) for j in range(steps + 1)] for i in range(steps + 1)]
        inner = [[bm.verts.new(point(i, j, radius)) for j in range(steps + 1)] for i in range(steps + 1)]
        for i in range(steps):
            for j in range(steps):
                bm.faces.new((outer[i][j], outer[i + 1][j], outer[i + 1][j + 1], outer[i][j + 1]))
                bm.faces.new((inner[i][j], inner[i][j + 1], inner[i + 1][j + 1], inner[i + 1][j]))
        for k in range(steps):
            for a, b, i0, j0, i1, j1 in ((outer, inner, k, 0, k + 1, 0), (inner, outer, k, steps, k + 1, steps),
                                         (inner, outer, 0, k, 0, k + 1), (outer, inner, steps, k, steps, k + 1)):
                bm.faces.new((a[i0][j0], b[i0][j0], b[i1][j1], a[i1][j1]))
        self._add(part, bm, surface, bevel, 2)

    def block(self, part, center, size, surface, rotation=(0, 0, 0), bevel=0.006, taper=1.0):
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=1)
        for v in bm.verts:
            if v.co.z > 0:
                v.co.x *= taper
                v.co.y *= taper
        turn = Matrix.Rotation(math.radians(rotation[2]), 4, "Z") @ Matrix.Rotation(math.radians(rotation[1]), 4, "Y") @ Matrix.Rotation(math.radians(rotation[0]), 4, "X")
        bmesh.ops.transform(bm, matrix=Matrix.Translation(center) @ turn @ Matrix.Diagonal((*size, 1)), verts=bm.verts)
        self._add(part, bm, surface, bevel, 3)

    def glow(self, name, center, radii, color, follows=None, rotation=None):
        """Self-lit ellipsoid, a part of its own. `follows` makes it a child of a moving part."""
        radii = (radii,) * 3 if isinstance(radii, (int, float)) else radii
        bm = bmesh.new()
        bmesh.ops.create_uvsphere(bm, u_segments=24, v_segments=16, radius=1)
        turn = rotation.to_matrix().to_4x4() if rotation else Matrix.Identity(4)
        bmesh.ops.transform(bm, matrix=turn @ Matrix.Diagonal((*radii, 1)), verts=bm.verts)
        mesh = bpy.data.meshes.new(name)
        for face in bm.faces:
            face.smooth = True
        bm.to_mesh(mesh)
        bm.free()
        material = bpy.data.materials.new(name)
        material.use_nodes = True
        bsdf = next(n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        bsdf.inputs["Base Color"].default_value = (*color, 1)
        bsdf.inputs["Emission Color"].default_value = (*color, 1)
        bsdf.inputs["Emission Strength"].default_value = 1.6
        mesh.materials.append(material)
        obj = bpy.data.objects.new(name, mesh)
        obj.location = center
        bpy.context.scene.collection.objects.link(obj)
        self.glows[name] = (obj, follows)

    def finish(self, _=None):
        objects, tip = super().finish((0, 0, 0))
        bpy.data.objects.remove(tip)
        for obj in objects:
            at = self.pivots.get(obj.name, Vector((0, 0, 0)))
            obj.data.transform(Matrix.Translation(-at))
            obj.location = at
        return objects


def around(count, offset=0.0):
    return [2 * math.pi * (i + offset) / count for i in range(count)]


# ---------------------------------------------------------------- machines

def build_drone(b):
    b.ball("Body", (0, 0, 0), 0.086, "dark")
    for lon in ((8, 82), (98, 172), (188, 262), (278, 352)):
        b.shell("Body", (0, 0, 0), 0.090, 0.012, lon, (-52, 38), "hull")
    b.shell("Body", (0, 0, 0), 0.092, 0.012, (0, 360), (-90, -62), "rust")
    b.hoop("Body", (0, 0.082, 0), (0, 1, 0), 0.050, 0.014, "steel", width=0.022)
    b.glow("GlowEye", (0, 0.078, 0), (0.040, 0.026, 0.040), MACHINE)
    b.limb("Body", [((0, 0.0, -0.092), 0.016), ((0, 0.10, -0.096), 0.014), ((0, 0.150, -0.096), 0.010)], "dark", bevel=0.002)
    b.hoop("Body", (0, 0.150, -0.096), (0, 1, 0), 0.011, 0.006, "steel", width=0.014)
    b.limb("Body", [((0.02, -0.05, 0.08), 0.004), ((0.03, -0.09, 0.165), 0.0015)], "steel")
    for i in range(3):
        b.hoop("Ring", (0, 0, 0), (0, 1, 0), 0.158, 0.016, "rust", start=i / 3 + 0.03, end=(i + 1) / 3 - 0.03, width=0.034)
        a = 2 * math.pi * i / 3
        b.block("Ring", (math.cos(a) * 0.158, 0, math.sin(a) * 0.158), (0.030, 0.050, 0.030), "dark", rotation=(0, -math.degrees(a), 0))
    for side, name in ((-1, "FinL"), (1, "FinR")):
        b.pivot(name, (side * 0.095, -0.01, 0.02))
        b.limb(name, [((side * 0.09, -0.01, 0.02), 0.012), ((side * 0.21, -0.03, 0.05), 0.010)], "steel")
        b.limb(name, [((side * 0.215, 0.055, 0.052), 0.020), ((side * 0.215, 0.02, 0.052), 0.030), ((side * 0.215, -0.07, 0.052), 0.026), ((side * 0.215, -0.09, 0.052), 0.018)], "hull", sides=20, bevel=0.002)
        b.block(name, (side * 0.215, -0.03, 0.092), (0.006, 0.09, 0.05), "rust", rotation=(-18, 0, 0), bevel=0.002)
        b.glow(f"GlowJet{name[-1]}", (side * 0.215, -0.090, 0.052), (0.015, 0.010, 0.015), MACHINE, follows=name)


def build_mender(b):
    b.ball("Body", (0, 0, 0), (0.105, 0.105, 0.060), "white")
    b.shell("Body", (0, 0, 0.004), 0.100, 0.014, (0, 360), (22, 90), "white", axis=(0, 0, 1), squash=(1, 1, 0.62))
    b.hoop("Body", (0, 0, 0), (0, 0, 1), 0.108, 0.012, "dark", width=0.018)
    b.glow("GlowEye", (0, 0.098, 0.006), (0.034, 0.018, 0.016), CARE)
    b.glow("GlowCore", (0, 0, -0.050), (0.045, 0.045, 0.028), CARE)
    for i in range(4):
        b.hoop("Ring", (0, 0, 0.012), (0, 0, 1), 0.172, 0.013, "steel", start=i / 4 + 0.02, end=(i + 1) / 4 - 0.02, width=0.022)
    # A plain cross says what it does.
    b.block("Body", (0, -0.02, 0.070), (0.062, 0.018, 0.010), "rust", bevel=0.002)
    b.block("Body", (0, -0.02, 0.070), (0.018, 0.062, 0.010), "rust", bevel=0.002)
    for i, a in enumerate(around(3, 0.25)):
        root = Vector((math.cos(a) * 0.062, math.sin(a) * 0.062, -0.035))
        out = Vector((math.cos(a), math.sin(a), 0))
        name = f"Arm{i}"
        b.pivot(name, root)
        b.curve(name, [(root, 0.012), (root + out * 0.045 + Vector((0, 0, -0.040)), 0.010), (root + out * 0.020 + Vector((0, 0, -0.105)), 0.007), (root - out * 0.022 + Vector((0, 0, -0.140)), 0.002)], "steel", sides=10)
        b.ball(name, root + out * 0.045 + Vector((0, 0, -0.040)), 0.014, "dark", 16, 10)


def build_brute(b):
    # Chest, back and hips; the reactor sits in an open frame at the front.
    b.block("Body", (0, -0.02, 0.13), (0.42, 0.30, 0.34), "hull", bevel=0.030, taper=1.10)
    b.block("Body", (0, -0.03, -0.10), (0.24, 0.20, 0.16), "dark", bevel=0.020)
    b.block("Body", (0, -0.01, -0.20), (0.30, 0.22, 0.10), "rust", bevel=0.018)
    b.block("Body", (0, -0.21, 0.16), (0.30, 0.12, 0.30), "dark", bevel=0.020)
    for x in (-0.08, 0.08):
        b.limb("Body", [((x, -0.25, 0.28), 0.034), ((x, -0.27, 0.40), 0.030), ((x, -0.28, 0.45), 0.036)], "steel", sides=20, bevel=0.004)
    b.limb("Body", [((0, 0.05, 0.16), 0.150), ((0, 0.19, 0.16), 0.140)], "dark", sides=32, bevel=0.008)
    b.hoop("Body", (0, 0.200, 0.16), (0, 1, 0), 0.128, 0.030, "steel", width=0.050, bevel=0.006)
    b.glow("GlowCore", (0, 0.200, 0.16), (0.106, 0.070, 0.106), MACHINE)
    b.pivot("ShutterT", (0, 0.24, 0.31))
    b.block("ShutterT", (0, 0.265, 0.245), (0.25, 0.030, 0.11), "hull", rotation=(-12, 0, 0), bevel=0.010)
    b.pivot("ShutterB", (0, 0.24, 0.01))
    b.block("ShutterB", (0, 0.265, 0.075), (0.25, 0.030, 0.11), "hull", rotation=(12, 0, 0), bevel=0.010)
    b.block("Body", (0, 0.05, 0.355), (0.17, 0.17, 0.11), "dark", bevel=0.020)
    b.block("Body", (0, 0.07, 0.395), (0.19, 0.17, 0.045), "rust", bevel=0.012)
    b.glow("GlowVisor", (0, 0.135, 0.350), (0.062, 0.010, 0.011), MACHINE)
    for side, name in ((-1, "ArmL"), (1, "ArmR")):
        x = side * 0.29
        b.pivot(name, (x, 0, 0.24))
        b.ball(name, (x, 0, 0.24), 0.085, "dark", 24, 16)
        b.shell(name, (x, 0, 0.25), 0.100, 0.022, (0, 360), (10, 90), "rust", axis=(side * 0.7, 0, 0.7))
        b.limb(name, [((x + side * 0.03, 0, 0.20), 0.050), ((x + side * 0.055, 0.02, 0.02), 0.044)], "steel", sides=20, bevel=0.006)
        b.ball(name, (x + side * 0.055, 0.02, 0.01), 0.060, "dark", 24, 16)
        b.limb(name, [((x + side * 0.055, 0.03, 0.0), 0.070), ((x + side * 0.050, 0.15, -0.05), 0.088), ((x + side * 0.045, 0.27, -0.10), 0.078)], "hull", sides=8, bevel=0.012)
        b.limb(name, [((x + side * 0.045, 0.26, -0.095), 0.052), ((x + side * 0.044, 0.33, -0.125), 0.046)], "dark", sides=20, bevel=0.004)
        b.block(name, (x + side * 0.050, 0.13, 0.045), (0.05, 0.16, 0.03), "rust", rotation=(-22, 0, 0), bevel=0.008)
    for side, name in ((-1, "LegL"), (1, "LegR")):
        x = side * 0.135
        b.pivot(name, (x, 0, -0.20))
        b.ball(name, (x, 0, -0.21), 0.072, "dark", 24, 16)
        b.limb(name, [((x, 0, -0.22), 0.070), ((x + side * 0.02, 0.07, -0.42), 0.056)], "steel", sides=8, bevel=0.010)
        b.ball(name, (x + side * 0.02, 0.075, -0.43), 0.062, "dark", 24, 16)
        b.limb(name, [((x + side * 0.02, 0.07, -0.44), 0.066), ((x + side * 0.02, -0.02, -0.64), 0.078)], "hull", sides=8, bevel=0.012)
        b.block(name, (x + side * 0.02, 0.03, -0.685), (0.16, 0.27, 0.07), "rust", bevel=0.016, taper=0.82)


def build_pylon(b):
    b.glow("GlowCore", (0, 0, 0), (0.042, 0.042, 0.105), CARE)
    for a in around(3):
        out = Vector((math.cos(a), math.sin(a), 0))
        b.curve("Body", [(out * 0.012 + Vector((0, 0, -0.175)), 0.004), (out * 0.070 + Vector((0, 0, -0.09)), 0.015), (out * 0.082, 0.018), (out * 0.066 + Vector((0, 0, 0.09)), 0.014), (out * 0.012 + Vector((0, 0, 0.18)), 0.003)], "dark", sides=8)
    b.block("Body", (0, 0, -0.130), (0.060, 0.060, 0.034), "rust", rotation=(0, 0, 30), bevel=0.006)
    b.block("Body", (0, 0, 0.130), (0.060, 0.060, 0.034), "rust", rotation=(0, 0, 30), bevel=0.006)
    for i in range(3):
        b.hoop("Ring", (0, 0, 0), (0, 0, 1), 0.140, 0.012, "steel", start=i / 3 + 0.05, end=(i + 1) / 3 - 0.05, width=0.030)


def build_warden(b):
    b.ball("Body", (0, 0, 0), 0.315, "dark", 56, 36)
    # Rear armour in two staggered rows.
    for i in range(6):
        b.shell("Body", (0, 0, 0), 0.330, 0.030, (i * 60 + 3, i * 60 + 57), (-46, -4), "hull", bevel=0.006)
        b.shell("Body", (0, 0, 0), 0.324, 0.026, (i * 60 + 33, i * 60 + 87), (-84, -50), "rust", bevel=0.006)
    b.hoop("Body", (0, 0.275, 0), (0, 1, 0), 0.205, 0.040, "steel", width=0.070, bevel=0.008)
    b.glow("GlowEye", (0, 0.268, 0), (0.172, 0.135, 0.172), MACHINE)
    b.glow("GlowPupil", (0, 0.372, 0), (0.062, 0.042, 0.062), (1.0, 0.85, 0.55))
    # Petals in front of the eye; they open when it attacks or is exposed.
    for i, a in enumerate(around(6)):
        out = Vector((math.cos(a), 0, math.sin(a)))
        name = f"Plate{i}"
        b.pivot(name, out * 0.262 + Vector((0, 0.225, 0)))
        b.shell(name, (0, 0, 0), 0.352, 0.026, (-math.degrees(a) - 27, -math.degrees(a) + 27), (24, 58), "hull", bevel=0.006)
        b.block(name, out * 0.300 + Vector((0, 0.235, 0)), (0.050, 0.050, 0.030), "dark", rotation=(0, -math.degrees(a), 0), bevel=0.006)
    for i in range(8):
        a = 2 * math.pi * i / 8
        b.hoop("Ring", (0, -0.02, 0), (0, 1, 0), 0.475, 0.042, "dark", start=i / 8 + 0.008, end=(i + 1) / 8 - 0.008, width=0.075, bevel=0.007)
        b.block("Ring", (math.cos(a) * 0.500, -0.02, math.sin(a) * 0.500), (0.085, 0.105, 0.052), "rust", rotation=(0, -math.degrees(a), 0), bevel=0.010, taper=0.75)
        h = a + math.pi / 8
        b.limb("Ring", [((math.cos(h) * 0.495, -0.02, math.sin(h) * 0.495), 0.020), ((math.cos(h) * 0.590, 0.03, math.sin(h) * 0.590), 0.002)], "steel", sides=8)
        b.glow(f"GlowRing{i}", (math.cos(h) * 0.455, 0.018, math.sin(h) * 0.455), (0.020, 0.012, 0.020), MACHINE, follows="Ring")
    for i, x in enumerate((-0.14, 0.0, 0.14)):
        name = f"Tail{i}"
        b.pivot(name, (x, -0.10, -0.29))
        b.curve(name, [((x, -0.10, -0.28), 0.032), ((x * 1.3, -0.16, -0.42), 0.026), ((x * 1.5, -0.10, -0.56), 0.020), ((x * 1.4, -0.02, -0.68), 0.003)], "dark", sides=12)
        b.hoop(name, (x * 1.3, -0.16, -0.42), (0, 0, 1), 0.030, 0.012, "rust", width=0.020)


# ---------------------------------------------------------------- creatures

def leg(b, name, side, hip, reach, knee_height, floor, thickness):
    """Jointed insect leg: up to the knee and down to a point."""
    hip = Vector(hip)
    out = Vector((side, reach.y, 0)).normalized()
    knee = hip + out * reach.x * 0.52 + Vector((0, 0, knee_height))
    foot = hip + out * reach.x
    foot.z = floor
    b.pivot(name, hip)
    b.ball(name, hip, thickness * 1.5, "membrane", 16, 12)
    b.curve(name, [(hip, thickness), (hip.lerp(knee, 0.5) + Vector((0, 0, thickness)), thickness * 1.35), (knee, thickness * 0.8)], "chitin", steps=6, sides=12)
    b.ball(name, knee, thickness * 1.05, "membrane", 16, 12)
    b.curve(name, [(knee, thickness * 0.8), (knee.lerp(foot, 0.35) + out * thickness * 1.2, thickness * 1.1), (foot + Vector((0, 0, 0.0)), 0.0015)], "chitin", steps=7, sides=12)
    b.limb(name, [(knee - out * thickness * 0.2, thickness * 0.5), (knee + Vector((0, 0, thickness * 2.6)) + out * thickness, 0.001)], "bone", sides=8)


def build_crawler(b):
    b.ball("Body", (0, -0.03, 0), (0.085, 0.125, 0.058), "membrane")
    for i, (y, s) in enumerate(((0.045, 0.84), (-0.015, 1.0), (-0.080, 0.94), (-0.135, 0.70))):
        b.shell("Body", (0, y, -0.012), 0.092 * s, 0.012, (0, 360), (28, 90), "chitin", axis=(0, -0.45, 1), squash=(1, 0.80, 0.90))
        b.limb("Body", [((0, y - 0.01, 0.072 * s), 0.010), ((0, y - 0.045, 0.072 * s + 0.045), 0.001)], "bone", sides=8)
    b.ball("Body", (0, 0.105, -0.002), (0.058, 0.060, 0.044), "chitin")
    for side in (-1, 1):
        b.glow(f"GlowEye{'L' if side < 0 else 'R'}", (side * 0.028, 0.148, 0.018), (0.013, 0.012, 0.011), CREATURE)
        b.glow(f"GlowEyeSmall{'L' if side < 0 else 'R'}", (side * 0.046, 0.130, 0.026), 0.007, CREATURE)
        name = "JawL" if side < 0 else "JawR"
        b.pivot(name, (side * 0.032, 0.145, -0.018))
        b.curve(name, [((side * 0.032, 0.140, -0.018), 0.012), ((side * 0.056, 0.180, -0.024), 0.010), ((side * 0.040, 0.222, -0.028), 0.005), ((side * 0.010, 0.238, -0.028), 0.0012)], "bone", steps=6, sides=10)
    b.glow("GlowSac", (0, -0.128, 0.004), (0.042, 0.050, 0.036), CREATURE)
    for i in range(6):
        side = -1 if i < 3 else 1
        row = i % 3
        leg(b, f"Leg{i}", side, (side * 0.070, 0.055 - row * 0.065, -0.004), Vector((0.205 - 0.01 * row, 0.42 - row * 0.42)), 0.085, -0.168, 0.0125)


def build_wisp(b):
    b.glow("GlowCore", (0, 0, 0), 0.050, CREATURE)
    for i, a in enumerate(around(5)):
        out, along = Vector((math.cos(a), 0, math.sin(a))), Vector((-math.sin(a), 0, math.cos(a)))
        name = f"Shard{i}"
        b.pivot(name, out * 0.075)
        b.curve(name, [(out * 0.070 + Vector((0, 0.072, 0)) + along * 0.012, 0.002), (out * 0.086 + Vector((0, 0.022, 0)), 0.017), (out * 0.080 + Vector((0, -0.036, 0)), 0.013), (out * 0.040 + Vector((0, -0.120, 0)) - along * 0.022, 0.001)], "chitin", steps=8, sides=8)


def build_spitter(b):
    # Rooted on the floor 0.42 m below its centre.
    for i, a in enumerate(around(5, 0.25)):
        out = Vector((math.cos(a), math.sin(a), 0))
        b.curve("Body", [(Vector((0, 0, -0.27)), 0.050), (out * 0.085 + Vector((0, 0, -0.31)), 0.034), (out * 0.165 + Vector((0, 0, -0.395)), 0.018), (out * 0.260 + Vector((0, 0, -0.415)), 0.002)], "chitin", steps=7, sides=12)
    b.curve("Body", [((0, 0, -0.33), 0.060), ((0, -0.035, -0.23), 0.048), ((0, -0.045, -0.13), 0.052), ((0, -0.02, -0.05), 0.090)], "membrane", steps=8, sides=20)
    b.pivot("Head", (0, -0.03, -0.09))
    axis = Vector((0, 0.80, 0.60)).normalized()
    b.ball("Head", (0, 0, 0.02), (0.150, 0.165, 0.150), "membrane", 40, 26)
    for i in range(5):
        b.shell("Head", (0, 0, 0.02), 0.152, 0.018, (i * 72 + 6, i * 72 + 66), (-82, 8), "chitin", axis=axis, bevel=0.005)
    mouth = Vector((0, 0, 0.02)) + axis * 0.115
    b.glow("GlowThroat", mouth, (0.074, 0.074, 0.050), CREATURE, follows="Head", rotation=Vector((0, 0, 1)).rotation_difference(axis))
    turn = Vector((0, 0, 1)).rotation_difference(axis)
    for i, a in enumerate(around(5)):
        out = turn @ Vector((math.cos(a), math.sin(a), 0))
        name = f"Petal{i}"
        base = mouth + out * 0.082
        b.pivot(name, base)
        b.curve(name, [(base - axis * 0.018, 0.024), (base + axis * 0.045 + out * 0.012, 0.028), (base + axis * 0.110 - out * 0.022, 0.014), (base + axis * 0.140 - out * 0.052, 0.0015)], "chitin", steps=7, sides=10)
    for i in range(4):
        z = -0.03 + i * 0.05
        b.limb("Head", [((0, -0.150, z), 0.012), ((0, -0.225, z + 0.045), 0.001)], "bone", sides=8)


def build_broodmother(b):
    # Thorax and head in front, a huge abdomen behind, a glowing crest between them.
    b.ball("Body", (0, 0.06, 0.02), (0.235, 0.285, 0.175), "membrane", 48, 30)
    for y, s in ((0.20, 0.82), (0.08, 0.98), (-0.05, 1.0)):
        b.shell("Body", (0, y, -0.03), 0.245 * s, 0.026, (0, 360), (18, 62 if y > 0.1 else 90), "chitin", axis=(0, -0.35, 1), squash=(1, 0.75, 0.86), bevel=0.006)
    b.pivot("Abdomen", (0, -0.16, 0.05))
    b.ball("Abdomen", (0, -0.40, 0.14), (0.300, 0.340, 0.255), "membrane", 52, 34)
    for i in range(4):
        y = -0.20 - i * 0.135
        b.shell("Abdomen", (0, y, 0.10), 0.300 * (1 - 0.10 * abs(i - 1)), 0.026, (0, 360), (30, 90), "chitin", axis=(0, -0.55, 1), squash=(1, 0.55, 0.98), bevel=0.006)
        for x in (-0.11, 0, 0.11):
            b.limb("Abdomen", [((x, y - 0.02, 0.36 - 0.04 * abs(i - 1) - abs(x) * 0.3), 0.024), ((x * 1.4, y - 0.10, 0.50 - 0.05 * abs(i - 1) - abs(x) * 0.3), 0.002)], "bone", sides=8)
    for i, (x, y, z, r) in enumerate(((0.235, -0.36, 0.02, 0.060), (-0.235, -0.36, 0.02, 0.060), (0.205, -0.52, 0.06, 0.048), (-0.205, -0.52, 0.06, 0.048), (0, -0.70, 0.12, 0.070))):
        b.glow(f"GlowEgg{i}", (x, y, z), r, CREATURE, follows="Abdomen")
    b.glow("GlowSac", (0, 0.215, 0.270), (0.165, 0.150, 0.150), CREATURE)
    for a in around(7):
        b.curve("Body", [((math.cos(a) * 0.165, 0.215 + math.sin(a) * 0.145, 0.185), 0.026), ((math.cos(a) * 0.190, 0.215 + math.sin(a) * 0.168, 0.270), 0.018), ((math.cos(a) * 0.150, 0.225 + math.sin(a) * 0.140, 0.365), 0.002)], "bone", steps=6, sides=8)
    b.ball("Body", (0, 0.345, -0.02), (0.130, 0.130, 0.100), "chitin", 36, 24)
    for side in (-1, 1):
        s = "L" if side < 0 else "R"
        b.glow(f"GlowEye{s}", (side * 0.062, 0.445, 0.030), (0.028, 0.022, 0.022), CREATURE)
        b.glow(f"GlowEyeB{s}", (side * 0.104, 0.402, 0.052), 0.016, CREATURE)
        b.glow(f"GlowEyeC{s}", (side * 0.022, 0.470, 0.000), 0.012, CREATURE)
        name = f"Jaw{s}"
        b.pivot(name, (side * 0.075, 0.430, -0.055))
        b.curve(name, [((side * 0.075, 0.420, -0.055), 0.032), ((side * 0.135, 0.510, -0.075), 0.027), ((side * 0.100, 0.610, -0.090), 0.014), ((side * 0.025, 0.650, -0.092), 0.002)], "bone", steps=8, sides=12)
    for i in range(8):
        side = -1 if i < 4 else 1
        row = i % 4
        leg(b, f"Leg{i}", side, (side * 0.190, 0.220 - row * 0.115, 0.0), Vector((0.560 - 0.02 * abs(row - 1), 0.75 - row * 0.50)), 0.270, -0.612, 0.036)


DESIGNS = {"drone": build_drone, "crawler": build_crawler, "wisp": build_wisp, "spitter": build_spitter, "mender": build_mender,
           "brute": build_brute, "pylon": build_pylon, "warden": build_warden, "broodmother": build_broodmother}


def render_portrait(path, objects):
    """Three-quarter view on a transparent background."""
    scene = bpy.context.scene
    world = bpy.data.worlds.new("w")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.22, 0.24, 0.28, 1)
    scene.world = world
    bpy.context.view_layer.update()
    corners = [obj.matrix_world @ Vector(c) for obj in objects for c in obj.bound_box]
    low = Vector([min(c[i] for c in corners) for i in range(3)])
    high = Vector([max(c[i] for c in corners) for i in range(3)])
    middle, size = (low + high) / 2, (high - low).length
    for direction, energy, color in (((0.7, 1.0, 1.1), 60, (1, 0.93, 0.85)), ((-1.2, 0.5, 0.2), 34, (0.55, 0.72, 1)), ((0.2, -1.0, 0.9), 46, (1, 0.72, 0.5))):
        light = bpy.data.objects.new("l", bpy.data.lights.new("l", "AREA"))
        light.data.energy, light.data.size, light.data.color = energy * size * size, size * 0.8, color
        light.location = middle + Vector(direction).normalized() * size * 1.6
        light.rotation_euler = (middle - light.location).to_track_quat("-Z", "Y").to_euler()
        scene.collection.objects.link(light)
    camera = bpy.data.objects.new("c", bpy.data.cameras.new("c"))
    camera.data.lens = 70
    camera.location = middle + Vector((0.62, 1.0, 0.34)).normalized() * size * 2.05
    camera.rotation_euler = (middle - camera.location).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(camera)
    scene.camera = camera
    scene.render.engine = "CYCLES"
    scene.render.resolution_x = scene.render.resolution_y = 420
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.cycles.samples = 64
    scene.cycles.use_denoising = False
    scene.view_settings.view_transform = "Standard"
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)


def generate(name, out, thumbnails, draft):
    shared.reset()
    big = name in ("brute", "warden", "broodmother")
    shared.WEAR_RADIUS = 0.006 if big else 0.003
    b = Sculptor()
    DESIGNS[name](b)
    objects = b.finish()
    glows = {n: o for n, (o, _) in b.glows.items()}
    if draft:
        render_portrait(os.path.abspath(os.path.join(thumbnails, f"monster_{name}.png")), objects + list(glows.values()))
        return
    shared.unwrap(objects)
    with tempfile.TemporaryDirectory() as folder:
        shared.TEXTURE_SIZE = 2048 if name in ("warden", "broodmother") else 1024
        images = shared.bake(b, objects, folder)
        material = shared.baked_material(name, images)
        for obj in objects:
            obj.data.materials.clear()
            obj.data.materials.append(material)
            for polygon in obj.data.polygons:
                polygon.material_index = 0
        root = bpy.data.objects.new(name.upper(), None)
        bpy.context.scene.collection.objects.link(root)
        parts = {o.name: o for o in objects}
        for obj in objects:
            obj.parent = root
        for glow, follows in b.glows.values():
            glow.parent = parts[follows] if follows else root
            if follows:
                glow.location = glow.location - parts[follows].location
        if thumbnails:
            os.makedirs(thumbnails, exist_ok=True)
            render_portrait(os.path.abspath(os.path.join(thumbnails, f"monster_{name}.png")), objects + list(glows.values()))
        triangles = sum(len(p.vertices) - 2 for o in (*objects, *glows.values()) for p in o.data.polygons)
        path = os.path.abspath(os.path.join(out, f"{name}.usdz"))
        bpy.ops.wm.usd_export(filepath=path, export_textures_mode="NEW", export_materials=True,
                              generate_preview_surface=True, convert_orientation=True,
                              export_global_forward_selection="NEGATIVE_Z", export_global_up_selection="Y",
                              export_animation=False, export_lights=False, export_cameras=False,
                              triangulate_meshes=True, root_prim_path="/" + name.upper())
        print(f"{name}: {triangles} triangles, {os.path.getsize(path) / 1e6:.1f} MB")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default="StrikeAR/Resources/Models")
    parser.add_argument("--only", choices=DESIGNS, nargs="+")
    parser.add_argument("--thumbnails", help="folder for the portraits")
    parser.add_argument("--draft", action="store_true", help="only render portraits, without baking")
    options = parser.parse_args()
    for design in options.only or DESIGNS:
        generate(design, options.out, options.thumbnails, options.draft)
