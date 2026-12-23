export function maskIndex(positions, index, {minY, maxY, maxAbsX}) {
  function inside(vertex) {
    const x = positions[vertex * 3];
    const y = positions[vertex * 3 + 1];
    return minY < y && y < maxY && Math.abs(x) < maxAbsX;
  }

  const kept = [];
  for (let i = 0; i < index.length; i += 3) {
    const a = index[i];
    const b = index[i + 1];
    const c = index[i + 2];
    if (inside(a) && inside(b) && inside(c)) continue;
    kept.push(a, b, c);
  }
  return kept;
}
