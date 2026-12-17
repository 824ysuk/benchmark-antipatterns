#!/usr/bin/env bash
# bench.sh — 検索テーブルで先に絞ってから表示テーブルを JOIN する比較ベンチマーク
#
# 前提: Docker container (既定 bap-pg-bench) が稼働中で、setup.sql を実行済み。
#   docker exec -i bap-pg-bench psql -v ON_ERROR_STOP=1 -v rows=1000000 -U postgres < setup.sql
# 実行: CONTAINER=bap-pg-bench bash bench.sh   (RUNS=反復回数、既定 5。初回を捨てた中央値)
#
# 計測は EXPLAIN (ANALYZE, BUFFERS) の Execution Time (サーバー内実行時間)。
set -euo pipefail

CONTAINER="${CONTAINER:-bap-pg-bench}"
DB="bench_searchsplit"
RUNS="${RUNS:-5}"
if [[ ! "${RUNS}" =~ ^[1-9][0-9]*$ ]] || (( RUNS < 2 )); then
  echo "ERROR: RUNS must be an integer >= 2." >&2; exit 1
fi

psql_db() { docker exec -i -e PGOPTIONS="-c jit=off" "${CONTAINER}" psql -v ON_ERROR_STOP=1 -U postgres -d "${DB}" "$@"; }

# 前回の中断で残った参考用索引を先に消す (基準側の計測を汚染させない)
psql_db -qc "DROP INDEX IF EXISTS hotel_wide_cmp_idx;" 2>/dev/null
WHERE="area_id BETWEEN 100 AND 199 AND has_breakfast AND has_onsen"

# 結果の同等性: 1 テーブル版と分離版が同じ 20 行 (全列) を同じ順序で返し、件数も一致すること
check=$(psql_db -tA <<SQL
SELECT
  (SELECT md5(string_agg(t::text, '|' ORDER BY sort_key, id)) FROM (SELECT * FROM hotel_wide WHERE ${WHERE} ORDER BY sort_key, id LIMIT 20) t)
  = (SELECT md5(string_agg(m::text, '|' ORDER BY s.sort_key, s.id)) FROM (SELECT id, sort_key FROM hotel_search WHERE ${WHERE} ORDER BY sort_key, id LIMIT 20) s JOIN hotel_master m USING (id))
  AND (SELECT count(*) FROM hotel_wide WHERE ${WHERE}) = (SELECT count(*) FROM hotel_search WHERE ${WHERE});
SQL
)
if [[ "${check}" != "t" ]]; then echo "ERROR: results differ between wide and split." >&2; exit 1; fi
echo "equivalence check: OK"

measure() {
  local label="$1" sql="$2" i out t
  local times=()
  for i in $(seq 1 "${RUNS}"); do
    out=$(psql_db -c "EXPLAIN (ANALYZE, BUFFERS) ${sql}")
    if [[ "${i}" -eq 2 ]]; then printf '%s\n' "${out}" | command grep -E "Scan|Buffers|Execution Time" | head -12 >&2; fi
    t=$(printf '%s\n' "${out}" | command grep -E "Execution Time" | head -1 | sed -E 's/.*Execution Time: ([0-9.]+) ms.*/\1/')
    if [[ "${i}" -ne 1 ]]; then times+=("${t}"); fi
  done
  printf '%s\n' "${times[@]}" | sort -g | awk -v l="${label}" '{a[NR]=$1} END{n=NR; m=(n%2)?a[(n+1)/2]:(a[n/2]+a[n/2+1])/2; printf "%-28s median %.3f ms (min %.3f, max %.3f)\n", l, m, a[1], a[n]}'
}

measure "list: 1 table"   "SELECT * FROM hotel_wide WHERE ${WHERE} ORDER BY sort_key, id LIMIT 20;"
measure "list: search+JOIN" "SELECT m.* FROM (SELECT id, sort_key FROM hotel_search WHERE ${WHERE} ORDER BY sort_key, id LIMIT 20) s JOIN hotel_master m USING (id) ORDER BY s.sort_key, s.id;"
measure "count: 1 table"  "SELECT count(*) FROM hotel_wide WHERE ${WHERE};"
measure "count: search"   "SELECT count(*) FROM hotel_search WHERE ${WHERE};"

# 参考: 1 テーブル版に検索条件を覆う複合索引を足した場合 (分離しなくても索引で解決できるか)
psql_db -qc "CREATE INDEX hotel_wide_cmp_idx ON hotel_wide (has_breakfast, has_onsen, area_id, sort_key, id); ANALYZE hotel_wide;"
trap 'psql_db -qc "DROP INDEX IF EXISTS hotel_wide_cmp_idx;" >/dev/null' EXIT
measure "list: 1 table + composite" "SELECT * FROM hotel_wide WHERE ${WHERE} ORDER BY sort_key, id LIMIT 20;"
measure "count: 1 table + composite" "SELECT count(*) FROM hotel_wide WHERE ${WHERE};"
