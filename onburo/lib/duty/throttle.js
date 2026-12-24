/* Aynı gün için dağıtım tazelemeyi seyrekleştirir (saf) */
export function createThrottle(ms, now = () => Date.now()) {
  const last = new Map();
  return {
    async run(key, fn) {
      if (now() - (last.get(key) ?? -Infinity) < ms) return;
      await fn();
      last.set(key, now()); // hata verirse bir sonraki açılışta yeniden denenir
    },
    reset: () => last.clear(),
  };
}
