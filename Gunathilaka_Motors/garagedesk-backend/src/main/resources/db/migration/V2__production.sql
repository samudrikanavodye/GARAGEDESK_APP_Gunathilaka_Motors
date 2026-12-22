-- Production additions: account security and safe replay of changes made offline.

-- Raised when a password is changed or an account is disabled, so old sign-ins stop working.
ALTER TABLE users ADD COLUMN token_version integer NOT NULL DEFAULT 0;
ALTER TABLE users ADD COLUMN last_login_at timestamptz;

-- Each change a phone sends carries an Idempotency-Key. The first answer is stored here,
-- so a change that is sent twice (lost connection, retry) is applied only once.
CREATE TABLE processed_ops (
  id          uuid PRIMARY KEY,
  user_id     uuid NOT NULL,
  method      text NOT NULL,
  path        text NOT NULL,
  status      integer NOT NULL,
  response    text NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX processed_ops_created_idx ON processed_ops (created_at);

-- Faster offline sync window queries
CREATE INDEX invoices_status_idx ON invoices (status);
CREATE INDEX jobs_updated_idx ON jobs (updated_at);
