import {Matrix4, Vector3} from 'three';

export function primaryMaterial(material) {
  return [].concat(material)[0];
}

export function flipFor(donorMetaVersion, targetMetaVersion) {
  const flip = new Matrix4();
  if (donorMetaVersion !== targetMetaVersion) flip.makeRotationY(Math.PI);
  return flip;
}

export function boneKey(name) {
  return name.startsWith('J_Bip') ? name : `donor:${name}`;
}

export function flippedRest(flip, donorRest) {
  return flip.clone().multiply(donorRest).multiply(flip);
}

export function bindShift(targetRest, donorRest) {
  const offset = new Vector3().setFromMatrixPosition(targetRest)
    .sub(new Vector3().setFromMatrixPosition(donorRest));
  return new Matrix4().makeTranslation(offset.x, offset.y, offset.z);
}

export function cloneLocal(parentRest, rest) {
  return parentRest.clone().invert().multiply(rest);
}

export function reboundInverse(rest, shift, flip) {
  return rest.clone().invert().multiply(shift).multiply(flip);
}

export function planChain(bone, hasKey) {
  const chain = [];
  for (let current = bone; current && !hasKey(boneKey(current.name)); current = current.parent) {
    chain.push(current);
  }
  return chain.reverse();
}

export function bindMatrix() {
  return new Matrix4();
}
