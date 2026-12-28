#!/usr/bin/env bash
# Migration'ları test işleminin içinde çalıştırmak için begin;/commit; satırlarını ayıklayıp tek dosyada birleştirir.
# Kullanım (onburo/ içinde): bash test/sql/kontrol_hazirla.sh <çıktı> <migration numaraları...>
set -euo pipefail
out="$1"; shift; : > "$out"
for v in "$@"; do
  if [ "$v" = 73 ]; then # v73'ün yalnızca onay_karar bölümü kontrollerle ilgili
    sed -n '/^create or replace function public\.onay_karar/,/^end \$\$;/p' supabase/migration_v73.sql >> "$out"
  else
    sed '/^begin;[[:space:]]*$/d; /^commit;[[:space:]]*$/d' "supabase/migration_v$v.sql" >> "$out"
  fi
done
