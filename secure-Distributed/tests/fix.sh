#!/usr/bin/env bash
# fix.sh — patches db_manager.sh automatically
# Run from the project root: bash ./tests/fix.sh

SCRIPT="./tests/db_manager.sh"

if [[ ! -f "$SCRIPT" ]]; then
    echo "ERROR: $SCRIPT not found. Run this from the project root."
    exit 1
fi

echo "Patching $SCRIPT ..."

python3 - <<'PYEOF'
import re, sys

path = "./tests/db_manager.sh"

with open(path, "r", encoding="utf-8") as f:
    src = f.read()

original = src

# ── Fix 1 ────────────────────────────────────────────────────────────────
# Load-balance bar chart: percentage like "35.9" crashes bash $(( )).
# Strip the decimal before doing arithmetic.
# Old:
#   local pct=${share/\%*/}
#   local bar; bar=$(printf '█%.0s' $(seq 1 $(( pct * 35 / 100 )) ...))
# New:
#   local pct=${share%%.*}
#   local bar; bar=$(printf '█%.0s' $(seq 1 $(( pct * 35 / 100 )) ...))
src = src.replace(
    r"local pct=${share/\%*/}",
    r"local pct=${share%%.*}"
)

# ── Fix 2 ────────────────────────────────────────────────────────────────
# Pipeline summary bar chart: same decimal issue with pct variable.
# Old:   [[ $total -gt 0 ]] && pct=$(( cnt * 100 / total ))
# The result of that is already an integer, but guard it anyway.
# Also the bar uses $(( pct * 32 / 100 )) which is fine IF pct is integer.
# The real bug was in action_pipeline where pct comes from shell arithmetic
# (already integer), so no change needed there.
# But fix the share%%  stripping in action_pipeline too if present:
src = src.replace(
    r"local pct_int=${share/\.*%*/}",
    r"local pct_int=${share%%.*}"
)
src = src.replace(
    r"pct_int=${pct_int/\%*/}",
    r"pct_int=${pct_int%%.*}"
)

# ── Fix 3 ────────────────────────────────────────────────────────────────
# "Last Request per Instance" section in action_load_balance uses row_blocks
# which reads column headers from the FIRST pipe-separated row, then pairs
# them with values. The query returns 3 columns but row_blocks was receiving
# them out of order because psql --no-align emits them differently when
# called via docker exec.  Replace that block's query call with a clean
# kv-style print loop instead.
old_last = '''\
    section "Last Request per Instance"
    row_blocks 20 \\
        "SELECT service_name,
                to_char(MAX(timestamp) AT TIME ZONE 'UTC','YYYY-MM-DD HH24:MI:SS') AS last_seen,
                COUNT(DISTINCT request_id) AS total_requests
         FROM audit_logs
         WHERE service_name LIKE 'api%'
         GROUP BY service_name
         ORDER BY service_name"'''

new_last = '''\
    section "Last Request per Instance"
    $PSQL --no-align -t -F'|' -c \\
        "SELECT service_name,
                to_char(MAX(timestamp) AT TIME ZONE 'UTC','YYYY-MM-DD HH24:MI:SS') AS last_seen,
                COUNT(DISTINCT request_id) AS total_requests
         FROM audit_logs
         WHERE service_name LIKE 'api%'
         GROUP BY service_name
         ORDER BY service_name" 2>/dev/null | \\
    while IFS='|' read -r svc last total; do
        svc=$(echo "$svc"|xargs); last=$(echo "$last"|xargs); total=$(echo "$total"|xargs)
        local col="$CYAN"
        [[ "$svc" == "api2" ]] && col="$BLUE"
        [[ "$svc" == "api3" ]] && col="$MAGENTA"
        printf "  ${col}${BOLD}%-8s${RESET}  ${DIM}last seen:${RESET} ${WHITE}%-22s${RESET}  ${DIM}total requests:${RESET} ${WHITE}%s${RESET}\\n" \\
            "$svc" "$last" "$total"
    done'''

if old_last in src:
    src = src.replace(old_last, new_last)
else:
    # Fuzzy match — find and replace just the row_blocks call in that section
    src = re.sub(
        r'(section "Last Request per Instance"\n\s*)row_blocks 20 \\\n.*?ORDER BY service_name"',
        new_last,
        src,
        flags=re.DOTALL
    )

# ── Fix 4 ────────────────────────────────────────────────────────────────
# In action_pipeline the bar uses seq which fails when the count is 0.
# Guard it: $(( pct * 32 / 100 )) can be 0, and seq 1 0 emits nothing
# which is fine, but printf '█%.0s' with empty list prints nothing — OK.
# Actual crash was pct coming from shell $(( ... )) so already an int — fine.
# Nothing to patch here.

# ── Report ───────────────────────────────────────────────────────────────
if src == original:
    print("WARNING: No changes made — patterns may have already been fixed.")
else:
    with open(path, "w", encoding="utf-8") as f:
        f.write(src)
    print("Done — db_manager.sh patched successfully.")

PYEOF

echo ""
echo "Run your script again:"
echo "  ./tests/db_manager.sh"