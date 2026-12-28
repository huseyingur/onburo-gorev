/* Supabase tek istekte en fazla 1000 satır döndürür; sayfa sayfa hepsini al.
   Hata olursa fırlatılır: boş liste "görev yok" gibi görünmesin. */
const PAGE = 1000;
export async function fetchAll(make) {
  let all = [];
  for (let from = 0; ; from += PAGE) {
    const { data, error } = await make().order('id').range(from, from + PAGE - 1);
    if (error) throw error;
    if (!data) break;
    all = all.concat(data);
    if (data.length < PAGE) break;
  }
  return all;
}
