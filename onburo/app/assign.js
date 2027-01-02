/* Görev atama sistemi: Vardiya planı ve Görev atama sistemi sayfalarının ortak yardımcıları */
import { supabase } from '../lib/supabase';
import { errText } from './ui';

/* Plan ya da personel eşleşmesi değişince atamayı yeniden dağıtır (ayar kapalıysa veritabanı hiçbir şey yapmaz).
   Aralık verilmezse: şu anki operasyon günü ile bugün. Yalnızca atanmamış ya da sistemin atadığı açık satırlara dokunur. */
export const reassign = (from, to) => supabase.rpc('apply_plan_assignments', from ? { p_from: from, p_to: to } : {});

/* Elle açılan, sahipsiz yeni görev vardiya planındaki uygun kişiye atanır (v91). Atanan kişinin kimliğini ya da null döner.
   Hata olursa görev yine kaydedilmiş kalır, yalnızca atanmaz. */
export const assignNew = async id => {
  const { data, error } = await supabase.rpc('assign_new_task', { p_task: id });
  return error ? null : data;
};
export const assignedText = (names, id) => (id ? ` Atanan: ${names[id] || 'Bilinmiyor'}.` : ' Atanmadı, "Atanmamış" durumunda.');

export const autoText = ({ data, error }) => {
  if (error) return `Görevler plana göre atanamadı: ${errText(error)}`;
  if (!data?.enabled) return '';
  const n = data.tasks + data.items;
  return `Plana göre ${n ? `${n} atama yapıldı` : 'yeni atama gerekmedi'}${data.cleared ? `, ${data.cleared} atama kaldırıldı` : ''}${data.unassigned ? `, ${data.unassigned} görev için uygun kişi yok` : ''}.`;
};
