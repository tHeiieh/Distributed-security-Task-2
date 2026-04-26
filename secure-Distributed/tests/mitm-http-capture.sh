#!/bin/bash
# HTTP MITM capture: Show what an attacker sees with plain HTTP traffic

VALID_TOKEN=$(python3 -c "
import jwt
from datetime import datetime, timedelta, timezone
print(jwt.encode({'sub':'testuser','iat':datetime.now(timezone.utc),'exp':datetime.now(timezone.utc)+timedelta(minutes=30),'role':'user'},'supersecretkey123',algorithm='HS256'))
")

echo "================================================================"
echo "MITM ATTACK - HTTP Traffic Capture (VULNERABLE)"
echo "Wireshark Filter: http"
echo "================================================================"
echo ""
echo "Request:"
echo "  POST http://localhost:8080/task HTTP/1.1"
echo ""
echo "Captured Traffic (curl -v output - same as Wireshark sees):"
echo ""
curl -v -X POST "http://localhost:8080/task" \
    -H "Authorization: Bearer $VALID_TOKEN" \
    -H "Content-Type: application/json" \
    -d '{"message": "Transfer $5000 to account 12345", "action": "transfer"}' 2>&1
