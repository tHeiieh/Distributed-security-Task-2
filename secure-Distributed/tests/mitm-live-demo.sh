#!/bin/bash
# Demon HTTP vulnerability - switch nginx to HTTP mode, capture traffic, then switch back

VALID_TOKEN=$(python3 -c "
import jwt
from datetime import datetime, timedelta, timezone
print(jwt.encode({'sub':'testuser','iat':datetime.now(timezone.utc),'exp':datetime.now(timezone.utc)+timedelta(minutes=30),'role':'user'},'supersecretkey123',algorithm='HS256'))
")

OUT_DIR="/home/user/secure-Distributed/screenshots"

# ---- PART 1: HTTP Mode (Vulnerable) ----
echo "================================================================"
echo "MITM DEMONSTRATION - HTTP Mode (VULNERABLE)"
echo "================================================================"
echo ""
echo "Step: Temporarily disable HTTPS redirect in Nginx to show HTTP traffic"
echo ""

# Create HTTP-only nginx config
cat > /tmp/nginx-http.conf << 'NGINXEOF'
worker_processes auto;
events {
    worker_connections 1024;
}
http {
    limit_req_zone $binary_remote_addr zone=api_limit:10m rate=5r/s;
    upstream api_servers {
        least_conn;
        server api1:8000;
        server api2:8000;
        server api3:8000;
    }
    server {
        listen 80;
        server_name localhost;
        limit_req zone=api_limit burst=10 nodelay;
        limit_req_status 429;
        location / {
            proxy_pass http://api_servers;
            proxy_set_header Host $host;
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto $scheme;
            proxy_connect_timeout 60s;
            proxy_send_timeout 60s;
            proxy_read_timeout 60s;
        }
        location /health {
            proxy_pass http://api_servers;
            proxy_set_header Host $host;
            proxy_set_header X-Real-IP $remote_addr;
        }
    }
    # HTTPS server disabled for this demo
}
NGINXEOF

echo "Switching Nginx to HTTP-only mode..."
docker cp /tmp/nginx-http.conf secure-distributed-nginx:/etc/nginx/nginx.conf
docker restart secure-distributed-nginx 2>/dev/null
sleep 3

echo ""
echo "--- Captured HTTP Traffic (What an attacker sees with Wireshark) ---"
echo ""
echo "\$ curl -v -X POST http://localhost:8080/task -H 'Authorization: Bearer <TOKEN>' -H 'Content-Type: application/json' -d '{\"message\": \"Transfer \$5000\", \"action\": \"transfer\"}'"
echo ""
echo "--- Output ---"
curl -v -X POST "http://localhost:8080/task" \
    -H "Authorization: Bearer $VALID_TOKEN" \
    -H "Content-Type: application/json" \
    -d '{"message": "Transfer $5000", "action": "transfer"}' 2>&1

echo ""
echo ""
echo "*** NOTE: The Authorization header with JWT token is visible in plain text! ***"
echo "*** An attacker using Wireshark can see and steal this token. ***"

# ---- PART 2: Switch back to HTTPS ----
echo ""
echo ""
echo "================================================================"
echo "Restoring HTTPS mode..."
echo "================================================================"
echo ""

# Restore HTTPS nginx config
cat > /tmp/nginx-https.conf << NGINXEOF
worker_processes auto;
events {
    worker_connections 1024;
}
http {
    limit_req_zone \$binary_remote_addr zone=api_limit:10m rate=5r/s;
    upstream api_servers {
        least_conn;
        server api1:8000;
        server api2:8000;
        server api3:8000;
    }
    server {
        listen 80;
        server_name localhost;
        return 301 https://\$host\$request_uri;
    }
    server {
        listen 443 ssl;
        server_name localhost;
        ssl_certificate /etc/nginx/ssl/server.crt;
        ssl_certificate_key /etc/nginx/ssl/server.key;
        ssl_protocols TLSv1.2 TLSv1.3;
        ssl_ciphers HIGH:!aNULL:!MD5;
        ssl_prefer_server_ciphers on;
        ssl_session_cache shared:SSL:10m;
        ssl_session_timeout 10m;
        limit_req zone=api_limit burst=10 nodelay;
        limit_req_status 429;
        location / {
            proxy_pass http://api_servers;
            proxy_set_header Host \$host;
            proxy_set_header X-Real-IP \$remote_addr;
            proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto \$scheme;
            proxy_connect_timeout 60s;
            proxy_send_timeout 60s;
            proxy_read_timeout 60s;
        }
        location /health {
            proxy_pass http://api_servers;
            proxy_set_header Host \$host;
            proxy_set_header X-Real-IP \$remote_addr;
        }
    }
}
NGINXEOF

docker cp /tmp/nginx-https.conf secure-distributed-nginx:/etc/nginx/nginx.conf
docker restart secure-distributed-nginx 2>/dev/null
sleep 3

echo ""
echo "--- Captured HTTPS Traffic (What an attacker sees with Wireshark) ---"
echo ""
echo "\$ curl -vk -X POST https://localhost:8443/task -H 'Authorization: Bearer <TOKEN>' -H 'Content-Type: application/json' -d '{\"message\": \"Transfer \$5000\", \"action\": \"transfer\"}'"
echo ""
echo "--- Output ---"
curl -vk -X POST "https://localhost:8443/task" \
    -H "Authorization: Bearer $VALID_TOKEN" \
    -H "Content-Type: application/json" \
    -d '{"message": "Transfer $5000", "action": "transfer"}' 2>&1

echo ""
echo ""
echo "*** NOTE: The Authorization header is NOT visible - it's inside the TLS encrypted tunnel ***"
echo "*** The attacker only sees 'TLS Application Data' with encrypted bytes. ***"
