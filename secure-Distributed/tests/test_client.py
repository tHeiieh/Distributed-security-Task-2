#!/usr/bin/env python3
"""
Test client for the Secure Distributed System.
Demonstrates:
- Normal requests with JWT authentication
- Load balancing across API instances
- Rate limiting
- Unauthorized request handling
- Task status tracking
"""

import sys
import time
import json
import jwt
import requests
from datetime import datetime, timedelta, timezone

# Configuration
BASE_URL_HTTP = "http://localhost:8080"
BASE_URL_HTTPS = "https://localhost:8443"
JWT_SECRET = "supersecretkey123"
USE_HTTPS = True  # Set to False for MITM HTTP demonstration

# Disable SSL warnings for self-signed certs
import urllib3
urllib3.disable_warnings(urllib3.exceptions.InsecureRequestWarning)

# For local testing with self-signed certs, disable verification
VERIFY_SSL = False


def get_base_url():
    return BASE_URL_HTTPS if USE_HTTPS else BASE_URL_HTTP


def generate_jwt(user="testuser", exp_minutes=30):
    """Generate a valid JWT token."""
    payload = {
        "sub": user,
        "iat": datetime.now(timezone.utc),
        "exp": datetime.now(timezone.utc) + timedelta(minutes=exp_minutes),
        "role": "user"
    }
    return jwt.encode(payload, JWT_SECRET, algorithm="HS256")


def generate_expired_jwt():
    """Generate an expired JWT token."""
    payload = {
        "sub": "testuser",
        "iat": datetime.now(timezone.utc),
        "exp": datetime.now(timezone.utc) - timedelta(hours=1),
        "role": "user"
    }
    return jwt.encode(payload, JWT_SECRET, algorithm="HS256")


def test_normal_request():
    """Test 1: Normal request with valid JWT."""
    print("\n" + "="*60)
    print("TEST 1: Normal Request with Valid JWT")
    print("="*60)

    token = generate_jwt()
    print(f"DEBUG_TOKEN (Copy this for manual test):\n{token}\n")
    headers = {
        "Authorization": f"Bearer {token}",
        "Content-Type": "application/json"
    }
    data = {"message": "Hello from client", "action": "process_data"}

    try:
        response = requests.post(
            f"{get_base_url()}/task",
            headers=headers,
            json=data,
            verify=VERIFY_SSL
        )
        print(f"Status Code: {response.status_code}")
        result = response.json()
        print(f"Response: {json.dumps(result, indent=2)}")
        return result.get("request_id")
    except Exception as e:
        print(f"Error: {e}")
        return None


def test_load_balancing(num_requests=6):
    """Test 2: Load balancing - send multiple requests and check distribution."""
    print("\n" + "="*60)
    print(f"TEST 2: Load Balancing ({num_requests} requests)")
    print("="*60)

    token = generate_jwt()
    headers = {
        "Authorization": f"Bearer {token}",
        "Content-Type": "application/json"
    }

    instances_seen = {}

    for i in range(num_requests):
        try:
            response = requests.post(
                f"{get_base_url()}/task",
                headers=headers,
                json={"request_num": i + 1},
                verify=VERIFY_SSL
            )
            result = response.json()
            instance = result.get("processed_by", "unknown")
            instances_seen[instance] = instances_seen.get(instance, 0) + 1
            print(f"  Request {i+1}: {instance}")
            time.sleep(0.2)
        except Exception as e:
            print(f"  Request {i+1}: Error - {e}")

    print(f"\nDistribution: {json.dumps(instances_seen, indent=2)}")
    print(f"Unique instances: {len(instances_seen)}")
    return instances_seen


def test_unauthorized_request():
    """Test 3: Request without JWT."""
    print("\n" + "="*60)
    print("TEST 3: Unauthorized Request (No JWT)")
    print("="*60)

    headers = {"Content-Type": "application/json"}

    try:
        response = requests.post(
            f"{get_base_url()}/task",
            headers=headers,
            json={"message": "No auth"},
            verify=VERIFY_SSL
        )
        print(f"Status Code: {response.status_code}")
        result = response.json()
        print(f"Response: {json.dumps(result, indent=2)}")
        return response.status_code == 401
    except Exception as e:
        print(f"Error: {e}")
        return False


def test_invalid_jwt():
    """Test 4: Request with invalid JWT."""
    print("\n" + "="*60)
    print("TEST 4: Invalid JWT")
    print("="*60)

    headers = {
        "Authorization": "Bearer invalid.token.here",
        "Content-Type": "application/json"
    }

    try:
        response = requests.post(
            f"{get_base_url()}/task",
            headers=headers,
            json={"message": "Bad token"},
            verify=VERIFY_SSL
        )
        print(f"Status Code: {response.status_code}")
        result = response.json()
        print(f"Response: {json.dumps(result, indent=2)}")
        return response.status_code == 401
    except Exception as e:
        print(f"Error: {e}")
        return False


def test_expired_jwt():
    """Test 5: Request with expired JWT."""
    print("\n" + "="*60)
    print("TEST 5: Expired JWT")
    print("="*60)

    token = generate_expired_jwt()
    headers = {
        "Authorization": f"Bearer {token}",
        "Content-Type": "application/json"
    }

    try:
        response = requests.post(
            f"{get_base_url()}/task",
            headers=headers,
            json={"message": "Expired token"},
            verify=VERIFY_SSL
        )
        print(f"Status Code: {response.status_code}")
        result = response.json()
        print(f"Response: {json.dumps(result, indent=2)}")
        return response.status_code == 401
    except Exception as e:
        print(f"Error: {e}")
        return False


def test_rate_limiting(num_requests=35):
    """Test 6: Rate limiting - send many requests quickly."""
    print("\n" + "="*60)
    print(f"TEST 6: Rate Limiting ({num_requests} rapid requests)")
    print("="*60)

    token = generate_jwt(exp_minutes=60)
    headers = {
        "Authorization": f"Bearer {token}",
        "Content-Type": "application/json"
    }

    success_count = 0
    rate_limited_count = 0

    # Send requests as fast as possible to trigger rate limiting
    for i in range(num_requests):
        try:
            response = requests.post(
                f"{get_base_url()}/task",
                headers=headers,
                json={"request_num": i + 1},
                verify=VERIFY_SSL
            )
            if response.status_code == 202:
                success_count += 1
            elif response.status_code == 429:
                rate_limited_count += 1
                if rate_limited_count == 1:
                    print(f"  Rate limiting kicked in at request {i+1}")
        except Exception as e:
            print(f"  Request {i+1}: Error - {e}")

    print(f"Successful: {success_count}")
    print(f"Rate Limited (429): {rate_limited_count}")
    return rate_limited_count > 0


def test_task_status_tracking(request_id):
    """Test 7: Track task state transitions."""
    print("\n" + "="*60)
    print("TEST 7: Task State Tracking")
    print("="*60)

    if not request_id:
        print("No request ID available for tracking")
        return

    # Wait for processing
    time.sleep(3)

    try:
        response = requests.get(
            f"{get_base_url()}/task/{request_id}",
            verify=VERIFY_SSL
        )
        print(f"Status Code: {response.status_code}")
        result = response.json()
        print(f"Request ID: {result.get('request_id')}")
        print("State Transitions:")
        for state in result.get("states", []):
            print(f"  {state['state']:20} | {state['timestamp']} | {state['service']}")
        return result
    except Exception as e:
        print(f"Error: {e}")
        return None


def test_audit_logs():
    """Test 8: View recent audit logs."""
    print("\n" + "="*60)
    print("TEST 8: Recent Audit Logs")
    print("="*60)

    try:
        response = requests.get(
            f"{get_base_url()}/logs?limit=10",
            verify=VERIFY_SSL
        )
        print(f"Status Code: {response.status_code}")
        result = response.json()
        for log in result.get("logs", [])[:5]:
            print(f"  [{log['timestamp']}] {log['service']:10} | {log['action']:20} | {log['status']:8} | {log['request_id']}")
        return result
    except Exception as e:
        print(f"Error: {e}")
        return None


def run_all_tests():
    """Run all tests."""
    print("\n" + "#"*60)
    print("# SECURE DISTRIBUTED SYSTEM - TEST SUITE")
    print(f"# Mode: {'HTTPS' if USE_HTTPS else 'HTTP (MITM Demo)'}")
    print("#"*60)

    results = {}

    # Test 1: Normal request
    request_id = test_normal_request()
    results["normal_request"] = request_id is not None

    # Test 2: Load balancing
    instances = test_load_balancing()
    results["load_balancing"] = len(instances) >= 2

    # Test 3: Unauthorized
    results["unauthorized_blocked"] = test_unauthorized_request()

    # Test 4: Invalid JWT
    results["invalid_jwt_blocked"] = test_invalid_jwt()

    # Test 5: Expired JWT
    results["expired_jwt_blocked"] = test_expired_jwt()

    # Test 6: Rate limiting
    results["rate_limiting"] = test_rate_limiting()

    # Test 7: Task state tracking (uses request_id from Test 1)
    time.sleep(3)
    states = test_task_status_tracking(request_id)
    results["state_tracking"] = states is not None and len(states.get("states", [])) >= 3

    # Test 8: Audit logs
    logs = test_audit_logs()
    results["audit_logging"] = logs is not None and len(logs.get("logs", [])) > 0

    # Summary
    print("\n" + "="*60)
    print("TEST SUMMARY")
    print("="*60)
    for test_name, passed in results.items():
        status = "PASS" if passed else "FAIL"
        print(f"  {test_name:30} [{status}]")

    total = len(results)
    passed = sum(1 for v in results.values() if v)
    print(f"\nTotal: {passed}/{total} tests passed")
    return results


if __name__ == "__main__":
    if "--http" in sys.argv:
        USE_HTTPS = False
        print("Running in HTTP mode (for MITM demonstration)")

    run_all_tests()
