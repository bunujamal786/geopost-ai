"""Delivery data (B4): saved match, problem reasons, parcel rules, proof photos.

- parcels.label_checked_at: when the partner saved a label match (r6 "Save
  match"). Only the time: no label text and no label photo, ever.
- parcels.problem_reason: the app's delivery problems, no free text. Set
  exactly when status is 'problem'.
- A delivered parcel has handed_to and completed_at. A parcel that is not
  'assigned' any more has access_ends_at (completing or reporting a problem
  ends the partner's access). An open parcel = 'assigned' AND access_ends_at
  IS NULL.
- parcel_photos: one proof photo per parcel. The file lives outside the
  database and outside Git (PHOTO_DIR), named by a random UUID only.
  delete_after is NULL until the parcel is completed, then completed_at +
  30 days; clean-photos removes it after that.

Revision ID: 0005
Revises: 0004
Create Date: 2026-11-30
"""

from alembic import op

revision = "0005"
down_revision = "0004"
branch_labels = None
depends_on = None

UPGRADE_SQL = r"""
CREATE TYPE problem_reason AS ENUM
  ('wrong_pin', 'nobody_answered', 'gate_locked', 'address_mismatch', 'other');

ALTER TABLE parcels
  ADD COLUMN label_checked_at timestamptz,
  ADD COLUMN problem_reason   problem_reason,
  ADD CONSTRAINT parcels_problem_has_reason
    CHECK ((status = 'problem') = (problem_reason IS NOT NULL)),
  ADD CONSTRAINT parcels_delivered_complete
    CHECK (status <> 'delivered' OR (handed_to IS NOT NULL AND completed_at IS NOT NULL)),
  ADD CONSTRAINT parcels_closed_has_access_end
    CHECK (status = 'assigned' OR access_ends_at IS NOT NULL);

CREATE TABLE parcel_photos (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  parcel_id    uuid NOT NULL REFERENCES parcels (id) ON DELETE CASCADE,
  file_name    text NOT NULL,
  content_type text NOT NULL,
  bytes        integer NOT NULL,
  sha256       text NOT NULL,
  uploaded_by  uuid REFERENCES users (id) ON DELETE SET NULL,
  created_at   timestamptz NOT NULL DEFAULT now(),
  delete_after timestamptz,
  CONSTRAINT parcel_photos_parcel_id_key UNIQUE (parcel_id),
  CONSTRAINT parcel_photos_file_name_key UNIQUE (file_name),
  CONSTRAINT parcel_photos_file_name_uuid
    CHECK (file_name ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'),
  CONSTRAINT parcel_photos_content_type CHECK (content_type IN ('image/jpeg', 'image/png')),
  CONSTRAINT parcel_photos_bytes_range CHECK (bytes BETWEEN 1 AND 5242880),
  CONSTRAINT parcel_photos_sha256_hex CHECK (sha256 ~ '^[0-9a-f]{64}$')
);
CREATE INDEX parcel_photos_delete_after_idx ON parcel_photos (delete_after)
  WHERE delete_after IS NOT NULL;
"""

DOWNGRADE_SQL = r"""
DROP TABLE IF EXISTS parcel_photos;

ALTER TABLE parcels
  DROP CONSTRAINT IF EXISTS parcels_closed_has_access_end,
  DROP CONSTRAINT IF EXISTS parcels_delivered_complete,
  DROP CONSTRAINT IF EXISTS parcels_problem_has_reason,
  DROP COLUMN IF EXISTS problem_reason,
  DROP COLUMN IF EXISTS label_checked_at;

DROP TYPE IF EXISTS problem_reason;
"""


def upgrade() -> None:
    op.execute(UPGRADE_SQL)


def downgrade() -> None:
    op.execute(DOWNGRADE_SQL)
