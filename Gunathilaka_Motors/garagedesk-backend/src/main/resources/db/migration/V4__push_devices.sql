-- Version 4: phones that receive push notifications (Firebase Cloud Messaging).

-- One row per app installation. The token comes from Firebase on the phone and is sent after sign-in.
-- token_version is the account's token_version at registration: after a password change or reset,
-- phones signed in with the old password stop getting notifications until they sign in again.
CREATE TABLE device_tokens (
  token          text        PRIMARY KEY CHECK (length(token) BETWEEN 20 AND 4096),
  user_id        uuid        NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  token_version  integer     NOT NULL,
  platform       text        NOT NULL DEFAULT 'android' CHECK (platform IN ('android', 'ios')),
  created_at     timestamptz NOT NULL DEFAULT now(),
  last_seen_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX device_tokens_user_idx ON device_tokens (user_id);
