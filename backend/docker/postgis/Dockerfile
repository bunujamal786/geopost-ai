# PostgreSQL 17 + PostGIS 3 on the official postgres image.
# The official postgis/postgis image is amd64 only; this builds natively on
# the M1 Mac and on the Raspberry Pi (arm64).
FROM postgres:17-bookworm

RUN apt-get update \
    && apt-get install -y --no-install-recommends postgresql-17-postgis-3 \
    && rm -rf /var/lib/apt/lists/*
