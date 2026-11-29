"""House data (B3): the two GPS readings, entrance source, text rules, photos.

- houses: the inside GPS reading and the entrance GPS reading, each optional
  and each all-or-nothing (point + accuracy in metres 0-1000 + captured time).
  They stay separate from entrance_point (the resident-confirmed pin, CLAUDE.md:
  three values, never mixed). entrance_source says how the pin was placed;
  a hand-placed pin is 'resident_confirmed', never a GPS reading.
- Text rules, the same as the app: house name 1-60, road 1-80, area 1-80
  characters, PIN 6 digits with first digit 1-9, entrance note 0-200, max 6
  landmarks of max 40 characters, household member name 1-60.
- house_photos: one gate and one house photo per house. Files live outside
  the database and outside Git (PHOTO_DIR), named by a random UUID only.

Revision ID: 0004
Revises: 0003
Create Date: 2026-11-29
"""

from alembic import op

revision = "0004"
down_revision = "0003"
branch_labels = None
depends_on = None

UPGRADE_SQL = r"""
CREATE TYPE entrance_source AS ENUM ('resident_confirmed', 'gps_reading');
CREATE TYPE photo_kind AS ENUM ('gate', 'house');

-- TRUE when the landmark list keeps the app's rules (max 6, each 1-40 characters).
CREATE FUNCTION landmarks_ok(lm text[]) RETURNS boolean
LANGUAGE sql IMMUTABLE STRICT AS $$
  SELECT cardinality(lm) <= 6
     AND NOT EXISTS (SELECT 1 FROM unnest(lm) AS x
                     WHERE x IS NULL OR btrim(x) = '' OR char_length(x) > 40)
$$;

ALTER TABLE houses
  ADD COLUMN inside_point             geography(Point, 4326),
  ADD COLUMN inside_accuracy_m        real,
  ADD COLUMN inside_captured_at       timestamptz,
  ADD COLUMN entrance_gps_point       geography(Point, 4326),
  ADD COLUMN entrance_gps_accuracy_m  real,
  ADD COLUMN entrance_gps_captured_at timestamptz,
  ADD COLUMN entrance_source          entrance_source NOT NULL DEFAULT 'resident_confirmed',
  ADD CONSTRAINT houses_inside_reading_complete CHECK (
    (inside_point IS NULL AND inside_accuracy_m IS NULL AND inside_captured_at IS NULL)
    OR (inside_point IS NOT NULL AND inside_accuracy_m IS NOT NULL AND inside_captured_at IS NOT NULL)),
  ADD CONSTRAINT houses_entrance_reading_complete CHECK (
    (entrance_gps_point IS NULL AND entrance_gps_accuracy_m IS NULL AND entrance_gps_captured_at IS NULL)
    OR (entrance_gps_point IS NOT NULL AND entrance_gps_accuracy_m IS NOT NULL
        AND entrance_gps_captured_at IS NOT NULL)),
  ADD CONSTRAINT houses_inside_accuracy_range CHECK (inside_accuracy_m BETWEEN 0 AND 1000),
  ADD CONSTRAINT houses_entrance_accuracy_range CHECK (entrance_gps_accuracy_m BETWEEN 0 AND 1000),
  ADD CONSTRAINT houses_house_name_length CHECK (char_length(house_name) <= 60),
  ADD CONSTRAINT houses_road_length CHECK (char_length(road) <= 80),
  ADD CONSTRAINT houses_area_length CHECK (char_length(area) <= 80),
  ADD CONSTRAINT houses_pin_code_first_digit CHECK (pin_code ~ '^[1-9][0-9]{5}$'),
  ADD CONSTRAINT houses_entrance_note_length CHECK (char_length(entrance_note) <= 200),
  ADD CONSTRAINT houses_landmarks_rules CHECK (landmarks_ok(landmarks));

ALTER TABLE household_members
  ADD CONSTRAINT household_members_name_length
  CHECK (btrim(name) <> '' AND char_length(name) <= 60);

CREATE TABLE house_photos (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  house_id     uuid NOT NULL REFERENCES houses (id) ON DELETE CASCADE,
  kind         photo_kind NOT NULL,
  file_name    text NOT NULL,
  content_type text NOT NULL,
  bytes        integer NOT NULL,
  sha256       text NOT NULL,
  uploaded_by  uuid REFERENCES users (id) ON DELETE SET NULL,
  created_at   timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT house_photos_file_name_key UNIQUE (file_name),
  CONSTRAINT house_photos_house_kind_key UNIQUE (house_id, kind),
  CONSTRAINT house_photos_file_name_uuid
    CHECK (file_name ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'),
  CONSTRAINT house_photos_content_type CHECK (content_type IN ('image/jpeg', 'image/png')),
  CONSTRAINT house_photos_bytes_range CHECK (bytes BETWEEN 1 AND 5242880),
  CONSTRAINT house_photos_sha256_hex CHECK (sha256 ~ '^[0-9a-f]{64}$')
);
"""

DOWNGRADE_SQL = r"""
DROP TABLE IF EXISTS house_photos;

ALTER TABLE household_members DROP CONSTRAINT IF EXISTS household_members_name_length;

ALTER TABLE houses
  DROP CONSTRAINT IF EXISTS houses_landmarks_rules,
  DROP CONSTRAINT IF EXISTS houses_entrance_note_length,
  DROP CONSTRAINT IF EXISTS houses_pin_code_first_digit,
  DROP CONSTRAINT IF EXISTS houses_area_length,
  DROP CONSTRAINT IF EXISTS houses_road_length,
  DROP CONSTRAINT IF EXISTS houses_house_name_length,
  DROP CONSTRAINT IF EXISTS houses_entrance_accuracy_range,
  DROP CONSTRAINT IF EXISTS houses_inside_accuracy_range,
  DROP CONSTRAINT IF EXISTS houses_entrance_reading_complete,
  DROP CONSTRAINT IF EXISTS houses_inside_reading_complete,
  DROP COLUMN IF EXISTS entrance_source,
  DROP COLUMN IF EXISTS entrance_gps_captured_at,
  DROP COLUMN IF EXISTS entrance_gps_accuracy_m,
  DROP COLUMN IF EXISTS entrance_gps_point,
  DROP COLUMN IF EXISTS inside_captured_at,
  DROP COLUMN IF EXISTS inside_accuracy_m,
  DROP COLUMN IF EXISTS inside_point;

DROP FUNCTION IF EXISTS landmarks_ok(text[]);
DROP TYPE IF EXISTS photo_kind;
DROP TYPE IF EXISTS entrance_source;
"""


def upgrade() -> None:
    op.execute(UPGRADE_SQL)


def downgrade() -> None:
    op.execute(DOWNGRADE_SQL)
