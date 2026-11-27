"""auth_tickets.phone_e164: the ticket text is pure random and holds no phone.

The phone needed by /signup is kept server-side on the ticket row instead.
Ticket rows are deleted when used and when expired, so the number stays there
for at most 10 minutes.

Existing ticket rows are deleted in both directions: tickets live 10 minutes,
and a ticket made in one format cannot be used by the other version's code.

Revision ID: 0003
Revises: 0002
Create Date: 2026-11-27
"""

from alembic import op

revision = "0003"
down_revision = "0002"
branch_labels = None
depends_on = None

UPGRADE_SQL = r"""
DELETE FROM auth_tickets;
ALTER TABLE auth_tickets ADD COLUMN phone_e164 text NOT NULL;
ALTER TABLE auth_tickets ADD CONSTRAINT auth_tickets_phone_e164_format
  CHECK (phone_e164 ~ '^\+[1-9][0-9]{7,14}$');
CREATE INDEX auth_tickets_expires_at_idx ON auth_tickets (expires_at);
"""

DOWNGRADE_SQL = r"""
DELETE FROM auth_tickets;
DROP INDEX IF EXISTS auth_tickets_expires_at_idx;
ALTER TABLE auth_tickets DROP CONSTRAINT IF EXISTS auth_tickets_phone_e164_format;
ALTER TABLE auth_tickets DROP COLUMN IF EXISTS phone_e164;
"""


def upgrade() -> None:
    op.execute(UPGRADE_SQL)


def downgrade() -> None:
    op.execute(DOWNGRADE_SQL)
