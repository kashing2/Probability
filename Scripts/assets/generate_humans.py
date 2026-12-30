"""Builds the skinned characters (infected, hostile soldiers, the player's operator and the hostage).

The body shape, skeleton and skin weights come from the MakeHuman base mesh, which its authors released
under CC0. Clothes, armour, wounds and all textures are made here. The data is not kept in this repository:

    pip download anny==0.6.2 --no-deps && unzip anny-*.whl 'anny/data/mpfb2/*' -d DATA
    pip install bpy==5.1.2 numpy pillow          # this script
    python -m venv usd && usd/bin/pip install usd-core numpy   # writes the files, see write_skinned_usdz.py

    python Scripts/assets/generate_humans.py --data DATA/anny/data/mpfb2 --usd-python usd/bin/python \
        --out StrikeAR/Resources/Models [--only sprinter] [--draft DIR]

Blender axes here: -Y is where the character looks, +Z is up, the floor is z = 0. In the exported files the
character looks along -Z and every joint has an unrotated rest pose, so the app can turn joints in plain
model axes (see HumanoidPose in StrikeCore).
"""
import argparse
import gzip
import json
import math
import os
import re
import subprocess
import sys
import tempfile

import bpy
import bmesh
import numpy as np
from mathutils import Matrix, Vector, noise

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import generate_weapons as shared
import generate_monsters as monsters

BONES = ["pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "head", "jaw",
         "clavicle_l", "upperarm_l", "lowerarm_l", "hand_l", "clavicle_r", "upperarm_r", "lowerarm_r", "hand_r",
         "thigh_l", "calf_l", "foot_l", "ball_l", "thigh_r", "calf_r", "foot_r", "ball_r"]
PARENTS = {"pelvis": None, "spine_01": "pelvis", "spine_02": "spine_01", "spine_03": "spine_02", "neck_01": "spine_03", "head": "neck_01",
           "jaw": "head"}
for s in "lr":
    PARENTS |= {f"clavicle_{s}": "spine_03", f"upperarm_{s}": f"clavicle_{s}", f"lowerarm_{s}": f"upperarm_{s}", f"hand_{s}": f"lowerarm_{s}",
                f"thigh_{s}": "pelvis", f"calf_{s}": f"thigh_{s}", f"foot_{s}": f"calf_{s}", f"ball_{s}": f"foot_{s}"}
B = {name: i for i, name in enumerate(BONES)}

# ---------------------------------------------------------------- surfaces

# kind, base colour, second colour, roughness, metallic, wounds or stains 0...1
SURFACES = {
    "skin": ("skin", (0.26, 0.27, 0.20), (0.15, 0.13, 0.12), 0.55, 0.0, 0.55),
    "skin_pale": ("skin", (0.42, 0.41, 0.37), (0.22, 0.17, 0.20), 0.45, 0.0, 0.35),
    "skin_sick": ("skin", (0.30, 0.33, 0.16), (0.24, 0.14, 0.10), 0.35, 0.0, 0.7),
    "skin_dark": ("skin", (0.145, 0.115, 0.095), (0.09, 0.045, 0.04), 0.5, 0.0, 0.8),
    "skin_alive": ("skin", (0.52, 0.33, 0.24), (0.42, 0.23, 0.17), 0.5, 0.0, 0.0),
    "flesh": ("skin", (0.16, 0.022, 0.018), (0.07, 0.01, 0.01), 0.22, 0.0, 0.9),
    "teeth": ("hard", (0.38, 0.32, 0.20), (0.16, 0.10, 0.06), 0.35, 0.0, 0.2),
    "bone": ("hard", (0.42, 0.37, 0.27), (0.20, 0.14, 0.09), 0.5, 0.0, 0.3),
    "hair": ("hair", (0.030, 0.024, 0.020), (0.07, 0.055, 0.045), 0.6, 0.0, 0.0),
    "hair_grey": ("hair", (0.10, 0.095, 0.09), (0.24, 0.23, 0.22), 0.6, 0.0, 0.0),
    "shirt": ("cloth", (0.20, 0.24, 0.29), (0.10, 0.10, 0.10), 0.85, 0.0, 0.6),
    "check": ("cloth", (0.24, 0.05, 0.04), (0.06, 0.03, 0.03), 0.85, 0.0, 0.5),
    "blouse": ("cloth", (0.13, 0.055, 0.060), (0.05, 0.035, 0.03), 0.85, 0.0, 0.7),
    "gown": ("cloth", (0.33, 0.38, 0.36), (0.16, 0.14, 0.11), 0.85, 0.0, 0.7),
    "hoodie": ("cloth", (0.33, 0.13, 0.03), (0.10, 0.05, 0.03), 0.9, 0.0, 0.5),
    "denim": ("cloth", (0.055, 0.080, 0.125), (0.04, 0.04, 0.04), 0.85, 0.0, 0.5),
    "trousers": ("cloth", (0.070, 0.064, 0.056), (0.05, 0.035, 0.03), 0.85, 0.0, 0.4),
    "black": ("cloth", (0.018, 0.019, 0.022), (0.05, 0.045, 0.04), 0.8, 0.0, 0.15),
    "fatigue": ("camo", (0.125, 0.120, 0.095), (0.050, 0.052, 0.046), 0.85, 0.0, 0.1),
    "night": ("camo", (0.040, 0.044, 0.052), (0.018, 0.019, 0.023), 0.82, 0.0, 0.1),
    "white_shirt": ("cloth", (0.50, 0.51, 0.52), (0.28, 0.25, 0.21), 0.85, 0.0, 0.12),
    "webbing": ("cloth", (0.085, 0.075, 0.052), (0.035, 0.032, 0.026), 0.9, 0.0, 0.1),
    "webbing_dark": ("cloth", (0.028, 0.029, 0.033), (0.06, 0.05, 0.045), 0.85, 0.0, 0.1),
    "leather": ("hard", (0.026, 0.019, 0.015), (0.07, 0.055, 0.042), 0.68, 0.0, 0.2),
    "rubber": ("hard", (0.014, 0.014, 0.015), (0.05, 0.045, 0.04), 0.8, 0.0, 0.2),
    "armor": ("hard", (0.075, 0.080, 0.088), (0.26, 0.26, 0.27), 0.5, 0.0, 0.4),
    "armor_tan": ("hard", (0.165, 0.140, 0.098), (0.33, 0.30, 0.24), 0.6, 0.0, 0.25),
    "armor_red": ("hard", (0.30, 0.030, 0.018), (0.22, 0.20, 0.19), 0.5, 0.0, 0.4),
    "metal": ("hard", (0.17, 0.175, 0.185), (0.45, 0.45, 0.46), 0.35, 1.0, 0.3),
    "visor": ("hard", (0.012, 0.014, 0.018), (0.10, 0.10, 0.11), 0.12, 0.3, 0.1),
    "amber_glass": ("hard", (0.32, 0.12, 0.012), (0.10, 0.05, 0.01), 0.10, 0.6, 0.05),
}


def make_surface(name):
    kind, base, second, rough, metal, damage = SURFACES[name]
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    nodes, links = material.node_tree.nodes, material.node_tree.links
    nodes.clear()
    out, bsdf, emit = (nodes.new(f"ShaderNode{k}") for k in ("OutputMaterial", "BsdfPrincipled", "Emission"))
    coords = nodes.new("ShaderNodeTexCoord").outputs["Object"]
    paint = nodes.new("ShaderNodeSeparateColor")
    attribute = nodes.new("ShaderNodeAttribute")
    attribute.attribute_name = "paint"
    links.new(attribute.outputs["Color"], paint.inputs[0])

    def scaled(stretch):
        mapping = nodes.new("ShaderNodeMapping")
        mapping.inputs["Scale"].default_value = stretch
        links.new(coords, mapping.inputs["Vector"])
        return mapping.outputs["Vector"]

    def tex(scale, detail=4.0, stretch=None, distortion=0.0, rough_=0.55):
        node = nodes.new("ShaderNodeTexNoise")
        node.inputs["Scale"].default_value, node.inputs["Detail"].default_value = scale, detail
        node.inputs["Distortion"].default_value, node.inputs["Roughness"].default_value = distortion, rough_
        links.new(scaled(stretch) if stretch else coords, node.inputs["Vector"])
        return node.outputs[0]

    def cells(scale, feature="DISTANCE_TO_EDGE"):
        node = nodes.new("ShaderNodeTexVoronoi")
        node.feature = feature
        node.inputs["Scale"].default_value = scale
        warp = nodes.new("ShaderNodeMixRGB")
        warp.blend_type = "ADD"
        warp.inputs[0].default_value = 0.05
        n = nodes.new("ShaderNodeTexNoise")
        n.inputs["Scale"].default_value = 18
        links.new(coords, n.inputs["Vector"])
        links.new(coords, warp.inputs[1])
        links.new(n.outputs[1], warp.inputs[2])
        links.new(warp.outputs[0], node.inputs["Vector"])
        return node.outputs["Distance"]

    def m(op, a, b=None, c=None, clamp=False):
        node = nodes.new("ShaderNodeMath")
        node.operation, node.use_clamp = op, clamp
        for i, v in enumerate((a, b, c)):
            if v is None:
                continue
            if isinstance(v, (int, float)):
                node.inputs[i].default_value = v
            else:
                links.new(v, node.inputs[i])
        return node.outputs[0]

    def step(value, low, high):
        return m("DIVIDE", m("SUBTRACT", value, low), high - low, clamp=True)

    def mix(f, a, b):
        node = nodes.new("ShaderNodeMix")
        node.data_type = "RGBA"
        links.new(f, node.inputs[0]) if not isinstance(f, (int, float)) else setattr(node.inputs[0], "default_value", f)
        for socket, v in ((node.inputs[6], a), (node.inputs[7], b)):
            if isinstance(v, tuple):
                socket.default_value = (*v, 1)
            else:
                links.new(v, socket)
        return node.outputs[2]

    dark = tuple(c * 0.55 for c in base)
    light = tuple(min(1, c * 1.35) for c in base)
    height, rough_value = None, rough
    if kind == "skin":
        color = mix(step(tex(7, 6), 0.35, 0.68), base, second)
        color = mix(m("MULTIPLY", step(tex(26, 5), 0.45, 0.75), 0.5), color, light)
        veins = m("MULTIPLY", step(cells(15), 0.05, 0.0), step(tex(5, 3), 0.42, 0.62))
        color = mix(m("MULTIPLY", veins, 0.7 if damage else 0.0), color, (0.055, 0.035, 0.065))
        wound = m("MULTIPLY", step(m("ADD", tex(6.5, 7, distortion=0.6), m("MULTIPLY", paint.outputs[0], 0.5)), 0.80 - 0.18 * damage, 0.90 - 0.18 * damage), 1.0 if damage else 0.0)
        color = mix(m("MULTIPLY", step(m("ADD", tex(6.5, 7, distortion=0.6), m("MULTIPLY", paint.outputs[0], 0.5)), 0.70 - 0.18 * damage, 0.85 - 0.18 * damage), 0.6 if damage else 0.0), color, (0.10, 0.030, 0.028))
        color = mix(wound, color, (0.085, 0.006, 0.005))
        color = mix(m("MULTIPLY", paint.outputs[1], 0.75), color, (0.035, 0.030, 0.026))
        pores = m("MULTIPLY", tex(420, 2), 0.12)
        height = m("ADD", m("ADD", pores, m("MULTIPLY", tex(55, 5), 0.5)), m("SUBTRACT", m("MULTIPLY", veins, 0.35), m("MULTIPLY", wound, 1.1)))
        rough_value = m("SUBTRACT", m("ADD", rough, m("MULTIPLY", m("SUBTRACT", tex(40, 4), 0.5), 0.3)), m("MULTIPLY", wound, 0.32), clamp=True)
        distance, strength = 0.0035, 0.9
    elif kind in ("cloth", "camo"):
        if kind == "camo":
            color = mix(step(tex(11, 3, distortion=0.8), 0.50, 0.515), base, second)
            color = mix(step(tex(13, 3, (1, 1, 1.6), distortion=0.5), 0.60, 0.612), color, dark)
            color = mix(m("MULTIPLY", tex(60, 3), 0.25), color, light)
        else:
            color = mix(step(tex(5, 6), 0.3, 0.7), dark, light)
            if name == "check":
                bands = nodes.new("ShaderNodeTexWave")
                bands.inputs["Scale"].default_value = 9
                bands.bands_direction = "Z"
                links.new(coords, bands.inputs["Vector"])
                color = mix(step(bands.outputs[1], 0.45, 0.55), color, (0.03, 0.03, 0.03))
        dirt = step(m("ADD", tex(4.2, 8, distortion=0.4), m("MULTIPLY", paint.outputs[1], 0.5)), 0.56 - 0.20 * min(1, damage * 1.6), 0.86 - 0.16 * min(1, damage * 1.6))
        color = mix(m("MULTIPLY", dirt, 0.85), color, second)
        stain = step(m("ADD", tex(5.5, 8, distortion=1.0), m("MULTIPLY", paint.outputs[0], 0.55)), 0.86 - 0.16 * damage, 0.93 - 0.16 * damage)
        color = mix(m("MULTIPLY", stain, 0.92 if damage > 0.2 else 0.0), color, (0.060, 0.007, 0.006))
        folds = m("ADD", m("MULTIPLY", tex(9, 2, (1.0, 1.0, 0.45), distortion=1.6), 1.0), m("MULTIPLY", tex(22, 3, (0.7, 0.7, 1.4), distortion=1.2), 0.45))
        weave = m("MULTIPLY", tex(700, 1), 0.035)
        height = m("ADD", folds, weave)
        rough_value = m("SUBTRACT", rough, m("MULTIPLY", stain, 0.25))
        distance, strength = 0.011, 1.0
    elif kind == "hair":
        strands = tex(90, 4, (1.0, 1.0, 0.05), distortion=0.4)
        color = mix(step(strands, 0.35, 0.7), base, second)
        height = strands
        distance, strength = 0.006, 1.0
    else:
        bevel = nodes.new("ShaderNodeBevel")
        bevel.samples = 6
        bevel.inputs["Radius"].default_value = 0.004
        geometry = nodes.new("ShaderNodeNewGeometry")
        dot = nodes.new("ShaderNodeVectorMath")
        dot.operation = "DOT_PRODUCT"
        links.new(bevel.outputs[0], dot.inputs[0])
        links.new(geometry.outputs["Normal"], dot.inputs[1])
        edge = m("MULTIPLY", m("SUBTRACT", 1.0, dot.outputs["Value"]), 8.0, clamp=True)
        scratches = step(tex(70, 5, (1.0, 0.15, 1.0)), 0.66, 0.74)
        worn = m("MULTIPLY", m("MAXIMUM", m("MULTIPLY", edge, step(tex(50, 5), 0.35, 0.6)), m("MULTIPLY", scratches, 0.35)), damage * 1.8, clamp=True)
        color = mix(step(tex(8, 5), 0.3, 0.7), dark if metal < 0.5 else base, light if damage else base)
        color = mix(worn, color, second)
        color = mix(m("MULTIPLY", step(m("ADD", tex(6, 7), m("MULTIPLY", paint.outputs[0], 0.4)), 0.72, 0.86), damage), color, (0.055, 0.010, 0.008))
        height = tex(300, 3)
        rough_value = m("ADD", rough - 0.08, m("MULTIPLY", tex(30, 5), 0.2))
        distance, strength = 0.0008, 0.5

    occlusion = nodes.new("ShaderNodeAmbientOcclusion")
    occlusion.samples = 8
    occlusion.inputs["Distance"].default_value = 0.05
    shade = m("ADD", m("MULTIPLY", occlusion.outputs["AO"], 0.65), 0.35)
    shaded = nodes.new("ShaderNodeVectorMath")
    shaded.operation = "SCALE"
    links.new(color, shaded.inputs[0])
    links.new(shade, shaded.inputs["Scale"])

    bump = nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value, bump.inputs["Distance"].default_value = strength, distance
    links.new(height, bump.inputs["Height"])
    links.new(bump.outputs[0], bsdf.inputs["Normal"])
    links.new(shaded.outputs[0], bsdf.inputs["Base Color"])
    rough_socket = m("ADD", rough_value, 0.0, clamp=True)
    metal_socket = m("ADD", metal, 0.0)
    links.new(rough_socket, bsdf.inputs["Roughness"])
    links.new(metal_socket, bsdf.inputs["Metallic"])
    links.new(bsdf.outputs[0], out.inputs[0])
    target = nodes.new("ShaderNodeTexImage")
    nodes.active = target
    return {"material": material, "out": out, "bsdf": bsdf, "emit": emit, "target": target,
            "color": shaded.outputs[0], "roughness": rough_socket, "metallic": metal_socket}


# ---------------------------------------------------------------- base body

class Base:
    """The CC0 base mesh with its groups, skeleton and weights."""

    def __init__(self, folder):
        self.folder = folder
        vertices, self.faces, group = [], {}, None
        with open(os.path.join(folder, "3dobjs/base.obj")) as f:
            for line in f:
                if line.startswith("v "):
                    vertices.append([float(x) for x in line.split()[1:4]])
                elif line.startswith("g "):
                    group = line.split()[1]
                elif line.startswith("f "):
                    self.faces.setdefault(group, []).append([int(p.split("/")[0]) - 1 for p in line.split()[1:]])
        self.vertices = np.array(vertices)
        rig = json.load(open(os.path.join(folder, "rigs/standard/rig.game_engine.json")))
        self.rig = rig.get("bones", rig)
        weights = json.load(open(os.path.join(folder, "rigs/standard/weights.game_engine.json")))["weights"]
        self.weights = np.zeros((len(vertices), len(BONES)))
        for bone, entries in weights.items():
            # Fingers move with the hand; the grip is part of the mesh.
            name = bone if bone in B else f"hand_{bone[-1]}" if re.match(r"(thumb|index|middle|ring|pinky)_", bone) else "pelvis"
            for i, w in entries:
                self.weights[i, B[name]] += w
        self.fingers = {b: np.array([[i, w] for i, w in e]) for b, e in weights.items() if b not in B and b != "Root"}
        default = json.load(open(os.path.join(folder, "rigs/standard/weights.default.json")))["weights"]
        jaw = np.zeros(len(vertices))
        for bone, entries in default.items():
            if bone == "jaw" or bone.startswith("tongue"):
                for i, w in entries:
                    jaw[i] = max(jaw[i], w)
        lower = self.group_range("helper-lower-teeth") + self.group_range("helper-tongue")
        jaw[lower] = 1
        jaw[self.group_range("helper-upper-teeth")] = 0
        moved = self.weights[:, B["head"]] * np.clip(jaw, 0, 1)
        self.weights[:, B["jaw"]] += moved
        self.weights[:, B["head"]] -= moved
        self.weights /= np.maximum(self.weights.sum(1, keepdims=True), 1e-9)

    def group_range(self, name):
        groups = json.load(open(os.path.join(self.folder, "mesh_metadata/basemesh_vertex_groups.json")))
        return [i for a, b in groups[name] for i in range(a, b + 1)]

    def target(self, name):
        with gzip.open(os.path.join(self.folder, "targets", name + ".target.gz"), "rt") as f:
            rows = [line.split() for line in f if line.strip() and not line.startswith("#")]
        delta = np.zeros_like(self.vertices)
        for i, x, y, z in rows:
            delta[int(i)] = (float(x), float(y), float(z))
        return delta


def macro(gender, muscle, weight, age="young", height=None, amount=0.8):
    race = "caucasian"
    targets = [(f"macrodetails/{race}-{gender}-{age}", 1.0), (f"macrodetails/universal-{gender}-{age}-{muscle}muscle-{weight}weight", 1.0)]
    if height:
        targets.append((f"macrodetails/height/{gender}-{age}-{muscle}muscle-{weight}weight-{height}height", amount))
    return targets


class Character:
    def __init__(self, base, targets, curl=0.0, spread=0.0):
        self.base = base
        v = base.vertices.copy()
        for name, amount in targets:
            if name.startswith("both/"):
                folder, rest = name[5:].split("/")
                for side in "lr":
                    v += base.target(f"{folder}/{side}-{rest}") * amount
            else:
                v += base.target(name) * amount
        v = np.stack([v[:, 0], -v[:, 2], v[:, 1]], 1) * 0.1
        self.v = v
        self.weights = base.weights.copy()
        cubes = {k: sorted({i for f in faces for i in f}) for k, faces in base.faces.items() if k.startswith("joint-")}

        def at(point):
            if point["strategy"] == "CUBE":
                return self.v[cubes[point["cube_name"]]].mean(0)
            if point["strategy"] == "VERTEX":
                return self.v[point["vertex_index"]]
            return self.v[point["vertex_indices"]].mean(0)
        self.at = at
        if curl:
            self.curl_fingers(curl, spread)
        self.joints = {b: at(base.rig[b]["head"]) for b in BONES if b != "jaw"}
        self.tips = {b: at(base.rig[b]["tail"]) for b in BONES if b != "jaw"}
        self.joints["jaw"] = self.v[cubes["joint-mouth"]].mean(0) + np.array([0, 0.035, 0.010])
        self.mouth = self.v[cubes["joint-mouth"]].mean(0)
        self.tips["jaw"] = self.mouth + np.array([0, -0.05, -0.04])
        self.parts = []
        self.glow_parts = []
        self.surfaces = {name: make_surface(name) for name in SURFACES}
        self.order = list(SURFACES)

    def curl_fingers(self, amount, spread):
        """Bends the fingers into the mesh, joint by joint."""
        for side, sign in (("l", 1), ("r", -1)):
            wrist, knuckle = self.at(self.base.rig[f"hand_{side}"]["head"]), self.at(self.base.rig[f"middle_01_{side}"]["head"])
            across = self.at(self.base.rig[f"pinky_01_{side}"]["head"]) - self.at(self.base.rig[f"index_01_{side}"]["head"])
            for finger in ("index", "middle", "ring", "pinky", "thumb"):
                for segment in (3, 2, 1):
                    head = self.at(self.base.rig[f"{finger}_0{segment}_{side}"]["head"])
                    bend = amount * (0.55 if finger == "thumb" else 1.0) * (0.75 if segment == 1 else 1.0)
                    axis = Vector(across).normalized()
                    if finger == "thumb":
                        axis = (axis + Vector(knuckle - wrist).normalized() * 0.8 * 1).normalized()
                    matrix = np.array(Matrix.Rotation(bend * sign, 3, axis))
                    influence = np.zeros(len(self.v))
                    for s in range(segment, 4):
                        rows = self.base.fingers[f"{finger}_0{s}_{side}"]
                        influence[rows[:, 0].astype(int)] += rows[:, 1]
                    influence = np.clip(influence, 0, 1)[:, None]
                    turned = (self.v - head) @ matrix.T + head
                    self.v = self.v * (1 - influence) + turned * influence

    def stretch(self, bone, factor):
        """Lengthens one bone and moves everything beyond it."""
        a, b = self.joints[bone], self.tips[bone]
        axis = b - a
        length = np.linalg.norm(axis)
        axis /= length
        children = [c for c in BONES if self.is_below(c, bone)]
        own = self.weights[:, B[bone]]
        below = self.weights[:, [B[c] for c in children]].sum(1) if children else np.zeros(len(self.v))
        t = np.clip((self.v - a) @ axis / length, 0, 1)
        self.v += ((own * t + below) * length * (factor - 1))[:, None] * axis
        shift = axis * length * (factor - 1)
        self.tips[bone] = b + shift
        for c in children:
            self.joints[c] = self.joints[c] + shift
            self.tips[c] = self.tips[c] + shift

    def thicken(self, bones, factor):
        """Scales the flesh around bones, away from their axis."""
        for bone in bones:
            a, b = self.joints[bone], self.tips[bone]
            axis = (b - a) / np.linalg.norm(b - a)
            rel = self.v - a
            radial = rel - (rel @ axis)[:, None] * axis
            self.v += radial * (factor - 1) * self.weights[:, B[bone]][:, None]

    def is_below(self, bone, ancestor):
        while PARENTS[bone]:
            bone = PARENTS[bone]
            if bone == ancestor:
                return True
        return False

    def ground(self):
        low = self.v[[i for f in self.base.faces["body"] for i in f]][:, 2].min()
        self.v[:, 2] -= low
        for d in (self.joints, self.tips):
            for k in d:
                d[k] = d[k] - np.array([0, 0, low])
        self.mouth = self.mouth - np.array([0, 0, low])

    def along(self, bone, p):
        a, b = self.joints[bone], self.tips[bone]
        axis = b - a
        return float((np.asarray(p) - a) @ axis / (axis @ axis))

    # ------------------------------------------------ meshes

    def _object(self, bm, name):
        mesh = bpy.data.meshes.new(name)
        bm.to_mesh(mesh)
        bm.free()
        for n in self.order:
            mesh.materials.append(self.surfaces[n]["material"])
        obj = bpy.data.objects.new(name, mesh)
        for bone in BONES:
            obj.vertex_groups.new(name=bone)
        bpy.context.scene.collection.objects.link(obj)
        return obj

    def patch(self, group, select=None, positions=None):
        """BMesh of some faces of a group of the base mesh, with weights."""
        v = self.v if positions is None else positions
        bm = bmesh.new()
        deform = bm.verts.layers.deform.verify()
        made = {}
        for face in self.base.faces[group]:
            if select:
                w = self.weights[face].mean(0)
                if not select(v[face].mean(0), BONES[int(w.argmax())], w):
                    continue
            corners = []
            for i in face:
                if i not in made:
                    vert = bm.verts.new(v[i])
                    for k in np.nonzero(self.weights[i] > 0.01)[0]:
                        vert[deform][int(k)] = float(self.weights[i, k])
                    made[i] = vert
                corners.append(made[i])
            try:
                bm.faces.new(corners)
            except ValueError:
                pass
        bm.normal_update()
        return bm

    def _finish(self, bm, name, surface, target, protect=None):
        for face in bm.faces:
            face.material_index = self.order.index(surface(face.calc_center_median(), face)) if callable(surface) else self.order.index(surface)
            face.smooth = True
        obj = self._object(bm, name)
        if target and len(obj.data.polygons) * 2 > target:
            modifier = obj.modifiers.new("Decimate", "DECIMATE")
            modifier.ratio = target / (len(obj.data.polygons) * 2)
            if protect:
                group = obj.vertex_groups.new(name="protect")
                for vertex in obj.data.vertices:
                    group.add([vertex.index], protect(vertex.co), "REPLACE")
                modifier.vertex_group = "protect"
                modifier.invert_vertex_group = True
                modifier.vertex_group_factor = 1.0
            bpy.context.view_layer.objects.active = obj
            bpy.ops.object.modifier_apply(modifier=modifier.name)
            if protect:
                obj.vertex_groups.remove(obj.vertex_groups["protect"])
        self.parts.append(obj)
        return obj

    def body(self, surface="skin", covered=None, target=9000):
        """The bare body. `covered` tells where clothes lie on it: there it is moved in a little."""
        v = self.v.copy()
        bm = self.patch("body")
        if covered:
            deform = bm.verts.layers.deform.active
            shifts = []
            for vert in bm.verts:
                bone = BONES[max(vert[deform].items(), key=lambda x: x[1])[0]]
                if covered(np.array(vert.co), bone):
                    shifts.append((vert, vert.normal * -0.007))
            for vert, shift in shifts:
                vert.co += shift
        head = Vector(self.joints["head"])
        self._finish(bm, "Body", surface, target, protect=lambda co: 0.85 if co.z > head.z - 0.02 else 0.35 if abs(co.x) > abs(self.joints["hand_l"][0]) - 0.03 else 0.0)

    def mouth_parts(self, teeth="teeth", tongue="flesh"):
        for group, surface in (("helper-upper-teeth", teeth), ("helper-lower-teeth", teeth), ("helper-tongue", tongue)):
            self._finish(self.patch(group), group, surface, 260)

    def eyes(self, color=None, strength=2.2, surface="visor", scale=1.0):
        for group in ("helper-l-eye", "helper-r-eye"):
            v = self.v
            if scale != 1:
                ids = sorted({i for f in self.base.faces[group] for i in f})
                v = self.v.copy()
                center = v[ids].mean(0)
                v[ids] = (v[ids] - center) * scale + center
            bm = self.patch(group, positions=v)
            if color:
                obj = self._object(bm, group)
                self.glow_parts.append(obj)
            else:
                self._finish(bm, group, surface, 120)
        if color:
            self.glow_color, self.glow_strength = color, strength

    def garment(self, name, select, offset, surface, target=2200, wrinkle=0.009, smooth=6, ragged=None, holes=0.0, group="helper-tights",
                fit=None, seed=0.0, cuts=1):
        """Clothes cut out of the base mesh's own cloth layer: pushed out, creased and torn."""
        bm = self.patch(group, select)
        if cuts:
            bmesh.ops.subdivide_edges(bm, edges=bm.edges, cuts=cuts, use_grid_fill=True, smooth=0.6)
        for _ in range(smooth):
            bmesh.ops.smooth_vert(bm, verts=[v for v in bm.verts if not v.is_boundary], factor=0.5, use_axis_x=True, use_axis_y=True, use_axis_z=True)
        bm.normal_update()
        moves = []
        for vert in bm.verts:
            p = vert.co
            n = noise.noise(Vector((p.x * 14 + seed, p.y * 14, p.z * 5.5))) + 0.6 * noise.noise(Vector((p.x * 9, p.y * 9 + seed, p.z * 34))) + 0.4 * noise.noise(Vector((p.x * 34, p.y * 34 + seed, p.z * 26)))
            extra = fit(np.array(p)) if fit else 0
            moves.append(vert.normal * (offset + extra + wrinkle * n))
        for vert, move in zip(bm.verts, moves):
            vert.co += move
        if ragged or holes:
            doomed = []
            for face in bm.faces:
                c = face.calc_center_median()
                n = noise.fractal(Vector((c.x * 11 + seed, c.y * 11, c.z * 11 + seed)), 0.8, 2.0, 4)
                if holes and n > 1.05 - holes or ragged and ragged(np.array(c), n):
                    doomed.append(face)
            bmesh.ops.delete(bm, geom=doomed, context="FACES")
            loose = [v for v in bm.verts if not v.link_faces]
            bmesh.ops.delete(bm, geom=loose, context="VERTS")
        bm.normal_update()
        return self._finish(bm, name, surface, target)

    def hard(self, bone, build, bevel_scale=1.0):
        """Rigid equipment that moves with one bone. `build` gets the shape builder of the monsters."""
        sculptor = object.__new__(monsters.Sculptor)
        sculptor.surfaces, sculptor.order, sculptor.parts = self.surfaces, self.order, {}
        sculptor.pivots, sculptor.glows = {}, {}
        build(sculptor, "Body")
        for shapes in sculptor.parts.values():
            for obj in shapes:
                for b in BONES:
                    obj.vertex_groups.new(name=b)
                obj.vertex_groups[bone].add(range(len(obj.data.vertices)), 1.0, "REPLACE")
                if len(obj.data.polygons) > 60:
                    modifier = obj.modifiers.new("Decimate", "DECIMATE")
                    modifier.ratio = 0.42
                    bpy.context.view_layer.objects.active = obj
                    bpy.ops.object.modifier_apply(modifier=modifier.name)
                self.parts.append(obj)

    def glow(self, bone, center, radii, rotation=None):
        bm = bmesh.new()
        bmesh.ops.create_uvsphere(bm, u_segments=14, v_segments=9, radius=1)
        radii = (radii,) * 3 if isinstance(radii, (int, float)) else radii
        turn = rotation.to_4x4() if rotation else Matrix.Identity(4)
        bmesh.ops.transform(bm, matrix=Matrix.Translation(center) @ turn @ Matrix.Diagonal((*radii, 1)), verts=bm.verts)
        for f in bm.faces:
            f.smooth = True
        obj = self._object(bm, "Glow")
        obj.vertex_groups[bone].add(range(len(obj.data.vertices)), 1.0, "REPLACE")
        self.glow_parts.append(obj)

    def paint(self, blood, dirt):
        """Vertex colours the materials read: red is blood, green is dirt."""
        for obj in self.parts:
            layer = obj.data.color_attributes.new("paint", "FLOAT_COLOR", "POINT")
            for vertex, data in zip(obj.data.vertices, layer.data):
                p = np.array(vertex.co)
                data.color = (float(np.clip(blood(p), 0, 1)), float(np.clip(dirt(p), 0, 1)), 0, 1)


# ---------------------------------------------------------------- outfits

ARMS = {"clavicle_l", "clavicle_r", "upperarm_l", "upperarm_r", "lowerarm_l", "lowerarm_r"}
TORSO = {"spine_01", "spine_02", "spine_03", "clavicle_l", "clavicle_r", "neck_01"}
LEGS = {"thigh_l", "thigh_r", "calf_l", "calf_r"}
FEET = {"foot_l", "foot_r", "ball_l", "ball_r"}


def side_of(bone):
    return bone[-1] if bone[-2:] in ("_l", "_r") else ""


def shirt(c, surface, sleeve=1.0, offset=0.012, hem=-0.02, **kw):
    """`sleeve` runs from 0 at the shoulder over 1 at the elbow to 2 at the wrist."""
    waist = c.joints["pelvis"][2] + hem
    neck = c.joints["neck_01"][2] + 0.045

    def select(p, bone, w):
        if bone.startswith("lowerarm"):
            return c.along(bone, p) < sleeve - 1
        if bone.startswith("upperarm"):
            return c.along(bone, p) < sleeve
        if bone in ("pelvis", "thigh_l", "thigh_r"):
            return p[2] > waist
        return bone in TORSO and p[2] < neck
    return c.garment("Shirt", select, offset, surface, **kw)


def trousers(c, surface, length=2.0, offset=0.010, tucked=False, **kw):
    """`tucked` ends them in the shaft of a boot."""
    length = 1.74 if tucked else length
    top = c.joints["pelvis"][2] + 0.075

    def select(p, bone, w):
        if bone.startswith("thigh"):
            return c.along(bone, p) < length
        if bone.startswith("calf"):
            return c.along(bone, p) < length - 1
        if bone.startswith("foot"):
            return length >= 2 and c.along(f"calf_{side_of(bone)}", p) < 0.97
        return bone in ("pelvis", "spine_01") and p[2] < top
    ankle, knee = c.joints["foot_l"][2] + (0.105 if tucked else 0), c.joints["calf_l"][2]

    def fit(p):
        # Wide below the knee, gathered at the ankle.
        if p[2] > knee + 0.05:
            return 0.0
        return 0.013 * min(1, (knee + 0.05 - p[2]) / 0.12) + 0.010 * max(0, 1 - abs(p[2] - ankle - 0.05) / 0.07) * math.sin(p[2] * 260)
    kw.setdefault("fit", fit)
    return c.garment("Trousers", select, offset, surface, **kw)


def loft(bm, rings, weigh, closed=True):
    """Skin over rings of points, with the bone weights `weigh` gives for every point."""
    deform = bm.verts.layers.deform.verify()
    rows = []
    for ring in rings:
        row = [bm.verts.new(p) for p in ring]
        for vert in row:
            for bone, w in weigh(vert.co).items():
                if w > 0.01:
                    vert[deform][B[bone]] = float(w)
        rows.append(row)
    n = len(rows[0])
    faces = [bm.faces.new((low[i], low[(i + 1) % n], high[(i + 1) % n], high[i])) for low, high in zip(rows, rows[1:]) for i in range(n)]
    if closed:
        faces += [bm.faces.new(rows[0][::-1]), bm.faces.new(rows[-1])]
    return faces


def shoes(c, surface="leather", sole="rubber", top=0.035):
    """Footwear around the feet: sole, welt, rounded toe, shaft and laces. `top` is how far it reaches above the ankle."""
    for side in "lr":
        ankle, tip = c.joints[f"foot_{side}"], c.tips[f"ball_{side}"]
        ahead = (tip - ankle) * np.array([1, 1, 0])
        ahead /= np.linalg.norm(ahead)
        across = np.array([-ahead[1], ahead[0], 0])
        ids = sorted({i for f in c.base.faces["body"] for i in f})
        w = c.weights[ids]
        points = c.v[ids][(w[:, [B[f"foot_{side}"], B[f"ball_{side}"], B[f"calf_{side}"]]].sum(1) > 0.6) & (c.v[ids][:, 2] < ankle[2] + top + 0.07)]
        s, t, z = (points - ankle) @ ahead, (points - ankle) @ across, points[:, 2]
        low = z < ankle[2] + 0.015
        first, last = s[low].min() - 0.014, s[low].max() + 0.020
        joint = float((c.joints[f"ball_{side}"] - ankle) @ ahead)

        # The foot, measured in slices from heel to toe. The toes become one rounded cap.
        steps = 16
        place = np.array([first + (last - first) * (0.5 - 0.5 * math.cos(math.pi * i / (steps - 1))) for i in range(steps)])
        middle, half, height = [], [], []
        for x in place:
            near = low & (abs(s - np.clip(x, s[low].min() + 0.015, s[low].max() - 0.022)) < 0.022)
            middle.append((t[near].min() + t[near].max()) / 2)
            half.append((t[near].max() - t[near].min()) / 2 + 0.010)
            height.append(min(z[near].max(), ankle[2] + 0.012) + 0.010)
        soft = lambda a: np.convolve(np.pad(a, 2, "edge"), [0.1, 0.22, 0.36, 0.22, 0.1], "valid")
        middle, half, height = soft(np.array(middle)), soft(np.array(half)), soft(np.array(height))
        height = np.maximum(height, 0.066)
        # Rounded at both ends.
        end = np.minimum((place - first) / 0.040, (last - place) / 0.060).clip(0, 1)
        half *= 0.45 + 0.55 * np.sqrt(1 - (1 - end) ** 2)
        height = 0.030 + (height - 0.030) * (0.55 + 0.45 * np.sqrt(1 - (1 - (last - place) / 0.055).clip(0, 1) ** 2))

        def at(x, y, up):
            return Vector(ankle * np.array([1, 1, 0]) + ahead * x + across * y + np.array([0, 0, up]))

        def bend(p):
            f = float(np.clip(((np.array(p) - ankle) @ ahead - joint + 0.012) / 0.035, 0, 1))
            return {f"ball_{side}": f, f"foot_{side}": 1 - f}

        sides = 16
        upper = bmesh.new()
        rings = []
        for x, m, h, up in zip(place, middle, half, height):
            ring = []
            for k in range(sides):
                a = 2 * math.pi * k / sides
                y, v = math.cos(a), math.sin(a)
                ring.append(at(x, m + h * math.copysign(abs(y) ** 0.8, y), 0.022 + (up - 0.022) * max(v, 0) ** 0.75 - 0.010 * max(-v, 0)))
            rings.append(ring)
        loft(upper, rings, bend)

        # Shaft, following the lower leg.
        base_z, levels = ankle[2] - 0.030, 8
        shaft = []
        for i in range(levels):
            f = i / (levels - 1)
            level = base_z + (ankle[2] + top - base_z) * f
            behind = s < 0.055 if level < ankle[2] + 0.01 else s < 1
            # As many points as it takes: the lower leg has few of them.
            near = next(n for w in (0.016, 0.025, 0.04, 0.06) if (n := behind & (abs(z - level) < w)).sum() > 7)
            sm, sh = (s[near].min() + s[near].max()) / 2, (s[near].max() - s[near].min()) / 2 + 0.013
            tm, th = (t[near].min() + t[near].max()) / 2, (t[near].max() - t[near].min()) / 2 + 0.012
            shaft.append([level, sm, sh, tm, th])
        shaft = np.array(shaft)
        for k in range(1, 5):
            shaft[:, k] = np.convolve(np.pad(shaft[:, k], 1, "edge"), [0.25, 0.5, 0.25], "valid")
        # A padded collar that turns inwards.
        collar = shaft[-1]
        shaft = np.vstack([shaft[:-1], collar + [0, 0, 0.004, 0, 0.004], collar + [0.008, 0, 0.003, 0, 0.003], collar + [0.010, 0, -0.006, 0, -0.006]])

        def lean(p):
            f = float(np.clip((p[2] - ankle[2] + 0.015) / 0.055, 0, 1))
            return {f"calf_{side}": f, f"foot_{side}": 1 - f}
        loft(upper, [[at(sm + sh * math.cos(2 * math.pi * k / 18), tm + th * math.sin(2 * math.pi * k / 18), level) for k in range(18)] for level, sm, sh, tm, th in shaft], lean)
        bmesh.ops.recalc_face_normals(upper, faces=upper.faces)
        cap = last - 0.062
        c._finish(upper, "Shoe", lambda p, face: sole if (np.array(p) - ankle) @ ahead > cap else surface, 0)

        # Sole: wider than the shoe, with a heel and an arch.
        tread = bmesh.new()
        for grow, below, over in ((0.007, 0.0, 0.021), (0.0045, 0.021, 0.031)):
            rings = []
            for x, m, h in zip(place, middle, half):
                stretch = grow * (1 if first + 0.03 < x < last - 0.03 else 0.8)
                x = x + math.copysign(grow, x - (first + last) / 2) * abs(2 * (x - first) / (last - first) - 1) ** 4
                share = (x - first) / (last - first)
                arch = 0.009 * math.exp(-(((share - 0.40) / 0.075) ** 2)) if below == 0 else 0
                rings.append([at(x, m + h + stretch, below + arch), at(x, m + h + stretch, over), at(x, m - h - stretch, over), at(x, m - h - stretch, below + arch)])
            loft(tread, rings, bend)
        bmesh.ops.recalc_face_normals(tread, faces=tread.faces)
        for polygon in c._finish(tread, "Sole", sole, 0).data.polygons:
            polygon.use_smooth = False

        # Laces over the instep and up the shaft.
        def laces(b, part):
            rows = []
            for x in np.linspace(joint - 0.010, 0.058, 4):
                rows.append((x, float(np.interp(x, place, middle)), float(np.interp(x, place, height)) + 0.001, 0.022))
            for level in np.arange(ankle[2] + 0.012, ankle[2] + top - 0.012, 0.024):
                sm, sh, tm = (float(np.interp(level, shaft[:levels, 0], shaft[:levels, k])) for k in (1, 2, 3))
                rows.append((sm + sh + 0.001, tm, level, 0.020))
            for x, m, up, reach in rows:
                back = 0.006 if up > ankle[2] else 0.0
                drop = 0.0 if up > ankle[2] else 0.005
                b.limb(part, [(at(x - back, m - reach, up - drop), 0.0032), (at(x, m, up), 0.0036), (at(x - back, m + reach, up - drop), 0.0032)], "webbing_dark", sides=6)
        c.hard(f"foot_{side}", laces)


def boots(c, surface="leather"):
    shoes(c, surface, top=0.150)


def head_shell(c, b, part, surface, grow, longitude, latitude, thickness=0.012, squash=(0.92, 1.12, 1.05), steps=22, lift=0.0, back=0.012):
    """Curved plate around the head. Longitude 270 is the face, latitude 90 the crown."""
    center = head_center(c)
    b.shell(part, center + Vector((0, back, lift)), grow, thickness, longitude, latitude, surface, axis=(0, 0, 1), steps=steps, squash=squash)


def head_center(c):
    """Middle of the skull, from the size of the head itself."""
    ids = [i for f in c.base.faces["body"] for i in f if c.weights[i, B["head"]] > 0.6]
    p = c.v[ids]
    return Vector(((p[:, 0].min() + p[:, 0].max()) / 2, (p[:, 1].min() + p[:, 1].max()) / 2 + 0.008, p[:, 2].max() - 0.115))


def scalp(c, surface, thickness=0.010, line=0.0, target=900, wrinkle=0.005):
    """Short hair: the skin above the hairline, raised a little."""
    middle = head_center(c)

    def select(p, bone, w):
        d = Vector(p) - middle
        front = -d.y
        return bone == "head" and d.z > 0.035 + line + max(0, front) * 0.45 - (0.10 if front < 0.02 else 0.0) and abs(d.x) < 0.2
    return c.garment("Hair", select, thickness, surface, group="body", target=target, wrinkle=wrinkle, smooth=2, cuts=0)


def vest(c, surface, plate, pouch, offset=0.030, armored=True):
    low, high = c.joints["spine_01"][2] - 0.015, c.joints["clavicle_l"][2] + 0.028

    def select(p, bone, w):
        return bone in TORSO | {"pelvis"} and low < p[2] < high and abs(p[0]) < abs(c.joints["upperarm_l"][0]) - 0.022
    c.garment("Vest", select, offset, surface, target=1500, wrinkle=0.002, smooth=14)
    front = front_of(c)
    back = back_of(c)
    chest = c.joints["spine_03"]
    y, z = front(chest[2] + 0.045) - 0.036, chest[2] + 0.045

    def build(b, part):
        if armored:
            b.block(part, (0, y + 0.004, z + 0.01), (0.235, 0.034, 0.20), plate, rotation=(6, 0, 0), bevel=0.014)
            b.block(part, (0, back(z) + 0.036, z), (0.25, 0.034, 0.24), plate, rotation=(-4, 0, 0), bevel=0.014)
        for i in range(4):
            b.block(part, (-0.105 + i * 0.070, y - 0.026, z - 0.150), (0.058, 0.036, 0.088), pouch, rotation=(4, 0, 0), bevel=0.009)
            b.block(part, (-0.105 + i * 0.070, y - 0.030, z - 0.116), (0.060, 0.038, 0.028), surface, rotation=(4, 0, 0), bevel=0.006)
        b.block(part, (0.070, y - 0.018, z + 0.055), (0.062, 0.020, 0.044), pouch, rotation=(8, 0, 0), bevel=0.006)
        b.limb(part, [((-0.088, y - 0.010, z + 0.02), 0.013), ((-0.088, y - 0.006, z + 0.115), 0.013)], "rubber", sides=12, bevel=0.003)
        b.limb(part, [((-0.088, y - 0.004, z + 0.11), 0.004), ((-0.094, y + 0.006, z + 0.21), 0.0025)], "rubber", sides=8)
    c.hard("spine_03", build)


def front_of(c):
    """Forward-most surface of the torso at a height."""
    ids = [i for f in c.base.faces["helper-tights"] for i in f]
    p = c.v[ids]
    w = c.weights[ids][:, [B[b] for b in ("pelvis", "spine_01", "spine_02", "spine_03")]].sum(1)

    def at(z):
        near = p[(abs(p[:, 2] - z) < 0.03) & (abs(p[:, 0]) < 0.09) & (w > 0.4)]
        return float(near[:, 1].min()) if len(near) else -0.10
    return at


def back_of(c):
    ids = [i for f in c.base.faces["helper-tights"] for i in f]
    p = c.v[ids]
    w = c.weights[ids][:, [B[b] for b in ("pelvis", "spine_01", "spine_02", "spine_03")]].sum(1)

    def at(z):
        near = p[(abs(p[:, 2] - z) < 0.03) & (abs(p[:, 0]) < 0.09) & (w > 0.4)]
        return float(near[:, 1].max()) if len(near) else 0.10
    return at


def pads(c, surface, knees=True, elbows=False, shoulders=False, shins=False):
    for side, sign in (("l", 1), ("r", -1)):
        if knees:
            k = Vector(c.joints[f"calf_{side}"]) + Vector((0, -0.052, -0.004))
            c.hard(f"calf_{side}", lambda b, part, k=k: (
                b.shell(part, k + Vector((0, 0.055, 0)), 0.068, 0.012, (215, 325), (-48, 48), surface, axis=(0, 0, 1), steps=10, squash=(0.95, 1.05, 1.15)),
                b.hoop(part, k + Vector((0, 0.045, -0.045)), (0, 0, 1), 0.066, 0.006, "rubber", width=0.022, steps=20),
                b.hoop(part, k + Vector((0, 0.045, 0.050)), (0, 0, 1), 0.072, 0.006, "rubber", width=0.022, steps=20)))
        if shins:
            a, z = Vector(c.joints[f"calf_{side}"]), Vector(c.joints[f"foot_{side}"])
            m = a.lerp(z, 0.52) + Vector((0, -0.012, 0))
            c.hard(f"calf_{side}", lambda b, part, m=m: b.shell(part, m, 0.074, 0.010, (205, 335), (-60, 60), surface, axis=(0, 0, 1), steps=12, squash=(0.9, 1.0, 2.1)))
        if elbows:
            e = Vector(c.joints[f"lowerarm_{side}"])
            c.hard(f"lowerarm_{side}", lambda b, part, e=e: b.shell(part, e + Vector((0, 0.005, 0)), 0.056, 0.010, (20, 160), (-50, 50), surface, axis=(0, 0, 1), steps=10))
        if shoulders:
            u = Vector(c.joints[f"upperarm_{side}"])
            c.hard(f"upperarm_{side}", lambda b, part, u=u, sign=sign: (
                b.shell(part, u + Vector((sign * 0.012, 0.004, -0.012)), 0.088, 0.013, (0, 360), (18, 90), surface, axis=(sign * 0.85, 0, 0.5), steps=16, squash=(1, 1, 1)),
                b.shell(part, u + Vector((sign * 0.030, 0.004, -0.050)), 0.080, 0.010, (0, 360), (30, 82), surface, axis=(sign * 1.0, 0, 0.12), steps=16)))


def blood_and_dirt(c, mouth=1.0, hands=0.6, ground=0.5):
    m, hl, hr = c.mouth, c.tips["hand_l"], c.tips["hand_r"]

    def blood(p):
        d = np.linalg.norm((p - m) * np.array([1.0, 0.7, 0.75]))
        low = max(0, 1 - np.linalg.norm((p - m - np.array([0, -0.02, -0.14])) * np.array([1.0, 0.6, 0.55])) / 0.13)
        value = mouth * max(max(0, 1.15 - d / 0.075), low * 0.75)
        for h in (hl, hr):
            value = max(value, hands * max(0, 1.2 - np.linalg.norm(p - h) / 0.13))
        return value
    height = max(0.2, c.joints["calf_l"][2])
    return blood, lambda p: ground * max(0, 1 - p[2] / height)


def hidden_under(c, sleeve, length, hem=-0.02):
    waist = c.joints["pelvis"][2] + hem

    def covered(p, bone):
        if bone.startswith("upperarm"):
            return c.along(bone, p) < sleeve - 0.12
        if bone.startswith("lowerarm"):
            return c.along(bone, p) < sleeve - 1.12
        if bone.startswith("thigh"):
            return c.along(bone, p) < length - 0.1
        if bone.startswith("calf"):
            return c.along(bone, p) < length - 1.1
        return bone in TORSO | {"pelvis"} and p[2] < c.joints["neck_01"][2] - 0.01
    return covered


INFECTED_EYES = (1.0, 0.42, 0.06)
GAUNT = [("both/cheek/cheek-volume-decr", 1.0), ("both/cheek/cheek-bones-incr", 0.8), ("both/eyes/eye-bag-incr", 1.0), ("head/head-fat-decr", 0.8)]


def tear(c, sleeve_end=None, hem_at=None, depth=0.09):
    """Frayed edges: the closer to the hem, the more is missing."""
    def ragged(p, n):
        if hem_at is not None and p[2] < hem_at + depth and p[2] - hem_at < depth * (0.55 + 0.75 * n):
            return True
        if sleeve_end is not None:
            for side in "lr":
                bone = f"lowerarm_{side}" if sleeve_end > 1 else f"upperarm_{side}"
                t = c.along(bone, p) - (sleeve_end - 1 if sleeve_end > 1 else sleeve_end)
                if abs(p[0]) > abs(c.joints["upperarm_l"][0]) and p[0] * (1 if side == "l" else -1) > 0 and -0.4 < t < 0.1 and t > -0.34 * (0.3 + n):
                    return True
        return False
    return ragged


def leg_tear(c, end, depth=0.35):
    def ragged(p, n):
        side = "l" if p[0] > 0 else "r"
        bone = f"calf_{side}" if end > 1 else f"thigh_{side}"
        t = c.along(bone, p) - (end - 1 if end > 1 else end)
        return p[2] < c.joints["pelvis"][2] - 0.12 and t > -depth * (0.35 + 0.8 * n)
    return ragged


def build_shambler(base):
    c = Character(base, macro("male", "average", "min", "old") + GAUNT + [("head/head-age-incr", 0.5)], curl=0.45)
    c.ground()
    c.body("skin", hidden_under(c, 1.5, 2.0))
    c.mouth_parts()
    c.eyes(INFECTED_EYES)
    scalp(c, "hair_grey", 0.006, line=0.012)
    hem = c.joints["pelvis"][2] - 0.06
    shirt(c, "shirt", sleeve=1.75, hem=-0.06, holes=0.16, ragged=tear(c, 1.75, hem, 0.06), seed=3.1)
    trousers(c, "trousers", 2.0, holes=0.05, ragged=leg_tear(c, 1.95, 0.22), seed=1.7)
    shoes(c)
    c.paint(*blood_and_dirt(c))
    return c


def build_mourner(base):
    c = Character(base, macro("female", "average", "min", "old") + GAUNT, curl=0.5)
    c.ground()
    c.body("skin_pale", hidden_under(c, 0.7, 1.0))
    c.mouth_parts()
    c.eyes(INFECTED_EYES)
    c.garment("Hair", None, 0.004, "hair", group="helper-hair", target=1500, wrinkle=0.012, smooth=1, holes=0.12, seed=4.0,
              ragged=lambda p, n: p[2] < c.joints["neck_01"][2] - 0.02 - 0.08 * n)
    shirt(c, "blouse", sleeve=0.9, hem=-0.01, holes=0.14, ragged=tear(c, 0.9), seed=8.2)
    knee = c.joints["calf_l"][2]
    c.garment("Skirt", lambda p, b, w: p[2] > knee - 0.10, 0.004, "denim", group="helper-skirt", target=1300, wrinkle=0.012, smooth=1, holes=0.06, seed=2.2,
              ragged=lambda p, n: p[2] < knee - 0.02 + 0.12 * n)
    c.paint(*blood_and_dirt(c, hands=0.9, ground=0.9))
    return c


def build_sprinter(base):
    c = Character(base, macro("male", "average", "min") + GAUNT + [("mouth/mouth-scale-horiz-incr", 0.8)], curl=0.6)
    c.ground()
    c.body("skin_pale", hidden_under(c, 1.9, 1.6))
    c.mouth_parts()
    c.eyes((1.0, 0.16, 0.05), 3.0)
    hem = c.joints["pelvis"][2] - 0.03
    shirt(c, "hoodie", sleeve=1.95, hem=-0.03, offset=0.017, wrinkle=0.010, holes=0.12, ragged=tear(c, 1.95, hem, 0.05), seed=5.5, target=2600)
    trousers(c, "denim", 1.7, holes=0.12, ragged=leg_tear(c, 1.7), seed=6.1)
    middle = head_center(c)
    c.hard("head", lambda b, part: b.shell(part, middle + Vector((0, 0.022, -0.012)), 0.112, 0.012, (-35, 215), (-52, 90), "hoodie", axis=(0, -0.10, 1), steps=20, squash=(0.92, 1.12, 1.12)))
    c.paint(*blood_and_dirt(c, hands=1.0, ground=0.9))
    return c


def build_bloater(base):
    c = Character(base, macro("male", "min", "max") + [("stomach/stomach-pregnant-incr", 1.0), ("head/head-fat-incr", 0.9), ("both/eyes/eye-bag-incr", 1.0)], curl=0.35)
    c.ground()
    c.thicken(["spine_01", "spine_02"], 1.12)
    c.body("skin_sick", hidden_under(c, 0.0, 1.5), target=10500)
    c.mouth_parts()
    c.eyes((0.75, 1.0, 0.12))
    trousers(c, "trousers", 1.55, holes=0.06, ragged=leg_tear(c, 1.55), seed=2.8)
    # A vest that no longer closes.
    shirt(c, "check", sleeve=0.35, hem=0.10, offset=0.014, seed=9.0, holes=0.12,
          ragged=lambda p, n: p[1] < 0.0 and abs(p[0]) < 0.10 + 0.05 * n or p[2] < c.joints["spine_01"][2] + 0.05 * n)
    front = front_of(c)
    rng = np.random.default_rng(4)
    ids = [i for f in base.faces["helper-tights"] for i in f if c.weights[i, [B["spine_01"], B["spine_02"], B["pelvis"]]].sum() > 0.7]
    for i in rng.choice(ids, 70, replace=False):
        p = c.v[i]
        if p[1] < front(p[2]) + 0.16 and abs(p[0]) < 0.19:
            c.glow("spine_02" if p[2] > c.joints["spine_02"][2] else "spine_01", Vector(p) + Vector((0, 0.004, 0)), float(rng.uniform(0.008, 0.024)))
    c.paint(*blood_and_dirt(c, ground=1.0))
    return c


def build_screamer(base):
    c = Character(base, macro("female", "min", "min", "old", "max", 0.6) + GAUNT + [("mouth/mouth-scale-vert-incr", 1.0), ("mouth/mouth-scale-horiz-incr", 1.0)], curl=0.35)
    c.stretch("lowerarm_l", 1.16)
    c.stretch("lowerarm_r", 1.16)
    c.stretch("neck_01", 1.25)
    c.ground()
    c.body("skin_pale", hidden_under(c, 0.5, 0.8))
    c.mouth_parts()
    c.eyes((0.55, 0.85, 1.0), 3.0, scale=1.03)
    knee = c.joints["calf_l"][2]
    shirt(c, "gown", sleeve=0.65, hem=-0.03, holes=0.12, ragged=tear(c, 0.65), seed=1.1, offset=0.014)
    c.garment("Gown", lambda p, b, w: p[2] > knee - 0.28, 0.012, "gown", group="helper-skirt", target=1700, wrinkle=0.016, smooth=1, holes=0.13, seed=7.7,
              ragged=lambda p, n: p[2] < knee - 0.16 + 0.26 * n)
    c.glow("neck_01", Vector(c.mouth) + Vector((0, 0.040, -0.012)), (0.020, 0.012, 0.018))
    c.garment("Hair", None, 0.002, "hair", group="helper-hair", target=900, wrinkle=0.010, smooth=1, holes=0.38, seed=9.4)
    c.paint(*blood_and_dirt(c, mouth=1.2))
    return c


def build_riot(base):
    c = Character(base, macro("male", "max", "average") + GAUNT, curl=0.45)
    c.ground()
    c.body("skin", hidden_under(c, 2.0, 2.0))
    c.mouth_parts()
    c.eyes(INFECTED_EYES)
    shirt(c, "black", sleeve=1.95, hem=-0.05, ragged=tear(c, 1.95), holes=0.08, seed=4.4)
    trousers(c, "black", tucked=True, holes=0.08, seed=5.1)
    boots(c)
    vest(c, "webbing_dark", "armor", "webbing_dark")
    pads(c, "armor", knees=True, shoulders=True, shins=True, elbows=True)

    def helmet(b, part):
        head_shell(c, b, part, "armor", 0.118, (0, 360), (22, 90), 0.014, lift=0.014)
        head_shell(c, b, part, "armor", 0.118, (-30, 210), (-38, 24), 0.014, lift=0.014)
        # What is left of the visor.
        head_shell(c, b, part, "visor", 0.134, (222, 282), (-20, 30), 0.004, lift=0.010)
        center = head_center(c)
        b.hoop(part, center + Vector((0, 0.008, 0.052)), (0, 0, 1), 0.128, 0.010, "rubber", width=0.016, steps=40)
    c.hard("head", helmet)
    c.paint(*blood_and_dirt(c, hands=0.9))
    return c


def build_goliath(base):
    c = Character(base, macro("male", "max", "max", "young", "max", 1.0) + [("torso/torso-vshape-incr", 1.0), ("both/eyes/eye-bag-incr", 1.0), ("head/head-scale-vert-decr", 0.8)], curl=0.7)
    c.thicken(["upperarm_r", "lowerarm_r", "hand_r"], 1.75)
    c.thicken(["upperarm_l", "lowerarm_l", "hand_l"], 1.40)
    c.thicken(["spine_02", "spine_03", "neck_01", "clavicle_l", "clavicle_r"], 1.22)
    c.thicken(["spine_01", "pelvis", "thigh_l", "thigh_r", "calf_l", "calf_r"], 1.14)
    c.stretch("lowerarm_r", 1.18)
    c.stretch("upperarm_r", 1.08)
    c.ground()
    c.body("skin_dark", hidden_under(c, 0.0, 1.35), target=11000)
    c.mouth_parts()
    c.eyes((1.0, 0.18, 0.03), 3.5, scale=1.05)
    trousers(c, "trousers", 1.4, holes=0.12, ragged=leg_tear(c, 1.4), seed=3.3)
    front, back = front_of(c), back_of(c)

    def spine(b, part):
        for i in range(5):
            z = c.joints["spine_01"][2] + 0.03 + i * 0.075
            for x in (-0.055, 0.055) if i % 2 else (0,):
                y = back(z)
                b.curve(part, [((x, y - 0.03, z), 0.030), ((x * 1.4, y + 0.05, z + 0.03), 0.020), ((x * 1.8, y + 0.12, z + 0.09), 0.002)], "bone", steps=5, sides=8)
    c.hard("spine_03", spine)
    u = Vector(c.joints["upperarm_r"])

    def shoulder(b, part):
        for a, h, l in ((-0.5, 0.05, 0.17), (0.0, 0.085, 0.22), (0.55, 0.05, 0.16)):
            root = u + Vector((-0.02, a * 0.10, h))
            b.curve(part, [(root, 0.036), (root + Vector((-0.05, a * 0.06, l * 0.55)), 0.024), (root + Vector((-0.02, a * 0.12, l)), 0.002)], "bone", steps=6, sides=9)
        b.shell(part, u + Vector((-0.015, 0, -0.03)), 0.128, 0.020, (0, 360), (24, 88), "bone", axis=(-0.9, 0, 0.5), steps=14)
    c.hard("upperarm_r", shoulder)
    f, h = Vector(c.joints["lowerarm_r"]), Vector(c.joints["hand_r"])

    def forearm(b, part):
        for i in range(3):
            root = f.lerp(h, 0.25 + i * 0.25) + Vector((-0.055, 0.015, 0.01))
            b.curve(part, [(root, 0.026), (root + Vector((-0.06, 0.02, 0.03)), 0.015), (root + Vector((-0.10, 0.06, 0.05)), 0.0015)], "bone", steps=5, sides=8)
    c.hard("lowerarm_r", forearm)
    # The weak spot: a growth in the chest.
    z = c.joints["spine_03"][2] + 0.01
    surface = min(front(z), float(c.v[[i for f in base.faces["body"] for i in f if abs(c.v[i][2] - z) < 0.03 and abs(c.v[i][0]) < 0.06]][:, 1].min()))
    c.glow("spine_03", (0.02, surface + 0.004, z), (0.070, 0.042, 0.078))
    c.hard("spine_03", lambda b, part: [b.curve(part, [((0.02 + math.cos(a) * 0.082, surface + 0.030, z + math.sin(a) * 0.090), 0.020), ((0.02 + math.cos(a) * 0.080, surface - 0.020, z + math.sin(a) * 0.088), 0.014), ((0.02 + math.cos(a) * 0.045, surface - 0.048, z + math.sin(a) * 0.050), 0.0015)], "bone", steps=5, sides=8) for a in (0.3, 1.35, 2.4, 3.45, 4.5, 5.55)])
    c.paint(*blood_and_dirt(c, hands=1.0, ground=0.8))
    return c


def build_matriarch(base):
    c = Character(base, macro("female", "average", "min", "old", "max", 1.0) + GAUNT + [("mouth/mouth-scale-horiz-incr", 1.0), ("head/head-scale-vert-incr", 1.0)], curl=0.15)
    for side in "lr":
        c.stretch(f"upperarm_{side}", 1.20)
        c.stretch(f"lowerarm_{side}", 1.42)
    c.stretch("neck_01", 1.3)
    c.ground()
    c.body("skin_dark", hidden_under(c, 0.2, 1.0))
    c.mouth_parts()
    c.eyes((1.0, 0.12, 0.25), 3.5, scale=1.05)
    for side, sign in (("l", 1), ("r", -1)):
        hand, tip = Vector(c.joints[f"hand_{side}"]), Vector(c.tips[f"hand_{side}"])
        way = (tip - hand).normalized()
        across = way.cross(Vector((sign, 0, 0.3))).normalized()

        def claws(b, part, tip=tip, way=way, across=across):
            for i in range(4):
                root = tip + way * 0.060 + across * (i - 1.5) * 0.020
                b.curve(part, [(root, 0.0095), (root + way * 0.080 + across * (i - 1.5) * 0.010, 0.008), (root + way * 0.165 + across * (i - 1.5) * 0.006 + Vector((0, -0.045, 0)), 0.001)], "bone", steps=6, sides=8)
        c.hard(f"hand_{side}", claws)
    c.garment("Hair", None, 0.006, "hair", group="helper-hair", target=1700, wrinkle=0.014, smooth=1, holes=0.14, seed=4.0)
    shirt(c, "black", sleeve=0.4, hem=-0.03, holes=0.18, ragged=tear(c, 0.4), seed=1.9)
    c.garment("Dress", None, 0.012, "black", group="helper-skirt", target=2300, wrinkle=0.020, smooth=1, holes=0.15, seed=6.6,
              ragged=lambda p, n: p[2] < 0.06 + 0.42 * n)
    front, back = front_of(c), back_of(c)

    def crown(b, part):
        center = head_center(c)
        for i in range(7):
            a = math.pi * (0.08 + 0.84 * i / 6)
            out = Vector((math.cos(a), 0.25, math.sin(a)))
            b.curve(part, [(center + out * 0.095, 0.014), (center + out * 0.17, 0.010), (center + out * 0.27 + Vector((0, 0.05, 0.02)), 0.0012)], "bone", steps=5, sides=7)
    c.hard("head", crown)
    z = c.joints["spine_02"][2] + 0.02
    for i in range(3):
        c.glow("spine_02", (0, front(z + i * 0.07) + 0.004, z + i * 0.07), (0.030 - i * 0.005, 0.016, 0.022))
    c.paint(*blood_and_dirt(c, hands=1.0))
    return c


def tactical(c, cloth, web, plate, helmet_surface, visor, glow=None):
    """Combat clothes, plate carrier, helmet, gloves and boots."""
    shirt(c, cloth, sleeve=2.05, hem=-0.03, offset=0.011, wrinkle=0.007, seed=2.0, target=2400)
    trousers(c, cloth, tucked=True, offset=0.014, wrinkle=0.009, seed=3.0, target=2200)
    boots(c)
    vest(c, web, plate, web)
    pads(c, plate, knees=True, elbows=True)
    waist = c.joints["pelvis"]
    front, back = front_of(c), back_of(c)

    def belt(b, part):
        z = waist[2] + 0.055
        y0, y1 = front(z), back(z)
        b.hoop(part, (0, (y0 + y1) / 2, z), (0, 0, 1), (y1 - y0) / 2 + 0.030, 0.012, web, width=0.046, steps=40)
        b.block(part, (0.178, 0.0, z - 0.02), (0.050, 0.11, 0.10), web, bevel=0.012)
        b.block(part, (-0.178, 0.0, z - 0.02), (0.050, 0.10, 0.09), web, bevel=0.012)
        b.block(part, (0, y1 + 0.036, z + 0.01), (0.20, 0.06, 0.09), web, bevel=0.016)
    c.hard("pelvis", belt)

    def helmet(b, part):
        center = head_center(c)
        head_shell(c, b, part, helmet_surface, 0.116, (0, 360), (24, 90), 0.014, lift=0.012)
        head_shell(c, b, part, helmet_surface, 0.116, (-18, 198), (-14, 26), 0.014, lift=0.012)
        for side in (-1, 1):
            b.limb(part, [(center + Vector((side * 0.100, 0.012, -0.022)), 0.034), (center + Vector((side * 0.128, 0.012, -0.022)), 0.030)], "rubber", sides=18, bevel=0.005)
            b.block(part, center + Vector((side * 0.122, -0.005, 0.045)), (0.012, 0.085, 0.020), "rubber", bevel=0.003)
        b.block(part, center + Vector((0, -0.136, 0.072)), (0.044, 0.022, 0.040), "rubber", rotation=(-24, 0, 0), bevel=0.005)
        b.block(part, center + Vector((0, 0.140, 0.055)), (0.070, 0.024, 0.050), "rubber", rotation=(24, 0, 0), bevel=0.006)
        # Goggles or a full visor.
        if visor == "amber_glass":
            head_shell(c, b, part, "rubber", 0.106, (222, 318), (-6, 24), 0.016, lift=0.004, back=0.002, steps=14)
            head_shell(c, b, part, visor, 0.122, (227, 313), (-1, 19), 0.004, lift=0.004, back=0.002, steps=14)
        else:
            head_shell(c, b, part, visor, 0.119, (208, 332), (-44, 26), 0.010, lift=0.008, back=0.004, steps=18)
            head_shell(c, b, part, helmet_surface, 0.122, (212, 328), (-62, -34), 0.014, lift=0.006, back=0.004, steps=14)
    c.hard("head", helmet)
    if glow:
        center = head_center(c)
        for i in range(-4, 5):
            a = math.radians(270 + i * 9)
            c.glow("head", center + Vector((math.cos(a) * 0.120, math.sin(a) * 0.148 + 0.004, 0.006)), (0.011, 0.007, 0.0045))
        c.glow_color, c.glow_strength = glow, 4.0


def build_operator(base):
    c = Character(base, macro("male", "max", "average") + [("torso/torso-vshape-incr", 0.5)], curl=0.75)
    c.ground()
    head, mouth = c.joints["head"][2], c.mouth[2]
    # Balaclava and gloves are painted onto the body itself.
    c.body(lambda p, f: "black" if p.z > c.joints["neck_01"][2] - 0.02 or abs(p.x) > abs(c.joints["hand_l"][0]) - 0.09 else "skin_alive", hidden_under(c, 2.0, 2.0))
    c.eyes(surface="visor")
    tactical(c, "fatigue", "webbing", "armor_tan", "armor_tan", "amber_glass")
    back = back_of(c)
    z = c.joints["spine_03"][2] + 0.01

    def pack(b, part):
        y = back(z) + 0.105
        b.block(part, (0, y, z), (0.27, 0.13, 0.34), "webbing", bevel=0.030)
        b.block(part, (0, y + 0.070, z - 0.05), (0.20, 0.050, 0.17), "webbing", bevel=0.018)
        b.limb(part, [((-0.15, y, z + 0.20), 0.042), ((0.15, y, z + 0.20), 0.042)], "armor_tan", sides=18, bevel=0.008)
        for x in (-0.09, 0.09):
            b.block(part, (x, y + 0.045, z + 0.02), (0.024, 0.075, 0.35), "rubber", bevel=0.003)
    c.hard("spine_03", pack)
    c.paint(lambda p: 0, lambda p: 0.6 * max(0, 1 - p[2] / 0.5))
    return c


def build_vanta(base):
    c = Character(base, macro("male", "average", "average") + [("torso/torso-vshape-incr", 0.4)], curl=0.75)
    c.ground()
    c.body(lambda p, f: "black", hidden_under(c, 2.0, 2.0))
    c.eyes(surface="visor")
    tactical(c, "night", "webbing_dark", "armor", "armor", "visor", glow=(1.0, 0.10, 0.04))
    c.paint(lambda p: 0, lambda p: 0.4 * max(0, 1 - p[2] / 0.4))
    return c


def build_vanguard(base):
    """The heavy: more plate, slower."""
    c = Character(base, macro("male", "max", "max", "young", "max", 0.5) + [("torso/torso-vshape-incr", 0.6)], curl=0.75)
    c.ground()
    c.body(lambda p, f: "black", hidden_under(c, 2.0, 2.0))
    c.eyes(surface="visor")
    tactical(c, "night", "webbing_dark", "armor", "armor", "visor", glow=(1.0, 0.45, 0.05))
    pads(c, "armor_red", knees=False, shoulders=True, shins=True)
    front = front_of(c)
    z = c.joints["spine_02"][2] - 0.02
    c.hard("spine_02", lambda b, part: [b.block(part, (0, front(z - i * 0.075) - 0.052, z - i * 0.075), (0.30 - i * 0.03, 0.030, 0.070), "armor", rotation=(-6 + 5 * i, 0, 0), bevel=0.012) for i in range(3)])
    c.hard("spine_03", lambda b, part: b.shell(part, Vector(c.joints["neck_01"]) + Vector((0, -0.01, -0.02)), 0.125, 0.014, (150, 390), (-8, 34), "armor", axis=(0, 0, 1), steps=18))
    c.paint(lambda p: 0, lambda p: 0.4 * max(0, 1 - p[2] / 0.4))
    return c


def build_hostage(base):
    c = Character(base, macro("male", "average", "average", "old") + [], curl=0.35)
    c.ground()
    c.body("skin_alive", hidden_under(c, 1.6, 2.0))
    c.mouth_parts(tongue="flesh")
    c.eyes(surface="teeth")
    scalp(c, "hair_grey", 0.012, line=0.0)
    shirt(c, "white_shirt", sleeve=1.5, hem=-0.05, offset=0.018, wrinkle=0.008, seed=1.0)
    trousers(c, "trousers", 2.0, seed=2.0)
    shoes(c)
    middle = head_center(c)
    # Blindfold.
    c.hard("head", lambda b, part: b.shell(part, middle + Vector((0, 0.004, -0.018)), 0.101, 0.007, (0, 360), (-13, 12), "black", axis=(0, 0, 1), steps=30, squash=(0.86, 1.10, 1.0)))
    c.paint(lambda p: 0, lambda p: 0.6 * max(0, 1 - p[2] / 0.5))
    return c


DESIGNS = {"shambler": build_shambler, "mourner": build_mourner, "sprinter": build_sprinter, "bloater": build_bloater, "screamer": build_screamer,
           "riot": build_riot, "goliath": build_goliath, "matriarch": build_matriarch, "operator": build_operator, "vanta": build_vanta,
           "vanguard": build_vanguard, "hostage": build_hostage}


# ---------------------------------------------------------------- output

def join(objects, name):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    if len(objects) > 1:
        bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    obj.name = name
    return obj


def glow_material(color, strength):
    material = bpy.data.materials.new("Glow")
    material.use_nodes = True
    bsdf = next(n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = bsdf.inputs["Emission Color"].default_value = (*color, 1)
    bsdf.inputs["Emission Strength"].default_value = strength
    return material


def arrays(obj):
    """Triangles with positions, normals, texture coordinates and up to four weights, in the app's axes."""
    mesh = obj.data
    mesh.calc_loop_triangles()
    n = len(mesh.vertices)
    co = np.empty(n * 3)
    mesh.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    loops = np.empty(len(mesh.loop_triangles) * 3, int)
    mesh.loop_triangles.foreach_get("loops", loops)
    vertex = np.empty(len(mesh.loops), int)
    mesh.loops.foreach_get("vertex_index", vertex)
    normals = np.empty(len(mesh.loops) * 3)
    mesh.corner_normals.foreach_get("vector", normals)
    uv = np.zeros(len(mesh.loops) * 2)
    if mesh.uv_layers:
        mesh.uv_layers.active.data.foreach_get("uv", uv)
    names = [g.name for g in obj.vertex_groups]
    joints, weights = np.zeros((n, 4), int), np.zeros((n, 4))
    for v in mesh.vertices:
        best = sorted(((g.weight, B[names[g.group]]) for g in v.groups if names[g.group] in B), reverse=True)[:4]
        total = sum(w for w, _ in best) or 1
        for k, (w, j) in enumerate(best or [(1.0, 0)]):
            joints[v.index, k], weights[v.index, k] = j, w / total if best else 1

    def turned(a):
        return np.stack([-a[:, 0], a[:, 2], a[:, 1]], 1)
    return {"points": turned(co), "faces": vertex[loops].reshape(-1, 3), "normals": turned(normals.reshape(-1, 3))[loops], "uv": uv.reshape(-1, 2)[loops],
            "joints": joints, "weights": weights}


def render(path, objects, size=560, direction=(0.55, -1.0, 0.22), samples=32):
    scene = bpy.context.scene
    world = bpy.data.worlds.new("w")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.10, 0.11, 0.13, 1)
    scene.world = world
    bpy.context.view_layer.update()
    corners = [obj.matrix_world @ Vector(c) for obj in objects for c in obj.bound_box]
    low, high = (Vector([f(c[i] for c in corners) for i in range(3)]) for f in (min, max))
    middle, height = (low + high) / 2, (high - low).length
    for way, energy, color in (((0.8, -1.0, 0.9), 70, (1, 0.90, 0.78)), ((-1.2, -0.3, 0.3), 36, (0.55, 0.72, 1)), ((0.3, 1.0, 0.8), 90, (1, 0.62, 0.32))):
        light = bpy.data.objects.new("l", bpy.data.lights.new("l", "AREA"))
        light.data.energy, light.data.size, light.data.color = energy * 0.42 * height * height, height * 0.5, color
        light.location = middle + Vector(way).normalized() * height * 1.6
        light.rotation_euler = (middle - light.location).to_track_quat("-Z", "Y").to_euler()
        scene.collection.objects.link(light)
    camera = bpy.data.objects.new("c", bpy.data.cameras.new("c"))
    camera.data.lens = 70
    camera.location = middle + Vector(direction).normalized() * height * 1.95
    camera.rotation_euler = (middle - camera.location).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(camera)
    scene.camera = camera
    scene.render.engine = "CYCLES"
    scene.render.resolution_x, scene.render.resolution_y = int(size * 0.7), size
    scene.render.film_transparent = True
    scene.render.image_settings.file_format, scene.render.image_settings.color_mode = "PNG", "RGBA"
    scene.cycles.samples, scene.cycles.use_denoising = samples, False
    scene.view_settings.view_transform = "AgX"
    scene.render.filepath = os.path.abspath(path)
    bpy.ops.render.render(write_still=True)


def generate(name, base, options):
    shared.reset()
    character = DESIGNS[name](base)
    body = join(character.parts, "Body")
    glow = join(character.glow_parts, "Glow") if character.glow_parts else None
    if glow:
        glow.data.materials.clear()
        glow.data.materials.append(glow_material(character.glow_color, character.glow_strength))
        for polygon in glow.data.polygons:
            polygon.material_index = 0
    triangles = sum(len(p.vertices) - 2 for o in (body, glow) if o for p in o.data.polygons)
    if options.draft:
        print(f"{name}: {triangles} triangles")
        shown = [o for o in (body, glow) if o]
        os.makedirs(options.draft, exist_ok=True)
        render(os.path.join(options.draft, f"{name}.png"), shown)
        return
    shared.unwrap([body])
    with tempfile.TemporaryDirectory() as folder:
        shared.TEXTURE_SIZE = 2048 if name in ("operator", "goliath", "matriarch") else 1024
        shared.bake(character, [body], folder)
        data = {f"body_{k}": v for k, v in arrays(body).items()}
        if glow:
            data |= {f"glow_{k}": v for k, v in arrays(glow).items()}
            data["glow_color"] = np.array([*character.glow_color, character.glow_strength])
        joints = np.array([character.joints[b] for b in BONES])
        data["joints"] = np.stack([-joints[:, 0], joints[:, 2], joints[:, 1]], 1)
        data["names"] = np.array(BONES)
        data["parents"] = np.array([B[PARENTS[b]] if PARENTS[b] else -1 for b in BONES])
        np.savez(os.path.join(folder, "mesh.npz"), **data)
        path = os.path.abspath(os.path.join(options.out, f"{name}.usdz"))
        script = os.path.join(os.path.dirname(os.path.abspath(__file__)), "write_skinned_usdz.py")
        subprocess.run([options.usd_python, script, folder, name, path], check=True)
        if options.keep:
            os.makedirs(options.keep, exist_ok=True)
            subprocess.run(["cp", "-r", folder, os.path.join(options.keep, name)], check=True)
        print(f"{name}: {triangles} triangles, {os.path.getsize(path) / 1e6:.1f} MB")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--data", required=True, help="the anny/data/mpfb2 folder")
    parser.add_argument("--usd-python", default="python3")
    parser.add_argument("--out", default="StrikeAR/Resources/Models")
    parser.add_argument("--only", choices=DESIGNS, nargs="+")
    parser.add_argument("--draft", help="only render pictures into this folder, without baking")
    parser.add_argument("--keep", help="folder for the mesh data and textures, for posed previews")
    arguments = parser.parse_args()
    loaded = Base(arguments.data)
    for design in arguments.only or DESIGNS:
        generate(design, loaded, arguments)
