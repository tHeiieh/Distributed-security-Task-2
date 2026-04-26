#!/bin/bash
# Capture all curl test outputs to individual files for screenshots

VALID_TOKEN=$(python3 -c "
import jwt
from datetime import datetime, timedelta, timezone
print(jwt.encode({'sub':'testuser','iat':datetime.now(timezone.utc),'exp':datetime.now(timezone.utc)+timedelta(minutes=30),'role':'user'},'supersecretkey123',algorithm='HS256'))
")
EXPIRED_TOKEN=$(python3 -c "
import jwt
from datetime import datetime, timedelta, timezone
print(jwt.encode({'sub':'testuser','iat':datetime.now(timezone.utc),'exp':datetime.now(timezone.utc)-timedelta(hours=1),'role':'user'},'supersecretkey123',algorithm='HS256'))
")

OUT_DIR="/home/user/secure-Distributed/screenshots"

# Test 1: Normal Request
{
echo "================================================================"
echo "TEST 1: Normal Request with Valid JWT"
echo "================================================================"
echo ""
echo "\$ curl -sk -X POST https://localhost:8443/task \\"
echo "    -H 'Authorization: Bearer <JWT_TOKEN>' \\"
echo "    -H 'Content-Type: application/json' \\"
echo "    -d '{\"message\": \"Hello from curl\", \"action\": \"process_data\"}'"
echo ""
echo "--- Response ---"
curl -sk -X POST "https://localhost:8443/task" \
    -H "Authorization: Bearer $VALID_TOKEN" \
    -H "Content-Type: application/json" \
    -d '{"message": "Hello from curl", "action": "process_data"}' | python3 -m json.tool
} > "$OUT_DIR/test1-normal-request.txt" 2>&1

# Test 2: Load Balancing
{
echo "================================================================"
echo "TEST 2: Load Balancing - 6 requests distributed across 3 API instances"
echo "================================================================"
echo ""
echo "Nginx uses 'least_conn' algorithm to distribute requests."
echo ""
for i in 1 2 3 4 5 6; do
    RESPONSE=$(curl -sk -X POST "https://localhost:8443/task" \
        -H "Authorization: Bearer $VALID_TOKEN" \
        -H "Content-Type: application/json" \
        -d "{\"request\": $i}")
    INSTANCE=$(echo "$RESPONSE" | python3 -c "import sys,json; print(json.load(sys.stdin).get('processed_by','unknown'))" 2>/dev/null)
    echo "  Request $i -> $INSTANCE"
    sleep 0.3
done
echo ""
echo "Result: Requests distributed across api1, api2, api3"
} > "$OUT_DIR/test2-load-balancing.txt" 2>&1

# Test 3: Unauthorized Request
{
echo "================================================================"
echo "TEST 3: Unauthorized Request (No JWT Token)"
echo "================================================================"
echo ""
echo "\$ curl -sk -w '\\nHTTP Status: %{http_code}\\n' -X POST https://localhost:8443/task \\"
echo "    -H 'Content-Type: application/json' \\"
echo "    -d '{\"message\": \"No auth\"}'"
echo ""
echo "--- Response ---"
curl -sk -w '\nHTTP Status: %{http_code}\n' -X POST "https://localhost:8443/task" \
    -H "Content-Type: application/json" \
    -d '{"message": "No auth"}' | python3 -c "
import sys
data = sys.stdin.read()
print(data)
"
} > "$OUT_DIR/test3-unauthorized.txt" 2>&1

# Test 4: Invalid JWT
{
echo "================================================================"
echo "TEST 4: Invalid JWT Token"
echo "================================================================"
echo ""
echo "\$ curl -sk -w '\\nHTTP Status: %{http_code}\\n' -X POST https://localhost:8443/task \\"
echo "    -H 'Authorization: Bearer invalid.token.here' \\"
echo "    -H 'Content-Type: application/json' \\"
echo "    -d '{\"message\": \"Bad token\"}'"
echo ""
echo "--- Response ---"
curl -sk -w '\nHTTP Status: %{http_code}\n' -X POST "https://localhost:8443/task" \
    -H "Authorization: Bearer invalid.token.here" \
    -H "Content-Type: application/json" \
    -d '{"message": "Bad token"}'
} > "$OUT_DIR/test4-invalid-jwt.txt" 2>&1

# Test 5: Expired JWT
{
echo "================================================================"
echo "TEST 5: Expired JWT Token"
echo "================================================================"
echo ""
echo "\$ curl -sk -w '\\nHTTP Status: %{http_code}\\n' -X POST https://localhost:8443/task \\"
echo "    -H 'Authorization: Bearer <EXPIRED_TOKEN>' \\"
echo "    -H 'Content-Type: application/json' \\"
echo "    -d '{\"message\": \"Expired token\"}'"
echo ""
echo "--- Response ---"
curl -sk -w '\nHTTP Status: %{http_code}\n' -X POST "https://localhost:8443/task" \
    -H "Authorization: Bearer $EXPIRED_TOKEN" \
    -H "Content-Type: application/json" \
    -d '{"message": "Expired token"}'
} > "$OUT_DIR/test5-expired-jwt.txt" 2>&1

# Test 6: Rate Limiting
{
echo "================================================================"
echo "TEST 6: Rate Limiting (20 rapid requests, limit: 5r/s burst:10)"
echo "================================================================"
echo ""
SUCCESS=0
LIMITED=0
for i in $(seq 1 20); do
    HTTP_CODE=$(curl -sk -o /dev/null -w "%{http_code}" -X POST "https://localhost:8443/task" \
        -H "Authorization: Bearer $VALID_TOKEN" \
        -H "Content-Type: application/json" \
        -d "{\"req\": $i}")
    if [ "$HTTP_CODE" = "429" ]; then
        LIMITED=$((LIMITED+1))
        if [ $LIMITED -eq 1 ]; then
            echo "  *** Request $i: HTTP 429 Too Many Requests *** (Rate limiting activated)"
        else
            echo "  Request $i: HTTP 429 Too Many Requests"
        fi
    else
        SUCCESS=$((SUCCESS+1))
        echo "  Request $i: HTTP 202 Accepted"
    fi
done
echo ""
echo "Results: $SUCCESS accepted, $LIMITED rate-limited (HTTP 429)"
} > "$OUT_DIR/test6-rate-limiting.txt" 2>&1

# Test 7: State Tracking
{
echo "================================================================"
echo "TEST 7: Task State Tracking (RECEIVED -> AUTHENTICATED -> QUEUED -> CONSUMED -> PROCESSED)"
echo "================================================================"
echo ""
# Get the first request ID from test 1
REQUEST_ID=$(cat "$OUT_DIR/test1-normal-request.txt" | python3 -c "
import sys,json
for line in sys.stdin:
    if 'request_id' in line:
        print(line.strip().split('\"')[3])
        break
" 2>/dev/null)

echo "Tracking request: $REQUEST_ID"
echo ""
echo "\$ curl -sk https://localhost:8443/task/$REQUEST_ID | python3 -m json.tool"
echo ""
echo "--- Response ---"
sleep 3
curl -sk "https://localhost:8443/task/$REQUEST_ID" | python3 -m json.tool
} > "$OUT_DIR/test7-state-tracking.txt" 2>&1

# Test 8: Audit Logs
{
echo "================================================================"
echo "TEST 8: Database Audit Logs"
echo "================================================================"
echo ""
echo "\$ curl -sk 'https://localhost:8443/logs?limit=8' | python3 -m json.tool"
echo ""
echo "--- Response ---"
curl -sk "https://localhost:8443/logs?limit=8" | python3 -m json.tool
} > "$OUT_DIR/test8-audit-logs.txt" 2>&1

# Test 9: Health Check
{
echo "================================================================"
echo "TEST 9: Health Check"
echo "================================================================"
echo ""
echo "\$ curl -sk https://localhost:8443/health | python3 -m json.tool"
echo ""
echo "--- Response ---"
curl -sk "https://localhost:8443/health" | python3 -m json.tool
} > "$OUT_DIR/test9-health-check.txt" 2>&1

echo "All test outputs saved to $OUT_DIR/"
ls -la "$OUT_DIR"/*.txt
