"""Who's signed in to the panel, kept on the server. The browser's cookie only holds a random id;
the Jellyfin token it stands for stays here, in a small SQLite file that every gunicorn worker
shares and that outlives a restart when its folder is a volume (SESSION_DB, see deploy/)."""
import hashlib
import os
import secrets
import sqlite3
import tempfile
import time
from contextlib import closing

from .services import ServiceError, SignedOut, jellyfin

IDLE = 12 * 60 * 60  # signed out after this long without using the panel
CHECK_EVERY = 60  # how long Jellyfin's "still an admin" is believed, for looking around
_path = None


def _private_file(path):
    """Makes sure the file is there and only ours to read (it holds sign-ins). False if it can't be."""
    try:
        os.close(os.open(path, os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600))
        os.chmod(path, 0o600)
        return True
    except OSError:
        return False


def _file():
    """SESSION_DB, or a private temporary folder when that can't be written: signing in still
    works then, but a restart signs everyone out."""
    global _path
    if _path:
        return _path
    wanted = os.environ.get("SESSION_DB", "/app/data/sessions.db")
    if _private_file(wanted):
        _path = wanted
        return _path
    folder = os.path.join(tempfile.gettempdir(), f"hevyfin-admin-{os.getuid()}")
    os.makedirs(folder, mode=0o700, exist_ok=True)
    st = os.lstat(folder)
    if st.st_uid != os.getuid() or st.st_mode & 0o077 or not _private_file(os.path.join(folder, "sessions.db")):
        raise RuntimeError(f"No safe place for sign-ins: make {wanted} writable (SESSION_DB)")
    print(f"{wanted} can't be written: sign-ins are kept in {folder} and end with a restart", flush=True)
    _path = os.path.join(folder, "sessions.db")
    return _path


def _db():
    db = sqlite3.connect(_file(), timeout=10)
    db.row_factory = sqlite3.Row
    db.execute("CREATE TABLE IF NOT EXISTS sessions (id TEXT PRIMARY KEY, token TEXT NOT NULL, user_id TEXT NOT NULL,"
               " name TEXT NOT NULL, seen REAL NOT NULL, checked REAL NOT NULL)")
    return db


def _key(sid):  # the file alone doesn't give anyone a working cookie
    return hashlib.sha256(str(sid).encode()).hexdigest()


def create(token, user):
    sid, now = secrets.token_urlsafe(32), time.time()
    with closing(_db()) as db, db:
        db.execute("DELETE FROM sessions WHERE seen < ?", (now - IDLE,))
        db.execute("INSERT INTO sessions VALUES (?, ?, ?, ?, ?, ?)", (_key(sid), token, user["Id"], user["Name"], now, now))
    return sid


def find(sid):
    if not sid:
        return None
    with closing(_db()) as db:
        row = db.execute("SELECT * FROM sessions WHERE id = ? AND seen >= ?", (_key(sid), time.time() - IDLE)).fetchone()
    return dict(row) if row else None


def end(sid):
    if sid:
        with closing(_db()) as db, db:
            db.execute("DELETE FROM sessions WHERE id = ?", (_key(sid),))


def check(sid, s, changing):
    """Asks Jellyfin whether this is still an admin who may come in: before every change, and at
    most every CHECK_EVERY seconds for looking. Ends the session and raises SignedOut if not."""
    now = time.time()
    if not changing and now - s["checked"] < CHECK_EVERY:
        return
    try:
        policy = (jellyfin("GET", "/Users/Me", s["token"]) or {}).get("Policy")
        if policy is None:
            raise ServiceError("Jellyfin gave an unexpected answer")
    except SignedOut:
        end(sid)
        raise
    except ServiceError as e:
        if e.upstream == 403:
            end(sid)
            raise SignedOut("Jellyfin refused your account: sign in again")
        if changing:
            raise
        return  # Jellyfin is down: Server health still opens, changes wait until it's back
    if not policy.get("IsAdministrator") or policy.get("IsDisabled"):
        end(sid)
        raise SignedOut("Your account isn't a Hevyfin admin any more")
    with closing(_db()) as db, db:
        db.execute("UPDATE sessions SET seen = ?, checked = ? WHERE id = ?", (now, now, _key(sid)))
