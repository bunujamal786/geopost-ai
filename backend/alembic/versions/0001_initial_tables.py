"""Initial tables: users, houses, household_members, delivery_partners,
parcels, access_log.

Rules built into the schema:
- No full phone number outside users.phone_e164 (household_members keeps
  phone_last4 only).
- houses.entrance_point is the resident-confirmed entrance only.
- house_name, road, area and pin_code are required (as on the app's
  About your house screen, r7); pin_code is exactly 6 digits.
- access_log is append-only (UPDATE, DELETE and TRUNCATE raise an error) and
  its details may not hold coordinate or phone keys, at any depth.

Revision ID: 0001
Revises:
Create Date: 2026-11-27
"""

from alembic import op

revision = "0001"
down_revision = None
branch_labels = None
depends_on = None

TABLES_WITH_UPDATED_AT = ("users", "houses", "household_members", "delivery_partners", "parcels")

UPGRADE_SQL = r"""
-- Extensions come from docker/postgis/init; repeat here so a fresh database works too.
CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TYPE user_role AS ENUM ('resident', 'delivery_partner', 'admin');
CREATE TYPE user_status AS ENUM ('active', 'blocked');
CREATE TYPE verification_status AS ENUM ('pending', 'verified', 'needs_retake');
CREATE TYPE member_relationship AS ENUM ('owner', 'spouse', 'parent', 'child', 'tenant', 'other');
CREATE TYPE member_access AS ENUM ('full', 'id_and_entrance', 'id_only');
CREATE TYPE partner_status AS ENUM ('approved', 'blocked');
CREATE TYPE parcel_status AS ENUM ('assigned', 'delivered', 'problem');
CREATE TYPE parcel_handed_to AS ENUM ('resident', 'family_member', 'neighbour', 'left_at_gate');

CREATE FUNCTION set_updated_at() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END $$;

-- users ---------------------------------------------------------------
CREATE TABLE users (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  phone_e164    text NOT NULL,
  password_hash text,                    -- NULL until the user sets a password (Argon2 in B2)
  display_name  text,
  role          user_role   NOT NULL DEFAULT 'resident',
  status        user_status NOT NULL DEFAULT 'active',
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT users_phone_e164_key UNIQUE (phone_e164),
  CONSTRAINT users_phone_e164_format CHECK (phone_e164 ~ '^\+[1-9][0-9]{7,14}$')
);

-- houses --------------------------------------------------------------
CREATE TABLE houses (
  id                          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  house_code                  text NOT NULL,
  qr_token                    text NOT NULL DEFAULT encode(gen_random_bytes(24), 'hex'),
  owner_user_id               uuid NOT NULL REFERENCES users (id) ON DELETE RESTRICT,
  house_name                  text NOT NULL,
  road                        text NOT NULL,
  area                        text NOT NULL,
  pin_code                    text NOT NULL,
  entrance_point              geography(Point, 4326) NOT NULL,
  entrance_note               text,
  landmarks                   text[] NOT NULL DEFAULT '{}',
  verification_status         verification_status NOT NULL DEFAULT 'pending',
  delivery_consent            boolean NOT NULL DEFAULT false,
  delivery_consent_changed_at timestamptz,
  calls_allowed               boolean NOT NULL DEFAULT false,
  calls_allowed_changed_at    timestamptz,
  created_at                  timestamptz NOT NULL DEFAULT now(),
  updated_at                  timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT houses_house_code_key UNIQUE (house_code),
  CONSTRAINT houses_qr_token_key UNIQUE (qr_token),
  CONSTRAINT houses_house_code_format CHECK (house_code ~ '^GP-[A-Z0-9]{3}-[A-Z0-9]{3}-[A-Z0-9]{3}$'),
  CONSTRAINT houses_qr_token_length CHECK (length(qr_token) >= 32),
  CONSTRAINT houses_house_name_not_blank CHECK (btrim(house_name) <> ''),
  CONSTRAINT houses_road_not_blank CHECK (btrim(road) <> ''),
  CONSTRAINT houses_area_not_blank CHECK (btrim(area) <> ''),
  CONSTRAINT houses_pin_code_format CHECK (pin_code ~ '^[0-9]{6}$')
);
CREATE INDEX houses_entrance_point_gist ON houses USING gist (entrance_point);
CREATE INDEX houses_owner_user_id_idx ON houses (owner_user_id);

-- household_members (no full phone number: last 4 digits only) --------
CREATE TABLE household_members (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  house_id     uuid NOT NULL REFERENCES houses (id) ON DELETE CASCADE,
  user_id      uuid REFERENCES users (id) ON DELETE SET NULL,
  name         text NOT NULL,
  relationship member_relationship NOT NULL,
  access_level member_access NOT NULL DEFAULT 'id_only',
  phone_last4  text,
  created_at   timestamptz NOT NULL DEFAULT now(),
  updated_at   timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT household_members_phone_last4_format CHECK (phone_last4 ~ '^[0-9]{4}$')
);
CREATE INDEX household_members_house_id_idx ON household_members (house_id);

-- delivery_partners (added by the pilot team only) ---------------------
CREATE TABLE delivery_partners (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid NOT NULL REFERENCES users (id) ON DELETE RESTRICT,
  hub_name    text NOT NULL,
  status      partner_status NOT NULL DEFAULT 'approved',
  approved_by uuid REFERENCES users (id) ON DELETE SET NULL,
  approved_at timestamptz,
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT delivery_partners_user_id_key UNIQUE (user_id)
);

-- parcels -------------------------------------------------------------
CREATE TABLE parcels (
  id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  house_id            uuid NOT NULL REFERENCES houses (id) ON DELETE RESTRICT,
  assigned_partner_id uuid NOT NULL REFERENCES delivery_partners (id) ON DELETE RESTRICT,
  delivery_date       date NOT NULL,
  recipient_name      text NOT NULL,
  status              parcel_status NOT NULL DEFAULT 'assigned',
  handed_to           parcel_handed_to,
  completed_at        timestamptz,
  access_ends_at      timestamptz,
  created_at          timestamptz NOT NULL DEFAULT now(),
  updated_at          timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX parcels_partner_date_idx ON parcels (assigned_partner_id, delivery_date);
CREATE INDEX parcels_house_id_idx ON parcels (house_id);

-- access_log (append-only) --------------------------------------------
-- TRUE if a jsonb value holds a coordinate or phone key at any depth.
CREATE FUNCTION jsonb_has_forbidden_key(j jsonb) RETURNS boolean
LANGUAGE plpgsql IMMUTABLE STRICT AS $$
DECLARE
  k text;
  v jsonb;
BEGIN
  IF jsonb_typeof(j) = 'object' THEN
    FOR k, v IN SELECT key, value FROM jsonb_each(j) LOOP
      IF lower(k) IN ('lat', 'lon', 'lng', 'latitude', 'longitude',
                      'phone', 'phone_number', 'phone_e164') THEN
        RETURN true;
      END IF;
      IF jsonb_has_forbidden_key(v) THEN
        RETURN true;
      END IF;
    END LOOP;
  ELSIF jsonb_typeof(j) = 'array' THEN
    FOR v IN SELECT value FROM jsonb_array_elements(j) LOOP
      IF jsonb_has_forbidden_key(v) THEN
        RETURN true;
      END IF;
    END LOOP;
  END IF;
  RETURN false;
END $$;

CREATE TABLE access_log (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  at            timestamptz NOT NULL DEFAULT now(),
  actor_user_id uuid REFERENCES users (id) ON DELETE RESTRICT,
  actor_role    user_role,
  action        text NOT NULL,
  house_id      uuid REFERENCES houses (id) ON DELETE RESTRICT,
  parcel_id     uuid REFERENCES parcels (id) ON DELETE RESTRICT,
  details       jsonb NOT NULL DEFAULT '{}'::jsonb,
  CONSTRAINT access_log_action_not_blank CHECK (btrim(action) <> ''),
  CONSTRAINT access_log_details_is_object CHECK (jsonb_typeof(details) = 'object'),
  CONSTRAINT access_log_details_no_location_or_phone CHECK (NOT jsonb_has_forbidden_key(details))
);
CREATE INDEX access_log_house_id_at_idx ON access_log (house_id, at);
CREATE INDEX access_log_actor_user_id_at_idx ON access_log (actor_user_id, at);

CREATE FUNCTION access_log_append_only() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'access_log is append-only: % is not allowed', TG_OP
    USING ERRCODE = 'insufficient_privilege';
END $$;

CREATE TRIGGER access_log_no_update_delete
  BEFORE UPDATE OR DELETE ON access_log
  FOR EACH ROW EXECUTE FUNCTION access_log_append_only();
CREATE TRIGGER access_log_no_truncate
  BEFORE TRUNCATE ON access_log
  FOR EACH STATEMENT EXECUTE FUNCTION access_log_append_only();
"""

DOWNGRADE_SQL = """
DROP TABLE IF EXISTS access_log;
DROP FUNCTION IF EXISTS access_log_append_only();
DROP FUNCTION IF EXISTS jsonb_has_forbidden_key(jsonb);
DROP TABLE IF EXISTS parcels;
DROP TABLE IF EXISTS delivery_partners;
DROP TABLE IF EXISTS household_members;
DROP TABLE IF EXISTS houses;
DROP TABLE IF EXISTS users;
DROP FUNCTION IF EXISTS set_updated_at();
DROP TYPE IF EXISTS parcel_handed_to;
DROP TYPE IF EXISTS parcel_status;
DROP TYPE IF EXISTS partner_status;
DROP TYPE IF EXISTS member_access;
DROP TYPE IF EXISTS member_relationship;
DROP TYPE IF EXISTS verification_status;
DROP TYPE IF EXISTS user_status;
DROP TYPE IF EXISTS user_role;
"""


def upgrade() -> None:
    op.execute(UPGRADE_SQL)
    for table in TABLES_WITH_UPDATED_AT:
        op.execute(
            f"CREATE TRIGGER {table}_set_updated_at BEFORE UPDATE ON {table} "
            "FOR EACH ROW EXECUTE FUNCTION set_updated_at()"
        )


def downgrade() -> None:
    # Extensions stay (they belong to the database set-up, not this migration).
    op.execute(DOWNGRADE_SQL)
