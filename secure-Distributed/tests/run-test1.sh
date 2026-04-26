#!/bin/bash
# Single test: Normal request with JWT

VALID_TOKEN=$(python3 -c "
import jwt
from datetime import datetime, timedelta, timezone
print(jwt.encode({'sub':'testuser','iat':datetime.now(timezone.utc),'exp':datetime.now(timezone.utc)+timedelta(minutes=30),'role':'user'},'supersecretkey123',algorithm='HS256'))
")

echo "================================================================"
echo "TEST 1: Normal Request with Valid JWT"
echo "================================================================"
echo ""
echo "Command:"
echo "  curl -sk -X POST https://localhost:8443/task \\"
echo "    -H 'Authorization: Bearer <TOKEN>' \\"
echo "    -H 'Content-Type: application/json' \\"
echo "    -d '{\"message\": \"Hello from curl\", \"action\": \"process_data\"}'"
echo ""
echo "Response:"
curl -sk -X POST "https://localhost:8443/task" \
    -H "Authorization: Bearer $VALID_TOKEN" \
    -H "Content-Type: application/json" \
    -d '{"message": "Hello from curl", "action": "process_data"}' | python3 -m json.tool
echo ""
