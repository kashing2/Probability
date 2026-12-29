"""Pictures of posed characters for the menus.

Takes the folders that `generate_humans.py --keep` writes and poses from the game's own animator (joint name: rotation vector,
`_root`: position of the pelvis).

    python render_portraits.py --keep <folder> --poses <folder> --out StrikeAR/Resources/Thumbnails shambler_walk1 vanta_wind
"""
import argparse
import json
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Quaternion

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from generate_humans import glow_material, render


# y up, facing -z becomes z up, facing -y.
TO_BLENDER = Matrix(((-1, 0, 0, 0), (0, 0, 1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))


def weapon(path, place):
    """A weapon from the game, where the pose holds it."""
    before = set(bpy.data.objects)
    bpy.ops.wm.usd_import(filepath=os.path.abspath(path))
    new = [o for o in bpy.data.objects if o not in before]
    imported = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
    x, y, z, w = place[3:]
    where = Matrix.Translation(place[:3]) @ Quaternion((w, x, y, z)).to_matrix().to_4x4()
    for obj in new:
        if obj.parent is None:
            obj.matrix_world = TO_BLENDER @ where @ imported.inverted() @ obj.matrix_world
    return [o for o in new if o.type == "MESH"]


def turn(v):
    v = np.array(v, dtype=float)
    angle = np.linalg.norm(v)
    if angle < 1e-7:
        return np.eye(3)
    x, y, z = v / angle
    k = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]])
    return np.eye(3) + np.sin(angle) * k + (1 - np.cos(angle)) * k @ k


def posed(data, pose, part):
    names, joints, parents = [str(n) for n in data["names"]], data["joints"], data["parents"]
    turns, places = [], []
    for i, name in enumerate(names):
        r = turn(pose.get(name, [0, 0, 0]))
        if parents[i] < 0:
            turns.append(r)
            places.append(joints[i] + np.array(pose["_root"]))
        else:
            turns.append(turns[parents[i]] @ r)
            places.append(places[parents[i]] + turns[parents[i]] @ (joints[i] - joints[parents[i]]))
    turns, places = np.array(turns), np.array(places)
    points, bones, weights = data[f"{part}_points"], data[f"{part}_joints"], data[f"{part}_weights"]
    return np.einsum("nk,nkij,nkj->ni", weights, turns[bones], points[:, None] - joints[bones]) + np.einsum("nk,nki->ni", weights, places[bones])


def picture(folder, file):
    """An image from the kept folder, or nothing."""
    path = os.path.join(folder, file)
    return bpy.data.images.load(path) if os.path.exists(path) else None


def build(folder, data, pose, part):
    points, faces = posed(data, pose, part), data[f"{part}_faces"]
    mesh = bpy.data.meshes.new(part)
    mesh.from_pydata((points @ np.array(TO_BLENDER.to_3x3()).T).tolist(), [], faces.tolist())
    layer = mesh.uv_layers.new()
    uv = data[f"{part}_uv"].reshape(-1)
    layer.data.foreach_set("uv", uv.astype(np.float32))
    mesh.shade_smooth()
    obj = bpy.data.objects.new(part, mesh)
    bpy.context.scene.collection.objects.link(obj)
    if part == "glow":
        mesh.materials.append(glow_material(tuple(data["glow_color"][:3]), 6))
        return obj
    material = bpy.data.materials.new("body")
    material.use_nodes = True
    nodes, links = material.node_tree.nodes, material.node_tree.links
    shader = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    for file, socket, is_color in (("color.jpg", "Base Color", True), ("roughness.jpg", "Roughness", False), ("metallic.jpg", "Metallic", False)):
        node = nodes.new("ShaderNodeTexImage")
        node.image = picture(folder, file)
        if not is_color:
            node.image.colorspace_settings.name = "Non-Color"
        links.new(node.outputs["Color"], shader.inputs[socket])
    mesh.materials.append(material)
    return obj


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--keep", required=True)
    parser.add_argument("--poses", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--weapon", help="usdz to put into the hands")
    parser.add_argument("names", nargs="+")
    options = parser.parse_args()
    for name in options.names:
        kind = name.split("_")[0]
        bpy.ops.wm.read_factory_settings(use_empty=True)
        folder = os.path.join(options.keep, kind)
        data = np.load(os.path.join(folder, "mesh.npz"))
        with open(os.path.join(options.poses, name + ".json")) as file:
            pose = json.load(file)
        objects = [build(folder, data, pose, part) for part in ("body", "glow") if f"{part}_points" in data and len(data[f"{part}_points"])]
        if options.weapon and "_weapon" in pose:
            objects += weapon(options.weapon, pose["_weapon"])
        render(os.path.join(options.out, f"foe_{kind}.png"), objects, size=560, samples=40)


if __name__ == "__main__":
    main()
