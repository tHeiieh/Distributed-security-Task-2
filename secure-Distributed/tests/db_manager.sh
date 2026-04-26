#!/usr/bin/env bash
# ============================================================
#  Secure Distributed System — Database Manager
#  Interactive CLI for audit logs & request state inspection
# ============================================================

# ── Connection ──────────────────────────────────────────────
DB_HOST="${DB_HOST:-localhost}"
DB_PORT="${DB_PORT:-5433}"
DB_USER="${DB_USER:-audituser}"
DB_PASS="${DB_PASS:-auditpass}"
DB_NAME="${DB_NAME:-auditdb}"
export PGPASSWORD="$DB_PASS"

PSQL="docker exec -i secure-distributed-db psql -U $DB_USER -d $DB_NAME"

# ── ANSI colours ─────────────────────────────────────────────
RESET="\033[0m"
BOLD="\033[1m"
DIM="\033[2m"

BLACK="\033[30m"
RED="\033[31m"
GREEN="\033[32m"
YELLOW="\033[33m"
BLUE="\033[34m"
MAGENTA="\033[35m"
CYAN="\033[36m"
WHITE="\033[37m"

BG_BLACK="\033[40m"
BG_BLUE="\033[44m"
BG_CYAN="\033[46m"
BG_DARK="\033[48;5;235m"
BG_HEADER="\033[48;5;17m"
BG_ROW="\033[48;5;236m"
BG_ALT="\033[48;5;233m"

OK="${GREEN}✔${RESET}"
WARN="${YELLOW}⚠${RESET}"
FAIL="${RED}✖${RESET}"
INFO="${CYAN}●${RESET}"
ARROW="${CYAN}▶${RESET}"

# ── Helpers ──────────────────────────────────────────────────
W=72   # total width of boxes

line_of() { printf '%*s' "$1" '' | tr ' ' "$2"; }
hline()   { echo -e "${DIM}$(line_of $W '─')${RESET}"; }
dline()   { echo -e "${DIM}$(line_of $W '═')${RESET}"; }

# Print a centered title inside a banner
banner() {
    local text="$1"
    local colour="${2:-$CYAN}"
    local pad=$(( (W - ${#text} - 2) / 2 ))
    echo
    echo -e "${colour}${BOLD}$(line_of $W '═')${RESET}"
    printf "${colour}${BOLD}║%*s%s%*s║${RESET}\n" $pad '' "$text" $((W - pad - ${#text} - 2)) ''
    echo -e "${colour}${BOLD}$(line_of $W '═')${RESET}"
}

# Pause and wait for Enter
pause() {
    echo
    echo -e "  ${DIM}Press ${WHITE}[Enter]${RESET}${DIM} to return to the menu…${RESET}"
    read -r
}

# Print a section header (inside a query output)
section() {
    echo
    echo -e "  ${BOLD}${CYAN}▌${RESET} ${BOLD}$1${RESET}"
    echo -e "  ${DIM}$(line_of $((W-4)) '─')${RESET}"
}

# ── Key-Value formatter ──────────────────────────────────────
# Reads psql output (header|value rows) and pretty-prints them
# Usage: $PSQL -c "..." | kv_format [label_width]
kv_format() {
    local lw="${1:-26}"
    local first=1
    while IFS='|' read -ra cols; do
        # Skip separator lines and empty lines
        [[ "${cols[0]}" =~ ^[-\ ]+$ ]] && continue
        [[ -z "${cols[*]// /}" ]] && continue

        if [[ $first -eq 1 ]]; then
            first=0
            # It's a header row — store the keys
            KEYS=("${cols[@]}")
            continue
        fi

        # It's a data row — print each key: value pair
        local idx=0
        for key in "${KEYS[@]}"; do
            key=$(echo "$key" | xargs)           # trim
            val=$(echo "${cols[$idx]}" | xargs)  # trim
            [[ -z "$key" ]] && { ((idx++)); continue; }

            # Colour the value based on content
            local vcol="$WHITE"
            case "$val" in
                success)   vcol="${GREEN}${BOLD}" ;;
                failure)   vcol="${RED}${BOLD}" ;;
                RECEIVED)  vcol="${CYAN}" ;;
                AUTHENTICATED) vcol="${BLUE}${BOLD}" ;;
                QUEUED)    vcol="${YELLOW}" ;;
                CONSUMED)  vcol="${MAGENTA}" ;;
                PROCESSED) vcol="${GREEN}${BOLD}" ;;
                FAILED)    vcol="${RED}${BOLD}" ;;
                api1)      vcol="${CYAN}" ;;
                api2)      vcol="${BLUE}" ;;
                api3)      vcol="${MAGENTA}" ;;
                worker*)   vcol="${YELLOW}" ;;
            esac

            printf "  ${DIM}%-${lw}s${RESET}  ${vcol}%s${RESET}\n" "${key}:" "$val"
            ((idx++))
        done
        hline
    done
}

# ── Row-block formatter ──────────────────────────────────────
# Prints each SQL row as a labelled block (like \x in psql)
row_blocks() {
    local lw="${1:-28}"
    $PSQL --no-align -t -F'|' -c "$2" 2>/dev/null | \
    awk -v lw="$lw" -v RST="\033[0m" -v DIM="\033[2m" -v CYAN="\033[36m" -v BOLD="\033[1m" \
        -v GREEN="\033[32m" -v RED="\033[31m" -v YELLOW="\033[33m" \
        -v BLUE="\033[34m" -v MAGENTA="\033[35m" -v WHITE="\033[37m" \
    'BEGIN{FS="|"}
    NR==1 {
        n=split($0,headers,"|")
        for(i=1;i<=n;i++) gsub(/^ +| +$/,"",headers[i])
        next
    }
    /^$/{next}
    {
        print "  " DIM "─────────────────────────────────────────────────────────────────────" RST
        for(i=1;i<=NF;i++){
            val=$i; gsub(/^ +| +$/,"",val)
            key=headers[i]; gsub(/^ +| +$/,"",key)
            vcol=WHITE
            if(val=="success")      vcol=GREEN BOLD
            if(val=="failure")      vcol=RED BOLD
            if(val=="RECEIVED")     vcol=CYAN
            if(val=="AUTHENTICATED") vcol=BLUE BOLD
            if(val=="QUEUED")       vcol=YELLOW
            if(val=="CONSUMED")     vcol=MAGENTA
            if(val=="PROCESSED")    vcol=GREEN BOLD
            if(val=="FAILED")       vcol=RED BOLD
            if(val=="api1")         vcol=CYAN
            if(val=="api2")         vcol=BLUE
            if(val=="api3")         vcol=MAGENTA
            printf "  " DIM "%-" lw "s" RST "  " vcol "%s" RST "\n", key":", val
        }
    }
    END{print "  " DIM "─────────────────────────────────────────────────────────────────────" RST}'
}

# ── Single-value display ─────────────────────────────────────
stat_box() {
    # stat_box "Label" "value" [colour]
    local label="$1" val="$2" col="${3:-$CYAN}"
    printf "  ${DIM}%-30s${RESET}  ${col}${BOLD}%s${RESET}\n" "$label" "$val"
}

# ── DB connectivity check ────────────────────────────────────
check_db() {
    if ! $PSQL -c "SELECT 1" &>/dev/null; then
        echo
        echo -e "  ${FAIL} ${RED}${BOLD}Cannot connect to PostgreSQL${RESET}"
        echo -e "  ${DIM}Host: $DB_HOST  Port: $DB_PORT  User: $DB_USER  DB: $DB_NAME${RESET}"
        echo
        echo -e "  Make sure the Docker stack is running:"
        echo -e "  ${CYAN}  docker-compose up -d${RESET}"
        echo
        exit 1
    fi
}

# ════════════════════════════════════════════════════════════
#  MENU ACTIONS
# ════════════════════════════════════════════════════════════

# ── 1. System Summary / Dashboard ───────────────────────────
action_summary() {
    banner "  SYSTEM DASHBOARD  " "$CYAN"
    section "Database Overview"

    local total_logs total_states total_requests success_rate failed_req
    total_logs=$($PSQL -tAc "SELECT COUNT(*) FROM audit_logs" 2>/dev/null)
    total_states=$($PSQL -tAc "SELECT COUNT(*) FROM request_states" 2>/dev/null)
    total_requests=$($PSQL -tAc "SELECT COUNT(DISTINCT request_id) FROM audit_logs" 2>/dev/null)
    success_rate=$($PSQL -tAc "SELECT ROUND(100.0*SUM(CASE WHEN status='success' THEN 1 ELSE 0 END)/NULLIF(COUNT(*),0),1)||'%' FROM audit_logs" 2>/dev/null)
    failed_req=$($PSQL -tAc "SELECT COUNT(DISTINCT request_id) FROM request_states WHERE state='FAILED'" 2>/dev/null)
    processed=$($PSQL -tAc "SELECT COUNT(DISTINCT request_id) FROM request_states WHERE state='PROCESSED'" 2>/dev/null)

    stat_box "Total audit log entries"   "${total_logs:-0}"     "$WHITE"
    stat_box "Total state transitions"   "${total_states:-0}"   "$WHITE"
    stat_box "Unique requests tracked"   "${total_requests:-0}" "$CYAN"
    stat_box "Successfully processed"    "${processed:-0}"      "$GREEN"
    stat_box "Failed requests"           "${failed_req:-0}"     "$RED"
    stat_box "Overall success rate"      "${success_rate:-N/A}" "$YELLOW"

    section "Load Balancing Distribution"
    $PSQL -tAF'|' -c \
        "SELECT service_name, COUNT(DISTINCT request_id) AS requests,
                ROUND(100.0*COUNT(DISTINCT request_id)/NULLIF((SELECT COUNT(DISTINCT request_id) FROM audit_logs WHERE service_name LIKE 'api%'),0),1)||'%' AS share
         FROM audit_logs WHERE service_name LIKE 'api%'
         GROUP BY service_name ORDER BY service_name" 2>/dev/null | \
    while IFS='|' read -r svc reqs share; do
        svc=$(echo "$svc" | xargs); reqs=$(echo "$reqs" | xargs); share=$(echo "$share" | xargs)
        local bar_len=$(( ${share/\%*/} * 30 / 100 ))
        local bar; bar=$(printf '█%.0s' $(seq 1 $bar_len 2>/dev/null) 2>/dev/null || printf '█')
        local col="$CYAN"
        [[ "$svc" == "api2" ]] && col="$BLUE"
        [[ "$svc" == "api3" ]] && col="$MAGENTA"
        printf "  ${col}${BOLD}%-8s${RESET}  ${DIM}%3s reqs${RESET}  ${col}%-30s${RESET}  ${DIM}%s${RESET}\n" \
            "$svc" "$reqs" "$bar" "$share"
    done

    section "State Pipeline Health"
    $PSQL -tAF'|' -c \
        "SELECT state,
                COUNT(DISTINCT request_id) AS count,
                MIN(timestamp)::text AS earliest,
                MAX(timestamp)::text AS latest
         FROM request_states
         GROUP BY state
         ORDER BY ARRAY_POSITION(ARRAY['RECEIVED','AUTHENTICATED','QUEUED','CONSUMED','PROCESSED','FAILED'],state)" 2>/dev/null | \
    while IFS='|' read -r state cnt earliest latest; do
        state=$(echo "$state" | xargs); cnt=$(echo "$cnt" | xargs)
        local scol="$WHITE"
        case "$state" in
            RECEIVED)      scol="$CYAN"        ;;
            AUTHENTICATED) scol="${BLUE}${BOLD}" ;;
            QUEUED)        scol="$YELLOW"      ;;
            CONSUMED)      scol="$MAGENTA"     ;;
            PROCESSED)     scol="${GREEN}${BOLD}" ;;
            FAILED)        scol="${RED}${BOLD}"  ;;
        esac
        printf "  ${scol}%-16s${RESET}  ${WHITE}%4s entries${RESET}\n" "$state" "$cnt"
    done

    section "Activity — Last 24 Hours"
    local last24=$($PSQL -tAc "SELECT COUNT(*) FROM audit_logs WHERE timestamp > NOW() - INTERVAL '24 hours'" 2>/dev/null)
    local last1h=$($PSQL -tAc "SELECT COUNT(*) FROM audit_logs WHERE timestamp > NOW() - INTERVAL '1 hour'" 2>/dev/null)
    stat_box "Events in last hour"     "${last1h:-0}"   "$CYAN"
    stat_box "Events in last 24 hours" "${last24:-0}"   "$WHITE"
}

# ── 2. Recent Audit Logs ─────────────────────────────────────
action_audit_logs() {
    banner "  RECENT AUDIT LOGS  " "$BLUE"
    echo -e "  ${DIM}Showing last 20 audit entries, newest first${RESET}"
    section "Audit Log Entries"
    row_blocks 22 \
        "SELECT to_char(timestamp AT TIME ZONE 'UTC','YYYY-MM-DD HH24:MI:SS') AS timestamp,
                service_name,
                LEFT(request_id,8)||'…' AS request_id,
                action,
                status,
                source,
                LEFT(details,50) AS details
         FROM audit_logs
         ORDER BY timestamp DESC
         LIMIT 20"
}

# ── 3. Full Request Timeline ─────────────────────────────────
action_request_timeline() {
    banner "  REQUEST TIMELINE (by ID)  " "$MAGENTA"
    echo
    echo -e "  ${ARROW} Enter a Request ID (or part of it, min 4 chars):"
    printf "  ${CYAN}▶ ${RESET}"
    read -r rid

    if [[ ${#rid} -lt 4 ]]; then
        echo -e "\n  ${WARN} Need at least 4 characters."
        pause; return
    fi

    local full_id
    full_id=$($PSQL -tAc \
        "SELECT request_id FROM audit_logs WHERE request_id ILIKE '%${rid}%' LIMIT 1" 2>/dev/null)

    if [[ -z "$full_id" ]]; then
        echo -e "\n  ${FAIL} No request found matching '${rid}'."
        pause; return
    fi

    section "Audit Trail — ${full_id}"
    row_blocks 22 \
        "SELECT to_char(timestamp AT TIME ZONE 'UTC','HH24:MI:SS.MS') AS time,
                service_name,
                action,
                status,
                source,
                details
         FROM audit_logs
         WHERE request_id='$full_id'
         ORDER BY timestamp ASC"

    section "State Machine — ${full_id}"
    local prev_ts=""
    $PSQL -tAF'|' -c \
        "SELECT state,
                to_char(timestamp AT TIME ZONE 'UTC','HH24:MI:SS.MS') AS time,
                service_name,
                details
         FROM request_states
         WHERE request_id='$full_id'
         ORDER BY timestamp ASC" 2>/dev/null | \
    while IFS='|' read -r state ts svc det; do
        state=$(echo "$state"|xargs); ts=$(echo "$ts"|xargs)
        svc=$(echo "$svc"|xargs); det=$(echo "$det"|xargs)
        local arrow="──►"
        local scol="$WHITE"
        case "$state" in
            RECEIVED)      scol="$CYAN"           ;;
            AUTHENTICATED) scol="${BLUE}${BOLD}"  ;;
            QUEUED)        scol="${YELLOW}"        ;;
            CONSUMED)      scol="${MAGENTA}"       ;;
            PROCESSED)     scol="${GREEN}${BOLD}"  ;;
            FAILED)        scol="${RED}${BOLD}"    ;;
        esac
        printf "  ${DIM}[%s]${RESET}  ${scol}${BOLD}%-16s${RESET}  ${DIM}via %-10s${RESET}  %s\n" \
            "$ts" "$state" "$svc" "$det"
    done
}

# ── 4. All Request States ────────────────────────────────────
action_all_states() {
    banner "  ALL REQUEST STATES  " "$YELLOW"
    echo -e "  ${DIM}One row per state transition, newest first (limit 30)${RESET}"
    section "State Transitions"
    row_blocks 22 \
        "SELECT to_char(rs.timestamp AT TIME ZONE 'UTC','YYYY-MM-DD HH24:MI:SS') AS timestamp,
                LEFT(rs.request_id,8)||'…' AS req_id,
                rs.state,
                rs.service_name,
                LEFT(rs.details,55) AS details
         FROM request_states rs
         ORDER BY rs.timestamp DESC
         LIMIT 30"
}

# ── 5. Failed Requests ───────────────────────────────────────
action_failed() {
    banner "  FAILED REQUESTS  " "$RED"
    local count
    count=$($PSQL -tAc \
        "SELECT COUNT(DISTINCT request_id) FROM request_states WHERE state='FAILED'" 2>/dev/null)
    echo -e "  ${FAIL}  ${RED}${BOLD}$count${RESET} failed request(s) found"
    section "Failed Request Details"
    row_blocks 24 \
        "SELECT to_char(rs.timestamp AT TIME ZONE 'UTC','YYYY-MM-DD HH24:MI:SS') AS failed_at,
                LEFT(rs.request_id,8)||'…' AS req_id,
                rs.service_name,
                rs.details AS reason,
                (SELECT action FROM audit_logs al WHERE al.request_id=rs.request_id AND al.status='failure' ORDER BY al.timestamp DESC LIMIT 1) AS failed_action
         FROM request_states rs
         WHERE rs.state='FAILED'
         ORDER BY rs.timestamp DESC"
}

# ── 6. Authentication Events ─────────────────────────────────
action_auth() {
    banner "  AUTHENTICATION EVENTS  " "$BLUE"
    section "Auth Successes vs Failures"

    local ok fail
    ok=$($PSQL -tAc \
        "SELECT COUNT(*) FROM audit_logs WHERE action='AUTHENTICATION' AND status='success'" 2>/dev/null)
    fail=$($PSQL -tAc \
        "SELECT COUNT(*) FROM audit_logs WHERE action='AUTHENTICATION' AND status='failure'" 2>/dev/null)

    stat_box "Successful authentications"  "${ok:-0}"   "$GREEN"
    stat_box "Failed authentications"      "${fail:-0}" "$RED"

    section "Recent Authentication Log"
    row_blocks 22 \
        "SELECT to_char(timestamp AT TIME ZONE 'UTC','YYYY-MM-DD HH24:MI:SS') AS timestamp,
                LEFT(request_id,8)||'…' AS req_id,
                service_name,
                status,
                details
         FROM audit_logs
         WHERE action='AUTHENTICATION'
         ORDER BY timestamp DESC
         LIMIT 15"
}

# ── 7. Load Balancing Report ─────────────────────────────────
action_load_balance() {
    banner "  LOAD BALANCING REPORT  " "$CYAN"
    section "Requests per API Instance"
    $PSQL -tAF'|' -c \
        "SELECT service_name,
                COUNT(DISTINCT request_id) AS unique_requests,
                SUM(CASE WHEN status='success' THEN 1 ELSE 0 END) AS success_events,
                SUM(CASE WHEN status='failure' THEN 1 ELSE 0 END) AS failure_events,
                ROUND(100.0*COUNT(DISTINCT request_id)/NULLIF((SELECT COUNT(DISTINCT request_id) FROM audit_logs WHERE service_name LIKE 'api%'),0),1)||'%' AS share
         FROM audit_logs
         WHERE service_name LIKE 'api%'
         GROUP BY service_name
         ORDER BY service_name" 2>/dev/null | \
    while IFS='|' read -r svc reqs ok fail share; do
        svc=$(echo "$svc"|xargs); reqs=$(echo "$reqs"|xargs)
        ok=$(echo "$ok"|xargs); fail=$(echo "$fail"|xargs); share=$(echo "$share"|xargs)
        local pct=${share/\%*/}
        local bar; bar=$(printf '█%.0s' $(seq 1 $(( pct * 35 / 100 )) 2>/dev/null || echo 1))
        local col="$CYAN"
        [[ "$svc" == "api2" ]] && col="$BLUE"
        [[ "$svc" == "api3" ]] && col="$MAGENTA"
        echo
        printf "  ${col}${BOLD}%s${RESET}\n" "$svc"
        printf "  ${DIM}%-22s${RESET}  ${WHITE}%s${RESET}\n" "Unique requests:"   "$reqs"
        printf "  ${DIM}%-22s${RESET}  ${GREEN}%s${RESET}\n" "Successful events:" "$ok"
        printf "  ${DIM}%-22s${RESET}  ${RED}%s${RESET}\n"   "Failed events:"     "$fail"
        printf "  ${DIM}%-22s${RESET}  ${col}%s${RESET}\n"   "Traffic share:"     "$share"
        printf "  ${col}%-35s${RESET}  ${DIM}%s${RESET}\n"   "$bar" "$share"
    done

    section "Last Request per Instance"
    row_blocks 20 \
        "SELECT service_name,
                to_char(MAX(timestamp) AT TIME ZONE 'UTC','YYYY-MM-DD HH24:MI:SS') AS last_seen,
                COUNT(DISTINCT request_id) AS total_requests
         FROM audit_logs
         WHERE service_name LIKE 'api%'
         GROUP BY service_name
         ORDER BY service_name"
}

# ── 8. RabbitMQ Queue Events ──────────────────────────────────
action_rabbitmq() {
    banner "  RABBITMQ / QUEUE EVENTS  " "$YELLOW"
    section "Queue Statistics"

    local queued consumed
    queued=$($PSQL -tAc \
        "SELECT COUNT(*) FROM audit_logs WHERE action='TASK_QUEUED' AND status='success'" 2>/dev/null)
    consumed=$($PSQL -tAc \
        "SELECT COUNT(*) FROM audit_logs WHERE action='MESSAGE_CONSUMED' AND status='success'" 2>/dev/null)

    stat_box "Tasks queued (API→RabbitMQ)"    "${queued:-0}"   "$YELLOW"
    stat_box "Tasks consumed (Worker)"        "${consumed:-0}" "$MAGENTA"

    section "Queued Events"
    row_blocks 22 \
        "SELECT to_char(timestamp AT TIME ZONE 'UTC','YYYY-MM-DD HH24:MI:SS') AS timestamp,
                LEFT(request_id,8)||'…' AS req_id,
                service_name AS queued_by,
                status,
                details
         FROM audit_logs
         WHERE action='TASK_QUEUED'
         ORDER BY timestamp DESC
         LIMIT 15"

    section "Consumed / Processed Events"
    row_blocks 22 \
        "SELECT to_char(timestamp AT TIME ZONE 'UTC','YYYY-MM-DD HH24:MI:SS') AS timestamp,
                LEFT(request_id,8)||'…' AS req_id,
                service_name AS worker,
                action,
                status,
                details
         FROM audit_logs
         WHERE action IN ('MESSAGE_CONSUMED','TASK_PROCESSED','SERVICE_VALIDATION')
         ORDER BY timestamp DESC
         LIMIT 15"
}

# ── 9. Search by partial Request ID ──────────────────────────
action_search() {
    banner "  SEARCH LOGS  " "$MAGENTA"
    echo
    echo -e "  ${ARROW} Search by: ${CYAN}[1]${RESET} Request ID   ${CYAN}[2]${RESET} Service name   ${CYAN}[3]${RESET} Action keyword"
    printf "  ${CYAN}▶ ${RESET}"
    read -r search_type

    local col val clause
    case "$search_type" in
        1)
            echo -e "  ${ARROW} Enter partial Request ID:"
            printf "  ${CYAN}▶ ${RESET}"; read -r val
            clause="request_id ILIKE '%${val}%'"
            ;;
        2)
            echo -e "  ${ARROW} Enter service name (e.g. api1, worker1):"
            printf "  ${CYAN}▶ ${RESET}"; read -r val
            clause="service_name ILIKE '%${val}%'"
            ;;
        3)
            echo -e "  ${ARROW} Enter action keyword (e.g. AUTH, QUEUE, PROCESS):"
            printf "  ${CYAN}▶ ${RESET}"; read -r val
            clause="action ILIKE '%${val}%'"
            ;;
        *)
            echo -e "\n  ${WARN} Invalid choice."
            pause; return
            ;;
    esac

    local count
    count=$($PSQL -tAc "SELECT COUNT(*) FROM audit_logs WHERE $clause" 2>/dev/null)
    echo -e "\n  ${INFO}  ${CYAN}$count${RESET} matching log entries"
    section "Search Results"
    row_blocks 22 \
        "SELECT to_char(timestamp AT TIME ZONE 'UTC','YYYY-MM-DD HH24:MI:SS') AS timestamp,
                LEFT(request_id,8)||'…' AS req_id,
                service_name,
                action,
                status,
                source,
                LEFT(details,50) AS details
         FROM audit_logs
         WHERE $clause
         ORDER BY timestamp DESC
         LIMIT 25"
}

# ── 10. State Pipeline Summary ────────────────────────────────
action_pipeline() {
    banner "  STATE PIPELINE SUMMARY  " "$GREEN"
    section "Requests at Each Pipeline Stage"

    local states=("RECEIVED" "AUTHENTICATED" "QUEUED" "CONSUMED" "PROCESSED" "FAILED")
    local cols=("$CYAN" "${BLUE}${BOLD}" "$YELLOW" "$MAGENTA" "${GREEN}${BOLD}" "${RED}${BOLD}")
    local total=$($PSQL -tAc "SELECT COUNT(DISTINCT request_id) FROM request_states" 2>/dev/null)

    local i=0
    for state in "${states[@]}"; do
        local cnt
        cnt=$($PSQL -tAc \
            "SELECT COUNT(DISTINCT request_id) FROM request_states WHERE state='$state'" 2>/dev/null)
        local col="${cols[$i]}"
        local pct=0
        [[ $total -gt 0 ]] && pct=$(( cnt * 100 / total ))
        local bar; bar=$(printf '▓%.0s' $(seq 1 $(( pct * 32 / 100 )) 2>/dev/null || echo 0))
        printf "  ${col}${BOLD}%-16s${RESET}  ${WHITE}%4s${RESET}  ${DIM}%-32s${RESET}  ${col}%3s%%${RESET}\n" \
            "$state" "$cnt" "$bar" "$pct"
        ((i++))
    done

    section "Average Time: RECEIVED → PROCESSED (seconds)"
    local avg_time
    avg_time=$($PSQL -tAc \
        "SELECT ROUND(AVG(EXTRACT(EPOCH FROM (p.timestamp - r.timestamp))),2)
         FROM request_states r
         JOIN request_states p ON r.request_id=p.request_id
         WHERE r.state='RECEIVED' AND p.state='PROCESSED'" 2>/dev/null)
    stat_box "Avg end-to-end time" "${avg_time:-N/A} sec" "$CYAN"

    section "Hourly Activity (last 12 hours)"
    $PSQL -tAF'|' -c \
        "SELECT to_char(date_trunc('hour',timestamp),'HH24:00') AS hour,
                COUNT(*) AS events
         FROM audit_logs
         WHERE timestamp > NOW() - INTERVAL '12 hours'
         GROUP BY date_trunc('hour',timestamp)
         ORDER BY 1" 2>/dev/null | \
    while IFS='|' read -r hour events; do
        hour=$(echo "$hour"|xargs); events=$(echo "$events"|xargs)
        local bar; bar=$(printf '█%.0s' $(seq 1 $(( events > 40 ? 40 : events )) 2>/dev/null || echo 0))
        printf "  ${DIM}%s${RESET}  ${CYAN}%-40s${RESET}  ${WHITE}%s${RESET}\n" "$hour" "$bar" "$events"
    done
}

# ── 11. Worker Performance ─────────────────────────────────────
action_worker() {
    banner "  WORKER PERFORMANCE  " "$MAGENTA"
    section "Worker Processing Statistics"
    row_blocks 24 \
        "SELECT service_name AS worker,
                COUNT(*) AS total_actions,
                SUM(CASE WHEN action='TASK_PROCESSED' AND status='success' THEN 1 ELSE 0 END) AS processed_ok,
                SUM(CASE WHEN status='failure' THEN 1 ELSE 0 END) AS failures,
                to_char(MIN(timestamp) AT TIME ZONE 'UTC','YYYY-MM-DD HH24:MI:SS') AS first_seen,
                to_char(MAX(timestamp) AT TIME ZONE 'UTC','YYYY-MM-DD HH24:MI:SS') AS last_seen
         FROM audit_logs
         WHERE service_name LIKE 'worker%'
         GROUP BY service_name"

    section "Recent Worker Log"
    row_blocks 22 \
        "SELECT to_char(timestamp AT TIME ZONE 'UTC','YYYY-MM-DD HH24:MI:SS') AS timestamp,
                LEFT(request_id,8)||'…' AS req_id,
                action,
                status,
                details
         FROM audit_logs
         WHERE service_name LIKE 'worker%'
         ORDER BY timestamp DESC
         LIMIT 15"
}

# ── 12. Export Logs to CSV ────────────────────────────────────
action_export() {
    banner "  EXPORT LOGS TO CSV  " "$YELLOW"
    local ts; ts=$(date +%Y%m%d_%H%M%S)
    local audit_file="audit_logs_${ts}.csv"
    local states_file="request_states_${ts}.csv"

    echo
    echo -e "  ${INFO}  Exporting audit_logs → ${CYAN}${audit_file}${RESET}"
    $PSQL -c "\COPY audit_logs TO '$(pwd)/${audit_file}' CSV HEADER" 2>/dev/null && \
        echo -e "  ${OK}  ${GREEN}Saved: ${audit_file}${RESET}" || \
        echo -e "  ${WARN}  ${YELLOW}Saving to /tmp/…${RESET}" && \
        $PSQL -tAc "\COPY audit_logs TO '/tmp/${audit_file}' CSV HEADER" 2>/dev/null && \
        echo -e "  ${OK}  ${GREEN}Saved: /tmp/${audit_file}${RESET}"

    echo -e "\n  ${INFO}  Exporting request_states → ${CYAN}${states_file}${RESET}"
    $PSQL -c "\COPY request_states TO '$(pwd)/${states_file}' CSV HEADER" 2>/dev/null && \
        echo -e "  ${OK}  ${GREEN}Saved: ${states_file}${RESET}" || \
        $PSQL -tAc "\COPY request_states TO '/tmp/${states_file}' CSV HEADER" 2>/dev/null && \
        echo -e "  ${OK}  ${GREEN}Saved: /tmp/${states_file}${RESET}"

    section "Row Counts"
    local al_count rs_count
    al_count=$($PSQL -tAc "SELECT COUNT(*) FROM audit_logs" 2>/dev/null)
    rs_count=$($PSQL -tAc "SELECT COUNT(*) FROM request_states" 2>/dev/null)
    stat_box "Audit log rows exported"    "${al_count:-0}" "$CYAN"
    stat_box "State transition rows exported" "${rs_count:-0}" "$CYAN"
}

# ── 13. DB Schema Info ─────────────────────────────────────────
action_schema() {
    banner "  DATABASE SCHEMA  " "$DIM$WHITE"
    section "Tables"
    row_blocks 22 \
        "SELECT table_name,
                (SELECT COUNT(*) FROM information_schema.columns c WHERE c.table_name=t.table_name) AS columns,
                (SELECT reltuples::bigint FROM pg_class WHERE relname=t.table_name) AS approx_rows
         FROM information_schema.tables t
         WHERE table_schema='public'
         ORDER BY table_name"

    section "Columns: audit_logs"
    row_blocks 22 \
        "SELECT column_name, data_type, character_maximum_length AS max_len,
                is_nullable AS nullable, column_default AS default_val
         FROM information_schema.columns
         WHERE table_name='audit_logs'
         ORDER BY ordinal_position"

    section "Columns: request_states"
    row_blocks 22 \
        "SELECT column_name, data_type, character_maximum_length AS max_len,
                is_nullable AS nullable, column_default AS default_val
         FROM information_schema.columns
         WHERE table_name='request_states'
         ORDER BY ordinal_position"

    section "Indexes"
    row_blocks 22 \
        "SELECT indexname, tablename, indexdef
         FROM pg_indexes
         WHERE schemaname='public'
         ORDER BY tablename, indexname"
}

# ── 14. Truncate Database ─────────────────────────────────────
action_truncate() {
    banner "  ⚠  TRUNCATE DATABASE  " "$RED"
    echo
    echo -e "  ${FAIL}  ${RED}${BOLD}WARNING: This will permanently delete ALL data.${RESET}"
    echo -e "  ${DIM}Tables affected: audit_logs, request_states${RESET}"
    echo

    local al_count rs_count
    al_count=$($PSQL -tAc "SELECT COUNT(*) FROM audit_logs" 2>/dev/null)
    rs_count=$($PSQL -tAc "SELECT COUNT(*) FROM request_states" 2>/dev/null)

    stat_box "Audit log rows to be deleted"  "${al_count:-0}" "$RED"
    stat_box "State rows to be deleted"      "${rs_count:-0}" "$RED"

    echo
    echo -e "  ${RED}Type ${BOLD}DELETE${RESET}${RED} to confirm, or anything else to cancel:${RESET}"
    printf "  ${RED}▶ ${RESET}"
    read -r confirm

    if [[ "$confirm" == "DELETE" ]]; then
        $PSQL -c "TRUNCATE TABLE audit_logs, request_states RESTART IDENTITY CASCADE" 2>/dev/null
        echo -e "\n  ${OK}  ${GREEN}${BOLD}Database truncated successfully.${RESET}"
        echo -e "  ${DIM}Both tables are now empty. Sequences reset.${RESET}"
    else
        echo -e "\n  ${INFO}  ${CYAN}Truncation cancelled. No data was deleted.${RESET}"
    fi
}

# ── 15. Live Tail (refresh every 3 s) ────────────────────────
action_live_tail() {
    banner "  LIVE AUDIT TAIL  " "$GREEN"
    echo -e "  ${DIM}Refreshing every 3 seconds — press ${WHITE}Ctrl+C${RESET}${DIM} to stop${RESET}"
    echo

    while true; do
        clear
        banner "  LIVE AUDIT TAIL  " "$GREEN"
        echo -e "  ${DIM}$(date)   — Ctrl+C to stop${RESET}"
        section "Latest 10 Events"
        $PSQL --no-align -t -F'|' -c \
            "SELECT to_char(timestamp AT TIME ZONE 'UTC','HH24:MI:SS') AS time,
                    service_name,
                    LEFT(request_id,8) AS req_id,
                    action,
                    status,
                    LEFT(details,40) AS details
             FROM audit_logs
             ORDER BY timestamp DESC
             LIMIT 10" 2>/dev/null | \
        while IFS='|' read -r time svc rid action status det; do
            time=$(echo "$time"|xargs); svc=$(echo "$svc"|xargs)
            rid=$(echo "$rid"|xargs); action=$(echo "$action"|xargs)
            status=$(echo "$status"|xargs); det=$(echo "$det"|xargs)
            local scol="$WHITE"; local stxt="$status"
            [[ "$status" == "success" ]] && scol="${GREEN}${BOLD}"
            [[ "$status" == "failure" ]] && scol="${RED}${BOLD}"
            printf "  ${DIM}[%s]${RESET}  ${CYAN}%-8s${RESET}  ${DIM}%s…${RESET}  %-24s  ${scol}%-8s${RESET}  ${DIM}%s${RESET}\n" \
                "$time" "$svc" "$rid" "$action" "$status" "$det"
        done
        sleep 3
    done
}

# ════════════════════════════════════════════════════════════
#  MAIN MENU
# ════════════════════════════════════════════════════════════

show_menu() {
    clear
    echo -e "${CYAN}${BOLD}"
    echo "  ╔══════════════════════════════════════════════════════════════════════╗"
    echo "  ║                                                                      ║"
    echo "  ║     Secure Distributed System — Database Manager                    ║"
    echo "  ║     $(date '+%Y-%m-%d %H:%M:%S')   │   $DB_HOST:$DB_PORT/$DB_NAME             ║"
    echo "  ║                                                                      ║"
    echo "  ╚══════════════════════════════════════════════════════════════════════╝"
    echo -e "${RESET}"

    echo -e "  ${BOLD}${WHITE}OVERVIEW${RESET}"
    echo -e "  ${CYAN} 1${RESET}  ${WHITE}System Dashboard${RESET}                ${DIM}counts, rates, distribution${RESET}"
    echo -e "  ${CYAN} 2${RESET}  ${WHITE}State Pipeline Summary${RESET}           ${DIM}funnel view, avg time, hourly chart${RESET}"
    echo
    echo -e "  ${BOLD}${WHITE}LOGS & REQUESTS${RESET}"
    echo -e "  ${CYAN} 3${RESET}  ${WHITE}Recent Audit Logs${RESET}                ${DIM}last 20 log entries${RESET}"
    echo -e "  ${CYAN} 4${RESET}  ${WHITE}All Request States${RESET}               ${DIM}state transitions, newest first${RESET}"
    echo -e "  ${CYAN} 5${RESET}  ${WHITE}Request Timeline (by ID)${RESET}         ${DIM}full journey of one request${RESET}"
    echo -e "  ${CYAN} 6${RESET}  ${WHITE}Search Logs${RESET}                      ${DIM}by request ID / service / action${RESET}"
    echo
    echo -e "  ${BOLD}${WHITE}SECURITY & SERVICES${RESET}"
    echo -e "  ${CYAN} 7${RESET}  ${WHITE}Authentication Events${RESET}            ${DIM}JWT success / failure log${RESET}"
    echo -e "  ${CYAN} 8${RESET}  ${WHITE}Failed Requests${RESET}                  ${DIM}all requests in FAILED state${RESET}"
    echo -e "  ${CYAN} 9${RESET}  ${WHITE}Load Balancing Report${RESET}            ${DIM}traffic share per API instance${RESET}"
    echo -e "  ${CYAN}10${RESET}  ${WHITE}RabbitMQ / Queue Events${RESET}          ${DIM}queued, consumed, processed${RESET}"
    echo -e "  ${CYAN}11${RESET}  ${WHITE}Worker Performance${RESET}               ${DIM}worker stats and recent output${RESET}"
    echo
    echo -e "  ${BOLD}${WHITE}TOOLS${RESET}"
    echo -e "  ${CYAN}12${RESET}  ${WHITE}Live Tail${RESET}                        ${DIM}auto-refresh last events every 3s${RESET}"
    echo -e "  ${CYAN}13${RESET}  ${WHITE}DB Schema Info${RESET}                   ${DIM}tables, columns, indexes${RESET}"
    echo -e "  ${CYAN}14${RESET}  ${WHITE}Export Logs to CSV${RESET}               ${DIM}saves audit_logs + request_states${RESET}"
    echo
    echo -e "  ${RED}${BOLD}15${RESET}  ${RED}Truncate Database${RESET}                ${DIM}⚠ delete all data permanently${RESET}"
    echo
    echo -e "   ${DIM}0   Exit${RESET}"
    echo
    dline
    printf "  ${CYAN}${BOLD}Choice [0-15]: ${RESET}"
}

# ════════════════════════════════════════════════════════════
#  ENTRY POINT
# ════════════════════════════════════════════════════════════

check_db

while true; do
    show_menu
    read -r choice
    echo

    case "$choice" in
        1)  action_summary        ; pause ;;
        2)  action_pipeline       ; pause ;;
        3)  action_audit_logs     ; pause ;;
        4)  action_all_states     ; pause ;;
        5)  action_request_timeline; pause ;;
        6)  action_search         ; pause ;;
        7)  action_auth           ; pause ;;
        8)  action_failed         ; pause ;;
        9)  action_load_balance   ; pause ;;
        10) action_rabbitmq       ; pause ;;
        11) action_worker         ; pause ;;
        12) action_live_tail      ;;
        13) action_schema         ; pause ;;
        14) action_export         ; pause ;;
        15) action_truncate       ; pause ;;
        0)
            echo -e "  ${DIM}Goodbye.${RESET}"
            echo
            break
            ;;
        *)
            echo -e "  ${WARN}  Invalid choice. Press Enter to retry."
            read -r
            ;;
    esac
done
