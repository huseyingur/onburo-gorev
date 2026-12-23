import test from 'node:test';
import assert from 'node:assert/strict';
import { splitHash } from '../lib/hash.js';

test('checkin/eksik/<id> adresi sayfa anahtarı ve alt adrese bölünür', () => {
  assert.deepEqual(splitHash('#checkin/eksik/abc-123'), { key: 'checkin', rest: 'eksik/abc-123' });
  assert.deepEqual(splitHash('checkin'), { key: 'checkin', rest: '' });
});
