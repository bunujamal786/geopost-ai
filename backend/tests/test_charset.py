"""Item 8: every JSON answer says charset=utf-8 (Safari showed "·" as "Â·")."""

from tests.authdata import make_user, phone

UTF8_JSON = "application/json; charset=utf-8"


def test_health_says_utf8_and_label_is_b3(api):
    r = api.get("/health")
    assert r.headers["content-type"] == UTF8_JSON
    assert r.json()["build"] == "full-structure · 2026-11-29 · B3"
    assert "·".encode() in r.content  # real UTF-8 bytes


def test_all_kinds_of_answers_say_utf8(api):
    make_user(api, 1)
    token = api.post("/auth/login", {"phone": phone(1), "password": "rose2cottage"}).json()["token"]
    answers = [
        api.get("/me", token=token),                                               # 200 from a dict
        api.get("/me"),                                                            # 401 AuthError
        api.post("/auth/otp/request", {"phone": phone(2), "purpose": "signup"}),   # 202
        api.post("/auth/otp/request", {"phone": phone(2), "purpose": "signup"}),   # 429
        api.post("/auth/otp/request", {"phone": 1, "purpose": "signup"}),          # 422 validation
        api.post("/auth/login", {"phone": phone(1), "password": "nope"}),          # 401 error()
        api.client.get("/api/v1/nothing-here"),                                    # 404
    ]
    assert [r.status_code for r in answers] == [200, 401, 202, 429, 422, 401, 404]
    for r in answers:
        assert r.headers["content-type"] == UTF8_JSON, r.status_code
    assert answers[-1].json() == {"error": "not_found"}
