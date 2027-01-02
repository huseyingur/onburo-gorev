import { test } from 'node:test';
import assert from 'node:assert/strict';
import { relevant, LIVE_TABLES } from '../lib/live.js';
import { createThrottle } from '../lib/duty/throttle.js';
import { taskFromTemplate } from '../lib/recurrence.js';

test('operasyon tabloları yalnız ilgili sayfayı yeniler, diğerleri her sayfayı', () => {
  assert.equal(relevant('hotel_events', 'mine'), true);
  assert.equal(relevant('hotel_events', 'users'), false);
  assert.equal(relevant('duty_manager_roster', 'setup'), true);
  assert.equal(relevant('duty_manager_roster', 'users'), false);
  for (const t of LIVE_TABLES.filter(x => !x.startsWith('hotel_') && !x.startsWith('env_') && x !== 'duty_managers' && x !== 'duty_manager_roster')) assert.equal(relevant(t, 'users'), true, t);
});

test('envanter tabloları yalnız envanter sayfasını yeniler', () => {
  for (const t of ['env_urun', 'env_sayim', 'env_talep']) {
    assert.ok(LIVE_TABLES.includes(t), t);
    assert.equal(relevant(t, 'envanter'), true, t);
    assert.equal(relevant(t, 'mine'), false, t);
  }
});

test('dağıtım tazeleme süre dolmadan yinelenmez; hata ve sıfırlama yeniden denetir', async () => {
  let t = 0; let n = 0; const th = createThrottle(10, () => t);
  await assert.rejects(th.run('a', async () => { throw new Error('x'); }));
  await th.run('a', async () => n++); await th.run('a', async () => n++);
  assert.equal(n, 1);
  t = 11; await th.run('a', async () => n++);
  th.reset(); await th.run('a', async () => n++);
  assert.equal(n, 3);
});

test('şablondan görev: boş alanlar varsayılana döner', () => {
  const row = taskFromTemplate({ id: 7, title: 'T', shift: 'C', assignee: null }, '2026-12-24');
  assert.equal(row.kind, 'normal'); assert.equal(row.audience, null); assert.equal(row.template_id, 7);
  assert.equal(row.due_at, '2026-12-25T06:00:00.000Z');
});
