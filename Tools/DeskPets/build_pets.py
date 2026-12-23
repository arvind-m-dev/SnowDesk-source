# Original SnowDesk desk pets: Copper the dog and Ember the fox.
# Connected bodies, readable faces, and living clips. Existing cats are not touched.
# Run: bash build.sh

import json
import math
import os
from mathutils import Vector
from mathutils.kdtree import KDTree

import bmesh
import bpy
from bpy_extras import anim_utils

ROOT = os.path.dirname(os.path.abspath(__file__))
PACKS = os.path.join(ROOT, "packs")
PREV = os.path.join(ROOT, "previews")


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def _set_input(bsdf, names, value):
    for name in names:
        if name in bsdf.inputs:
            bsdf.inputs[name].default_value = value
            return


def mat(name, color, rough=0.55, coat=0.0, sss=0.0, emit=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Roughness"].default_value = rough
    _set_input(bsdf, ("Coat Weight", "Clearcoat"), coat)
    _set_input(bsdf, ("Coat Roughness", "Clearcoat Roughness"), 0.08)
    _set_input(bsdf, ("Subsurface Weight", "Subsurface"), sss)
    if emit > 0:
        _set_input(bsdf, ("Emission Color", "Emission"), (*color, 1.0))
        _set_input(bsdf, ("Emission Strength",), emit)
    m.diffuse_color = (*color, 1.0)
    return m


def link(obj):
    bpy.context.scene.collection.objects.link(obj)
    return obj


def select_only(obj):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def apply_trs(obj):
    select_only(obj)
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)


def shade(obj):
    select_only(obj)
    bpy.ops.object.shade_smooth()
    mesh = obj.data
    if hasattr(mesh, "use_auto_smooth"):
        mesh.use_auto_smooth = True
        mesh.auto_smooth_angle = math.radians(60)


def mesh_from_bm(name, bm, material):
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    link(obj)
    if material:
        mesh.materials.append(material)
    shade(obj)
    return obj


def uv_sphere(name, loc, scale, material, segments=28, rings=16):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segments, v_segments=rings, radius=1.0)
    obj = mesh_from_bm(name, bm, material)
    obj.location = loc
    obj.scale = scale
    apply_trs(obj)
    return obj


def cone(name, loc, radius, depth, rot, material, verts=18, tip=0.004):
    bm = bmesh.new()
    bmesh.ops.create_cone(
        bm, cap_ends=True, cap_tris=False, segments=verts,
        radius1=radius, radius2=tip, depth=depth,
    )
    obj = mesh_from_bm(name, bm, material)
    obj.location = loc
    obj.rotation_euler = rot
    apply_trs(obj)
    return obj


def _frame(tangent):
    t = tangent.normalized()
    up = Vector((0.0, 0.0, 1.0))
    if abs(t.dot(up)) > 0.92:
        up = Vector((0.0, 1.0, 0.0))
    side = t.cross(up).normalized()
    up2 = side.cross(t).normalized()
    return side, up2


def sweep(name, sections, material, sides=18):
    """sections: (x, y, z, radius_y, radius_z) along a spine."""
    bm = bmesh.new()
    rings = []
    pts = [Vector((s[0], s[1], s[2])) for s in sections]
    for i, sec in enumerate(sections):
        if i == 0:
            tangent = pts[1] - pts[0]
        elif i == len(sections) - 1:
            tangent = pts[-1] - pts[-2]
        else:
            tangent = pts[i + 1] - pts[i - 1]
        side, up = _frame(tangent)
        ring = []
        for k in range(sides):
            a = (k / sides) * math.tau
            offset = side * (math.cos(a) * sec[3]) + up * (math.sin(a) * sec[4])
            ring.append(bm.verts.new(pts[i] + offset))
        rings.append(ring)
    for i in range(len(rings) - 1):
        for k in range(sides):
            bm.faces.new((
                rings[i][k],
                rings[i][(k + 1) % sides],
                rings[i + 1][(k + 1) % sides],
                rings[i + 1][k],
            ))
    bm.faces.new(rings[0])
    bm.faces.new(list(reversed(rings[-1])))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return mesh_from_bm(name, bm, material)


def whisker(name, loc, length, rot, material):
    return cone(name, loc, 0.0026, length, rot, material, verts=6, tip=0.0006)


def polish(obj, voxel=0.007, smooth_iter=14):
    select_only(obj)
    remesh = obj.modifiers.new("Remesh", "REMESH")
    remesh.mode = "VOXEL"
    remesh.voxel_size = voxel
    bpy.ops.object.modifier_apply(modifier=remesh.name)
    smooth = obj.modifiers.new("Smooth", "SMOOTH")
    smooth.factor = 0.55
    smooth.iterations = smooth_iter
    bpy.ops.object.modifier_apply(modifier=smooth.name)
    shade(obj)
    return obj


def metaball_mesh(name, blobs, material, resolution=0.012, voxel=0.007):
    mb = bpy.data.metaballs.new(name)
    mb.resolution = resolution
    mb.render_resolution = resolution
    mb.threshold = 0.32
    obj = bpy.data.objects.new(name, mb)
    link(obj)
    for blob in blobs:
        el = mb.elements.new()
        el.type = blob.get("type", "ELLIPSOID")
        el.co = blob["co"]
        el.radius = blob["r"]
        el.stiffness = blob.get("stiff", 2.0)
        if el.type == "ELLIPSOID":
            el.size_x = blob.get("sx", 1.0)
            el.size_y = blob.get("sy", 1.0)
            el.size_z = blob.get("sz", 1.0)
    bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get()
    evaluated = obj.evaluated_get(dg)
    baked = bpy.data.meshes.new_from_object(evaluated)
    mesh = bpy.data.objects.new(name, baked)
    link(mesh)
    bpy.data.objects.remove(obj, do_unlink=True)
    if name in bpy.data.metaballs:
        bpy.data.metaballs.remove(mb)
    mesh.data.materials.clear()
    if material:
        mesh.data.materials.append(material)
    polish(mesh, voxel=voxel)
    return mesh


def paint_regions(obj, coat, belly, spec):
    obj.data.materials.clear()
    obj.data.materials.append(coat)
    obj.data.materials.append(belly)
    z_cut = spec["belly_z"]
    x0, x1 = spec["belly_x"]
    bib_x = spec.get("bib_x", 0.18)
    for poly in obj.data.polygons:
        c = poly.center
        n = poly.normal
        on_leg = abs(c.y) > 0.055 and c.z < spec.get("leg_join_z", 0.34)
        belly_face = (not on_leg) and c.z < z_cut and x0 < c.x < x1 and abs(c.y) < 0.11 and n.z < 0.25
        bib_face = (not on_leg) and c.x > bib_x and c.z < spec["head_at"][2] - 0.04 and n.x > -0.15 and c.z < z_cut + 0.08
        if belly_face or bib_face:
            poly.material_index = 1


def add_bone(eb, name, head, tail, parent=None):
    bone = eb.new(name)
    bone.head = Vector(head)
    bone.tail = Vector(tail)
    if parent:
        bone.parent = eb[parent]
        bone.use_connect = False
    return bone


def build_armature(spec):
    bpy.ops.object.armature_add(location=(0, 0, 0))
    arm = bpy.context.active_object
    arm.name = spec["name"]
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm.data.edit_bones
    eb.remove(eb["Bone"])
    b = spec["bones"]
    add_bone(eb, "root", b["root"][0], b["root"][1])
    add_bone(eb, "spine", b["spine"][0], b["spine"][1], "root")
    add_bone(eb, "chest", b["chest"][0], b["chest"][1], "spine")
    add_bone(eb, "neck", b["neck"][0], b["neck"][1], "chest")
    add_bone(eb, "head", b["head"][0], b["head"][1], "neck")
    add_bone(eb, "jaw", b["jaw"][0], b["jaw"][1], "head")
    add_bone(eb, "tail1", b["tail1"][0], b["tail1"][1], "spine")
    add_bone(eb, "tail2", b["tail2"][0], b["tail2"][1], "tail1")
    add_bone(eb, "tail3", b["tail3"][0], b["tail3"][1], "tail2")
    add_bone(eb, "earL", b["earL"][0], b["earL"][1], "head")
    add_bone(eb, "earR", b["earR"][0], b["earR"][1], "head")
    add_bone(eb, "lidL", b["lidL"][0], b["lidL"][1], "head")
    add_bone(eb, "lidR", b["lidR"][0], b["lidR"][1], "head")
    y = spec["leg_y"]
    for side, sy in (("L", y), ("R", -y)):
        add_bone(eb, f"legF{side}U", (b["legF"], sy, b["shoulder"]), (b["legF"], sy, b["knee"]), "chest")
        add_bone(eb, f"legF{side}L", (b["legF"], sy, b["knee"]), (b["legF"] + 0.01, sy, 0.055), f"legF{side}U")
        add_bone(eb, f"pawF{side}", (b["legF"] + 0.01, sy, 0.055), (b["legF"] + 0.08, sy, 0.028), f"legF{side}L")
        add_bone(eb, f"legB{side}U", (b["legB"], sy, b["hip"]), (b["legB"] - 0.012, sy, b["hock"]), "root")
        add_bone(eb, f"legB{side}L", (b["legB"] - 0.012, sy, b["hock"]), (b["legB"], sy, 0.055), f"legB{side}U")
        add_bone(eb, f"pawB{side}", (b["legB"], sy, 0.055), (b["legB"] + 0.07, sy, 0.028), f"legB{side}L")
    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


def skin_rigid(obj, arm, bone):
    group = obj.vertex_groups.new(name=bone)
    group.add(list(range(len(obj.data.vertices))), 1.0, "REPLACE")
    mod = obj.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
    obj.parent = arm


def skin_spine(obj, arm):
    groups = {name: obj.vertex_groups.new(name=name) for name in ("root", "spine", "chest", "neck", "head")}
    xs = [v.co.x for v in obj.data.vertices]
    xmin, xmax = min(xs), max(xs)
    span = max(0.001, xmax - xmin)
    for v in obj.data.vertices:
        t = (v.co.x - xmin) / span
        weights = {"root": 0.0, "spine": 0.0, "chest": 0.0, "neck": 0.0, "head": 0.0}
        if t < 0.26:
            weights["root"] = 1.0 - t / 0.26
            weights["spine"] = t / 0.26
        elif t < 0.48:
            u = (t - 0.26) / 0.22
            weights["spine"] = 1.0 - u
            weights["chest"] = u
        elif t < 0.64:
            u = (t - 0.48) / 0.16
            weights["chest"] = 1.0 - u
            weights["neck"] = u
        elif t < 0.78:
            u = (t - 0.64) / 0.14
            weights["neck"] = 1.0 - u
            weights["head"] = u
        else:
            weights["head"] = 1.0
        for name, weight in weights.items():
            if weight > 0:
                groups[name].add([v.index], weight, "REPLACE")
    mod = obj.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
    obj.parent = arm


def skin_leg(obj, arm, upper, lower, paw, z_shoulder, z_knee, z_paw=0.05):
    gu = obj.vertex_groups.new(name=upper)
    gl = obj.vertex_groups.new(name=lower)
    gp = obj.vertex_groups.new(name=paw)
    for v in obj.data.vertices:
        z = v.co.z
        if z >= z_knee + 0.02:
            t = min(1.0, (z - (z_knee + 0.02)) / max(0.001, z_shoulder - z_knee))
            gu.add([v.index], 0.35 + 0.65 * t, "REPLACE")
            gl.add([v.index], 0.65 * (1.0 - t), "REPLACE")
        elif z >= z_paw + 0.02:
            t = (z - (z_paw + 0.02)) / max(0.001, (z_knee + 0.02) - (z_paw + 0.02))
            gl.add([v.index], 0.45 + 0.55 * t, "REPLACE")
            gp.add([v.index], 0.55 * (1.0 - t), "REPLACE")
        else:
            gp.add([v.index], 1.0, "REPLACE")
    mod = obj.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
    obj.parent = arm


def join_meshes(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objs:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    body = bpy.context.active_object
    body.name = name
    return body


def skin_animal(obj, arm, spec):
    names = [
        "root", "spine", "chest", "neck", "head",
        "tail1", "tail2", "tail3",
        "legFLU", "legFLL", "pawFL", "legFRU", "legFRL", "pawFR",
        "legBLU", "legBLL", "pawBL", "legBRU", "legBRL", "pawBR",
    ]
    groups = {name: obj.vertex_groups.new(name=name) for name in names}
    b = spec["bones"]
    y = spec["leg_y"]
    xs = [v.co.x for v in obj.data.vertices]
    xmin, xmax = min(xs), max(xs)
    span = max(0.001, xmax - xmin)
    tail_x = spec.get("tail_start", -0.24)

    def add(name, index, weight):
        if weight > 0.001:
            groups[name].add([index], weight, "REPLACE")

    for v in obj.data.vertices:
        x, yy, z = v.co
        # Tail: behind the rump and not a hind leg.
        if x < tail_x and abs(yy) < 0.11 and z > 0.30:
            t = min(1.0, max(0.0, (tail_x - x) / max(0.001, tail_x - xmin)))
            if t < 0.38:
                add("tail1", v.index, 1.0 - t / 0.38)
                add("tail2", v.index, t / 0.38)
            elif t < 0.72:
                u = (t - 0.38) / 0.34
                add("tail2", v.index, 1.0 - u)
                add("tail3", v.index, u)
            else:
                add("tail3", v.index, 1.0)
            continue
        # Legs: close to a leg column and below the belly.
        leg = None
        if z < spec.get("leg_join_z", 0.34) and abs(yy) > 0.035:
            front = abs(x - b["legF"]) < 0.09
            hind = abs(x - b["legB"]) < 0.09
            side = "L" if yy > 0 else "R"
            if front:
                leg = ("F", side)
            elif hind:
                leg = ("B", side)
        if leg:
            kind, side = leg
            upper = f"leg{kind}{side}U"
            lower = f"leg{kind}{side}L"
            paw = f"paw{kind}{side}"
            knee = b["knee"] if kind == "F" else b["hock"]
            shoulder = b["shoulder"] if kind == "F" else b["hip"]
            if z >= knee + 0.02:
                t = min(1.0, (z - (knee + 0.02)) / max(0.001, shoulder - knee))
                add(upper, v.index, 0.40 + 0.60 * t)
                add(lower, v.index, 0.60 * (1.0 - t))
            elif z >= 0.07:
                t = (z - 0.07) / max(0.001, (knee + 0.02) - 0.07)
                add(lower, v.index, 0.45 + 0.55 * t)
                add(paw, v.index, 0.55 * (1.0 - t))
            else:
                add(paw, v.index, 1.0)
            continue
        t = (x - xmin) / span
        if t < 0.26:
            add("root", v.index, 1.0 - t / 0.26)
            add("spine", v.index, t / 0.26)
        elif t < 0.48:
            u = (t - 0.26) / 0.22
            add("spine", v.index, 1.0 - u)
            add("chest", v.index, u)
        elif t < 0.64:
            u = (t - 0.48) / 0.16
            add("chest", v.index, 1.0 - u)
            add("neck", v.index, u)
        elif t < 0.78:
            u = (t - 0.64) / 0.14
            add("neck", v.index, 1.0 - u)
            add("head", v.index, u)
        else:
            add("head", v.index, 1.0)
    mod = obj.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
    obj.parent = arm


def skin_tail(obj, arm):
    groups = {name: obj.vertex_groups.new(name=name) for name in ("tail1", "tail2", "tail3")}
    xs = [v.co.x for v in obj.data.vertices]
    xmin, xmax = min(xs), max(xs)
    span = max(0.001, xmax - xmin)
    for v in obj.data.vertices:
        t = (xmax - v.co.x) / span
        weights = {"tail1": 0.0, "tail2": 0.0, "tail3": 0.0}
        if t < 0.38:
            weights["tail1"] = 1.0 - t / 0.38
            weights["tail2"] = t / 0.38
        elif t < 0.72:
            u = (t - 0.38) / 0.34
            weights["tail2"] = 1.0 - u
            weights["tail3"] = u
        else:
            weights["tail3"] = 1.0
        for name, weight in weights.items():
            if weight > 0:
                groups[name].add([v.index], weight, "REPLACE")
    mod = obj.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
    obj.parent = arm


def add_part(parts, obj, bone, arm):
    skin_rigid(obj, arm, bone)
    parts.append(obj)
    return obj


def _copy_weights(src, dst):
    tree = KDTree(len(src.data.vertices))
    for vert in src.data.vertices:
        tree.insert(vert.co, vert.index)
    tree.balance()
    dst.vertex_groups.clear()
    groups = {group.index: dst.vertex_groups.new(name=group.name) for group in src.vertex_groups}
    src_groups = {group.index: group for group in src.vertex_groups}
    for vert in dst.data.vertices:
        _co, index, _dist = tree.find(vert.co)
        src_vert = src.data.vertices[index]
        if not src_vert.groups:
            continue
        for assignment in src_vert.groups:
            group = groups.get(assignment.group)
            if group is not None and assignment.weight > 0.001:
                group.add([vert.index], assignment.weight, "REPLACE")
    if src.modifiers.get("Armature"):
        mod = dst.modifiers.new("Armature", "ARMATURE")
        mod.object = src.modifiers["Armature"].object
        dst.parent = src.parent


def _add_fur_dome(bm, center, direction, length, width, sides=7):
    """Flattened dome tuft — reads as fuzz, not spikes, in USDZ."""
    side, up = _frame(direction)
    ring = []
    for k in range(sides):
        a = (k / sides) * math.tau
        ring.append(bm.verts.new(center + side * (math.cos(a) * width) + up * (math.sin(a) * width)))
    tip = bm.verts.new(center + direction * length)
    for k in range(sides):
        bm.faces.new((ring[k], ring[(k + 1) % sides], tip))


def add_fur(src, arm, material, count, length, seed=1, flow=(-0.55, 0.0, -0.15), max_x=None):
    """Short dome tufts that export with the USDZ. Hair particles do not."""
    faces = [poly for poly in src.data.polygons if poly.area > 1e-6]
    if not faces:
        return None
    rng = seed * 1103515245 + 12345

    def rand():
        nonlocal rng
        rng = (1103515245 * rng + 12345) & 0x7FFFFFFF
        return rng / 0x7FFFFFFF

    bm = bmesh.new()
    flow_v = Vector(flow)
    made = 0
    attempts = 0
    while made < count and attempts < count * 10:
        attempts += 1
        poly = faces[int(rand() * len(faces)) % len(faces)]
        normal = poly.normal.normalized()
        if normal.z < 0.12:
            continue
        if max_x is not None and poly.center.x > max_x:
            continue
        center = poly.center + normal * 0.0012
        direction = (normal * 0.65 + flow_v * 0.35).normalized()
        length_i = length * (0.35 + 0.25 * rand())
        width = length * (1.15 + 0.45 * rand())
        _add_fur_dome(bm, center, direction, length_i, width)
        made += 1
    if made == 0:
        bm.free()
        return None
    fur = mesh_from_bm(src.name + "Fur", bm, material)
    _copy_weights(src, fur)
    if fur.parent is None:
        fur.parent = arm
    return fur


def spine_blobs(points):
    blobs = []
    for x, y, z, r in points:
        blobs.append({"co": (x, y, z), "r": r, "sx": 1.12, "sy": 0.98, "sz": 0.98, "stiff": 2.0})
    return blobs


def make_leg(name, x, y, z_top, z_knee, thick, coat, sock=None):
    zs = [z_top + 0.04, z_top + 0.01, z_top - 0.03, (z_top + z_knee) * 0.5, z_knee + 0.02, z_knee - 0.03, 0.10, 0.062]
    rs = [0.072, 0.064, 0.056, 0.050, 0.046, 0.040, 0.038, 0.040]
    blobs = []
    for z, r in zip(zs, rs):
        blobs.append({"co": (x + (0.012 if z < 0.12 else 0.0), y, z), "r": r * thick * 1.08, "sx": 1.04, "sy": 0.96, "sz": 1.18, "stiff": 2.1})
    obj = metaball_mesh(name, blobs, coat, resolution=0.010, voxel=0.0055)
    if sock:
        obj.data.materials.append(sock)
        for poly in obj.data.polygons:
            if poly.center.z < z_knee * 0.78:
                poly.material_index = 1
    return obj


def make_paw(name, loc, scale, material):
    paw = uv_sphere(name, loc, scale, material, 18, 12)
    return paw


def build_pet(spec, arm):
    coat, belly, dark = spec["_coat"], spec["_belly"], spec["_dark"]
    paw_m, inner = spec["_paw"], spec["_inner"]
    nose_m, eye_w = spec["_nose"], spec["_eye"]
    iris_m, pupil_m = spec["_iris"], spec["_pupil"]
    catch, pad, whisk = spec["_catch"], spec["_pad"], spec["_whisk"]
    parts = []
    b = spec["bones"]
    y = spec["leg_y"]
    thick = spec["leg_thick"]

    body = metaball_mesh(spec["name"] + "Body", spec["body_blobs"], coat, resolution=0.011, voxel=0.0065)
    paint_regions(body, coat, belly, spec)
    skin_spine(body, arm)
    parts.append(body)

    add_part(parts, uv_sphere("nose", spec["nose_at"], spec["nose_s"], nose_m, 16, 10), "head", arm)
    add_part(parts, uv_sphere("chin", spec["chin_at"], spec["chin"], belly, 14, 10), "head", arm)

    if spec["floppy_ears"]:
        for side, sy, roll in (("L", 1.0, 0.42), ("R", -1.0, -0.42)):
            ear = uv_sphere(
                f"ear{side}",
                (spec["head_at"][0] - 0.02, sy * spec["ear_y"], spec["head_at"][2] - 0.02),
                spec["ear"],
                dark,
                20,
                12,
            )
            ear.rotation_euler = (roll, 0.18, 0.08)
            apply_trs(ear)
            add_part(parts, ear, f"ear{side}", arm)
            inn = uv_sphere(
                f"earIn{side}",
                (spec["head_at"][0] - 0.008, sy * (spec["ear_y"] + 0.006), spec["head_at"][2] - 0.03),
                spec["ear_in"],
                inner,
                16,
                10,
            )
            inn.rotation_euler = (roll, 0.18, 0.08)
            apply_trs(inn)
            add_part(parts, inn, f"ear{side}", arm)
    else:
        for side, sy, tilt in (("L", 1.0, 0.12), ("R", -1.0, -0.12)):
            add_part(
                parts,
                cone(
                    f"ear{side}",
                    (spec["head_at"][0] - 0.01, sy * spec["ear_y"], spec["head_at"][2] + spec["ear_h"] * 0.38),
                    spec["ear_r"],
                    spec["ear_h"],
                    (tilt, 0, 0),
                    coat,
                ),
                f"ear{side}",
                arm,
            )
            add_part(
                parts,
                cone(
                    f"earIn{side}",
                    (spec["head_at"][0] + 0.010, sy * spec["ear_y"] * 0.92, spec["head_at"][2] + spec["ear_h"] * 0.34),
                    spec["ear_r"] * 0.52,
                    spec["ear_h"] * 0.70,
                    (tilt, 0, 0),
                    inner,
                ),
                f"ear{side}",
                arm,
            )
            add_part(
                parts,
                cone(
                    f"earTip{side}",
                    (spec["head_at"][0] - 0.01, sy * spec["ear_y"], spec["head_at"][2] + spec["ear_h"] * 0.78),
                    spec["ear_r"] * 0.34,
                    spec["ear_h"] * 0.26,
                    (tilt, 0, 0),
                    dark,
                ),
                f"ear{side}",
                arm,
            )

    for side, sy in (("L", 1.0), ("R", -1.0)):
        eye_y = sy * spec["eye_y"]
        eye_r = spec["eye"][1]
        add_part(parts, uv_sphere(f"eyeRim{side}", (spec["eye_x"] - 0.006, eye_y, spec["eye_z"]), (spec["eye"][0] * 1.08, spec["eye"][1] * 1.06, spec["eye"][2] * 1.08), pupil_m, 18, 12), "head", arm)
        add_part(parts, uv_sphere(f"eye{side}", (spec["eye_x"], eye_y, spec["eye_z"]), spec["eye"], eye_w, 22, 14), "head", arm)
        add_part(parts, uv_sphere(f"iris{side}", (spec["eye_x"] + 0.010, eye_y + sy * eye_r * 0.72, spec["eye_z"]), spec["iris"], iris_m, 16, 10), "head", arm)
        add_part(parts, uv_sphere(f"pupil{side}", (spec["eye_x"] + 0.014, eye_y + sy * eye_r * 0.86, spec["eye_z"]), spec["pupil"], pupil_m, 12, 8), "head", arm)
        add_part(parts, uv_sphere(f"catchA{side}", (spec["eye_x"] + 0.020, eye_y + sy * eye_r * 0.96, spec["eye_z"] + 0.010), (0.008, 0.006, 0.008), catch, 8, 6), "head", arm)
        add_part(parts, uv_sphere(f"catchB{side}", (spec["eye_x"] + 0.008, eye_y + sy * eye_r * 0.92, spec["eye_z"] - 0.008), (0.004, 0.003, 0.004), catch, 8, 6), "head", arm)
        lid = uv_sphere(f"lid{side}", (spec["eye_x"] + 0.002, eye_y + sy * 0.004, spec["eye_z"] + 0.028), spec["lid"], coat, 14, 10)
        add_part(parts, lid, f"lid{side}", arm)

    for side, sy in (("L", 1.0), ("R", -1.0)):
        for k in range(3):
            loc = (spec["muzzle_at"][0] - 0.01, sy * 0.048, spec["muzzle_at"][2] - 0.008 + k * 0.010)
            rot = (sy * math.radians(10), math.radians(84), sy * math.radians(18 + k * 14))
            add_part(parts, whisker(f"whisk{side}{k}", loc, spec["whisk_len"], rot, whisk), "head", arm)

    sock = dark if spec.get("socks") else None
    for side, sy in (("L", y), ("R", -y)):
        tag = "L" if sy > 0 else "R"
        fx, bx = b["legF"], b["legB"]
        front = make_leg(f"legF{tag}", fx, sy, b["shoulder"] + 0.02, b["knee"], thick, coat, sock)
        skin_leg(front, arm, f"legF{tag}U", f"legF{tag}L", f"pawF{tag}", b["shoulder"], b["knee"])
        parts.append(front)
        add_part(parts, make_paw(f"pawF{tag}", (fx + 0.026, sy, 0.034), spec["paw"], paw_m), f"pawF{tag}", arm)
        add_part(parts, uv_sphere(f"padF{tag}", (fx + 0.026, sy, 0.016), spec["pad_s"], pad, 10, 8), f"pawF{tag}", arm)
        for t, dy in enumerate((-0.016, 0.0, 0.016)):
            add_part(parts, uv_sphere(f"toeF{tag}{t}", (fx + 0.058, sy + dy, 0.026), spec["toe"], paw_m, 10, 8), f"pawF{tag}", arm)

        hind = make_leg(f"legB{tag}", bx, sy, b["hip"] + 0.02, b["hock"], thick * 1.06, coat, sock)
        skin_leg(hind, arm, f"legB{tag}U", f"legB{tag}L", f"pawB{tag}", b["hip"], b["hock"])
        parts.append(hind)
        add_part(parts, make_paw(f"pawB{tag}", (bx + 0.022, sy, 0.034), spec["paw"], paw_m), f"pawB{tag}", arm)
        add_part(parts, uv_sphere(f"padB{tag}", (bx + 0.022, sy, 0.016), spec["pad_s"], pad, 10, 8), f"pawB{tag}", arm)
        for t, dy in enumerate((-0.016, 0.0, 0.016)):
            add_part(parts, uv_sphere(f"toeB{tag}{t}", (bx + 0.052, sy + dy, 0.026), spec["toe"], paw_m, 10, 8), f"pawB{tag}", arm)

    tail = metaball_mesh("tail", spec["tail_blobs"], coat, resolution=0.010, voxel=0.0055)
    if spec.get("tail_tip"):
        tail.data.materials.append(spec["_tail_tip"])
        for poly in tail.data.polygons:
            if poly.center.x < spec["tail_tip_x"]:
                poly.material_index = 1
    skin_tail(tail, arm)
    parts.append(tail)

    fur_mat = spec["_fur"]
    body_fur = add_fur(
        body, arm, fur_mat, spec.get("fur_body", 980), spec.get("fur_len", 0.028),
        seed=11, max_x=spec.get("fur_body_max_x", 0.26),
    )
    if body_fur:
        parts.append(body_fur)
    tail_fur = add_fur(tail, arm, fur_mat, spec.get("fur_tail", 260), spec.get("fur_len", 0.028) * 1.25, seed=17, flow=(-0.8, 0.0, 0.05))
    if tail_fur:
        parts.append(tail_fur)
    return parts


def assign_action(arm, action):
    if arm.animation_data is None:
        arm.animation_data_create()
    ad = arm.animation_data
    ad.action = action
    if hasattr(ad, "action_slot") and getattr(action, "slots", None):
        try:
            ad.action_slot = action.slots[0]
        except Exception:
            pass
    if hasattr(anim_utils, "action_ensure_channelbag_for_slot") and getattr(action, "slots", None):
        try:
            anim_utils.action_ensure_channelbag_for_slot(action, action.slots[0])
        except Exception:
            pass


def world_to_bone_loc(arm, bone, world_xyz):
    """Pose-bone location is in the rest bone's local axes, not world XYZ."""
    rest = arm.data.bones[bone].matrix_local.to_3x3()
    return rest.inverted() @ Vector(world_xyz)


def key_pose(arm, bone, frame, rot=(0, 0, 0), loc=None, wloc=None, scale=None):
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")
    pb = arm.pose.bones[bone]
    pb.rotation_mode = "XYZ"
    pb.rotation_euler = rot
    pb.keyframe_insert(data_path="rotation_euler", frame=frame)
    if wloc is not None:
        pb.location = world_to_bone_loc(arm, bone, wloc)
        pb.keyframe_insert(data_path="location", frame=frame)
    elif loc is not None:
        pb.location = Vector(loc)
        pb.keyframe_insert(data_path="location", frame=frame)
    if scale is not None:
        pb.scale = Vector(scale)
        pb.keyframe_insert(data_path="scale", frame=frame)
    bpy.ops.object.mode_set(mode="OBJECT")


def clear_pose(arm):
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")
    for bone in arm.pose.bones:
        bone.rotation_mode = "XYZ"
        bone.rotation_euler = (0, 0, 0)
        bone.location = (0, 0, 0)
        bone.scale = (1, 1, 1)
    bpy.ops.object.mode_set(mode="OBJECT")


def new_action(arm, name):
    clear_pose(arm)
    action = bpy.data.actions.new(name)
    assign_action(arm, action)
    return action


def _lids_pose(arm, closed):
    for bone, side in (("lidL", 1), ("lidR", -1)):
        pb = arm.pose.bones.get(bone)
        if pb is None:
            continue
        pb.rotation_mode = "XYZ"
        if closed:
            pb.rotation_euler = (math.radians(62), 0, side * math.radians(10))
            pb.scale = (1.45, 1.55, 0.32)
        else:
            pb.rotation_euler = (0, 0, 0)
            pb.scale = (1.0, 1.0, 0.28)
    eye_scale = (0.02, 0.02, 0.02) if closed else (1.0, 1.0, 1.0)
    for side in ("L", "R"):
        for prefix in ("eye", "eyeRim", "iris", "pupil", "catchA", "catchB"):
            obj = bpy.data.objects.get(f"{prefix}{side}")
            if obj is not None:
                obj.scale = eye_scale


def apply_lids(arm, closed):
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")
    _lids_pose(arm, closed)
    bpy.ops.object.mode_set(mode="OBJECT")


def set_lids(arm, frame, closed):
    for bone, side in (("lidL", 1), ("lidR", -1)):
        if closed:
            key_pose(
                arm,
                bone,
                frame,
                rot=(math.radians(62), 0, side * math.radians(10)),
                scale=(1.45, 1.55, 0.32),
            )
        else:
            key_pose(arm, bone, frame, rot=(0, 0, 0), scale=(1.0, 1.0, 0.28))
    eye_scale = (0.02, 0.02, 0.02) if closed else (1.0, 1.0, 1.0)
    for side in ("L", "R"):
        for prefix in ("eye", "eyeRim", "iris", "pupil", "catchA", "catchB"):
            obj = bpy.data.objects.get(f"{prefix}{side}")
            if obj is None:
                continue
            obj.scale = eye_scale
            obj.keyframe_insert(data_path="scale", frame=frame)


def animate(arm, spec):
    scene = bpy.context.scene
    scene.frame_start = 1
    scene.frame_end = 48
    fox = spec["id"] == "ember"

    new_action(arm, "idle")
    for frame, breath, wag, ear in ((1, 0.0, 0.0, 0.0), (16, 1.0, 1.0, 1.0), (32, 0.15, -0.7, -0.5), (48, 0.0, 0.0, 0.0)):
        key_pose(arm, "spine", frame, (math.radians(1.6 * breath), 0, 0), wloc=(0, 0, 0.008 * breath))
        key_pose(arm, "chest", frame, (math.radians(-1.2 * breath), 0, 0))
        key_pose(arm, "head", frame, (math.radians(-1.6 * breath), 0, math.radians(3.5 * wag)))
        key_pose(arm, "tail1", frame, (math.radians(7 * wag), 0, math.radians(10 * wag)))
        key_pose(arm, "tail2", frame, (math.radians(9 * wag), 0, math.radians(8 * wag)))
        key_pose(arm, "tail3", frame, (math.radians(10 * wag), 0, math.radians(5 * wag)))
        key_pose(arm, "earL", frame, (math.radians(5 * ear), 0, math.radians(3 * ear)))
        key_pose(arm, "earR", frame, (math.radians(-4 * ear), 0, math.radians(-3 * ear)))
        set_lids(arm, frame, False)
    set_lids(arm, 22, True)
    set_lids(arm, 24, False)

    new_action(arm, "walk")
    steps = 24
    for i in range(steps + 1):
        frame = i + 1
        t = i / steps * math.pi * 2
        swing = math.sin(t)
        opp = math.sin(t + math.pi)
        lift_f = max(0.0, math.sin(t))
        lift_b = max(0.0, math.sin(t + math.pi))
        key_pose(arm, "legFLU", frame, (0, 0, math.radians(-22 * swing)))
        key_pose(arm, "legFLL", frame, (0, 0, math.radians(14 * lift_f)))
        key_pose(arm, "pawFL", frame, (0, 0, math.radians(-6 * lift_f)))
        key_pose(arm, "legFRU", frame, (0, 0, math.radians(-22 * opp)))
        key_pose(arm, "legFRL", frame, (0, 0, math.radians(14 * lift_b)))
        key_pose(arm, "pawFR", frame, (0, 0, math.radians(-6 * lift_b)))
        key_pose(arm, "legBLU", frame, (0, 0, math.radians(-20 * opp)))
        key_pose(arm, "legBLL", frame, (0, 0, math.radians(-12 * lift_b)))
        key_pose(arm, "legBRU", frame, (0, 0, math.radians(-20 * swing)))
        key_pose(arm, "legBRL", frame, (0, 0, math.radians(-12 * lift_f)))
        key_pose(arm, "root", frame, (0, 0, 0), wloc=(0, 0, 0.016 * abs(swing)))
        key_pose(arm, "spine", frame, (math.radians(3.2 * swing), 0, 0))
        key_pose(arm, "chest", frame, (math.radians(-2.4 * swing), 0, 0))
        key_pose(arm, "head", frame, (math.radians(-3 + 1.6 * abs(swing)), 0, math.radians(-3 * swing)))
        key_pose(arm, "tail1", frame, (math.radians(8 * swing), 0, math.radians(8 * swing)))
        key_pose(arm, "tail2", frame, (math.radians(10 * swing), 0, 0))
        set_lids(arm, frame, False)

    new_action(arm, "sit")
    # Haunches down with a level back and forward gaze.
    key_pose(arm, "root", 1, (math.radians(-12), 0, 0), wloc=(-0.03, 0, -0.112))
    key_pose(arm, "spine", 1, (math.radians(8), 0, 0))
    key_pose(arm, "chest", 1, (math.radians(-2), 0, 0))
    key_pose(arm, "neck", 1, (math.radians(-10), 0, 0))
    key_pose(arm, "head", 1, (math.radians(-4), 0, 0))
    key_pose(arm, "legBLU", 1, (math.radians(8), math.radians(4), math.radians(66)))
    key_pose(arm, "legBRU", 1, (math.radians(8), math.radians(-4), math.radians(66)))
    key_pose(arm, "legBLL", 1, (0, 0, math.radians(-82)))
    key_pose(arm, "legBRL", 1, (0, 0, math.radians(-82)))
    key_pose(arm, "pawBL", 1, (0, 0, math.radians(18)))
    key_pose(arm, "pawBR", 1, (0, 0, math.radians(18)))
    key_pose(arm, "legFLU", 1, (0, 0, math.radians(0)))
    key_pose(arm, "legFRU", 1, (0, 0, math.radians(0)))
    key_pose(arm, "legFLL", 1, (0, 0, math.radians(0)))
    key_pose(arm, "legFRL", 1, (0, 0, math.radians(0)))
    if fox:
        key_pose(arm, "root", 1, (math.radians(-30), 0, 0), wloc=(-0.046, 0, -0.152))
        key_pose(arm, "spine", 1, (math.radians(11), 0, 0))
        key_pose(arm, "chest", 1, (math.radians(-1), 0, 0))
        key_pose(arm, "neck", 1, (math.radians(-6), 0, 0))
        key_pose(arm, "head", 1, (math.radians(-2), 0, 0))
        key_pose(arm, "legBLU", 1, (math.radians(20), math.radians(7), math.radians(82)))
        key_pose(arm, "legBRU", 1, (math.radians(20), math.radians(-7), math.radians(82)))
        key_pose(arm, "legBLL", 1, (0, 0, math.radians(-94)))
        key_pose(arm, "legBRL", 1, (0, 0, math.radians(-94)))
        key_pose(arm, "pawBL", 1, (0, 0, math.radians(26)))
        key_pose(arm, "pawBR", 1, (0, 0, math.radians(26)))
        key_pose(arm, "legFLL", 1, (0, 0, math.radians(6)))
        key_pose(arm, "legFRL", 1, (0, 0, math.radians(6)))
        key_pose(arm, "tail1", 1, (math.radians(-18), 0, math.radians(58)))
        key_pose(arm, "tail2", 1, (math.radians(-10), 0, math.radians(36)))
        key_pose(arm, "tail3", 1, (math.radians(-6), 0, math.radians(18)))
    else:
        key_pose(arm, "tail1", 1, (math.radians(22), 0, math.radians(18)))
        key_pose(arm, "tail2", 1, (math.radians(16), 0, math.radians(8)))
        key_pose(arm, "tail3", 1, (math.radians(10), 0, 0))
    set_lids(arm, 1, False)
    key_pose(arm, "head", 24, (math.radians(4), 0, math.radians(6)))
    set_lids(arm, 24, False)
    key_pose(arm, "head", 48, (math.radians(2), 0, 0))
    set_lids(arm, 36, True)
    set_lids(arm, 38, False)
    set_lids(arm, 48, False)

    new_action(arm, "sleep")
    # Prone on the belly, paws tucked, chin down, eyes shut.
    key_pose(arm, "root", 1, (math.radians(-4), 0, 0), wloc=(0.08, 0.0, -0.192))
    key_pose(arm, "spine", 1, (math.radians(-10), 0, 0))
    key_pose(arm, "chest", 1, (math.radians(-8), 0, 0))
    key_pose(arm, "neck", 1, (math.radians(-24), 0, math.radians(8)))
    key_pose(arm, "head", 1, (math.radians(-14), 0, math.radians(10)))
    key_pose(arm, "legFLU", 1, (0, 0, math.radians(-36)))
    key_pose(arm, "legFRU", 1, (0, 0, math.radians(-34)))
    key_pose(arm, "legFLL", 1, (0, 0, math.radians(46)))
    key_pose(arm, "legFRL", 1, (0, 0, math.radians(44)))
    key_pose(arm, "pawFL", 1, (0, 0, math.radians(-8)))
    key_pose(arm, "pawFR", 1, (0, 0, math.radians(-8)))
    key_pose(arm, "legBLU", 1, (0, 0, math.radians(38)))
    key_pose(arm, "legBRU", 1, (0, 0, math.radians(36)))
    key_pose(arm, "legBLL", 1, (0, 0, math.radians(-58)))
    key_pose(arm, "legBRL", 1, (0, 0, math.radians(-56)))
    key_pose(arm, "pawBL", 1, (0, 0, math.radians(10)))
    key_pose(arm, "pawBR", 1, (0, 0, math.radians(10)))
    key_pose(arm, "tail1", 1, (math.radians(18), 0, math.radians(28 if fox else 14)))
    key_pose(arm, "tail2", 1, (math.radians(12), 0, math.radians(16 if fox else 8)))
    key_pose(arm, "earL", 1, (math.radians(18), 0, 0))
    key_pose(arm, "earR", 1, (math.radians(16), 0, 0))
    if fox:
        key_pose(arm, "root", 1, (math.radians(-6), 0, 0), wloc=(0.09, 0.0, -0.186))
        key_pose(arm, "spine", 1, (math.radians(-12), 0, 0))
        key_pose(arm, "neck", 1, (math.radians(-22), 0, math.radians(6)))
        key_pose(arm, "head", 1, (math.radians(-12), 0, math.radians(8)))
        key_pose(arm, "legFLU", 1, (0, 0, math.radians(-42)))
        key_pose(arm, "legFRU", 1, (0, 0, math.radians(-40)))
        key_pose(arm, "legFLL", 1, (0, 0, math.radians(52)))
        key_pose(arm, "legFRL", 1, (0, 0, math.radians(50)))
        key_pose(arm, "legBLU", 1, (0, 0, math.radians(44)))
        key_pose(arm, "legBRU", 1, (0, 0, math.radians(42)))
        key_pose(arm, "legBLL", 1, (0, 0, math.radians(-62)))
        key_pose(arm, "legBRL", 1, (0, 0, math.radians(-60)))
        key_pose(arm, "tail1", 1, (math.radians(10), 0, math.radians(22)))
        key_pose(arm, "tail2", 1, (math.radians(8), 0, math.radians(12)))
    set_lids(arm, 1, True)
    key_pose(arm, "spine", 24, (math.radians(-7), 0, 0), wloc=(0, 0, 0.006))
    key_pose(arm, "spine", 48, (math.radians(-6), 0, 0), wloc=(0, 0, 0))
    set_lids(arm, 24, True)
    set_lids(arm, 48, True)

    new_action(arm, "jump")
    keys = (
        (1, 0.00, 8, 6, 0),
        (6, -0.04, 32, 24, -12),
        (12, 0.32, -34, -12, 16),
        (18, 0.06, 18, 12, 4),
        (24, 0.00, 8, 6, 0),
    )
    for frame, lift, tuck, knee, head in keys:
        key_pose(arm, "root", frame, wloc=(0, 0, lift))
        key_pose(arm, "spine", frame, (math.radians(head * 0.30), 0, 0))
        key_pose(arm, "head", frame, (math.radians(head), 0, 0))
        key_pose(arm, "legFLU", frame, (0, 0, math.radians(-tuck)))
        key_pose(arm, "legFRU", frame, (0, 0, math.radians(-tuck)))
        key_pose(arm, "legBLU", frame, (0, 0, math.radians(tuck * 0.7)))
        key_pose(arm, "legBRU", frame, (0, 0, math.radians(tuck * 0.7)))
        key_pose(arm, "legFLL", frame, (0, 0, math.radians(knee)))
        key_pose(arm, "legFRL", frame, (0, 0, math.radians(knee)))
        key_pose(arm, "legBLL", frame, (0, 0, math.radians(-knee * 0.8)))
        key_pose(arm, "legBRL", frame, (0, 0, math.radians(-knee * 0.8)))
        key_pose(arm, "tail1", frame, (math.radians(-8 + lift * 40), 0, 0))
        key_pose(arm, "earL", frame, (math.radians(-8 if lift > 0.1 else 3), 0, 0))
        key_pose(arm, "earR", frame, (math.radians(-8 if lift > 0.1 else 3), 0, 0))
        set_lids(arm, frame, False)

    new_action(arm, "look")
    for frame, yaw, pitch in ((1, 0, 0), (12, 24, -5), (24, -20, 3), (36, 12, -2), (48, 0, 0)):
        key_pose(arm, "neck", frame, (math.radians(pitch), 0, math.radians(yaw * 0.35)))
        key_pose(arm, "head", frame, (math.radians(pitch), 0, math.radians(yaw)))
        set_lids(arm, frame, False)

    if arm.animation_data is None:
        arm.animation_data_create()
    for action in list(bpy.data.actions):
        if action.name in {"idle", "walk", "sit", "sleep", "jump", "look"}:
            track = arm.animation_data.nla_tracks.new()
            track.name = action.name
            strip = track.strips.new(action.name, 1, action)
            strip.action_frame_start = action.frame_range[0]
            strip.action_frame_end = action.frame_range[1]


def look_at(obj, target):
    direction = Vector(target) - obj.location
    obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()


def setup_stage(spec):
    bpy.ops.object.light_add(type="AREA", location=(1.6, -1.9, 1.8))
    key = bpy.context.active_object
    key.data.energy = 240
    key.data.size = 2.0
    key.data.color = (1.0, 0.95, 0.88)
    bpy.ops.object.light_add(type="AREA", location=(-1.4, -1.1, 1.1))
    fill = bpy.context.active_object
    fill.data.energy = 80
    fill.data.size = 2.6
    fill.data.color = (0.82, 0.88, 1.0)
    bpy.ops.object.light_add(type="AREA", location=(-0.2, 1.6, 1.4))
    rim = bpy.context.active_object
    rim.data.energy = 100
    rim.data.size = 1.5
    rim.data.color = (0.78, 0.86, 1.0)
    bpy.ops.mesh.primitive_plane_add(size=8, location=(0, 0, 0))
    ground = bpy.context.active_object
    ground.name = "Ground"
    ground.data.materials.append(mat("Ground", (0.22, 0.24, 0.28), 0.92))
    cam_x = spec.get("cam_x", 0.18)
    bpy.ops.object.camera_add(location=(cam_x + 0.38, -2.25, 0.38))
    cam = bpy.context.active_object
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = spec.get("ortho", 1.7)
    look_at(cam, (cam_x * 0.1, 0.0, 0.30))
    bpy.context.scene.camera = cam
    world = bpy.data.worlds.new("World")
    bpy.context.scene.world = world
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.16, 0.18, 0.22, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.55


def render_stills(pet_id, frames):
    os.makedirs(PREV, exist_ok=True)
    scene = bpy.context.scene
    for candidate in ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE"):
        try:
            scene.render.engine = candidate
            break
        except TypeError:
            continue
    scene.render.resolution_x = 960
    scene.render.resolution_y = 720
    scene.render.film_transparent = False
    scene.render.image_settings.file_format = "PNG"
    for transform in ("AgX", "Filmic", "Standard"):
        try:
            scene.view_settings.view_transform = transform
            break
        except TypeError:
            continue
    scene.view_settings.look = "None"
    scene.view_settings.exposure = 0.05
    arm = next(obj for obj in bpy.data.objects if obj.type == "ARMATURE")
    if arm.animation_data:
        for track in arm.animation_data.nla_tracks:
            track.mute = True
    for label, frame in frames.items():
        action = bpy.data.actions.get(label)
        if arm.animation_data and action:
            assign_action(arm, action)
        scene.frame_set(frame)
        bpy.context.view_layer.update()
        if label == "sleep":
            apply_lids(arm, True)
        elif label == "sit":
            apply_lids(arm, False)
        else:
            apply_lids(arm, False)
        scene.render.filepath = os.path.join(PREV, f"{pet_id}-{label}.png")
        bpy.ops.render.render(write_still=True)


def hide_stage():
    for obj in bpy.data.objects:
        if obj.type in {"LIGHT", "CAMERA"} or obj.name == "Ground":
            obj.hide_render = True
            obj.hide_viewport = True
            obj.select_set(False)


def _usd_export(path):
    kwargs = dict(
        filepath=path,
        export_animation=True,
        export_hair=False,
        export_uvmaps=True,
        export_normals=True,
        export_materials=True,
        selected_objects_only=True,
        generate_preview_surface=True,
        evaluation_mode="RENDER",
        export_armatures=True,
    )
    try:
        bpy.ops.wm.usd_export(**kwargs)
    except TypeError:
        kwargs.pop("generate_preview_surface", None)
        kwargs.pop("evaluation_mode", None)
        kwargs.pop("selected_objects_only", None)
        kwargs.pop("export_armatures", None)
        bpy.ops.wm.usd_export(**kwargs)


def _select_pet_meshes():
    bpy.ops.object.select_all(action="DESELECT")
    for obj in bpy.data.objects:
        if obj.type in {"ARMATURE", "MESH"} and obj.name != "Ground":
            obj.select_set(True)


def _skel_anim_path(stage):
    from pxr import UsdSkel
    for prim in stage.Traverse():
        if prim.IsA(UsdSkel.Animation):
            return prim.GetPath()
    return None


def export_usdz(pet_id, display_name):
    from pxr import Sdf, Usd, UsdUtils

    pack = os.path.join(PACKS, pet_id)
    os.makedirs(pack, exist_ok=True)
    usdz = os.path.join(pack, "model.usdz")
    hide_stage()
    arm = next(obj for obj in bpy.data.objects if obj.type == "ARMATURE")
    scene = bpy.context.scene
    clips = (("idle", 1, 48), ("walk", 1, 25), ("sit", 1, 48), ("sleep", 1, 48), ("jump", 1, 24))
    tmp_dir = os.path.join(pack, "_clips")
    os.makedirs(tmp_dir, exist_ok=True)
    exported = []
    if arm.animation_data:
        for track in arm.animation_data.nla_tracks:
            track.mute = True
    for name, start, end in clips:
        action = bpy.data.actions.get(name)
        if action is None:
            continue
        clear_pose(arm)
        assign_action(arm, action)
        scene.frame_start = start
        scene.frame_end = end
        scene.frame_set(start)
        _select_pet_meshes()
        clip_path = os.path.join(tmp_dir, f"{name}.usdc")
        _usd_export(clip_path)
        exported.append((name, clip_path))
    if not exported:
        raise RuntimeError("no clips exported")
    base_name, base_path = exported[0]
    stage = Usd.Stage.Open(base_path)
    dest_anim = _skel_anim_path(stage)
    if dest_anim is None:
        raise RuntimeError("USD export missing SkelAnimation")
    skel_path = dest_anim.GetParentPath()
    for name, clip_path in exported[1:]:
        src = Usd.Stage.Open(clip_path)
        src_anim = _skel_anim_path(src)
        if src_anim is None:
            continue
        dest = skel_path.AppendChild(name)
        Sdf.CopySpec(src.GetRootLayer(), src_anim, stage.GetRootLayer(), dest)
    merged = os.path.join(pack, "model.usdc")
    stage.GetRootLayer().Export(merged)
    if os.path.exists(usdz):
        os.remove(usdz)
    UsdUtils.CreateNewUsdzPackage(merged, usdz)
    if os.path.exists(merged):
        os.remove(merged)
    for _, clip_path in exported:
        if os.path.exists(clip_path):
            os.remove(clip_path)
    try:
        os.rmdir(tmp_dir)
    except OSError:
        pass
    cfg = {
        "displayName": display_name,
        "height": 1.0,
        "facing": "+x",
        "clips": {
            "idle": "idle",
            "walk": "walk",
            "run": "walk",
            "sit": "sit",
            "sleep": "sleep",
            "jump": "jump",
            "hop": "jump",
        },
    }
    with open(os.path.join(pack, "pet.json"), "w", encoding="utf-8") as handle:
        json.dump(cfg, handle, indent=2)
        handle.write("\n")


def make_spec(base):
    spec = dict(base)
    spec["_coat"] = mat(spec["name"] + "Coat", spec["coat"], 0.72, sss=0.16)
    spec["_belly"] = mat(spec["name"] + "Belly", spec["belly"], 0.74, sss=0.16)
    spec["_fur"] = mat(spec["name"] + "Fur", spec.get("fur", spec["coat"]), 0.82, sss=0.18)
    spec["_dark"] = mat(spec["name"] + "Dark", spec["dark"], 0.54)
    spec["_paw"] = mat(spec["name"] + "Paw", spec["paw_color"], 0.60, sss=0.08)
    spec["_inner"] = mat(spec["name"] + "Inner", spec["inner"], 0.46, sss=0.14)
    spec["_nose"] = mat(spec["name"] + "Nose", spec["nose"], 0.16, coat=0.55)
    spec["_eye"] = mat(spec["name"] + "Eye", (0.97, 0.97, 0.99), 0.08, coat=0.9)
    spec["_iris"] = mat(spec["name"] + "Iris", spec["iris"], 0.12, coat=0.8)
    spec["_pupil"] = mat(spec["name"] + "Pupil", (0.02, 0.02, 0.03), 0.05, coat=1.0)
    spec["_catch"] = mat(spec["name"] + "Catch", (1, 1, 1), 0.03, emit=4.0)
    spec["_pad"] = mat(spec["name"] + "Pad", spec["pad"], 0.4)
    spec["_whisk"] = mat(spec["name"] + "Whisk", (0.94, 0.92, 0.88), 0.3)
    spec["_tail_tip"] = mat(spec["name"] + "TailTip", spec.get("tail_tip", spec["coat"]), 0.60, sss=0.08)
    return spec


COPPER = {
    "id": "copper",
    "name": "Copper",
    "coat": (0.78, 0.42, 0.14),
    "fur": (0.70, 0.36, 0.12),
    "belly": (0.93, 0.80, 0.58),
    "fur_body": 1600,
    "fur_tail": 360,
    "fur_len": 0.009,
    "fur_body_max_x": 0.24,
    "dark": (0.40, 0.24, 0.12),
    "paw_color": (0.95, 0.88, 0.74),
    "inner": (0.80, 0.48, 0.42),
    "nose": (0.07, 0.04, 0.03),
    "iris": (0.40, 0.22, 0.08),
    "pad": (0.22, 0.12, 0.10),
    "floppy_ears": True,
    "socks": False,
    "leg_y": 0.095,
    "leg_thick": 1.08,
    "cam_x": 0.10,
    "ortho": 1.55,
    "belly_z": 0.30,
    "belly_x": (-0.22, 0.28),
    "bib_x": 0.20,
    "tail_start": -0.24,
    "leg_join_z": 0.33,
    "head_at": (0.40, 0.0, 0.56),
    "muzzle_at": (0.54, 0.0, 0.50),
    "chin_at": (0.515, 0.0, 0.478),
    "chin": (0.040, 0.034, 0.024),
    "nose_at": (0.625, 0.0, 0.515),
    "nose_s": (0.028, 0.024, 0.022),
    "eye_x": 0.455,
    "eye_y": 0.092,
    "eye_z": 0.585,
    "eye": (0.040, 0.030, 0.042),
    "iris": (0.028, 0.019, 0.030),
    "pupil": (0.014, 0.010, 0.016),
    "lid": (0.064, 0.052, 0.024),
    "ear_y": 0.125,
    "ear": (0.038, 0.018, 0.145),
    "ear_in": (0.024, 0.010, 0.105),
    "paw": (0.050, 0.036, 0.024),
    "pad_s": (0.024, 0.018, 0.009),
    "toe": (0.016, 0.012, 0.012),
    "whisk_len": 0.11,
    "body_blobs": spine_blobs([
        (-0.28, 0.0, 0.34, 0.070),
        (-0.22, 0.0, 0.34, 0.125),
        (-0.14, 0.0, 0.335, 0.142),
        (-0.06, 0.0, 0.332, 0.146),
        (0.02, 0.0, 0.338, 0.144),
        (0.10, 0.0, 0.348, 0.138),
        (0.18, 0.0, 0.365, 0.128),
        (0.25, 0.0, 0.400, 0.112),
        (0.30, 0.0, 0.450, 0.100),
        (0.35, 0.0, 0.505, 0.098),
        (0.40, 0.0, 0.555, 0.118),
        (0.46, 0.0, 0.545, 0.100),
        (0.52, 0.0, 0.522, 0.078),
        (0.57, 0.0, 0.510, 0.058),
        (0.615, 0.0, 0.508, 0.040),
        (0.40, 0.085, 0.530, 0.050),
        (0.40, -0.085, 0.530, 0.050),
    ]),
    "tail_blobs": spine_blobs([
        (-0.28, 0.0, 0.38, 0.064),
        (-0.32, 0.0, 0.42, 0.062),
        (-0.35, 0.0, 0.47, 0.060),
        (-0.36, 0.0, 0.52, 0.056),
        (-0.35, 0.0, 0.57, 0.052),
        (-0.33, 0.0, 0.62, 0.048),
        (-0.31, 0.0, 0.67, 0.042),
        (-0.28, 0.0, 0.72, 0.034),
        (-0.26, 0.0, 0.76, 0.024),
    ]),
    "bones": {
        "root": ((-0.08, 0, 0.28), (-0.08, 0, 0.42)),
        "spine": ((-0.10, 0, 0.36), (0.06, 0, 0.37)),
        "chest": ((0.06, 0, 0.37), (0.22, 0, 0.40)),
        "neck": ((0.22, 0, 0.40), (0.34, 0, 0.52)),
        "head": ((0.34, 0, 0.52), (0.52, 0, 0.54)),
        "jaw": ((0.46, 0, 0.48), (0.58, 0, 0.46)),
        "tail1": ((-0.28, 0, 0.38), (-0.36, 0, 0.52)),
        "tail2": ((-0.36, 0, 0.52), (-0.31, 0, 0.66)),
        "tail3": ((-0.31, 0, 0.66), (-0.25, 0, 0.76)),
        "earL": ((0.38, 0.11, 0.64), (0.34, 0.15, 0.46)),
        "earR": ((0.38, -0.11, 0.64), (0.34, -0.15, 0.46)),
        "lidL": ((0.46, 0.088, 0.61), (0.46, 0.088, 0.63)),
        "lidR": ((0.46, -0.088, 0.61), (0.46, -0.088, 0.63)),
        "legF": 0.20,
        "legB": -0.16,
        "shoulder": 0.32,
        "hip": 0.32,
        "knee": 0.18,
        "hock": 0.17,
    },
}

EMBER = {
    "id": "ember",
    "name": "Ember",
    "coat": (0.84, 0.32, 0.08),
    "fur": (0.76, 0.26, 0.07),
    "belly": (0.96, 0.91, 0.82),
    "fur_body": 1500,
    "fur_tail": 420,
    "fur_len": 0.010,
    "fur_body_max_x": 0.22,
    "dark": (0.10, 0.08, 0.07),
    "paw_color": (0.16, 0.11, 0.09),
    "inner": (0.88, 0.60, 0.50),
    "nose": (0.05, 0.03, 0.03),
    "iris": (0.86, 0.52, 0.10),
    "pad": (0.12, 0.08, 0.07),
    "tail_tip": (0.95, 0.92, 0.86),
    "tail_tip_x": -0.74,
    "floppy_ears": False,
    "socks": True,
    "leg_y": 0.078,
    "leg_thick": 0.90,
    "cam_x": -0.08,
    "ortho": 1.88,
    "belly_z": 0.31,
    "belly_x": (-0.20, 0.26),
    "bib_x": 0.18,
    "tail_start": -0.22,
    "leg_join_z": 0.34,
    "head_at": (0.40, 0.0, 0.56),
    "muzzle_at": (0.56, 0.0, 0.51),
    "chin_at": (0.555, 0.0, 0.492),
    "chin": (0.034, 0.026, 0.020),
    "nose_at": (0.675, 0.0, 0.520),
    "nose_s": (0.022, 0.018, 0.016),
    "eye_x": 0.448,
    "eye_y": 0.080,
    "eye_z": 0.582,
    "eye": (0.038, 0.028, 0.040),
    "iris": (0.026, 0.018, 0.028),
    "pupil": (0.013, 0.009, 0.015),
    "lid": (0.062, 0.050, 0.023),
    "ear_y": 0.072,
    "ear_h": 0.22,
    "ear_r": 0.050,
    "paw": (0.044, 0.030, 0.022),
    "pad_s": (0.022, 0.015, 0.008),
    "toe": (0.014, 0.011, 0.011),
    "whisk_len": 0.12,
    "body_blobs": spine_blobs([
        (-0.26, 0.0, 0.36, 0.060),
        (-0.20, 0.0, 0.36, 0.108),
        (-0.12, 0.0, 0.355, 0.122),
        (-0.04, 0.0, 0.352, 0.124),
        (0.04, 0.0, 0.358, 0.122),
        (0.12, 0.0, 0.368, 0.116),
        (0.20, 0.0, 0.385, 0.108),
        (0.26, 0.0, 0.420, 0.094),
        (0.31, 0.0, 0.465, 0.086),
        (0.36, 0.0, 0.515, 0.086),
        (0.41, 0.0, 0.555, 0.104),
        (0.48, 0.0, 0.538, 0.078),
        (0.55, 0.0, 0.522, 0.058),
        (0.62, 0.0, 0.514, 0.042),
        (0.67, 0.0, 0.512, 0.028),
        (0.40, 0.072, 0.532, 0.044),
        (0.40, -0.072, 0.532, 0.044),
    ]),
    "tail_blobs": spine_blobs([
        (-0.26, 0.0, 0.38, 0.062),
        (-0.34, 0.0, 0.40, 0.082),
        (-0.42, 0.0, 0.425, 0.100),
        (-0.52, 0.0, 0.445, 0.112),
        (-0.62, 0.0, 0.460, 0.104),
        (-0.72, 0.0, 0.470, 0.082),
        (-0.80, 0.0, 0.478, 0.052),
        (-0.86, 0.0, 0.482, 0.028),
    ]),
    "bones": {
        "root": ((-0.08, 0, 0.30), (-0.08, 0, 0.44)),
        "spine": ((-0.10, 0, 0.38), (0.06, 0, 0.39)),
        "chest": ((0.06, 0, 0.39), (0.22, 0, 0.42)),
        "neck": ((0.22, 0, 0.42), (0.34, 0, 0.52)),
        "head": ((0.34, 0, 0.52), (0.56, 0, 0.54)),
        "jaw": ((0.48, 0, 0.50), (0.64, 0, 0.48)),
        "tail1": ((-0.26, 0, 0.38), (-0.48, 0, 0.45)),
        "tail2": ((-0.48, 0, 0.45), (-0.70, 0, 0.48)),
        "tail3": ((-0.70, 0, 0.48), (-0.84, 0, 0.48)),
        "earL": ((0.38, 0.07, 0.66), (0.36, 0.09, 0.90)),
        "earR": ((0.38, -0.07, 0.66), (0.36, -0.09, 0.90)),
        "lidL": ((0.45, 0.076, 0.605), (0.45, 0.076, 0.625)),
        "lidR": ((0.45, -0.076, 0.605), (0.45, -0.076, 0.625)),
        "legF": 0.20,
        "legB": -0.14,
        "shoulder": 0.34,
        "hip": 0.34,
        "knee": 0.19,
        "hock": 0.18,
    },
}


def build_one(raw, pet_id):
    clear_scene()
    spec = make_spec(raw)
    arm = build_armature(spec)
    build_pet(spec, arm)
    animate(arm, spec)
    setup_stage(spec)
    blend = os.path.join(ROOT, pet_id, spec["name"] + ".blend")
    os.makedirs(os.path.dirname(blend), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=blend)
    render_stills(pet_id, {"idle": 16, "walk": 7, "sit": 1, "sleep": 1, "jump": 12, "look": 12})
    arm = next(obj for obj in bpy.data.objects if obj.type == "ARMATURE")
    if arm.animation_data:
        for track in arm.animation_data.nla_tracks:
            track.mute = False
        assign_action(arm, bpy.data.actions.get("idle"))
    export_usdz(pet_id, spec["name"])
    bpy.ops.wm.save_as_mainfile(filepath=blend)
    print("BUILT", pet_id, blend)


def main():
    os.makedirs(PACKS, exist_ok=True)
    os.makedirs(PREV, exist_ok=True)
    build_one(COPPER, "copper")
    build_one(EMBER, "ember")


if __name__ == "__main__":
    main()
