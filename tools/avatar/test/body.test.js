import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {Matrix4, NumberKeyframeTrack, Object3D, OrthographicCamera, Vector3} from 'three';
import {GLTFLoader} from 'three/addons/loaders/GLTFLoader.js';
import {VRMLoaderPlugin, VRMUtils} from '@pixiv/three-vrm';

test('RED-168 / GREEN-168 exports the approved body ranges', async () => {
  const {BODY_RANGES} = await import('../src/body.js');
  assert.deepEqual(BODY_RANGES, {
    build: [85, 120], legs: [88, 112], arms: [90, 112], shoulders: [90, 115], head: [85, 115],
  });
});

const {BODY_RANGES, DEFAULT_BODY, captureBody, rebaseHips} = await import('../src/body.js');
const {frame} = await import('../src/framing.js');
const {createHitTest, HIT_RADII} = await import('../src/hit.js');
const extremes = Object.entries(BODY_RANGES).reduce((bodies, [part, range]) =>
  bodies.flatMap((body) => range.map((value) => ({...body, [part]: value}))), [{}]);

async function loadModel(id) {
  const glb = readFileSync(new URL(`../../../assets/avatar/${id}.vrm`, import.meta.url));
  const jsonEnd = 20 + glb.readUInt32LE(12);
  const json = JSON.parse(glb.toString('utf8', 20, jsonEnd));
  const bin = glb.subarray(jsonEnd);
  // Keep the original BIN chunk. No image decoding is needed for bind geometry.
  json.materials = json.materials.map(({name}) => ({name}));
  for (const material of json.extensions.VRM?.materialProperties ?? []) material.textureProperties = {};
  delete json.images;
  delete json.textures;
  const jsonBytes = Buffer.from(JSON.stringify(json));
  const length = Math.ceil(jsonBytes.length / 4) * 4;
  const bytes = new ArrayBuffer(20 + length + bin.length);
  const output = Buffer.from(bytes);
  glb.copy(output, 0, 0, 20);
  output.writeUInt32LE(output.length, 8);
  output.writeUInt32LE(length, 12);
  output.fill(0x20, 20, 20 + length);
  jsonBytes.copy(output, 20);
  bin.copy(output, 20 + length);

  const loader = new GLTFLoader();
  loader.register((parser) => new VRMLoaderPlugin(parser));
  const {userData: {vrm}} = await loader.parseAsync(bytes, '');
  VRMUtils.removeUnnecessaryVertices(vrm.scene);
  VRMUtils.combineSkeletons(vrm.scene);
  return vrm;
}

function matrices(vrm) {
  const state = [];
  vrm.scene.traverse((node) => {
    if (node.isBone) state.push(node.position.toArray(), node.quaternion.toArray(), node.scale.toArray());
    if (node.isSkinnedMesh) state.push(...node.skeleton.boneInverses.map((inverse) => inverse.toArray()));
  });
  return state;
}

function close(actual, expected, detail, tolerance = 1e-6) {
  assert.ok(Math.abs(actual - expected) <= tolerance, `${detail}: ${actual} vs ${expected}`);
}

function skinExtents(meshes) {
  let leftSole = Infinity, rightSole = Infinity, crown = -Infinity;
  const point = new Vector3();
  let finite = true;
  for (const mesh of meshes) {
    const positions = mesh.geometry.getAttribute('position');
    for (let i = 0; i < positions.count; i += 1) {
      mesh.getVertexPosition(i, point).applyMatrix4(mesh.matrixWorld);
      finite &&= point.toArray().every(Number.isFinite);
      if (point.x > 0) leftSole = Math.min(leftSole, point.y);
      if (point.x < 0) rightSole = Math.min(rightSole, point.y);
      crown = Math.max(crown, point.y);
    }
  }
  return {leftSole, rightSole, crown, finite};
}

function worldScale(bone, original, shaped) {
  // Factor out the pristine inverse and express the deformation along bind-world axes.
  const rotation = new Matrix4().extractRotation(bone.matrixWorld);
  const scale = rotation.clone().multiply(shaped).multiply(original.clone().invert())
    .multiply(rotation.clone().invert());
  return [scale.elements[0], scale.elements[5], scale.elements[10]];
}

test('rebases hips samples in place for an existing interpolant and restores base values', () => {
  const track = new NumberKeyframeTrack('Hips.position[y]', [0, 1], [0.9, 1.1]);
  const baseValues = track.values.slice();
  const sample = track.createInterpolant();
  close(sample.evaluate(0.5)[0], 1, 'original interpolation');
  rebaseHips(track, baseValues, 0.9, 0.99);
  close(sample.evaluate(0.5)[0], 1.1, 'rebased interpolation');
  rebaseHips(track, baseValues, 0.9, 0.9);
  assert.deepEqual(track.values, baseValues);
});

test('hit tests use the current head and body radii', () => {
  const camera = new OrthographicCamera(-1, 1, 1, -1, 0.1, 10);
  camera.position.z = 2;
  camera.updateMatrixWorld();
  const hit = createHitTest(camera, {clientWidth: 200, clientHeight: 200});
  const bones = {head: new Object3D(), chest: new Object3D(), hips: new Object3D()};
  bones.head.position.y = 0.7;
  bones.hips.position.y = -0.4;
  const radii = {head: HIT_RADII.head * 1.15, body: HIT_RADII.body * 1.2};
  assert.equal(hit(112, 30, bones), 'outside');
  assert.equal(hit(112, 30, bones, radii), 'head');
  assert.equal(hit(118, 120, bones), 'outside');
  assert.equal(hit(118, 120, bones, radii), 'body');
});

for (const id of ['pixiv-sample', 'donut-chan']) {
  test(`${id} bind geometry follows all 32 extreme combinations`, async (t) => {
    const vrm = await loadModel(id);
    const rig = captureBody(vrm);
    const identity = matrices(vrm);
    const normalized = structuredClone(vrm.humanoid.normalizedRestPose);
    const meshes = [];
    const bindings = new Map();
    vrm.scene.traverse((node) => {
      if (!node.isSkinnedMesh) return;
      meshes.push(node);
      node.skeleton.bones.forEach((bone, index) => bindings.set(bone.name, {
        bone, index, skeleton: node.skeleton, original: node.skeleton.boneInverses[index].clone(),
      }));
    });
    const base = skinExtents(meshes);
    const errors = [];
    let maxSoleDrift = 0, maxSoleAsymmetry = 0, maxLegAsymmetry = 0, maxAimError = 0;
    for (const body of extremes) {
      const label = Object.values(body).join('/');
      const shape = rig.apply(body);
      const actual = skinExtents(meshes);
      const floor = Math.min(base.leftSole, base.rightSole);
      const soleDrift = Math.abs(Math.min(actual.leftSole, actual.rightSole) - floor);
      const soleAsymmetry = Math.abs(actual.leftSole - actual.rightSole);
      maxSoleDrift = Math.max(maxSoleDrift, soleDrift);
      maxSoleAsymmetry = Math.max(maxSoleAsymmetry, soleAsymmetry);
      if (!actual.finite || !matrices(vrm).flat().every(Number.isFinite)) errors.push(`${label} non-finite`);
      if (soleDrift > 0.001 || soleAsymmetry > 0.001) {
        errors.push(`${label} sole drift ${(soleDrift * 1000).toFixed(3)} mm, side difference ${(soleAsymmetry * 1000).toFixed(3)} mm`);
      }
      for (const mode of ['half', 'full']) {
        const {centerY, halfHeight} = frame(rig.bounds, mode, shape);
        if (actual.crown > centerY + halfHeight) errors.push(`${label} crown outside ${mode} framing`);
      }
      const y = vrm.humanoid.normalizedRestPose.hips.position[1];
      if (Math.abs(y - shape.hipsY) > 1e-6) errors.push(`${label} normalized hips differs from shaped rest`);
      for (const name of ['UpperLeg', 'LowerLeg', 'Foot', 'Toes', 'UpperArm', 'LowerArm', 'Hand']) {
        const key = name[0].toLowerCase() + name.slice(1);
        const left = vrm.humanoid.getRawBoneNode(`left${name}`)?.getWorldPosition(new Vector3());
        const right = vrm.humanoid.getRawBoneNode(`right${name}`)?.getWorldPosition(new Vector3());
        if (!left || !right) continue;
        right.x *= -1;
        const asymmetry = left.distanceTo(right);
        maxLegAsymmetry = Math.max(maxLegAsymmetry, asymmetry);
        if (asymmetry > 0.001) errors.push(`${label} ${key} side difference ${(asymmetry * 1000).toFixed(3)} mm`);
      }
      if (id === 'pixiv-sample') {
        for (const side of ['L', 'R']) {
          const [aim, leg] = ['Aim', 'Bip'].map((prefix) => bindings.get(`J_${prefix}_${side}_UpperLeg`))
            .map(({bone, original, skeleton, index}) => worldScale(bone, original, skeleton.boneInverses[index]));
          const error = Math.max(...aim.map((factor, axis) => Math.abs(factor - leg[axis])));
          maxAimError = Math.max(maxAimError, error);
          if (error > 1e-6) errors.push(`${label} ${side} aim factors ${aim} differ from leg ${leg}`);
        }
      }
    }
    t.diagnostic(`max floor drift ${(maxSoleDrift * 1000).toFixed(3)} mm, sole side difference ${(maxSoleAsymmetry * 1000).toFixed(3)} mm, limb side difference ${(maxLegAsymmetry * 1000).toFixed(3)} mm, aim factor difference ${maxAimError.toExponential(2)}`);
    assert.deepEqual(errors, []);
    const b = extremes.at(-1);
    const direct = matrices(vrm);
    rig.apply(extremes[0]);
    rig.apply(b);
    assert.deepEqual(matrices(vrm), direct);
    rig.apply(DEFAULT_BODY);
    assert.deepEqual(matrices(vrm), identity);
    assert.deepEqual(vrm.humanoid.normalizedRestPose, normalized);
  });
}

test('bind deformation uses world-axis class factors and keeps rest rotations', async () => {
  const vrm = await loadModel('pixiv-sample');
  const rig = captureBody(vrm);
  const {humanoid} = vrm;
  const body = {build: 120, legs: 88, arms: 112, shoulders: 115, head: 85};
  const cases = [
    ['hips', [1.2, 1, 1.2]], ['spine', [1.2, 1, 1.2]], ['chest', [1.2, 1, 1.2]],
    ['upperChest', [1.2, 1, 1.2]], ['neck', [1.16, 1, 1.16]], ['head', [0.85, 0.85, 0.85]],
    ['leftEye', [0.85, 0.85, 0.85]], ['leftShoulder', [1.38, 1, 1.2]],
    ['leftUpperArm', [1.12, 1.16, 1.16]], ['leftLowerArm', [1.12, 1.16, 1.16]],
    ['leftHand', [1.06, 1.06, 1.06]], ['leftIndexProximal', [1.06, 1.06, 1.06]],
    ['leftUpperLeg', [1.16, 0.88, 1.16]], ['leftLowerLeg', [1.16, 0.88, 1.16]],
    ['leftFoot', [1.06, 1.06, 1.06]], ['leftToes', [1.06, 1.06, 1.06]],
    ['J_Sec_Hair1_01', [0.85, 0.85, 0.85]], ['J_Sec_L_TopsUpperLegBack', [1.16, 0.88, 1.16]],
  ];
  const bindings = new Map();
  vrm.scene.traverse((mesh) => {
    if (!mesh.isSkinnedMesh) return;
    mesh.skeleton.bones.forEach((bone, index) => {
      bindings.set(bone.name, {bone, index, skeleton: mesh.skeleton,
        rest: bone.matrixWorld.clone(), inverse: mesh.skeleton.boneInverses[index].clone()});
    });
  });
  rig.apply(body);
  const vertex = new Vector3(0.21, 1.02, -0.14);
  for (const [name, factors] of cases) {
    const node = humanoid.getRawBoneNode(name);
    const {bone, index, skeleton, rest, inverse} = bindings.get(node?.name ?? name);
    const actual = vertex.clone().applyMatrix4(skeleton.boneInverses[index]).applyMatrix4(bone.matrixWorld);
    const expected = vertex.clone().applyMatrix4(inverse).applyMatrix4(rest)
      .sub(new Vector3().setFromMatrixPosition(rest)).multiply(new Vector3(...factors))
      .add(new Vector3().setFromMatrixPosition(bone.matrixWorld));
    close(actual.distanceTo(expected), 0, name);
    const rotation = new Matrix4().extractRotation(bone.matrixWorld);
    assert.deepEqual(rotation.elements, new Matrix4().extractRotation(rest).elements, name);
  }
});

test('spring colliders and look-at scale while joint pose, tail direction and velocity persist', async () => {
  const vrm = await loadModel('pixiv-sample');
  const rig = captureBody(vrm);
  const {colliders, joints} = vrm.springBoneManager;
  const head = colliders.find(({parent}) => parent.name === 'J_Bip_C_Head');
  const arm = colliders.find(({parent}) => parent.name === 'J_Bip_L_UpperArm');
  const torso = colliders.find(({parent, shape}) => parent.name === 'J_Bip_C_UpperChest' && shape.tail);
  const hair = [...joints].find(({bone}) => bone.name === 'J_Sec_Hair1_01');
  const lookOffset = vrm.lookAt.offsetFromHeadBone.clone();
  const colliderTests = [[head, [0.85, 0.85, 0.85], 0.85], [arm, [1.12, 1.16, 1.16], 1.16],
    [torso, [1.2, 1, 1.2], 1.2]].map(([{shape, parent}, factors, girth]) => {
    const rotation = new Matrix4().extractRotation(parent.matrixWorld);
    const transform = rotation.clone().invert().multiply(new Matrix4().makeScale(...factors)).multiply(rotation);
    return {shape, radius: shape.radius * girth, offset: shape.offset.clone().applyMatrix4(transform),
      tail: shape.tail?.clone().applyMatrix4(transform)};
  });
  const tailState = () => {
    const center = hair.center?.matrixWorld ?? new Matrix4();
    const tail = hair._currentTail.clone().applyMatrix4(center);
    return {direction: tail.clone().sub(hair.bone.getWorldPosition(new Vector3())).normalize(),
      velocity: tail.sub(hair._prevTail.clone().applyMatrix4(center))};
  };
  hair._prevTail.x += 0.001;
  hair.bone.rotateZ(0.1);
  hair.bone.updateMatrix();
  vrm.scene.updateMatrixWorld(true);
  const pose = hair.bone.quaternion.clone();
  const restRadius = hair.settings.hitRadius;
  const before = tailState();
  rig.apply({build: 120, legs: 88, arms: 112, shoulders: 115, head: 85});
  for (const {shape, radius, offset, tail} of colliderTests) {
    close(shape.radius, radius, 'collider radius');
    close(shape.offset.distanceTo(offset), 0, 'collider offset');
    if (tail) close(shape.tail.distanceTo(tail), 0, 'collider tail');
  }
  const after = tailState();
  assert.ok(hair.bone.quaternion.equals(pose));
  close(hair.settings.hitRadius, restRadius * 0.85, 'hair hit radius');
  close(after.direction.distanceTo(before.direction), 0, 'spring direction');
  close(after.velocity.distanceTo(before.velocity), 0, 'spring velocity');
  close(vrm.lookAt.offsetFromHeadBone.distanceTo(lookOffset.multiplyScalar(0.85)), 0, 'look-at offset');
});
