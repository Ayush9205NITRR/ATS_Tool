#!/usr/bin/env bash
# Enout HR on localhost.
#   ./run_local.sh            start (first time ~20-40 min, later ~30 s) → http://localhost:8000
#   ./run_local.sh --demo     start + load demo data (5 employees, Keka balances, a week of eSSL punches)
#   ./run_local.sh --test     run the 40-check acceptance test against localhost
#   ./run_local.sh --stop     stop (data is kept)
#   ./run_local.sh --reset    delete everything and start over (asks first)
set -euo pipefail
cd "$(dirname "$0")"
KIT="$(cd .. && pwd)"
SITE="${SITE_NAME:-hrms.localhost}"
URL="http://localhost:8000"
export ADMIN_PASSWORD="${ADMIN_PASSWORD:-admin}"

say() { printf '\033[1;34m== %s\033[0m\n' "$*"; }
die() { printf '\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }

if docker compose version >/dev/null 2>&1; then DC="docker compose"
elif command -v docker-compose >/dev/null; then DC="docker-compose"
else die "Docker not found. Mac: brew install colima docker docker-compose && colima start --cpu 4 --memory 6"; fi
docker info >/dev/null 2>&1 || die "Docker is not running. Mac with Colima: colima start --cpu 4 --memory 6"
if grep -q '"credsStore": *"desktop"' "$HOME/.docker/config.json" 2>/dev/null && ! command -v docker-credential-desktop >/dev/null; then
  die "$HOME/.docker/config.json still points to Docker Desktop. Fix: sed -i '' 's/\"credsStore\": *\"desktop\"/\"credsStore\": \"\"/' $HOME/.docker/config.json"
fi

case "${1:-}" in
  --stop)  $DC stop; exit 0 ;;
  --reset) read -r -p "Delete ALL local Enout HR data? Type yes: " a; [ "$a" = yes ] && $DC down -v; exit 0 ;;
esac

say "Starting containers"
$DC up -d
say "Waiting for Frappe HR (first start installs everything: 20-40 min; later starts ~30 s)"
for i in $(seq 1 240); do
  if curl -fs -o /dev/null "$URL/api/method/ping"; then break; fi
  if ! $DC ps --status running --services | grep -qx frappe; then
    $DC logs --tail 40 frappe; die "the frappe container stopped (log above)"
  fi
  [ $((i % 6)) -eq 0 ] && echo "   ... $($DC logs --tail 1 frappe 2>/dev/null | tr -d '\r' | cut -c1-110)"
  sleep 10
done
curl -fs -o /dev/null "$URL/api/method/ping" || die "not up after 40 min; see: $DC logs frappe"
say "Frappe HR is running → $URL   (login: Administrator / $ADMIN_PASSWORD)"

kit_env() {  # python env for the kit + Administrator API key for this local site
  [ -d .venv ] || python3 -m venv .venv
  .venv/bin/pip install -q -r "$KIT/requirements.txt" >/dev/null
  local secret key
  secret=$($DC exec -T -w /home/frappe/frappe-bench frappe bench --site "$SITE" execute frappe.core.doctype.user.user.generate_keys \
           --kwargs "{'user': 'Administrator'}" | tail -1 | python3 -c "import sys,json;print(json.load(sys.stdin)['api_secret'])")
  key=$($DC exec -T -w /home/frappe/frappe-bench frappe bench --site "$SITE" execute frappe.db.get_value \
        --args "['User', 'Administrator', 'api_key']" | tail -1 | tr -d '"')
  export FRAPPE_URL="$URL" FRAPPE_API_KEY="$key" FRAPPE_API_SECRET="$secret"
  PY="$PWD/.venv/bin/python"
}

case "${1:-}" in
  --demo)
    kit_env
    say "Setup: company, leave types (OL/CL/SL/AL), shift, payroll, sample employees"
    (cd "$KIT" && $PY setup/enout_setup.py --config config/enout.json --employees config/employees.sample.csv --run-wizard)
    say "Keka balances (sample)"
    (cd "$KIT" && $PY setup/import_leave_balances.py --config config/enout.json \
        --balances local/demo/keka_balances.sample.csv --as-of "$(date +%Y-%m-01)" --replace)
    say "A week of eSSL punches (simulated device) → attendance"
    mkdir -p demo/essl
    cp "$KIT/output/essl_api.json" demo/essl/
    python3 - "$URL" <<'EOF'
import json, sys
json.dump({"frappe_url": sys.argv[1], "api_file": "essl_api.json",
           "devices": [{"device_id": "ESSL_MAIN_GATE", "ip": "192.168.1.201", "port": 4370,
                        "punch_direction": "AUTO", "latitude": 19.076, "longitude": 72.8777}],
           "shifts": ["General Shift"], "state_file": "state.json", "log_dir": "logs"},
          open("demo/essl/essl_config.json", "w"), indent=2)
EOF
    (cd "$KIT" && $PY essl/essl_daily_sync.py --config local/demo/essl/essl_config.json --simulate all \
        --from "$(python3 -c 'import datetime as d;print(d.date.today()-d.timedelta(days=7))')" \
        --to "$(python3 -c 'import datetime as d;print(d.date.today()-d.timedelta(days=1))')")
    say "Done. Logins for the sample people: $KIT/output/initial_passwords.csv"
    ;;
  --test)
    kit_env
    (cd "$KIT" && $PY tests/acceptance_test.py --config config/enout.json)
    ;;
esac
