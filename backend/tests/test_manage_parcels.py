"""B4 item 4: parcel console commands (the hub's stand-in until B5).

geopost_test only; fake +999 numbers; the fake clock decides "today".
"""

import datetime as dt
import hashlib
import json

import pytest

from app import db, manage
from app.delivery.days import delivery_today
from app.houses import photo_store
from tests.authdata import make_user, phone
from tests.housedata import make_house

P1, P2, BLOCKED, RESIDENT, ADMIN = 11, 12, 13, 21, 1


@pytest.fixture
def hub(api):
    make_user(api, P1, role="delivery_partner", password=None, name="Partner One")
    make_user(api, P2, role="delivery_partner", password=None, name="Partner Two")
    make_user(api, BLOCKED, role="delivery_partner", password=None, partner_status="blocked")
    owner = make_user(api, RESIDENT, password=None)
    make_user(api, ADMIN, role="admin", password=None)
    make_house(api, owner, "GP-AAA-AAA-AAA")
    return api


def run(api, *argv):
    with db.transaction() as conn:  # the console's real transaction, with after-commit hooks
        return manage.run(conn, list(argv), api.clock.now)


def refused(api, *argv) -> str:
    with pytest.raises(manage.ManageError) as exc:
        run(api, *argv)
    return str(exc.value)


def add(api, partner=P1, *extra):
    out = run(api, "add-parcel", "--house", "GP-AAA-AAA-AAA", "--partner-phone", phone(partner),
              "--recipient", "Demo Person", *extra)
    return out.split()[1]  # "Parcel <id> for ..."


def parcel(api, pid):
    return api.sql(
        "SELECT p.status::text AS status, p.delivery_date, p.access_ends_at, p.problem_reason::text AS reason, "
        "p.label_checked_at, right(u.phone_e164, 4) AS last4 FROM parcels p "
        "JOIN delivery_partners d ON d.id = p.assigned_partner_id JOIN users u ON u.id = d.user_id "
        "WHERE p.id = :p", p=pid,
    ).mappings().one()


def last_log(api):
    return api.sql(
        "SELECT action, actor_user_id, actor_role, house_id, parcel_id, details FROM access_log "
        "ORDER BY id DESC LIMIT 1"
    ).mappings().one()


def no_full_numbers(text: str) -> None:
    for n in (P1, P2, BLOCKED, RESIDENT, ADMIN):
        assert phone(n) not in text and phone(n)[1:] not in text


# --- add-parcel -----------------------------------------------------------------------

def test_add_parcel_defaults_to_today_in_kolkata(hub):
    hub.clock.now = dt.datetime(2026, 11, 29, 19, 0, tzinfo=dt.UTC)  # already 30 Nov in India
    out = run(hub, "add-parcel", "--house", "gp-aaa-aaa-aaa", "--partner-phone", phone(P1),
              "--recipient", "  Demo Person ")
    pid = out.split()[1]
    p = parcel(hub, pid)
    assert p["delivery_date"] == dt.date(2026, 11, 30) == delivery_today(hub.clock.now)
    assert p["status"] == "assigned" and p["access_ends_at"] is None and p["last4"] == phone(P1)[-4:]
    assert "****" + phone(P1)[-4:] in out and "GP-AAA-AAA-AAA" in out
    no_full_numbers(out)
    assert hub.scalar("SELECT recipient_name FROM parcels WHERE id = :p", p=pid) == "Demo Person"


def test_add_parcel_with_a_date(hub):
    pid = add(hub, P1, "--date", "2026-12-01")
    assert parcel(hub, pid)["delivery_date"] == dt.date(2026, 12, 1)


def test_add_parcel_writes_parcel_assigned_with_actor_null(hub):
    pid = add(hub)
    log = last_log(hub)
    assert log["action"] == "parcel_assigned" and log["actor_user_id"] is None and log["actor_role"] is None
    assert str(log["parcel_id"]) == pid and log["house_id"] is not None
    assert set(log["details"]) == {"partner_user_id", "delivery_date"}
    no_full_numbers(json.dumps(log["details"]))


@pytest.mark.parametrize("who,needle", [
    (BLOCKED, "blocked"), (RESIDENT, "not a delivery partner"), (ADMIN, "not a delivery partner"),
    (99, "not a delivery partner"),
])
def test_add_parcel_refuses_blocked_and_non_partners(hub, who, needle):
    msg = refused(hub, "add-parcel", "--house", "GP-AAA-AAA-AAA", "--partner-phone", phone(who),
                  "--recipient", "Demo Person")
    assert needle in msg and "****" + phone(who)[-4:] in msg
    no_full_numbers(msg)
    assert hub.scalar("SELECT count(*) FROM parcels") == 0


@pytest.mark.parametrize("argv,needle", [
    (["--house", "GP-ZZZ-ZZZ-ZZZ"], "no house"),
    (["--house", "Rose Cottage"], "looks like"),
    (["--recipient", "   "], "1-60"),
    (["--recipient", "x" * 61], "1-60"),
    (["--date", "30/11/2026"], "--date"),
    (["--partner-phone", "12345"], "valid mobile"),
])
def test_add_parcel_refusals(hub, argv, needle):
    args = {"--house": "GP-AAA-AAA-AAA", "--partner-phone": phone(P1), "--recipient": "Demo Person"}
    args.update(dict(zip(argv[::2], argv[1::2], strict=True)))
    flat = [x for kv in args.items() for x in kv]
    assert needle in refused(hub, "add-parcel", *flat)
    assert hub.scalar("SELECT count(*) FROM parcels") == 0


# --- reassign-parcel ------------------------------------------------------------------

def _close(api, pid, status, reason=None):
    api.sql(
        "UPDATE parcels SET status = CAST(:s AS parcel_status), problem_reason = CAST(:r AS problem_reason), "
        "access_ends_at = :t, handed_to = CASE WHEN :s = 'delivered' THEN 'resident'::parcel_handed_to END, "
        "completed_at = CASE WHEN :s = 'delivered' THEN CAST(:t AS timestamptz) END, label_checked_at = :t "
        "WHERE id = :p", s=status, r=reason, t=api.clock.now, p=pid,
    )


def test_reassign_a_problem_parcel_opens_it_again(hub):
    pid = add(hub)
    _close(hub, pid, "problem", "gate_locked")
    out = run(hub, "reassign-parcel", "--parcel", pid, "--partner-phone", phone(P2), "--date", "2026-11-28")
    p = parcel(hub, pid)
    assert p["status"] == "assigned" and p["access_ends_at"] is None and p["reason"] is None
    assert p["label_checked_at"] is None and p["last4"] == phone(P2)[-4:]
    assert p["delivery_date"] == dt.date(2026, 11, 28)
    assert "****" + phone(P2)[-4:] in out
    no_full_numbers(out)
    log = last_log(hub)
    assert log["action"] == "parcel_reassigned" and log["actor_user_id"] is None
    assert str(log["parcel_id"]) == pid and log["details"]["from_status"] == "problem"


def test_reassign_an_open_parcel_to_another_partner_defaults_to_today(hub):
    pid = add(hub, P1, "--date", "2026-11-20")
    hub.sql("UPDATE parcels SET label_checked_at = now() WHERE id = :p", p=pid)
    run(hub, "reassign-parcel", "--parcel", pid, "--partner-phone", phone(P2))
    p = parcel(hub, pid)
    assert p["last4"] == phone(P2)[-4:] and p["delivery_date"] == delivery_today(hub.clock.now)
    assert p["label_checked_at"] is None


def test_reassign_removes_an_earlier_proof_photo_after_the_commit(hub):
    pid = add(hub)
    name = photo_store.write(b"fake proof bytes")
    hub.sql("INSERT INTO parcel_photos (parcel_id, file_name, content_type, bytes, sha256) "
            "VALUES (:p, :f, 'image/jpeg', 16, :s)", p=pid, f=name, s=hashlib.sha256(b"x").hexdigest())
    run(hub, "reassign-parcel", "--parcel", pid, "--partner-phone", phone(P2))
    assert hub.scalar("SELECT count(*) FROM parcel_photos") == 0
    assert photo_store.read(name) is None


def test_a_refused_reassign_keeps_the_proof_photo(hub):
    pid = add(hub)
    name = photo_store.write(b"fake proof bytes")
    hub.sql("INSERT INTO parcel_photos (parcel_id, file_name, content_type, bytes, sha256) "
            "VALUES (:p, :f, 'image/jpeg', 16, :s)", p=pid, f=name, s=hashlib.sha256(b"x").hexdigest())
    refused(hub, "reassign-parcel", "--parcel", pid, "--partner-phone", phone(BLOCKED))
    assert hub.scalar("SELECT count(*) FROM parcel_photos") == 1 and photo_store.read(name) is not None


def test_reassign_refuses_a_delivered_parcel(hub):
    pid = add(hub)
    _close(hub, pid, "delivered")
    assert "delivered and closed" in refused(hub, "reassign-parcel", "--parcel", pid, "--partner-phone", phone(P2))
    assert parcel(hub, pid)["status"] == "delivered"


def test_reassign_refuses_an_assigned_parcel_whose_access_ended(hub):
    pid = add(hub)
    hub.sql("UPDATE parcels SET access_ends_at = now() WHERE id = :p", p=pid)
    assert "closed" in refused(hub, "reassign-parcel", "--parcel", pid, "--partner-phone", phone(P2))


@pytest.mark.parametrize("bad", ["not-a-uuid", "00000000-0000-0000-0000-000000000000", ""])
def test_reassign_refuses_unknown_parcels(hub, bad):
    assert "no parcel" in refused(hub, "reassign-parcel", "--parcel", bad, "--partner-phone", phone(P2))


@pytest.mark.parametrize("who", [BLOCKED, RESIDENT, 99])
def test_reassign_refuses_blocked_and_non_partners(hub, who):
    pid = add(hub)
    _close(hub, pid, "problem", "other")
    refused(hub, "reassign-parcel", "--parcel", pid, "--partner-phone", phone(who))
    assert parcel(hub, pid)["status"] == "problem"


# --- list-parcels ---------------------------------------------------------------------

def test_list_parcels_shows_ids_codes_names_last4_and_status_only(hub):
    a = add(hub, P1)
    b = add(hub, P2)
    _close(hub, b, "problem", "nobody_answered")
    add(hub, P1, "--date", "2026-12-24")  # another day: not listed
    out = run(hub, "list-parcels")
    lines = out.splitlines()
    assert lines[0] == f"Parcels on {delivery_today(hub.clock.now).isoformat()}: 2"
    assert any(a in line and "****" + phone(P1)[-4:] in line and line.endswith("assigned") for line in lines)
    assert any(b in line and "****" + phone(P2)[-4:] in line and line.endswith("problem") for line in lines)
    assert "GP-AAA-AAA-AAA" in out and "Demo Person" in out
    for bit in ("Demo Road", "Demo Area", "676121", "0.0456", "-0.0123"):
        assert bit not in out
    no_full_numbers(out)
    assert run(hub, "list-parcels", "--date", "2026-12-24").startswith("Parcels on 2026-12-24: 1")


def test_list_parcels_marks_an_ended_assigned_parcel(hub):
    pid = add(hub)
    hub.sql("UPDATE parcels SET access_ends_at = now() WHERE id = :p", p=pid)
    assert run(hub, "list-parcels").splitlines()[1].endswith("assigned (ended)")


def test_main_runs_list_parcels_through_the_real_transaction(hub, capsys):
    add(hub)
    assert manage.main(["list-parcels", "--date", delivery_today().isoformat()]) == 0
    assert capsys.readouterr().out.startswith("Parcels on ")


def test_main_refuses_parcel_commands_outside_dev(hub, monkeypatch, capsys):
    from app import config
    monkeypatch.setenv("APP_ENV", "production")
    config.get_settings.cache_clear()
    monkeypatch.setattr(manage, "transaction", lambda: pytest.fail("touched the database"))
    assert manage.main(["list-parcels"]) == 1
    assert "Refused" in capsys.readouterr().err
    config.get_settings.cache_clear()
