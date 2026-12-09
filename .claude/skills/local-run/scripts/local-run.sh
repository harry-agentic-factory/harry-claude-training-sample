#!/usr/bin/env bash
# local-run.sh -- environnement `dev` LOCAL, sans Docker, de harry-claude-training-sample.
#
#   local-run.sh start <dossier du code>   arrête la version en place, lance celle de <dossier> (API + UI), attend la santé
#   local-run.sh stop                      arrête la version en place
#   local-run.sh status                    ce qui tourne, avec quel commit, et si c'est en bonne santé
#
# <dossier du code> = le worktree de la story (ex. .../_wt/harry-claude-training-sample/feat/TRAIN-1) ou le dépôt.
# Ports propres à l'environnement (ne gênent pas un lancement manuel sur 8000/5173) : API_PORT (8100), UI_PORT (5180).
# État (pids, logs, base SQLite de l'environnement, gardée d'un déploiement à l'autre) : DEPLOY_STATE_DIR,
# par défaut ~/.local/state/harry-claude-training-sample/dev (hors du code : survit aux worktrees jetables).
# Sortie : une ligne JSON sur stdout ({"ok": ..., ...}) ; code de retour 0 si ok, 1 sinon.
set -euo pipefail

HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE="${DEPLOY_STATE_DIR:-$HOME/.local/state/harry-claude-training-sample/dev}"   # hors du code : survit aux worktrees
API_PORT="${API_PORT:-8100}"
UI_PORT="${UI_PORT:-5180}"
PY="${SDLC_PYTHON:-python3}"
mkdir -p "$STATE"

is_windows() { [ "${OS:-}" = "Windows_NT" ]; }
win() { if command -v cygpath >/dev/null 2>&1; then cygpath -w "$1"; else printf '%s' "$1"; fi; }
json() {  # json key=value ... ; "true"/"false" become booleans
  "$PY" -c 'import json,sys; d=dict(a.split("=",1) for a in sys.argv[1:]); print(json.dumps({k: {"true": True, "false": False}.get(v, v) for k, v in d.items()}, ensure_ascii=False))' "$@"
}
fail() { json ok=false "note=$1" "logs=$(win "$STATE")"; exit 1; }

alive() {  # alive <pid>
  local pid=$1
  if is_windows; then tasklist //FI "PID eq $pid" //NH 2>/dev/null | grep -q " $pid "; else kill -0 "$pid" 2>/dev/null; fi
}

stop_one() {  # stop_one <name>
  local f="$STATE/$1.pid" pid
  [ -f "$f" ] || return 0
  pid="$(cat "$f")"
  if alive "$pid"; then
    if is_windows; then taskkill //PID "$pid" //T //F >/dev/null 2>&1 || true; else kill "$pid" 2>/dev/null || true; fi
  fi
  rm -f "$f"
}

port_busy() {  # port_busy <port>
  "$PY" - "$1" <<'EOF'
import socket, sys
s = socket.socket(); s.settimeout(0.5)
sys.exit(0 if s.connect_ex(("127.0.0.1", int(sys.argv[1]))) == 0 else 1)
EOF
}

wait_http() {  # wait_http <url> <seconds>
  "$PY" - "$1" "$2" <<'EOF'
import sys, time, urllib.request
url, deadline = sys.argv[1], time.time() + int(sys.argv[2])
while time.time() < deadline:
    try:
        with urllib.request.urlopen(url, timeout=2) as r:
            if r.status < 500:
                sys.exit(0)
    except Exception:
        time.sleep(1)
sys.exit(1)
EOF
}

launch() {  # launch <name> <workdir> <exe> <args...> : détaché, sortie dans <name>.log, pid dans <name>.pid
  local name=$1 dir=$2 exe=$3; shift 3
  local log="$STATE/$name.log"
  if is_windows; then
    local args="" a
    for a in "$@"; do args="$args,'${a//\'/\'\'}'"; done
    # PowerShell writes the pid itself and its own streams go to /dev/null: the launched process inherits
    # PowerShell's handles, so reading its stdout through a pipe would wait for the server to exit.
    powershell -NoProfile -Command "\$p = Start-Process -FilePath '$(win "$exe")' -ArgumentList @(${args#,}) \
      -WorkingDirectory '$(win "$dir")' -RedirectStandardOutput '$(win "$log")' \
      -RedirectStandardError '$(win "$log").err' -WindowStyle Hidden -PassThru; \
      [IO.File]::WriteAllText('$(win "$STATE/$name.pid")', [string]\$p.Id)" </dev/null >/dev/null 2>&1
  else
    (cd "$dir" && nohup "$exe" "$@" > "$log" 2>&1 & echo $! > "$STATE/$name.pid")
  fi
}

cmd_stop() { stop_one frontend; stop_one backend; }

cmd_start() {
  local code="${1:-}"
  [ -n "$code" ] && [ -d "$code/backend" ] && [ -d "$code/frontend" ] || fail "dossier du code invalide : '$code' (backend/ et frontend/ attendus)"
  code="$(cd "$code" && pwd)"
  local commit branch
  commit="$(git -C "$code" rev-parse HEAD 2>/dev/null)" || fail "'$code' n'est pas un dépôt git"
  branch="$(git -C "$code" rev-parse --abbrev-ref HEAD)"

  cmd_stop
  for p in "$API_PORT" "$UI_PORT"; do
    port_busy "$p" && fail "port $p occupé par un autre programme (pas par ce déploiement) : libère-le ou change API_PORT/UI_PORT"
  done

  # Dépendances : un worktree neuf n'a ni .venv ni node_modules (ignorés par git).
  local venv_py
  if is_windows; then venv_py="$code/backend/.venv/Scripts/python.exe"; else venv_py="$code/backend/.venv/bin/python"; fi
  if [ ! -x "$venv_py" ]; then
    "$PY" -m venv "$code/backend/.venv" >"$STATE/install.log" 2>&1 || fail "création du venv impossible (voir install.log)"
    "$venv_py" -m pip install -q -r "$code/backend/requirements.txt" >>"$STATE/install.log" 2>&1 || fail "pip install a échoué (voir install.log)"
  fi
  if [ ! -d "$code/frontend/node_modules" ]; then
    (cd "$code/frontend" && npm ci --no-audit --no-fund) >>"$STATE/install.log" 2>&1 || fail "npm ci a échoué (voir install.log)"
  fi
  local node; node="$(command -v node)" || fail "node introuvable dans le PATH"

  export TODO_DB_PATH; TODO_DB_PATH="$(win "$STATE/todo.db")"
  export VITE_API_URL="http://localhost:$API_PORT"
  launch backend "$code/backend" "$venv_py" -m uvicorn app.main:app --host 127.0.0.1 --port "$API_PORT"
  launch frontend "$code/frontend" "$node" "$(win "$code/frontend/node_modules/vite/bin/vite.js")" --port "$UI_PORT" --strictPort

  wait_http "http://127.0.0.1:$API_PORT/health" 60 || { cmd_stop; fail "API pas en bonne santé sur :$API_PORT après 60 s (voir backend.log)"; }
  wait_http "http://127.0.0.1:$UI_PORT/" 60 || { cmd_stop; fail "UI ne répond pas sur :$UI_PORT après 60 s (voir frontend.log)"; }

  json "code=$(win "$code")" "branch=$branch" "commit=$commit" > "$STATE/deployed.json"
  json ok=true "version=$commit" "branch=$branch" "api=http://localhost:$API_PORT" "ui=http://localhost:$UI_PORT" \
       "health=http://localhost:$API_PORT/health" "code=$(win "$code")" "logs=$(win "$STATE")"
}

cmd_status() {
  local b=false f=false h=false
  [ -f "$STATE/backend.pid" ] && alive "$(cat "$STATE/backend.pid")" && b=true
  [ -f "$STATE/frontend.pid" ] && alive "$(cat "$STATE/frontend.pid")" && f=true
  wait_http "http://127.0.0.1:$API_PORT/health" 2 && h=true
  local dep="{}"; [ -f "$STATE/deployed.json" ] && dep="$(cat "$STATE/deployed.json")"
  "$PY" -c 'import json,sys; d=json.loads(sys.argv[5]); print(json.dumps({"ok": sys.argv[1]=="true" and sys.argv[3]=="true", "backend": sys.argv[1]=="true", "frontend": sys.argv[2]=="true", "healthy": sys.argv[3]=="true", "api": sys.argv[4], **d}, ensure_ascii=False))' \
    "$b" "$f" "$h" "http://localhost:$API_PORT" "$dep"
  [ "$b" = true ] && [ "$h" = true ]
}

case "${1:-}" in
  start) shift; cmd_start "$@" ;;
  stop) cmd_stop; json ok=true note=arrêté ;;
  status) cmd_status ;;
  *) echo "usage: $0 start <dossier du code> | stop | status" >&2; exit 2 ;;
esac
