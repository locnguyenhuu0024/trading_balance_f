import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {register} from 'node:module';
import {resolve} from 'node:path';
import test from 'node:test';
import {pathToFileURL} from 'node:url';

// Resolve Three from the offline build staging area when DEPS is supplied.
if (process.env.DEPS) {
  const hook = `export function resolve(specifier, context, next) {
    return next(specifier, specifier === 'three' ? {...context, parentURL: ${
      JSON.stringify(pathToFileURL(resolve(process.env.DEPS, 'avatar-tests.js')).href)
    }} : context);
  }`;
  register(`data:text/javascript,${encodeURIComponent(hook)}`, import.meta.url);
}

const {bindMatrix, boneKey, flipFor, planChain, primaryMaterial} = await import('../src/rebind.js');
const {Bone, BufferAttribute, BufferGeometry, Group, Matrix4, MeshBasicMaterial, Skeleton, SkinnedMesh, Vector3} =
  await import('three');
const {VRMHumanoid} = await import('@pixiv/three-vrm');
const {captureBody} = await import('../src/body.js');
const {ITEMS} = await import('../src/items.js');

// Load the transfer code without starting the browser renderer or importing motion assets.
const main = new URL('../src/main.js', import.meta.url);
const transferModule = readFileSync(main, 'utf8').split("document.addEventListener('DOMContentLoaded'")[0]
  .replace(/^import .* from '\.\/clips\.js';\r?\n/m, '')
  .replace(/from '(\.\/[^']+)'/g, (_, path) => `from '${new URL(path, main).href}'`);
const {transferDonor} = await import(`data:text/javascript,${encodeURIComponent(
  transferModule + '\nexport {transferDonor};',
)}`);

function fixture({angle = 16, shifted = true, staticChild = false, body, shapeFirst = false} = {}) {
  const donor = {scene: new Group(), meta: {metaVersion: '0'}};
  const target = {scene: new Group(), meta: {metaVersion: '1'}};
  const sourceParent = new Bone();
  const targetParent = new Bone();
  sourceParent.name = targetParent.name = 'J_Bip_C_Chest';
  donor.scene.add(sourceParent);
  target.scene.add(targetParent);
  sourceParent.position.set(0, 1, 0);
  targetParent.position.set(shifted ? 0.2 : 0, shifted ? 1.3 : 1, 0);
  targetParent.rotation.z = angle * Math.PI / 180;

  const child = new Bone();
  child.name = body ? 'J_Sec_Skirt' : 'J_Sec_Collar';
  child.position.set(0.1, 0.25, 0.15);
  sourceParent.add(child);
  child.updateMatrix();
  child.matrixAutoUpdate = !staticChild;
  donor.scene.updateMatrixWorld(true);
  target.scene.updateMatrixWorld(true);

  const targetMesh = new SkinnedMesh(new BufferGeometry(), new MeshBasicMaterial());
  targetMesh.bind(new Skeleton([targetParent]), new Matrix4());
  target.scene.add(targetMesh);
  const bodyRig = {
    targetRests: new Map([[targetParent, targetParent.matrixWorld.clone()]]),
    registerDonor() {},
  };
  for (const {prefixes} of Object.values(ITEMS)) {
    const mesh = new SkinnedMesh(new BufferGeometry(), new MeshBasicMaterial());
    mesh.material.name = prefixes[0];
    mesh.bind(new Skeleton([sourceParent, child]), new Matrix4());
    donor.scene.add(mesh);
  }

  if (body) {
    const hips = new Bone();
    hips.position.y = 0.9;
    const head = new Bone();
    head.position.y = 0.4;
    const leftFoot = new Bone();
    const rightFoot = new Bone();
    target.scene.add(hips, leftFoot, rightFoot);
    targetParent.add(head);
    target.humanoid = new VRMHumanoid({
      hips: {node: hips}, chest: {node: targetParent}, head: {node: head},
      leftFoot: {node: leftFoot}, rightFoot: {node: rightFoot},
    });
    target.scene.add(target.humanoid.normalizedHumanBonesRoot);
    targetMesh.geometry.setAttribute('position', new BufferAttribute(new Float32Array([0, 1, 0]), 3));
    targetMesh.geometry.setAttribute('skinIndex', new BufferAttribute(new Uint16Array(4), 4));
    targetMesh.geometry.setAttribute('skinWeight', new BufferAttribute(new Float32Array([1, 0, 0, 0]), 4));
    const rig = captureBody(target);
    if (shapeFirst) rig.apply(body);
    const {groups} = transferDonor(donor, target, rig);
    if (!shapeFirst) rig.apply(body);
    return {skeleton: groups.get('donut-chan:outfit').children[0].skeleton};
  }

  // The target can be animated when the donor arrives. Check the transfer at bind pose afterward.
  targetParent.rotation.z += 0.4;
  targetParent.position.y += 0.2;
  const {groups} = transferDonor(donor, target, bodyRig);
  targetParent.rotation.z -= 0.4;
  targetParent.position.y -= 0.2;
  target.scene.updateMatrixWorld(true);
  const skeleton = groups.get('donut-chan:outfit').children[0].skeleton;
  return {skeleton, target, targetParent, child, shift: new Vector3(shifted ? 0.2 : 0, shifted ? 0.3 : 0, 0)};
}

function assertBindVertex({skeleton, shift}, boneIndex) {
  const vertex = new Vector3(0.25, 1.2, -0.5);
  const actual = vertex.clone().applyMatrix4(skeleton.boneInverses[boneIndex])
    .applyMatrix4(skeleton.bones[boneIndex].matrixWorld);
  const expected = new Vector3(-vertex.x, vertex.y, -vertex.z).add(shift);
  assert.ok(actual.distanceTo(expected) < 1e-6, `expected ${expected.toArray()}, got ${actual.toArray()}`);
}

test('rebinds a mapped bone with a 16 degree target rest rotation from its bind inverse', () => {
  assertBindVertex(fixture(), 0);
});

test('rebinds a donor-only child under a rotated target parent', () => {
  assertBindVertex(fixture(), 1);
});

test('updates the world matrix of a clone whose source has matrixAutoUpdate disabled', () => {
  const rig = fixture({staticChild: true});
  const clone = rig.skeleton.bones[1];
  const {x, y, z} = rig.child.getWorldPosition(new Vector3());
  const expected = new Vector3(-x, y, -z).add(rig.shift);
  assert.ok(clone.getWorldPosition(new Vector3()).distanceTo(expected) < 1e-6);
  assert.equal(clone.matrixAutoUpdate, true);
  clone.position.x += 0.1;
  rig.target.scene.updateMatrixWorld(true);
  const worldDelta = new Vector3(0.1, 0, 0).applyQuaternion(rig.targetParent.quaternion);
  assert.ok(clone.getWorldPosition(new Vector3()).distanceTo(expected.add(worldDelta)) < 1e-6);
});

test('equal rest orientations and positions retain the previous rebound inverses', () => {
  const {skeleton, child} = fixture({angle: 0, shifted: false});
  const flip = flipFor('0', '1');
  for (const [i, source] of [child.parent, child].entries()) {
    const previous = flip.clone().multiply(source.matrixWorld.clone().invert());
    assert.ok(skeleton.boneInverses[i].elements.every((value, j) =>
      Math.abs(value - previous.elements[j]) < 1e-6));
  }
  assert.ok(bindMatrix().equals(new Matrix4()));
});

test('donor clone positions and bind inverses are independent of shape and outfit order', () => {
  const body = {build: 120, legs: 88, arms: 112, shoulders: 115, head: 85};
  const before = fixture({body, shapeFirst: true}).skeleton;
  const after = fixture({body}).skeleton;
  assert.deepEqual(before.bones.map(({position}) => position.toArray()),
    after.bones.map(({position}) => position.toArray()));
  assert.deepEqual(before.boneInverses, after.boneInverses);
  assert.match(before.bones[1].name, /^donor:.*Skirt/);

  const pristine = fixture({body: {build: 100, legs: 100, arms: 100, shoulders: 100, head: 100}}).skeleton;
  const vertex = new Vector3(0.25, 1.2, -0.5);
  const [shaped, rest] = [before, pristine].map(({bones, boneInverses}) =>
    vertex.clone().applyMatrix4(boneInverses[1]).applyMatrix4(bones[1].matrixWorld)
      .sub(new Vector3().setFromMatrixPosition(bones[1].matrixWorld)));
  rest.multiply(new Vector3(1.2, 0.88, 1.2));
  assert.ok(shaped.distanceTo(rest) < 1e-6);
});

test('flips about Y only for different VRM meta versions', () => {
  assert.ok(flipFor('0', '0').equals(new Matrix4()));
  assert.ok(flipFor('1', '1').equals(new Matrix4()));
  const flipped = new Vector3(1, 2, 3).applyMatrix4(flipFor('0', '1'));
  assert.ok(flipped.distanceTo(new Vector3(-1, 2, -3)) < 1e-6);
});

test('plans the missing donor chain from the nearest mapped ancestor', () => {
  const hips = {name: 'J_Bip_C_Hips'};
  const skirt = {name: 'J_Sec_Skirt', parent: hips};
  const hem = {name: 'J_Sec_Hem', parent: skirt};
  assert.equal(boneKey(hips.name), hips.name);
  assert.equal(boneKey(skirt.name), 'donor:J_Sec_Skirt');
  assert.deepEqual(planChain(hem, (key) => key === hips.name), [skirt, hem]);
  assert.deepEqual(planChain(hem, (key) => key === boneKey(skirt.name)), [hem]);
  assert.deepEqual(planChain(hips, (key) => key === hips.name), []);
  assert.deepEqual(planChain(hem, () => false), [hips, skirt, hem]);
});

test('selects the primary material from a single material or an array', () => {
  const surface = {name: 'surface'};
  const outline = {name: 'outline'};
  assert.equal(primaryMaterial([surface, outline]), surface);
  assert.equal(primaryMaterial(surface), surface);
});
