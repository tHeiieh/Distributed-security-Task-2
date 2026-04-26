import os
import uuid
import json
import time
from datetime import datetime, timezone
from contextlib import asynccontextmanager

import jwt
import asyncpg
import aio_pika
from fastapi import FastAPI, Request, HTTPException, Header
from fastapi.responses import JSONResponse

# Configuration
API_INSTANCE_NAME = os.getenv("API_INSTANCE_NAME", "api1")
DATABASE_URL = os.getenv("DATABASE_URL", "postgresql://audituser:auditpass@db:5432/auditdb")
RABBITMQ_URL = os.getenv("RABBITMQ_URL", "amqp://rabbituser:rabbitpass@rabbitmq:5672/")
JWT_SECRET = os.getenv("JWT_SECRET", "supersecretkey123")

# Global connections
db_pool = None
rabbitmq_connection = None
rabbitmq_channel = None


@asynccontextmanager
async def lifespan(app: FastAPI):
    """Manage application lifecycle - setup and teardown connections."""
    global db_pool, rabbitmq_connection, rabbitmq_channel

    # Startup: Initialize database pool and RabbitMQ connection
    db_pool = await asyncpg.create_pool(DATABASE_URL)

    rabbitmq_connection = await aio_pika.connect_robust(RABBITMQ_URL)
    rabbitmq_channel = await rabbitmq_connection.channel()
    await rabbitmq_channel.declare_queue("task_queue", durable=True)

    yield

    # Shutdown: Close connections
    if db_pool:
        await db_pool.close()
    if rabbitmq_connection:
        await rabbitmq_connection.close()


app = FastAPI(title="Secure Distributed API", lifespan=lifespan)


async def log_audit(request_id: str, action: str, status: str, source: str, details: str = ""):
    """Log an audit entry to the database."""
    async with db_pool.acquire() as conn:
        await conn.execute(
            """
            INSERT INTO audit_logs (timestamp, service_name, request_id, action, status, source, details)
            VALUES ($1, $2, $3, $4, $5, $6, $7)
            """,
            datetime.now(timezone.utc),
            API_INSTANCE_NAME,
            request_id,
            action,
            status,
            source,
            details
        )


async def update_request_state(request_id: str, state: str, details: str = ""):
    """Update or insert a request state in the database."""
    async with db_pool.acquire() as conn:
        await conn.execute(
            """
            INSERT INTO request_states (request_id, state, timestamp, service_name, details)
            VALUES ($1, $2, $3, $4, $5)
            """,
            request_id,
            state,
            datetime.now(timezone.utc),
            API_INSTANCE_NAME,
            details
        )


def validate_jwt(token: str) -> dict:
    """Validate a JWT token and return the payload."""
    try:
        payload = jwt.decode(token, JWT_SECRET, algorithms=["HS256"])
        return payload
    except jwt.ExpiredSignatureError:
        raise HTTPException(status_code=401, detail="Token has expired")
    except jwt.InvalidTokenError:
        raise HTTPException(status_code=401, detail="Invalid token")


@app.get("/health")
async def health_check():
    """Health check endpoint."""
    return {
        "status": "healthy",
        "instance": API_INSTANCE_NAME,
        "timestamp": datetime.now(timezone.utc).isoformat()
    }


@app.post("/task")
async def create_task(request: Request, authorization: str = Header(None)):
    """
    Main task endpoint. Receives requests, validates JWT, generates Request ID,
    logs events, and sends task to RabbitMQ.
    """
    global rabbitmq_channel

    # Step 1: Generate unique Request ID
    request_id = str(uuid.uuid4())

    # Step 2: Log RECEIVED state
    await log_audit(
        request_id=request_id,
        action="REQUEST_RECEIVED",
        status="success",
        source="client",
        details=f"Request received by {API_INSTANCE_NAME}"
    )
    await update_request_state(request_id, "RECEIVED", f"Received by {API_INSTANCE_NAME}")

    # Step 3: Validate JWT authentication
    if not authorization:
        await log_audit(
            request_id=request_id,
            action="AUTHENTICATION",
            status="failure",
            source="client",
            details="Missing Authorization header"
        )
        await update_request_state(request_id, "FAILED", "Missing Authorization header")
        raise HTTPException(status_code=401, detail="Missing Authorization header")

    # Extract token from "Bearer <token>"
    parts = authorization.split()
    if len(parts) != 2 or parts[0].lower() != "bearer":
        await log_audit(
            request_id=request_id,
            action="AUTHENTICATION",
            status="failure",
            source="client",
            details="Invalid Authorization header format"
        )
        await update_request_state(request_id, "FAILED", "Invalid Authorization header format")
        raise HTTPException(status_code=401, detail="Invalid Authorization header format")

    token = parts[1]
    try:
        payload = validate_jwt(token)
    except HTTPException as e:
        await log_audit(
            request_id=request_id,
            action="AUTHENTICATION",
            status="failure",
            source="client",
            details=str(e.detail)
        )
        await update_request_state(request_id, "FAILED", str(e.detail))
        raise e

    # Step 4: Log AUTHENTICATED state
    await log_audit(
        request_id=request_id,
        action="AUTHENTICATION",
        status="success",
        source="client",
        details=f"User: {payload.get('sub', 'unknown')}"
    )
    await update_request_state(request_id, "AUTHENTICATED", f"User: {payload.get('sub', 'unknown')}")

    # Step 5: Parse request body
    try:
        body = await request.json()
    except Exception:
        body = {}

    # Step 6: Send task to RabbitMQ
    try:
        message_body = json.dumps({
            "request_id": request_id,
            "source_service": API_INSTANCE_NAME,
            "user": payload.get("sub", "unknown"),
            "task_data": body,
            "timestamp": datetime.now(timezone.utc).isoformat()
        })

        message = aio_pika.Message(
            body=message_body.encode(),
            delivery_mode=aio_pika.DeliveryMode.PERSISTENT,
            headers={
                "request_id": request_id,
                "source_service": API_INSTANCE_NAME
            }
        )

        await rabbitmq_channel.default_exchange.publish(
            message,
            routing_key="task_queue"
        )

        # Step 7: Log QUEUED state
        await log_audit(
            request_id=request_id,
            action="TASK_QUEUED",
            status="success",
            source=API_INSTANCE_NAME,
            details="Task sent to RabbitMQ"
        )
        await update_request_state(request_id, "QUEUED", "Task sent to RabbitMQ")

        return JSONResponse(
            status_code=202,
            content={
                "status": "accepted",
                "request_id": request_id,
                "processed_by": API_INSTANCE_NAME,
                "message": "Task queued for processing"
            }
        )

    except Exception as e:
        await log_audit(
            request_id=request_id,
            action="TASK_QUEUED",
            status="failure",
            source=API_INSTANCE_NAME,
            details=str(e)
        )
        await update_request_state(request_id, "FAILED", f"RabbitMQ error: {str(e)}")
        raise HTTPException(status_code=500, detail=f"Failed to queue task: {str(e)}")


@app.get("/task/{request_id}")
async def get_task_status(request_id: str):
    """Get the current status of a task by request ID."""
    async with db_pool.acquire() as conn:
        states = await conn.fetch(
            """
            SELECT state, timestamp, service_name, details
            FROM request_states
            WHERE request_id = $1
            ORDER BY timestamp ASC
            """,
            request_id
        )

        if not states:
            raise HTTPException(status_code=404, detail="Request ID not found")

        return {
            "request_id": request_id,
            "states": [
                {
                    "state": row["state"],
                    "timestamp": row["timestamp"].isoformat(),
                    "service": row["service_name"],
                    "details": row["details"]
                }
                for row in states
            ]
        }


@app.get("/logs")
async def get_logs(limit: int = 50):
    """Get recent audit logs (for debugging/demonstration)."""
    async with db_pool.acquire() as conn:
        logs = await conn.fetch(
            """
            SELECT timestamp, service_name, request_id, action, status, source, details
            FROM audit_logs
            ORDER BY timestamp DESC
            LIMIT $1
            """,
            limit
        )

        return {
            "logs": [
                {
                    "timestamp": row["timestamp"].isoformat(),
                    "service": row["service_name"],
                    "request_id": row["request_id"],
                    "action": row["action"],
                    "status": row["status"],
                    "source": row["source"],
                    "details": row["details"]
                }
                for row in logs
            ]
        }
