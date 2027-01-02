#!/usr/bin/env bash
# Eğitim Aşama 2 (ve 4. aşama: E6 çift Başla) eşzamanlılık denemesi: geçici bir PostgreSQL kümesinde İKİ oturum aynı anda aynı işlemi yapar (çift tıklama, iki sekme).
# run.sh bunu çalıştırmaz (tek oturumlu testler kilidi sınayamaz); elle çalıştırın:  cd onburo && bash test/sql/concurrency.sh
# CANLI VERİTABANINA BAĞLANMAZ (yalnızca unix soket). İlk oturum kilidi pg_sleep ile tutar, ikincisi bekleyip kilit açılınca devam eder.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
PORT="${WIKI_TEST_PGPORT:-54398}"
PGBIN="${PGBIN:-}"
if [ -z "$PGBIN" ]; then
  for d in /usr/lib/postgresql/16/bin /usr/lib/postgresql/17/bin /usr/lib/postgresql/15/bin; do
    [ -x "$d/initdb" ] && PGBIN="$d" && break
  done
fi
if [ -z "$PGBIN" ] && command -v initdb >/dev/null 2>&1; then PGBIN="$(dirname "$(command -v initdb)")"; fi
if [ -z "$PGBIN" ] || [ ! -x "$PGBIN/initdb" ]; then echo "PostgreSQL bulunamadı (initdb yok). PGBIN=/yol/bin ile gösterin." >&2; exit 2; fi
AS=()
if [ "$(id -u)" = "0" ]; then AS=(runuser -u postgres --); fi
WORK="$(mktemp -d)"
cleanup() {
  "${AS[@]}" "$PGBIN/pg_ctl" -D "$WORK/data" -m immediate stop >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT
if [ "$(id -u)" = "0" ]; then chown postgres "$WORK"; fi
"${AS[@]}" "$PGBIN/initdb" -D "$WORK/data" -U postgres -A trust -E UTF8 --no-locale >/dev/null
"${AS[@]}" "$PGBIN/pg_ctl" -D "$WORK/data" -w -l "$WORK/server.log" -o "-k $WORK -p $PORT -c listen_addresses=''" start >/dev/null

psqlq() { "$PGBIN/psql" -X -q -tA -v ON_ERROR_STOP=1 -h "$WORK" -p "$PORT" -U postgres -d postgres "$@"; }
psqln() { "$PGBIN/psql" -X -q -tA -v ON_ERROR_STOP=0 -h "$WORK" -p "$PORT" -U postgres -d postgres "$@"; }

cd "$ROOT"
for f in test/sql/stub.sql supabase/migration_v66.sql supabase/migration_v70.sql supabase/migration_v77.sql supabase/migration_v84.sql supabase/migration_v90.sql test/sql/egitim_kurulum.inc.sql; do
  psqlq -f "$f" >/dev/null
done
# Kurulum işlem dışı çalıştı: veriler kalıcı. Ek kişiler (kişi başına ayrı atama için)
psqlq >/dev/null <<'SQL'
insert into profiles (id, full_name, role, user_group, active)
select ('cccccccc-0000-0000-0000-00000000000' || n)::uuid, 'Eşzamanlı Kişi ' || n, 'receptionist', 'receptionist', true from generate_series(1, 6) n;
SQL

U() { echo "cccccccc-0000-0000-0000-00000000000$1"; }
SUP=aaaaaaaa-0000-0000-0000-000000000003   # süpervizör (mentor)
ADM=aaaaaaaa-0000-0000-0000-000000000001   # yönetici
SA=e2000000-0000-4000-8000-000000000011    # Bölüm A
SB=e2000000-0000-4000-8000-000000000012    # Bölüm B
FAIL=0
ok()  { echo "  OK  $1"; }
bad() { echo "  !!  $1"; FAIL=1; }
sayi() { psqlq -c "$1"; }

# Oturum betiği: <kişi> <tutma saniyesi> <SQL>; kişi olarak çalışır, SQL'den sonra tutma süresi kadar işlemde bekler
oturum() { # oturum <kimlik> <bekleme> <sql> <çıktı dosyası>
  { echo "begin;"; echo "select tests.as_user('$1'::uuid);"; echo "$3"; echo "select pg_sleep($2);"; echo "commit;"; } | psqln > "$4" 2>&1
}
cift() { # cift <kimlik1> <sql1> <kimlik2> <sql2> <çıktı öneki>  — ilki kilidi 2 sn tutar, ikincisi 0,5 sn sonra başlar
  oturum "$1" 2 "$2" "$5.1" & P1=$!
  sleep 0.5
  oturum "$3" 0 "$4" "$5.2" & P2=$!
  wait $P1 $P2
}

echo "== E1 iki sekmeden aynı anda mentor 'Tamam' (aynı atama, aynı bölüm)"
A1=$(U 1)
psqlq >/dev/null <<SQL
insert into egitim_assignments (id, profile_id, program_id, mentor_id, start_date) values ('e8000000-0000-4000-8000-000000000001', '$A1', 'e2000000-0000-4000-8000-000000000001', '$SUP', tests.bugun() - 3);
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on, test_passed_at) values ('e8000000-0000-4000-8000-000000000001', '$SA', now() - interval '3 days', tests.bugun() + 2, now());
SQL
Q="select egitim_mentor_tamam('e8000000-0000-4000-8000-000000000001', '$SA');"
cift $SUP "$Q" $SUP "$Q" "$WORK/e1"
cat "$WORK/e1.1" "$WORK/e1.2" | sed 's/^/     /'
[ "$(cat "$WORK"/e1.* | grep -c '^acildi$')" = "1" ] && ok "tam bir oturum 'acildi' aldı" || bad "'acildi' sayısı 1 değil"
[ "$(cat "$WORK"/e1.* | grep -c 'zaten onaylandı')" = "1" ] && ok "öteki oturum 'zaten onaylandı' aldı" || bad "ikinci oturum beklenen hatayı almadı"
[ "$(sayi "select count(*) from egitim_section_progress where assignment_id = 'e8000000-0000-4000-8000-000000000001' and section_id = '$SB'")" = "1" ] && ok "B bölümü tek satır açıldı" || bad "B bölümü satırı 1 değil"

echo "== E2 aynı bölüm testini iki sekmeden aynı anda gönderme (yanlış cevaplarla; tekrar turu bir kez artmalı)"
A2=$(U 2)
psqlq >/dev/null <<SQL
insert into egitim_assignments (id, profile_id, program_id, mentor_id, start_date) values ('e8000000-0000-4000-8000-000000000002', '$A2', 'e2000000-0000-4000-8000-000000000001', '$SUP', tests.bugun() - 3);
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on) values ('e8000000-0000-4000-8000-000000000002', '$SA', now() - interval '3 days', tests.bugun() + 2);
insert into egitim_subsection_progress (assignment_id, subsection_id, completed_at, round) values
  ('e8000000-0000-4000-8000-000000000002', 'e2000000-0000-4000-8000-000000000021', now(), 1), ('e8000000-0000-4000-8000-000000000002', 'e2000000-0000-4000-8000-000000000022', now(), 1);
SQL
TID=$(psqlq -c "select set_config('request.jwt.claim.sub', '$A2', false) is not null; " >/dev/null; { echo "select tests.as_user('$A2'::uuid);"; echo "select egitim_test_baslat('e8000000-0000-4000-8000-000000000002', '$SA') ->> 'test_id';"; } | psqlq | tail -1)
CEV=$(psqlq -c "select jsonb_agg(jsonb_build_object('soru_id', i.question_id, 'secenek_id', case q.correct_option when 'a' then 'b' else 'a' end)) from egitim_test_items i join egitim_questions q on q.id = i.question_id where i.test_id = '$TID'")
Q="select (egitim_test_gonder('$TID', '$CEV'::jsonb)) ->> 'puan';"
cift $A2 "$Q" $A2 "$Q" "$WORK/e2"
cat "$WORK/e2.1" "$WORK/e2.2" | sed 's/^/     /'
[ "$(cat "$WORK"/e2.* | grep -c '^0$')" = "1" ] && ok "tam bir oturum sonucu (puan 0) aldı" || bad "sonuç sayısı 1 değil"
[ "$(cat "$WORK"/e2.* | grep -c 'Bu test zaten gönderildi')" = "1" ] && ok "öteki oturum 'zaten gönderildi' aldı (çift gönderim reddedildi)" || bad "ikinci oturum beklenen hatayı almadı"
[ "$(sayi "select count(*) from egitim_tests where assignment_id = 'e8000000-0000-4000-8000-000000000002' and submitted_at is not null")" = "1" ] && ok "tek gönderilmiş test satırı" || bad "gönderilmiş test sayısı 1 değil"
[ "$(sayi "select max(round) from egitim_subsection_progress where assignment_id = 'e8000000-0000-4000-8000-000000000002'")" = "2" ] && ok "tekrar turu yalnızca bir kez arttı (2)" || bad "tekrar turu 2 değil"

echo "== E3 aynı soruyu iki sekmeden aynı anda doğru cevaplama"
A3=$(U 3)
psqlq >/dev/null <<SQL
insert into egitim_assignments (id, profile_id, program_id, mentor_id, start_date) values ('e8000000-0000-4000-8000-000000000003', '$A3', 'e2000000-0000-4000-8000-000000000001', '$SUP', tests.bugun() - 1);
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on) values ('e8000000-0000-4000-8000-000000000003', '$SA', now() - interval '1 day', tests.bugun() + 4);
SQL
Q="select egitim_soru_cevapla('e8000000-0000-4000-8000-000000000003', 'e2000000-0000-4000-8000-000000000031', 'a') ->> 'dogru';"
cift $A3 "$Q" $A3 "$Q" "$WORK/e3"
cat "$WORK/e3.1" "$WORK/e3.2" | sed 's/^/     /'
! cat "$WORK"/e3.* | grep -qi 'duplicate key\|deadlock' && ok "yinelenen anahtar veya kilitlenme hatası yok" || bad "ham veritabanı hatası döndü"
[ "$(sayi "select count(*) from egitim_answers where assignment_id = 'e8000000-0000-4000-8000-000000000003' and question_id = 'e2000000-0000-4000-8000-000000000031'")" -le 2 ] && ok "cevap satırı sayısı makul" || bad "cevap satırı sayısı beklenenden fazla"

echo "== E4 aynı kişiye aynı anda iki atama (Yönetici, iki sekme)"
A4=$(U 4)
Q="select egitim_ata('$A4', tests.bugun(), null, null);"
cift $ADM "$Q" $ADM "$Q" "$WORK/e4"
cat "$WORK/e4.1" "$WORK/e4.2" | sed 's/^/     /'
[ "$(cat "$WORK"/e4.* | grep -c 'zaten açık bir ataması var')" = "1" ] && ok "ikinci atama 'zaten açık' hatası aldı" || bad "ikinci atama reddedilmedi"
[ "$(sayi "select count(*) from egitim_assignments where profile_id = '$A4' and closed_at is null")" = "1" ] && ok "tek açık atama" || bad "açık atama sayısı 1 değil"

echo "== E5 mentor 'Tamam' ile Yönetici 'atamayı kapat' aynı anda"
A5=$(U 5)
psqlq >/dev/null <<SQL
insert into egitim_assignments (id, profile_id, program_id, mentor_id, start_date) values ('e8000000-0000-4000-8000-000000000005', '$A5', 'e2000000-0000-4000-8000-000000000001', '$SUP', tests.bugun() - 3);
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on, test_passed_at) values ('e8000000-0000-4000-8000-000000000005', '$SA', now() - interval '3 days', tests.bugun() + 2, now());
SQL
cift $SUP "select egitim_mentor_tamam('e8000000-0000-4000-8000-000000000005', '$SA');" $ADM "select egitim_atama_kapat('e8000000-0000-4000-8000-000000000005');" "$WORK/e5"
cat "$WORK/e5.1" "$WORK/e5.2" | sed 's/^/     /'
! cat "$WORK"/e5.* | grep -qi 'deadlock\|duplicate key' && ok "kilitlenme veya ham hata yok" || bad "kilitlenme veya ham hata"
[ "$(sayi "select closed_reason from egitim_assignments where id = 'e8000000-0000-4000-8000-000000000005'")" = "iptal" ] && ok "atama sonunda kapalı (iptal)" || bad "atama kapanmadı"

echo "== E6 aynı kişi aynı bölümün tekrarını iki sekmeden aynı anda başlatır (çift tıklama)"
A6=$(U 6)
psqlq >/dev/null <<SQL
update egitim_sections set repeat_months = 12 where id = '$SA';
insert into egitim_assignments (id, profile_id, program_id, start_date, closed_at, closed_reason) values ('e8000000-0000-4000-8000-000000000006', '$A6', 'e2000000-0000-4000-8000-000000000001', tests.bugun() - 420, now() - interval '13 months', 'tamamlandi');
insert into egitim_section_progress (assignment_id, section_id, opened_at, due_on, test_passed_at, mentor_ok_at, mentor_ok_by) values ('e8000000-0000-4000-8000-000000000006', '$SA', now() - interval '14 months', tests.bugun() - 400, now() - interval '13 months' - interval '1 hour', now() - interval '13 months', '$SUP');
SQL
[ "$(sayi "select durum from egitim_tekrar_durumlari('$A6', '$SA')")" = "doldu" ] && ok "kurulum: 13 ay önceki tamamlanma 'doldu' görünüyor" || bad "kurulum: durum 'doldu' değil"
Q="select egitim_tekrar_basla('$SA');"
cift $A6 "$Q" $A6 "$Q" "$WORK/e6"
cat "$WORK/e6.1" "$WORK/e6.2" | sed 's/^/     /'
! cat "$WORK"/e6.* | grep -qi 'ERROR\|duplicate key\|deadlock' && ok "hata, yinelenen anahtar ya da kilitlenme yok" || bad "ham veritabanı hatası döndü"
[ "$(cat "$WORK"/e6.* | grep -Eo '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' | sort -u | wc -l)" = "1" ] && ok "iki oturum da aynı atama kimliğini aldı" || bad "iki oturumun kimliği aynı değil"
[ "$(cat "$WORK"/e6.* | grep -Ec '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')" = "2" ] && ok "iki oturum da bir kimlik döndürdü" || bad "kimlik sayısı 2 değil"
[ "$(sayi "select count(*) from egitim_assignments where profile_id = '$A6' and kind = 'tekrar' and closed_at is null")" = "1" ] && ok "tek açık tekrar ataması" || bad "açık tekrar sayısı 1 değil"
[ "$(sayi "select count(*) from egitim_assignments where profile_id = '$A6' and kind = 'tekrar'")" = "1" ] && ok "tekrar satırı toplamda 1" || bad "tekrar satırı sayısı 1 değil"

echo
if [ "$FAIL" = "0" ]; then echo "EŞZAMANLILIK DENEMELERİ GEÇTİ"; else echo "EŞZAMANLILIK DENEMELERİ BAŞARISIZ"; exit 1; fi
