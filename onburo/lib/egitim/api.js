/* Eğitim 2., 3. ve 4. aşama: veritabanı işlevlerinin (RPC) ince sarmalayıcıları. `db` Supabase istemcisidir; testlerde sahtesi verilir
   (test/helpers/fake-db.mjs). Doğru cevap, bölüm kilidi ve onay veritabanında denetlenir; burada yalnızca çağrı ve hata iletimi vardır.
   RPC tablosu işlev adlarını ve parametre sırasını tutar; test/egitim-api.test.mjs bunu supabase/migration_v77.sql, migration_v84.sql ve migration_v90.sql ile karşılaştırır. */
import { errText } from '../errtext.js';

export const RPC = {
  benim: { ad: 'egitim_benim', args: [] },
  altBolumler: { ad: 'egitim_alt_bolumler', args: ['p_assignment', 'p_section'] },
  ders: { ad: 'egitim_ders', args: ['p_assignment', 'p_subsection'] },
  soruSonraki: { ad: 'egitim_soru_sonraki', args: ['p_assignment', 'p_subsection'] },
  soruCevapla: { ad: 'egitim_soru_cevapla', args: ['p_assignment', 'p_question', 'p_option'] },
  testBaslat: { ad: 'egitim_test_baslat', args: ['p_assignment', 'p_section'] },
  testGonder: { ad: 'egitim_test_gonder', args: ['p_test', 'p_cevaplar'] },
  mentorListesi: { ad: 'egitim_mentor_listesi', args: [] },
  mentorTamam: { ad: 'egitim_mentor_tamam', args: ['p_assignment', 'p_section'] },
  ata: { ad: 'egitim_ata', args: ['p_profile', 'p_start', 'p_mentor', 'p_backup'] },
  topluAta: { ad: 'egitim_toplu_ata', args: ['p_group', 'p_start'] },
  atamaDegistir: { ad: 'egitim_atama_degistir', args: ['p_assignment', 'p_mentor', 'p_backup'] },
  atamaKapat: { ad: 'egitim_atama_kapat', args: ['p_assignment'] },
  rapor: { ad: 'egitim_rapor', args: [] },
  rozet: { ad: 'egitim_rozet', args: [] },
  // 4. aşama: düzenli eğitim (migration_v90.sql)
  tekrarlarim: { ad: 'egitim_tekrarlarim', args: [] },
  tekrarBasla: { ad: 'egitim_tekrar_basla', args: ['p_section'] },
  tekrarAyarla: { ad: 'egitim_tekrar_ayarla', args: ['p_section', 'p_ay'] },
  tekrarOnizle: { ad: 'egitim_tekrar_onizle', args: ['p_section', 'p_ay'] },
  tekrarIsaretle: { ad: 'egitim_tekrar_isaretle', args: ['p_section', 'p_not'] },
  tekrarIsaretiIptal: { ad: 'egitim_tekrar_isareti_iptal', args: ['p_mark'] },
  tekrarRaporu: { ad: 'egitim_tekrar_raporu', args: [] },
};

// Değerler RPC.args sırasıyla verilir; verilmeyen (undefined) null gider. Hata istemcinin nesnesiyle fırlatılır (rpcHata okur).
async function cagir(db, anahtar, ...degerler) {
  const { ad, args } = RPC[anahtar];
  const govde = {};
  args.forEach((a, i) => { govde[a] = degerler[i] === undefined ? null : degerler[i]; });
  const { data, error } = await db.rpc(ad, govde);
  if (error) throw error;
  return data;
}

export const benim = ({ db }) => cagir(db, 'benim');
export const altBolumler = ({ db, assignmentId, sectionId }) => cagir(db, 'altBolumler', assignmentId, sectionId);
export const ders = ({ db, assignmentId, subsectionId }) => cagir(db, 'ders', assignmentId, subsectionId);
export const soruSonraki = ({ db, assignmentId, subsectionId }) => cagir(db, 'soruSonraki', assignmentId, subsectionId);
export const soruCevapla = ({ db, assignmentId, questionId, optionId }) => cagir(db, 'soruCevapla', assignmentId, questionId, optionId);
export const testBaslat = ({ db, assignmentId, sectionId }) => cagir(db, 'testBaslat', assignmentId, sectionId);
export const testGonder = ({ db, testId, cevaplar }) => cagir(db, 'testGonder', testId, cevaplar);
export const mentorListesi = ({ db }) => cagir(db, 'mentorListesi');
export const mentorTamam = ({ db, assignmentId, sectionId }) => cagir(db, 'mentorTamam', assignmentId, sectionId);
export const ata = ({ db, profileId, start, mentorId, backupId }) => cagir(db, 'ata', profileId, start, mentorId, backupId);
export const topluAta = ({ db, group, start }) => cagir(db, 'topluAta', group, start);
export const atamaDegistir = ({ db, assignmentId, mentorId, backupId }) => cagir(db, 'atamaDegistir', assignmentId, mentorId, backupId);
export const atamaKapat = ({ db, assignmentId }) => cagir(db, 'atamaKapat', assignmentId);
export const rapor = ({ db }) => cagir(db, 'rapor');
export const rozet = ({ db }) => cagir(db, 'rozet');
export const tekrarlarim = ({ db }) => cagir(db, 'tekrarlarim');
export const tekrarBasla = ({ db, sectionId }) => cagir(db, 'tekrarBasla', sectionId);
export const tekrarAyarla = ({ db, sectionId, ay }) => cagir(db, 'tekrarAyarla', sectionId, ay);
export const tekrarOnizle = ({ db, sectionId, ay }) => cagir(db, 'tekrarOnizle', sectionId, ay);
export const tekrarIsaretle = ({ db, sectionId, not }) => cagir(db, 'tekrarIsaretle', sectionId, not);
export const tekrarIsaretiIptal = ({ db, markId }) => cagir(db, 'tekrarIsaretiIptal', markId);
export const tekrarRaporu = ({ db }) => cagir(db, 'tekrarRaporu');

// Ekrana gösterilecek hata metni. Sunucunun kendi Türkçe iletisi (P0001) aynen verilir; yetki, ağ ve teknik hatalar errText'in genel iletisidir.
export function rpcHata(e) {
  if (e && e.code === 'P0001') return typeof e.message === 'string' && e.message.trim() ? e.message : 'Beklenmeyen bir hata oluştu.';
  return errText(e);
}
