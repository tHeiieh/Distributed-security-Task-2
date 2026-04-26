import os
import json
import asyncio
from datetime import datetime, timezone

import asyncpg
import aio_pika

# Configuration
DATABASE_URL = os.getenv("DATABASE_URL", "postgresql://audituser:auditpass@db:5432/auditdb")
RABBITMQ_URL = os.getenv("RABBITMQ_URL", "amqp://rabbituser:rabbitpass@rabbitmq:5672/")
WORKER_NAME = os.getenv("WORKER_NAME", "worker1")

# Global connections
db_pool = None
rabbitmq_connection = None


async def log_audit(request_id: str, action: str, status: str, source: str, details: str = ""):
    """Log an audit entry to the database."""
    async with db_pool.acquire() as conn:
        await conn.execute(
            """
            INSERT INTO audit_logs (timestamp, service_name, request_id, action, status, source, details)
            VALUES ($1, $2, $3, $4, $5, $6, $7)
            """,
            datetime.now(timezone.utc),
            WORKER_NAME,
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
            WORKER_NAME,
            details
        )


async def process_task(task_data: dict) -> dict:
    """
    Simulate task processing.
    In a real system, this would perform actual work.
    """
    request_id = task_data.get("request_id")

    # Simulate processing time
    await asyncio.sleep(1)

    # Return processing result
    return {
        "request_id": request_id,
        "result": "Task processed successfully",
        "processed_by": WORKER_NAME,
        "input_data": task_data.get("task_data", {}),
        "processing_time": "1s"
    }


async def on_message(message: aio_pika.IncomingMessage):
    """Callback when a message is received from the queue."""
    async with message.process():
        request_id = None

        try:
            # Parse message
            body = json.loads(message.body.decode())
            request_id = body.get("request_id")
            source_service = body.get("source_service")

            if not request_id:
                await log_audit(
                    request_id="unknown",
                    action="MESSAGE_CONSUMED",
                    status="failure",
                    source=WORKER_NAME,
                    details="Missing request_id in message"
                )
                return

            # Step 1: Log CONSUMED state
            await log_audit(
                request_id=request_id,
                action="MESSAGE_CONSUMED",
                status="success",
                source=WORKER_NAME,
                details=f"Message consumed from {source_service}"
            )
            await update_request_state(request_id, "CONSUMED", f"Consumed by {WORKER_NAME} from {source_service}")

            # Step 2: Verify service identity (validate that source_service is a known API instance)
            known_services = ["api1", "api2", "api3"]
            if source_service not in known_services:
                await log_audit(
                    request_id=request_id,
                    action="SERVICE_VALIDATION",
                    status="failure",
                    source=WORKER_NAME,
                    details=f"Unknown source service: {source_service}"
                )
                await update_request_state(request_id, "FAILED", f"Unknown source service: {source_service}")
                return

            await log_audit(
                request_id=request_id,
                action="SERVICE_VALIDATION",
                status="success",
                source=WORKER_NAME,
                details=f"Verified service identity: {source_service}"
            )

            # Step 3: Process the task
            result = await process_task(body)

            # Step 4: Log PROCESSED state
            await log_audit(
                request_id=request_id,
                action="TASK_PROCESSED",
                status="success",
                source=WORKER_NAME,
                details=f"Task processed by {WORKER_NAME}"
            )
            await update_request_state(request_id, "PROCESSED", f"Processed by {WORKER_NAME}")

            print(f"[{WORKER_NAME}] Task {request_id} processed successfully")

        except json.JSONDecodeError as e:
            await log_audit(
                request_id=request_id or "unknown",
                action="MESSAGE_CONSUMED",
                status="failure",
                source=WORKER_NAME,
                details=f"Invalid JSON: {str(e)}"
            )
            if request_id:
                await update_request_state(request_id, "FAILED", f"Invalid JSON: {str(e)}")

        except Exception as e:
            await log_audit(
                request_id=request_id or "unknown",
                action="TASK_PROCESSED",
                status="failure",
                source=WORKER_NAME,
                details=str(e)
            )
            if request_id:
                await update_request_state(request_id, "FAILED", str(e))
            print(f"[{WORKER_NAME}] Error processing task: {e}")


async def main():
    """Main worker entry point."""
    global db_pool, rabbitmq_connection

    print(f"[{WORKER_NAME}] Starting worker...")

    # Initialize database connection
    db_pool = await asyncpg.create_pool(DATABASE_URL)
    print(f"[{WORKER_NAME}] Connected to database")

    # Connect to RabbitMQ
    rabbitmq_connection = await aio_pika.connect_robust(RABBITMQ_URL)
    print(f"[{WORKER_NAME}] Connected to RabbitMQ")

    # Create channel and declare queue
    channel = await rabbitmq_connection.channel()
    await channel.set_qos(prefetch_count=10)

    queue = await channel.declare_queue("task_queue", durable=True)

    print(f"[{WORKER_NAME}] Waiting for messages...")

    # Start consuming messages
    await queue.consume(on_message)

    # Keep the worker running
    try:
        await asyncio.Future()
    except asyncio.CancelledError:
        print(f"[{WORKER_NAME}] Shutting down...")
    finally:
        if db_pool:
            await db_pool.close()
        if rabbitmq_connection:
            await rabbitmq_connection.close()


if __name__ == "__main__":
    asyncio.run(main())
