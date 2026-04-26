#!/bin/bash
# HTTPS MITM capture: Show what an attacker sees with HTTPS traffic

VALID_TOKEN=$(python3 -c "
import jwt
from datetime import datetime, timedelta, timezone
print(jwt.encode({'sub':'testuser','iat':datetime.now(timezone.utc),'exp':datetime.now(timezone.utc)+timedelta(minutes=30),'role':'user'},'supersecretkey123',algorithm='HS256'))
")

echo "================================================================"
echo "MITM ATTACK - HTTPS Traffic Capture (SECURE)"
echo "Wireshark Filter: tls"
echo "================================================================"
echo ""
echo "Request:"
echo "  POST https://localhost:8443/task HTTP/1.1 (over TLS)"
echo ""
echo "Captured Traffic (curl -vk output - what Wireshark shows):"
echo ""
curl -vk -X POST "https://localhost:8443/task" \
    -H "Authorization: Bearer $VALID_TOKEN" \
    -H "Content-Type: application/json" \
    -d '{"message": "Transfer $5000 to account 12345", "action": "transfer"}' 2>&1
