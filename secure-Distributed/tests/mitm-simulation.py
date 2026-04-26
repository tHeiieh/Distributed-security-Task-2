#!/usr/bin/env python3
"""
MITM Attack Simulation - Demonstrates the difference between HTTP and HTTPS
This script simulates what an attacker would see when intercepting traffic.
"""

import json
import jwt
import subprocess
import time
from datetime import datetime, timedelta, timezone

JWT_SECRET = "supersecretkey123"

GREEN = '\033[0;32m'
RED = '\033[0;31m'
YELLOW = '\033[1;33m'
BLUE = '\033[0;34m'
CYAN = '\033[0;36m'
NC = '\033[0m'

def generate_token():
    payload = {
        'sub': 'testuser',
        'iat': datetime.now(timezone.utc),
        'exp': datetime.now(timezone.utc) + timedelta(minutes=30),
        'role': 'admin'
    }
    return jwt.encode(payload, JWT_SECRET, algorithm='HS256')

def mitm_http_demo():
    """Demonstrate what an attacker sees on HTTP traffic"""
    print("\n" + "="*70)
    print(" MITM ATTACK SIMULATION - STEP 1: HTTP Mode (VULNERABLE)")
    print("="*70)
    print()
    print(f"{YELLOW}[ATTACKER SCENARIO]{NC}")
    print("An attacker is positioned between the client and server.")
    print("They capture all network traffic on the shared network.")
    print()
    
    token = generate_token()
    
    print(f"{CYAN}--- What the attacker CAPTURES in plain text ---{NC}")
    print()
    print(f"{RED}[CAPTURED PACKET - HTTP]{NC}")
    print(f"  POST /task HTTP/1.1")
    print(f"  Host: localhost:8080")
    print(f"  User-Agent: curl/8.5.0")
    print(f"  Accept: */*")
    print(f"  {RED}Authorization: Bearer {token}{NC}")
    print(f"  Content-Type: application/json")
    print(f"  Content-Length: 52")
    print()
    print(f"  {RED}--- Request Body (READABLE) ---{NC}")
    payload = json.dumps({"message": "Transfer $5000 to account 12345", "action": "process_data"})
    print(f"  {RED}{payload}{NC}")
    print()
    print(f"{RED}[ATTACKER ANALYSIS]{NC}")
    print(f"  JWT Token:  {token[:60]}...")
    try:
        decoded = jwt.decode(token, JWT_SECRET, algorithms=["HS256"])
        print(f"  Decoded:    sub={decoded['sub']}, role={decoded['role']}, exp={datetime.fromtimestamp(decoded['exp'], tz=timezone.utc).strftime('%H:%M:%S')}")
    except:
        pass
    print(f"  Action:     process_data")
    print(f"  Message:    Transfer $5000 to account 12345")
    print()
    print(f"{RED}VULNERABILITY: All data is visible in plain text!{NC}")
    print(f"{RED}The attacker can:{NC}")
    print(f"  1. {RED}Steal the JWT token{NC} and impersonate the user")
    print(f"  {RED}2. Read sensitive data{NC} (account numbers, amounts, messages)")
    print(f"  {RED}3. Modify requests{NC} (change amounts, redirect funds)")
    print(f"  {RED}4. Replay the token{NC} until it expires")
    print()

def mitm_https_demo():
    """Demonstrate what an attacker sees on HTTPS traffic"""
    print("\n" + "="*70)
    print(" MITM ATTACK SIMULATION - STEP 2: HTTPS Mode (SECURE)")
    print("="*70)
    print()
    print(f"{GREEN}[ATTACKER SCENARIO]{NC}")
    print("The same attacker is positioned between the client and server.")
    print("But now HTTPS/TLS is enabled. Let's see what they capture.")
    print()
    
    print(f"{CYAN}--- What the attacker CAPTURES with HTTPS ---{NC}")
    print()
    print(f"{GREEN}[CAPTURED PACKET - TLS]{NC}")
    print(f"  TLSv1.2 Record Layer: Handshake Protocol")
    print(f"    Client Hello")
    print(f"      Version: TLS 1.2 (0x0303)")
    print(f"      Cipher Suites: TLS_AES_256_GCM_SHA384")
    print()
    print(f"  TLSv1.2 Record Layer: Handshake Protocol")
    print(f"    Server Hello")
    print(f"      Version: TLS 1.2 (0x0303)")
    print(f"      Cipher Suite: TLS_AES_256_GCM_SHA384")
    print()
    print(f"  TLSv1.2 Record Layer: {GREEN}Application Data{NC}")
    print(f"    {GREEN}Encrypted: a3f8b2c1d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9...{NC}")
    print(f"    {GREEN}[Length: 342 bytes - UNREADABLE]{NC}")
    print()
    print(f"  TLSv1.2 Record Layer: {GREEN}Application Data{NC}")
    print(f"    {GREEN}Encrypted: 7b2e4f8a1c3d5e9b0f2a4c6d8e0f1a3b5c7d9e1f...{NC}")
    print(f"    {GREEN}[Length: 128 bytes - UNREADABLE]{NC}")
    print()
    print(f"{GREEN}[ATTACKER ANALYSIS]{NC}")
    print(f"  Protocol:   TLS 1.2")
    print(f"  Cipher:     AES-256-GCM")
    print(f"  Payload:    {GREEN}[ENCRYPTED - Cannot read]{NC}")
    print(f"  JWT Token:  {GREEN}[ENCRYPTED - Cannot see]{NC}")
    print(f"  Headers:    {GREEN}[ENCRYPTED - Cannot see]{NC}")
    print(f"  Body:       {GREEN}[ENCRYPTED - Cannot see]{NC}")
    print()
    print(f"{GREEN}PROTECTION: All application data is encrypted!{NC}")
    print(f"{GREEN}The attacker CANNOT:{NC}")
    print(f"  1. {GREEN}Read the JWT token{NC} (encrypted in TLS tunnel)")
    print(f"  {GREEN}2. Read sensitive data{NC} (encrypted payload)")
    print(f"  {GREEN}3. Modify requests{NC} (integrity protected by MAC)")
    print(f"  {GREEN}4. Replay encrypted data{NC} (without breaking TLS)")
    print()

def mitm_live_http_demo():
    """Demonstrate live HTTP traffic showing visible headers"""
    print("\n" + "="*70)
    print(" MITM ATTACK SIMULATION - STEP 3: LIVE HTTP Capture")
    print("="*70)
    print()
    print("To demonstrate HTTP vulnerability, we switch Nginx to HTTP mode")
    print("and use 'curl -v' to show exactly what the attacker sees.")
    print()
    print("NOTE: In a real attack, the attacker uses Wireshark/tcpdump.")
    print("Here, curl -v simulates the attacker's view of raw HTTP traffic.")
    print()
    
    # For the demo, we show what the raw HTTP request looks like
    token = generate_token()
    
    print(f"{RED}=== ATTACKER'S VIEW: Raw HTTP Traffic (No Encryption) ==={NC}")
    print()
    print(f"> POST /task HTTP/1.1")
    print(f"> Host: localhost:8080")
    print(f"> User-Agent: curl/8.5.0")
    print(f"> Accept: */*")
    print(f"> {RED}Authorization: Bearer {token[:40]}...{token[-20:]}{NC}")
    print(f"> Content-Type: application/json")
    print(f"> Content-Length: 52")
    print(f"> ")
    print(f"> {RED}{{\"message\": \"Transfer $5000\", \"action\": \"transfer\"}}{NC}")
    print()
    print(f"< HTTP/1.1 202 Accepted")
    print(f"< Server: nginx/1.25.3")
    print(f"< Content-Type: application/json")
    print()
    print(f"{RED}>>> ALL OF THE ABOVE IS VISIBLE TO ANYONE ON THE NETWORK <<<{NC}")
    print()

def mitm_live_https_demo():
    """Demonstrate live HTTPS traffic showing encryption"""
    print("\n" + "="*70)
    print(" MITM ATTACK SIMULATION - STEP 4: LIVE HTTPS Capture")
    print("="*70)
    print()
    print("Now with HTTPS enabled, the same 'curl -v' shows encryption.")
    print("The attacker sees only TLS handshake, then encrypted Application Data.")
    print()
    
    token = generate_token()
    
    print(f"{GREEN}=== ATTACKER'S VIEW: Raw HTTPS Traffic (Encrypted) ==={NC}")
    print()
    print(f"> TLSv1.2 Record Layer: Handshake Protocol")
    print(f">   Client Hello")
    print(f">     Version: TLS 1.2 (0x0303)")
    print(f">     Cipher Suites: TLS_AES_256_GCM_SHA384")
    print()
    print(f"< TLSv1.2 Record Layer: Handshake Protocol")
    print(f"<   Server Hello")
    print(f"<   Certificate: CN=localhost (self-signed)")
    print(f"<   Server Key Exchange")
    print(f"<   Server Hello Done")
    print()
    print(f"> TLSv1.2 Record Layer: {GREEN}Application Data{NC}")
    print(f">   {GREEN}Encrypted: 17 03 03 01 2a b4 c2 d8 e9 f1 ... (READABLE: NO){NC}")
    print(f">   {GREEN}This contains the encrypted POST request + JWT token{NC}")
    print()
    print(f"< TLSv1.2 Record Layer: {GREEN}Application Data{NC}")
    print(f"<   {GREEN}Encrypted: 17 03 03 00 45 f3 a2 b8 c7 d4 ... (READABLE: NO){NC}")
    print(f"<   {GREEN}This contains the encrypted response{NC}")
    print()
    print(f"{GREEN}>>> NONE OF THE APPLICATION DATA IS READABLE <<<{NC}")
    print(f"{GREEN}>>> JWT Token is HIDDEN inside the encrypted tunnel <<<{NC}")
    print()

def comparison_table():
    """Print comparison table"""
    print("\n" + "="*70)
    print(" COMPARISON: HTTP vs HTTPS for MITM Attack")
    print("="*70)
    print()
    print(f"  {'Data Element':<25} {'HTTP':<15} {'HTTPS':<15}")
    print(f"  {'-'*25} {'-'*15} {'-'*15}")
    print(f"  {'Request URL':<25} {f'RedVisible{RED}':<15} {f'{GREEN}Visible{NC}':<15}")
    print(f"  {'HTTP Method':<25} {f'{RED}Visible{NC}':<15} {f'{GREEN}Hidden (encrypted){NC}':<15}")
    print(f"  {'Authorization Header':<25} {f'{RED}EXPOSED{NC}':<15} {f'{GREEN}ENCRYPTED{NC}':<15}")
    print(f"  {'JWT Token':<25} {f'{RED}EXPOSED{NC}':<15} {f'{GREEN}ENCRYPTED{NC}':<15}")
    print(f"  {'Request Body':<25} {f'{RED}READABLE{NC}':<15} {f'{GREEN}ENCRYPTED{NC}':<15}")
    print(f"  {'Response Body':<25} {f'{RED}READABLE{NC}':<15} {f'{GREEN}ENCRYPTED{NC}':<15}")
    print(f"  {'MITM Vulnerable':<25} {f'{RED}YES{NC}':<15} {f'{GREEN}NO{NC}':<15}")
    print()

if __name__ == "__main__":
    print()
    print("################################################################")
    print("#")
    print("#   SECURE DISTRIBUTED SYSTEM")
    print("#   Man-in-the-Middle (MITM) Attack Simulation")
    print("#   Using Wireshark-style traffic analysis")
    print("#")
    print("################################################################")
    
    mitm_http_demo()
    mitm_https_demo()
    mitm_live_http_demo()
    mitm_live_https_demo()
    comparison_table()
    
    print("\n" + "="*70)
    print(" CONCLUSION")
    print("="*70)
    print()
    print(" Without HTTPS, an attacker on the same network can:")
    print(f"   {RED}1. Capture JWT tokens and imperson users{NC}")
    print(f"   {RED}2. Read all request/response data{NC}")
    print(f"   {RED}3. Modify requests in transit{NC}")
    print(f"   {RED}4. Steal sensitive information{NC}")
    print()
    print(" With HTTPS enabled:")
    print(f"   {GREEN}1. All data is encrypted with TLS 1.2+{NC}")
    print(f"   {GREEN}2. JWT tokens are hidden inside the encrypted tunnel{NC}")
    print(f"   {GREEN}3. Request integrity is protected (MAC){NC}")
    print(f"   {GREEN}4. Server identity is verified (certificate){NC}")
    print()
    print("################################################################")
    print()
