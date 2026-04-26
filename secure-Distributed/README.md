# Secure Distributed System with Observability and Security Analysis

## Project Overview

This project implements a secure distributed system demonstrating load balancing, HTTPS communication, JWT authentication, asynchronous message processing, rate limiting, persistent audit logging, and full request state tracking. It also includes a Man-in-the-Middle (MITM) attack simulation using Wireshark to demonstrate the importance of encryption.

---

## System Architecture

```
Client
  ↓ (HTTPS)
Nginx (Gateway: HTTPS + Load Balancer + Rate Limiter)
  ↓ (HTTP - internal network)
┌──────┬──────┬──────┐
│ API1 │ API2 │ API3 │  (FastAPI instances with JWT validation)
└──┬───┴──┬───┴──┬───┘
   ↓      ↓      ↓
   RabbitMQ (Message Queue)
       ↓
    Worker (Task Processor)
       ↓
   PostgreSQL (Audit Logs + Request States)
```

---

## Technologies Used

| Component        | Technology                |
|------------------|---------------------------|
| Gateway          | Nginx (Alpine)            |
| API Service      | Python FastAPI + Uvicorn  |
| Message Broker   | RabbitMQ (with Management)|
| Worker           | Python + aio-pika         |
| Database         | PostgreSQL 15             |
| Authentication   | JWT (PyJWT)               |
| Containerization | Docker + Docker Compose    |
| Testing          | Python requests + PyJWT   |

---

## Quick Start

### Prerequisites
- Docker and Docker Compose installed
- OpenSSL (for certificate generation)
- Python 3.11+ (for test client)
- Wireshark (for MITM demonstration)

### 1. Generate SSL Certificates
```bash
chmod +x generate-certs.sh
./generate-certs.sh
```

### 2. Start the System
```bash
docker compose up -d --build
```

### 3. Install Test Dependencies
```bash
pip install -r tests/requirements.txt
```

### 4. Run Tests
```bash
# HTTPS mode (secure)
python3 tests/test_client.py

# HTTP mode (for MITM demo)
python3 tests/test_client.py --http
```

### 5. Stop the System
```bash
docker compose down
```

---

## Project Structure

```
secure-Distributed/
├── docker-compose.yml          # Main orchestration
├── generate-certs.sh           # SSL certificate generator
├── mitm-demo.sh                # MITM demonstration helper
├── README.md                   # This file
├── REPORT.md                   # Security analysis report
│
├── api/
│   ├── Dockerfile              # API container
│   ├── requirements.txt        # API dependencies
│   └── main.py                 # FastAPI application
│
├── worker/
│   ├── Dockerfile              # Worker container
│   ├── requirements.txt        # Worker dependencies
│   └── worker.py               # RabbitMQ consumer
│
├── nginx/
│   ├── nginx.conf              # Gateway configuration
│   └── ssl/
│       ├── server.crt          # SSL certificate
│       └── server.key          # SSL private key
│
├── database/
│   └── init.sql                # Database schema
│
└── tests/
    ├── requirements.txt        # Test dependencies
    └── test_client.py          # Test suite
```

---

## API Endpoints

| Method | Endpoint         | Description                     | Auth Required |
|--------|------------------|---------------------------------|---------------|
| POST   | `/task`          | Submit a task for processing    | Yes (JWT)     |
| GET    | `/task/{id}`     | Get task state history          | No            |
| GET    | `/logs`          | Get recent audit logs           | No            |
| GET    | `/health`        | Health check                    | No            |

---

## Request States

Each request goes through the following states:

1. **RECEIVED** - Request received by API instance
2. **AUTHENTICATED** - JWT token validated
3. **QUEUED** - Task sent to RabbitMQ
4. **CONSUMED** - Worker picked up the task
5. **PROCESSED** - Task completed successfully
   - OR **FAILED** - Error occurred

---

## Security Features

### JWT Authentication
- All `/task` endpoints require a valid Bearer token
- Tokens are validated using HS256 algorithm
- Expired and malformed tokens are rejected

### Rate Limiting
- Nginx enforces 10 requests/second per IP
- Burst allowance of 20 requests
- Excess requests receive HTTP 429

### HTTPS/TLS
- All external traffic encrypted with TLS 1.2+
- Self-signed certificates for local development
- HTTP-to-HTTPS redirect enforced

### Service Identity Validation
- Worker validates that messages come from known API instances
- Unknown sources are rejected and logged

---

## MITM Attack Demonstration

### HTTP Mode (Vulnerable)
When HTTPS is disabled, all traffic is visible in plain text:
- JWT tokens exposed in `Authorization` headers
- Request payloads readable
- Session data visible

### HTTPS Mode (Secure)
With HTTPS enabled:
- All traffic encrypted with TLS
- No readable payload in packets
- Tokens and headers protected

### How to Demonstrate
1. Run `./mitm-demo.sh` for step-by-step instructions
2. Use Wireshark to capture traffic on `lo` or `docker0`
3. Compare HTTP vs HTTPS captures

---

## Database Schema

### audit_logs
| Column       | Type      | Description                    |
|-------------|-----------|--------------------------------|
| id          | SERIAL    | Primary key                    |
| timestamp   | TIMESTAMP | Event timestamp                  |
| service_name| VARCHAR   | Service that generated the log   |
| request_id  | VARCHAR   | Unique request identifier        |
| action      | VARCHAR   | Action performed                 |
| status      | VARCHAR   | success / failure                |
| source      | VARCHAR   | client or service name           |
| details     | TEXT      | Additional context               |

### request_states
| Column       | Type      | Description                    |
|-------------|-----------|--------------------------------|
| id          | SERIAL    | Primary key                    |
| request_id  | VARCHAR   | Unique request identifier        |
| state       | VARCHAR   | Current state (see states above) |
| timestamp   | TIMESTAMP | State transition timestamp       |
| service_name| VARCHAR   | Service that updated the state   |
| details     | TEXT      | Additional context               |

---

## Service Ports

| Service   | Port(s)           | Access                |
|-----------|-------------------|-----------------------|
| Nginx     | 80 (HTTP), 443 (HTTPS) | Public           |
| RabbitMQ  | 5672 (AMQP), 15672 (Management) | Internal + Admin |
| PostgreSQL| 5432              | Internal              |

---

## Testing

### Run Full Test Suite
```bash
python3 tests/test_client.py
```

### Tests Included
1. Normal request with valid JWT
2. Load balancing distribution
3. Unauthorized request blocking
4. Invalid JWT rejection
5. Expired JWT rejection
6. Rate limiting enforcement
7. Task state tracking
8. Audit log verification

---

## Screenshots Guide

### What to Capture

1. **Load Balancing**: Run test and show distribution across api1, api2, api3
2. **RabbitMQ**: Open http://localhost:15672 (guest/guest or rabbituser/rabbitpass)
3. **Database Logs**: Query PostgreSQL directly or use `/logs` endpoint
4. **Wireshark HTTP**: Show visible JWT token in Authorization header
5. **Wireshark HTTPS**: Show encrypted TLS Application Data

### Database Query for Logs
```bash
docker exec -it secure-distributed-db psql -U audituser -d auditdb -c "SELECT * FROM audit_logs ORDER BY timestamp DESC LIMIT 10;"
```

---

## Troubleshooting

### Certificates not found
```bash
./generate-certs.sh
```

### Services not starting
```bash
docker compose logs
```

### Database not ready
```bash
docker compose restart db
docker compose exec db pg_isready -U audituser
```

### Reset everything
```bash
docker compose down -v
docker compose up -d --build
```

---

## License

This project is for educational purposes.
