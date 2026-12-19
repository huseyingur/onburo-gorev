// Sahte Supabase istemcisi (yalnızca testlerde). from(tablo) ve rpc(ad, args) zincirlenebilir; await edilince script'teki
// sıradaki { data, error } yanıtı verilir (script girdisi işlev olabilir: çağrı bilgisini alır). Yanıt kalmadıysa
// belirgin bir hata döner, böylece test beklenmeyen fazladan bir isteği sessizce geçmez.
// db.calls: her from()/rpc() için { kind: 'from' | 'rpc', name, args?, steps: [{ method, args }] }.
export function fakeDb(script = []) {
  const kuyruk = script.slice();
  const calls = [];
  const siradaki = (call) => {
    if (!kuyruk.length) return { data: null, error: { message: `fakeDb: yanıt kalmadı (${call.kind} ${call.name})` } };
    const r = kuyruk.shift();
    return typeof r === 'function' ? r(call) : r;
  };
  const zincir = (call) => new Proxy({}, {
    get(_, yontem) {
      if (typeof yontem === 'symbol') return undefined;
      if (yontem === 'then') return (res, rej) => Promise.resolve(siradaki(call)).then(res, rej);
      return (...args) => { call.steps.push({ method: yontem, args }); return zincir(call); };
    },
  });
  return {
    calls,
    from(name) { const call = { kind: 'from', name, steps: [] }; calls.push(call); return zincir(call); },
    rpc(name, args) { const call = { kind: 'rpc', name, args, steps: [] }; calls.push(call); return zincir(call); },
  };
}

// Çağrının zincirini sade göstermek için: [['update', {…}], ['eq', 'id', 'x'], ['select', 'id']]
export const kisa = (call) => call.steps.map((s) => [s.method, ...s.args]);
