#!/usr/bin/env bash
# Stop everything started by serve-all.sh.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PIDS="$ROOT/bench/.pids"
[[ -f "$PIDS" ]] || { echo "no bench/.pids file"; exit 0; }
while read -r name pid; do
  [[ -n "${pid:-}" ]] || continue
  # Kill the process group so worker children die too.
  kill "$pid" 2>/dev/null && echo "stopped $name ($pid)" || echo "$name ($pid) not running"
  pkill -P "$pid" 2>/dev/null
done < "$PIDS"
: > "$PIDS"
