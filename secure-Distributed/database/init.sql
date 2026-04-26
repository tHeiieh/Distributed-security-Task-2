-- Database initialization script
-- Creates tables for audit logging and request state tracking

-- Audit logs table
CREATE TABLE IF NOT EXISTS audit_logs (
    id SERIAL PRIMARY KEY,
    timestamp TIMESTAMP WITH TIME ZONE NOT NULL,
    service_name VARCHAR(100) NOT NULL,
    request_id VARCHAR(100) NOT NULL,
    action VARCHAR(100) NOT NULL,
    status VARCHAR(20) NOT NULL CHECK (status IN ('success', 'failure')),
    source VARCHAR(100) NOT NULL,
    details TEXT,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

-- Request states table
CREATE TABLE IF NOT EXISTS request_states (
    id SERIAL PRIMARY KEY,
    request_id VARCHAR(100) NOT NULL,
    state VARCHAR(50) NOT NULL CHECK (state IN ('RECEIVED', 'AUTHENTICATED', 'QUEUED', 'CONSUMED', 'PROCESSED', 'FAILED')),
    timestamp TIMESTAMP WITH TIME ZONE NOT NULL,
    service_name VARCHAR(100) NOT NULL,
    details TEXT,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

-- Index for faster lookups
CREATE INDEX IF NOT EXISTS idx_audit_logs_request_id ON audit_logs(request_id);
CREATE INDEX IF NOT EXISTS idx_audit_logs_timestamp ON audit_logs(timestamp);
CREATE INDEX IF NOT EXISTS idx_request_states_request_id ON request_states(request_id);
CREATE INDEX IF NOT EXISTS idx_request_states_timestamp ON request_states(timestamp);
