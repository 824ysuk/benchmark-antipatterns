DROP DATABASE IF EXISTS bench_partial;
CREATE DATABASE bench_partial;
\connect bench_partial
CREATE TABLE items (id integer PRIMARY KEY, flag smallint NOT NULL, payload text NOT NULL);
SELECT setseed(0.42);
INSERT INTO items SELECT g, (random() < 0.01)::int::smallint, repeat('x', 100) || g FROM generate_series(1, :rows) g;
VACUUM (ANALYZE) items;
