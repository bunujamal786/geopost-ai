"""Auth tables (sessions, otp_codes, auth_tickets, auth_attempts) and account
deletion support.

- Only hashes are stored: sha256 of session tokens and tickets, a salted hash
  of OTP codes, sha256 of the phone (or IP) as the rate-limit key. No phone
  column in any of the new tables.
- Account deletion: user_status gets 'deleted'; a deleted user is a tombstone
  (phone, password_hash, display_name all NULL). A deleted house takes its
  parcels with it. access_log links (actor, house, parcel) turn NULL when the
  row they point at is deleted; the append-only trigger allows exactly that
  UPDATE and nothing else.

Revision ID: 0002
Revises: 0001
Create Date: 2026-11-27
"""

from alembic import op

revision = "0002"
down_revision = "0001"
branch_labels = None
depends_on = None

UPGRADE_SQL = r"""
-- Account deletion support ------------------------------------------------
-- (The new enum value cannot be used in this transaction, so the CHECKs
--  compare status::text.)
ALTER TYPE user_status ADD VALUE IF NOT EXISTS 'deleted';

ALTER TABLE users ALTER COLUMN phone_e164 DROP NOT NULL;
ALTER TABLE users ADD CONSTRAINT users_phone_required_unless_deleted
  CHECK (status::text = 'deleted' OR phone_e164 IS NOT NULL);
ALTER TABLE users ADD CONSTRAINT users_deleted_is_tombstone
  CHECK (status::text <> 'deleted'
         OR (phone_e164 IS NULL AND password_hash IS NULL AND display_name IS NULL));

ALTER TABLE parcels DROP CONSTRAINT parcels_house_id_fkey;
ALTER TABLE parcels ADD CONSTRAINT parcels_house_id_fkey
  FOREIGN KEY (house_id) REFERENCES houses (id) ON DELETE CASCADE;

ALTER TABLE access_log DROP CONSTRAINT access_log_actor_user_id_fkey;
ALTER TABLE access_log ADD CONSTRAINT access_log_actor_user_id_fkey
  FOREIGN KEY (actor_user_id) REFERENCES users (id) ON DELETE SET NULL;
ALTER TABLE access_log DROP CONSTRAINT access_log_house_id_fkey;
ALTER TABLE access_log ADD CONSTRAINT access_log_house_id_fkey
  FOREIGN KEY (house_id) REFERENCES houses (id) ON DELETE SET NULL;
ALTER TABLE access_log DROP CONSTRAINT access_log_parcel_id_fkey;
ALTER TABLE access_log ADD CONSTRAINT access_log_parcel_id_fkey
  FOREIGN KEY (parcel_id) REFERENCES parcels (id) ON DELETE SET NULL;

-- Append-only, except that the three link columns may turn NULL (and nothing
-- else may change). DELETE and TRUNCATE still always fail.
CREATE OR REPLACE FUNCTION access_log_append_only() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'UPDATE'
     AND (NEW.id, NEW.at, NEW.actor_role, NEW.action, NEW.details)
         IS NOT DISTINCT FROM (OLD.id, OLD.at, OLD.actor_role, OLD.action, OLD.details)
     AND (NEW.actor_user_id IS NOT DISTINCT FROM OLD.actor_user_id OR NEW.actor_user_id IS NULL)
     AND (NEW.house_id IS NOT DISTINCT FROM OLD.house_id OR NEW.house_id IS NULL)
     AND (NEW.parcel_id IS NOT DISTINCT FROM OLD.parcel_id OR NEW.parcel_id IS NULL)
  THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION 'access_log is append-only: % is not allowed', TG_OP
    USING ERRCODE = 'insufficient_privilege';
END $$;

-- Auth tables -----------------------------------------------------------------
CREATE TYPE otp_purpose AS ENUM ('signup', 'login', 'reset', 'setup');
CREATE TYPE ticket_purpose AS ENUM ('signup', 'reset', 'setup');
CREATE TYPE auth_attempt_kind AS ENUM ('otp_send', 'login_fail');

CREATE TABLE sessions (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id      uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  token_hash   text NOT NULL,
  created_at   timestamptz NOT NULL DEFAULT now(),
  expires_at   timestamptz NOT NULL,
  last_used_at timestamptz NOT NULL DEFAULT now(),
  revoked_at   timestamptz,
  CONSTRAINT sessions_token_hash_key UNIQUE (token_hash),
  CONSTRAINT sessions_token_hash_sha256 CHECK (token_hash ~ '^[0-9a-f]{64}$')
);
CREATE INDEX sessions_user_id_idx ON sessions (user_id);

CREATE TABLE otp_codes (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  phone_hash  text NOT NULL,
  purpose     otp_purpose NOT NULL,
  code_hash   text NOT NULL,
  salt        text NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now(),
  expires_at  timestamptz NOT NULL,
  used_at     timestamptz,
  wrong_tries integer NOT NULL DEFAULT 0,
  CONSTRAINT otp_codes_phone_hash_sha256 CHECK (phone_hash ~ '^[0-9a-f]{64}$'),
  CONSTRAINT otp_codes_wrong_tries_range CHECK (wrong_tries >= 0)
);
CREATE INDEX otp_codes_phone_purpose_idx ON otp_codes (phone_hash, purpose, created_at);

CREATE TABLE auth_tickets (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid REFERENCES users (id) ON DELETE CASCADE,
  phone_hash  text NOT NULL,
  purpose     ticket_purpose NOT NULL,
  ticket_hash text NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now(),
  expires_at  timestamptz NOT NULL,
  used_at     timestamptz,
  CONSTRAINT auth_tickets_ticket_hash_key UNIQUE (ticket_hash),
  CONSTRAINT auth_tickets_ticket_hash_sha256 CHECK (ticket_hash ~ '^[0-9a-f]{64}$'),
  CONSTRAINT auth_tickets_phone_hash_sha256 CHECK (phone_hash ~ '^[0-9a-f]{64}$')
);
CREATE INDEX auth_tickets_phone_hash_idx ON auth_tickets (phone_hash);

CREATE TABLE auth_attempts (
  id       bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  kind     auth_attempt_kind NOT NULL,
  key_hash text NOT NULL,
  at       timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT auth_attempts_key_hash_sha256 CHECK (key_hash ~ '^[0-9a-f]{64}$')
);
CREATE INDEX auth_attempts_kind_key_at_idx ON auth_attempts (kind, key_hash, at);
"""

DOWNGRADE_SQL = r"""
DROP TABLE IF EXISTS auth_attempts;
DROP TABLE IF EXISTS auth_tickets;
DROP TABLE IF EXISTS otp_codes;
DROP TABLE IF EXISTS sessions;
DROP TYPE IF EXISTS auth_attempt_kind;
DROP TYPE IF EXISTS ticket_purpose;
DROP TYPE IF EXISTS otp_purpose;

CREATE OR REPLACE FUNCTION access_log_append_only() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'access_log is append-only: % is not allowed', TG_OP
    USING ERRCODE = 'insufficient_privilege';
END $$;

ALTER TABLE access_log DROP CONSTRAINT access_log_parcel_id_fkey;
ALTER TABLE access_log ADD CONSTRAINT access_log_parcel_id_fkey
  FOREIGN KEY (parcel_id) REFERENCES parcels (id) ON DELETE RESTRICT;
ALTER TABLE access_log DROP CONSTRAINT access_log_house_id_fkey;
ALTER TABLE access_log ADD CONSTRAINT access_log_house_id_fkey
  FOREIGN KEY (house_id) REFERENCES houses (id) ON DELETE RESTRICT;
ALTER TABLE access_log DROP CONSTRAINT access_log_actor_user_id_fkey;
ALTER TABLE access_log ADD CONSTRAINT access_log_actor_user_id_fkey
  FOREIGN KEY (actor_user_id) REFERENCES users (id) ON DELETE RESTRICT;

ALTER TABLE parcels DROP CONSTRAINT parcels_house_id_fkey;
ALTER TABLE parcels ADD CONSTRAINT parcels_house_id_fkey
  FOREIGN KEY (house_id) REFERENCES houses (id) ON DELETE RESTRICT;

-- Deleted-user tombstones cannot exist in 0001: refuse rather than lose them silently.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM users WHERE status::text = 'deleted') THEN
    RAISE EXCEPTION 'downgrade refused: deleted users exist (0001 has no deleted status)';
  END IF;
END $$;

ALTER TABLE users DROP CONSTRAINT users_deleted_is_tombstone;
ALTER TABLE users DROP CONSTRAINT users_phone_required_unless_deleted;
ALTER TABLE users ALTER COLUMN phone_e164 SET NOT NULL;

-- Postgres cannot remove an enum value: rebuild the type without 'deleted'.
ALTER TABLE users ALTER COLUMN status DROP DEFAULT;
ALTER TYPE user_status RENAME TO user_status_b2;
CREATE TYPE user_status AS ENUM ('active', 'blocked');
ALTER TABLE users ALTER COLUMN status TYPE user_status USING status::text::user_status;
ALTER TABLE users ALTER COLUMN status SET DEFAULT 'active';
DROP TYPE user_status_b2;
"""


def upgrade() -> None:
    op.execute(UPGRADE_SQL)


def downgrade() -> None:
    op.execute(DOWNGRADE_SQL)
