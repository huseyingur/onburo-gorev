// Çalıştırma: cd onburo && node --test test/gruplar.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { canTake, TASK_GROUPS, GROUPS } from '../lib/util.js';

const p = (user_group, role) => ({ user_group, role });

test('boş liste herkes demektir', () => {
  assert.ok(canTake(p('receptionist', 'receptionist'), null));
  assert.ok(canTake(p('bellboy', 'receptionist'), []));
});
test('liste doluysa yalnızca seçili gruplar yapabilir', () => {
  assert.ok(canTake(p('rezidans', 'receptionist'), ['rezidans', 'gr']));
  assert.ok(!canTake(p('bellboy', 'receptionist'), ['rezidans', 'gr']));
});
test('yönetici, manager, süpervizör ve shift leader her zaman yapabilir', () => {
  for (const g of ['admin', 'manager', 'supervisor', 'shift_leader']) assert.ok(canTake(p(g, GROUPS[g].role), ['bellboy']), g);
});
test('kort grubu görev yapamaz ve seçenekte görünmez', () => {
  assert.ok(!canTake(p('kort', 'receptionist'), null));
  assert.ok(!TASK_GROUPS.includes('kort'));
  assert.ok(TASK_GROUPS.includes('gr') && TASK_GROUPS.includes('santralist'));
});
test('kullanıcı yoksa yapamaz', () => { assert.ok(!canTake(null, null)); });
