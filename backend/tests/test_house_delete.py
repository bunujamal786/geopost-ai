"""B3 item 8: delete a house, account deletion removes photo files, clean-photos."""

import datetime as dt
import os
import uuid

import pytest

from app import manage
from app.api import houses as houses_api
from app.config import get_settings
from tests.authdata import GOOD_PASSWORD, make_user
from tests.housedata import add_member, make_house, token_for
from tests.photodata import JPEG, PNG


def files() -> list[str]:
    folder = get_settings().photo_dir
    return sorted(p.name for p in folder.iterdir()) if folder.exists() else []


def upload(api, token, house_id, kind="gate"):
    r = api.request("PUT", f"/houses/{house_id}/photos/{kind}", token, content=JPEG if kind == "gate" else PNG,
                    headers={"Content-Type": "image/jpeg" if kind == "gate" else "image/png"})
    assert r.status_code == 200, r.text


def count(api, table, house_id):
    col = "id" if table == "houses" else "house_id"
    return api.scalar(f"SELECT count(*) FROM {table} WHERE {col} = :h", h=house_id)


@pytest.fixture
def world(api):
    """Resident 1 owns two houses with photos, a member and a parcel; resident 2 owns one."""
    owner = make_user(api, 1, name="Owner One")
    other = make_user(api, 2, name="Owner Two")
    partner = make_user(api, 5, role="delivery_partner", password=None)
    token, other_token = token_for(api, owner), token_for(api, other)
    first = make_house(api, owner, "GP-DEL-AAA-AAA")
    second = make_house(api, owner, "GP-DEL-BBB-BBB")
    theirs = make_house(api, other, "GP-DEL-CCC-CCC")
    add_member(api, first, None, "id_only", name="Kid")
    partner_row = api.scalar("SELECT id FROM delivery_partners WHERE user_id = :u", u=partner)
    api.sql("INSERT INTO parcels (house_id, assigned_partner_id, delivery_date, recipient_name) "
            "VALUES (:h, :p, DATE '2026-11-27', 'Demo')", h=first, p=partner_row)
    for house in (first, second):
        upload(api, token, house, "gate")
        upload(api, token, house, "house")
    upload(api, other_token, theirs, "gate")
    return {"owner": owner, "token": token, "first": first, "second": second, "theirs": theirs,
            "other_token": other_token}


def delete_house(api, token, house_id, password=GOOD_PASSWORD):
    body = {} if password is None else {"password": password}
    return api.request("DELETE", f"/houses/{house_id}", token, json=body)


# --- DELETE /houses/{id} ----------------------------------------------------------

def test_delete_house_removes_rows_and_files(api, world):
    first_files = set(api.sql("SELECT file_name FROM house_photos WHERE house_id = :h",
                              h=world["first"]).scalars())
    assert len(files()) == 5
    r = delete_house(api, world["token"], world["first"])
    assert r.status_code == 204
    for table in ("houses", "household_members", "parcels", "house_photos"):
        assert count(api, table, world["first"]) == 0, table
    assert len(files()) == 3 and not first_files & set(files())
    # The other houses are untouched.
    assert count(api, "house_photos", world["second"]) == 2 and count(api, "house_photos", world["theirs"]) == 1
    assert api.get(f"/houses/{world['first']}", token=world["token"]).status_code == 404


def test_house_deleted_is_logged_without_a_link(api, world):
    delete_house(api, world["token"], world["first"])
    action, actor, house_id, details = api.sql(
        "SELECT action, actor_user_id, house_id, details FROM access_log ORDER BY id DESC LIMIT 1").one()
    assert (action, actor, house_id, details) == ("house_deleted", world["owner"], None, {})
    # Earlier log rows about this house keep no link to it either.
    assert api.scalar("SELECT count(*) FROM access_log WHERE house_id = :h", h=world["first"]) == 0


def test_wrong_password_deletes_nothing(api, world):
    r = delete_house(api, world["token"], world["first"], password="not-my-password1")
    assert r.status_code == 400 and r.json() == {"error": "wrong_current_password"}
    assert count(api, "houses", world["first"]) == 1 and len(files()) == 5


@pytest.mark.parametrize("body", [{}, {"password": ""}, {"password": 123}, {"password": "x", "y": 1}])
def test_password_is_required(api, world, body):
    r = api.request("DELETE", f"/houses/{world['first']}", world["token"], json=body)
    assert r.status_code == 422 and r.json()["error"] == "invalid_request"
    assert count(api, "houses", world["first"]) == 1


def test_stranger_cannot_delete(api, world):
    r = delete_house(api, world["other_token"], world["first"])
    assert r.status_code == 404 and r.json() == {"error": "not_found"}
    assert count(api, "houses", world["first"]) == 1 and len(files()) == 5


def test_files_stay_if_the_delete_does_not_commit(api, world, monkeypatch):
    monkeypatch.setattr(houses_api.audit, "log", lambda *a, **k: (_ for _ in ()).throw(RuntimeError()))
    with pytest.raises(RuntimeError):
        delete_house(api, world["token"], world["first"])
    assert count(api, "houses", world["first"]) == 1 and len(files()) == 5


# --- DELETE /me ---------------------------------------------------------------------

def test_account_deletion_removes_all_photo_files_of_my_houses(api, world):
    r = api.delete("/me", {"password": GOOD_PASSWORD}, token=world["token"])
    assert r.status_code == 204
    for house in (world["first"], world["second"]):
        assert count(api, "houses", house) == 0 and count(api, "house_photos", house) == 0
    remaining = set(files())
    assert remaining == set(api.sql("SELECT file_name FROM house_photos").scalars())
    assert len(remaining) == 1  # only resident 2's photo


def test_account_deletion_with_wrong_password_keeps_files(api, world):
    r = api.delete("/me", {"password": "not-my-password1"}, token=world["token"])
    assert r.status_code == 400 and len(files()) == 5


# --- clean-photos ---------------------------------------------------------------------

def run_manage(api, *argv):
    with api.engine.begin() as conn:
        return manage.run(conn, list(argv), api.clock.now)


def _age(path, minutes: int, clock) -> None:
    t = (clock.now - dt.timedelta(minutes=minutes)).timestamp()
    os.utime(path, (t, t))


@pytest.fixture
def mess(api, world):
    """One old orphan file, one fresh orphan file (an upload in progress), one old
    temp file, and one row whose file is gone."""
    folder = get_settings().photo_dir
    for name in files():
        _age(folder / name, 60, api.clock)
    old_orphan, fresh_orphan = folder / str(uuid.uuid4()), folder / str(uuid.uuid4())
    old_temp = folder / f".{uuid.uuid4()}.tmp"
    for path in (old_orphan, fresh_orphan, old_temp):
        path.write_bytes(JPEG)
    _age(old_orphan, 60, api.clock)
    _age(old_temp, 60, api.clock)
    _age(fresh_orphan, 1, api.clock)
    lost = api.scalar("SELECT file_name FROM house_photos WHERE house_id = :h AND kind = 'house'",
                      h=world["second"])
    (folder / lost).unlink()
    return {"old_orphan": old_orphan, "fresh_orphan": fresh_orphan, "old_temp": old_temp, "lost": lost}


def test_clean_photos_dry_run_deletes_nothing(api, mess):
    before_files, before_rows = files(), api.scalar("SELECT count(*) FROM house_photos")
    out = run_manage(api, "clean-photos", "--dry-run")
    assert out == ("Photo files without a row: 2 (would remove). Rows without a file: 1 (would remove). "
                   "Expired proof photos: 0 (would remove).")
    assert files() == before_files and api.scalar("SELECT count(*) FROM house_photos") == before_rows


def test_clean_photos_removes_orphans_and_lost_rows(api, mess):
    out = run_manage(api, "clean-photos")
    assert out == ("Photo files without a row: 2 (removed). Rows without a file: 1 (removed). "
                   "Expired proof photos: 0 (removed).")
    assert not mess["old_orphan"].exists() and not mess["old_temp"].exists()
    assert mess["fresh_orphan"].exists()  # may belong to an upload that is still running
    assert api.scalar("SELECT count(*) FROM house_photos WHERE file_name = :f", f=mess["lost"]) == 0
    rows = set(api.sql("SELECT file_name FROM house_photos").scalars())
    assert rows == set(files()) - {mess["fresh_orphan"].name}
    details = api.scalar("SELECT details FROM access_log WHERE action = 'photos_cleaned' ORDER BY id DESC LIMIT 1")
    assert details == {"files_removed": 2, "rows_removed": 1, "proofs_expired": 0}
    assert run_manage(api, "clean-photos") == ("Photo files without a row: 0 (removed). "
                                               "Rows without a file: 0 (removed). Expired proof photos: 0 (removed).")


def test_clean_photos_output_has_counts_only(api, mess):
    out = run_manage(api, "clean-photos", "--dry-run")
    assert mess["lost"] not in out and mess["old_orphan"].name not in out and "GP-" not in out
