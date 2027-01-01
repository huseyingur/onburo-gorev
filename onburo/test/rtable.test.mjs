// Telefonda tablo başlıkları gizlenir: her hücre ya başlık (lead), ya işlem (act), ya da data-label taşımalı
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

test('kayıt belgesi tablolarında etiketsiz hücre yok', () => {
  const src = readFileSync(new URL('../app/kayit.js', import.meta.url), 'utf8');
  const tables = src.match(/<table className="rtable">[\s\S]*?<\/table>/g) || [];
  assert.ok(tables.length >= 2); // odalar listesi ve işlem geçmişi
  for (const t of tables) {
    for (const td of t.match(/<td\b[^>]*>/g) || []) assert.match(td, /data-label=|className="(lead|act)"/, td);
  }
});

for (const dosya of ['checkin.js', 'eksik.js', 'kontrol-ortak.js', 'envanter.js', 'envanter-urun.js', 'envanter-talep.js', 'envanter-gecmis.js']) {
  test(`${dosya} tablolarında etiketsiz hücre yok`, () => {
    const src = readFileSync(new URL(`../app/${dosya}`, import.meta.url), 'utf8');
    const tables = src.match(/<table className="rtable">[\s\S]*?<\/table>/g) || [];
    assert.ok(tables.length >= 1);
    for (const t of tables) {
      for (const td of t.match(/<td\b[^>]*>/g) || []) assert.match(td, /data-label=|className="(lead|act)"/, td);
    }
  });
}
