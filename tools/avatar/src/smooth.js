import {LinearInterpolant, Quaternion, QuaternionLinearInterpolant} from 'three';
import {blendQuat} from './blend.js';

const END_BLEND = 0.05;
const LAG_RAMP = 0.3;

function edgeWeight(time, start, end, span) {
  const t = Math.min(1, (time - start) / span, (end - time) / span);
  return t * t * (3 - 2 * t);
}

export function rotationLag(id, bone) {
  if (id === 'clap' || id === 'headInHands') return 0;
  if (bone === 'head' || bone === 'neck') return 0.03;
  if (bone.endsWith('LowerArm')) return id === 'dance' ? 0 : 0.02;
  if (bone.endsWith('Hand')) return 0.04;
  return 0;
}

function alignedQuaternions(values) {
  const aligned = new Float64Array(values);
  const previous = new Quaternion();
  const current = new Quaternion();
  for (let offset = 0; offset < aligned.length; offset += 4) {
    current.fromArray(aligned, offset).normalize();
    if (offset && previous.dot(current) < 0) {
      current.set(-current.x, -current.y, -current.z, -current.w);
    }
    current.toArray(aligned, offset);
    previous.copy(current);
  }
  return aligned;
}

function smooth(times, values, rotation, {rate = 60, sigma = 0.03, lag = 0}) {
  if (times.length < 2) return {times: times.slice(), values: values.slice()};
  const size = rotation ? 4 : 1;
  const start = times[0];
  const end = times[times.length - 1];
  const steps = Math.max(1, Math.round((end - start) * rate));
  const step = (end - start) / steps;
  const filteredTimes = new times.constructor(steps + 1);
  const filteredValues = new values.constructor((steps + 1) * size);
  const samples = new Float64Array(filteredValues.length);
  const source = rotation
    ? new QuaternionLinearInterpolant(times, alignedQuaternions(values), size)
    : new LinearInterpolant(times, values, size);

  for (let i = 0; i <= steps; i += 1) {
    const time = i === steps ? end : start + i * step;
    filteredTimes[i] = time;
    const effectiveLag = lag * edgeWeight(time, start, end, LAG_RAMP);
    samples.set(source.evaluate(time - effectiveLag), i * size);
  }

  const radius = Math.floor(3 * sigma / step);
  const kernel = Array.from({length: radius + 1}, (_, i) =>
    i === 0 ? 1 : Math.exp(-0.5 * (i * step / sigma) ** 2));
  const sum = 1 + 2 * kernel.slice(1).reduce((total, weight) => total + weight, 0);
  const filtered = new Float64Array(size);
  const original = new Quaternion();
  const result = new Quaternion();
  for (let i = 1; i < steps; i += 1) {
    filtered.fill(0);
    for (let j = -radius; j <= radius; j += 1) {
      const offset = Math.max(0, Math.min(steps, i + j)) * size;
      for (let c = 0; c < size; c += 1) {
        filtered[c] += samples[offset + c] * kernel[Math.abs(j)];
      }
    }
    const time = filteredTimes[i];
    const pose = source.evaluate(time);
    const weight = edgeWeight(time, start, end, END_BLEND);
    if (rotation) {
      original.fromArray(pose).normalize();
      result.fromArray(filtered).normalize();
      blendQuat(result, original, result, weight).toArray(filteredValues, i * size);
    } else {
      filteredValues[i] = pose[0] + (filtered[0] / sum - pose[0]) * weight;
    }
  }
  for (let c = 0; c < size; c += 1) {
    filteredValues[c] = values[c];
    filteredValues[steps * size + c] = values[values.length - size + c];
  }
  return {times: filteredTimes, values: filteredValues};
}

export function smoothRotations(times, values, options = {}) {
  return smooth(times, values, true, options);
}

export function smoothScalar(times, values, options = {}) {
  return smooth(times, values, false, options);
}
