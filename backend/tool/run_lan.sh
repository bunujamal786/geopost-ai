#!/usr/bin/env bash
# Dev server for the phone on home Wi-Fi (A1). Use only on a trusted home network.
# - Listens on the Mac's Wi-Fi address only (never 0.0.0.0); the database stays on 127.0.0.1.
# - Runs with APP_ENV=dev; the app refuses a Wi-Fi address in any other mode.
# - Prints no secrets. In dev the sign-in codes appear in this window as "DEV OTP for ****NNNN".
# Run from anywhere: backend/tool/run_lan.sh   (stop with Ctrl+C)
set -euo pipefail

cd "$(dirname "$0")/.."
PY=.venv/bin/python
if [ ! -x "$PY" ]; then
  echo "backend/.venv is missing. See backend/README.md (create venv, install requirements-dev.txt)." >&2
  exit 1
fi

ip=""
for dev in en0 en1; do
  ip=$(ipconfig getifaddr "$dev" 2>/dev/null || true)
  [ -n "$ip" ] && break
done

if [ -z "$ip" ]; then
  echo "No Wi-Fi address found (en0, en1). Join your home Wi-Fi and try again." >&2
  exit 1
fi

if ! "$PY" -c 'import sys; from app.lan import is_private_lan; sys.exit(0 if is_private_lan(sys.argv[1]) else 1)' "$ip"; then
  echo "The Mac's address $ip is not a private home-network address." >&2
  echo "Refusing to start. Use this only on your home Wi-Fi." >&2
  exit 1
fi

echo "Server for the phone on home Wi-Fi (dev only, trusted network only)."
echo "1. Phone and Mac on the same Wi-Fi. Allow the macOS firewall prompt if it appears."
echo "2. Check on the phone's browser: http://$ip:8000/api/v1/health"
echo "3. Run the app with:"
echo "   --dart-define=API_BASE_URL=http://$ip:8000"
echo "Stop with Ctrl+C."
echo

export APP_ENV=dev
export GEOPOST_BIND_HOST="$ip"
exec .venv/bin/uvicorn app.main:app --host "$ip" --port 8000
