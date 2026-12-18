// Çalıştırma: cd onburo && node --test test/wiki-date.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { tarih } from '../lib/wiki/date.js';

test('tarih: otel saatine (Europe/Nicosia) göre gün ay yıl, Türkçe ay adı', () => {
  assert.equal(tarih('2026-12-12T09:30:00Z'), '12 Aralık 2026');
  assert.equal(tarih('2026-07-04T10:00:00Z'), '4 Temmuz 2026');
});

test('tarih: UTC gece yarısına yakın zaman otel gününe göre hesaplanır', () => {
  assert.equal(tarih('2026-12-31T22:30:00Z'), '1 Ocak 2027'); // kışın UTC+2
  assert.equal(tarih('2026-06-30T21:30:00Z'), '1 Temmuz 2026'); // yazın UTC+3
});

test('tarih: boş veya bozuk girdi tire verir', () => {
  assert.equal(tarih(null), '—');
  assert.equal(tarih(''), '—');
  assert.equal(tarih('bozuk'), '—');
});
