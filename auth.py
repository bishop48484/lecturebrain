from contextlib import closing
import hashlib
import hmac
import json
import secrets
import sqlite3
import time
from datetime import datetime, timezone
from pathlib import Path
from urllib.parse import urlencode, urlsplit


def _clean_sb_url(url: str) -> str:
    u = (url or '').strip()
    if not u:
        return ''
    p = urlsplit(u)
    return f'{p.scheme}://{p.netloc}' if (p.scheme and p.netloc) else u.rstrip('/')


OAUTH_PROVIDER_MAP = {
    "google": "google",
    "github": "github",
    "microsoft": "azure",
}


class AuthManager:
    def __init__(self, base_dir: Path):
        self.base_dir = Path(base_dir)
        self.cfg_path = self.base_dir / "auth_config.json"
        self.session_path = self.base_dir / "user_session.json"
        self.db_path = self.base_dir / "users.db"
        self.last_sync_text = "Local only"
        self._init_local_db()
        self.cfg = self._load_cfg()
        self.session = self._load_session()

    def _init_local_db(self):
        with closing(sqlite3.connect(str(self.db_path), timeout=15.0, check_same_thread=False)) as conn:
            conn.execute("PRAGMA journal_mode=WAL")
            conn.execute("PRAGMA busy_timeout=15000")
            conn.execute(
                """CREATE TABLE IF NOT EXISTS users (
                    id TEXT PRIMARY KEY,
                    email TEXT UNIQUE NOT NULL,
                    name TEXT NOT NULL,
                    pw_hash TEXT NOT NULL,
                    salt TEXT NOT NULL,
                    created_at TEXT NOT NULL
                )"""
            )
            conn.commit()

    def _load_cfg(self) -> dict:
        if self.cfg_path.exists():
            try:
                data = json.loads(self.cfg_path.read_text(encoding="utf-8-sig"))
                return {
                    "supabase_url": _clean_sb_url(data.get("supabase_url") or ""),
                    "supabase_anon_key": (data.get("supabase_anon_key") or "").strip(),
                }
            except Exception:
                pass
        return {"supabase_url": "", "supabase_anon_key": ""}

    def save_cloud_config(self, url: str, anon_key: str) -> dict:
        clean_url = _clean_sb_url(url)
        clean_key = (anon_key or "").strip()
        if clean_url and not clean_url.startswith("https://"):
            return {"ok": False, "error": "Cloud URL must use HTTPS (https://...)."}
        self.cfg = {"supabase_url": clean_url, "supabase_anon_key": clean_key}
        self.cfg_path.write_text(json.dumps(self.cfg, indent=2), encoding="utf-8")
        return {"ok": True, "cloud_configured": self.is_cloud_configured()}

    def is_cloud_configured(self) -> bool:
        return bool(self.cfg.get("supabase_url") and self.cfg.get("supabase_anon_key"))

    def _load_session(self) -> dict | None:
        if self.session_path.exists():
            try:
                data = json.loads(self.session_path.read_text(encoding="utf-8-sig"))
                if data and data.get("id"):
                    return data
            except Exception:
                pass
        return None

    def _save_session(self, sess: dict | None):
        self.session = sess
        if sess is None:
            self.session_path.unlink(missing_ok=True)
            self.last_sync_text = "Signed out"
        else:
            self.session_path.write_text(json.dumps(sess, indent=2), encoding="utf-8")
            self.last_sync_text = "Cloud connected" if sess.get("mode") == "cloud" else "Local account"

    def _hash_pw(self, password: str, salt_hex: str) -> str:
        dk = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), bytes.fromhex(salt_hex), 120000)
        return dk.hex()

    def get_state(self) -> dict:
        safe_user = None
        if self.session:
            safe_user = {
                "id": self.session.get("id", ""),
                "email": self.session.get("email", ""),
                "name": self.session.get("name", "Student"),
                "avatar_url": self.session.get("avatar_url", ""),
                "provider": self.session.get("provider", "local"),
                "mode": self.session.get("mode", "local"),
            }
        return {
            "authenticated": bool(safe_user),
            "user": safe_user,
            "cloud_configured": self.is_cloud_configured(),
            "supabase_url": self.cfg.get("supabase_url", ""),
            "sync_status": self.last_sync_text,
        }

    def get_oauth_url(self, provider: str, callback_url: str) -> dict:
        prov = OAUTH_PROVIDER_MAP.get((provider or "").lower())
        if not prov:
            return {"ok": False, "error": "Unsupported OAuth provider."}
        if not self.is_cloud_configured():
            return {
                "ok": False,
                "needs_setup": True,
                "error": "Connect your free Supabase URL & Anon Key once to activate Google, GitHub, and Microsoft sign-in.",
            }
        params = urlencode({"provider": prov, "redirect_to": callback_url, "prompt": "select_account"})
        url = f"{self.cfg['supabase_url']}/auth/v1/authorize?{params}"
        return {"ok": True, "url": url}

    def _sb_headers(self, access_token: str | None = None) -> dict:
        h = {
            "apikey": self.cfg["supabase_anon_key"],
            "Content-Type": "application/json",
        }
        if access_token:
            h["Authorization"] = f"Bearer {access_token}"
        return h

    def register(self, name: str, email: str, password: str) -> dict:
        clean_email = (email or "").strip().lower()
        clean_name = (name or "").strip() or clean_email.split("@")[0].title()
        if "@" not in clean_email or "." not in clean_email.split("@")[-1]:
            return {"ok": False, "error": "Please enter a valid email address."}
        if len(password or "") < 6:
            return {"ok": False, "error": "Password must be at least 6 characters."}

        if self.is_cloud_configured():
            import requests
            try:
                r = requests.post(
                    f"{self.cfg['supabase_url']}/auth/v1/signup",
                    headers=self._sb_headers(),
                    json={"email": clean_email, "password": password, "data": {"full_name": clean_name}},
                    timeout=15,
                )
                data = r.json()
                if r.status_code >= 400:
                    msg = data.get("msg") or data.get("error_description") or data.get("message") or "Sign up failed."
                    return {"ok": False, "error": msg}
                token = data.get("access_token") or (data.get("session") or {}).get("access_token")
                refresh = data.get("refresh_token") or (data.get("session") or {}).get("refresh_token")
                user = data.get("user") or data
                if not token:
                    return {
                        "ok": True,
                        "confirm_email": True,
                        "message": "Account created! Check your inbox to confirm your email, then sign in.",
                    }
                sess = {
                    "id": user.get("id", ""),
                    "email": clean_email,
                    "name": clean_name,
                    "avatar_url": "",
                    "provider": "email",
                    "mode": "cloud",
                    "access_token": token,
                    "refresh_token": refresh or "",
                    "logged_in_at": int(time.time()),
                }
                self._save_session(sess)
                self._upsert_cloud_profile(sess)
                return {"ok": True, "user": self.get_state()["user"]}
            except Exception as exc:
                return {"ok": False, "error": f"Cloud signup failed: {exc}"}

        # Local secure PBKDF2 account vault (works 100% offline/before Supabase setup)
        salt = secrets.token_hex(16)
        pw_hash = self._hash_pw(password, salt)
        uid = "local_" + secrets.token_hex(8)
        now = datetime.now(timezone.utc).isoformat()
        try:
            with closing(sqlite3.connect(str(self.db_path), timeout=15.0, check_same_thread=False)) as conn:
                conn.execute(
                    "INSERT INTO users (id, email, name, pw_hash, salt, created_at) VALUES (?, ?, ?, ?, ?, ?)",
                    (uid, clean_email, clean_name, pw_hash, salt, now),
                )
                conn.commit()
        except sqlite3.IntegrityError:
            return {"ok": False, "error": "An account with this email already exists. Try signing in."}

        self._save_session({
            "id": uid,
            "email": clean_email,
            "name": clean_name,
            "avatar_url": "",
            "provider": "local",
            "mode": "local",
            "logged_in_at": int(time.time()),
        })
        return {"ok": True, "user": self.get_state()["user"]}

    def login(self, email: str, password: str) -> dict:
        clean_email = (email or "").strip().lower()
        if not clean_email or not password:
            return {"ok": False, "error": "Enter both email and password."}

        if self.is_cloud_configured():
            import requests
            try:
                r = requests.post(
                    f"{self.cfg['supabase_url']}/auth/v1/token?grant_type=password",
                    headers=self._sb_headers(),
                    json={"email": clean_email, "password": password},
                    timeout=15,
                )
                data = r.json()
                if r.status_code >= 400:
                    msg = data.get("error_description") or data.get("msg") or "Invalid email or password."
                    return {"ok": False, "error": msg}
                user = data.get("user") or {}
                meta = user.get("user_metadata") or {}
                sess = {
                    "id": user.get("id", ""),
                    "email": user.get("email", clean_email),
                    "name": meta.get("full_name") or meta.get("name") or clean_email.split("@")[0].title(),
                    "avatar_url": meta.get("avatar_url") or meta.get("picture") or "",
                    "provider": "email",
                    "mode": "cloud",
                    "access_token": data.get("access_token", ""),
                    "refresh_token": data.get("refresh_token", ""),
                    "logged_in_at": int(time.time()),
                }
                self._save_session(sess)
                self._upsert_cloud_profile(sess)
                return {"ok": True, "user": self.get_state()["user"]}
            except Exception as exc:
                return {"ok": False, "error": f"Cloud login failed: {exc}"}

        with closing(sqlite3.connect(str(self.db_path), timeout=15.0, check_same_thread=False)) as conn:
            row = conn.execute(
                "SELECT id, email, name, pw_hash, salt FROM users WHERE email = ?", (clean_email,)
            ).fetchone()
        if not row:
            return {"ok": False, "error": "No account found with this email. Create one first."}
        uid, em, nm, stored_hash, salt = row
        check_hash = self._hash_pw(password, salt)
        if not hmac.compare_digest(stored_hash, check_hash):
            return {"ok": False, "error": "Incorrect password."}

        self._save_session({
            "id": uid,
            "email": em,
            "name": nm,
            "avatar_url": "",
            "provider": "local",
            "mode": "local",
            "logged_in_at": int(time.time()),
        })
        return {"ok": True, "user": self.get_state()["user"]}

    def continue_guest(self) -> dict:
        self._save_session({
            "id": "guest_local",
            "email": "Offline Mode",
            "name": "Guest",
            "avatar_url": "",
            "provider": "guest",
            "mode": "local",
            "logged_in_at": int(time.time()),
        })
        return {"ok": True, "user": self.get_state()["user"]}

    def complete_oauth_session(self, access_token: str, refresh_token: str = "") -> dict:
        if not self.is_cloud_configured():
            return {"ok": False, "error": "Supabase is not configured."}
        if not access_token:
            return {"ok": False, "error": "Missing OAuth access token."}
        import requests
        try:
            r = requests.get(
                f"{self.cfg['supabase_url']}/auth/v1/user",
                headers=self._sb_headers(access_token),
                timeout=15,
            )
            if r.status_code >= 400:
                return {"ok": False, "error": "Could not verify OAuth session token."}
            user = r.json()
            meta = user.get("user_metadata") or {}
            app_meta = user.get("app_metadata") or {}
            email = user.get("email") or ""
            name = meta.get("full_name") or meta.get("name") or (email.split("@")[0].title() if email else "Student")
            sess = {
                "id": user.get("id", ""),
                "email": email,
                "name": name,
                "avatar_url": meta.get("avatar_url") or meta.get("picture") or "",
                "provider": app_meta.get("provider", "oauth"),
                "mode": "cloud",
                "access_token": access_token,
                "refresh_token": refresh_token or "",
                "logged_in_at": int(time.time()),
            }
            self._save_session(sess)
            self._upsert_cloud_profile(sess)
            return {"ok": True, "user": self.get_state()["user"]}
        except Exception as exc:
            return {"ok": False, "error": f"OAuth verification error: {exc}"}

    def logout(self) -> dict:
        self._save_session(None)
        return {"ok": True}

    def _refresh_cloud_token(self) -> bool:
        if not self.session or not self.session.get("refresh_token") or not self.is_cloud_configured():
            return False
        import requests
        try:
            r = requests.post(
                f"{self.cfg['supabase_url']}/auth/v1/token?grant_type=refresh_token",
                headers=self._sb_headers(),
                json={"refresh_token": self.session["refresh_token"]},
                timeout=12,
            )
            if r.status_code == 200:
                data = r.json()
                self.session["access_token"] = data.get("access_token", self.session["access_token"])
                self.session["refresh_token"] = data.get("refresh_token", self.session["refresh_token"])
                self._save_session(self.session)
                return True
        except Exception:
            pass
        return False

    def _upsert_cloud_profile(self, sess: dict):
        if not self.is_cloud_configured() or not sess.get("access_token"):
            return
        import requests
        try:
            headers = self._sb_headers(sess["access_token"])
            headers["Prefer"] = "resolution=merge-duplicates"
            requests.post(
                f"{self.cfg['supabase_url']}/rest/v1/profiles",
                headers=headers,
                json={
                    "id": sess["id"],
                    "email": sess["email"],
                    "full_name": sess["name"],
                    "avatar_url": sess.get("avatar_url", ""),
                    "provider": sess.get("provider", "email"),
                    "last_seen": datetime.now(timezone.utc).isoformat(),
                },
                timeout=10,
            )
        except Exception:
            pass

    def sync_sessions(self, sessions_dir: Path) -> dict:
        if not self.session or self.session.get("mode") != "cloud" or not self.is_cloud_configured():
            return {"ok": False, "message": "Sign in with a Cloud account (Google/GitHub/Microsoft/Email) to sync notes."}
        import requests

        token = self.session.get("access_token", "")
        uid = self.session.get("id", "")
        base_rest = f"{self.cfg['supabase_url']}/rest/v1/lecture_notes"

        def _req(method: str, url: str, **kwargs):
            nonlocal token
            r = requests.request(method, url, headers=self._sb_headers(token) | kwargs.pop("extra_headers", {}), timeout=15, **kwargs)
            if r.status_code == 401 and self._refresh_cloud_token():
                token = self.session["access_token"]
                r = requests.request(method, url, headers=self._sb_headers(token) | kwargs.pop("extra_headers", {}), timeout=15, **kwargs)
            return r

        pushed = 0
        pulled = 0
        _tomb_file = Path(sessions_dir).parent / "deleted_sessions.json"
        try:
            _tomb_ids = set(json.loads(_tomb_file.read_text(encoding="utf-8"))) if _tomb_file.exists() else set()
        except Exception:
            _tomb_ids = set()
        for _tid in list(_tomb_ids):
            try:
                _req("DELETE", f"{base_rest}?session_id=eq.{_tid}&user_id=eq.{uid}")
            except Exception:
                pass
        try:
            # 1. Push local notes up to user's private RLS-protected Postgres rows
            for folder in Path(sessions_dir).iterdir():
                if not folder.is_dir():
                    continue
                md_file = folder / "notes.md"
                if not md_file.exists():
                    continue
                md_text = md_file.read_text(encoding="utf-8", errors="ignore")
                first_line = next((ln[2:].strip() for ln in md_text.splitlines() if ln.startswith("# ")), folder.name)
                payload = {
                    "user_id": uid,
                    "session_id": folder.name,
                    "title": first_line[:180],
                    "markdown": md_text,
                    "updated_at": datetime.fromtimestamp(md_file.stat().st_mtime, tz=timezone.utc).isoformat(),
                }
                r = _req(
                    "POST",
                    f"{base_rest}?on_conflict=user_id,session_id",
                    extra_headers={"Prefer": "resolution=merge-duplicates"},
                    json=payload,
                )
                if r.status_code in (200, 201, 204):
                    pushed += 1

            # 2. Pull any cloud notes missing locally
            r_get = _req("GET", f"{base_rest}?user_id=eq.{uid}&select=session_id,markdown,updated_at")
            if r_get.status_code == 200:
                for row in r_get.json():
                    sid = Path(row.get("session_id") or "").name
                    if not sid:
                        continue
                    target = Path(sessions_dir) / sid / "notes.md"
                    if not target.exists() and row.get("markdown"):
                        target.parent.mkdir(parents=True, exist_ok=True)
                        target.write_text(row["markdown"], encoding="utf-8")
                        pulled += 1

            self.last_sync_text = f"Synced {datetime.now().strftime('%I:%M %p')}"
            return {"ok": True, "pushed": pushed, "pulled": pulled, "sync_status": self.last_sync_text}
        except Exception as exc:
            self.last_sync_text = "Sync failed"
            return {"ok": False, "message": f"Cloud sync error: {exc}"}

    def delete_account(self) -> dict:
        """DPDP Act 2023 Right to Erasure: deletes user's cloud notes/profile and local account."""
        sess = self.session
        if not sess:
            return {"ok": False, "error": "No active account signed in."}

        uid = sess.get("id", "")
        email = sess.get("email", "")
        mode = sess.get("mode", "local")
        cloud_errors = []

        if mode == "cloud" and self.is_cloud_configured() and sess.get("access_token"):
            import requests
            token = sess["access_token"]
            for table, col in (("lecture_notes", "user_id"), ("profiles", "id")):
                try:
                    r = requests.delete(
                        f"{self.cfg['supabase_url']}/rest/v1/{table}?{col}=eq.{uid}",
                        headers=self._sb_headers(token),
                        timeout=12,
                    )
                    if r.status_code == 401 and self._refresh_cloud_token():
                        token = self.session["access_token"]
                        r = requests.delete(
                            f"{self.cfg['supabase_url']}/rest/v1/{table}?{col}=eq.{uid}",
                            headers=self._sb_headers(token),
                            timeout=12,
                        )
                    if r.status_code >= 400:
                        cloud_errors.append(f"{table}: HTTP {r.status_code}")
                except Exception as exc:
                    cloud_errors.append(f"{table}: {exc}")

        if email and email != "Offline Mode":
            try:
                with closing(sqlite3.connect(str(self.db_path), timeout=15.0, check_same_thread=False)) as conn:
                    conn.execute("DELETE FROM users WHERE id = ? OR email = ?", (uid, email.lower()))
                    conn.commit()
            except Exception:
                pass

        self._save_session(None)
        if cloud_errors:
            return {"ok": True, "warning": "Signed out & local data removed; cloud partial: " + ", ".join(cloud_errors)}
        return {"ok": True, "message": "Account data erased from cloud and local storage."}
