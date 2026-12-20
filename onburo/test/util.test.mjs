// Çalıştırma: cd onburo && node --test test/util.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { completerName } from '../lib/util.js';

test('completerName: bilinen kişinin adını verir', () => {
  assert.equal(completerName({ u1: 'Ayşe Demir' }, 'u1'), 'Ayşe Demir');
});

test('completerName: tamamlayan boşsa sistem kapatmıştır', () => {
  assert.equal(completerName({ u1: 'Ayşe Demir' }, null), 'Sistem');
});

test('completerName: kimlik var ama ad listesinde yoksa Bilinmiyor', () => {
  assert.equal(completerName({ u1: 'Ayşe Demir' }, 'silinmis-kisi'), 'Bilinmiyor');
});
