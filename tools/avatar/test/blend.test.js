import assert from 'node:assert/strict';
import test from 'node:test';

test('RED-159 / GREEN-159 zero weight copies the procedural quaternion exactly', async () => {
  const {blendQuat} = await import('../src/blend.js');
  const a = {x: -0, y: 0.1, z: 0.2, w: 0.9};
  const b = {x: 0, y: 1, z: 0, w: 0};
  const out = {};
  blendQuat(out, a, b, 0);
  assert.deepEqual(out, a);
});

test('GREEN-159 smoothstep fades and hips limits clamp at both ends', async () => {
  const {clampHips, weightAt} = await import('../src/blend.js');
  assert.deepEqual([-1, 0.075, 0.15, 0.3, 1].map((t) => weightAt('in', t)),
    [0, 0.15625, 0.5, 1, 1]);
  assert.deepEqual([-1, 0.1, 0.2, 0.4, 1].map((t) => weightAt('out', t)),
    [1, 0.84375, 0.5, 0, 0]);
  assert.equal(clampHips(0, 1, 2), 1 - 0.35 * 2);
  assert.equal(clampHips(1.05, 1, 2), 1.05);
  assert.equal(clampHips(2, 1, 2), 1 + 0.08 * 2);
});

test('GREEN-159 quaternion blend takes the shortest arc and supports aliasing', async () => {
  const {blendQuat} = await import('../src/blend.js');
  const a = {x: 0, y: 0, z: 0, w: 1};
  const b = {x: 0, y: -Math.SQRT1_2, z: 0, w: -Math.SQRT1_2};
  assert.equal(blendQuat(a, a, b, 0.5), a);
  assert.ok(Math.abs(a.y - Math.sin(Math.PI / 8)) < 1e-12);
  assert.ok(Math.abs(a.w - Math.cos(Math.PI / 8)) < 1e-12);
  blendQuat(a, a, b, 1);
  assert.deepEqual(a, b);
});
