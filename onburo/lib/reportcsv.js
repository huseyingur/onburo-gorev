// Personel raporunun CSV metni. Ayraç ";" (Türkçe Excel), başta BOM (Türkçe karakterler).
const SUTUNLAR = [['name', 'Personel'], ['n', 'Toplam'], ['done', 'Tamamlanan'], ['open', 'Açık'], ['can', 'İptal'], ['late', 'Geciken']];
const alan = v => (/[;"\r\n]/.test(String(v)) ? `"${String(v).replace(/"/g, '""')}"` : String(v));

export function reportCsv(title, rows) {
  const satirlar = [SUTUNLAR.map(([, l]) => l), ...rows.map(r => SUTUNLAR.map(([k]) => r[k]))];
  return '\uFEFF' + satirlar.map(s => s.map(alan).join(';')).join('\r\n');
}
