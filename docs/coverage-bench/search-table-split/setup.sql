-- Usage: psql -v ON_ERROR_STOP=1 -v rows=1000000 -U postgres < setup.sql
-- 同じ内容を「検索列 + 表示列を持つ 1 テーブル」と「検索テーブル + 表示テーブル」で作る。
DROP DATABASE IF EXISTS bench_searchsplit;
CREATE DATABASE bench_searchsplit;
\connect bench_searchsplit

-- 1 テーブル版: 検索列 (area_id, has_breakfast, has_onsen, sort_key) と表示列が同居
CREATE TABLE hotel_wide (
  id            integer PRIMARY KEY,
  area_id       integer NOT NULL,
  has_breakfast boolean NOT NULL,
  has_onsen     boolean NOT NULL,
  sort_key      integer NOT NULL,
  name          text NOT NULL,
  address       text NOT NULL,
  description   text NOT NULL,
  notes         text NOT NULL
);

SELECT setseed(0.42);
INSERT INTO hotel_wide
SELECT g,
       floor(random() * 2000)::integer,         -- 2,000 エリア。物理順とは無相関
       random() < 0.1,                          -- 約 10%
       random() < 0.1,                          -- 約 10%
       floor(random() * 1000000)::integer,
       'hotel-' || g,
       'address-' || md5(g::text) || repeat('x', 60),
       repeat(md5((g * 3)::text), 20),          -- 640 bytes
       repeat(md5((g * 5)::text), 6)            -- 192 bytes
FROM generate_series(1, :rows) g;

-- 分離版: 検索に使う列だけ / 表示用の全列
CREATE TABLE hotel_search AS
SELECT id, area_id, has_breakfast, has_onsen, sort_key FROM hotel_wide;
ALTER TABLE hotel_search ADD PRIMARY KEY (id);
CREATE TABLE hotel_master AS SELECT * FROM hotel_wide;
ALTER TABLE hotel_master ADD PRIMARY KEY (id);

-- 両版で同じ検索用 index (area_id)
CREATE INDEX hotel_wide_area_idx   ON hotel_wide (area_id);
CREATE INDEX hotel_search_area_idx ON hotel_search (area_id);

VACUUM (ANALYZE) hotel_wide;
VACUUM (ANALYZE) hotel_search;
VACUUM (ANALYZE) hotel_master;

SELECT relname, pg_size_pretty(pg_table_size(oid)) AS table_size, pg_size_pretty(pg_indexes_size(oid)) AS index_size
FROM pg_class WHERE relname IN ('hotel_wide','hotel_search','hotel_master') ORDER BY relname;
