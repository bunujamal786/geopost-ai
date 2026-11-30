"""B4 item 8: proof photo, complete, problem, the owner's proof view, and
clean-photos for expired proof photos. Photos go to the test's temp folder."""

import datetime as dt

import pytest

from app import db, manage
from app.houses import photo_clean, photo_store
from tests.authdata import make_user, phone
from tests.deliverydata import PARTNER, add_parcel, make_dworld
from tests.housedata import add_member, token_for
from tests.photodata import JPEG, PNG, exif_tags, jpeg_with_metadata
from tests.test_delivery_access import PARCEL_ROUTES, fill, send

ENDED = {"error": "access_ended"}


@pytest.fixture
def d(api):
    w = make_dworld(api)
    w.log_start = api.scalar("SELECT coalesce(max(id), 0) FROM access_log")
    return w


def logs(api, d, action):
    return api.sql("SELECT actor_user_id, house_id, parcel_id, details FROM access_log "
                   "WHERE id > :s AND action = :a ORDER BY id", s=d.log_start, a=action).all()


def upload(api, d, data=None, content_type="image/jpeg", parcel=None):
    return api.request("PUT", f"/delivery/parcels/{parcel or d.mine}/proof", d.token,
                       content=jpeg_with_metadata() if data is None else data,
                       headers={"Content-Type": content_type})


def complete(api, d, handed_to="resident", parcel=None):
    return api.post(f"/delivery/parcels/{parcel or d.mine}/complete", {"handed_to": handed_to}, d.token)


def problem(api, d, reason="gate_locked", parcel=None):
    return api.post(f"/delivery/parcels/{parcel or d.mine}/problem", {"reason": reason}, d.token)


def files() -> set[str]:
    return photo_store.stored_names()


def parcel_row(api, pid):
    return api.sql("SELECT status::text AS status, handed_to::text AS handed_to, completed_at, access_ends_at, "
                   "problem_reason::text AS reason FROM parcels WHERE id = :p", p=pid).mappings().one()


def proof_row(api, pid):
    return api.sql("SELECT file_name, delete_after, uploaded_by FROM parcel_photos WHERE parcel_id = :p",
                   p=pid).mappings().one_or_none()


def run_manage(api, *argv):
    with db.transaction() as conn:
        return manage.run(conn, list(argv), api.clock.now)


# --- proof photo ----------------------------------------------------------------

def test_proof_upload_is_cleaned_stored_and_logged(api, d):
    r = upload(api, d)
    assert r.status_code == 200, r.text
    expected = b"\xff\xd8" + photo_clean.orientation_app1(6) + photo_clean.clean_jpeg(JPEG)[2:]
    assert r.json() == {"content_type": "image/jpeg", "bytes": len(expected)}
    row = proof_row(api, d.mine)
    assert row["uploaded_by"] == d.partner and row["delete_after"] is None
    stored = photo_store.read(row["file_name"])
    assert stored == expected and b"11.1474" not in stored
    (exif,) = exif_tags(stored)
    assert list(exif["tags"]) == [0x0112]  # only the orientation (item 2)
    assert files() == {row["file_name"]}
    assert logs(api, d, "proof_photo_added") == [(d.partner, d.house_a, d.mine, {})]


def test_partner_sees_their_own_proof_before_completing(api, d):
    upload(api, d, PNG, "image/png")
    r = api.get(f"/delivery/parcels/{d.mine}/proof", d.token)
    assert r.status_code == 200 and r.content == PNG and r.headers["cache-control"] == "private, no-store"


def test_no_proof_yet_is_404(api, d):
    assert api.get(f"/delivery/parcels/{d.mine}/proof", d.token).status_code == 404


def test_a_new_proof_replaces_the_old_one(api, d):
    upload(api, d)
    old = proof_row(api, d.mine)["file_name"]
    assert upload(api, d, PNG, "image/png").status_code == 200
    new = proof_row(api, d.mine)["file_name"]
    assert new != old and files() == {new}
    assert api.scalar("SELECT count(*) FROM parcel_photos") == 1


@pytest.mark.parametrize("data,ctype,status", [
    (b"not a photo", "image/jpeg", 415), (JPEG, "image/heic", 415), (PNG, "image/jpeg", 415),
])
def test_bad_proof_photos_are_refused_and_nothing_is_stored(api, d, data, ctype, status):
    r = upload(api, d, data, ctype)
    assert r.status_code == status and r.json() == {"error": "unsupported_photo"}
    assert files() == set() and proof_row(api, d.mine) is None


def test_proof_over_5_mb_is_refused_before_reading(api, d):
    r = api.request("PUT", f"/delivery/parcels/{d.mine}/proof", d.token, content=b"\xff" * (5 * 1024 * 1024 + 1),
                    headers={"Content-Type": "image/jpeg"})
    assert r.status_code == 413 and r.json() == {"error": "photo_too_large"}
    assert files() == set()


# --- complete ---------------------------------------------------------------------

def test_complete_without_proof_is_409_and_changes_nothing(api, d):
    r = complete(api, d)
    assert r.status_code == 409 and r.json() == {"error": "proof_photo_needed"}
    assert parcel_row(api, d.mine)["status"] == "assigned" and logs(api, d, "parcel_delivered") == []
    assert api.get(f"/delivery/parcels/{d.mine}", d.token).status_code == 200  # still open


@pytest.mark.parametrize("body,fields", [
    ({}, ["handed_to"]), ({"handed_to": "dog"}, ["handed_to"]), ({"handed_to": None}, ["handed_to"]),
    ({"handed_to": "resident", "note": "x"}, ["unknown_field"]),
])
def test_complete_body_rules(api, d, body, fields):
    upload(api, d)
    r = api.post(f"/delivery/parcels/{d.mine}/complete", body, d.token)
    assert r.status_code == 422 and r.json() == {"error": "invalid_request", "fields": fields}
    assert parcel_row(api, d.mine)["status"] == "assigned"


@pytest.mark.parametrize("handed_to", ["resident", "family_member", "neighbour", "left_at_gate"])
def test_complete_with_proof(api, d, handed_to):
    upload(api, d)
    r = complete(api, d, handed_to)
    now = api.clock.now
    assert r.status_code == 200, r.text
    assert r.json() == {"parcel_id": str(d.mine), "status": "delivered", "handed_to": handed_to,
                        "completed_at": now.isoformat()}
    row = parcel_row(api, d.mine)
    assert (row["status"], row["handed_to"], row["completed_at"], row["access_ends_at"]) == (
        "delivered", handed_to, now, now)
    assert proof_row(api, d.mine)["delete_after"] == now + dt.timedelta(days=30)
    assert logs(api, d, "parcel_delivered") == [(d.partner, d.house_a, d.mine, {"handed_to": handed_to})]


def test_complete_ends_access_everywhere_right_after(api, d):
    upload(api, d)
    assert complete(api, d).status_code == 200
    for method, path in PARCEL_ROUTES:
        r = send(api, method, fill(path, d.mine), d.token)
        assert r.status_code == 410 and r.json() == ENDED, (method, path, r.text)
    # and the today list shows it done, without a distance
    item = api.post("/delivery/today", {"from": {"lat": 0, "lon": 0}}, d.token).json()["parcels"]
    assert {p["parcel_id"]: p["status"] for p in item}[str(d.mine)] == "delivered"
    assert all("distance_m" not in p for p in item if p["parcel_id"] == str(d.mine))


def test_the_partner_cannot_get_the_proof_after_complete(api, d):
    upload(api, d)
    complete(api, d)
    r = api.get(f"/delivery/parcels/{d.mine}/proof", d.token)
    assert r.status_code == 410 and r.json() == ENDED


def test_completing_twice_completes_once(api, d):
    upload(api, d)
    assert complete(api, d, "neighbour").status_code == 200
    assert complete(api, d, "resident").status_code == 410
    assert parcel_row(api, d.mine)["handed_to"] == "neighbour" and len(logs(api, d, "parcel_delivered")) == 1


# --- problem --------------------------------------------------------------------

@pytest.mark.parametrize("reason", ["wrong_pin", "nobody_answered", "gate_locked", "address_mismatch", "other"])
def test_problem_ends_access(api, d, reason):
    r = problem(api, d, reason)
    assert r.status_code == 200 and r.json() == {"parcel_id": str(d.mine), "status": "problem",
                                                 "problem_reason": reason}
    row = parcel_row(api, d.mine)
    assert (row["status"], row["reason"], row["access_ends_at"]) == ("problem", reason, api.clock.now)
    assert logs(api, d, "parcel_problem") == [(d.partner, d.house_a, d.mine, {"reason": reason})]
    for path in (f"/delivery/parcels/{d.mine}", f"/delivery/parcels/{d.mine}/photos/gate"):
        assert api.get(path, d.token).status_code == 410
    assert api.post(f"/delivery/parcels/{d.mine}/navigation", None, d.token).status_code == 410


def test_problem_removes_an_uploaded_proof_photo(api, d):
    upload(api, d)
    assert len(files()) == 1
    problem(api, d)
    assert proof_row(api, d.mine) is None and files() == set()


def test_problem_does_not_change_verification(api, d):
    api.sql("UPDATE houses SET verification_status = 'verified' WHERE id = :h", h=d.house_a)
    problem(api, d, "wrong_pin")
    assert api.scalar("SELECT verification_status::text FROM houses WHERE id = :h", h=d.house_a) == "verified"


@pytest.mark.parametrize("body", [{}, {"reason": "The dog bit me at 11.1474"}, {"reason": "gate_locked", "x": 1},
                                  {"reason": ["gate_locked"]}])
def test_problem_reason_rules_no_free_text(api, d, body):
    r = api.post(f"/delivery/parcels/{d.mine}/problem", body, d.token)
    assert r.status_code == 422 and "11.1474" not in r.text
    assert parcel_row(api, d.mine)["status"] == "assigned"
    assert api.scalar("SELECT count(*) FROM access_log WHERE details::text LIKE '%dog%'") == 0


def test_reassign_after_a_problem_opens_access_again(api, d):
    problem(api, d)
    assert api.get(f"/delivery/parcels/{d.mine}", d.token).status_code == 410
    run_manage(api, "reassign-parcel", "--parcel", str(d.mine), "--partner-phone", phone(PARTNER))
    assert api.get(f"/delivery/parcels/{d.mine}", d.token).status_code == 200
    upload(api, d)
    assert complete(api, d).status_code == 200


# --- the owner's view of the proof ---------------------------------------------------

def owner_proof(api, d, token=None, parcel=None, house=None):
    return api.get(f"/houses/{house or d.house_a}/parcels/{parcel or d.mine}/proof", token or d.token_owner_a)


def test_owner_sees_the_proof_member_and_others_do_not(api, d):
    upload(api, d)
    complete(api, d)
    r = owner_proof(api, d)
    assert r.status_code == 200 and r.content == photo_store.read(proof_row(api, d.mine)["file_name"])
    assert r.headers["cache-control"] == "private, no-store"
    member = make_user(api, 41, password=None)
    add_member(api, d.house_a, member, "id_and_entrance")
    assert owner_proof(api, d, token_for(api, member)).json() == {"error": "owner_only"}
    assert owner_proof(api, d, token_for(api, d.owner_b)).json() == {"error": "not_found"}
    assert owner_proof(api, d, d.token).json() == {"error": "wrong_role"}


def test_owner_proof_only_for_parcels_of_that_house(api, d):
    upload(api, d)
    complete(api, d)
    # house B's owner asks for house A's parcel through house B: 404
    assert owner_proof(api, d, token_for(api, d.owner_b), house=d.house_b).status_code == 404
    assert owner_proof(api, d, parcel="nonsense").status_code == 404


def test_owner_proof_expires_after_30_days(api, d):
    upload(api, d)
    complete(api, d)
    api.clock.advance(days=29, hours=23)
    tok = token_for(api, d.owner_a)
    assert owner_proof(api, d, tok).status_code == 200
    api.clock.advance(hours=1)
    assert owner_proof(api, d, token_for(api, d.owner_a)).status_code == 404


def test_no_proof_for_a_problem_parcel(api, d):
    upload(api, d)
    problem(api, d)
    assert owner_proof(api, d).status_code == 404


# --- clean-photos ---------------------------------------------------------------

def test_clean_photos_removes_expired_proof_photos_only(api, d):
    upload(api, d)                          # proof 1: completed now, expires in 30 days
    complete(api, d)
    second = add_parcel(api, d.house_b, d.partner, d.today, "Second")
    upload(api, d, PNG, "image/png", parcel=second)  # proof 2: open parcel, never expires by itself
    expired_name = proof_row(api, d.mine)["file_name"]
    open_name = proof_row(api, second)["file_name"]
    api.clock.advance(days=30)
    out = run_manage(api, "clean-photos", "--dry-run")
    assert out.endswith("Expired proof photos: 1 (would remove).") and "Photo files without a row: 0" in out
    assert files() == {expired_name, open_name}
    out = run_manage(api, "clean-photos")
    assert out == ("Photo files without a row: 0 (removed). Rows without a file: 0 (removed). "
                   "Expired proof photos: 1 (removed).")
    assert files() == {open_name} and proof_row(api, d.mine) is None and proof_row(api, second)
    assert expired_name not in out and "GP-" not in out


def test_clean_photos_keeps_a_proof_not_yet_expired(api, d):
    upload(api, d)
    complete(api, d)
    api.clock.advance(days=29)
    assert run_manage(api, "clean-photos").endswith("Expired proof photos: 0 (removed).")
    assert proof_row(api, d.mine) is not None and len(files()) == 1


def test_proof_files_are_not_orphans(api, d):
    upload(api, d)
    api.clock.advance(hours=1)  # older than the 10-minute grace
    assert run_manage(api, "clean-photos").startswith("Photo files without a row: 0")
    assert len(files()) == 1


# --- deleting the house or the account removes proof files too ----------------------

def _owner_password(api, d):
    from app.auth.passwords import hash_password
    api.sql("UPDATE users SET password_hash = :h WHERE id = :u", h=hash_password("rose2cottage"), u=d.owner_a)


def test_deleting_the_house_removes_proof_files(api, d):
    upload(api, d)
    _owner_password(api, d)
    r = api.delete(f"/houses/{d.house_a}", {"password": "rose2cottage"}, token_for(api, d.owner_a))
    assert r.status_code == 204 and files() == set() and api.scalar("SELECT count(*) FROM parcel_photos") == 0


def test_deleting_the_account_removes_proof_files(api, d):
    upload(api, d)
    _owner_password(api, d)
    r = api.delete("/me", {"password": "rose2cottage"}, token_for(api, d.owner_a))
    assert r.status_code == 204 and files() == set()
