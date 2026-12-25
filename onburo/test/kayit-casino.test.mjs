import { test } from 'node:test';
import assert from 'node:assert/strict';
import { isCasino } from '../lib/kayit/phone.js';

test('casino acentesi tanınır', () => {
  for (const a of ['Casino', 'CASINO', 'CASİNO', 'Grand Casino Ltd']) assert.equal(isCasino(a), true, a);
  for (const a of ['Booking.com', '', undefined]) assert.equal(isCasino(a), false, String(a));
});
