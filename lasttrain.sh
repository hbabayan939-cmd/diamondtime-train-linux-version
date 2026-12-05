#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

usage() {
  cat <<'EOF'
Last Train Linux helper

Usage:
  ./lasttrain.sh [install]
  ./lasttrain.sh start [--no-browser]
  ./lasttrain.sh stop
  ./lasttrain.sh backup
  ./lasttrain.sh restore [--file backup.zip]
  ./lasttrain.sh doctor

With no command, install dependencies, build the app and initialize its profile.
EOF
}

install_app() {
  fail() { printf 'Installation failed: %s\n' "$*" >&2; exit 1; }
  command -v python3 >/dev/null || fail 'Python 3.12–3.14 is required.'
  python3 - <<'PY' || fail 'Python 3.12–3.14 is required.'
import sys
raise SystemExit(0 if (3, 12) <= sys.version_info[:2] < (3, 15) else 1)
PY
  command -v node >/dev/null || fail 'Node.js 22 or newer is required.'
  node -e 'if (Number(process.versions.node.split(".")[0]) < 22) process.exit(1)' || fail 'Node.js 22 or newer is required.'
  command -v npm >/dev/null || fail 'npm is required (normally included with Node.js).'

  local venv="$ROOT/back/.venv"
  [[ -x "$venv/bin/python" ]] || python3 -m venv "$venv"
  local python="$venv/bin/python"

  local xdg_data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
  if [[ -z "${LASTTRAIN_DATA_DIR:-}" && "$xdg_data_home" != /* ]]; then
    fail 'XDG_DATA_HOME must be an absolute path.'
  fi
  local data_dir="${LASTTRAIN_DATA_DIR:-$xdg_data_home/LastTrain/data}"
  stop_profile_server() {
    local profile_dir="$1"
    [[ -f "$profile_dir/server.json" ]] || return 0
    if ! "$python" -c 'import psutil' >/dev/null 2>&1; then
      printf 'Installing psutil so the existing Last Train process can be checked safely.\n'
      "$python" -m pip install 'psutil>=7,<8'
    fi
    LASTTRAIN_DATA_DIR="$profile_dir" "$python" back/launcher.py stop
  }

  # Stop both the XDG profile and any old checkout profile before migrating or
  # replacing dependencies. The old profile is considered only without an override.
  stop_profile_server "$data_dir"
  if [[ -z "${LASTTRAIN_DATA_DIR:-}" ]]; then
    stop_profile_server "$ROOT/data"
  fi

  "$python" -m pip install -r back/requirements.txt
  (
    cd front
    npm install --no-audit --no-fund
    npm run build
  )
  "$python" back/launcher.py init
  "$python" back/launcher.py doctor
  printf '\nSetup complete. Start Last Train with ./lasttrain.sh start.\n'
}

command_name="${1:-install}"
if (($#)); then shift; fi
case "$command_name" in
  install|setup) install_app ;;
  start|stop|backup|restore|doctor)
    python="$ROOT/back/.venv/bin/python"
    [[ -x "$python" ]] || { echo 'Run ./lasttrain.sh install first.' >&2; exit 1; }
    exec "$python" "$ROOT/back/launcher.py" "$command_name" "$@"
    ;;
  -h|--help|help) usage ;;
  *) usage >&2; exit 2 ;;
esac
