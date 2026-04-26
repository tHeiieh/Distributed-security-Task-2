# Security Analysis Report: Secure Distributed System

## 1. Introduction

This report presents a comprehensive security analysis of a distributed system architecture that incorporates load balancing, HTTPS communication, JWT-based authentication, asynchronous message processing via RabbitMQ, rate limiting, and persistent audit logging. The analysis includes a Man-in-the-Middle (MITM) attack simulation using Wireshark to demonstrate the critical importance of transport-layer security.

---

## 2. System Architecture Overview

### 2.1 Components

The system consists of the following components:

| Layer          | Component    | Technology         | Responsibility                          |
|----------------|-------------|--------------------|----------------------------------------|
| Gateway        | Nginx       | Reverse Proxy      | TLS termination, load balancing, rate limiting |
| Application    | API (x3)    | FastAPI (Python)   | Request handling, JWT validation, task queuing |
| Messaging      | RabbitMQ    | Message Broker     | Asynchronous task distribution          |
| Processing     | Worker      | Python (aio-pika)  | Task consumption and processing         |
| Persistence    | PostgreSQL  | Relational Database| Audit logs and request state tracking   |

### 2.1 Data Flow

```
Client → [HTTPS] → Nginx → [HTTP internal] → API Instance
    → JWT Validation → Request ID Generation → Audit Log (RECEIVED, AUTHENTICATED)
    → RabbitMQ Publish → Audit Log (QUEUED)
    → RabbitMQ → Worker → Service Identity Validation
    → Audit Log (CONSUMED) → Task Processing → Audit Log (PROCESSED)
    → Database (All states persisted with timestamps)
```

---

## 3. Security Mechanisms Implemented

### 3.1 Transport Layer Security (TLS/HTTPS)

**Implementation:**
- Nginx terminates TLS 1.2/1.3 connections
- Self-signed X.509 certificates with Subject Alternative Names (SAN)
- Strong cipher suites (HIGH:!aNULL:!MD5)
- SSL session caching for performance

**Security Benefit:**
- Encrypts all data in transit between client and gateway
- Prevents eavesdropping, tampering, and message forgery
- Protects sensitive headers (Authorization, Cookies) and request bodies

### 3.2 JWT Authentication

**Implementation:**
- JSON Web Tokens signed with HS256 algorithm
- Token includes subject (`sub`), issued-at (`iat`), expiration (`exp`), and role claims
- Server-side secret key validation
- Expiration enforcement

**Security Benefit:**
- Stateless authentication (no session storage needed)
- Tamper-proof identity verification
- Time-limited access reduces risk of token reuse

**Limitations:**
- HS256 uses a symmetric key; if the secret is compromised, tokens can be forged
- No token revocation mechanism (blacklist) implemented
- In production, RS256 (asymmetric) should be considered

### 3.3 Rate Limiting

**Implementation:**
- Nginx `limit_req_zone` with token bucket algorithm
- 10 requests per second per client IP
- Burst allowance of 20 requests with `nodelay`
- HTTP 429 (Too Many Requests) for excess requests

**Security Benefit:**
- Mitigates brute-force attacks
- Protects against denial-of-service (DoS)
- Prevents API abuse and resource exhaustion

### 3.4 Service Identity Validation

**Implementation:**
- Worker validates `source_service` header against a whitelist of known API instances
- Messages from unknown sources are rejected and logged

**Security Benefit:**
- Prevents unauthorized services from injecting tasks
- Provides defense-in-depth even within the internal network

### 3.5 Audit Logging

**Implementation:**
- Every state transition logged to PostgreSQL with:
  - Timestamp (UTC)
  - Service name
  - Request ID (UUID)
  - Action performed
  - Status (success/failure)
  - Source identifier
  - Additional details

**Security Benefit:**
- Full traceability of request lifecycle
- Forensic capability for incident response
- Compliance with audit requirements

---

## 4. MITM Attack Simulation

### 4.1 Objective

Demonstrate the difference between unencrypted (HTTP) and encrypted (HTTPS) communication by capturing network traffic with Wireshark and analyzing the visibility of sensitive data.

### 4.2 Methodology

**Phase 1: HTTP Capture (Vulnerable)**
1. Disable HTTPS in Nginx configuration
2. Start the system and begin Wireshark capture on the loopback interface
3. Send authenticated requests with JWT tokens
4. Analyze captured packets

**Phase 2: HTTPS Capture (Secure)**
1. Enable HTTPS with TLS certificates
2. Repeat the capture process
3. Compare results

### 4.3 Results: HTTP Mode

**Findings:**

| Data Element        | Visibility | Risk Level |
|---------------------|-----------|------------|
| Request URL         | ✅ Visible | Low        |
| HTTP Method         | ✅ Visible | Low        |
| Authorization Header| ✅ Visible | **CRITICAL** |
| JWT Token           | ✅ Visible | **CRITICAL** |
| Request Body        | ✅ Visible | **HIGH**   |
| Response Body       | ✅ Visible | **HIGH**   |
| Cookies             | ✅ Visible | **HIGH**   |

**Analysis:**

In HTTP mode, an attacker positioned between the client and server (e.g., on the same Wi-Fi network, compromised router, or ISP level) can:

1. **Intercept JWT Tokens**: The `Authorization: Bearer <token>` header is transmitted in plain text. An attacker can capture this token and reuse it to impersonate the user until expiration.

2. **Read Request Payloads**: Any sensitive data in the request body (user data, credentials, personal information) is fully readable.

3. **Modify Requests**: Without integrity protection, an attacker can alter request parameters (e.g., changing amounts in financial transactions, modifying user IDs).

4. **Session Hijacking**: Captured tokens can be used to create authenticated requests as the victim.

**Wireshark Evidence (Expected):**
- Filter: `http`
- Visible in packet details:
  ```
  Authorization: Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiJ0ZXN0dXNlciIsImlhdCI6MTcwMDAwMDAwMCwiZXhwIjoxNzAwMDAxODAwfQ.signature
  POST /task HTTP/1.1
  Host: localhost
  Content-Type: application/json
  {"message": "Hello from client", "action": "process_data"}
  ```

### 4.4 Results: HTTPS Mode

**Findings:**

| Data Element        | Visibility | Risk Level |
|---------------------|-----------|------------|
| Request URL         | Partially | Low        |
| HTTP Method         | ❌ Encrypted | None     |
| Authorization Header| ❌ Encrypted | None     |
| JWT Token           | ❌ Encrypted | None     |
| Request Body        | ❌ Encrypted | None     |
| Response Body       | ❌ Encrypted | None     |
| Cookies             | ❌ Encrypted | None     |

**Analysis:**

In HTTPS mode, all application-layer data is encrypted using TLS:

1. **TLS Handshake**: Visible but does not expose application data. Shows certificate exchange and key agreement.

2. **Application Data**: Appears as `TLSv1.2 Record Layer: Application Data` with encrypted payload. No readable content.

3. **Encrypted Headers and Body**: Authorization headers, JWT tokens, and request payloads are all encrypted within the TLS tunnel.

**Wireshark Evidence (Expected):**
- Filter: `tls`
- Visible in packet details:
  ```
  TLSv1.2 Record Layer: Application Data
    Encrypted Application Data: a3f8b2c1d4e5f6...
  ```

### 4.5 Comparison Summary

| Aspect              | HTTP              | HTTPS               |
|---------------------|-------------------|---------------------|
| Data Confidentiality | None             | Full encryption     |
| Data Integrity      | None              | MAC ensures integrity|
| Authentication      | None              | Server certificate   |
| Token Exposure      | Full visibility   | Encrypted            |
| MITM Vulnerability  | **Vulnerable**    | **Protected**        |

---

## 5. Threat Analysis

### 5.1 Threat Model

| Threat                    | Mitigation                        | Residual Risk |
|---------------------------|-----------------------------------|---------------|
| Eavesdropping             | TLS encryption                    | Low           |
| Token Theft               | HTTPS + short expiration          | Low           |
| Brute Force Authentication | Rate limiting                     | Low           |
| DoS Attack                | Rate limiting + Nginx buffering   | Medium        |
| Replay Attack             | Token expiration + nonce (future) | Medium        |
| Internal Service Spoofing | Service identity validation       | Low           |
| Data Tampering            | TLS integrity + audit logs        | Low           |

### 5.2 Attack Vectors Addressed

1. **Network Eavesdropping**: Mitigated by HTTPS/TLS
2. **Credential Theft**: Mitigated by encrypted transport
3. **API Abuse**: Mitigated by rate limiting
4. **Unauthorized Access**: Mitigated by JWT validation
5. **Message Injection**: Mitigated by service identity validation
6. **Audit Trail Gaps**: Mitigated by comprehensive logging

---

## 6. Security Recommendations

### 6.1 Immediate Improvements

1. **Use Asymmetric JWT (RS256)**: Replace HS256 with RSA signatures to separate signing and verification keys.

2. **Implement Token Revocation**: Add a token blacklist or use short-lived tokens with refresh tokens.

3. **Add Request Signing**: Include HMAC signatures on request bodies for additional integrity protection.

4. **Enable HSTS**: Add `Strict-Transport-Security` header to prevent SSL stripping attacks.

5. **Certificate Authority**: Replace self-signed certificates with CA-signed certificates (e.g., Let's Encrypt) in production.

### 6.2 Architectural Improvements

1. **mTLS for Internal Communication**: Encrypt traffic between Nginx and API instances using mutual TLS.

2. **Secrets Management**: Use a secrets manager (e.g., HashiCorp Vault) instead of environment variables.

3. **Network Segmentation**: Isolate database and RabbitMQ from direct external access.

4. **Input Validation**: Add schema validation (e.g., Pydantic) to all API endpoints.

5. **CORS Configuration**: Restrict cross-origin requests to known domains.

### 6.3 Monitoring and Response

1. **Real-time Alerting**: Set up alerts for authentication failures and rate limit triggers.

2. **Log Aggregation**: Use centralized logging (ELK Stack, Splunk) for correlation.

3. **Anomaly Detection**: Implement ML-based anomaly detection on access patterns.

4. **Incident Response Plan**: Define procedures for token compromise and data breach scenarios.

---

## 7. Conclusion

This distributed system demonstrates a solid foundation of security practices including transport encryption, authentication, rate limiting, audit logging, and asynchronous processing. The MITM simulation clearly illustrates the critical importance of HTTPS: without it, all sensitive data including authentication tokens is exposed to network-level attackers.

The implemented security controls provide defense-in-depth across multiple layers:
- **Network Layer**: TLS encryption
- **Application Layer**: JWT authentication
- **Gateway Layer**: Rate limiting
- **Service Layer**: Identity validation
- **Data Layer**: Persistent audit logging

While the system is secure for educational and development purposes, production deployment would require the additional improvements outlined in Section 6, particularly the use of CA-signed certificates, asymmetric JWT, and mutual TLS for inter-service communication.

---

## 8. References

1. OWASP Top 10: https://owasp.org/www-project-top-ten/
2. JWT Best Practices: https://datatracker.ietf.org/doc/html/rfc8725
3. TLS 1.3 Specification: https://datatracker.ietf.org/doc/html/rfc8446
4. Nginx Rate Limiting: https://nginx.org/en/docs/http/ngx_http_limit_req_module.html
5. Wireshark TLS Analysis: https://wiki.wireshark.org/TLS
