import {
  AmbientLight, AnimationMixer, BufferAttribute, DirectionalLight, Group, LoadingManager, LoopOnce,
  NumberKeyframeTrack, Object3D, OrthographicCamera, Quaternion, Scene, Skeleton,
  SkinnedMesh, Source, Vector3, WebGLRenderer,
} from 'three';
import {GLTFLoader} from 'three/addons/loaders/GLTFLoader.js';
import {VRMLoaderPlugin, VRMUtils} from '@pixiv/three-vrm';
import {createVRMAnimationClip, VRMAnimationLoaderPlugin, VRMLookAtQuaternionProxy} from '@pixiv/three-vrm-animation';
import {blendQuat, clampHips, spring, weightAt} from './blend.js';
import {captureBody, DEFAULT_BODY, rebaseHips} from './body.js';
import {maskIndex} from './bodymask.js';
import {connect, send} from './bridge.js';
import {createAssembler} from './chunks.js';
import {CLIP_BYTES} from './clips.js';
import {frame as frameAvatar, HEAD_MARGIN} from './framing.js';
import {createClassifier} from './gesture.js';
import {createHitTest, HIT_RADII} from './hit.js';
import {ITEMS, itemForMaterial, resolveOutfit} from './items.js';
import {motion, step, targets} from './mood.js';
import {MODELS, resolveModel} from './models.js';
import {CLIPS, createMotionScheduler} from './motion.js';
import {createPacer} from './pacing.js';
import {axisSign, restPose} from './pose.js';
import {bindMatrix, bindShift, boneKey, cloneLocal, flipFor, flippedRest, planChain, primaryMaterial,
  reboundInverse} from './rebind.js';
import {colorize, luminance, parseHex, partForMaterial} from './recolor.js';
import {rotationLag, smoothRotations, smoothScalar} from './smooth.js';

const COLOR_INTERVAL_MS = 100;
const EXPRESSIONS = ['happy', 'sad', 'relaxed', 'surprised', 'blink'];
const ITEM_IDS = Object.keys(ITEMS);
const Z_AXIS = new Vector3(0, 0, 1);

function materialName({material}) {
  return primaryMaterial(material)?.name;
}

async function fetchModel(url) {
  const response = await fetch(url, {redirect: 'error'});
  if (!response.ok) throw new Error(`Model load failed (${response.status})`);
  return response.arrayBuffer();
}

function collectResources(roots) {
  const geometries = new Set();
  const materials = new Set();
  const skeletons = new Set();
  const textures = new Set();
  for (const root of roots) {
    root.traverse(({geometry, material, skeleton}) => {
      if (geometry) geometries.add(geometry);
      if (skeleton) skeletons.add(skeleton);
      if (material) for (const entry of [].concat(material)) materials.add(entry);
    });
  }
  for (const material of materials) {
    for (const value of Object.values(material)) {
      if (value?.isTexture) textures.add(value);
    }
    for (const uniform of Object.values(material.uniforms ?? {})) {
      if (uniform.value?.isTexture) textures.add(uniform.value);
    }
  }
  return {geometries, materials, skeletons, textures};
}

function disposeDonor(scene, keptGroups) {
  const donor = collectResources([scene]);
  const kept = collectResources(keptGroups);
  for (const geometry of donor.geometries) if (!kept.geometries.has(geometry)) geometry.dispose();
  for (const material of donor.materials) if (!kept.materials.has(material)) material.dispose();
  for (const skeleton of donor.skeletons) skeleton.dispose();

  // Several textures can share the same decoded image, including retained textures.
  const keptImages = new Set([...kept.textures].map((texture) => texture.source.data));
  const releasedImages = new Set();
  for (const texture of donor.textures) {
    if (kept.textures.has(texture)) continue;
    texture.dispose();
    const image = texture.source.data;
    if (!keptImages.has(image) && typeof ImageBitmap !== 'undefined' && image instanceof ImageBitmap) {
      releasedImages.add(image);
    }
  }
  for (const image of releasedImages) image.close();
}

function transferDonor(donor, target, bodyRig) {
  VRMUtils.removeUnnecessaryVertices(donor.scene);
  donor.scene.updateMatrixWorld(true);

  const flip = flipFor(donor.meta?.metaVersion, target.meta?.metaVersion);
  const mappedBones = new Map();
  const {targetRests} = bodyRig;
  target.scene.traverse((object) => {
    if (object.isBone && object.name.startsWith('J_Bip')) mappedBones.set(boneKey(object.name), {bone: object});
  });
  const rootBinding = {bone: target.scene, rest: bindMatrix(), shift: bindMatrix()};
  const boneAttachments = [];

  function mappedBinding(source) {
    const binding = mappedBones.get(boneKey(source.name));
    if (!binding.rest) {
      const rest = targetRests.get(binding.bone);
      if (!rest) throw new Error(`No target bind inverse for ${source.name}`);
      binding.rest = rest;
      binding.shift = bindShift(rest, flippedRest(flip, source.matrixWorld));
    }
    return binding;
  }

  function mapBone(bone) {
    for (const source of planChain(bone, (key) => mappedBones.has(key))) {
      const parent = source.parent ? mappedBinding(source.parent) : rootBinding;
      const {shift} = parent;
      const rest = shift.clone().multiply(flippedRest(flip, source.matrixWorld));
      const copy = source.clone(false);
      copy.name = `donor:${source.name}`;
      cloneLocal(parent.rest, rest).decompose(copy.position, copy.quaternion, copy.scale);
      copy.matrixAutoUpdate = true;
      boneAttachments.push([parent.bone, copy]);
      mappedBones.set(boneKey(source.name), {bone: copy, rest, shift});
    }
    return mappedBinding(bone);
  }

  const groups = new Map(ITEM_IDS.map((id) => {
    const group = new Group();
    group.name = id;
    group.visible = false;
    return [id, group];
  }));
  const materials = new Set();
  donor.scene.traverse((mesh) => {
    if (!mesh.isSkinnedMesh) return;
    const group = groups.get(itemForMaterial(materialName(mesh)));
    if (!group) return;
    const bindings = mesh.skeleton.bones.map(mapBone);
    const reboundBones = bindings.map(({bone}) => bone);
    const inverses = bindings.map(({rest, shift}) => reboundInverse(rest, shift, flip));
    const material = primaryMaterial(mesh.material);
    const copy = new SkinnedMesh(mesh.geometry, material);
    copy.bind(new Skeleton(reboundBones, inverses), bindMatrix());
    copy.frustumCulled = false;
    group.add(copy);
    materials.add(material);
  });
  for (const [id, group] of groups) {
    if (!group.children.length) throw new Error(`No donor meshes found for ${id}`);
  }
  for (const [parent, bone] of boneAttachments) parent.add(bone);
  for (const group of groups.values()) target.scene.add(group);
  bodyRig.registerDonor(groups.values());
  return {groups, materials: [...materials]};
}

function bodyMaskBounds(target, targetRests) {
  function bindPosition(name) {
    const rest = targetRests.get(target.humanoid.getRawBoneNode(name));
    if (!rest) throw new Error(`No target bind position for ${name}`);
    return new Vector3().setFromMatrixPosition(rest);
  }

  const spine = bindPosition('spine');
  const chest = bindPosition('chest');
  const neck = bindPosition('neck');
  const upperArm = bindPosition('leftUpperArm');
  const lowerArm = bindPosition('leftLowerArm');
  return {
    minY: spine.y + 0.1 * (chest.y - spine.y),
    maxY: neck.y,
    maxAbsX: upperArm.x + 0.55 * (lowerArm.x - upperArm.x),
  };
}

document.addEventListener('DOMContentLoaded', () => {
  const canvas = document.querySelector('canvas');
  // CSSOM property assignments work without inline styles in the CSP.
  document.body.style.margin = '0';
  document.body.style.overflow = 'hidden';
  document.body.style.background = 'transparent';
  canvas.style.display = 'block';
  canvas.style.width = '100vw';
  canvas.style.height = '100vh';

  const native = Boolean(window.AvatarChannel);
  const motionPreference = window.matchMedia('(prefers-reduced-motion: reduce)');
  const classifier = createClassifier();
  const scheduler = createMotionScheduler();
  const scene = new Scene();
  const camera = new OrthographicCamera(-0.47, 0.47, 0.47, -0.47, 0.1, 10);
  camera.position.set(0, 1.28, 2.5);
  camera.updateMatrixWorld();
  const keyLight = new DirectionalLight(0xffffff, 2);
  keyLight.position.set(2, 3, 4);
  scene.add(keyLight, new AmbientLight(0xffffff, 1));

  const hitTest = createHitTest(camera, canvas);
  const gaze = new Object3D();
  const headPosition = new Vector3();
  const weights = Object.fromEntries(EXPRESSIONS.map((name) => [name, 0]));
  const manager = new LoadingManager();
  manager.setURLModifier((url) => {
    if (url.startsWith('blob:') || url.startsWith('data:')) return url;
    throw new Error('The model references an external resource');
  });
  const loader = new GLTFLoader(manager);
  loader.register((parser) => new VRMLoaderPlugin(parser));
  loader.register((parser) => new VRMAnimationLoaderPlugin(parser));

  let renderer;
  let vrm;
  let bones;
  let framingMode = 'full';
  let bounds;
  let body = DEFAULT_BODY;
  let bodyRig;
  let bodyDirty = false;
  let shapedFraming;
  let bodyRevision = 0;
  let framedBodyRevision = 0;
  let hitRadii = HIT_RADII;
  let baseHalfHeight = camera.top;
  let viewportWidth;
  let viewportHeight;
  let baseYaw;
  let boneSign;
  let armPose;
  let mixer;
  let clipCache;
  let clipGuards;
  let motionLevel = 'moderate';
  let pendingMotion;
  let playingMotion;
  let appliedFraming;
  let surpriseExpression;
  let failed = false;
  let loading = false;
  let loadedFrame = false;
  let modelChunks;
  let currentModelId;
  let supportsOutfit = false;
  let outfit = [];
  let outfitGroups = new Map();
  let borrowedMaterials = [];
  const targetMeshes = [];
  const bodyMasks = new Map();
  let donorState = 'none';
  let donorChunks;
  let donorBytes;
  let mood = 'neutral';
  let paused = false;
  let hostReducedMotion = false;
  let pointer;
  let reaction;
  let petting = false;
  const restingSpring = {value: 0, velocity: 0, settled: true};
  const bodySprings = {
    bounce: restingSpring, headPitch: restingSpring, tilt: restingSpring,
    sway: restingSpring, yaw: restingSpring,
  };
  let bodySettled = true;
  let elapsed = 0;
  let nextBlink = 3 + Math.random() * 3;
  let blinkEnd = 0;
  let frameId;
  const pacer = createPacer();
  let colors = {};
  let appliedColors = {};
  let colorTimer;
  const originalMaterials = new Map();
  const recoloredTextures = new Map();

  function recolorTexture(original, color) {
    let entry = recoloredTextures.get(original);
    if (!entry) {
      const image = original.image;
      const textureCanvas = document.createElement('canvas');
      textureCanvas.width = image.width;
      textureCanvas.height = image.height;
      const ctx = textureCanvas.getContext('2d', {willReadFrequently: true});
      ctx.drawImage(image, 0, 0);
      const imageData = ctx.getImageData(0, 0, textureCanvas.width, textureCanvas.height);
      const pixels = imageData.data.slice();
      const {lum, mean} = luminance(pixels);
      const tex = original.clone();
      // A clone shares its source until it is explicitly replaced.
      tex.source = new Source(textureCanvas);
      entry = {canvas: textureCanvas, ctx, imageData, pixels, lum, mean, tex};
      recoloredTextures.set(original, entry);
    }
    if (entry.color !== color) {
      const {ctx, imageData, pixels, lum, mean, tex} = entry;
      imageData.data.set(pixels);
      colorize(imageData.data, lum, mean, parseHex(color));
      ctx.putImageData(imageData, 0, 0);
      tex.needsUpdate = true;
      entry.color = color;
    }
    return entry.tex;
  }

  function setMaterialTextures(material, map, shade) {
    if (material.map === map && material.shadeMultiplyTexture === shade) return;
    material.map = map;
    if (shade !== undefined) material.shadeMultiplyTexture = shade;
    material.needsUpdate = true;
  }

  function applyColors(force = false) {
    vrm.scene.traverse(({material}) => {
      if (!material) return;
      for (const item of Array.isArray(material) ? material : [material]) {
        const part = partForMaterial(item.name);
        if (!part || (!force && colors[part] === appliedColors[part])) continue;
        const color = colors[part];
        let original = originalMaterials.get(item);
        if (!original) {
          if (!color || !item.map) continue;
          original = {map: item.map, shade: item.shadeMultiplyTexture};
          originalMaterials.set(item, original);
        }
        const map = color ? recolorTexture(original.map, color) : original.map;
        const shade = color && original.shade ? map : original.shade;
        setMaterialTextures(item, map, shade);
      }
    });
    appliedColors = colors;
  }

  function scheduleColors() {
    if (!vrm || colorTimer !== undefined) return;
    colorTimer = setTimeout(() => {
      colorTimer = undefined;
      try {
        applyColors();
      } catch (error) {
        fail('webgl', error);
      }
    }, COLOR_INTERVAL_MS);
  }

  function disposeColors() {
    clearTimeout(colorTimer);
    colorTimer = undefined;
    for (const [material, {map, shade}] of originalMaterials) {
      setMaterialTextures(material, map, shade);
    }
    for (const {tex} of recoloredTextures.values()) tex.dispose();
    originalMaterials.clear();
    recoloredTextures.clear();
    colors = {};
    appliedColors = {};
  }

  function fail(code, error) {
    if (failed) return;
    failed = true;
    modelChunks = undefined;
    donorChunks = undefined;
    donorBytes = undefined;
    disposeColors();
    syncLoop();
    send({v: 1, type: 'error', code, message: error instanceof Error ? error.message : String(error)});
  }

  function failOutfit(error) {
    donorState = 'failed';
    donorChunks = undefined;
    donorBytes = undefined;
    borrowedMaterials = [];
    if (outfitGroups.size) {
      for (const group of outfitGroups.values()) group.visible = false;
      for (const mesh of targetMeshes) mesh.visible = true;
    }
    applyBodyMask(false);
    send({v: 1, type: 'error', code: 'outfit', message: error instanceof Error ? error.message : String(error)});
  }

  function applyBodyMask(coversBody) {
    if (coversBody && !bodyMasks.size) {
      const bounds = bodyMaskBounds(vrm, bodyRig.targetRests);
      const skin = /^Body_00_SKIN/;
      for (const mesh of targetMeshes) {
        // GLTFLoader names the primitive after the glTF mesh, while its material names the skin.
        if (!skin.test(mesh.name) && !skin.test(materialName(mesh))) continue;
        const {geometry} = mesh;
        const original = geometry.getIndex();
        const kept = maskIndex(geometry.getAttribute('position').array, original.array, bounds);
        const masked = new BufferAttribute(new original.array.constructor(kept), 1);
        bodyMasks.set(geometry, {original, masked});
      }
    }
    for (const [geometry, {original, masked}] of bodyMasks) {
      const index = coversBody ? masked : original;
      geometry.setIndex(index);
      // MToon surface and outline groups each span the whole primitive.
      for (const group of geometry.groups) group.count = index.count;
    }
  }

  function applyOutfit() {
    const {show, hide, coversBody} = resolveOutfit(outfit, currentModelId);
    for (const [id, group] of outfitGroups) group.visible = show.has(id);
    for (const mesh of targetMeshes) mesh.visible = !hide.some((rule) => rule.test(materialName(mesh)));
    applyBodyMask(coversBody);
    appliedColors = {};
    applyColors(true);
  }

  async function loadDonor(bytes) {
    if (failed) return;
    donorState = 'parsing';
    try {
      const gltf = await loader.parseAsync(bytes, '');
      try {
        if (failed) return;
        const donor = gltf.userData.vrm;
        if (!donor) throw new Error('The donor model has no VRM data');
        const {groups, materials} = transferDonor(donor, vrm, bodyRig);
        outfitGroups = groups;
        borrowedMaterials = materials;
        for (const material of borrowedMaterials) material.update?.(0);
      } finally {
        disposeDonor(gltf.scene, outfitGroups.values());
      }
      donorState = 'ready';
      applyOutfit();
    } catch (error) {
      if (!failed) failOutfit(error);
    }
  }

  function startDonor() {
    if (!supportsOutfit) return;
    if (native) {
      if (!donorBytes) return;
      const bytes = donorBytes;
      donorBytes = undefined;
      loadDonor(bytes.buffer);
    } else if (donorState === 'none' && outfit.length) {
      donorState = 'receiving';
      fetchModel(MODELS['donut-chan']).then(loadDonor, (error) => {
        if (!failed) failOutfit(error);
      });
    }
  }

  function addDonorChunk({i, n, b64}) {
    if (!native || (vrm && !supportsOutfit) || donorBytes ||
        (donorState !== 'none' && donorState !== 'receiving')) return;
    donorState = 'receiving';
    donorChunks ??= createAssembler();
    try {
      donorBytes = donorChunks.add(i, n, b64);
      if (donorBytes) {
        donorChunks = undefined;
        startDonor();
      }
    } catch (error) {
      failOutfit(error);
    }
  }

  async function loadModel(getBytes) {
    loading = true;
    try {
      const gltf = await loader.parseAsync(await getBytes(), '');
      if (failed) return;
      vrm = gltf.userData.vrm;
      if (!vrm) throw new Error('The model has no VRM data');
      if (native) {
        const names = [vrm.meta?.name, vrm.meta?.title];
        if (names.includes('VRM1_Constraint_Twist_Sample')) currentModelId = 'pixiv-sample';
        else if (names.includes('Donut-Chan')) currentModelId = 'donut-chan';
      }
      supportsOutfit = resolveOutfit(ITEM_IDS, currentModelId).show.size > 0;
      if (!supportsOutfit) {
        donorChunks = undefined;
        donorBytes = undefined;
      }
      VRMUtils.removeUnnecessaryVertices(gltf.scene);
      VRMUtils.combineSkeletons(gltf.scene);
      bodyRig = captureBody(vrm);
      vrm.scene.traverse((object) => {
        object.frustumCulled = false;
        if (object.isMesh) targetMeshes.push(object);
      });
      const bone = (name) => vrm.humanoid.getNormalizedBoneNode(name);
      bones = {
        head: bone('head'),
        chest: bone('chest') ?? bone('spine'),
        hips: bone('hips'),
        leftUpperArm: bone('leftUpperArm'),
        rightUpperArm: bone('rightUpperArm'),
        leftLowerArm: bone('leftLowerArm'),
        rightLowerArm: bone('rightLowerArm'),
      };
      mixer = new AnimationMixer(vrm.scene);
      clipCache = new Map();
      clipGuards = new Map();
      const isVrm0 = vrm.meta?.metaVersion === '0';
      baseYaw = isVrm0 ? Math.PI : 0;
      boneSign = axisSign(isVrm0);
      armPose = restPose(isVrm0);
      const expressions = vrm.expressionManager;
      surpriseExpression = expressions?.getExpression('surprised') ? 'surprised' : 'Surprised';
      vrm.scene.rotation.y = baseYaw;
      scene.add(vrm.scene);
      applyColors();
      vrm.scene.updateMatrixWorld(true);
      bounds = bodyRig.bounds;
      if (bodyDirty) applyBody();
      else applyFraming();
      syncLoop();
      startDonor();
    } catch (error) {
      fail('load', error);
    }
  }

  function addChunk({i, n, b64}) {
    if (!native || loading) return;
    modelChunks ??= createAssembler();
    try {
      const bytes = modelChunks.add(i, n, b64);
      if (bytes) {
        modelChunks = undefined;
        loadModel(() => bytes.buffer);
      }
    } catch (error) {
      fail('load', error);
    }
  }

  function interact(kind) {
    switch (kind) {
      case 'pat':
        reaction = {kind, until: elapsed + 1.2};
        break;
      case 'poke':
        reaction = {kind, until: elapsed + 0.8};
        break;
      case 'pettingStart':
        petting = true;
        reaction = undefined;
        break;
      case 'pettingEnd':
        petting = false;
        break;
      case 'swipe':
        break;
      case 'doubleTap':
        scheduler.request('dance', 'doubleTap');
        break;
      default:
        return;
    }
    send({v: 1, type: 'interaction', kind});
  }

  function handlePointer(msg) {
    if (!loadedFrame || paused || document.hidden) return;
    const {phase, x, y} = msg;
    const region = phase === 'down' ? hitTest(x, y, bones, hitRadii) : undefined;
    if (phase === 'down') {
      pointer = {x, y, startX: x, region};
    } else if (phase === 'move' && pointer) {
      Object.assign(pointer, {x, y});
    } else if (phase === 'up' || phase === 'cancel') {
      pointer = undefined;
    }
    interact(classifier.sample({...msg, region}));
  }

  connect((msg) => {
    if (failed) return;
    switch (msg.type) {
      case 'setMood':
        mood = msg.mood;
        break;
      case 'setFraming':
        framingMode = msg.mode;
        if (!playingMotion) applyFraming();
        break;
      case 'setBody':
        body = {...DEFAULT_BODY};
        for (const key of Object.keys(body)) body[key] = msg.body[key];
        bodyDirty = true;
        break;
      case 'setMotionLevel':
        motionLevel = msg.level;
        break;
      case 'playMotion':
        scheduler.request(msg.id, 'try');
        break;
      case 'setColors':
        colors = Object.fromEntries(Reflect.ownKeys(msg.colors).map((part) => [part, msg.colors[part]]));
        scheduleColors();
        break;
      case 'setOutfit':
        outfit = [...msg.items];
        if (donorState === 'ready') {
          try {
            applyOutfit();
          } catch (error) {
            failOutfit(error);
          }
        } else {
          startDonor();
        }
        break;
      case 'setPaused':
        paused = msg.paused;
        syncLoop();
        break;
      case 'setReducedMotion':
        hostReducedMotion = msg.on;
        break;
      case 'pointer':
        handlePointer(msg);
        break;
      case 'loadModelChunk':
        addChunk(msg);
        break;
      case 'loadDonorChunk':
        addDonorChunk(msg);
        break;
    }
  });

  function applyFraming(render = true) {
    if (!bounds) return;
    appliedFraming = framingMode;
    framedBodyRevision = bodyRevision;
    const framing = frameAvatar(bodyRig.bounds, framingMode, shapedFraming);
    camera.position.y = framing.centerY;
    baseHalfHeight = framing.halfHeight;
    camera.top = baseHalfHeight;
    resize();
    if (render && renderer && loadedFrame) renderer.render(scene, camera);
  }

  function applyBody() {
    bodyDirty = false;
    const oldRestY = vrm.humanoid.normalizedRestPose.hips.position[1];
    bounds = bodyRig.apply(body);
    const restY = vrm.humanoid.normalizedRestPose.hips.position[1];
    shapedFraming = Object.keys(body).some((key) => body[key] !== 100) ? bounds : undefined;
    hitRadii = {head: HIT_RADII.head * bounds.headFactor, body: HIT_RADII.body * body.build / 100};
    bodyRevision += 1;
    for (const {prepared} of clipCache.values()) {
      if (prepared) rebasePrepared(prepared, restY);
    }
    for (const {variants} of clipGuards.values()) {
      for (const {cloneHips, prepared} of variants.values()) {
        if (cloneHips) rebaseHips(cloneHips, prepared.baseValues, prepared.baseRestY, restY);
      }
    }
    if (playingMotion) {
      playingMotion.restY = restY;
      playingMotion.sampleY *= restY / oldRestY;
    } else {
      applyFraming(false);
    }
  }

  function resize() {
    const width = canvas.clientWidth;
    const height = canvas.clientHeight;
    if (width && height) {
      viewportWidth = width;
      viewportHeight = height;
      renderer.setPixelRatio(Math.min(window.devicePixelRatio, 3));
      renderer.setSize(width, height, false);
    }
    setCameraHalfHeight(camera.top);
    camera.updateMatrixWorld();
  }

  function setCameraHalfHeight(halfHeight) {
    camera.top = halfHeight;
    camera.bottom = -halfHeight;
    if (viewportWidth && viewportHeight) {
      const halfWidth = halfHeight * viewportWidth / viewportHeight;
      camera.left = -halfWidth;
      camera.right = halfWidth;
    }
    camera.updateProjectionMatrix();
  }

  function sendMotion(state, id) {
    send({v: 1, type: 'motion', state, id});
  }

  function motionError(error) {
    send({v: 1, type: 'error', code: 'motion', message: error instanceof Error ? error.message : String(error)});
  }

  async function prepareClip(id, model) {
    const bytes = CLIP_BYTES[id];
    const gltf = await loader.parseAsync(bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength), '');
    const animation = gltf.userData.vrmAnimations?.[0];
    if (!animation) throw new Error(`Motion ${id} has no VRM animation`);

    if (model.lookAt && !model.scene.children.some((node) => node instanceof VRMLookAtQuaternionProxy)) {
      const proxy = new VRMLookAtQuaternionProxy(model.lookAt);
      proxy.name = 'VRMLookAtQuaternionProxy';
      model.scene.add(proxy);
    }
    const normalizedRest = model.humanoid.normalizedRestPose;
    const restY = normalizedRest.hips.position[1];
    const {baseRestY} = bodyRig;
    let clip;
    // Use the pristine retargeting height so slider order cannot affect cached samples.
    try {
      normalizedRest.hips.position[1] = baseRestY;
      clip = createVRMAnimationClip(animation, model);
    } finally {
      normalizedRest.hips.position[1] = restY;
    }
    const tracks = new Map(clip.tracks.map((track) => [track.name, track]));
    const rotations = [];
    for (const name of animation.humanoidTracks.rotation.keys()) {
      const bone = model.humanoid.getNormalizedBoneNode(name);
      const track = bone && tracks.get(`${bone.name}.quaternion`);
      if (track) rotations.push({name, bone, track, rest: new Quaternion().fromArray(normalizedRest[name].rotation)});
    }
    const hips = model.humanoid.getNormalizedBoneNode('hips');
    const hipsTrack = tracks.get(`${hips.name}.position`);
    const hipsY = hipsTrack && new NumberKeyframeTrack(`${hips.name}.position[y]`, hipsTrack.times,
      hipsTrack.values.filter((_, index) => index % 3 === 1), hipsTrack.getInterpolation());
    clip.tracks = rotations.map(({track}) => track);
    if (hipsY) clip.tracks.push(hipsY);
    if (!rotations.length || !Number.isFinite(clip.duration) || clip.duration <= 0 ||
        clip.tracks.some((track) => !track.validate() || !track.values.every(Number.isFinite))) {
      throw new Error(`Motion ${id} has invalid humanoid tracks`);
    }
    for (const {name, track} of rotations) {
      Object.assign(track, smoothRotations(track.times, track.values, {lag: rotationLag(id, name)}));
    }
    if (hipsY) Object.assign(hipsY, smoothScalar(hipsY.times, hipsY.values));
    return {clip, rotations, hipsY, baseRestY, baseValues: hipsY?.values.slice(), restY};
  }

  function rebasePrepared(prepared, restY) {
    const {hipsY, baseValues, baseRestY} = prepared;
    if (hipsY) rebaseHips(hipsY, baseValues, baseRestY, restY);
    prepared.restY = restY;
  }

  function requiredHalfHeight(clip, prepared) {
    const {rotations, hipsY, restY} = prepared;
    const sceneRoot = vrm.scene;
    const bone = (name) => vrm.humanoid.getNormalizedBoneNode(name);
    const hands = ['leftHand', 'rightHand'].map(bone).filter(Boolean);
    const sampleNodes = [bones.head, ...hands];
    const fingertips = shapedFraming
      ? ['leftMiddleDistal', 'rightMiddleDistal'].map(bone).filter(Boolean)
      : [];
    const saved = new Map(rotations.map(({bone}) => [bone, bone.quaternion.clone()]));
    const sampleRotations = rotations.map(({bone}, index) => ({
      bone, sample: clip.tracks[index].createInterpolant(),
    }));
    const sampleHips = hipsY && hipsY.createInterpolant();
    const savedY = bones.hips.position.y;
    const sceneY = sceneRoot.position.y;
    const {y: sceneYaw, z: sceneRoll} = sceneRoot.rotation;
    const inverseAspect = baseHalfHeight / camera.right;
    const span = bounds.headY - bounds.hipsY;
    const point = new Vector3();
    let required = 0;
    try {
      sceneRoot.position.y = 0;
      sceneRoot.rotation.y = baseYaw;
      sceneRoot.rotation.z = 0;
      for (const [name, angle] of Object.entries(armPose)) {
        const node = bones[name.slice(0, -1)];
        if (!node || saved.has(node)) continue;
        saved.set(node, node.quaternion.clone());
        node.quaternion.setFromAxisAngle(Z_AXIS, angle);
      }
      const samples = Math.ceil(clip.duration * 10);
      for (let i = 0; i <= samples; i += 1) {
        const time = Math.min(i / 10, clip.duration);
        for (const {bone, sample} of sampleRotations) bone.quaternion.fromArray(sample.evaluate(time));
        if (sampleHips) bones.hips.position.y = clampHips(sampleHips.evaluate(time)[0], restY, span);
        sceneRoot.updateMatrixWorld(true);
        for (const node of sampleNodes) {
          point.setFromMatrixPosition(node.matrixWorld);
          const margin = HEAD_MARGIN * (node === bones.head ? bounds.headFactor ?? 1 : 1);
          required = Math.max(required, point.y + margin - camera.position.y);
          if (appliedFraming === 'full' && node !== bones.head) {
            required = Math.max(required, (Math.abs(point.x) + 0.05) * inverseAspect);
          }
        }
        for (const node of fingertips) {
          point.setFromMatrixPosition(node.matrixWorld);
          required = Math.max(required, point.y + 0.05 - camera.position.y);
        }
      }
      return required;
    } finally {
      for (const [node, rotation] of saved) node.quaternion.copy(rotation);
      bones.hips.position.y = savedY;
      sceneRoot.position.y = sceneY;
      sceneRoot.rotation.y = sceneYaw;
      sceneRoot.rotation.z = sceneRoll;
      sceneRoot.updateMatrixWorld(true);
    }
  }

  function guardedClip(id, prepared) {
    const {clip, rotations} = prepared;
    const widthKey = Math.round(camera.right * 1000);
    let guard = clipGuards.get(appliedFraming);
    // Replace stale variants at clip start, after the previous action has stopped.
    if (guard?.widthKey !== widthKey || guard?.bodyRevision !== bodyRevision) {
      if (guard) {
        for (const [original, variant] of guard.variants) {
          if (variant.clip !== original) mixer.uncacheClip(variant.clip);
        }
      }
      guard = {widthKey, bodyRevision, variants: new Map()};
      clipGuards.set(appliedFraming, guard);
    }
    const {variants} = guard;
    if (variants.has(clip)) return variants.get(clip);
    const maxZoom = 1.35;
    const maxHalfHeight = baseHalfHeight * maxZoom;
    let required = requiredHalfHeight(clip, prepared);
    if (required <= maxHalfHeight) {
      const variant = {clip, zoom: Math.max(1, required / baseHalfHeight)};
      variants.set(clip, variant);
      return variant;
    }
    const guarded = clip.clone();
    const armTracks = rotations.flatMap(({name, rest, track}, index) => {
      if (!/(?:Shoulder|UpperArm|LowerArm|Hand)$/.test(name)) return [];
      const angle = armPose[`${name}Z`];
      const armRest = angle === undefined ? rest : new Quaternion().setFromAxisAngle(Z_AXIS, angle);
      return [{rest: armRest, original: track.values, adjusted: guarded.tracks[index].values}];
    });
    const rotation = new Quaternion();
    for (let factor = 9; factor >= 3; factor -= 1) {
      for (const {rest, original, adjusted} of armTracks) {
        for (let offset = 0; offset < original.length; offset += 4) {
          rotation.fromArray(original, offset);
          blendQuat(rotation, rest, rotation, factor / 10).toArray(adjusted, offset);
        }
      }
      required = requiredHalfHeight(guarded, prepared);
      if (required <= maxHalfHeight) break;
    }
    const cloneHips = prepared.hipsY && guarded.tracks.find(({name}) => name === prepared.hipsY.name);
    const variant = {clip: guarded, zoom: maxZoom, cloneHips, prepared};
    variants.set(clip, variant);
    if (required > maxHalfHeight) motionError(`Motion ${id} exceeds ${appliedFraming} framing at maximum zoom`);
    return variant;
  }

  function cancelPendingMotion() {
    if (!pendingMotion) return;
    const {id} = pendingMotion;
    pendingMotion = undefined;
    sendMotion('cancelled', id);
  }

  function selectMotion(id) {
    cancelPendingMotion();
    fadeOutMotion('cancelled');
    const selection = {id};
    pendingMotion = selection;
    if (!clipCache.has(id)) {
      const entry = {};
      entry.promise = prepareClip(id, vrm).then((prepared) => {
        rebasePrepared(prepared, vrm.humanoid.normalizedRestPose.hips.position[1]);
        entry.prepared = prepared;
        return prepared;
      });
      clipCache.set(id, entry);
    }
    clipCache.get(id).promise.then((prepared) => {
      selection.prepared = prepared;
    }, (error) => {
      if (pendingMotion !== selection) return;
      scheduler.finished(id);
      cancelPendingMotion();
      motionError(error);
    });
  }

  function startMotion({id, prepared}) {
    const {clip, zoom} = guardedClip(id, prepared);
    const action = mixer.clipAction(clip);
    const rotations = prepared.rotations.map(({bone, rest}) => ({
      bone, rest, procedural: new Quaternion(), sample: bone.quaternion.clone(),
    }));
    action.reset().setLoop(LoopOnce, 0);
    action.clampWhenFinished = true;
    action.play();
    playingMotion = {
      id, action, rotations, zoom, hipsY: prepared.hipsY, restY: prepared.restY,
      chestAnimated: rotations.some(({bone}) => bone === bones.chest),
      sampleY: bones.hips.position.y, phase: 'in', phaseAt: elapsed, weight: 0,
    };
    sendMotion('started', id);
  }

  function fadeOutMotion(state) {
    if (!playingMotion) return;
    if (playingMotion.phase !== 'out') {
      Object.assign(playingMotion, {phase: 'out', phaseAt: elapsed, fadeFrom: playingMotion.weight});
    }
    if (state === 'cancelled' || !playingMotion.endState) playingMotion.endState = state;
  }

  function finishMotion(state) {
    const {id, action, rotations, hipsY, restY} = playingMotion;
    playingMotion = undefined;
    action.stop();
    for (const {bone, rest} of rotations) bone.quaternion.copy(rest);
    if (hipsY) bones.hips.position.y = restY;
    if (appliedFraming !== framingMode || framedBodyRevision !== bodyRevision) applyFraming(false);
    else if (camera.top !== baseHalfHeight) setCameraHalfHeight(baseHalfHeight);
    if (!pendingMotion || pendingMotion.id !== id) scheduler.finished(id);
    sendMotion(state, id);
  }

  function advanceMotion(reducedMotion) {
    const busy = Boolean(pointer || petting || reaction || !loadedFrame);
    const command = scheduler.update({t: elapsed, level: motionLevel, mood, reducedMotion, busy});
    if (command?.stop) {
      cancelPendingMotion();
      fadeOutMotion('cancelled');
    }
    if (command?.play) selectMotion(command.play);

    if (playingMotion) {
      const {action} = playingMotion;
      if (action.time >= action.getClip().duration) fadeOutMotion('finished');
      const {phase, phaseAt, fadeFrom, endState} = playingMotion;
      const weight = weightAt(phase, elapsed - phaseAt) * (fadeFrom ?? 1);
      playingMotion.weight = weight;
      if (phase !== 'out' || weight > 0) return weight;
      finishMotion(endState);
    }
    if (!busy && !reducedMotion && pendingMotion?.prepared) {
      const selection = pendingMotion;
      pendingMotion = undefined;
      try {
        startMotion(selection);
      } catch (error) {
        scheduler.finished(selection.id);
        sendMotion('cancelled', selection.id);
        motionError(error);
      }
    }
    return 0;
  }

  function applyClip(dt, weight) {
    const {rotations, hipsY, restY, sampleY} = playingMotion;
    // Three skips writes for unchanged samples, so restore the preceding mixer output first.
    for (const {bone, procedural, sample} of rotations) {
      procedural.copy(bone.quaternion);
      bone.quaternion.copy(sample);
    }
    if (hipsY) bones.hips.position.y = sampleY;
    mixer.update(dt);
    for (const {bone, procedural, sample} of rotations) {
      sample.copy(bone.quaternion);
      blendQuat(bone.quaternion, procedural, sample, weight);
    }
    if (hipsY) {
      playingMotion.sampleY = bones.hips.position.y;
      const y = clampHips(playingMotion.sampleY, restY, bounds.headY - bounds.hipsY);
      bones.hips.position.y = restY + (y - restY) * weight;
    }
  }

  function updateBodySprings(dt, reducedMotion) {
    const {bounce, headPitch} = motion(reaction || petting ? 'neutral' : mood);
    const dragging = pointer && pointer.region !== 'head';
    const bodyTargets = {
      bounce: reducedMotion ? 0 : bounce,
      headPitch,
      tilt: reaction?.kind === 'pat' ? 0.18 : 0,
      sway: petting && !reducedMotion ? 0.14 : 0,
      yaw: dragging ? (pointer.x - pointer.startX) * 0.01 : 0,
    };
    bodySettled = true;
    for (const [name, target] of Object.entries(bodyTargets)) {
      const state = bodySprings[name];
      if (state.settled && state.value === target) continue;
      const halfLife = name === 'yaw' ? (dragging ? 0.06 : 0.15) : 0.10;
      const next = reducedMotion ? {value: target, velocity: 0, settled: true}
        : spring(state, target, dt, halfLife);
      bodySprings[name] = next;
      bodySettled &&= next.settled;
    }
  }

  function poseBody(idle, breath, weight) {
    const proceduralWeight = 1 - weight;
    vrm.scene.position.y = bodySprings.bounce.value * (1 - Math.cos(elapsed * 6)) / 2 * proceduralWeight;
    vrm.scene.rotation.z = idle * 0.022 * proceduralWeight;
    vrm.scene.rotation.y = baseYaw + bodySprings.yaw.value;
    // An animated chest already has its procedural rotation weighted by the bone blend.
    bones.chest.rotation.x = breath * (playingMotion?.chestAnimated ? 1 : proceduralWeight);
    bones.head.rotation.x = -boneSign * bodySprings.headPitch.value;
    bones.head.rotation.z = boneSign * (bodySprings.tilt.value + bodySprings.sway.value * Math.sin(elapsed * 9));
    if (bones.leftUpperArm) bones.leftUpperArm.rotation.z = armPose.leftUpperArmZ;
    if (bones.rightUpperArm) bones.rightUpperArm.rotation.z = armPose.rightUpperArmZ;
    if (bones.leftLowerArm) bones.leftLowerArm.rotation.z = armPose.leftLowerArmZ;
    if (bones.rightLowerArm) bones.rightLowerArm.rotation.z = armPose.rightLowerArmZ;
  }

  function pose(dt, reducedMotion) {
    if (bodyDirty) applyBody();
    elapsed += dt;
    interact(classifier.tick());
    if (reaction && elapsed >= reaction.until) reaction = undefined;
    if (elapsed >= nextBlink) {
      blinkEnd = elapsed + 0.13;
      nextBlink = elapsed + 3 + Math.random() * 3;
    }

    let weight = advanceMotion(reducedMotion);
    updateBodySprings(dt, reducedMotion);
    const idle = reducedMotion ? 0 : Math.sin(elapsed * 1.8);
    const breath = boneSign * idle * 0.024;
    if (weight > 0) {
      for (const {bone, rest} of playingMotion.rotations) bone.quaternion.copy(rest);
    }
    poseBody(idle, breath, weight);
    if (weight > 0) {
      try {
        applyClip(dt, weight);
        const halfHeight = baseHalfHeight * (1 + (playingMotion.zoom - 1) * weight);
        if (camera.top !== halfHeight) setCameraHalfHeight(halfHeight);
      } catch (error) {
        finishMotion('cancelled');
        motionError(error);
        weight = 0;
        poseBody(idle, breath, weight);
      }
    }
    if (weight > 0 && breath) bones.chest.rotateX(breath * 0.4 * weight);

    let expression = targets(mood);
    if (petting) expression = {relaxed: 0.55, happy: 0.45};
    if (reaction?.kind === 'pat') expression = {happy: 1, blink: 1};
    if (reaction?.kind === 'poke') expression = {surprised: 1};
    const clipExpression = !petting && !reaction && playingMotion && CLIPS[playingMotion.id].expression;
    for (const name of EXPRESSIONS) {
      let target = name === 'blink' && elapsed < blinkEnd ? 1 : (expression[name] ?? 0);
      if (clipExpression && name !== 'blink') target += ((clipExpression[name] ?? 0) - target) * weight;
      weights[name] = step(weights[name], target, dt, name === 'blink' ? 28 : 9);
      vrm.expressionManager?.setValue(name === 'surprised' ? surpriseExpression : name, weights[name]);
    }

    if (vrm.lookAt && pointer) {
      bones.head.getWorldPosition(headPosition).project(camera);
      gaze.position.set(2 * pointer.x / canvas.clientWidth - 1,
        1 - 2 * pointer.y / canvas.clientHeight, headPosition.z - 0.08).unproject(camera);
      vrm.lookAt.target = gaze;
    } else if (vrm.lookAt) {
      vrm.lookAt.target = null;
      vrm.lookAt.yaw = 0;
      vrm.lookAt.pitch = 0;
    }
    vrm.update(dt);
    for (const material of borrowedMaterials) material.update?.(dt);
  }

  function frame(time) {
    const reducedMotion = hostReducedMotion || motionPreference.matches;
    const active = bodyDirty || playingMotion || pendingMotion || reaction || petting || pointer || !bodySettled;
    const dt = pacer.tick(time, active && !reducedMotion ? 60 : 30);
    if (dt !== null) {
      try {
        pose(dt, reducedMotion);
        renderer.render(scene, camera);
      } catch (error) {
        fail('webgl', error);
        return;
      }
      if (!loadedFrame) {
        loadedFrame = true;
        send({v: 1, type: 'modelLoaded'});
      }
    }
    if (!failed) frameId = requestAnimationFrame(frame);
  }

  function syncLoop() {
    if (failed || paused || document.hidden || !vrm) {
      if (frameId !== undefined) cancelAnimationFrame(frameId);
      frameId = undefined;
      pointer = undefined;
      interact(classifier.sample({phase: 'cancel'}));
    } else if (frameId === undefined) {
      pacer.reset();
      vrm.springBoneManager?.reset();
      frameId = requestAnimationFrame(frame);
    }
  }

  send({v: 1, type: 'ready', version: 1});
  try {
    canvas.addEventListener('webglcontextlost', () => fail('webgl', 'WebGL context lost'));
    renderer = new WebGLRenderer({canvas, alpha: true, antialias: true, powerPreference: 'low-power'});
    renderer.setClearColor(0x000000, 0);
    resize();
    window.addEventListener('resize', resize);
    window.addEventListener('pagehide', (event) => {
      if (!event.persisted) disposeColors();
    });
    document.addEventListener('visibilitychange', syncLoop);
  } catch (error) {
    fail('webgl', error);
  }

  if (!native && !failed) {
    const url = resolveModel(location.search);
    currentModelId = Object.keys(MODELS).find((id) => MODELS[id] === url);
    loadModel(() => fetchModel(url));
  }
}, {once: true});
