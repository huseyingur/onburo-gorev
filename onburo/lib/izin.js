/* İzin talepleri (saf) */
export const izinKisi = r => r.staff_id || r.user_id;

/* r ile günleri kesişen, başka kişilere ait bekleyen / onaylı talepler; başlangıç tarihine göre */
export const ayniGunTalepleri = (list, r) => list
  .filter(x => x.id !== r.id && izinKisi(x) !== izinKisi(r) && ['pending', 'approved'].includes(x.status) && x.date_from <= r.date_to && x.date_to >= r.date_from)
  .sort((a, b) => a.date_from.localeCompare(b.date_from));
