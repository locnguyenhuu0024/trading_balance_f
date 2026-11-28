export const LEVELS = Object.freeze(['still', 'moderate', 'lively']);

function clip(duration, kind, expression = null) {
  return Object.freeze({duration, kind, expression: expression && Object.freeze(expression)});
}

export const CLIPS = Object.freeze({
  cheer: clip(2.5, 'mood', {happy: 1}),
  dance: clip(6, 'dance', {happy: 1}),
  clap: clip(2, 'mood', {happy: 0.6}),
  wave: clip(2, 'idle'),
  stretch: clip(3, 'idle', {relaxed: 0.6}),
  think: clip(3, 'idle'),
  shrug: clip(2, 'mood', {sad: 0.4}),
  headInHands: clip(3.5, 'mood', {sad: 1}),
});

const moodClips = new Map([
  ['strongHappy', 'cheer'],
  ['mildHappy', 'clap'],
  ['mildSad', 'shrug'],
  ['strongSad', 'headInHands'],
]);

function idlePool(mood, level) {
  switch (mood) {
    case 'strongHappy':
    case 'mildHappy':
      return level === 'lively' ? ['clap', 'wave', 'dance'] : ['clap', 'wave'];
    case 'strongSad':
    case 'mildSad':
      return ['think'];
    default:
      return ['wave', 'stretch', 'think'];
  }
}

export function createMotionScheduler({random = Math.random} = {}) {
  let level;
  let mood;
  let reducedMotion = false;
  let lastUpdate;
  let wasBusy = false;
  let idleAt;
  let moodMotion;
  let pendingRequest;
  let active;
  let lastStart = -Infinity;
  let lastStrong = -Infinity;
  const lastById = new Map();

  function nextIdle(t) {
    return t + (level === 'lively' ? 12 + 8 * random() : 20 + 10 * random());
  }

  function request(id, source) {
    if (typeof id !== 'string' || !Object.prototype.hasOwnProperty.call(CLIPS, id) ||
        (source !== 'try' && source !== 'doubleTap') || reducedMotion ||
        (source === 'doubleTap' && level === 'still')) return false;
    pendingRequest = {id, source};
    return true;
  }

  function play(id, source, t) {
    active = {id, source};
    lastStart = t;
    lastById.set(id, t);
    if (idleAt !== undefined) idleAt = nextIdle(t);
    return {play: id};
  }

  function finished(id) {
    if (active?.id === id) active = undefined;
  }

  function update({t, level: nextLevel, mood: nextMood, reducedMotion: reduced = false, busy = false}) {
    const levelChanged = level !== nextLevel;
    const moodChanged = mood !== undefined && mood !== nextMood;
    const elapsed = t - (lastUpdate ?? t);
    const defer = busy || wasBusy;
    lastUpdate = t;
    wasBusy = busy;
    level = nextLevel;
    mood = nextMood;
    reducedMotion = reduced;

    if (reducedMotion || level === 'still') {
      idleAt = undefined;
      moodMotion = undefined;
      if (reducedMotion || pendingRequest?.source === 'doubleTap') pendingRequest = undefined;
      if (active && (reducedMotion || active.source !== 'try')) {
        active = undefined;
        return {stop: true};
      }
      if (reducedMotion) return;
    } else {
      // Pause existing deadlines while the avatar is busy.
      if (defer && idleAt !== undefined) idleAt += elapsed;
      if (defer && moodMotion) moodMotion.at += elapsed;
      if (idleAt === undefined || levelChanged) idleAt = nextIdle(t);
      if (moodChanged) {
        moodMotion = undefined;
        const id = moodClips.get(mood);
        if (id) {
          const strong = mood === 'strongHappy' || mood === 'strongSad';
          if (strong || level === 'lively' || random() < 0.5) {
            moodMotion = {id, strong, at: t + (strong ? 0.8 + 0.7 * random() : 0)};
          }
        }
      }
    }

    if (busy) return;
    if (pendingRequest) {
      const {id, source} = pendingRequest;
      pendingRequest = undefined;
      return play(id, source, t);
    }
    if (level === 'still' || active || t - lastStart < 8) return;

    const canRepeat = (id) => t - (lastById.get(id) ?? -Infinity) >= 45;
    if (moodMotion && t >= moodMotion.at && canRepeat(moodMotion.id) &&
        (!moodMotion.strong || t - lastStrong >= 90)) {
      const {id, strong} = moodMotion;
      moodMotion = undefined;
      if (strong) lastStrong = t;
      return play(id, 'auto', t);
    }
    if (t >= idleAt) {
      const eligible = idlePool(mood, level).filter(canRepeat);
      if (eligible.length) return play(eligible[Math.floor(random() * eligible.length)], 'auto', t);
    }
  }

  return {update, request, finished};
}
