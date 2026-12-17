DROP DATABASE IF EXISTS bench_tetris;
CREATE DATABASE bench_tetris;
\connect bench_tetris
-- 列の宣言順だけが異なる 2 テーブル (同じ型・同じ値)
CREATE TABLE t_padded  (a boolean, b bigint, c smallint, d bigint, e boolean, f integer, g smallint, h integer);
CREATE TABLE t_ordered (b bigint, d bigint, f integer, h integer, c smallint, g smallint, a boolean, e boolean);
INSERT INTO t_padded  SELECT g%2=0, g, (g%100)::int2, g*2, g%3=0, g%1000, (g%7)::int2, g%50 FROM generate_series(1, :rows) g;
INSERT INTO t_ordered SELECT g, g*2, g%1000, g%50, (g%100)::int2, (g%7)::int2, g%2=0, g%3=0 FROM generate_series(1, :rows) g;
VACUUM (ANALYZE) t_padded; VACUUM (ANALYZE) t_ordered;
SELECT relname, pg_size_pretty(pg_table_size(oid)) size, pg_table_size(oid) bytes, round(pg_table_size(oid)::numeric / reltuples::numeric, 1) bytes_per_row FROM pg_class WHERE relname IN ('t_padded','t_ordered');
