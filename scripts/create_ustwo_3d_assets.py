#!/usr/bin/env python3
"""Generate bundled, stylized USDZ assets for UsTwo using Pixar USD.

Requirements for regeneration: python -m pip install usd-core pillow
The generated USDZ files are copied into the iOS app's normal resource bundle.
"""

from __future__ import annotations

import math
import random
import tempfile
from pathlib import Path

from PIL import Image, ImageFilter
from pxr import Gf, Sdf, Usd, UsdGeom, UsdShade, UsdUtils, Vt


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "ios" / "UsTwo" / "Resources" / "RealityKit"


def prim_path(path: str) -> str:
    return path.replace("-", "_")


def rotate_xyz(point: tuple[float, float, float], rotation: tuple[float, float, float]) -> tuple[float, float, float]:
    x, y, z = point
    rx, ry, rz = rotation
    cy, sy = math.cos(rz), math.sin(rz)
    x, y = x * cy - y * sy, x * sy + y * cy
    cy, sy = math.cos(ry), math.sin(ry)
    x, z = x * cy + z * sy, -x * sy + z * cy
    cy, sy = math.cos(rx), math.sin(rx)
    y, z = y * cy - z * sy, y * sy + z * cy
    return x, y, z


def create_fur_texture(path: Path, base: tuple[int, int, int], seed: int) -> None:
    """Make a low-contrast, seamless fur grain map with soft directional strokes."""
    random.seed(seed)
    size = 512
    noise = Image.effect_noise((size, size), 36).filter(ImageFilter.GaussianBlur(0.7))
    pixels = noise.load()
    image = Image.new("RGB", (size, size))
    out = image.load()
    for y in range(size):
        vertical = math.sin((y / size) * math.tau * 12 + 0.3) * 2.5
        for x in range(size):
            grain = (pixels[x, y] - 128) * 0.12 + vertical + random.uniform(-3, 3)
            out[x, y] = tuple(max(0, min(255, int(channel + grain))) for channel in base)
    image.save(path, format="JPEG", quality=82, optimize=True, progressive=True)


def make_material(
    stage: Usd.Stage,
    root: str,
    name: str,
    color: tuple[float, float, float],
    roughness: float = 0.78,
    metallic: float = 0.0,
    texture: str | None = None,
) -> UsdShade.Material:
    material_path = f"{root}/Looks/{name}"
    material = UsdShade.Material.Define(stage, material_path)
    shader = UsdShade.Shader.Define(stage, f"{material_path}/Surface")
    shader.CreateIdAttr("UsdPreviewSurface")
    shader.CreateInput("roughness", Sdf.ValueTypeNames.Float).Set(roughness)
    shader.CreateInput("metallic", Sdf.ValueTypeNames.Float).Set(metallic)
    shader.CreateInput("ior", Sdf.ValueTypeNames.Float).Set(1.46)

    if texture:
        reader = UsdShade.Shader.Define(stage, f"{material_path}/UVReader")
        reader.CreateIdAttr("UsdPrimvarReader_float2")
        reader.CreateInput("varname", Sdf.ValueTypeNames.Token).Set("st")

        tex = UsdShade.Shader.Define(stage, f"{material_path}/Texture")
        tex.CreateIdAttr("UsdUVTexture")
        tex.CreateInput("file", Sdf.ValueTypeNames.Asset).Set(Sdf.AssetPath(texture))
        tex.CreateInput("sourceColorSpace", Sdf.ValueTypeNames.Token).Set("sRGB")
        tex.CreateInput("wrapS", Sdf.ValueTypeNames.Token).Set("repeat")
        tex.CreateInput("wrapT", Sdf.ValueTypeNames.Token).Set("repeat")
        tex.CreateInput("st", Sdf.ValueTypeNames.Float2).ConnectToSource(reader.CreateOutput("result", Sdf.ValueTypeNames.Float2))
        shader.CreateInput("diffuseColor", Sdf.ValueTypeNames.Color3f).ConnectToSource(tex.CreateOutput("rgb", Sdf.ValueTypeNames.Float3))
    else:
        shader.CreateInput("diffuseColor", Sdf.ValueTypeNames.Color3f).Set(Gf.Vec3f(*color))

    material.CreateSurfaceOutput().ConnectToSource(shader.ConnectableAPI(), "surface")
    return material


def bind(prim: Usd.Prim, material: UsdShade.Material) -> None:
    UsdShade.MaterialBindingAPI(prim).Bind(material)


def add_ellipsoid(
    stage: Usd.Stage,
    path: str,
    center: tuple[float, float, float],
    radii: tuple[float, float, float],
    material: UsdShade.Material,
    rotation: tuple[float, float, float] = (0, 0, 0),
    texture_uv: bool = True,
    irregularity: float = 0.0,
    segments_u: int = 28,
    segments_v: int = 18,
) -> UsdGeom.Mesh:
    mesh = UsdGeom.Mesh.Define(stage, prim_path(path))
    points: list[Gf.Vec3f] = []
    normals: list[Gf.Vec3f] = []
    uv: list[Gf.Vec2f] = []
    indices: list[int] = []
    cx, cy, cz = center
    rx, ry, rz = radii
    for row in range(segments_v + 1):
        phi = math.pi * row / segments_v
        for col in range(segments_u + 1):
            theta = math.tau * col / segments_u
            nx = math.sin(phi) * math.cos(theta)
            ny = math.cos(phi)
            nz = math.sin(phi) * math.sin(theta)
            ripple = 1 + irregularity * math.sin(theta * 7 + phi * 2) * math.sin(phi) ** 2
            local = (nx * rx * ripple, ny * ry * ripple, nz * rz * ripple)
            px, py, pz = rotate_xyz(local, rotation)
            points.append(Gf.Vec3f(cx + px, cy + py, cz + pz))
            normal = (nx / max(rx, 1e-4), ny / max(ry, 1e-4), nz / max(rz, 1e-4))
            normal = rotate_xyz(normal, rotation)
            length = math.sqrt(sum(component * component for component in normal)) or 1
            normals.append(Gf.Vec3f(*(component / length for component in normal)))
            uv.append(Gf.Vec2f(col / segments_u, 1 - row / segments_v))

    counts: list[int] = []
    for row in range(segments_v):
        for col in range(segments_u):
            a = row * (segments_u + 1) + col
            b = a + 1
            d = (row + 1) * (segments_u + 1) + col
            c = d + 1
            if row == 0:
                indices.extend((a, c, d))
                counts.append(3)
            elif row == segments_v - 1:
                indices.extend((a, b, d))
                counts.append(3)
            else:
                indices.extend((a, b, c, d))
                counts.append(4)

    mesh.CreatePointsAttr(Vt.Vec3fArray(points))
    mesh.CreateFaceVertexCountsAttr(Vt.IntArray(counts))
    mesh.CreateFaceVertexIndicesAttr(Vt.IntArray(indices))
    mesh.CreateNormalsAttr(Vt.Vec3fArray(normals))
    mesh.SetNormalsInterpolation(UsdGeom.Tokens.vertex)
    mesh.CreateSubdivisionSchemeAttr(UsdGeom.Tokens.none)
    if texture_uv:
        st = UsdGeom.PrimvarsAPI(mesh).CreatePrimvar("st", Sdf.ValueTypeNames.TexCoord2fArray, UsdGeom.Tokens.vertex)
        st.Set(Vt.Vec2fArray(uv))
    bind(mesh.GetPrim(), material)
    return mesh


def add_tube(
    stage: Usd.Stage,
    path: str,
    points: list[tuple[float, float, float]],
    radius: float,
    material: UsdShade.Material,
    sides: int = 10,
) -> UsdGeom.Mesh:
    mesh = UsdGeom.Mesh.Define(stage, prim_path(path))
    vertices: list[Gf.Vec3f] = []
    normals: list[Gf.Vec3f] = []
    counts: list[int] = []
    indices: list[int] = []
    for idx, point in enumerate(points):
        previous = points[max(0, idx - 1)]
        following = points[min(len(points) - 1, idx + 1)]
        tangent = tuple(following[i] - previous[i] for i in range(3))
        tangent_len = math.sqrt(sum(v * v for v in tangent)) or 1
        tangent = tuple(v / tangent_len for v in tangent)
        reference = (0, 1, 0) if abs(tangent[1]) < 0.9 else (1, 0, 0)
        axis_a = (
            tangent[1] * reference[2] - tangent[2] * reference[1],
            tangent[2] * reference[0] - tangent[0] * reference[2],
            tangent[0] * reference[1] - tangent[1] * reference[0],
        )
        axis_len = math.sqrt(sum(v * v for v in axis_a)) or 1
        axis_a = tuple(v / axis_len for v in axis_a)
        axis_b = (
            tangent[1] * axis_a[2] - tangent[2] * axis_a[1],
            tangent[2] * axis_a[0] - tangent[0] * axis_a[2],
            tangent[0] * axis_a[1] - tangent[1] * axis_a[0],
        )
        local_radius = radius * (0.48 if idx in (0, len(points) - 1) else 1)
        for side in range(sides):
            angle = math.tau * side / sides
            direction = tuple(math.cos(angle) * axis_a[i] + math.sin(angle) * axis_b[i] for i in range(3))
            vertices.append(Gf.Vec3f(*(point[i] + direction[i] * local_radius for i in range(3))))
            normals.append(Gf.Vec3f(*direction))
    for ring in range(len(points) - 1):
        for side in range(sides):
            a = ring * sides + side
            b = ring * sides + (side + 1) % sides
            c = (ring + 1) * sides + (side + 1) % sides
            d = (ring + 1) * sides + side
            counts.append(4)
            indices.extend((a, b, c, d))
    mesh.CreatePointsAttr(Vt.Vec3fArray(vertices))
    mesh.CreateFaceVertexCountsAttr(Vt.IntArray(counts))
    mesh.CreateFaceVertexIndicesAttr(Vt.IntArray(indices))
    mesh.CreateNormalsAttr(Vt.Vec3fArray(normals))
    mesh.SetNormalsInterpolation(UsdGeom.Tokens.vertex)
    mesh.CreateSubdivisionSchemeAttr(UsdGeom.Tokens.none)
    bind(mesh.GetPrim(), material)
    return mesh


def add_box(
    stage: Usd.Stage,
    path: str,
    center: tuple[float, float, float],
    size: tuple[float, float, float],
    material: UsdShade.Material,
) -> UsdGeom.Cube:
    cube = UsdGeom.Cube.Define(stage, prim_path(path))
    cube.CreateSizeAttr(1)
    xform = UsdGeom.Xformable(cube)
    xform.AddTranslateOp().Set(Gf.Vec3d(*center))
    xform.AddScaleOp().Set(Gf.Vec3f(*size))
    bind(cube.GetPrim(), material)
    return cube


def add_torus(
    stage: Usd.Stage,
    path: str,
    center: tuple[float, float, float],
    major_radius: float,
    tube_radius: float,
    material: UsdShade.Material,
    segments_major: int = 40,
    segments_minor: int = 12,
) -> UsdGeom.Mesh:
    mesh = UsdGeom.Mesh.Define(stage, prim_path(path))
    vertices: list[Gf.Vec3f] = []
    normals: list[Gf.Vec3f] = []
    counts: list[int] = []
    indices: list[int] = []
    cx, cy, cz = center
    for a_idx in range(segments_major):
        a = math.tau * a_idx / segments_major
        for b_idx in range(segments_minor):
            b = math.tau * b_idx / segments_minor
            radial = major_radius + tube_radius * math.cos(b)
            vertices.append(Gf.Vec3f(cx + radial * math.cos(a), cy + tube_radius * math.sin(b), cz + radial * math.sin(a)))
            normals.append(Gf.Vec3f(math.cos(b) * math.cos(a), math.sin(b), math.cos(b) * math.sin(a)))
    for a_idx in range(segments_major):
        for b_idx in range(segments_minor):
            a = a_idx * segments_minor + b_idx
            b = a_idx * segments_minor + (b_idx + 1) % segments_minor
            c = ((a_idx + 1) % segments_major) * segments_minor + (b_idx + 1) % segments_minor
            d = ((a_idx + 1) % segments_major) * segments_minor + b_idx
            counts.append(4)
            indices.extend((a, b, c, d))
    mesh.CreatePointsAttr(Vt.Vec3fArray(vertices))
    mesh.CreateFaceVertexCountsAttr(Vt.IntArray(counts))
    mesh.CreateFaceVertexIndicesAttr(Vt.IntArray(indices))
    mesh.CreateNormalsAttr(Vt.Vec3fArray(normals))
    mesh.SetNormalsInterpolation(UsdGeom.Tokens.vertex)
    mesh.CreateSubdivisionSchemeAttr(UsdGeom.Tokens.none)
    bind(mesh.GetPrim(), material)
    return mesh


def create_stage(path: Path, root_name: str) -> tuple[Usd.Stage, str, str]:
    stage = Usd.Stage.CreateNew(str(path))
    UsdGeom.SetStageUpAxis(stage, UsdGeom.Tokens.y)
    UsdGeom.SetStageMetersPerUnit(stage, 1.0)
    root_path = f"/{root_name}"
    root = UsdGeom.Xform.Define(stage, root_path)
    stage.SetDefaultPrim(root.GetPrim())
    UsdGeom.Xform.Define(stage, f"{root_path}/Model")
    UsdGeom.Scope.Define(stage, f"{root_path}/Looks")
    return stage, root_path, f"{root_path}/Model"


def pet_asset(stage: Usd.Stage, root: str, model: str, species: str, sleeping: bool, texture_name: str) -> None:
    palettes = {
        "Cat": ((0.82, 0.43, 0.22), (218, 141, 87), (0.96, 0.84, 0.67)),
        "Dog": ((0.68, 0.46, 0.28), (190, 149, 103), (0.94, 0.85, 0.69)),
        "Rabbit": ((0.87, 0.83, 0.75), (231, 222, 208), (0.97, 0.90, 0.80)),
    }
    fur_rgb, fur_pixels, cream_rgb = palettes[species]
    fur = make_material(stage, root, "Fur", fur_rgb, roughness=0.92, texture=texture_name)
    cream = make_material(stage, root, "WarmIvory", cream_rgb, roughness=0.91)
    ear_pink = make_material(stage, root, "EarPink", (0.83, 0.42, 0.46), roughness=0.82)
    cheek_mat = make_material(stage, root, "Blush", (0.91, 0.52, 0.53), roughness=0.8)
    eye_white = make_material(stage, root, "EyeWhite", (0.98, 0.97, 0.91), roughness=0.24)
    eye_dark = make_material(stage, root, "Eye", (0.075, 0.045, 0.035), roughness=0.12)
    iris = make_material(stage, root, "Iris", (0.34, 0.19, 0.10), roughness=0.18)
    nose = make_material(stage, root, "Nose", (0.34, 0.13, 0.15) if species != "Dog" else (0.12, 0.08, 0.06), roughness=0.25)
    mouth = make_material(stage, root, "Mouth", (0.24, 0.14, 0.13), roughness=0.75)
    metal = make_material(stage, root, "BellGold", (0.82, 0.55, 0.18), roughness=0.25, metallic=0.78)
    collar = make_material(stage, root, "CollarRose", (0.54, 0.17, 0.23), roughness=0.55)
    shine = make_material(stage, root, "EyeCatchlight", (1.0, 0.98, 0.88), roughness=0.1)
    create_fur_texture(Path(stage.GetRootLayer().realPath).parent / texture_name, fur_pixels, {"Cat": 73, "Dog": 142, "Rabbit": 211}[species])

    # Soft seated silhouette: pear-shaped body, chest ruff, and oversized paws.
    add_ellipsoid(stage, f"{model}/Body", (0, -0.095, -0.005), (0.255, 0.285, 0.205), fur, irregularity=0.018)
    add_ellipsoid(stage, f"{model}/Chest", (0, -0.135, 0.143), (0.15, 0.19, 0.086), cream, irregularity=0.012)
    add_ellipsoid(stage, f"{model}/Head", (0, 0.20, 0.045), (0.285, 0.265, 0.235), fur, irregularity=0.012)

    if species == "Cat":
        for side in (-1, 1):
            rot = (0, 0, side * -0.24)
            x = side * 0.185
            add_ellipsoid(stage, f"{model}/Ear{side}", (x, 0.414, 0.045), (0.103, 0.17, 0.067), fur, rotation=rot)
            add_ellipsoid(stage, f"{model}/InnerEar{side}", (x, 0.419, 0.101), (0.056, 0.112, 0.022), ear_pink, rotation=rot)
    elif species == "Dog":
        for side in (-1, 1):
            rot = (0, 0, side * -0.48)
            add_ellipsoid(stage, f"{model}/FloppyEar{side}", (side * 0.246, 0.155, 0.055), (0.105, 0.18, 0.072), fur, rotation=rot, irregularity=0.035)
            add_ellipsoid(stage, f"{model}/MuzzlePatch{side}", (side * 0.075, 0.094, 0.242), (0.112, 0.091, 0.077), cream)
    else:
        for side in (-1, 1):
            rot = (0, 0, side * -0.09)
            add_ellipsoid(stage, f"{model}/TallEar{side}", (side * 0.105, 0.478, 0.035), (0.078, 0.225, 0.056), fur, rotation=rot, irregularity=0.02)
            add_ellipsoid(stage, f"{model}/InnerTallEar{side}", (side * 0.105, 0.48, 0.083), (0.041, 0.165, 0.018), ear_pink, rotation=rot)

    # Eyes are layered with an amber iris, dark pupil and a tiny softbox reflection.
    if sleeping:
        for side in (-1, 1):
            add_tube(stage, f"{model}/ClosedEye{side}", [(side * 0.145, 0.224, 0.255), (side * 0.098, 0.211, 0.272), (side * 0.050, 0.224, 0.255)], 0.008, mouth)
    else:
        for side in (-1, 1):
            eye_center = (side * 0.101, 0.225, 0.251)
            add_ellipsoid(stage, f"{model}/Sclera{side}", eye_center, (0.052, 0.064, 0.027), eye_white)
            add_ellipsoid(stage, f"{model}/Iris{side}", (side * 0.096, 0.223, 0.273), (0.038, 0.047, 0.018), iris)
            add_ellipsoid(stage, f"{model}/Pupil{side}", (side * 0.096, 0.223, 0.286), (0.021, 0.033, 0.012), eye_dark)
            add_ellipsoid(stage, f"{model}/Catchlight{side}", (side * 0.106, 0.242, 0.296), (0.009, 0.012, 0.006), shine)

    # Muzzle, nose, smile and cheeks vary subtly by species.
    if species == "Cat":
        add_ellipsoid(stage, f"{model}/MuzzleLeft", (-0.052, 0.097, 0.247), (0.074, 0.055, 0.051), cream)
        add_ellipsoid(stage, f"{model}/MuzzleRight", (0.052, 0.097, 0.247), (0.074, 0.055, 0.051), cream)
        nose_y = 0.137
    elif species == "Rabbit":
        add_ellipsoid(stage, f"{model}/MuzzleLeft", (-0.043, 0.105, 0.244), (0.058, 0.050, 0.045), cream)
        add_ellipsoid(stage, f"{model}/MuzzleRight", (0.043, 0.105, 0.244), (0.058, 0.050, 0.045), cream)
        nose_y = 0.143
    else:
        add_ellipsoid(stage, f"{model}/Muzzle", (0, 0.082, 0.256), (0.105, 0.072, 0.075), cream)
        nose_y = 0.13
    add_ellipsoid(stage, f"{model}/Nose", (0, nose_y, 0.309), (0.032, 0.024, 0.019), nose)
    add_tube(stage, f"{model}/MouthStem", [(0, nose_y - 0.015, 0.31), (0, 0.092, 0.31)], 0.0045, mouth, sides=8)
    add_tube(stage, f"{model}/SmileLeft", [(0, 0.092, 0.31), (-0.032, 0.078, 0.306), (-0.058, 0.091, 0.299)], 0.0045, mouth, sides=8)
    add_tube(stage, f"{model}/SmileRight", [(0, 0.092, 0.31), (0.032, 0.078, 0.306), (0.058, 0.091, 0.299)], 0.0045, mouth, sides=8)
    for side in (-1, 1):
        add_ellipsoid(stage, f"{model}/Blush{side}", (side * 0.18, 0.124, 0.221), (0.051, 0.026, 0.015), cheek_mat)

    # Delicate whiskers sit just off the muzzle so the profile reads from both sides.
    if species != "Dog":
        whisker = make_material(stage, root, "WhiskerFiber", (0.57, 0.46, 0.36), roughness=0.84)
        for side in (-1, 1):
            for row in range(3):
                y = 0.103 - row * 0.018
                start = (side * 0.17, y, 0.242)
                end = (side * (0.34 + row * 0.01), y + (1 - row) * 0.014 - 0.012, 0.208)
                mid = tuple((start[i] + end[i]) * 0.5 for i in range(3))
                add_tube(stage, f"{model}/Whisker{side}_{row}", [start, mid, end], 0.0025, whisker, sides=6)

    # Paws and small toe seams establish a grounded, toy-like silhouette.
    for side in (-1, 1):
        add_ellipsoid(stage, f"{model}/RearPaw{side}", (side * 0.174, -0.268, 0.036), (0.104, 0.072, 0.137), fur)
        add_ellipsoid(stage, f"{model}/FrontPaw{side}", (side * 0.127, -0.226, 0.174), (0.074, 0.094, 0.100), fur)
        add_tube(stage, f"{model}/ToeSeam{side}", [(side * 0.132, -0.284, 0.291), (side * 0.132, -0.251, 0.279)], 0.0032, mouth, sides=6)
    add_ellipsoid(stage, f"{model}/TailPom", (0.21, -0.163, -0.156), (0.074, 0.075, 0.075), cream if species == "Rabbit" else fur)
    if species == "Cat":
        add_tube(stage, f"{model}/Tail", [(-0.18, -0.11, -0.13), (-0.31, -0.06, -0.17), (-0.36, 0.055, -0.13), (-0.32, 0.14, -0.095)], 0.047, fur)
    elif species == "Dog":
        add_tube(stage, f"{model}/Tail", [(0.20, -0.12, -0.11), (0.30, -0.08, -0.14), (0.34, 0.015, -0.12), (0.30, 0.095, -0.09)], 0.043, fur)

    # A fitted collar and bell are modeled as separate, polished pieces.
    add_torus(stage, f"{model}/Collar", (0, -0.035, 0.04), 0.162, 0.022, collar)
    add_ellipsoid(stage, f"{model}/Bell", (0, -0.074, 0.205), (0.027, 0.032, 0.025), metal)
    add_ellipsoid(stage, f"{model}/BellGlint", (-0.008, -0.064, 0.227), (0.006, 0.009, 0.004), shine)


def tree_asset(stage: Usd.Stage, root: str, model: str) -> None:
    terra = make_material(stage, root, "Terracotta", (0.62, 0.28, 0.22), roughness=0.88)
    rim = make_material(stage, root, "PotRim", (0.76, 0.39, 0.30), roughness=0.76)
    soil = make_material(stage, root, "Soil", (0.18, 0.12, 0.085), roughness=1.0)
    bark = make_material(stage, root, "Bark", (0.29, 0.18, 0.11), roughness=0.98)
    leaf_dark = make_material(stage, root, "LeafDeep", (0.12, 0.34, 0.20), roughness=0.82)
    leaf_mid = make_material(stage, root, "LeafGreen", (0.22, 0.50, 0.28), roughness=0.79)
    leaf_light = make_material(stage, root, "LeafLight", (0.39, 0.63, 0.34), roughness=0.76)
    # Tapered pot, thick lip, visible soil and a softly faceted handmade finish.
    add_ellipsoid(stage, f"{model}/PotBody", (0, -0.29, 0), (0.155, 0.08, 0.155), terra, irregularity=0.018)
    add_torus(stage, f"{model}/PotLip", (0, -0.214, 0), 0.143, 0.021, rim)
    add_ellipsoid(stage, f"{model}/Soil", (0, -0.205, 0), (0.126, 0.012, 0.126), soil)
    add_tube(stage, f"{model}/Trunk", [(0, -0.202, 0), (-0.01, -0.03, 0), (0.008, 0.16, -0.008), (0.015, 0.30, 0.008)], 0.036, bark, sides=14)
    add_tube(stage, f"{model}/BranchLeft", [(-0.006, 0.13, 0), (-0.10, 0.22, 0), (-0.17, 0.31, 0.01)], 0.020, bark, sides=10)
    add_tube(stage, f"{model}/BranchRight", [(0.002, 0.17, 0), (0.10, 0.25, 0.015), (0.17, 0.34, 0.015)], 0.018, bark, sides=10)
    add_tube(stage, f"{model}/BranchTop", [(0.01, 0.24, 0), (-0.035, 0.31, 0), (-0.02, 0.37, 0.0)], 0.015, bark, sides=10)

    leaf_specs = [
        ((-0.15, 0.18, 0.00), (0.11, 0.085, 0.07), (0, 0, -0.38), leaf_mid),
        ((0.15, 0.20, 0.02), (0.12, 0.09, 0.072), (0, 0, 0.34), leaf_light),
        ((-0.08, 0.29, -0.01), (0.11, 0.10, 0.074), (0, 0, -0.18), leaf_light),
        ((0.08, 0.31, 0.015), (0.12, 0.095, 0.076), (0, 0, 0.24), leaf_mid),
        ((0, 0.35, -0.015), (0.10, 0.10, 0.07), (0, 0, 0.06), leaf_dark),
        ((-0.22, 0.26, 0.015), (0.085, 0.075, 0.065), (0, 0, -0.55), leaf_dark),
        ((0.22, 0.27, 0.02), (0.085, 0.08, 0.065), (0, 0, 0.53), leaf_light),
    ]
    for index, (center, scale, rotation, material) in enumerate(leaf_specs):
        add_ellipsoid(stage, f"{model}/Canopy{index}", center, scale, material, rotation=rotation, irregularity=0.035)
def room_shell_asset(stage: Usd.Stage, root: str, model: str, is_evening: bool) -> None:
    wall_color = (0.42, 0.39, 0.46) if is_evening else (0.83, 0.76, 0.67)
    glass_color = (0.20, 0.26, 0.39) if is_evening else (0.43, 0.66, 0.75)
    wall = make_material(stage, root, "WarmLimewash", wall_color, roughness=0.96)
    side_wall = make_material(stage, root, "SideLimewash", (0.77, 0.72, 0.64), roughness=0.96)
    wood = make_material(stage, root, "OakTrim", (0.43, 0.29, 0.19), roughness=0.78)
    glass_day = make_material(stage, root, "SkyGlass", glass_color, roughness=0.34)
    curtain = make_material(stage, root, "RoseCurtain", (0.69, 0.42, 0.39), roughness=0.93)
    floor_colors = [
        (0.58, 0.39, 0.26), (0.63, 0.44, 0.30), (0.55, 0.37, 0.25),
        (0.67, 0.48, 0.33), (0.59, 0.40, 0.27), (0.64, 0.45, 0.30),
    ]
    for index, color in enumerate(floor_colors):
        plank = make_material(stage, root, f"OakPlank{index}", color, roughness=0.86)
        z = -0.405 + index * 0.164
        add_box(stage, f"{model}/FloorPlank{index}", (0, -0.34, z), (1.245, 0.035, 0.165), plank)
    add_box(stage, f"{model}/BackWall", (0, 0.02, -0.50), (1.25, 0.72, 0.035), wall)
    add_box(stage, f"{model}/LeftWall", (-0.61, 0.02, 0.02), (0.035, 0.72, 1.05), side_wall)
    add_box(stage, f"{model}/BackBaseboard", (0, -0.286, -0.465), (1.20, 0.055, 0.035), wood)
    add_box(stage, f"{model}/SideBaseboard", (-0.58, -0.286, 0.02), (0.035, 0.055, 0.98), wood)
    add_box(stage, f"{model}/WindowGlass", (-0.27, 0.20, -0.475), (0.39, 0.30, 0.018), glass_day)
    add_box(stage, f"{model}/WindowVerticalBar", (-0.27, 0.20, -0.45), (0.025, 0.31, 0.025), wood)
    add_box(stage, f"{model}/WindowHorizontalBar", (-0.27, 0.20, -0.45), (0.40, 0.025, 0.025), wood)
    add_box(stage, f"{model}/CurtainLeft", (-0.50, 0.20, -0.445), (0.055, 0.34, 0.028), curtain)
    add_box(stage, f"{model}/CurtainRight", (-0.04, 0.20, -0.445), (0.055, 0.34, 0.028), curtain)


def save_usdz(stage: Usd.Stage, usdz_path: Path) -> None:
    stage.GetRootLayer().Save()
    if not UsdUtils.CreateNewUsdzPackage(stage.GetRootLayer().realPath, str(usdz_path)):
        raise RuntimeError(f"Failed to package {usdz_path.name}")
    check = Usd.Stage.Open(str(usdz_path))
    if not check or not check.GetDefaultPrim().IsValid():
        raise RuntimeError(f"Invalid USDZ package: {usdz_path.name}")
    geometry_count = sum(1 for prim in check.Traverse() if prim.IsA(UsdGeom.Gprim))
    if geometry_count < 3:
        raise RuntimeError(f"USDZ unexpectedly has only {geometry_count} geometry parts: {usdz_path.name}")
    for prim in check.Traverse():
        for attr in prim.GetAttributes():
            asset = attr.Get()
            if isinstance(asset, Sdf.AssetPath) and asset.path and not asset.resolvedPath:
                raise RuntimeError(f"Unresolved packaged asset {asset.path!r} in {usdz_path.name}")
    print(f"{usdz_path.name}: {usdz_path.stat().st_size:,} bytes, {geometry_count} geometry parts")


def generate_assets() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="ustwo-usdz-") as work:
        temp = Path(work)
        for species in ("Cat", "Dog", "Rabbit"):
            for sleeping in (False, True):
                name = f"UstwoPet{species}{'Sleep' if sleeping else 'Awake'}"
                usda = temp / f"{name}.usdc"
                texture = f"{species.lower()}_fur.jpg"
                stage, root, model = create_stage(usda, name)
                pet_asset(stage, root, model, species, sleeping, texture)
                save_usdz(stage, OUT / f"{name}.usdz")

        tree_usda = temp / "UstwoLoveTree.usdc"
        stage, root, model = create_stage(tree_usda, "UstwoLoveTree")
        tree_asset(stage, root, model)
        save_usdz(stage, OUT / "UstwoLoveTree.usdz")

        for is_evening, name in ((False, "UstwoRoomShellDay"), (True, "UstwoRoomShellEvening")):
            room_usda = temp / f"{name}.usdc"
            stage, root, model = create_stage(room_usda, name)
            room_shell_asset(stage, root, model, is_evening)
            save_usdz(stage, OUT / f"{name}.usdz")


if __name__ == "__main__":
    generate_assets()
