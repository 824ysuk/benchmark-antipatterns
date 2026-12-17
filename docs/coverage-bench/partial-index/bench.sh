#!/usr/bin/env bash
# 偏りのある列 (99% が 0、1% が 1) の全体 index と部分 index を比較する。
# 前提: setup.sql 実行済み
#   docker exec -i bap-pg-bench psql -q -v ON_ERROR_STOP=1 -v rows=3000000 -U postgres < setup.sql
# 実行: CONTAINER=bap-pg-bench bash bench.sh   (RUNS=反復回数、既定 7。初回を捨てた中央値)
set -euo pipefail

CONTAINER="${CONTAINER:-bap-pg-bench}"
RUNS="${RUNS:-7}"
if [[ ! "${RUNS}" =~ ^[1-9][0-9]*$ ]] || (( RUNS < 2 )); then
  echo "ERROR: RUNS must be an integer >= 2." >&2; exit 1
fi
p() { docker exec -i -e PGOPTIONS="-c jit=off" "${CONTAINER}" psql -v ON_ERROR_STOP=1 -U postgres -d bench_partial "$@"; }

measure() {
  local label="$1" sql="$2" i out t
  local times=()
  for i in $(seq 1 "${RUNS}"); do
    out=$(p -c "EXPLAIN (ANALYZE, BUFFERS) ${sql}")
    if [[ "${i}" -eq 2 ]]; then printf '%s\n' "${out}" | command grep -E "Scan" | head -1 >&2; fi
    t=$(printf '%s\n' "${out}" | command grep "Execution Time" | sed -E 's/.*: ([0-9.]+) ms/\1/')
    if [[ "${i}" -ne 1 ]]; then times+=("${t}"); fi
  done
  printf '%s\n' "${times[@]}" | sort -g | awk -v l="${label}" '{a[NR]=$1} END{n=NR; m=(n%2)?a[(n+1)/2]:(a[n/2]+a[n/2+1])/2; printf "%-36s median %.3f ms\n", l, m}'
}

LIST="SELECT id, payload FROM items WHERE flag = 1 ORDER BY payload LIMIT 20;"
COUNT="SELECT count(*) FROM items WHERE flag = 1;"
IDS="SELECT id FROM items WHERE flag = 1;"

run_mode() {
  echo "--- $1"
  measure "$1 / top-20 by payload" "${LIST}"
  measure "$1 / count" "${COUNT}"
  measure "$1 / ids of all hits" "${IDS}"
}

size() { p -tAc "SELECT '$1 size = ' || pg_size_pretty(pg_relation_size('$1'))"; }

p -qc "DROP INDEX IF EXISTS items_flag_full, items_flag_id_full, items_flag_partial"
run_mode "no index"

p -qc "CREATE INDEX items_flag_full ON items (flag)" -c "VACUUM ANALYZE items"
run_mode "full index (flag)"
size items_flag_full
p -qc "DROP INDEX items_flag_full"

p -qc "CREATE INDEX items_flag_id_full ON items (flag, id)" -c "VACUUM ANALYZE items"
run_mode "full index (flag, id)"
size items_flag_id_full
p -qc "DROP INDEX items_flag_id_full"

p -qc "CREATE INDEX items_flag_partial ON items (id) WHERE flag = 1" -c "VACUUM ANALYZE items"
run_mode "partial index (id) WHERE flag = 1"
size items_flag_partial
p -qc "DROP INDEX items_flag_partial"
p -tAc "SELECT 'table size = ' || pg_size_pretty(pg_table_size('items'))"
