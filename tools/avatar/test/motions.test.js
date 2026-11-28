import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';

const durations = {
  cheer: 2.5, dance: 6, clap: 2, wave: 2, stretch: 3, think: 3, shrug: 2, headInHands: 3.5,
};
const directory = new URL('../motions/', import.meta.url);
const extension = 'VRMC_vrm_animation';

function readClip(id) {
  try {
    return readFileSync(new URL(`${id}.vrma`, directory));
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
    return undefined;
  }
}

function parseGlb(glb) {
  assert.equal(glb.toString('ascii', 0, 4), 'glTF');
  assert.equal(glb.readUInt32LE(4), 2, 'expected GLB version 2');
  assert.equal(glb.readUInt32LE(8), glb.length, 'invalid GLB length');
  assert.equal(glb.toString('ascii', 16, 20), 'JSON');
  const jsonEnd = 20 + glb.readUInt32LE(12);
  assert.ok(jsonEnd + 8 <= glb.length, 'missing binary chunk');
  const json = JSON.parse(glb.toString('utf8', 20, jsonEnd));
  assert.equal(glb.readUInt32LE(jsonEnd + 4), 0x004e4942, 'expected BIN chunk');
  const binaryStart = jsonEnd + 8;
  assert.equal(binaryStart + glb.readUInt32LE(jsonEnd), glb.length, 'invalid BIN length');
  return {json, binary: glb.subarray(binaryStart)};
}

function samplerEnd(json, binary, input) {
  const accessor = json.accessors?.[input];
  assert.ok(accessor, `missing sampler input accessor ${input}`);
  assert.equal(accessor.type, 'SCALAR');
  assert.equal(accessor.componentType, 5126, 'key times must be floats');
  assert.ok(Number.isInteger(accessor.count) && accessor.count > 0, 'empty key times');
  assert.ok(!accessor.sparse, 'expected dense key times from Blender');
  const view = json.bufferViews?.[accessor.bufferView];
  assert.equal(view?.buffer, 0, 'key times must use the GLB binary buffer');
  const offset = accessor.byteOffset ?? 0;
  const viewOffset = view.byteOffset ?? 0;
  const stride = view.byteStride ?? 4;
  assert.ok(stride >= 4 && offset >= 0 && viewOffset >= 0, 'invalid key time layout');
  assert.ok(offset + (accessor.count - 1) * stride + 4 <= view.byteLength, 'key times exceed buffer view');
  assert.ok(viewOffset + view.byteLength <= binary.length, 'buffer view exceeds binary chunk');

  let previous = -Infinity;
  for (let index = 0; index < accessor.count; index++) {
    const time = binary.readFloatLE(viewOffset + offset + index * stride);
    assert.ok(Number.isFinite(time) && time >= 0 && time > previous, 'invalid key time sequence');
    previous = time;
  }
  return previous;
}

test('RED-160 / GREEN-160 validates the VRMA catalogue and size budget', async (t) => {
  const clips = Object.entries(durations).map(([id, seconds]) => ({id, seconds, glb: readClip(id)}));
  const missing = clips.filter(({glb}) => !glb).map(({id}) => `${id}.vrma`);
  const missingMessage = `missing generated VRMA files: ${missing.join(', ')}`;
  if (process.env.REQUIRE_MOTIONS === '1') {
    assert.equal(missing.length, 0, missingMessage);
  } else if (missing.length === clips.length) {
    t.skip(missingMessage);
    return;
  }

  let totalBytes = 0;
  for (const {id, glb, seconds} of clips) {
    await t.test(`${id}.vrma`, {skip: !glb && 'missing generated VRMA file'}, () => {
      totalBytes += glb.length;
      assert.ok(glb.length <= 120_000, `clip is ${glb.length} bytes (limit 120000)`);
      const {json, binary} = parseGlb(glb);
      assert.ok(json.extensionsUsed?.includes(extension), `missing ${extension} in extensionsUsed`);
      const vrma = json.extensions?.[extension];
      assert.equal(vrma?.specVersion, '1.0');

      const bones = vrma.humanoid?.humanBones;
      assert.ok(Number.isInteger(bones?.hips?.node), 'missing humanoid hips node');
      const humanoidNodes = new Set(Object.values(bones).map(({node}) => node));
      for (const node of humanoidNodes) {
        assert.ok(Number.isInteger(node) && json.nodes?.[node], `invalid humanoid node ${node}`);
      }
      const nonHumanoidNodes = new Set([
        vrma.lookAt?.node,
        ...Object.values(vrma.expressions?.preset ?? {}).map(({node}) => node),
        ...Object.values(vrma.expressions?.custom ?? {}).map(({node}) => node),
      ]);

      let duration = 0;
      assert.ok(json.animations?.length, 'missing animations');
      for (const {channels, samplers} of json.animations) {
        assert.ok(channels?.length, 'missing animation channels');
        assert.ok(samplers?.length, 'missing animation samplers');
        for (const {target, sampler} of channels) {
          assert.ok(samplers[sampler], `missing channel sampler ${sampler}`);
          assert.ok(humanoidNodes.has(target.node) && !nonHumanoidNodes.has(target.node),
            `channel targets non-humanoid node ${target.node}`);
          assert.ok(target.path === 'rotation' || (target.node === bones.hips.node && target.path === 'translation'),
            `unexpected ${target.path} channel on node ${target.node}`);
        }
        for (const {input} of samplers) {
          duration = Math.max(duration, samplerEnd(json, binary, input));
        }
      }
      assert.ok(duration >= seconds * 0.8 && duration <= seconds * 1.2,
        `duration ${duration}s differs from ${seconds}s by more than 20%`);
    });
  }
  assert.ok(totalBytes <= 600_000, `catalogue is ${totalBytes} bytes (limit 600000)`);
});
