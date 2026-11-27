-- Runs once, when the data volume is first created.
-- Main database (POSTGRES_DB): extensions.
CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- Second database for tests, with the same extensions.
CREATE DATABASE geopost_test;
\connect geopost_test
CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS pgcrypto;
