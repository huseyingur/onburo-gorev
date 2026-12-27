import { test } from 'node:test'
import assert from 'node:assert/strict'
import { createErrorLogger } from '../lib/errlog.js'

const kur = (send) => { const rows = []; return { rows, log: createErrorLogger({ send: send || (async (r) => { rows.push(r) }), page: () => '#mine' }) } }

test('hata, sayfa ve ileti ile kaydedilir', async () => {
  const { rows, log } = kur()
  await log(new ReferenceError('isLate is not defined'))
  assert.equal(rows.length, 1)
  assert.equal(rows[0].page, '#mine')
  assert.equal(rows[0].message, 'ReferenceError: isLate is not defined')
  assert.ok(rows[0].stack.length > 0)
})
test('aynı hata bir kez, oturumda en çok 5 kayıt', async () => {
  const { rows, log } = kur()
  await log(new Error('a')); await log(new Error('a'))
  for (let i = 0; i < 10; i++) await log(new Error('b' + i))
  assert.equal(rows.length, 5)
})
test('uzun metinler kısaltılır; boş ve gürültü kaydedilmez', async () => {
  const { rows, log } = kur()
  await log(null); await log('ResizeObserver loop limit exceeded'); await log('x'.repeat(2000))
  assert.equal(rows.length, 1)
  assert.equal(rows[0].message.length, 500)
})
test('gönderim başarısız olsa da hata fırlatmaz', async () => {
  const { log } = kur(async () => { throw new Error('ağ yok') })
  await log(new Error('a'))
})
