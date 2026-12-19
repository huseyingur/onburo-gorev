// Çalıştırma: cd onburo && node --test test/gruplar.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { canTake, TASK_GROUPS, GROUPS, visibleRoleGroups } from '../lib/util.js';

const p = (user_group, role) => ({ user_group, role });

test('boş liste herkes demektir', () => {
  assert.ok(canTake(p('receptionist', 'receptionist'), null));
  assert.ok(canTake(p('bellboy', 'receptionist'), []));
});
test('liste doluysa yalnızca seçili gruplar yapabilir', () => {
  assert.ok(canTake(p('rezidans', 'receptionist'), ['rezidans', 'gr']));
  assert.ok(!canTake(p('bellboy', 'receptionist'), ['rezidans', 'gr']));
});
test('liste doluysa yönetim rolleri de listede olmalı (istisna yok)', () => {
  for (const g of ['admin', 'manager', 'supervisor', 'shift_leader']) {
    assert.ok(!canTake(p(g, GROUPS[g].role), ['bellboy']), g + ' listede yoksa yapamaz');
    assert.ok(canTake(p(g, GROUPS[g].role), ['bellboy', g]), g + ' listedeyse yapar');
    assert.ok(canTake(p(g, GROUPS[g].role), null), g + ' boş listede yapar');
  }
});
test('trainee, gr ve kort hiçbir görevi yapamaz', () => {
  for (const g of ['trainee', 'gr', 'kort']) { assert.ok(!canTake(p(g, 'receptionist'), null), g); assert.ok(!canTake(p(g, 'receptionist'), [g]), g); }
});
test('seçicide gruplar ve roller', () => {
  assert.deepEqual(TASK_GROUPS, ['admin', 'manager', 'supervisor', 'shift_leader', 'receptionist', 'santralist', 'bellcaptain', 'bellboy', 'buggy', 'rezidans']);
  assert.deepEqual(visibleRoleGroups(['bellboy_buggy']).map(g => g.key), ['yonetim', 'bell']);
  assert.deepEqual(visibleRoleGroups([]).map(g => g.key), ['yonetim', 'resepsiyon', 'bell', 'rezidans']);
});
test('kullanıcı yoksa yapamaz', () => { assert.ok(!canTake(null, null)); });

import { groupTemplates } from '../lib/util.js';
const tpl = (id, shift, extra = {}) => ({ id, shift, title: 'Kasa kontrol', description: null, category_id: 1, recurrence: 'daily', weekdays: [1, 2, 3, 4, 5, 6, 7], kind: 'normal', due_time: null, due_after_min: null, allowed_groups: null, audience: null, ...extra });
test('aynı ayarlı vardiya şablonları tek görev olarak toplanır', () => {
  const g = groupTemplates([tpl('a', 'B'), tpl('b', 'A', { assignee: 'x' }), tpl('c', 'C')]);
  assert.equal(g.length, 1);
  assert.deepEqual(g[0].series.map(t => t.shift), ['A', 'B', 'C']);
});
test('ayarı farklı olan şablon ayrı görev kalır', () => {
  assert.equal(groupTemplates([tpl('a', 'A'), tpl('b', 'B', { title: 'Başka' }), tpl('c', 'C', { weekdays: [1] })]).length, 3);
});
test('gün ve grup sırası fark yaratmaz; aynı vardiya iki kez aynı grupta olmaz', () => {
  assert.equal(groupTemplates([tpl('a', 'A', { weekdays: [2, 1] }), tpl('b', 'B', { weekdays: [1, 2] })]).length, 1);
  assert.equal(groupTemplates([tpl('a', 'A'), tpl('b', 'A')]).length, 2);
});
