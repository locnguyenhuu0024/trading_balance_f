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
  assert.deepEqual([-1, 0.1125, 0.225, 0.45, 1].map((t) => weightAt('in', t)),
    [0, 0.15625, 0.5, 1, 1]);
  assert.deepEqual([-1, 0.1375, 0.275, 0.55, 1].map((t) => weightAt('out', t)),
    [1, 0.84375, 0.5, 0, 0]);
  assert.equal(clampHips(0, 1, 2), 1 - 0.35 * 2);
  assert.equal(clampHips(1.05, 1, 2), 1.05);
  assert.equal(clampHips(2, 1, 2), 1 + 0.08 * 2);
});

test('RED-167 / GREEN-167 spring step has no jump or overshoot and settles', async () => {
  const {spring = (_, target) => ({value: target, velocity: 0, settled: true})} =
    await import('../src/blend.js');
  const initial = {value: 0, velocity: 0};
  for (const dt of [1 / 144, 1 / 60, 1 / 30, 1 / 15]) {
    let state = spring(initial, 1, dt, 0.1);
    assert.ok(state.value > 0 && state.value < 0.5, `first step: ${state.value} at ${dt}s`);
    assert.equal(state.settled, false);
    for (let t = dt; t < 1; t += dt) {
      const next = spring(state, 1, dt, 0.1);
      assert.ok(next.value >= state.value && next.value <= 1);
      state = next;
    }
    assert.ok(state.settled && Math.abs(1 - state.value) < 0.001);
  }
  assert.deepEqual(initial, {value: 0, velocity: 0});
  const whole = spring(initial, 1, 1 / 15, 0.1);
  const split = spring(spring(initial, 1, 1 / 30, 0.1), 1, 1 / 30, 0.1);
  assert.ok(Math.abs(whole.value - split.value) < 1e-12);
  assert.ok(Math.abs(whole.velocity - split.velocity) < 1e-12);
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
