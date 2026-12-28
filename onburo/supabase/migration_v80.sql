-- v80: "Kasa devri" görev türü kullanılmıyor (kasa devri artık Vardiyayı Kapat içinde). Geçmiş kayıtlar ve fotoğraflar kalır.
-- Supabase > SQL Editor'de bir kez çalıştırın.

begin;

update public.templates set active = false where kind = 'cash_handover' and active;

update public.tasks set status = 'cancelled', cancel_reason = 'Kasa devri görev türü artık kullanılmıyor', cancelled_at = now()
  where kind = 'cash_handover' and status = 'open';

commit;
