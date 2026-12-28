import { test } from 'node:test';
import assert from 'node:assert/strict';
import { ayniGunTalepleri } from '../lib/izin.js';

const t = (id, user_id, date_from, date_to, status = 'pending', staff_id = null) => ({ id, user_id, staff_id, date_from, date_to, status });

test('aynı günlere denk gelen: başkasının bekleyen ve onaylı talepleri, tarihe göre', () => {
  const r = t(1, 'a', '2027-01-10', '2027-01-12');
  const list = [r,
    t(2, 'b', '2027-01-12', '2027-01-15'),               // son günde kesişir
    t(3, 'c', '2027-01-08', '2027-01-10', 'approved'),   // ilk günde kesişir
    t(4, 'd', '2027-01-13', '2027-01-14'),               // kesişmez
    t(5, 'e', '2027-01-11', '2027-01-11', 'rejected'),
    t(6, 'f', '2027-01-11', '2027-01-11', 'cancelled'),
    t(7, 'a', '2027-01-11', '2027-01-11')];              // aynı kişi
  assert.deepEqual(ayniGunTalepleri(list, r).map(x => x.id), [3, 2]);
});

test('hesabı olmayan personel staff_id ile ayrılır', () => {
  const r = t(1, null, '2027-01-10', '2027-01-10', 'pending', 's1');
  assert.deepEqual(ayniGunTalepleri([r, t(2, null, '2027-01-10', '2027-01-10', 'approved', 's2'), t(3, null, '2027-01-10', '2027-01-10', 'pending', 's1')], r).map(x => x.id), [2]);
});
