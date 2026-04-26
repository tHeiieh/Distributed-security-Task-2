#!/bin/bash
# Generate self-signed SSL certificates for local development

CERT_DIR="$(cd "$(dirname "$0")" && pwd)/nginx/ssl"

mkdir -p "$CERT_DIR"

echo "Generating SSL certificates..."

openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
    -keyout "$CERT_DIR/server.key" \
    -out "$CERT_DIR/server.crt" \
    -subj "/C=US/ST=State/L=City/O=Organization/CN=localhost" \
    -addext "subjectAltName=DNS:localhost,IP:127.0.0.1"

echo "SSL certificates generated:"
echo "  Certificate: $CERT_DIR/server.crt"
echo "  Key: $CERT_DIR/server.key"
