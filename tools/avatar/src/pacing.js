const CALLBACK_WINDOW = 20;
const MAX_DELTA = 1 / 15;

export function createPacer() {
  const intervals = [];
  let previous;
  let lastRender;
  let callbacks = 0;
  let index = 0;

  return {
    tick(time, targetFps) {
      if (previous === undefined) {
        previous = lastRender = time;
        return 0;
      }
      intervals[index] = time - previous;
      index = (index + 1) % CALLBACK_WINDOW;
      previous = time;
      callbacks += 1;

      let median = 1000 / 60;
      if (intervals.length >= 5) {
        const sorted = intervals.slice().sort((a, b) => a - b);
        const middle = Math.floor(sorted.length / 2);
        median = (sorted[middle] + sorted[Math.floor((sorted.length - 1) / 2)]) / 2;
      }
      const stride = Math.max(1, Math.floor((1000 / targetFps) / median + 0.1));
      if (callbacks < stride) return null;

      const dt = Math.min(MAX_DELTA, (time - lastRender) / 1000);
      lastRender = time;
      callbacks = 0;
      return dt;
    },

    reset() {
      intervals.length = 0;
      previous = lastRender = undefined;
      callbacks = index = 0;
    },
  };
}
