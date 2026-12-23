import {Matrix4, Vector3} from 'three';
import {VRMAimConstraint} from '@pixiv/three-vrm';

export const BODY_RANGES = Object.freeze({
  build: Object.freeze([85, 120]), legs: Object.freeze([88, 112]),
  arms: Object.freeze([90, 112]), shoulders: Object.freeze([90, 115]), head: Object.freeze([85, 115]),
});
export const DEFAULT_BODY = Object.freeze(Object.fromEntries(Object.keys(BODY_RANGES).map((key) => [key, 100])));

export function bodyFactors(body) {
  const {build, legs, arms, shoulders, head} = body;
  const g = build / 100, l = legs / 100, a = arms / 100, w = shoulders / 100, h = head / 100;
  const t = 1 + (g - 1) * 0.8;
  const e = 1 + (g - 1) * 0.3;
  return {
    root: [1, 1, 1, 1], torso: [g, 1, g, g], neck: [t, 1, t, g],
    head: [h, h, h, h], shoulder: [w * g, 1, g, t], arm: [a, t, t, t],
    end: [e, e, e, t], leg: [t, l, t, t], skirt: [g, l, g, g],
  };
}

function humanClass(name) {
  if (/^(hips|spine|chest|upperChest)$/.test(name)) return 'torso';
  if (name === 'neck' || name === 'head') return name;
  if (/(Eye|jaw)$/.test(name)) return 'head';
  if (name.endsWith('Shoulder')) return 'shoulder';
  if (name.endsWith('Arm')) return 'arm';
  if (name.endsWith('Leg')) return 'leg';
  return 'end';
}

export function rebaseHips(track, baseValues, baseRestY, restY) {
  const ratio = restY === baseRestY ? 1 : restY / baseRestY;
  for (let i = 0; i < baseValues.length; i += 1) track.values[i] = baseValues[i] * ratio;
}

// Keep a velocity vector in world space since a spring's center can also move.
function saveSpringTails(joint) {
  if (!joint._currentTail?.isVector3 || !joint._prevTail?.isVector3) return;
  const center = joint.center?.matrixWorld ?? new Matrix4();
  const tail = joint._currentTail.clone().applyMatrix4(center);
  return {
    direction: tail.clone().sub(new Vector3().setFromMatrixPosition(joint.bone.matrixWorld)).normalize(),
    velocity: tail.sub(joint._prevTail.clone().applyMatrix4(center)),
  };
}

function restoreSpringTails(joint, saved) {
  if (!saved || !joint.initialLocalChildPosition?.isVector3) return;
  const world = joint.bone.matrixWorld;
  const origin = new Vector3().setFromMatrixPosition(world);
  const length = joint.initialLocalChildPosition.clone().applyMatrix4(world).distanceTo(origin);
  const tail = origin.addScaledVector(saved.direction, length);
  const toCenter = joint.center ? joint.center.matrixWorld.clone().invert() : new Matrix4();
  joint._currentTail.copy(tail).applyMatrix4(toCenter);
  joint._prevTail.copy(tail.sub(saved.velocity)).applyMatrix4(toCenter);
}

export function captureBody(vrm) {
  const {scene, humanoid, springBoneManager, nodeConstraintManager, lookAt} = vrm;
  scene.updateMatrixWorld(true);
  const records = new Map();
  const skeletons = new Map();
  const targetRests = new Map();
  const human = new Map(Object.entries(humanoid.rawHumanBones).map(([name, {node}]) => [node, humanClass(name)]));
  const aims = new Map();
  for (const constraint of nodeConstraintManager?.constraints ?? []) {
    if (!(constraint instanceof VRMAimConstraint)) continue;
    let parent = constraint.source.parent;
    while (parent && !human.has(parent)) parent = parent.parent;
    if (parent) aims.set(constraint.destination, human.get(parent));
  }

  function registerBone(node) {
    if (!node || node === scene) return;
    if (records.has(node)) return records.get(node);
    const parent = registerBone(node.parent);
    node.updateMatrix();
    const rest = parent ? parent.rest.clone().multiply(node.matrix) : node.matrix.clone();
    const rotation = new Matrix4().extractRotation(rest);
    const inverseLinear = rest.clone().setPosition(0, 0, 0).invert();
    const record = {
      node, parent, rest, rotation, unrotate: rotation.clone().invert(), inverseLinear,
      position: new Vector3().setFromMatrixPosition(rest), local: node.position.clone(),
      aim: aims.get(node) ?? parent?.aim, human: human.get(node) ?? parent?.human ?? 'root',
      shaped: new Vector3(), scale: new Matrix4(),
    };
    record.kind = node.name.includes('Skirt') ? 'skirt' : record.aim ?? record.human;
    records.set(node, record);
    return record;
  }

  function registerSkeleton(skeleton, base) {
    if (!skeletons.has(skeleton)) {
      skeletons.set(skeleton, skeleton.bones.map((node, i) => {
        const bone = registerBone(node);
        const inverse = skeleton.boneInverses[i].clone();
        if (base && !targetRests.has(node)) targetRests.set(node, inverse.clone().invert());
        return {bone, inverse};
      }));
    }
    return skeletons.get(skeleton);
  }

  const normalizedBones = humanoid.normalizedHumanBones;
  const rawBones = humanoid.rawHumanBones;
  const restPose = humanoid.normalizedRestPose;
  const rawForNormalized = new Map(Object.entries(normalizedBones).map(([name, {node}]) =>
    [node, registerBone(rawBones[name].node)]));
  const normalized = Object.entries(normalizedBones).map(([name, {node}]) => ({
    node, position: restPose[name].position, local: node.position.clone(),
    bone: rawForNormalized.get(node), parent: rawForNormalized.get(node.parent),
  }));
  const normalizedHips = normalizedBones.hips.node;
  const rawHips = rawBones.hips.node;
  const rawHipsRest = rawHips.position.clone();
  const baseRestY = restPose.hips.position[1];
  const joints = [...(springBoneManager?.joints ?? [])].map((joint) => {
    if (joint.child) registerBone(joint.child);
    return {joint, bone: registerBone(joint.bone), radius: joint.settings.hitRadius,
      rotation: joint.bone.quaternion.clone()};
  });
  const colliders = (springBoneManager?.colliders ?? []).map((collider) => ({
    bone: registerBone(collider.parent), shape: collider.shape,
    offset: collider.shape.offset.clone(), tail: collider.shape.tail?.clone(), radius: collider.shape.radius,
  }));
  const offset = lookAt?.offsetFromHeadBone.clone();
  const ankleNames = ['leftFoot', 'rightFoot'];
  const bounds = {
    headY: normalizedBones.head.node.getWorldPosition(new Vector3()).y,
    hipsY: normalizedBones.hips.node.getWorldPosition(new Vector3()).y,
    footY: Math.min(...ankleNames.map((name) => normalizedBones[name].node.getWorldPosition(new Vector3()).y)),
  };
  const {candidates, soleY, crownY} = captureExtents(scene, registerSkeleton, new Set(
    [...ankleNames, 'leftToes', 'rightToes'].map((name) => rawBones[name]?.node).filter(Boolean),
  ));
  const crownHeight = Math.max(0, crownY - bounds.headY);
  scene.traverse((node) => {
    if (node.isBone || aims.has(node)) registerBone(node);
  });

  let current = DEFAULT_BODY;
  const delta = new Vector3();
  const scale = new Matrix4();

  function compute(bone, factors) {
    const [x, y, z] = factors[bone.kind];
    bone.scale.multiplyMatrices(bone.unrotate, scale.makeScale(x, y, z)).multiply(bone.rotation);
    bone.shaped.copy(bone.position);
    if (bone.parent) {
      delta.subVectors(bone.position, bone.parent.position);
      const [px, py, pz] = factors[bone.parent.kind];
      delta.set(delta.x * px, delta.y * py, delta.z * pz);
      bone.shaped.copy(bone.parent.shaped).add(delta);
    }
  }

  function move(bone, lift, identity) {
    bone.node.position.copy(bone.local);
    if (!identity) {
      delta.subVectors(bone.shaped, bone.position);
      if (bone.parent) {
        delta.sub(bone.parent.shaped).add(bone.parent.position).applyMatrix4(bone.parent.inverseLinear);
      } else {
        delta.y += lift;
      }
      bone.node.position.add(delta);
    }
    bone.node.updateMatrix();
  }

  function updateInverses(skeleton, bindings, identity) {
    for (const [i, {bone, inverse}] of bindings.entries()) {
      skeleton.boneInverses[i].copy(inverse);
      if (!identity) skeleton.boneInverses[i].premultiply(bone.scale);
    }
  }

  let lift = 0;
  function apply(body) {
    const identity = Object.keys(DEFAULT_BODY).every((key) => body[key] === 100);
    const factors = bodyFactors(body);
    scene.updateMatrixWorld(true);
    const tails = joints.map(({joint}) => saveSpringTails(joint));
    const previousRestY = restPose.hips.position[1];
    const normalizedHipsOffset = normalizedHips.position.y - previousRestY;
    const rawHipsOffset = rawHips.position.clone().sub(rawHipsRest);
    for (const bone of records.values()) compute(bone, factors);
    lift = identity || !candidates.length ? 0 : soleY - lowestSole(candidates);
    for (const bone of records.values()) move(bone, lift, identity);
    for (const [skeleton, bindings] of skeletons) updateInverses(skeleton, bindings, identity);
    for (const {node, position, local, bone, parent} of normalized) {
      node.position.copy(local);
      if (!identity) {
        delta.subVectors(bone.shaped, bone.position);
        if (parent) delta.sub(parent.shaped).add(parent.position);
        else delta.y += lift;
        node.position.add(delta);
      }
      node.position.toArray(position);
    }
    const hipsRatio = previousRestY === restPose.hips.position[1] ? 1 : restPose.hips.position[1] / previousRestY;
    normalizedHips.position.y += normalizedHipsOffset * hipsRatio;
    rawHipsRest.copy(rawHips.position);
    rawHips.position.addScaledVector(rawHipsOffset, hipsRatio);
    rawHips.updateMatrix();
    for (const {bone, shape: collider, offset: restOffset, tail, radius} of colliders) {
      const girth = factors[bone?.kind ?? 'root'][3];
      collider.offset.copy(restOffset);
      if (tail) collider.tail.copy(tail);
      if (!identity && bone) {
        collider.offset.applyMatrix4(bone.scale);
        if (tail) collider.tail.applyMatrix4(bone.scale);
      }
      collider.radius = radius * girth;
    }
    const headFactor = factors.head[0];
    if (offset) lookAt.offsetFromHeadBone.copy(offset).multiplyScalar(headFactor);

    const rotations = joints.map(({joint, bone, radius, rotation}) => {
      joint.settings.hitRadius = radius * factors[bone.kind][3];
      const posed = joint.bone.quaternion.clone();
      joint.bone.quaternion.copy(rotation);
      joint.bone.updateMatrix();
      return posed;
    });
    scene.updateMatrixWorld(true);
    for (const {joint} of joints) joint.setInitState();
    for (const [i, {joint}] of joints.entries()) {
      joint.bone.quaternion.copy(rotations[i]);
      joint.bone.updateMatrix();
    }
    scene.updateMatrixWorld(true);
    for (const [i, {joint}] of joints.entries()) restoreSpringTails(joint, tails[i]);

    const worldY = (name) => {
      const bone = records.get(rawBones[name].node);
      return bone.shaped.y + lift;
    };
    current = body;
    return identity ? {...bounds, crownY, headFactor} : {
      headY: worldY('head'), hipsY: worldY('hips'),
      footY: Math.min(...ankleNames.map(worldY)),
      crownY: worldY('head') + crownHeight * headFactor, headFactor,
    };
  }

  function registerDonor(groups) {
    const existing = new Set(records.keys());
    const addedSkeletons = new Set();
    const factors = bodyFactors(current);
    const identity = Object.keys(DEFAULT_BODY).every((key) => current[key] === 100);
    for (const group of groups) group.traverse((mesh) => {
      if (mesh.isSkinnedMesh) {
        registerSkeleton(mesh.skeleton, false);
        addedSkeletons.add(mesh.skeleton);
      }
    });
    for (const [node, bone] of records) {
      if (existing.has(node)) continue;
      compute(bone, factors);
      move(bone, lift, identity);
    }
    for (const skeleton of addedSkeletons) updateInverses(skeleton, skeletons.get(skeleton), identity);
    scene.updateMatrixWorld(true);
  }

  // Donor bones can be registered before the first body change.
  const defaultFactors = bodyFactors(DEFAULT_BODY);
  for (const bone of records.values()) compute(bone, defaultFactors);
  return {apply, registerDonor, targetRests, bounds, baseRestY};
}

function captureExtents(scene, registerSkeleton, feet) {
  let crownY = -Infinity;
  let soleY = Infinity;
  const candidates = [];
  const point = new Vector3();
  const transformed = new Vector3();
  scene.traverse((mesh) => {
    if (!mesh.isMesh) return;
    const position = mesh.geometry.getAttribute('position');
    if (!mesh.isSkinnedMesh) {
      for (let i = 0; i < position.count; i += 1) {
        crownY = Math.max(crownY, point.fromBufferAttribute(position, i).applyMatrix4(mesh.matrixWorld).y);
      }
      return;
    }
    const {geometry} = mesh;
    const bindings = registerSkeleton(mesh.skeleton, true);
    const indices = geometry.getAttribute('skinIndex');
    const weights = geometry.getAttribute('skinWeight');
    const bindSkin = bindings.map(({bone, inverse}) => bone.rest.clone().multiply(inverse));
    for (let i = 0; i < position.count; i += 1) {
      point.fromBufferAttribute(position, i).applyMatrix4(mesh.bindMatrix);
      let y = 0;
      let foot = false;
      for (let j = 0; j < 4; j += 1) {
        const weight = weights.getComponent(i, j);
        if (!weight) continue;
        const index = indices.getComponent(i, j);
        y += transformed.copy(point).applyMatrix4(bindSkin[index]).y * weight;
        foot ||= feet.has(bindings[index].bone.node);
      }
      crownY = Math.max(crownY, y);
      if (!foot || y > soleY + 0.05) continue;
      soleY = Math.min(soleY, y);
      const influences = [];
      for (let j = 0; j < 4; j += 1) {
        const weight = weights.getComponent(i, j);
        if (!weight) continue;
        const {bone, inverse} = bindings[indices.getComponent(i, j)];
        influences.push({bone, weight, point: point.clone().applyMatrix4(inverse)});
      }
      candidates.push({y, influences});
    }
  });
  return {candidates: candidates.filter(({y}) => y <= soleY + 0.05), soleY, crownY};
}

function lowestSole(candidates) {
  const point = new Vector3();
  let lowest = Infinity;
  for (const {influences} of candidates) {
    let y = 0;
    for (const {bone, weight, point: rest} of influences) {
      y += (point.copy(rest).applyMatrix4(bone.scale).applyMatrix4(bone.rest).y +
        bone.shaped.y - bone.position.y) * weight;
    }
    lowest = Math.min(lowest, y);
  }
  return lowest;
}
