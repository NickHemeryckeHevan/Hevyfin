"""The panel against a stand-in Jellyfin, Seerr and Radarr. From backend/:
    python -m unittest discover -s tests"""
import json
import os
import re
import stat
import tempfile
import unittest
from unittest import mock

import requests

_dir = tempfile.TemporaryDirectory()
os.environ.update(SECRET_KEY="test", SESSION_DB=os.path.join(_dir.name, "sessions.db"), JELLYFIN_URL="http://jellyfin.test",
                  SEERR_URL="http://seerr.test", SEERR_KEY="k", RADARR_URL="http://radarr.test", RADARR_KEY="k",
                  SONARR_URL="", SONARR_KEY="", COOKIE_SECURE="")

from hevyfin_admin import create_app, sessions  # noqa: E402

HEAD = {"X-Hevyfin-Admin": "1"}
QUOTAS = {"username": "Robin", "movieQuotaLimit": 5, "movieQuotaDays": 7, "tvQuotaLimit": 2, "tvQuotaDays": 7}


def answer(status=200, body=None):
    r = requests.Response()
    r.status_code = status
    if body is not None:
        r._content = json.dumps(body).encode()
        r.headers["Content-Type"] = "application/json"
    else:
        r._content = b""
    return r


class Services:
    """Answers what the panel asks for, and remembers it."""

    def __init__(self):
        self.calls, self.tokens, self.n = [], {}, 0
        self.admin, self.disabled, self.down = True, False, False
        self.over = {}  # (method, path) → (status, body)
        self.policy = {"AccessSchedules": []}

    def __call__(self, method, url, headers=None, json=None, **kw):
        host, path = re.match(r"http://(\w+)\.test(/[^?]*)", url).groups()
        self.calls.append((method, host + path, json))
        if (method, host + path) in self.over:
            return answer(*self.over[method, host + path])
        if host == "jellyfin":
            if self.down:
                raise requests.ConnectionError("down")
            user = {"Id": "u1", "Name": "Sam", "Policy": {"IsAdministrator": self.admin, "IsDisabled": self.disabled}}
            if path == "/Users/AuthenticateByName":
                if json["Pw"] != "right":
                    return answer(401)
                self.n += 1
                self.tokens[f"token{self.n}"] = True
                return answer(200, {"User": user, "AccessToken": f"token{self.n}"})
            token = re.search(r'Token="(\w+)"', headers["Authorization"])
            if not token or token[1] not in self.tokens:
                return answer(401)
            if path == "/Sessions/Logout":
                del self.tokens[token[1]]
                return answer(204)
            return answer(200, {"/Users/Me": user, "/Sessions": [], "/Users/u2": {"Policy": self.policy}}.get(path, {}))
        if path == "/api/v1/user/7/settings/main":
            return answer(200, QUOTAS)
        if path == "/api/v1/user":
            return answer(200, {"results": [{"id": 7, "jellyfinUserId": "u2", "permissions": 32}]})
        return answer(200, {"records": [], "totalRecords": 0} if path != "/api/v3/health" else [])

    def sent(self, method, path):
        return [j for m, p, j in self.calls if (m, p) == (method, path)]


class Panel(unittest.TestCase):
    def setUp(self):
        self.s = Services()
        patch = mock.patch("requests.request", self.s)
        patch.start()
        self.addCleanup(patch.stop)
        self.app = create_app()
        self.c = self.app.test_client()

    def login(self, c=None):
        r = (c or self.c).post("/api/login", json={"username": "Sam", "password": "right"})
        self.assertEqual(r.status_code, 200)
        return r

    def later(self, seconds):
        now = sessions.time.time() + seconds
        patch = mock.patch.object(sessions.time, "time", lambda: now)
        patch.start()
        self.addCleanup(patch.stop)

    def test_cookie_holds_no_token(self):
        cookie = self.login().headers["Set-Cookie"]
        with self.app.test_request_context(headers={"Cookie": cookie.split(";")[0]}):
            from flask import session
            self.assertEqual({k for k in session if not k.startswith("_")}, {"sid"})
        self.assertIn("HttpOnly", cookie)
        self.assertNotIn("Secure", cookie)
        self.assertEqual(stat.S_IMODE(os.stat(os.environ["SESSION_DB"]).st_mode), 0o600)

    def test_secure_cookie_when_asked(self):
        with mock.patch.dict(os.environ, COOKIE_SECURE="1"):
            c = create_app().test_client()
        self.assertIn("Secure", self.login(c).headers["Set-Cookie"])

    def test_wrong_password_and_non_admin(self):
        self.assertEqual(self.c.post("/api/login", json={"username": "Sam", "password": "no"}).status_code, 401)
        self.s.admin = False
        self.assertEqual(self.c.post("/api/login", json={"username": "Sam", "password": "right"}).status_code, 403)
        self.assertEqual(self.s.tokens, {})
        self.assertEqual(self.c.get("/api/me").status_code, 401)

    def test_another_worker_knows_the_session(self):
        self.login()
        other = create_app().test_client()
        other.set_cookie("session", self.c.get_cookie("session").value)
        self.assertEqual(other.get("/api/me").json, {"id": "u1", "name": "Sam"})

    def test_logout_ends_a_copied_cookie_too(self):
        self.login()
        copy = self.app.test_client()
        copy.set_cookie("session", self.c.get_cookie("session").value)
        self.assertEqual(self.c.post("/api/logout", headers=HEAD).status_code, 200)
        self.assertEqual(copy.get("/api/me").status_code, 401)
        self.assertEqual(self.s.tokens, {})

    def test_demoted_admin(self):
        self.login()
        self.s.admin = False
        self.assertEqual(self.c.get("/api/me").status_code, 200)  # just checked
        self.assertEqual(self.c.delete("/api/library/movies/1", headers=HEAD).status_code, 401)
        self.assertEqual(self.s.sent("DELETE", "radarr/api/v3/movie/1"), [])
        self.assertEqual(self.c.get("/api/me").status_code, 401)

    def test_disabled_admin_is_out_within_a_minute(self):
        self.login()
        self.s.disabled = True
        self.later(sessions.CHECK_EVERY + 1)
        self.assertEqual(self.c.get("/api/me").status_code, 401)

    def test_idle_session_ends(self):
        self.login()
        sid = None
        with self.c.session_transaction() as s:
            sid = s["sid"]
        self.later(sessions.IDLE + 1)
        self.assertIsNone(sessions.find(sid))

    def test_jellyfin_down_looking_only(self):
        self.login()
        self.s.down = True
        self.later(sessions.CHECK_EVERY + 1)
        self.assertEqual(self.c.get("/api/server").status_code, 200)
        self.assertEqual(self.c.delete("/api/library/movies/1", headers=HEAD).status_code, 502)
        self.assertEqual(self.s.sent("DELETE", "radarr/api/v3/movie/1"), [])

    def test_another_services_401_keeps_you_in(self):
        self.login()
        self.s.over["GET", "seerr/api/v1/request"] = (401, None)
        self.assertEqual(self.c.get("/api/requests").status_code, 502)
        self.assertEqual(self.c.get("/api/me").status_code, 200)

    def test_changes_need_the_panels_header(self):
        self.login()
        self.assertEqual(self.c.delete("/api/library/movies/1").status_code, 403)

    def test_watching_an_unnumbered_episode(self):
        self.login()
        ep = {"Type": "Episode", "Name": "Pilot", "SeriesName": "Example Show", "ParentIndexNumber": None, "IndexNumber": None}
        self.s.over["GET", "jellyfin/Sessions"] = (200, [{"Id": "1", "NowPlayingItem": ep},
                                                         {"Id": "2", "NowPlayingItem": {**ep, "ParentIndexNumber": 0, "IndexNumber": 3}}])
        r = self.c.get("/api/sessions")
        self.assertEqual([x["playing"]["episode"] for x in r.json], [None, "S00E03"])

    def test_schedules(self):
        self.login()
        put = lambda rows: self.c.put("/api/people/u2/policy", headers=HEAD, json={"schedules": rows})  # noqa: E731
        two = [{"DayOfWeek": "Weekday", "StartHour": 16, "EndHour": 20.5}, {"DayOfWeek": "Weekend", "StartHour": 8, "EndHour": 21}]
        self.assertEqual(put(two).status_code, 200)
        self.assertEqual(self.s.sent("POST", "jellyfin/Users/u2/Policy")[-1]["AccessSchedules"], two)
        for bad in ({"StartHour": ""}, {"StartHour": 22, "EndHour": 6}, {"EndHour": 25}, {"DayOfWeek": "Someday"}, {"EndHour": None}):
            self.assertEqual(put([{**two[0], **bad}]).status_code, 400, bad)

    def test_quotas(self):
        self.login()
        put = lambda q: self.c.put("/api/people/u2/requests", headers=HEAD, json={"movieQuota": q})  # noqa: E731
        self.assertEqual(put({"limit": 0, "days": ""}).status_code, 200)
        self.assertEqual(self.s.sent("POST", "seerr/api/v1/user/7/settings/main")[-1], {**QUOTAS, "movieQuotaLimit": 0, "movieQuotaDays": None})
        for bad in ({"limit": -1}, {"limit": "x"}, {"limit": 1.5}, {"days": 0}):
            self.assertEqual(put(bad).status_code, 400, bad)

    def test_server_without_sonarr(self):
        self.login()
        self.s.over["GET", "radarr/api/v3/diskspace"] = (200, [])
        r = self.c.get("/api/server").json
        self.assertEqual(r["sonarr"], {"enabled": False})
        self.assertNotIn("Sonarr", json.dumps(r["alerts"]))
        self.assertEqual(r["radarr"]["missing"], 0)
        self.s.over["GET", "radarr/api/v3/queue"] = (200, None)  # not Radarr at all
        self.assertIn("error", self.c.get("/api/server").json["radarr"])


if __name__ == "__main__":
    unittest.main()
