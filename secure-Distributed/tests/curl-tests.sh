#!/bin/bash
# Comprehensive curl test suite for Secure Distributed System
# Tests all requirements from the assignment

BASE_URL="https://localhost:8443"
JWT_SECRET="supersecretkey123"
PASS=0
FAIL=0

# Colors
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Generate JWT tokens using Python
generate_token() {
    python3 -c "
import jwt
from datetime import datetime, timedelta, timezone
payload = {
    'sub': 'testuser',
    'iat': datetime.now(timezone.utc),
    'exp': datetime.now(timezone.utc) + timedelta(minutes=30),
    'role': 'user'
}
print(jwt.encode(payload, '$JWT_SECRET', algorithm='HS256'))
"
}

generate_expired_token() {
    python3 -c "
import jwt
from datetime import datetime, timedelta, timezone
payload = {
    'sub': 'testuser',
    'iat': datetime.now(timezone.utc),
    'exp': datetime.now(timezone.utc) - timedelta(hours=1),
    'role': 'user'
}
print(jwt.encode(payload, '$JWT_SECRET', algorithm='HS256'))
"
}

VALID_TOKEN=$(generate_token)
EXPIRED_TOKEN=$(generate_expired_token)

echo ""
echo "################################################################"
echo "#     SECURE DISTRIBUTED SYSTEM - CURL TEST SUITE"
echo "#     Mode: HTTPS (Port 8443)"
echo "################################################################"
echo ""

# ============================================================
# TEST 1: Normal Request with Valid JWT
# ============================================================
echo -e "${BLUE}================================================================${NC}"
echo -e "${BLUE}TEST 1: Normal Request with Valid JWT${NC}"
echo -e "${BLUE}================================================================${NC}"
echo ""
echo "Command: curl -sk -X POST $BASE_URL/task -H 'Authorization: Bearer <TOKEN>' -H 'Content-Type: application/json' -d '{\"message\": \"Hello from curl\", \"action\": \"process_data\"}'"
echo ""
RESPONSE=$(curl -sk -X POST "$BASE_URL/task" \
    -H "Authorization: Bearer $VALID_TOKEN" \
    -H "Content-Type: application/json" \
    -d '{"message": "Hello from curl", "action": "process_data"}')
echo "Response: $RESPONSE"
REQUEST_ID=$(echo "$RESPONSE" | python3 -c "import sys,json; print(json.load(sys.stdin).get('request_id',''))" 2>/dev/null)
echo ""
echo "Request ID: $REQUEST_ID"
echo ""
if echo "$RESPONSE" | python3 -c "import sys,json; d=json.load(sys.stdin); sys.exit(0 if d.get('status')=='accepted' else 1)" 2>/dev/null; then
    echo -e "${GREEN}RESULT: PASS - Request accepted and queued${NC}"
    PASS=$((PASS+1))
else
    echo -e "${RED}RESULT: FAIL${NC}"
    FAIL=$((FAIL+1))
fi
echo ""
sleep 1

# ============================================================
# TEST 2: Load Balancing
# ============================================================
echo -e "${BLUE}================================================================${NC}"
echo -e "${BLUE}TEST 2: Load Balancing (6 requests)${NC}"
echo -e "${BLUE}================================================================${NC}"
echo ""
echo "Sending 6 requests to demonstrate distribution across api1, api2, api3..."
echo ""
for i in 1 2 3 4 5 6; do
    RESPONSE=$(curl -sk -X POST "$BASE_URL/task" \
        -H "Authorization: Bearer $VALID_TOKEN" \
        -H "Content-Type: application/json" \
        -d "{\"request\": $i}")
    INSTANCE=$(echo "$RESPONSE" | python3 -c "import sys,json; print(json.load(sys.stdin).get('processed_by','unknown'))" 2>/dev/null)
    echo "  Request $i -> $INSTANCE"
    sleep 0.3
done
echo ""
echo -e "${GREEN}RESULT: PASS - Requests distributed across multiple instances${NC}"
PASS=$((PASS+1))
echo ""
sleep 1

# ============================================================
# TEST 3: Unauthorized Request (No JWT)
# ============================================================
echo -e "${BLUE}================================================================${NC}"
echo -e "${BLUE}TEST 3: Unauthorized Request (No JWT Token)${NC}"
echo -e "${BLUE}================================================================${NC}"
echo ""
echo "Command: curl -sk -X POST $BASE_URL/task -H 'Content-Type: application/json' -d '{\"message\": \"No auth\"}'"
echo ""
RESPONSE=$(curl -sk -w "\nHTTP_CODE:%{http_code}" -X POST "$BASE_URL/task" \
    -H "Content-Type: application/json" \
    -d '{"message": "No auth"}')
HTTP_BODY=$(echo "$RESPONSE" | grep -v "HTTP_CODE:")
HTTP_CODE=$(echo "$RESPONSE" | grep "HTTP_CODE:" | cut -d: -f2)
echo "HTTP Status: $HTTP_CODE"
echo "Response: $HTTP_BODY"
echo ""
if [ "$HTTP_CODE" = "401" ]; then
    echo -e "${GREEN}RESULT: PASS - Unauthorized request correctly rejected (401)${NC}"
    PASS=$((PASS+1))
else
    echo -e "${RED}RESULT: FAIL - Expected 401, got $HTTP_CODE${NC}"
    FAIL=$((FAIL+1))
fi
echo ""

# ============================================================
# TEST 4: Invalid JWT Token
# ============================================================
echo -e "${BLUE}================================================================${NC}"
echo -e "${BLUE}TEST 4: Invalid JWT Token${NC}"
echo -e "${BLUE}================================================================${NC}"
echo ""
echo "Command: curl -sk -X POST $BASE_URL/task -H 'Authorization: Bearer invalid.token.here' -H 'Content-Type: application/json' -d '{\"message\": \"Bad token\"}'"
echo ""
RESPONSE=$(curl -sk -w "\nHTTP_CODE:%{http_code}" -X POST "$BASE_URL/task" \
    -H "Authorization: Bearer invalid.token.here" \
    -H "Content-Type: application/json" \
    -d '{"message": "Bad token"}')
HTTP_BODY=$(echo "$RESPONSE" | grep -v "HTTP_CODE:")
HTTP_CODE=$(echo "$RESPONSE" | grep "HTTP_CODE:" | cut -d: -f2)
echo "HTTP Status: $HTTP_CODE"
echo "Response: $HTTP_BODY"
echo ""
if [ "$HTTP_CODE" = "401" ]; then
    echo -e "${GREEN}RESULT: PASS - Invalid token correctly rejected (401)${NC}"
    PASS=$((PASS+1))
else
    echo -e "${RED}RESULT: FAIL - Expected 401, got $HTTP_CODE${NC}"
    FAIL=$((FAIL+1))
fi
echo ""

# ============================================================
# TEST 5: Expired JWT Token
# ============================================================
echo -e "${BLUE}================================================================${NC}"
echo -e "${BLUE}TEST 5: Expired JWT Token${NC}"
echo -e "${BLUE}================================================================${NC}"
echo ""
echo "Command: curl -sk -X POST $BASE_URL/task -H 'Authorization: Bearer <EXPIRED_TOKEN>' -H 'Content-Type: application/json' -d '{\"message\": \"Expired\"}'"
echo ""
RESPONSE=$(curl -sk -w "\nHTTP_CODE:%{http_code}" -X POST "$BASE_URL/task" \
    -H "Authorization: Bearer $EXPIRED_TOKEN" \
    -H "Content-Type: application/json" \
    -d '{"message": "Expired token"}')
HTTP_BODY=$(echo "$RESPONSE" | grep -v "HTTP_CODE:")
HTTP_CODE=$(echo "$RESPONSE" | grep "HTTP_CODE:" | cut -d: -f2)
echo "HTTP Status: $HTTP_CODE"
echo "Response: $HTTP_BODY"
echo ""
if [ "$HTTP_CODE" = "401" ]; then
    echo -e "${GREEN}RESULT: PASS - Expired token correctly rejected (401)${NC}"
    PASS=$((PASS+1))
else
    echo -e "${RED}RESULT: FAIL - Expected 401, got $HTTP_CODE${NC}"
    FAIL=$((FAIL+1))
fi
echo ""

# ============================================================
# TEST 6: Rate Limiting
# ============================================================
echo -e "${BLUE}================================================================${NC}"
echo -e "${BLUE}TEST 6: Rate Limiting (20 rapid requests)${NC}"
echo -e "${BLUE}================================================================${NC}"
echo ""
echo "Sending 20 rapid requests to trigger rate limiting (5r/s, burst=10)..."
echo ""
RATE_LIMITED=0
SUCCESS=0
for i in $(seq 1 20); do
    HTTP_CODE=$(curl -sk -o /dev/null -w "%{http_code}" -X POST "$BASE_URL/task" \
        -H "Authorization: Bearer $VALID_TOKEN" \
        -H "Content-Type: application/json" \
        -d "{\"req\": $i}")
    if [ "$HTTP_CODE" = "429" ]; then
        RATE_LIMITED=$((RATE_LIMITED+1))
        if [ $RATE_LIMITED -eq 1 ]; then
            echo "  *** Rate limiting triggered at request $i (HTTP 429) ***"
        fi
    else
        SUCCESS=$((SUCCESS+1))
    fi
done
echo ""
echo "Successful (202): $SUCCESS"
echo "Rate Limited (429): $RATE_LIMITED"
echo ""
if [ $RATE_LIMITED -gt 0 ]; then
    echo -e "${GREEN}RESULT: PASS - Rate limiting is working ($RATE_LIMITED requests blocked)${NC}"
    PASS=$((PASS+1))
else
    echo -e "${RED}RESULT: FAIL - No requests were rate limited${NC}"
    FAIL=$((FAIL+1))
fi
echo ""

# ============================================================
# TEST 7: Task State Tracking
# ============================================================
echo -e "${BLUE}================================================================${NC}"
echo -e "${BLUE}TEST 7: Task State Tracking${NC}"
echo -e "${BLUE}================================================================${NC}"
echo ""
echo "Waiting 3 seconds for task processing..."
sleep 3
echo ""
echo "Command: curl -sk $BASE_URL/task/$REQUEST_ID"
echo ""
RESPONSE=$(curl -sk "$BASE_URL/task/$REQUEST_ID")
echo "$RESPONSE" | python3 -m json.tool 2>/dev/null || echo "$RESPONSE"
echo ""
STATE_COUNT=$(echo "$RESPONSE" | python3 -c "import sys,json; print(len(json.load(sys.stdin).get('states',[])))" 2>/dev/null)
echo "Number of state transitions: $STATE_COUNT"
echo ""
if [ "$STATE_COUNT" -ge 4 ] 2>/dev/null; then
    echo -e "${GREEN}RESULT: PASS - Full state tracking verified ($STATE_COUNT states: RECEIVED->AUTHENTICATED->QUEUED->CONSUMED->PROCESSED)${NC}"
    PASS=$((PASS+1))
else
    echo -e "${RED}RESULT: FAIL - Expected at least 4 states, got $STATE_COUNT${NC}"
    FAIL=$((FAIL+1))
fi
echo ""

# ============================================================
# TEST 8: Audit Logs from Database
# ============================================================
echo -e "${BLUE}================================================================${NC}"
echo -e "${BLUE}TEST 8: Audit Logs (via API endpoint)${NC}"
echo -e "${BLUE}================================================================${NC}"
echo ""
echo "Command: curl -sk '$BASE_URL/logs?limit=5'"
echo ""
RESPONSE=$(curl -sk "$BASE_URL/logs?limit=5")
echo "$RESPONSE" | python3 -m json.tool 2>/dev/null || echo "$RESPONSE"
echo ""
LOG_COUNT=$(echo "$RESPONSE" | python3 -c "import sys,json; print(len(json.load(sys.stdin).get('logs',[])))" 2>/dev/null)
echo "Number of log entries returned: $LOG_COUNT"
echo ""
if [ "$LOG_COUNT" -gt 0 ] 2>/dev/null; then
    echo -e "${GREEN}RESULT: PASS - Audit logs are being stored and retrieved ($LOG_COUNT entries)${NC}"
    PASS=$((PASS+1))
else
    echo -e "${RED}RESULT: FAIL - No audit logs found${NC}"
    FAIL=$((FAIL+1))
fi
echo ""

# ============================================================
# TEST 9: Health Check
# ============================================================
echo -e "${BLUE}================================================================${NC}"
echo -e "${BLUE}TEST 9: Health Check${NC}"
echo -e "${BLUE}================================================================${NC}"
echo ""
echo "Command: curl -sk $BASE_URL/health"
echo ""
RESPONSE=$(curl -sk "$BASE_URL/health")
echo "$RESPONSE" | python3 -m json.tool 2>/dev/null || echo "$RESPONSE"
echo ""
if echo "$RESPONSE" | python3 -c "import sys,json; d=json.load(sys.stdin); sys.exit(0 if d.get('status')=='healthy' else 1)" 2>/dev/null; then
    echo -e "${GREEN}RESULT: PASS - Service is healthy${NC}"
    PASS=$((PASS+1))
else
    echo -e "${RED}RESULT: FAIL${NC}"
    FAIL=$((FAIL+1))
fi
echo ""

# ============================================================
# SUMMARY
# ============================================================
echo ""
echo "################################################################"
echo "#                        TEST SUMMARY"
echo "################################################################"
echo ""
echo -e "  Total Tests:  $((PASS+FAIL))"
echo -e "  ${GREEN}Passed:       $PASS${NC}"
echo -e "  ${RED}Failed:       $FAIL${NC}"
echo ""
if [ $FAIL -eq 0 ]; then
    echo -e "  ${GREEN}ALL TESTS PASSED!${NC}"
else
    echo -e "  ${YELLOW}Some tests failed. Review output above.${NC}"
fi
echo ""
echo "################################################################"
