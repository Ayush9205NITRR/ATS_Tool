#!/bin/bash
# Runs inside the frappe container. First start: installs Frappe HR v15 (~20-40 min).
# Later starts: just starts it (seconds). Safe to restart at any point.
set -e
NODE_VER="$(ls "$NVM_DIR/versions/node" | sort -V | grep -m1 '^v2[0-2]' || ls "$NVM_DIR/versions/node" | tail -1)"
export PATH="$NVM_DIR/versions/node/$NODE_VER/bin:$PATH"
PY="$(ls -d "$HOME"/.pyenv/versions/3.1[0-2]* 2>/dev/null | sort -V | tail -1)/bin/python"
BENCH="$HOME/frappe-bench"
say() { echo "[enout] $*"; }

# newer MariaDB client in this image insists on TLS; the local server has none
printf '[client]\nskip-ssl\n[mysql]\nskip-ssl\n[mysqldump]\nskip-ssl\n' > "$HOME/.my.cnf"

patch_github_deps() {
  # Only for networks that block codeload.github.com (some corporate proxies):
  # turn "github:org/repo" npm deps into git URLs, then install.
  python3 - "$1" <<'EOF'
import pathlib, re, sys
app = pathlib.Path(sys.argv[1]); pj = app / "package.json"
t = pj.read_text()
n = re.sub(r'"github:([\w.-]+/[\w.-]+?)(#[^"]*)?"', lambda m: f'"git+https://github.com/{m.group(1)}.git{m.group(2) or ""}"', t)
if n != t:
    pj.write_text(n)
    lock = app / "yarn.lock"
    if lock.exists():
        lock.write_text("\n\n".join(b for b in lock.read_text().split("\n\n") if "codeload.github.com" not in b))
EOF
  (cd "$1" && yarn install --check-files)
}

if [ ! -f "$BENCH/sites/apps.txt" ] || ! grep -qx frappe "$BENCH/sites/apps.txt"; then
  say "first start: installing Frappe ${FRAPPE_BRANCH} (this takes a while)"
  # "n" answers bench's "rollback?" prompt if init fails, so a partial bench is kept for the retry below
  if ! echo n | bench init --frappe-branch "$FRAPPE_BRANCH" --python "$PY" --skip-redis-config-generation "$BENCH"; then
    [ "$GITHUB_TARBALLS_BLOCKED" = "1" ] && [ -d "$BENCH/apps/frappe" ] || { say "bench init failed"; exit 1; }
    say "retrying JS install without GitHub tarballs"
    patch_github_deps "$BENCH/apps/frappe"
    "$BENCH/env/bin/python" -c "import frappe" 2>/dev/null || "$BENCH/env/bin/pip" install -q -e "$BENCH/apps/frappe"
    echo frappe > "$BENCH/sites/apps.txt"
    [ -f "$BENCH/sites/common_site_config.json" ] || echo "{}" > "$BENCH/sites/common_site_config.json"
    [ -f "$BENCH/Procfile" ] || (cd "$BENCH" && bench setup procfile)
  fi
fi
cd "$BENCH"
bench set-mariadb-host mariadb
bench set-redis-cache-host redis://redis:6379
bench set-redis-queue-host redis://redis:6379
bench set-redis-socketio-host redis://redis:6379
sed -i '/redis/d;/watch/d' Procfile

for app in erpnext hrms; do
  if [ ! -d "apps/$app" ]; then
    say "getting $app"
    bench get-app --branch "$FRAPPE_BRANCH" --skip-assets "https://github.com/frappe/$app"
  fi
done
[ -f sites/assets/assets.json ] && [ -d sites/assets/hrms ] || { say "building assets"; bench build; }

if [ ! -d "sites/$SITE_NAME" ]; then
  say "creating site $SITE_NAME"
  bench new-site "$SITE_NAME" --mariadb-root-password "$DB_ROOT_PASSWORD" --admin-password "$ADMIN_PASSWORD" \
    --db-root-username root --mariadb-user-host-login-scope='%' --install-app erpnext --install-app hrms
fi
bench use "$SITE_NAME"
bench --site "$SITE_NAME" enable-scheduler
say "READY: open http://localhost:8000  (Administrator / your ADMIN_PASSWORD)"
exec bench start
