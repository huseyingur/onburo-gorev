#!/usr/bin/env bash
# Bilgi Merkezi SQL testleri: geçici bir yerel PostgreSQL 16 kümesi kurar, stub.sql → migration → testleri çalıştırır,
# kümeyi her durumda siler. CANLI VERİTABANINA BAĞLANMAZ (yalnızca unix soket, ağ dinlemez).
# Kullanım (onburo/ içinde): bash test/sql/run.sh   (tek dosya için: WIKI_TEST_FILTER=wiki_feedback bash test/sql/run.sh)
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
PORT="${WIKI_TEST_PGPORT:-54399}"

PGBIN="${PGBIN:-}"
if [ -z "$PGBIN" ]; then
  for d in /usr/lib/postgresql/16/bin /usr/lib/postgresql/17/bin /usr/lib/postgresql/15/bin; do
    [ -x "$d/initdb" ] && PGBIN="$d" && break
  done
fi
if [ -z "$PGBIN" ] && command -v initdb >/dev/null 2>&1; then PGBIN="$(dirname "$(command -v initdb)")"; fi
if [ -z "$PGBIN" ] || [ ! -x "$PGBIN/initdb" ]; then
  echo "PostgreSQL bulunamadı (initdb yok). PGBIN=/yol/bin ile gösterin." >&2
  exit 2
fi

# PostgreSQL sunucusu root olarak çalışmaz: root isek postgres kullanıcısına geçilir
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
"${AS[@]}" "$PGBIN/pg_ctl" -D "$WORK/data" -w -l "$WORK/server.log" \
  -o "-k $WORK -p $PORT -c listen_addresses=''" start >/dev/null

psqlq() { "$PGBIN/psql" -X -q -tA -v ON_ERROR_STOP=1 -h "$WORK" -p "$PORT" -U postgres -d postgres "$@"; }

LOG="$WORK/out.log"
: > "$LOG"
run_sql() { # run_sql <başlık> <dosya>
  echo "# $1" | tee -a "$LOG"
  psqlq -f "$2" 2>&1 | sed "/^$/d" | tee -a "$LOG"
}

run_sql "stub.sql" "$HERE/stub.sql"
run_sql "migration_v66.sql" "$ROOT/supabase/migration_v66.sql"
run_sql "migration_v70.sql" "$ROOT/supabase/migration_v70.sql"
run_sql "migration_v76.sql" "$ROOT/supabase/migration_v76.sql"
run_sql "migration_v77.sql" "$ROOT/supabase/migration_v77.sql"
run_sql "migration_v84.sql" "$ROOT/supabase/migration_v84.sql"
run_sql "migration_v88.sql" "$ROOT/supabase/migration_v88.sql"

node "$HERE/gen_block_cases.mjs" > "$WORK/blocks.sql"
run_sql "wiki-blocks.json örnekleri" "$WORK/blocks.sql"

node "$HERE/gen_egitim_cases.mjs" > "$WORK/egitim.sql"
run_sql "egitim-taslak.json örnekleri" "$WORK/egitim.sql"

# Test dosyaları depo yollarını (\i supabase/...) onburo/ köküne göre verir
cd "$ROOT"

# Her test dosyası kendi işleminde çalışır ve geri alınır; dosyalar birbirinin verisini görmez
for f in "$HERE"/${WIKI_TEST_FILTER:-*}.test.sql; do
  [ -e "$f" ] || continue
  echo "# $(basename "$f")" | tee -a "$LOG"
  { echo "begin;"; cat "$f"; echo "rollback;"; } | psqlq 2>&1 | sed "/^$/d" | tee -a "$LOG"
done

echo "TÜM SQL TESTLERİ GEÇTİ: $(grep -c '^ok - ' "$LOG") deneme"
