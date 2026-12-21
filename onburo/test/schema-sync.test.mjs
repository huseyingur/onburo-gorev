// schema.sql, migration dosyalarıyla aynı SQL'i içermeli (supabase/CLAUDE.md kuralı).
// Yalnızca Bilgi Merkezi (v66) ve Eğitim (v69) migration'ları için denetlenir; eski dosyaların bir kısmı schema.sql'de yoktur.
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

test('schema.sql, migration_v69.sql gövdesini aynen içerir', () => {
  const schema = read('schema.sql')
  assert.ok(schema.includes(govde(read('migration_v69.sql'))), 'migration_v69.sql gövdesi schema.sql içinde bulunamadı (sona ekleyin)')
})

test('schema.sql v69 bölümü başlığı var', () => {
  assert.match(read('schema.sql'), /^-- ===== v69: Eğitim/m)
})
