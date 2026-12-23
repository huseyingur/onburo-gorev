import { test } from 'node:test';
import assert from 'node:assert/strict';
import { errText } from '../lib/errtext.js';

test('veritabanı ve ağ hataları Türkçe metne döner, İngilizce ayrıntı sızmaz', () => {
  assert.match(errText(new TypeError('Failed to fetch')), /Bağlantı kurulamadı/);
  assert.equal(errText({ code: '42501', message: 'permission denied' }), 'Bu işlem için yetkiniz yok.');
  assert.equal(errText({ code: '23505', message: 'duplicate key value' }), 'Bu kayıt zaten var.');
  assert.equal(errText({ code: 'P0001', message: 'Önce notu kapatın.' }), 'Önce notu kapatın.');
  assert.equal(errText({ code: '22P02', message: 'invalid input syntax' }), 'İşlem yapılamadı. Tekrar deneyin. (22P02)');
  assert.equal(errText(new Error('Sütun bulunamadı: Oda')), 'Sütun bulunamadı: Oda');
  assert.equal(errText(new TypeError("Cannot read properties of undefined")), 'Beklenmeyen bir hata oluştu.');
  assert.equal(errText(null), 'Beklenmeyen bir hata oluştu.');
});
