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
  ./lasttrain.sh check-deps
  ./lasttrain.sh doctor
  ./lasttrain.sh desktop-install
  ./lasttrain.sh desktop-remove

With no command, install dependencies, build the app and initialize its profile.
EOF
}

check_dependencies() {
  local failed=0
  if [[ "$(uname -s)" != Linux ]]; then
    printf 'ERROR: This fork requires Linux.\n' >&2
    return 1
  fi

  if ! command -v python3 >/dev/null 2>&1; then
    printf 'ERROR: Python 3 is missing. Install Python 3.12–3.14 using your distribution package manager.\n' >&2
    failed=1
  else
    local python_version
    python_version="$(python3 -c 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}")' 2>/dev/null || true)"
    if ! python3 -c 'import sys; raise SystemExit(0 if (3, 12) <= sys.version_info[:2] < (3, 15) else 1)' 2>/dev/null; then
      printf 'ERROR: Python 3.12–3.14 is required; found %s.\n' "${python_version:-unknown}" >&2
      failed=1
    else
      printf 'OK: Python %s\n' "$python_version"
      local venv_probe
      if ! venv_probe="$(mktemp -d 2>/dev/null)"; then
        printf 'ERROR: Could not create a temporary directory to check Python venv support.\n' >&2
        failed=1
      elif python3 -m venv "$venv_probe/venv" >/dev/null 2>&1 && "$venv_probe/venv/bin/python" -m pip --version >/dev/null 2>&1; then
        printf 'OK: Python virtual environment and pip\n'
        rm -rf -- "$venv_probe"
      else
        printf 'ERROR: Python venv or pip support is missing. On Debian/Ubuntu, install it with: sudo apt install python3-venv\n' >&2
        printf '       On other distributions, install the package that provides Python venv/ensurepip support.\n' >&2
        rm -rf -- "$venv_probe"
        failed=1
      fi
    fi
  fi

  if ! command -v node >/dev/null 2>&1; then
    printf 'ERROR: Node.js 22 or newer is required. Install it from https://nodejs.org/en/download/\n' >&2
    failed=1
  else
    local node_version
    node_version="$(node --version 2>/dev/null || true)"
    if ! node -e 'if (Number(process.versions.node.split(".")[0]) < 22) process.exit(1)' >/dev/null 2>&1; then
      printf 'ERROR: Node.js 22 or newer is required; found %s.\n' "${node_version:-unknown}" >&2
      printf '       Install a current version from https://nodejs.org/en/download/\n' >&2
      failed=1
    else
      printf 'OK: Node.js %s\n' "$node_version"
    fi
  fi

  if ! command -v npm >/dev/null 2>&1; then
    printf 'ERROR: npm is missing. Install npm (usually included with Node.js) using your distribution or Node.js installer.\n' >&2
    failed=1
  else
    printf 'OK: npm %s\n' "$(npm --version 2>/dev/null || printf 'version unavailable')"
  fi

  if ((failed)); then
    printf '\nInstall the missing requirements, then run ./lasttrain.sh check-deps again.\n' >&2
    return 1
  fi
  printf 'All required install dependencies are available.\n'
}

install_app() {
  fail() { printf 'Installation failed: %s\n' "$*" >&2; exit 1; }
  check_dependencies || fail 'Install the missing dependencies shown above, then retry.'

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
  desktop-install) desktop_install ;;
  desktop-remove) desktop_remove ;;
  start|stop|backup|restore|doctor)
    python="$ROOT/back/.venv/bin/python"
    [[ -x "$python" ]] || { echo 'Run ./lasttrain.sh install first.' >&2; exit 1; }
    exec "$python" "$ROOT/back/launcher.py" "$command_name" "$@"
    ;;
  -h|--help|help) usage ;;
  *) usage >&2; exit 2 ;;
esac
