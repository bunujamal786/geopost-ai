#!/usr/bin/env bash
# Backend check: lint + tests. Fails on any error.
# Needs the database running: docker compose -f backend/compose.yaml up -d
set -euo pipefail

cd "$(dirname "$0")/.."
PY=.venv/bin/python
if [ ! -x "$PY" ]; then
  echo "backend/.venv is missing. See backend/README.md (create venv, install requirements-dev.txt)." >&2
  exit 1
fi

"$PY" -m ruff check app tests
"$PY" -m pytest -q
echo "backend check ok"
