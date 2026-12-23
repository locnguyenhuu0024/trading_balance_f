import assert from 'node:assert/strict';
import test from 'node:test';

function oldPacer() {
  const interval = 1000 / 30;
  let previous;
  let accumulator = 0;
  let sinceRender = 0;
  return {
    tick(time) {
      const delta = previous === undefined ? interval : time - previous;
      previous = time;
      accumulator += delta;
      sinceRender += delta;
      if (accumulator < interval) return null;
      const dt = Math.min(1 / 15, sinceRender / 1000);
      accumulator %= interval;
      sinceRender = 0;
      return dt;
    },
  };
}

function renderedIntervals(pacer, hz, targetFps) {
  const intervals = new Set();
  let last;
  for (let callback = 0; callback < 500; callback += 1) {
    const time = callback * 1000 / hz + (callback % 2 === 0 ? -0.3 : 0.3);
    const dt = pacer.tick(time, targetFps);
    if (dt === null) continue;
    if (callback > 50) intervals.add(callback - last);
    last = callback;
  }
  return [...intervals].sort((a, b) => a - b);
}

test('RED-167 / GREEN-167 jittered callbacks have a single render cadence', async (t) => {
  const createPacer = process.env.AVATAR_RED_167 === '1' ? oldPacer
    : (await import('../src/pacing.js')).createPacer;
  for (const hz of [60, 90, 120, 144]) {
    await t.test(`${hz} Hz`, () => {
      const old = renderedIntervals(oldPacer(), hz, 30);
      assert.ok(old.length > 1, `old gate intervals: ${old}`);
      for (const fps of [30, 60]) {
        const expected = Math.max(1, Math.floor(hz / fps + 0.1));
        assert.deepEqual(renderedIntervals(createPacer(), hz, fps), [expected],
          `${fps} fps target; old gate intervals: ${old}`);
      }
    });
  }
});

test('GREEN-167 pacer renders first, measures from last render and resets after a stall', async () => {
  const {createPacer} = await import('../src/pacing.js');
  const pacer = createPacer();
  assert.equal(pacer.tick(0, 30), 0);
  assert.equal(pacer.tick(16, 30), null);
  assert.equal(pacer.tick(33, 30), 0.033);
  assert.equal(pacer.tick(1000, 60), 1 / 15);
  pacer.reset();
  assert.equal(pacer.tick(10000, 30), 0);
  assert.equal(pacer.tick(10016, 30), null);
});
