// schema.sql, migration dosyalarıyla aynı SQL'i içermeli (supabase/CLAUDE.md kuralı).
// Yalnızca Bilgi Merkezi (v66) ve Eğitim (v70, v77, v84) migration'ları için denetlenir; eski dosyaların bir kısmı schema.sql'de yoktur.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'

const dir = new URL('../supabase/', import.meta.url)
const read = (f) => readFileSync(new URL(f, dir), 'utf8').replace(/\r\n/g, '\n')

// begin; ile commit; arasındaki gövde (üstteki açıklama satırları ve işlem sarmalayıcıları hariç)
function govde(sql) {
  const a = sql.search(/^begin;\s*$/m)
  const b = sql.lastIndexOf('\ncommit;')
  assert.ok(a >= 0 && b > a, 'migration begin; ... commit; içermeli')
  return sql.slice(sql.indexOf('\n', a) + 1, b + 1).trim()
}

test('schema.sql, migration_v66.sql gövdesini aynen içerir', () => {
  const schema = read('schema.sql')
  assert.ok(schema.includes(govde(read('migration_v66.sql'))), 'migration_v66.sql gövdesi schema.sql içinde bulunamadı (sona ekleyin)')
})

test('schema.sql v66 bölümü başlığı var', () => {
  assert.match(read('schema.sql'), /^-- ===== v66: Bilgi Merkezi/m)
})

test('schema.sql, migration_v70.sql gövdesini aynen içerir', () => {
  const schema = read('schema.sql')
  assert.ok(schema.includes(govde(read('migration_v70.sql'))), 'migration_v70.sql gövdesi schema.sql içinde bulunamadı (sona ekleyin)')
})

test('schema.sql v70 bölümü başlığı var', () => {
  assert.match(read('schema.sql'), /^-- ===== v70: Eğitim/m)
})

test('schema.sql, migration_v76.sql gövdesini aynen içerir', () => {
  const schema = read('schema.sql')
  assert.ok(schema.includes(govde(read('migration_v76.sql'))), 'migration_v76.sql gövdesi schema.sql içinde bulunamadı (sona ekleyin)')
})

test('schema.sql, migration_v81.sql gövdesini aynen içerir', () => {
  assert.ok(read('schema.sql').includes(govde(read('migration_v81.sql'))), 'migration_v81.sql gövdesi schema.sql içinde bulunamadı (sona ekleyin)')
})

test('schema.sql, migration_v82.sql gövdesini aynen içerir', () => {
  assert.ok(read('schema.sql').includes(govde(read('migration_v82.sql'))), 'migration_v82.sql gövdesi schema.sql içinde bulunamadı (sona ekleyin)')
})

test('schema.sql, migration_v83.sql gövdesini aynen içerir', () => {
  assert.ok(read('schema.sql').includes(govde(read('migration_v83.sql'))), 'migration_v83.sql gövdesi schema.sql içinde bulunamadı (sona ekleyin)')
})

test('schema.sql, migration_v80.sql gövdesini aynen içerir', () => {
  assert.ok(read('schema.sql').includes(govde(read('migration_v80.sql'))), 'migration_v80.sql gövdesi schema.sql içinde bulunamadı (sona ekleyin)')
})

test('schema.sql, migration_v77.sql gövdesini aynen içerir', () => {
  const schema = read('schema.sql')
  assert.ok(schema.includes(govde(read('migration_v77.sql'))), 'migration_v77.sql gövdesi schema.sql içinde bulunamadı (python3 ile sona yeniden yazın)')
})

test('schema.sql v77 bölümü başlığı var', () => {
  assert.match(read('schema.sql'), /^-- ===== v77: Eğitim/m)
})

test('schema.sql, migration_v84.sql gövdesini aynen içerir', () => {
  const schema = read('schema.sql')
  assert.ok(schema.includes(govde(read('migration_v84.sql'))), 'migration_v84.sql gövdesi schema.sql içinde bulunamadı (python3 ile sona yeniden yazın)')
})

test('schema.sql v84 bölümü başlığı var', () => {
  assert.match(read('schema.sql'), /^-- ===== v84: Eğitim/m)
})

test('schema.sql, migration_v85.sql gövdesini aynen içerir', () => {
  assert.ok(read('schema.sql').includes(govde(read('migration_v85.sql'))), 'migration_v85.sql gövdesi schema.sql içinde bulunamadı (sona ekleyin)')
})

test('schema.sql, migration_v89.sql gövdesini aynen içerir', () => {
  assert.ok(read('schema.sql').includes(govde(read('migration_v89.sql'))), 'migration_v89.sql gövdesi schema.sql içinde bulunamadı (sona ekleyin)')
})

test('schema.sql, migration_v88.sql gövdesini aynen içerir', () => {
  assert.ok(read('schema.sql').includes(govde(read('migration_v88.sql'))), 'migration_v88.sql gövdesi schema.sql içinde bulunamadı (sona ekleyin)')
})

test('schema.sql, migration_v87.sql gövdesini aynen içerir', () => {
  assert.ok(read('schema.sql').includes(govde(read('migration_v87.sql'))), 'migration_v87.sql gövdesi schema.sql içinde bulunamadı (sona ekleyin)')
})

test('schema.sql, migration_v86.sql gövdesini aynen içerir', () => {
  assert.ok(read('schema.sql').includes(govde(read('migration_v86.sql'))), 'migration_v86.sql gövdesi schema.sql içinde bulunamadı (sona ekleyin)')
})

test('schema.sql, migration_v90.sql gövdesini aynen içerir', () => {
  const schema = read('schema.sql')
  assert.ok(schema.includes(govde(read('migration_v90.sql'))), 'migration_v90.sql gövdesi schema.sql içinde bulunamadı (python3 ile sona yeniden yazın)')
})

test('schema.sql v90 bölümü başlığı var', () => {
  assert.match(read('schema.sql'), /^-- ===== v90: Eğitim/m)
})
