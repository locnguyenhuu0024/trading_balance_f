import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {NumberKeyframeTrack, Object3D, Quaternion, Vector3} from 'three';
import {GLTFLoader} from 'three/addons/loaders/GLTFLoader.js';
import {VRMHumanoid} from '@pixiv/three-vrm';
import {createVRMAnimationClip, VRMAnimationLoaderPlugin} from '@pixiv/three-vrm-animation';
import {CLIPS} from '../src/motion.js';

const RATE = 60;
const degrees = (radians) => radians * 180 / Math.PI;
const model = new URL('../../../assets/avatar/pixiv-sample.vrm', import.meta.url);
const loader = new GLTFLoader().register((parser) => new VRMAnimationLoaderPlugin(parser));

function pixivHumanoid() {
  const glb = readFileSync(model);
  const json = JSON.parse(glb.toString('utf8', 20, 20 + glb.readUInt32LE(12)));
  const nodes = json.nodes.map(({name, translation, rotation, scale}) => {
    const node = new Object3D();
    node.name = name;
    if (translation) node.position.fromArray(translation);
    if (rotation) node.quaternion.fromArray(rotation);
    if (scale) node.scale.fromArray(scale);
    return node;
  });
  json.nodes.forEach(({children}, index) => {
    for (const child of children ?? []) nodes[index].add(nodes[child]);
  });
  for (const root of json.scenes[json.scene ?? 0].nodes) nodes[root].updateMatrixWorld(true);
  const bones = json.extensions.VRMC_vrm.humanoid.humanBones;
  return new VRMHumanoid(Object.fromEntries(Object.entries(bones)
    .map(([name, {node}]) => [name, {node: nodes[node]}])));
}

async function readAnimation(id, humanoid) {
  const bytes = readFileSync(new URL(`../motions/${id}.vrma`, import.meta.url));
  const gltf = await loader.parseAsync(bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength), '');
  const animation = gltf.userData.vrmAnimations[0];
  const clip = createVRMAnimationClip(animation, {humanoid, meta: {metaVersion: '1'}});
  const tracks = new Map(clip.tracks.map((track) => [track.name, track]));
  const rotations = [...animation.humanoidTracks.rotation.keys()].flatMap((name) => {
    const node = humanoid.getNormalizedBoneNode(name);
    return node ? [{name, node, track: tracks.get(`${node.name}.quaternion`)}] : [];
  });
  const hips = humanoid.getNormalizedBoneNode('hips');
  const translation = tracks.get(`${hips.name}.position`);
  const hipsY = translation && new NumberKeyframeTrack(`${hips.name}.position[y]`,
    translation.times, translation.values.filter((_, index) => index % 3 === 1));
  return {duration: clip.duration, rotations, hips, hipsY};
}

function sample(track, time, out) {
  return out.fromArray(track.evaluate(time)).normalize();
}

function rotationMetrics(track, filtered, duration) {
  const original = track.createInterpolant();
  const smoothed = filtered.createInterpolant();
  const before = new Quaternion();
  const after = new Quaternion();
  const prevBefore = sample(original, 0, new Quaternion());
  const prevAfter = sample(smoothed, 0, new Quaternion());
  let oldSpeed;
  let newSpeed;
  let oldStep = 0;
  let newStep = 0;
  let deviation = 0;
  let deviationTime = 0;
  const segments = Math.ceil(duration * RATE);
  const dt = duration / segments;
  for (let i = 1; i <= segments; i += 1) {
    sample(original, i * dt, before);
    sample(smoothed, i * dt, after);
    const nextOldSpeed = degrees(prevBefore.angleTo(before)) / dt;
    const nextNewSpeed = degrees(prevAfter.angleTo(after)) / dt;
    if (i > 1) {
      oldStep = Math.max(oldStep, Math.abs(nextOldSpeed - oldSpeed));
      newStep = Math.max(newStep, Math.abs(nextNewSpeed - newSpeed));
    }
    const difference = degrees(before.angleTo(after));
    if (difference > deviation) {
      deviation = difference;
      deviationTime = i * dt;
    }
    oldSpeed = nextOldSpeed;
    newSpeed = nextNewSpeed;
    prevBefore.copy(before);
    prevAfter.copy(after);
  }
  return {oldStep, newStep, deviation, deviationTime};
}

function verifyEndpoints(original, filtered, size) {
  assert.equal(filtered.times[0], original.times[0]);
  assert.equal(filtered.times.at(-1), original.times.at(-1));
  for (const pick of [(v) => v.slice(0, size), (v) => v.slice(-size)]) {
    assert.deepEqual(pick(filtered.values), pick(original.values));
  }
}

function danceFootError({duration, hips, hipsY, rotations}, humanoid) {
  const feet = ['leftFoot', 'rightFoot'].map((name) => humanoid.getNormalizedBoneNode(name));
  const point = new Vector3();
  const restY = feet.map((foot) => foot.getWorldPosition(point).y);
  const samples = rotations.map(({node, track}) => ({node, interpolant: track.createInterpolant()}));
  const hipsSample = hipsY.createInterpolant();
  const steps = Math.ceil(duration * RATE * 2);
  let error = 0;
  for (let i = 0; i <= steps; i += 1) {
    const time = i * duration / steps;
    hips.position.y = hipsSample.evaluate(time)[0];
    for (const {node, interpolant} of samples) sample(interpolant, time, node.quaternion);
    const rise = Math.min(...feet.map((foot, index) => foot.getWorldPosition(point).y - restY[index]));
    error = Math.max(error, Math.abs(rise));
  }
  humanoid.resetNormalizedPose();
  return error;
}

test('RED-167 / GREEN-167 real VRMA smoothing reduces speed steps and preserves poses', async (t) => {
  const baseline = process.env.AVATAR_RED_167 === '1';
  const smoothing = baseline ? null : await import('../src/smooth.js');
  const humanoid = pixivHumanoid();
  let biggestOldStep = 0;
  let biggestNewStep = 0;
  for (const id of Object.keys(CLIPS)) {
    await t.test(id, async () => {
      const clip = await readAnimation(id, humanoid);
      let deviation = 0;
      let worstPose = '';
      let oldStep = 0;
      let newStep = 0;
      for (const rotation of clip.rotations) {
        const {name, track} = rotation;
        const filtered = track.clone();
        if (smoothing) {
          Object.assign(filtered, smoothing.smoothRotations(track.times, track.values,
            {lag: smoothing.rotationLag(id, name)}));
        }
        const metrics = rotationMetrics(track, filtered, clip.duration);
        oldStep = Math.max(oldStep, metrics.oldStep);
        newStep = Math.max(newStep, metrics.newStep);
        if (metrics.deviation > deviation) {
          deviation = metrics.deviation;
          worstPose = ` on ${name} at ${metrics.deviationTime.toFixed(3)} s`;
        }
        verifyEndpoints(track, filtered, 4);
        for (let i = 0; i < filtered.values.length; i += 4) {
          assert.ok(Math.abs(Math.hypot(...filtered.values.subarray(i, i + 4)) - 1) < 1e-6,
            `${name} at key ${i / 4}`);
        }
        rotation.track = filtered;
      }
      biggestOldStep = Math.max(biggestOldStep, oldStep);
      biggestNewStep = Math.max(biggestNewStep, newStep);
      let footError;
      if (id === 'dance') {
        const hipsY = clip.hipsY.clone();
        if (smoothing) Object.assign(hipsY, smoothing.smoothScalar(hipsY.times, hipsY.values));
        verifyEndpoints(clip.hipsY, hipsY, 1);
        footError = danceFootError({...clip, hipsY}, humanoid);
      }
      t.diagnostic(`${id} speed step ${oldStep.toFixed(2)} → ${newStep.toFixed(2)}°/s; deviation ${deviation.toFixed(3)}°${worstPose}` +
        (footError === undefined ? '' : `; planted foot error ${footError.toFixed(5)} m`));
      assert.ok(deviation <= 12, `${id} deviation ${deviation.toFixed(3)}°${worstPose} exceeds 12°`);
      if (footError !== undefined) assert.ok(footError <= 0.015, `dance foot error ${footError.toFixed(5)} m`);
    });
  }
  assert.ok(biggestOldStep > 0 && biggestNewStep <= 0.5 * biggestOldStep,
    `largest speed step: ${biggestOldStep.toFixed(2)} → ${biggestNewStep.toFixed(2)}°/s (at least 50% reduction required)`);
});
