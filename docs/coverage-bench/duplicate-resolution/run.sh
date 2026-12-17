#!/usr/bin/env bash
# 件数用と一覧用で検索条件の事前解決を 2 回行う場合と 1 回に共有する場合を pgbench で比較する。
# 前提: search-table-split/setup.sql を rows=3000000 で実行済み (DB bench_searchsplit)。
#   docker exec -i bap-pg-bench psql -q -v ON_ERROR_STOP=1 -v rows=3000000 -U postgres < ../search-table-split/setup.sql
# 実行: CONTAINER=bap-pg-bench bash run.sh   (DURATION=1 回あたりの秒数、既定 15)
#
# twice.pgb: 解決 → 件数 → 解決 → 一覧 / once.pgb: 解決 → 件数 → 一覧 / resolve-only.pgb: 解決のみ
# 結果は latency average (ms)。2 周して順序の影響を見る。
set -euo pipefail

CONTAINER="${CONTAINER:-bap-pg-bench}"
DURATION="${DURATION:-15}"
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

for round in 1 2; do
  for script in twice once resolve-only; do
    docker cp "${DIR}/${script}.pgb" "${CONTAINER}:/tmp/${script}.pgb"
    printf 'round %s %-13s ' "${round}" "${script}"
    docker exec -e PGOPTIONS="-c jit=off" "${CONTAINER}" pgbench -n -U postgres -d bench_searchsplit \
      -f "/tmp/${script}.pgb" -c1 -T"${DURATION}" 2>&1 | command grep "latency average" || true
  done
done
