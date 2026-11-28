import assert from 'node:assert/strict';
import test from 'node:test';

function seededRandom(seed) {
  return () => {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    return seed / 2 ** 32;
  };
}

async function fixture(seed = 1) {
  const {createMotionScheduler} = await import('../src/motion.js');
  const scheduler = createMotionScheduler({random: seededRandom(seed)});
  return {
    ...scheduler,
    update(t, overrides) {
      return scheduler.update({t, level: 'moderate', mood: 'neutral', ...overrides});
    },
  };
}

test('RED-159 / GREEN-159 moderate starts a neutral idle clip within 20–30 seconds', async () => {
  const {update} = await fixture();
  assert.equal(update(0), undefined);
  assert.equal(update(19.999), undefined);
  let play;
  for (let t = 20; t <= 30 && !play; t += 0.25) play = update(t)?.play;
  assert.ok(['wave', 'stretch', 'think'].includes(play));
});

test('RED-159 / GREEN-159 still suppresses idle and double-tap but allows try', async () => {
  const {update, request} = await fixture();
  assert.equal(update(0, {level: 'still'}), undefined);
  assert.equal(request('dance', 'doubleTap'), false);
  assert.equal(update(60, {level: 'still', mood: 'strongHappy'}), undefined);
  assert.equal(request('dance', 'try'), true);
  assert.deepEqual(update(61, {level: 'still', mood: 'strongHappy'}), {play: 'dance'});
});

test('RED-159 / GREEN-159 reduced motion suppresses requests and stops an active clip', async () => {
  const {update, request} = await fixture();
  update(0);
  assert.equal(request('dance', 'try'), true);
  assert.equal(update(1, {reducedMotion: true}), undefined);
  assert.equal(update(60, {reducedMotion: true, mood: 'strongHappy'}), undefined);
  assert.equal(update(61, {mood: 'strongHappy'}), undefined);
  assert.equal(request('dance', 'try'), true);
  assert.deepEqual(update(62, {mood: 'strongHappy'}), {play: 'dance'});
  assert.deepEqual(update(63, {reducedMotion: true}), {stop: true});
  assert.equal(update(64, {reducedMotion: true}), undefined);
});

test('GREEN-159 waits for busy and both start cooldowns before a strong mood clip', async () => {
  const {update, request, finished} = await fixture();
  update(0);
  update(1, {mood: 'strongHappy'});
  assert.equal(update(1.79, {mood: 'strongHappy'}), undefined);
  assert.equal(update(2, {mood: 'strongHappy', busy: true}), undefined);
  assert.equal(update(10, {mood: 'strongHappy', busy: true}), undefined);
  assert.equal(update(11, {mood: 'strongHappy'}), undefined);
  assert.deepEqual(update(11.5, {mood: 'strongHappy'}), {play: 'cheer'});
  finished('cheer');

  assert.equal(update(12, {mood: 'strongSad'}), undefined);
  assert.equal(update(14, {mood: 'strongSad'}), undefined);
  assert.equal(request('wave', 'try'), true);
  assert.deepEqual(update(95, {mood: 'strongSad'}), {play: 'wave'});
  finished('wave');
  assert.equal(update(101.5, {mood: 'strongSad'}), undefined);
  assert.deepEqual(update(103, {mood: 'strongSad'}), {play: 'headInHands'});
  finished('headInHands');
  assert.equal(update(200, {mood: 'strongSad'})?.play, 'think');
});

test('GREEN-159 enforces a 45-second same-clip cooldown on autonomous starts', async () => {
  const {update, request, finished} = await fixture();
  assert.equal(request('constructor', 'try'), false);
  assert.equal(request('think', 'try'), true);
  assert.deepEqual(update(0, {mood: 'mildSad'}), {play: 'think'});
  finished('think');
  assert.equal(update(30, {mood: 'mildSad'}), undefined);
  assert.equal(update(44.999, {mood: 'mildSad'}), undefined);
  assert.deepEqual(update(45, {mood: 'mildSad'}), {play: 'think'});
  assert.deepEqual(update(46, {level: 'still', mood: 'mildSad'}), {stop: true});
});

test('GREEN-159 mild mood decisions and the lively happy idle pool use the injected random', async () => {
  const moderate = await fixture(3);
  moderate.update(0);
  assert.equal(moderate.update(1, {mood: 'mildSad'}), undefined);
  assert.equal(moderate.update(3, {mood: 'mildSad'}), undefined);

  const lively = await fixture(3);
  const level = 'lively';
  lively.update(0, {level});
  assert.deepEqual(lively.update(1, {level, mood: 'mildSad'}), {play: 'shrug'});

  const happy = await fixture(5);
  happy.update(0, {level, mood: 'mildHappy'});
  assert.equal(happy.update(11.999, {level, mood: 'mildHappy'}), undefined);
  assert.deepEqual(happy.update(20, {level, mood: 'mildHappy'}), {play: 'dance'});
});
