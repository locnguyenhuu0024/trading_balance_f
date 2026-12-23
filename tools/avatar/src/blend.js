function smoothstep(value) {
  const t = Math.min(1, Math.max(0, value));
  return t * t * (3 - 2 * t);
}

export function weightAt(phase, elapsed) {
  if (phase === 'in') return smoothstep(elapsed / 0.45);
  if (phase === 'out') return 1 - smoothstep(elapsed / 0.55);
  return 1;
}

export function spring({value, velocity}, target, dt, halfLife) {
  // At halfLife a step from rest has half its initial displacement remaining.
  const frequency = 1.67834699001666 / halfLife;
  const offset = value - target;
  const slope = velocity + frequency * offset;
  const decay = Math.exp(-frequency * dt);
  const nextOffset = (offset + slope * dt) * decay;
  const nextVelocity = (velocity - frequency * slope * dt) * decay;
  if (Math.abs(nextOffset) < 0.0001 && Math.abs(nextVelocity) < 0.0001) {
    return {value: target, velocity: 0, settled: true};
  }
  return {value: target + nextOffset, velocity: nextVelocity, settled: false};
}

function writeQuat(out, x, y, z, w) {
  if (typeof out.set === 'function') return out.set(x, y, z, w);
  Object.assign(out, {x, y, z, w});
  return out;
}

export function blendQuat(out, a, b, w) {
  if (w === 0) return writeQuat(out, a.x, a.y, a.z, a.w);
  if (w === 1) return writeQuat(out, b.x, b.y, b.z, b.w);

  const dot = a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w;
  const sign = dot < 0 ? -1 : 1;
  const cos = Math.min(1, Math.abs(dot));
  let from = 1 - w;
  let to = w * sign;
  if (cos < 1 - Number.EPSILON) {
    const angle = Math.acos(cos);
    const sine = Math.sin(angle);
    from = Math.sin((1 - w) * angle) / sine;
    to = sign * Math.sin(w * angle) / sine;
  }

  const x = from * a.x + to * b.x;
  const y = from * a.y + to * b.y;
  const z = from * a.z + to * b.z;
  const scalar = from * a.w + to * b.w;
  const length = Math.hypot(x, y, z, scalar);
  return writeQuat(out, x / length, y / length, z / length, scalar / length);
}

export function clampHips(y, restY, span) {
  return Math.max(restY - 0.35 * span, Math.min(restY + 0.08 * span, y));
}
