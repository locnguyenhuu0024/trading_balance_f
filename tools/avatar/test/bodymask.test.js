import assert from 'node:assert/strict';
import test from 'node:test';

test('body mask drops only fully inside triangles and preserves the original index', async () => {
  const {maskIndex} = await import('../src/bodymask.js');
  const positions = new Float32Array([
    0, 1, 0, 0.5, 1, 0, -0.5, 1, 0, // Inside.
    0, 2, 0, 1, 1, 0, 0, 0, 0, // On the bounds.
    0, 3, 0, 1.5, 3, 0, -1.5, 3, 0, // Outside.
  ]);
  const index = new Uint16Array([0, 1, 2, 2, 1, 3, 0, 4, 1, 0, 2, 5, 6, 7, 8]);
  const originalPositions = positions.slice();
  const originalIndex = index.slice();
  const masked = maskIndex(positions, index, {minY: 0, maxY: 2, maxAbsX: 1});
  assert.deepEqual([...masked], [2, 1, 3, 0, 4, 1, 0, 2, 5, 6, 7, 8]);
  assert.deepEqual(positions, originalPositions);
  assert.deepEqual(index, originalIndex);
});
