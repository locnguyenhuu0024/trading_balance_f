"""Author the avatar's VRMA catalogue in Blender with the VRM add-on enabled."""

import argparse
from collections import defaultdict
from math import radians
from pathlib import Path
import sys
import traceback

import bpy
from mathutils import Euler, Matrix, Vector


FPS = 20
NEUTRAL = (0, 0, 0)


def bilateral(**left):
    """Mirror left-side rotations across the body's sagittal plane."""
    return left | {
        "right" + bone.removeprefix("left"): (x, -y, -z)
        for bone, (x, y, z) in left.items()
    }


REST = bilateral(leftUpperArm=(0, 0, -68.75), leftLowerArm=(0, 0, -8.6))


def keys(time, **rotations):
    return [(time, bone, degrees) for bone, degrees in (REST | rotations).items()]


CHEER_DIP = bilateral(
    leftUpperArm=(0, -15, -57), leftLowerArm=(0, -53, 12),
    leftUpperLeg=(-14, 0, 4), leftLowerLeg=(25, 0, 0), leftFoot=(-11, 0, 0),
)
CHEER_PEAK = bilateral(
    leftUpperArm=(0, 0, 45), leftLowerArm=(0, -9, -6),
    leftUpperLeg=(-4, 0, 4), leftLowerLeg=(11, 0, 0), leftFoot=(12, 0, 0),
)

CLAP_OPEN = bilateral(leftUpperArm=(0, -52, -18), leftLowerArm=(-49, -35, 8), leftHand=(-28, 0, 0))
CLAP_CLOSED = bilateral(leftUpperArm=(0, -58, -24), leftLowerArm=(45, -81, -52), leftHand=(-52, 26, 16))

WAVE_ARM = {"rightUpperArm": (0, 23, -20), "rightHand": (-22, 0, 0)}
WAVE_IN = WAVE_ARM | {"rightLowerArm": (-44, 13, -81)}
WAVE_OUT = WAVE_ARM | {"rightLowerArm": (-55, -7, -35)}
WAVE_CENTER = WAVE_ARM | {"rightLowerArm": (-48, 5, -58)}

STRETCH_PREP = bilateral(leftUpperArm=(0, 0, -25), leftLowerArm=(0, -55, 72), leftHand=(-12, 0, 0))
STRETCH_ARMS = bilateral(leftUpperArm=(0, 0, 68), leftLowerArm=(0, -55, 72), leftHand=(-12, 0, 0))
THINK_POSE = {
    "rightUpperArm": (0, 22, 22), "rightLowerArm": (87, 19, -168), "rightHand": (30, 2, 3),
    "head": (9, -5, -10),
}
SHRUG_POSE = bilateral(
    leftShoulder=(0, 0, 10), leftUpperArm=(0, -8, -46),
    leftLowerArm=(127, -53, 79), leftHand=(29, 0, 0),
)
HEAD_IN_HANDS_POSE = bilateral(
    leftUpperArm=(0, -24, -6), leftLowerArm=(112, -12, 149), leftHand=(55, -30, -12),
)


def dance_step(side, abduction, downbeat):
    left_roll = abduction if side < 0 else 0
    right_roll = -abduction if side > 0 else 0
    thigh_pitch, knee_pitch = (-9, 16) if downbeat else (0, 0)
    swing = side * abduction
    return {
        "chest": (0, -swing, 0),
        "head": (5 if downbeat else 0, 0, 0),
        "leftUpperArm": (0, -12 - swing, -78),
        "rightUpperArm": (0, 12 - swing, 78),
        "leftLowerArm": (0, -85, 0),
        "rightLowerArm": (0, 85, 0),
        "leftUpperLeg": (thigh_pitch, 0, left_roll),
        "rightUpperLeg": (thigh_pitch, 0, right_roll),
        "leftLowerLeg": (knee_pitch, 0, 0),
        "rightLowerLeg": (knee_pitch, 0, 0),
        # Counter the leg pitch and roll to keep the soles close to level.
        "leftFoot": (-thigh_pitch - knee_pitch, 0, -left_roll),
        "rightFoot": (-thigh_pitch - knee_pitch, 0, -right_roll),
    }


DANCE_FINISH = bilateral(leftUpperArm=(0, -28, -94), leftLowerArm=(0, -63, -46))


# (duration in seconds, normalized-rest Euler keys).
# Every animated channel receives runtime rest keys at 0 and at the duration.
CLIPS = {
    "cheer": (2.5, [
        *keys(0.33, **CHEER_DIP, chest=(9, 0, 0)),
        *keys(0.63, **CHEER_PEAK, chest=(-5, 0, 0)),
        *keys(1.03, **CHEER_DIP, chest=(9, 0, 0)),
        *keys(1.40, **CHEER_PEAK, chest=(-5, 0, 0)),
        *keys(1.77, **CHEER_DIP, chest=(8, 0, 0)),
    ]),
    "dance": (6, [
        # Step out with straight knees, bounce, then straighten and touch back.
        *[
            key
            for beat, side in enumerate((1, -1) * 4)
            for phase, abduction, downbeat in ((0.10, 10, False), (0.25, 10, True), (0.50, 0, False))
            for key in keys(beat * 0.6 + phase, **dance_step(side, abduction, downbeat))
        ],
        *keys(5.10, **DANCE_FINISH, head=(0, 0, 5)),
        *keys(5.40, **DANCE_FINISH, head=(0, 0, 5)),
    ]),
    "clap": (2, [
        *keys(0.28, **CLAP_OPEN), *keys(0.51, **CLAP_CLOSED),
        *keys(0.72, **CLAP_OPEN), *keys(0.94, **CLAP_CLOSED),
        *keys(1.15, **CLAP_OPEN), *keys(1.37, **CLAP_CLOSED),
        *keys(1.57, **CLAP_OPEN),
    ]),
    "wave": (2, [
        *keys(0.32, **WAVE_CENTER, head=(0, 0, -6)),
        *keys(0.47, **WAVE_OUT), *keys(0.65, **WAVE_IN),
        *keys(0.83, **WAVE_OUT), *keys(1.02, **WAVE_IN),
        *keys(1.21, **WAVE_OUT), *keys(1.40, **WAVE_IN),
        *keys(1.58, **WAVE_CENTER, head=(0, 0, -6)),
    ]),
    "stretch": (3, [
        *keys(0.31, **STRETCH_PREP),
        *keys(0.75, **STRETCH_ARMS, spine=NEUTRAL, chest=NEUTRAL, neck=NEUTRAL),
        *keys(1.14, **STRETCH_ARMS, spine=(0, 0, -8), chest=(0, 0, -5), neck=(0, 0, 4)),
        *keys(1.95, **STRETCH_ARMS, spine=(0, 0, 8), chest=(0, 0, 5), neck=(0, 0, -4)),
        *keys(2.28, **STRETCH_ARMS, spine=NEUTRAL, chest=NEUTRAL, neck=NEUTRAL),
        *keys(2.67, **STRETCH_PREP),
    ]),
    "think": (3, [
        *keys(0.72, **THINK_POSE),
        *keys(1.55, **(THINK_POSE | {"head": (15, -9, -14)})),
        *keys(2.15, **THINK_POSE),
    ]),
    "shrug": (2, [
        *keys(0.59, **SHRUG_POSE, head=(-5, 0, 9)),
        *keys(1.14, **SHRUG_POSE, head=(-5, 0, 9)),
    ]),
    "headInHands": (3.5, [
        *keys(0.85, **HEAD_IN_HANDS_POSE, spine=(11, 0, 0), chest=(8, 0, 0), head=(25, 0, 0)),
        *keys(1.55, **HEAD_IN_HANDS_POSE, spine=(14, 0, 0), chest=(11, 0, 0), head=(29, 0, 0)),
        *keys(2.67, **HEAD_IN_HANDS_POSE, spine=(14, 0, 0), chest=(11, 0, 0), head=(29, 0, 0)),
    ]),
}
# Time and normalized Y offset as a fraction of the rest head-to-hips span.
HIPS_Y = {"cheer": [(0.33, -0.045), (0.63, 0.06), (1.03, -0.045), (1.40, 0.045), (1.77, -0.035)]}


def load_humanoid(model):
    # Clear the startup scene without resetting the preferences that enable the add-on.
    for obj in tuple(bpy.context.scene.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    if bpy.ops.import_scene.vrm(filepath=str(model)) != {"FINISHED"}:
        raise RuntimeError(f"VRM import failed: {model}")
    armatures = [obj for obj in bpy.context.scene.objects if obj.type == "ARMATURE"]
    if len(armatures) != 1:
        raise RuntimeError(f"Expected one VRM armature, found {len(armatures)}")
    armature = armatures[0]
    human_bones = armature.data.vrm_addon_extension.vrm1.humanoid.human_bones
    bones = {
        name.value: armature.pose.bones[reference.node.bone_name]
        for name, reference in human_bones.human_bone_name_to_human_bone().items()
        if reference.node.bone_name
    }
    for obj in bpy.context.selected_objects:
        obj.select_set(False)
    armature.select_set(True)
    bpy.context.view_layer.objects.active = armature
    return armature, bones


def rest_axes(armature, bones):
    # Normalized +X is the avatar's left, +Y is up, +Z is forward.
    up = armature.matrix_world.to_quaternion().inverted() @ Vector((0, 0, 1))
    across = bones["leftHand"].bone.head_local - bones["rightHand"].bone.head_local
    left = (across - up * across.dot(up)).normalized()
    forward = left.cross(up)
    normalized = Matrix((left, up, forward)).transposed().to_quaternion()
    return up, normalized


def frame(time):
    return 1 + round(time * FPS)


def author_action(armature, bones, scene, clip_id, seconds, table, normalized, span):
    armature.animation_data_clear()
    for bone in armature.pose.bones:
        bone.matrix_basis = Matrix.Identity(4)
    animation = armature.animation_data_create()
    action = bpy.data.actions.new(clip_id)
    animation.action = action
    scene.frame_start, scene.frame_end = frame(0), frame(seconds)

    rotations = defaultdict(list)
    for time, name, degrees in table:
        if name != "upperChest" or name in bones:
            rotations[name].append((time, degrees))

    for name, track in rotations.items():
        bone = bones[name]
        bone.rotation_mode = "QUATERNION"
        # Conjugate the normalized rest-frame rotation into this bone's local axes.
        basis = bone.bone.matrix_local.to_quaternion().inverted() @ normalized
        inverse = basis.inverted()
        previous = None
        rest = REST.get(name, NEUTRAL)
        for time, degrees in [(0, rest), *track, (seconds, rest)]:
            rotation = basis @ Euler(tuple(map(radians, degrees)), "XYZ").to_quaternion() @ inverse
            if previous is not None and rotation.dot(previous) < 0:
                rotation.negate()
            bone.rotation_quaternion = rotation
            bone.keyframe_insert("rotation_quaternion", frame=frame(time), group=bone.name)
            previous = rotation

    if clip_id in HIPS_Y:
        hips = bones["hips"]
        basis = hips.bone.matrix_local.to_quaternion().inverted() @ normalized
        for time, offset in [(0, 0), *HIPS_Y[clip_id], (seconds, 0)]:
            hips.location = basis @ Vector((0, offset * span, 0))
            hips.keyframe_insert("location", frame=frame(time), group=hips.name)

    # Blender 4.2 uses legacy curves. Newer actions store them in the active slot.
    curves = getattr(action, "fcurves", None)
    if curves is None:
        curves = action.layers[0].strips[0].channelbag(animation.action_slot).fcurves
    clamp_curves(curves)
    if clip_id == "dance":
        plant_dance_feet(armature, bones, scene, normalized)
        location_path = bones["hips"].path_from_id("location")
        clamp_curves(curve for curve in curves if curve.data_path == location_path)
    return action


def clamp_curves(curves):
    for curve in curves:
        for point in curve.keyframe_points:
            point.interpolation = "BEZIER"
            point.handle_left_type = point.handle_right_type = "AUTO_CLAMPED"
        curve.update()


def dance_foot_rises(evaluated, feet):
    world = evaluated.matrix_world.to_3x3()
    return [
        (world @ (evaluated.pose.bones[foot.name].head - foot.bone.head_local)).z
        for foot in feet
    ]


def plant_dance_feet(armature, bones, scene, normalized):
    hips = bones["hips"]
    basis = hips.bone.matrix_local.to_quaternion().inverted() @ normalized
    up = Vector((0, 1, 0))
    world_rise_per_unit = (armature.matrix_world.to_3x3() @ (normalized @ up)).z
    feet = (bones["leftFoot"], bones["rightFoot"])
    offsets = []
    # Sample all rotations before inserting any hips location keys.
    for current in range(scene.frame_start, scene.frame_end + 1):
        scene.frame_set(current)
        evaluated = armature.evaluated_get(bpy.context.evaluated_depsgraph_get())
        offsets.append(-min(dance_foot_rises(evaluated, feet)) / world_rise_per_unit)
    for current, offset in enumerate(offsets, scene.frame_start):
        hips.location = basis @ (offset * up)
        hips.keyframe_insert("location", frame=current, group=hips.name)


def check_dance(armature, bones, scene, normalized):
    feet = (bones["leftFoot"], bones["rightFoot"])
    hips = bones["hips"]
    basis = hips.bone.matrix_local.to_quaternion().inverted() @ normalized
    wrist_shoulders = [
        (bones[side + "Hand"], bones.get(side + "Shoulder") or bones[side + "UpperArm"])
        for side in ("left", "right")
    ]
    for sample in range(2 * scene.frame_start, 2 * scene.frame_end + 1):
        whole, half = divmod(sample, 2)
        scene.frame_set(whole, subframe=half / 2)
        evaluated = armature.evaluated_get(bpy.context.evaluated_depsgraph_get())
        lower, higher = sorted(dance_foot_rises(evaluated, feet))
        if abs(lower) > 0.01:
            raise RuntimeError(f"dance: lower foot is more than 0.01 m from rest at frame {sample / 2}")
        if higher > 0.06:
            raise RuntimeError(f"dance: higher foot exceeds 0.06 m above rest at frame {sample / 2}")

        pose = evaluated.pose.bones
        world = evaluated.matrix_world.to_3x3()
        for wrist, shoulder in wrist_shoulders:
            if (world @ (pose[wrist.name].head - pose[shoulder.name].head)).z > 0:
                raise RuntimeError(f"dance: wrist exceeds shoulder height at frame {sample / 2}")
        rotation = basis.inverted() @ pose[hips.name].matrix_basis.to_quaternion() @ basis
        if abs(rotation.to_euler("XYZ").z) > radians(3):
            raise RuntimeError(f"dance: hips roll exceeds 3 degrees at frame {sample / 2}")
    scene.frame_set(scene.frame_start)


def check_wrist_height(armature, bones, scene, clip_id, up, span):
    for sample in range(2 * scene.frame_start, 2 * scene.frame_end + 1):
        whole, half = divmod(sample, 2)
        scene.frame_set(whole, subframe=half / 2)
        evaluated = armature.evaluated_get(bpy.context.evaluated_depsgraph_get())
        head = evaluated.pose.bones[bones["head"].name].head
        for side in ("leftHand", "rightHand"):
            wrist = evaluated.pose.bones[bones[side].name].head
            if (wrist - head).dot(up) > 0.45 * span:
                raise RuntimeError(f"{clip_id}: {side} exceeds the wrist height limit at frame {sample / 2}")
    scene.frame_set(scene.frame_start)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    armature, bones = load_humanoid(args.model.resolve())
    up, normalized = rest_axes(armature, bones)
    span = (bones["head"].bone.head_local - bones["hips"].bone.head_local).dot(up)
    if span <= 0:
        raise RuntimeError("Expected the rest head above the hips")

    scene = bpy.context.scene
    scene.render.fps, scene.render.fps_base = FPS, 1
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    for clip_id, (seconds, table) in CLIPS.items():
        action = author_action(armature, bones, scene, clip_id, seconds, table, normalized, span)
        if clip_id == "dance":
            check_dance(armature, bones, scene, normalized)
        check_wrist_height(armature, bones, scene, clip_id, up, span)
        path = out / f"{clip_id}.vrma"
        if bpy.ops.export_scene.vrma(filepath=str(path)) != {"FINISHED"}:
            raise RuntimeError(f"VRMA export failed: {path}")
        size = path.stat().st_size
        if size == 0:
            raise RuntimeError(f"Empty VRMA export: {path}")
        print(f"{path.name} {size} bytes", flush=True)
        armature.animation_data_clear()
        bpy.data.actions.remove(action)


if __name__ == "__main__":
    try:
        main()
    except Exception:
        traceback.print_exc()
        raise SystemExit(1)
