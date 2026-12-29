"""Writes one skinned character as USDZ. Called by generate_humans.py, which cannot load the USD library itself.

    python write_skinned_usdz.py FOLDER NAME OUT.usdz

FOLDER holds mesh.npz and color, roughness, metallic and normal .jpg files.
"""
import os
import sys

import numpy as np
from pxr import Gf, Sdf, Usd, UsdGeom, UsdShade, UsdSkel, UsdUtils, Vt


def texture(stage, path, file, uv, raw):
    shader = UsdShade.Shader.Define(stage, path)
    shader.CreateIdAttr("UsdUVTexture")
    shader.CreateInput("file", Sdf.ValueTypeNames.Asset).Set(file)
    shader.CreateInput("sourceColorSpace", Sdf.ValueTypeNames.Token).Set("raw" if raw else "sRGB")
    shader.CreateInput("wrapS", Sdf.ValueTypeNames.Token).Set("repeat")
    shader.CreateInput("wrapT", Sdf.ValueTypeNames.Token).Set("repeat")
    shader.CreateInput("st", Sdf.ValueTypeNames.Float2).ConnectToSource(uv.ConnectableAPI(), "result")
    return shader


def main(folder, name, out):
    data = np.load(os.path.join(folder, "mesh.npz"))
    os.chdir(folder)
    stage = Usd.Stage.CreateNew(f"{name}.usdc")
    UsdGeom.SetStageUpAxis(stage, UsdGeom.Tokens.y)
    UsdGeom.SetStageMetersPerUnit(stage, 1)
    top = "/" + name.capitalize()
    root = UsdSkel.Root.Define(stage, top)
    stage.SetDefaultPrim(root.GetPrim())

    names, parents, positions = [str(n) for n in data["names"]], data["parents"], data["joints"]
    paths = []
    for i, n in enumerate(names):
        paths.append(n if parents[i] < 0 else f"{paths[parents[i]]}/{n}")
    skeleton = UsdSkel.Skeleton.Define(stage, f"{top}/Skeleton")
    skeleton.CreateJointsAttr(paths)

    def move(v):
        return Gf.Matrix4d().SetTranslate(Gf.Vec3d(*map(float, v)))
    skeleton.CreateBindTransformsAttr(Vt.Matrix4dArray([move(p) for p in positions]))
    skeleton.CreateRestTransformsAttr(Vt.Matrix4dArray([move(p if parents[i] < 0 else p - positions[parents[i]]) for i, p in enumerate(positions)]))

    body = {k: data[f"body_{k}"] for k in ("points", "faces", "normals", "uv", "joints", "weights")}
    faces, subsets = len(body["faces"]), {}
    subsets["Surface"] = np.arange(faces)
    if "glow_points" in data:
        glow = {k: data[f"glow_{k}"] for k in body}
        subsets["Glow"] = np.arange(faces, faces + len(glow["faces"]))
        glow["faces"] = glow["faces"] + len(body["points"])
        body = {k: np.concatenate([body[k], glow[k]]) for k in body}

    mesh = UsdGeom.Mesh.Define(stage, f"{top}/Mesh")
    mesh.CreatePointsAttr(Vt.Vec3fArray.FromNumpy(body["points"].astype(np.float32)))
    mesh.CreateFaceVertexCountsAttr(Vt.IntArray.FromNumpy(np.full(len(body["faces"]), 3, np.int32)))
    mesh.CreateFaceVertexIndicesAttr(Vt.IntArray.FromNumpy(body["faces"].reshape(-1).astype(np.int32)))
    mesh.CreateNormalsAttr(Vt.Vec3fArray.FromNumpy(body["normals"].astype(np.float32)))
    mesh.SetNormalsInterpolation(UsdGeom.Tokens.faceVarying)
    mesh.CreateSubdivisionSchemeAttr(UsdGeom.Tokens.none)
    mesh.CreateDoubleSidedAttr(True)
    low, high = body["points"].min(0) - 0.4, body["points"].max(0) + 0.4
    mesh.CreateExtentAttr([Gf.Vec3f(*map(float, low)), Gf.Vec3f(*map(float, high))])
    root.CreateExtentAttr([Gf.Vec3f(*map(float, low)), Gf.Vec3f(*map(float, high))])
    st = UsdGeom.PrimvarsAPI(mesh).CreatePrimvar("st", Sdf.ValueTypeNames.TexCoord2fArray, UsdGeom.Tokens.faceVarying)
    st.Set(Vt.Vec2fArray.FromNumpy(body["uv"].astype(np.float32)))

    binding = UsdSkel.BindingAPI.Apply(mesh.GetPrim())
    binding.CreateSkeletonRel().SetTargets([skeleton.GetPath()])
    binding.CreateJointIndicesPrimvar(False, 4).Set(Vt.IntArray.FromNumpy(body["joints"].reshape(-1).astype(np.int32)))
    binding.CreateJointWeightsPrimvar(False, 4).Set(Vt.FloatArray.FromNumpy(body["weights"].reshape(-1).astype(np.float32)))
    binding.CreateGeomBindTransformAttr(Gf.Matrix4d(1))
    UsdSkel.BindingAPI.Apply(root.GetPrim())

    material = UsdShade.Material.Define(stage, f"{top}/Looks/Surface")
    surface = UsdShade.Shader.Define(stage, f"{top}/Looks/Surface/Shader")
    surface.CreateIdAttr("UsdPreviewSurface")
    uv = UsdShade.Shader.Define(stage, f"{top}/Looks/Surface/UV")
    uv.CreateIdAttr("UsdPrimvarReader_float2")
    uv.CreateInput("varname", Sdf.ValueTypeNames.String).Set("st")
    uv.CreateOutput("result", Sdf.ValueTypeNames.Float2)
    for channel, slot, kind, output in (("color", "diffuseColor", Sdf.ValueTypeNames.Color3f, "rgb"), ("roughness", "roughness", Sdf.ValueTypeNames.Float, "r"),
                                        ("metallic", "metallic", Sdf.ValueTypeNames.Float, "r"), ("normal", "normal", Sdf.ValueTypeNames.Normal3f, "rgb")):
        sampler = texture(stage, f"{top}/Looks/Surface/{channel.capitalize()}", f"{channel}.jpg", uv, channel != "color")
        if channel == "normal":
            sampler.CreateInput("scale", Sdf.ValueTypeNames.Float4).Set(Gf.Vec4f(2, 2, 2, 1))
            sampler.CreateInput("bias", Sdf.ValueTypeNames.Float4).Set(Gf.Vec4f(-1, -1, -1, 0))
        sampler.CreateOutput(output, Sdf.ValueTypeNames.Float3 if output == "rgb" else Sdf.ValueTypeNames.Float)
        surface.CreateInput(slot, kind).ConnectToSource(sampler.ConnectableAPI(), output)
    surface.CreateOutput("surface", Sdf.ValueTypeNames.Token)
    material.CreateSurfaceOutput().ConnectToSource(surface.ConnectableAPI(), "surface")
    looks = {"Surface": material}
    if "Glow" in subsets:
        color = data["glow_color"]
        looks["Glow"] = UsdShade.Material.Define(stage, f"{top}/Looks/Glow")
        shader = UsdShade.Shader.Define(stage, f"{top}/Looks/Glow/Shader")
        shader.CreateIdAttr("UsdPreviewSurface")
        shader.CreateInput("diffuseColor", Sdf.ValueTypeNames.Color3f).Set(Gf.Vec3f(*map(float, color[:3])))
        shader.CreateInput("emissiveColor", Sdf.ValueTypeNames.Color3f).Set(Gf.Vec3f(*(float(x * color[3]) for x in color[:3])))
        shader.CreateInput("roughness", Sdf.ValueTypeNames.Float).Set(0.4)
        shader.CreateOutput("surface", Sdf.ValueTypeNames.Token)
        looks["Glow"].CreateSurfaceOutput().ConnectToSource(shader.ConnectableAPI(), "surface")
    for part, indices in subsets.items():
        subset = UsdGeom.Subset.CreateGeomSubset(mesh, part, UsdGeom.Tokens.face, Vt.IntArray.FromNumpy(indices.astype(np.int32)), "materialBind")
        UsdShade.MaterialBindingAPI.Apply(subset.GetPrim()).Bind(looks[part])
    UsdShade.MaterialBindingAPI.Apply(mesh.GetPrim()).Bind(material)
    stage.GetRootLayer().Save()
    if os.path.exists(out):
        os.remove(out)
    UsdUtils.CreateNewARKitUsdzPackage(f"{name}.usdc", out)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3])
