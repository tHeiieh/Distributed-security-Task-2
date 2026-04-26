#!/bin/bash
# MITM Attack Simulation Helper
# This script helps demonstrate the difference between HTTP and HTTPS traffic

echo "============================================"
echo "MITM Attack Simulation Helper"
echo "============================================"
echo ""
echo "This script will guide you through the MITM demonstration."
echo ""

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo -e "${YELLOW}STEP 1: HTTP Mode (Vulnerable to MITM)${NC}"
echo "1. Stop the system if running: docker compose down"
echo "2. Edit nginx/nginx.conf:"
echo "   - Comment out: return 301 https://\$host\$request_uri;"
echo "   - Uncomment the location block under the HTTP server"
echo "3. Start the system: docker compose up -d"
echo "4. Open Wireshark and capture on: lo (loopback) or docker0"
echo "5. Filter: http"
echo "6. Run: python3 tests/test_client.py --http"
echo "7. In Wireshark, you will see:"
echo "   - JWT tokens in plain text"
echo "   - Request payloads visible"
echo "   - Headers readable"
echo ""

echo -e "${YELLOW}STEP 2: HTTPS Mode (Secure)${NC}"
echo "1. Stop the system: docker compose down"
echo "2. Restore nginx/nginx.conf to default (HTTPS enabled)"
echo "3. Generate certificates: ./generate-certs.sh"
echo "4. Start the system: docker compose up -d"
echo "5. Open Wireshark and capture on: lo (loopback) or docker0"
echo "6. Filter: tls or ssl"
echo "7. Run: python3 tests/test_client.py"
echo "8. In Wireshark, you will see:"
echo "   - Encrypted TLS handshake"
echo "   - No readable payload data"
echo "   - No visible tokens or headers"
echo ""

echo -e "${GREEN}To switch modes, edit nginx/nginx.conf as described above.${NC}"
echo ""
echo "Current nginx.conf location: $(pwd)/nginx/nginx.conf"
