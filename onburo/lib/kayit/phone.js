/* PMS'teki iletişim telefonu boş veya anlamsız (-, 0) ise eksik sayılır. */
export const noPhone = p => !/[0-9A-Za-z]/.test(p || '') || /^[\s0\-–.]*$/.test(p);
/* Casino acentelerinde telefon uyarısı gösterilmez ("Casino", "CASİNO" vb. yazımlar). */
export const isCasino = agency => /cas[iıİ]no/i.test(agency || '');
