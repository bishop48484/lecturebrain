$ErrorActionPreference = "Stop"
$root = "$env:USERPROFILE\LectureBrain"
$utf8 = New-Object System.Text.UTF8Encoding($false)

Write-Host "Applying Tweak 7 (Big-Tech Login, OAuth, Cloud Sync & Full Audit)..." -ForegroundColor Cyan

Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like "*LectureBrain*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 400

# 1. Permanently lock requirements.txt (fixes the av>=19 PyAV bug for all public installs)
$reqText = @"
fastapi>=0.115.0
uvicorn>=0.32.0
pydantic>=2.8.0
requests>=2.32.0
google-genai>=1.0.0
faster-whisper>=1.1.0
av>=14.0.0,<19.0.0
pyaudiowpatch>=0.2.12.6
mss>=9.0.1
numpy>=1.26.0
pillow>=10.4.0
"@
[System.IO.File]::WriteAllText("$root\requirements.txt", $reqText, $utf8)

# 2. Create auth_config.json if missing (for Supabase Cloud OAuth & Postgres Sync)
$authCfgPath = "$root\auth_config.json"
if (-not (Test-Path $authCfgPath)) {
    $defaultAuthCfg = [ordered]@{
        supabase_url      = ""
        supabase_anon_key = ""
    }
    [System.IO.File]::WriteAllText($authCfgPath, ($defaultAuthCfg | ConvertTo-Json -Depth 3), $utf8)
}

# 3. auth.py (Supabase Google/GitHub/Microsoft/Email OAuth + Postgres Cloud Sync + Secure Local SQLite Fallback)
$authCode = @'
import hashlib
import hmac
import json
import secrets
import sqlite3
import time
from datetime import datetime, timezone
from pathlib import Path
from urllib.parse import urlencode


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
        with sqlite3.connect(str(self.db_path), check_same_thread=False) as conn:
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
                    "supabase_url": (data.get("supabase_url") or "").strip().rstrip("/"),
                    "supabase_anon_key": (data.get("supabase_anon_key") or "").strip(),
                }
            except Exception:
                pass
        return {"supabase_url": "", "supabase_anon_key": ""}

    def save_cloud_config(self, url: str, anon_key: str) -> dict:
        clean_url = (url or "").strip().rstrip("/")
        clean_key = (anon_key or "").strip()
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
        params = urlencode({"provider": prov, "redirect_to": callback_url})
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
            with sqlite3.connect(str(self.db_path), check_same_thread=False) as conn:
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

        with sqlite3.connect(str(self.db_path), check_same_thread=False) as conn:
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
'@
[System.IO.File]::WriteAllText("$root\auth.py", $authCode, $utf8)

# 4. app.py (Complete backend with Auth endpoints + OAuth callback + Auto background cloud sync)
$appCode = @'
import csv
import io
import json
import re
import shutil
import subprocess
import sys
import threading
from datetime import datetime
from pathlib import Path

from fastapi import FastAPI, Query
from fastapi.responses import FileResponse, HTMLResponse, PlainTextResponse, StreamingResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel

from auth import AuthManager
from prompts import ANKI_PROMPT, ASK_BRAIN_PROMPT, QUIZ_PROMPT, WRAPUP_PROMPT
from worker import LectureWorker

BASE_DIR = Path(__file__).resolve().parent
CONFIG_PATH = BASE_DIR / "config.json"
SESSIONS_DIR = BASE_DIR / "sessions"
ASSETS_DIR = BASE_DIR / "assets"
VENDOR_DIR = BASE_DIR / "ui" / "vendor"
SESSIONS_DIR.mkdir(exist_ok=True)
ASSETS_DIR.mkdir(exist_ok=True)
VENDOR_DIR.mkdir(parents=True, exist_ok=True)

config = json.loads(CONFIG_PATH.read_text(encoding="utf-8-sig"))
worker = LectureWorker(config, BASE_DIR)
auth = AuthManager(BASE_DIR)

app = FastAPI(title="LectureBrain")
app.mount("/sessions", StaticFiles(directory=str(SESSIONS_DIR)), name="sessions")
app.mount("/assets", StaticFiles(directory=str(ASSETS_DIR)), name="assets")
app.mount("/vendor", StaticFiles(directory=str(VENDOR_DIR)), name="vendor")


def _trigger_bg_sync():
    if auth.session and auth.session.get("mode") == "cloud" and auth.is_cloud_configured():
        threading.Thread(target=auth.sync_sessions, args=(SESSIONS_DIR,), daemon=True).start()


def _parse_title(md: str, fallback: str) -> tuple[str, str, str]:
    first = ""
    for line in md.splitlines():
        if line.strip().startswith("# "):
            first = line.strip()[2:].strip()
            break
    raw = first or fallback.replace("_", " ")
    parts = re.split(r"\s*(?:\||(?:\u00e2\u20ac[\u201c\u201d\u0094]?)|\u2014|\u2013| - )\s*", raw, maxsplit=1)
    if len(parts) == 2 and parts[0].strip() and parts[1].strip():
        subj, chap = parts[0].strip(), parts[1].strip()
        return f"{subj} / {chap}", subj, chap
    return raw, "", raw


def _resolve_md_path(session_id: str | None) -> tuple[Path | None, str]:
    if session_id:
        safe = Path(session_id).name
        p = SESSIONS_DIR / safe / "notes.md"
        if p.exists():
            return p, safe
    if worker.memory and worker.memory.md_path.exists():
        return worker.memory.md_path, worker.session_id
    return None, ""


def _extract_json_array(raw: str) -> list:
    txt = (raw or "").strip()
    txt = re.sub(r"^```(?:json)?\s*", "", txt, flags=re.IGNORECASE)
    txt = re.sub(r"\s*```$", "", txt)
    start = txt.find("[")
    end = txt.rfind("]")
    if start != -1 and end != -1 and end > start:
        txt = txt[start : end + 1]
    return json.loads(txt)


class RegisterRequest(BaseModel):
    name: str = ""
    email: str
    password: str


class LoginRequest(BaseModel):
    email: str
    password: str


class OAuthTokenRequest(BaseModel):
    access_token: str
    refresh_token: str = ""


class CloudConfigRequest(BaseModel):
    supabase_url: str = ""
    supabase_anon_key: str = ""


class StartRequest(BaseModel):
    subject: str = ""
    chapter: str = ""
    resume_session_id: str = ""


class AskRequest(BaseModel):
    question: str
    session_id: str = ""


class SaveNotesRequest(BaseModel):
    session_id: str = ""
    markdown: str


class HighlightRequest(BaseModel):
    session_id: str = ""
    text: str
    remove: bool = False


class SessionActionRequest(BaseModel):
    session_id: str = ""


class SettingsRequest(BaseModel):
    provider: str = "hybrid"
    cloud_provider: str = "gemini"
    api_keys: dict = {}
    cloud_models: dict = {}
    speech_engine: str = "local_whisper"
    tick_seconds: int = 45
    capture_region: str = "left_half"
    note_style: str = "smart_concise"
    include_diagrams: bool = True
    include_screenshots: bool = False
    obsidian_vault_folder: str = ""


@app.get("/")
def serve_ui():
    return FileResponse(BASE_DIR / "ui" / "index.html")


@app.get("/auth/callback", response_class=HTMLResponse)
def oauth_callback():
    return HTMLResponse(
        """<!DOCTYPE html>
<html><head><meta charset="UTF-8"><title>Signing in to LectureBrain...</title>
<style>
  body{margin:0;height:100vh;display:flex;align-items:center;justify-content:center;background:#0a0d16;color:#e8ecf8;font-family:system-ui,sans-serif;}
  .box{text-align:center;padding:28px 34px;border-radius:16px;background:#121728;border:1px solid #262e49;}
  .spin{width:34px;height:34px;border:3px solid #2a3352;border-top-color:#f43f5e;border-radius:50%;margin:0 auto 14px;animation:s .8s linear infinite;}
  @keyframes s{to{transform:rotate(360deg)}}
</style></head><body>
<div class="box"><div class="spin"></div><div id="msg">Completing secure sign-in...</div></div>
<script>
(async () => {
  const hash = new URLSearchParams(window.location.hash.replace(/^#/, ""));
  const access = hash.get("access_token");
  const refresh = hash.get("refresh_token") || "";
  if (!access) {
    document.getElementById("msg").textContent = "Sign-in cancelled or missing token. Returning...";
    setTimeout(() => { window.location.href = "/"; }, 1400);
    return;
  }
  const r = await fetch("/api/auth/oauth-session", {
    method: "POST",
    headers: {"Content-Type": "application/json"},
    body: JSON.stringify({ access_token: access, refresh_token: refresh })
  });
  const res = await r.json();
  if (res.ok) {
    window.location.href = "/";
  } else {
    document.getElementById("msg").textContent = res.error || "OAuth sign-in failed.";
    setTimeout(() => { window.location.href = "/"; }, 2200);
  }
})();
</script></body></html>"""
    )


@app.get("/api/auth/me")
def auth_me():
    return auth.get_state()


@app.post("/api/auth/register")
def auth_register(req: RegisterRequest):
    res = auth.register(req.name, req.email, req.password)
    if res.get("ok") and not res.get("confirm_email"):
        _trigger_bg_sync()
    return res


@app.post("/api/auth/login")
def auth_login(req: LoginRequest):
    res = auth.login(req.email, req.password)
    if res.get("ok"):
        _trigger_bg_sync()
    return res


@app.post("/api/auth/guest")
def auth_guest():
    return auth.continue_guest()


@app.get("/api/auth/oauth-url")
def auth_oauth_url(provider: str = Query(default="google")):
    return auth.get_oauth_url(provider, "http://127.0.0.1:8765/auth/callback")


@app.post("/api/auth/oauth-session")
def auth_oauth_session(req: OAuthTokenRequest):
    res = auth.complete_oauth_session(req.access_token, req.refresh_token)
    if res.get("ok"):
        _trigger_bg_sync()
    return res


@app.post("/api/auth/cloud-config")
def auth_cloud_config(req: CloudConfigRequest):
    return auth.save_cloud_config(req.supabase_url, req.supabase_anon_key)


@app.post("/api/auth/sync")
def auth_sync():
    return auth.sync_sessions(SESSIONS_DIR)


@app.post("/api/auth/logout")
def auth_logout():
    return auth.logout()


@app.get("/api/status")
def get_status():
    return {
        "running": worker.running,
        "paused": worker.paused,
        "status_text": worker.status_text,
        "skipped_count": worker.skipped_count,
        "total_notes": worker.memory.total_notes if worker.memory else 0,
        "active_session_id": worker.session_id,
        "engine": worker.llm.last_engine_used,
        "note_style": config.get("note_style", "smart_concise"),
        "cloud_provider": config.get("cloud_provider", "gemini"),
        "capture_region": config.get("capture_region", "left_half"),
        "sync_status": auth.last_sync_text,
        "logs": worker.get_logs(),
    }


@app.get("/api/sessions")
def list_sessions(q: str = Query(default="")):
    needle = q.strip().lower()
    items = []
    for folder in SESSIONS_DIR.iterdir():
        if not folder.is_dir():
            continue
        md_file = folder / "notes.md"
        if not md_file.exists():
            continue
        try:
            text = md_file.read_text(encoding="utf-8", errors="ignore")
        except Exception:
            continue
        if needle and needle not in text.lower() and needle not in folder.name.lower():
            continue
        title, subj, chap = _parse_title(text, folder.name)
        stat = md_file.stat()
        blocks = len(re.findall(r"^###\s+", text, flags=re.MULTILINE))
        items.append({
            "id": folder.name,
            "title": title,
            "subject": subj,
            "chapter": chap,
            "blocks": blocks,
            "updated": datetime.fromtimestamp(stat.st_mtime).strftime("%d %b, %I:%M %p"),
            "mtime": stat.st_mtime,
            "is_live": worker.running and worker.session_id == folder.name,
        })
    items.sort(key=lambda x: x["mtime"], reverse=True)
    return {"sessions": items}


@app.get("/api/sessions/{session_id}")
def get_session(session_id: str):
    p, sid = _resolve_md_path(session_id)
    if not p:
        return {"ok": False, "error": "Session not found"}
    md = p.read_text(encoding="utf-8", errors="ignore")
    title, subj, chap = _parse_title(md, sid)
    return {"ok": True, "id": sid, "title": title, "subject": subj, "chapter": chap, "markdown": md}


@app.delete("/api/sessions/{session_id}")
def delete_session(session_id: str):
    safe = Path(session_id).name
    if worker.running and worker.session_id == safe:
        return {"ok": False, "error": "Stop the live session before deleting it."}
    target = SESSIONS_DIR / safe
    if target.exists() and target.is_dir():
        shutil.rmtree(target, ignore_errors=True)
        return {"ok": True}
    return {"ok": False, "error": "Not found"}


@app.get("/api/settings")
def get_settings():
    api_keys = dict(config.get("api_keys") or {})
    if config.get("gemini_api_key") and not api_keys.get("gemini"):
        api_keys["gemini"] = config["gemini_api_key"]
    cloud_models = dict(config.get("cloud_models") or {})
    cloud_models.setdefault("gemini", config.get("gemini_primary_model", "gemini-3.5-flash-lite"))
    cloud_models.setdefault("groq", "meta-llama/llama-4-scout-17b-16e-instruct")
    cloud_models.setdefault("deepseek", "deepseek-chat")
    cloud_models.setdefault("kimi", "moonshot-v1-8k")
    cloud_models.setdefault("openrouter", "openrouter/free")
    cloud_models.setdefault("huggingface", "Qwen/Qwen2.5-VL-72B-Instruct")
    return {
        "provider": config.get("provider", "hybrid"),
        "cloud_provider": config.get("cloud_provider", "gemini"),
        "api_keys": api_keys,
        "cloud_models": cloud_models,
        "speech_engine": config.get("speech_engine", "local_whisper"),
        "tick_seconds": config.get("tick_seconds", 45),
        "capture_region": config.get("capture_region", "left_half"),
        "custom_bbox": config.get("custom_bbox"),
        "note_style": config.get("note_style", "smart_concise"),
        "include_diagrams": bool(config.get("include_diagrams", True)),
        "include_screenshots": bool(config.get("include_screenshots", False)),
        "obsidian_vault_folder": config.get("obsidian_vault_folder", ""),
        "ollama_model": config.get("ollama_model", "qwen3.5:2b"),
    }


@app.post("/api/settings")
def save_settings(req: SettingsRequest):
    config["provider"] = req.provider
    config["cloud_provider"] = req.cloud_provider
    clean_keys = {k: (v or "").strip() for k, v in (req.api_keys or {}).items()}
    clean_models = {k: (v or "").strip() for k, v in (req.cloud_models or {}).items()}
    config["api_keys"] = clean_keys
    config["cloud_models"] = clean_models
    if clean_keys.get("gemini"):
        config["gemini_api_key"] = clean_keys["gemini"]
    if clean_models.get("gemini"):
        config["gemini_primary_model"] = clean_models["gemini"]
    config["speech_engine"] = req.speech_engine
    config["tick_seconds"] = max(20, min(180, int(req.tick_seconds)))
    config["capture_region"] = req.capture_region
    config["note_style"] = req.note_style
    config["include_diagrams"] = bool(req.include_diagrams)
    config["include_screenshots"] = bool(req.include_screenshots)
    config["obsidian_vault_folder"] = req.obsidian_vault_folder.strip().replace("\\", "/")
    CONFIG_PATH.write_text(json.dumps(config, indent=2), encoding="utf-8")
    worker.update_config(config)
    return {"ok": True}


@app.post("/api/pick-region")
def pick_video_region():
    picker_py = BASE_DIR / "region_picker.py"
    try:
        res = subprocess.run(
            [sys.executable, str(picker_py)],
            capture_output=True,
            text=True,
            timeout=90,
        )
        if res.returncode == 0 and res.stdout.strip():
            bbox = json.loads(res.stdout.strip().splitlines()[-1])
            config["custom_bbox"] = bbox
            config["capture_region"] = "custom"
            CONFIG_PATH.write_text(json.dumps(config, indent=2), encoding="utf-8")
            worker.update_config(config)
            worker.log(f"Custom video box locked: {bbox['width']}x{bbox['height']} at ({bbox['left']},{bbox['top']})")
            return {"ok": True, "bbox": bbox}
        return {"ok": False, "message": "Selection cancelled."}
    except Exception as exc:
        return {"ok": False, "message": str(exc)}


@app.get("/api/notes", response_class=PlainTextResponse)
def get_notes(session_id: str = Query(default="")):
    p, _ = _resolve_md_path(session_id or None)
    if not p:
        return (
            "# Welcome to LectureBrain\n\n"
            "1. Type your **Subject** & **Chapter Name** above (or hover **Library** on the left to open/resume past chapters).\n"
            "2. Click **Crop Video** to draw a box over your lecture video, or use Left-Half split screen.\n"
            "3. Click **Start** to build live visual notes with **Thinking Clouds**, **Formula Ribbons**, **Sticky Notes**, and **Flowcharts**.\n"
            "4. Use **Highlight**, **Edit**, **Quiz**, **Anki**, **Wrap-Up**, and **Export PDF** anytime."
        )
    return p.read_text(encoding="utf-8", errors="ignore")


@app.post("/api/notes/save")
def save_notes(req: SaveNotesRequest):
    p, sid = _resolve_md_path(req.session_id or None)
    if not p:
        return {"ok": False, "message": "No session open to save."}
    if worker.memory and worker.session_id == sid:
        worker.memory.save_markdown(req.markdown)
    else:
        p.write_text(req.markdown, encoding="utf-8")
    _trigger_bg_sync()
    return {"ok": True}


@app.post("/api/notes/highlight")
def toggle_highlight(req: HighlightRequest):
    p, sid = _resolve_md_path(req.session_id or None)
    if not p:
        return {"ok": False, "message": "No session open."}
    phrase = (req.text or "").strip()
    if len(phrase) < 2:
        return {"ok": False, "message": "Select a word or phrase first."}

    md = p.read_text(encoding="utf-8", errors="ignore")
    marked = f'<mark class="lb-hl">{phrase}</mark>'
    if marked in md:
        new_md = md.replace(marked, phrase, 1)
    elif req.remove:
        return {"ok": False, "message": "Highlight not found."}
    elif phrase in md:
        new_md = md.replace(phrase, marked, 1)
    else:
        return {"ok": False, "message": "Select plain text within a single bullet or line."}

    if worker.memory and worker.session_id == sid:
        worker.memory.save_markdown(new_md)
    else:
        p.write_text(new_md, encoding="utf-8")
    _trigger_bg_sync()
    return {"ok": True, "markdown": new_md}


@app.post("/api/start")
def start_session(req: StartRequest):
    worker.start(req.subject, req.chapter, resume_session_id=(req.resume_session_id or "").strip() or None)
    return {"ok": True}


@app.post("/api/pause")
def pause_session():
    worker.pause()
    return {"ok": True}


@app.post("/api/resume")
def resume_session():
    worker.resume()
    return {"ok": True}


@app.post("/api/stop")
def stop_session():
    worker.stop()
    _trigger_bg_sync()
    return {"ok": True}


@app.post("/api/force-tick")
def force_tick():
    worker.force_tick()
    return {"ok": True}


@app.post("/api/wrapup")
def generate_wrapup(req: SessionActionRequest):
    p, sid = _resolve_md_path(req.session_id or None)
    if not p:
        return {"ok": False, "message": "Capture or open a lecture first before generating a Wrap-Up."}
    try:
        full_md = p.read_text(encoding="utf-8", errors="ignore")
        if len(full_md.strip()) < 80:
            return {"ok": False, "message": "Capture at least 1 note block first."}
        snippet = full_md[-14000:] if len(full_md) > 14000 else full_md
        worker.log("Generating Chapter Revision Sheet + Top 5 Exam Questions...")
        summary = worker.llm.generate(WRAPUP_PROMPT, f"LECTURE NOTES:\n{snippet}")
        if summary:
            new_md = full_md.rstrip() + "\n\n---\n\n" + summary.strip() + "\n"
            if worker.memory and worker.session_id == sid:
                worker.memory.save_markdown(new_md)
            else:
                p.write_text(new_md, encoding="utf-8")
            _trigger_bg_sync()
            worker.log("Chapter Wrap-Up appended cleanly.")
            return {"ok": True, "markdown": new_md}
        return {"ok": False, "message": "Empty response from AI."}
    except Exception as exc:
        worker.log(f"Wrap-Up error: {exc}")
        return {"ok": False, "message": str(exc)}


@app.post("/api/quiz")
def generate_quiz(req: SessionActionRequest):
    p, _ = _resolve_md_path(req.session_id or None)
    if not p:
        return {"ok": False, "message": "Open or record a lecture first to take a Quiz."}
    full_md = p.read_text(encoding="utf-8", errors="ignore")
    if len(full_md.strip()) < 80:
        return {"ok": False, "message": "Capture a bit more lecture content first."}
    try:
        worker.log("Generating timed 5-question MCQ Quiz...")
        raw = worker.llm.generate(QUIZ_PROMPT, f"LECTURE NOTES:\n{full_md[-12000:]}")
        questions = _extract_json_array(raw)
        if not isinstance(questions, list) or not questions:
            return {"ok": False, "message": "AI returned no quiz questions. Try again."}
        return {"ok": True, "questions": questions[:8]}
    except Exception as exc:
        worker.log(f"Quiz error: {exc}")
        return {"ok": False, "message": f"Quiz generation failed: {exc}"}


@app.get("/api/export-anki")
def export_anki(session_id: str = Query(default="")):
    p, sid = _resolve_md_path(session_id or None)
    if not p:
        return PlainTextResponse("No session open to export.", status_code=404)
    full_md = p.read_text(encoding="utf-8", errors="ignore")

    pairs = []
    for m in re.finditer(r"\*\*Q:\*\*\s*(.+?)\s*\*\*A:\*\*\s*(.+?)(?=\n-|\n#|\n---|\Z)", full_md, flags=re.DOTALL):
        q = re.sub(r"\s+", " ", m.group(1)).strip()
        a = re.sub(r"\s+", " ", m.group(2)).strip()
        if q and a:
            pairs.append((q, a))

    if len(pairs) < 3:
        try:
            raw = worker.llm.generate(ANKI_PROMPT, f"LECTURE NOTES:\n{full_md[-12000:]}")
            cards = _extract_json_array(raw)
            for c in cards:
                f_txt = str(c.get("front", "")).strip()
                b_txt = str(c.get("back", "")).strip()
                if f_txt and b_txt:
                    pairs.append((f_txt, b_txt))
        except Exception as exc:
            return PlainTextResponse(f"Could not build Anki deck: {exc}", status_code=500)

    out = io.StringIO()
    writer = csv.writer(out)
    for front, back in pairs:
        writer.writerow([front, back])

    filename = f"{sid or 'lecture'}_anki.csv"
    return StreamingResponse(
        iter([out.getvalue().encode("utf-8-sig")]),
        media_type="text/csv",
        headers={"Content-Disposition": f'attachment; filename="{filename}"'},
    )


@app.post("/api/ask")
def ask_brain(req: AskRequest):
    p, sid = _resolve_md_path(req.session_id or None)
    if not p:
        return {"answer": "Start or open a lecture first so LectureBrain has context."}
    if worker.memory and worker.session_id == sid:
        brief = worker.memory.rolling_brief or "Early in lecture."
        rag = worker.memory.retrieve_relevant(req.question, top_k=4) or worker.memory.get_recent_notes(limit=3)
    else:
        raw = p.read_text(encoding="utf-8", errors="ignore")
        brief = "Saved chapter notes."
        rag = raw[-8000:]
    prompt = ASK_BRAIN_PROMPT.format(brief=brief, rag_context=rag, question=req.question)
    try:
        ans = worker.llm.generate("You are a sharp, concise academic tutor.", prompt)
        return {"answer": ans}
    except Exception as exc:
        return {"answer": f"Could not answer right now: {exc}"}


@app.get("/api/download")
def download_md(session_id: str = Query(default="")):
    p, sid = _resolve_md_path(session_id or None)
    if not p:
        return PlainTextResponse("No session notes open yet.", status_code=404)
    return FileResponse(p, media_type="text/markdown", filename=f"{sid or 'lecture'}.md")
'@
[System.IO.File]::WriteAllText("$root\app.py", $appCode, $utf8)

# 5. ui/index.html (Big-Tech Animated Glassmorphic Login + OAuth + Profile Menu + Full Tweak 6 Studio Workspace, 100% Pure ASCII)
$htmlCode = @'
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>LectureBrain</title>
  <link rel="icon" type="image/svg+xml" href="/assets/logo.svg" />
  <link rel="preconnect" href="https://fonts.googleapis.com" />
  <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin />
  <link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700&family=JetBrains+Mono:wght@500;600&family=Plus+Jakarta+Sans:wght@600;700;800&display=swap" rel="stylesheet" media="print" onload="this.media='all'" />
  <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.css" media="print" onload="this.media='all'" />
  <script defer src="/vendor/marked.min.js" onerror="this.src='https://cdn.jsdelivr.net/npm/marked/marked.min.js'"></script>
  <script defer src="/vendor/katex.min.js" onerror="this.src='https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.js'"></script>
  <script defer src="/vendor/auto-render.min.js" onerror="this.src='https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/contrib/auto-render.min.js'"></script>
  <script defer src="/vendor/mermaid.min.js" onerror="this.src='https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.min.js'"></script>
  <style>
    :root {
      --bg: #0a0d16; --panel: #111524; --surface: #171c2e; --border: #252c44;
      --text: #eaeef8; --muted: #939db8; --strong: #7dd3fc;
      --accent: #e11d48; --accent-hover: #be123c; --ok: #22c55e; --err: #ef4444;
      --cloud-bg: linear-gradient(135deg, #211847 0%, #162144 100%); --cloud-border: #8b5cf6; --cloud-text: #f3e8ff;
      --key-bg: linear-gradient(135deg, #0b262c 0%, #0e1f33 100%); --key-border: #14b8a6; --key-text: #ccfbf1;
      --trap-bg: linear-gradient(135deg, #2d141c 0%, #2a1d11 100%); --trap-border: #f97316; --trap-text: #ffedd5;
      --sticky-bg: linear-gradient(135deg, #2c240d 0%, #241d0c 100%); --sticky-border: #facc15; --sticky-text: #fef9c3;
      --table-head: #1c243d; --table-bg: #111626;
      --hl-bg: rgba(250, 204, 21, 0.34); --hl-text: #fef08a;
      --t0-bd: #6366f1; --t0-bg: rgba(99,102,241,0.16); --t0-fg: #c7d2fe;
      --t1-bd: #14b8a6; --t1-bg: rgba(20,184,166,0.16); --t1-fg: #99f6e4;
      --t2-bd: #f43f5e; --t2-bg: rgba(244,63,94,0.16); --t2-fg: #fecdd3;
      --t3-bd: #f59e0b; --t3-bg: rgba(245,158,11,0.16); --t3-fg: #fde68a;
      --t4-bd: #a855f7; --t4-bg: rgba(168,85,247,0.16); --t4-fg: #e9d5ff;
      --subj-fg: #fda4af; --subj-bg: rgba(225,29,72,0.14); --subj-bd: rgba(244,63,94,0.45);
      --chap-fg: #f8fafc;
    }
    body.paper-mode {
      --bg: #f8fafc; --panel: #ffffff; --surface: #f1f5f9; --border: #cbd5e1;
      --text: #1e293b; --muted: #64748b; --strong: #1d4ed8;
      --cloud-bg: linear-gradient(135deg, #f5f3ff 0%, #eef2ff 100%); --cloud-border: #7c3aed; --cloud-text: #2e1065;
      --key-bg: linear-gradient(135deg, #f0fdfa 0%, #ecfeff 100%); --key-border: #0d9488; --key-text: #134e4a;
      --trap-bg: linear-gradient(135deg, #fff1f2 0%, #fff7ed 100%); --trap-border: #ea580c; --trap-text: #7c2d12;
      --sticky-bg: linear-gradient(135deg, #fefce8 0%, #fef9c3 100%); --sticky-border: #eab308; --sticky-text: #422006;
      --table-head: #eef2ff; --table-bg: #ffffff;
      --hl-bg: #fef08a; --hl-text: #0f172a;
      --t0-bd: #4338ca; --t0-bg: #e0e7ff; --t0-fg: #1e1b4b;
      --t1-bd: #0f766e; --t1-bg: #ccfbf1; --t1-fg: #134e4a;
      --t2-bd: #be123c; --t2-bg: #ffe4e6; --t2-fg: #881337;
      --t3-bd: #b45309; --t3-bg: #fef3c7; --t3-fg: #78350f;
      --t4-bd: #7e22ce; --t4-bg: #f3e8ff; --t4-fg: #581c87;
      --subj-fg: #be123c; --subj-bg: #fff1f2; --subj-bd: #fda4af;
      --chap-fg: #0f172a;
    }

    * { box-sizing: border-box; }
    body {
      margin: 0; font-family: 'Inter', 'Segoe UI', system-ui, sans-serif;
      background: var(--bg); color: var(--text); height: 100vh; display: flex; flex-direction: column; overflow: hidden;
      transition: background 0.25s ease, color 0.25s ease;
    }

    /* ================= BIG-TECH ANIMATED LOGIN SCREEN ================= */
    #authOverlay {
      position: fixed; inset: 0; z-index: 100; display: flex; align-items: center; justify-content: center;
      background: #060812; overflow-y: auto; padding: 24px;
      transition: opacity 0.4s ease, transform 0.4s ease;
    }
    #authOverlay.hidden { opacity: 0; pointer-events: none; transform: scale(1.03); }

    /* Animated Aurora Mesh + Subtle Grid */
    .aurora-bg {
      position: fixed; inset: 0; overflow: hidden; pointer-events: none; z-index: 0;
      background-image: radial-gradient(rgba(148,163,184,0.09) 1px, transparent 1px);
      background-size: 28px 28px;
    }
    .orb {
      position: absolute; border-radius: 50%; filter: blur(90px); opacity: 0.42;
      animation: orbDrift 14s ease-in-out infinite alternate;
    }
    .orb-1 { width: 420px; height: 420px; background: #e11d48; top: -110px; left: -90px; }
    .orb-2 { width: 460px; height: 460px; background: #6366f1; bottom: -140px; right: -100px; animation-delay: -5s; }
    .orb-3 { width: 320px; height: 320px; background: #06b6d4; top: 38%; left: 42%; opacity: 0.24; animation-delay: -9s; }
    @keyframes orbDrift {
      0% { transform: translate(0, 0) scale(1); }
      50% { transform: translate(35px, -28px) scale(1.08); }
      100% { transform: translate(-24px, 32px) scale(0.96); }
    }

    .auth-shell {
      position: relative; z-index: 2; width: 100%; max-width: 960px;
      display: grid; grid-template-columns: 1.08fr 1fr; gap: 38px; align-items: center;
    }
    @media (max-width: 820px) {
      .auth-shell { grid-template-columns: 1fr; max-width: 430px; }
      .auth-showcase { display: none; }
    }

    .auth-showcase { display: flex; flex-direction: column; gap: 20px; animation: fadeSlideUp 0.55s ease; }
    .hero-brand { display: flex; align-items: center; gap: 11px; }
    .hero-brand img { width: 40px; height: 40px; border-radius: 11px; box-shadow: 0 8px 24px rgba(225,29,72,0.35); }
    .hero-brand span { font-family: 'Plus Jakarta Sans', 'Segoe UI', sans-serif; font-size: 21px; font-weight: 800; color: #fff; letter-spacing: 0.5px; }
    .hero-brand b { color: #f43f5e; }
    .hero-pill {
      display: inline-flex; align-items: center; gap: 7px; width: fit-content;
      padding: 4px 12px; border-radius: 999px; font-size: 11.5px; font-weight: 600;
      background: rgba(99,102,241,0.14); border: 1px solid rgba(129,140,248,0.35); color: #c7d2fe;
    }
    .hero-pill i { width: 7px; height: 7px; border-radius: 50%; background: #22c55e; box-shadow: 0 0 8px #22c55e; }
    .hero-title {
      font-family: 'Plus Jakarta Sans', 'Segoe UI', sans-serif; font-size: 36px; font-weight: 800;
      line-height: 1.15; letter-spacing: -0.9px; margin: 0;
      background: linear-gradient(120deg, #ffffff 10%, #c7d2fe 58%, #fda4af 100%);
      -webkit-background-clip: text; -webkit-text-fill-color: transparent;
    }
    .hero-sub { font-size: 14px; color: #9aa4c2; line-height: 1.65; margin: 0; max-width: 420px; }

    .preview-stack { display: flex; flex-direction: column; gap: 11px; margin-top: 6px; }
    .mini-card {
      background: rgba(19, 24, 43, 0.72); backdrop-filter: blur(12px);
      border: 1px solid rgba(148,163,184,0.16); border-radius: 14px; padding: 11px 14px;
      display: flex; align-items: center; gap: 11px; font-size: 12.5px; color: #e2e8f0;
      box-shadow: 0 10px 28px rgba(0,0,0,0.28);
      animation: floatCard 5s ease-in-out infinite;
    }
    .mini-card:nth-child(2) { margin-left: 18px; animation-delay: -1.6s; border-color: rgba(20,184,166,0.35); }
    .mini-card:nth-child(3) { animation-delay: -3.2s; border-color: rgba(139,92,246,0.4); border-radius: 26px; }
    .mini-tag { font-size: 10px; font-weight: 800; text-transform: uppercase; letter-spacing: 0.7px; padding: 3px 8px; border-radius: 99px; flex-shrink: 0; }
    @keyframes floatCard { 0%, 100% { transform: translateY(0); } 50% { transform: translateY(-5px); } }

    /* Glassmorphic Auth Card with Animated Top Glow Beam */
    .auth-card {
      position: relative; background: rgba(16, 20, 36, 0.84); backdrop-filter: blur(22px);
      border: 1px solid rgba(148,163,184,0.18); border-radius: 22px; padding: 28px 26px 22px;
      box-shadow: 0 24px 64px rgba(0,0,0,0.58), inset 0 1px 0 rgba(255,255,255,0.07);
      display: flex; flex-direction: column; gap: 14px; overflow: hidden;
      animation: modalPop 0.42s cubic-bezier(0.22,1,0.36,1);
    }
    .auth-card::before {
      content: ""; position: absolute; top: 0; left: -40%; width: 180%; height: 2.5px;
      background: linear-gradient(90deg, transparent, #f43f5e, #8b5cf6, #06b6d4, transparent);
      animation: beamSlide 5s linear infinite;
    }
    @keyframes beamSlide { 0% { transform: translateX(-25%); } 100% { transform: translateX(25%); } }

    .auth-card-head { display: flex; align-items: center; justify-content: space-between; }
    .auth-card-head h2 { margin: 0; font-family: 'Plus Jakarta Sans', 'Segoe UI', sans-serif; font-size: 20px; font-weight: 800; color: #fff; }
    .cloud-pill {
      font-size: 10.5px; font-weight: 700; padding: 3px 9px; border-radius: 999px; cursor: pointer;
      border: 1px solid rgba(99,102,241,0.45); background: rgba(99,102,241,0.12); color: #c7d2fe;
      transition: transform 0.15s, border-color 0.2s;
    }
    .cloud-pill.ready { border-color: rgba(34,197,94,0.5); background: rgba(34,197,94,0.14); color: #86efac; }
    .cloud-pill:hover { transform: translateY(-1px); }

    .auth-tabs {
      display: grid; grid-template-columns: 1fr 1fr; padding: 4px;
      background: rgba(8,10,18,0.85); border: 1px solid #232a42; border-radius: 11px;
    }
    .auth-tab {
      background: transparent; border: none; color: #8f9ab8; padding: 7px 10px;
      border-radius: 8px; font-size: 12.5px; font-weight: 700; justify-content: center;
      box-shadow: none !important; transform: none !important;
    }
    .auth-tab.active { background: #1e2540; color: #fff; }

    .oauth-grid { display: flex; flex-direction: column; gap: 8px; }
    .oauth-btn {
      width: 100%; justify-content: center; padding: 9.5px 14px; border-radius: 10px;
      font-size: 13px; font-weight: 600; background: #171d32; border: 1px solid #2b3454; color: #f1f5f9;
    }
    .oauth-btn:hover { background: #1f2744; border-color: #818cf8; transform: translateY(-1.5px); }
    .oauth-btn.google-btn { background: #ffffff; color: #0f172a; border-color: #e2e8f0; }
    .oauth-btn.google-btn:hover { background: #f8fafc; box-shadow: 0 8px 20px rgba(255,255,255,0.18); border-color: #cbd5e1; }
    .oauth-row-2 { display: grid; grid-template-columns: 1fr 1fr; gap: 8px; }

    .auth-divider { display: flex; align-items: center; gap: 10px; font-size: 11.5px; color: #6f7a99; }
    .auth-divider::before, .auth-divider::after { content: ""; flex: 1; height: 1px; background: #232a42; }

    .auth-form { display: flex; flex-direction: column; gap: 10px; }
    .auth-input {
      width: 100%; background: rgba(9, 12, 22, 0.9); border: 1px solid #262f4d;
      color: #f8fafc; border-radius: 10px; padding: 10px 12px; font-size: 13px;
    }
    .auth-input:focus { border-color: #8b5cf6; box-shadow: 0 0 0 3px rgba(139,92,246,0.22); }
    .auth-submit {
      width: 100%; justify-content: center; padding: 10.5px 14px; border-radius: 10px;
      font-size: 13.5px; font-weight: 700;
      background: linear-gradient(135deg, #f43f5e, #6366f1); border: none; color: #fff;
      box-shadow: 0 8px 22px rgba(225,29,72,0.3);
    }
    .auth-submit:hover { box-shadow: 0 12px 28px rgba(99,102,241,0.42); transform: translateY(-1.5px); }
    .auth-error { display: none; font-size: 12px; color: #fda4af; background: rgba(225,29,72,0.14); border: 1px solid rgba(244,63,94,0.4); padding: 8px 11px; border-radius: 9px; line-height: 1.45; }
    .auth-ok { display: none; font-size: 12px; color: #86efac; background: rgba(34,197,94,0.14); border: 1px solid rgba(34,197,94,0.4); padding: 8px 11px; border-radius: 9px; line-height: 1.45; }
    .auth-footer { display: flex; align-items: center; justify-content: space-between; font-size: 11.5px; color: #7e8aa8; padding-top: 2px; }
    .text-link { background: none; border: none; padding: 0; color: #93c5fd; font-size: 11.8px; font-weight: 600; cursor: pointer; box-shadow: none !important; }
    .text-link:hover { color: #ffffff; text-decoration: underline; transform: none !important; }

    /* ================= USER PROFILE CHIP IN HEADER ================= */
    .profile-wrap { position: relative; }
    .profile-chip {
      display: inline-flex; align-items: center; gap: 6px; padding: 3.5px 9px 3.5px 4px;
      border-radius: 999px; background: var(--surface); border: 1px solid var(--border); cursor: pointer;
    }
    .profile-avatar {
      width: 22px; height: 22px; border-radius: 50%; object-fit: cover;
      background: linear-gradient(135deg, #f43f5e, #6366f1); color: #fff;
      font-size: 11px; font-weight: 800; display: flex; align-items: center; justify-content: center;
    }
    .profile-menu {
      display: none; position: absolute; right: 0; top: 36px; width: 226px; z-index: 55;
      background: var(--panel); border: 1px solid var(--border); border-radius: 12px; padding: 10px;
      box-shadow: 0 14px 36px rgba(0,0,0,0.45); flex-direction: column; gap: 7px;
      animation: modalPop 0.18s ease;
    }
    .profile-menu.open { display: flex; }
    .pm-info { border-bottom: 1px solid var(--border); padding-bottom: 8px; }
    .pm-name { font-weight: 700; font-size: 13px; color: var(--text); }
    .pm-email { font-size: 11px; color: var(--muted); word-break: break-all; }
    .pm-sync { font-size: 10.5px; color: #4ade80; margin-top: 3px; font-weight: 600; }

    /* ================= MAIN STUDIO WORKSPACE ================= */
    header { background: var(--panel); border-bottom: 1px solid var(--border); padding: 8px 12px; display: flex; flex-direction: column; gap: 7px; z-index: 25; }
    .top-row { display: flex; align-items: center; justify-content: space-between; gap: 8px; flex-wrap: wrap; }
    .left-group { display: flex; align-items: center; gap: 8px; }
    .brand { display: flex; align-items: center; gap: 7px; font-family: 'Plus Jakarta Sans', 'Segoe UI', sans-serif; font-weight: 800; font-size: 15px; color: var(--text); user-select: none; }
    .brand img { width: 22px; height: 22px; border-radius: 6px; transition: transform 0.3s cubic-bezier(0.22,1,0.36,1); }
    .brand:hover img { transform: rotate(-8deg) scale(1.08); }
    .brand span { color: var(--accent); }
    .controls { display: flex; gap: 5px; flex-wrap: wrap; align-items: center; }

    input, select, textarea {
      background: var(--bg); color: var(--text); border: 1px solid var(--border);
      border-radius: 8px; padding: 6px 10px; font-size: 12.5px; font-family: inherit;
      transition: border-color 0.2s, box-shadow 0.2s;
    }
    input:focus, select:focus { outline: none; border-color: #6366f1; box-shadow: 0 0 0 3px rgba(99,102,241,0.18); }

    button {
      display: inline-flex; align-items: center; gap: 5px;
      background: var(--surface); color: var(--text); border: 1px solid var(--border);
      border-radius: 8px; padding: 5.5px 10px; font-size: 11.8px; font-weight: 600; cursor: pointer; font-family: inherit;
      transition: transform 0.18s cubic-bezier(0.22,1,0.36,1), box-shadow 0.2s ease, border-color 0.2s ease, background 0.2s ease;
    }
    button svg { width: 14px; height: 14px; flex-shrink: 0; }
    button:hover { transform: translateY(-1.5px); border-color: #6366f1; box-shadow: 0 5px 14px rgba(99,102,241,0.22); }
    button:active { transform: translateY(0) scale(0.96); box-shadow: none; }
    button.primary { background: linear-gradient(135deg, #f43f5e, #e11d48); color: #fff; border-color: #e11d48; }
    button.primary:hover { box-shadow: 0 6px 18px rgba(225,29,72,0.38); border-color: #fb7185; }
    button.hl-active { background: #facc15 !important; color: #111827 !important; border-color: #eab308 !important; box-shadow: 0 0 14px rgba(250,204,21,0.45); }
    button.edit-active { background: #16a34a !important; color: #ffffff !important; border-color: #22c55e !important; box-shadow: 0 0 14px rgba(34,197,94,0.4); }
    button.soft-violet { border-color: rgba(139,92,246,0.55); color: #c4b5fd; }
    body.paper-mode button.soft-violet { color: #5b21b6; background: #f5f3ff; }
    button.soft-teal { border-color: rgba(20,184,166,0.55); color: #5eead4; }
    body.paper-mode button.soft-teal { color: #0f766e; background: #f0fdfa; }
    button.lib-trigger { padding: 5.5px 9px; border-color: rgba(99,102,241,0.55); }
    button.lib-trigger.pinned { background: rgba(99,102,241,0.2); border-color: #818cf8; color: #c7d2fe; }
    body.paper-mode button.lib-trigger.pinned { background: #e0e7ff; color: #312e81; }

    .resume-banner {
      display: none; align-items: center; justify-content: space-between; gap: 8px;
      background: rgba(34,197,94,0.12); border-bottom: 1px solid rgba(34,197,94,0.35);
      padding: 5px 14px; font-size: 12px; color: #4ade80;
    }
    body.paper-mode .resume-banner { color: #15803d; background: #f0fdf4; }

    .statusbar { background: var(--panel); border-bottom: 1px solid var(--border); padding: 5px 12px; font-size: 11.5px; color: var(--muted); display: flex; justify-content: space-between; align-items: center; gap: 8px; flex-wrap: wrap; }
    .dot { display: inline-block; width: 8px; height: 8px; border-radius: 50%; background: #64748b; margin-right: 6px; }
    .dot.live { background: var(--ok); box-shadow: 0 0 8px var(--ok); animation: pulseDot 1.6s infinite; }
    .dot.err { background: var(--err); box-shadow: 0 0 8px var(--err); }
    .badge { background: var(--surface); color: var(--muted); border: 1px solid var(--border); border-radius: 5px; padding: 1px 6px; font-size: 10.5px; margin-left: 4px; font-weight: 600; }

    #logDrawer { display: none; background: #06080f; border-bottom: 1px solid var(--border); padding: 7px 14px; max-height: 135px; overflow-y: auto; font-family: 'JetBrains Mono', Consolas, monospace; font-size: 11px; color: #6ee7b7; white-space: pre-wrap; line-height: 1.45; }

    .workspace { flex: 1; display: flex; min-height: 0; overflow: hidden; position: relative; }
    #hoverRail { position: absolute; left: 0; top: 0; bottom: 0; width: 12px; z-index: 28; display: flex; align-items: center; justify-content: center; cursor: pointer; }
    #hoverRail::after { content: ""; width: 4px; height: 48px; border-radius: 99px; background: rgba(129,140,248,0.35); transition: background 0.2s, height 0.2s, width 0.2s; }
    #hoverRail:hover::after { background: #818cf8; height: 76px; width: 5px; }

    #librarySidebar {
      position: absolute; left: 0; top: 0; bottom: 0; width: 256px; z-index: 32;
      background: var(--panel); border-right: 1px solid var(--border);
      display: flex; flex-direction: column; padding: 11px; gap: 8px;
      transform: translateX(-102%); opacity: 0; pointer-events: none;
      box-shadow: 12px 0 32px rgba(0,0,0,0.42);
      transition: transform 0.28s cubic-bezier(0.22,1,0.36,1), opacity 0.22s ease;
    }
    #librarySidebar.hover-open, #librarySidebar.pinned { transform: translateX(0); opacity: 1; pointer-events: auto; }
    #librarySidebar.pinned { position: relative; box-shadow: none; flex-shrink: 0; }

    .lib-head { display: flex; justify-content: space-between; align-items: center; font-family: 'Plus Jakarta Sans', sans-serif; font-weight: 800; font-size: 13px; }
    .lib-list { flex: 1; overflow-y: auto; display: flex; flex-direction: column; gap: 6px; padding-right: 2px; }
    .lib-item { background: var(--surface); border: 1px solid var(--border); border-radius: 10px; padding: 8px 10px; cursor: pointer; display: flex; flex-direction: column; gap: 4px; transition: transform 0.16s ease, border-color 0.2s ease, box-shadow 0.2s ease; }
    .lib-item:hover { transform: translateX(3px); border-color: #8b5cf6; box-shadow: 0 4px 12px rgba(139,92,246,0.16); }
    .lib-item.selected { border-color: #8b5cf6; background: rgba(139,92,246,0.1); }
    .lib-title { font-weight: 700; font-size: 12.2px; color: var(--text); line-height: 1.3; }
    .lib-meta { font-size: 10.5px; color: var(--muted); display: flex; justify-content: space-between; }
    .lib-actions { display: flex; gap: 5px; margin-top: 2px; }
    .lib-actions button { padding: 2.5px 7px; font-size: 10.5px; }

    .main-col { flex: 1; display: flex; flex-direction: column; min-width: 0; overflow: hidden; }
    .study-bar { background: var(--surface); border-bottom: 1px solid var(--border); padding: 6px 16px; display: flex; align-items: center; justify-content: space-between; gap: 6px; flex-wrap: wrap; }
    main { flex: 1; overflow-y: auto; padding: 20px 28px 40px; line-height: 1.72; position: relative; scroll-behavior: smooth; }
    main.editing-on { outline: 2px dashed rgba(34,197,94,0.55); outline-offset: -8px; background: rgba(34,197,94,0.02); }
    main.hl-cursor { cursor: text; }

    .doc-header { margin: 0 0 22px 0; padding-bottom: 14px; border-bottom: 2px solid var(--border); animation: fadeSlideUp 0.35s ease; }
    .doc-subject-row { text-align: center; margin-bottom: 20px; }
    .doc-subject {
      display: inline-block; font-family: 'Plus Jakarta Sans', 'Segoe UI', sans-serif;
      font-size: 14.5px; font-weight: 800; letter-spacing: 2.6px; text-transform: uppercase;
      color: var(--subj-fg); background: var(--subj-bg); border: 1.5px solid var(--subj-bd);
      padding: 5px 20px; border-radius: 999px;
    }
    .doc-chapter { text-align: left; font-family: 'Plus Jakarta Sans', 'Segoe UI', sans-serif; font-size: 25px; font-weight: 800; letter-spacing: -0.4px; color: var(--chap-fg); margin: 0; line-height: 1.25; }

    main h1 { font-family: 'Plus Jakarta Sans', 'Segoe UI', sans-serif; font-size: 23px; font-weight: 800; color: var(--chap-fg); margin: 4px 0 16px; }
    main h2 { font-family: 'Plus Jakarta Sans', 'Segoe UI', sans-serif; font-size: 17px; font-weight: 800; color: var(--t4-fg); background: var(--t4-bg); border-left: 4px solid var(--t4-bd); margin: 24px 0 10px; padding: 7px 13px; border-radius: 9px; }
    main h3 { font-family: 'Plus Jakarta Sans', 'Segoe UI', sans-serif; font-size: 15.8px; font-weight: 800; margin: 22px 0 10px; padding: 7px 13px; border-radius: 10px; display: flex; align-items: center; gap: 9px; border-left: 4px solid var(--t0-bd); background: var(--t0-bg); color: var(--t0-fg); animation: fadeSlideUp 0.3s ease; }
    main h3.t-0 { border-left-color: var(--t0-bd); background: var(--t0-bg); color: var(--t0-fg); }
    main h3.t-1 { border-left-color: var(--t1-bd); background: var(--t1-bg); color: var(--t1-fg); }
    main h3.t-2 { border-left-color: var(--t2-bd); background: var(--t2-bg); color: var(--t2-fg); }
    main h3.t-3 { border-left-color: var(--t3-bd); background: var(--t3-bg); color: var(--t3-fg); }
    main h3.t-4 { border-left-color: var(--t4-bd); background: var(--t4-bg); color: var(--t4-fg); }
    .topic-dot { width: 9px; height: 9px; border-radius: 50%; flex-shrink: 0; background: currentColor; }

    main strong { color: var(--strong); font-weight: 600; }
    main ul, main ol { padding-left: 20px; margin: 8px 0 12px; }
    main li { margin: 5.5px 0; }
    main li::marker { color: #f43f5e; font-weight: 800; }
    main img { max-width: 100%; border-radius: 10px; border: 1px solid var(--border); margin: 10px 0; }
    main hr { border: none; border-top: 1px dashed var(--border); margin: 22px 0; }
    mark.lb-hl { background: var(--hl-bg); color: var(--hl-text); padding: 1px 4px; border-radius: 4px; cursor: pointer; }

    @keyframes fadeSlideUp { from { opacity: 0; transform: translateY(8px); } to { opacity: 1; transform: translateY(0); } }
    @keyframes modalPop { from { opacity: 0; transform: scale(0.94) translateY(8px); } to { opacity: 1; transform: scale(1) translateY(0); } }
    @keyframes floatBob { 0%, 100% { transform: translateY(0px); } 50% { transform: translateY(-4px); } }
    @keyframes bubbleFloat { 0%, 100% { transform: translateY(0px) scale(1); } 50% { transform: translateY(-2.5px) scale(1.08); } }
    @keyframes orbitSpin { from { transform: rotate(0deg); } to { transform: rotate(360deg); } }
    @keyframes gentleWiggle { 0%, 88%, 100% { transform: rotate(0deg); } 92% { transform: rotate(-7deg); } 96% { transform: rotate(7deg); } }
    @keyframes blinkEyes { 0%, 92%, 100% { transform: scaleY(1); } 96% { transform: scaleY(0.1); } }
    @keyframes pulseDot { 0%, 100% { opacity: 1; } 50% { opacity: 0.45; } }

    .mascot { flex-shrink: 0; width: 34px; height: 34px; user-select: none; }
    .mascot-owl { animation: floatBob 3.2s ease-in-out infinite; }
    .mascot-owl .eye { transform-origin: center; animation: blinkEyes 4.5s infinite; }
    .mascot-atom .ring { transform-origin: 18px 18px; animation: orbitSpin 8s linear infinite; }
    .mascot-trap { animation: gentleWiggle 4s ease-in-out infinite; }
    .mascot-star { animation: floatBob 2.8s ease-in-out infinite; }

    .thought-wrap { position: relative; margin: 16px 0 30px 6px; max-width: 97%; animation: fadeSlideUp 0.35s ease; }
    .thought-cloud { position: relative; background: var(--cloud-bg); color: var(--cloud-text); border: 2px solid var(--cloud-border); border-radius: 36px 42px 38px 28px / 28px 34px 28px 26px; padding: 13px 20px 13px 16px; font-size: 13.6px; line-height: 1.6; display: flex; align-items: center; gap: 12px; box-shadow: 0 6px 22px rgba(139,92,246,0.16); transition: transform 0.22s ease, box-shadow 0.22s ease; }
    .thought-cloud:hover { transform: translateY(-2px); box-shadow: 0 10px 26px rgba(139,92,246,0.24); }
    .thought-cloud p, .shape-key p, .shape-trap p, .shape-sticky p { margin: 0; }
    .thought-cloud strong, .shape-key strong, .shape-trap strong, .shape-sticky strong { color: inherit; }
    .callout-body { flex: 1; min-width: 0; }
    .thought-bubbles { position: relative; height: 20px; margin-left: 26px; user-select: none; }
    .thought-bubbles span { position: absolute; display: block; border-radius: 50%; background: var(--cloud-bg); border: 1.8px solid var(--cloud-border); animation: bubbleFloat 3s ease-in-out infinite; }
    .thought-bubbles .b1 { width: 14px; height: 14px; top: 2px; left: 10px; }
    .thought-bubbles .b2 { width: 8px; height: 8px; top: 14px; left: -1px; animation-delay: 0.4s; }

    .shape-key { position: relative; margin: 14px 0; padding: 12px 16px; background: var(--key-bg); color: var(--key-text); border: 1.6px solid var(--key-border); border-left: 6px solid var(--key-border); border-radius: 6px 16px 16px 6px; display: flex; align-items: center; gap: 12px; font-size: 13.6px; line-height: 1.58; animation: fadeSlideUp 0.32s ease; }
    .shape-key ul { margin: 4px 0 0; padding-left: 18px; }
    .shape-trap { position: relative; margin: 14px 0; padding: 12px 16px; background: var(--trap-bg); color: var(--trap-text); border: 1.6px dashed var(--trap-border); border-left: 6px solid #e11d48; border-radius: 12px; display: flex; align-items: center; gap: 12px; font-size: 13.4px; line-height: 1.55; animation: fadeSlideUp 0.32s ease; }
    .shape-sticky { position: relative; margin: 14px 0; padding: 12px 24px 12px 15px; background: var(--sticky-bg); color: var(--sticky-text); border: 1.6px solid var(--sticky-border); border-radius: 10px 10px 3px 10px; display: flex; align-items: center; gap: 11px; font-size: 13.3px; line-height: 1.55; animation: fadeSlideUp 0.32s ease; }
    .shape-sticky::after { content: ""; position: absolute; right: 0; bottom: 0; width: 18px; height: 18px; background: linear-gradient(135deg, var(--sticky-border) 50%, var(--bg) 50%); border-top-left-radius: 4px; }

    main table { width: 100%; border-collapse: collapse; margin: 14px 0; font-size: 13px; background: var(--table-bg); border-radius: 10px; overflow: hidden; border: 1px solid var(--border); }
    main th, main td { border: 1px solid var(--border); padding: 8px 11px; text-align: left; }
    main th { background: var(--table-head); font-family: 'Plus Jakarta Sans', sans-serif; font-weight: 700; }

    .mermaid-card { background: #ffffff; color: #0f172a; border-radius: 14px; padding: 18px 16px; margin: 16px 0; overflow-x: auto; text-align: center; border: 2px solid #c7d2fe; box-shadow: 0 4px 16px rgba(99,102,241,0.1); animation: fadeSlideUp 0.35s ease; }
    .mermaid-card svg { max-width: 100%; height: auto; }

    .flip-card { list-style: none; background: var(--surface); border: 1px solid var(--border); border-left: 4px solid #8b5cf6; border-radius: 10px; padding: 12px 15px; margin: 10px 0 10px -18px; cursor: pointer; transition: transform 0.16s ease, border-color 0.2s; }
    .flip-card:hover { transform: translateX(3px); border-color: #8b5cf6; }
    .flip-q { font-weight: 600; color: var(--text); }
    .flip-hint { font-size: 11px; color: var(--muted); margin-top: 5px; }
    .flip-a { display: none; margin-top: 8px; padding-top: 8px; border-top: 1px dashed var(--border); }
    .flip-card.revealed .flip-a { display: block; }
    .flip-card.revealed .flip-hint { display: none; }

    .screen-signature { margin-top: 28px; text-align: right; font-family: 'Plus Jakarta Sans', sans-serif; font-size: 11px; font-style: italic; color: var(--muted); opacity: 0.8; user-select: none; }
    #printWatermark, #printFooter { display: none; }

    #toastBox {
      position: fixed; bottom: 68px; left: 50%; transform: translateX(-50%) translateY(20px);
      background: #181d31; color: #f8fafc; border: 1px solid #6366f1;
      border-radius: 999px; padding: 9px 18px; font-size: 12.5px; font-weight: 600;
      box-shadow: 0 10px 28px rgba(0,0,0,0.45); z-index: 140; opacity: 0; pointer-events: none;
      transition: opacity 0.22s ease, transform 0.28s cubic-bezier(0.22,1,0.36,1);
      max-width: 88vw; text-align: center;
    }
    #toastBox.show { opacity: 1; transform: translateX(-50%) translateY(0); }
    #toastBox.warn { border-color: #f59e0b; background: #291c0e; color: #fef3c7; }
    #toastBox.ok { border-color: #22c55e; background: #0e2418; color: #dcfce7; }

    footer { background: var(--panel); border-top: 1px solid var(--border); padding: 8px 12px; display: flex; flex-direction: column; gap: 7px; z-index: 25; }
    .ask-row { display: flex; gap: 7px; }
    .ask-row input { flex: 1; }
    #askAnswer { display: none; background: var(--surface); border: 1px solid var(--border); border-radius: 8px; padding: 10px 12px; max-height: 170px; overflow-y: auto; font-size: 13px; }

    .modal-bg { display: none; position: fixed; inset: 0; background: rgba(0,0,0,0.74); backdrop-filter: blur(5px); align-items: center; justify-content: center; z-index: 120; }
    .modal { background: var(--panel); border: 1px solid var(--border); border-radius: 14px; width: 93%; max-width: 480px; max-height: 92vh; overflow-y: auto; padding: 18px; display: flex; flex-direction: column; gap: 10px; animation: modalPop 0.24s cubic-bezier(0.22,1,0.36,1); }
    .modal.wide { max-width: 640px; }
    .modal h3 { margin: 0 0 2px; color: var(--text); font-family: 'Plus Jakarta Sans', sans-serif; }
    .section-lbl { font-size: 11px; font-weight: 700; text-transform: uppercase; letter-spacing: 0.6px; color: var(--accent); margin-top: 6px; border-bottom: 1px solid var(--border); padding-bottom: 3px; }
    .field { display: flex; flex-direction: column; gap: 4px; font-size: 12px; color: var(--muted); }
    .hint { font-size: 11px; color: var(--muted); opacity: 0.85; line-height: 1.45; }
    .check-row { display: flex; align-items: center; gap: 8px; font-size: 12.5px; color: var(--text); cursor: pointer; }
    .modal-actions { display: flex; justify-content: flex-end; gap: 8px; margin-top: 8px; }

    .quiz-meta { display: flex; justify-content: space-between; align-items: center; font-size: 12px; color: var(--muted); }
    .quiz-timer { font-family: 'JetBrains Mono', monospace; font-weight: 700; color: #f43f5e; background: rgba(244,63,94,0.12); padding: 3px 9px; border-radius: 99px; }
    .quiz-q { font-family: 'Plus Jakarta Sans', sans-serif; font-size: 15px; font-weight: 700; line-height: 1.5; margin: 6px 0; }
    .quiz-opts { display: flex; flex-direction: column; gap: 8px; }
    .quiz-opt { text-align: left; padding: 10px 12px; font-size: 13px; font-weight: 500; border-radius: 9px; background: var(--surface); border: 1.5px solid var(--border); width: 100%; }
    .quiz-opt.correct { background: rgba(34,197,94,0.18); border-color: #22c55e; color: #4ade80; }
    body.paper-mode .quiz-opt.correct { color: #15803d; }
    .quiz-opt.wrong { background: rgba(239,68,68,0.16); border-color: #ef4444; color: #f87171; }
    .quiz-exp { display: none; font-size: 12.5px; padding: 10px 12px; border-radius: 9px; background: rgba(99,102,241,0.12); border: 1px solid rgba(99,102,241,0.35); line-height: 1.5; }

    @page {
      size: A4;
      margin: 14mm 14mm 19mm 14mm;
      @top-left { content: none; }
      @top-center { content: none; }
      @top-right { content: none; }
      @bottom-left { content: none; }
      @bottom-center {
        content: "Page " counter(page) " of " counter(pages);
        font-family: 'Plus Jakarta Sans', 'Segoe UI', sans-serif;
        font-size: 9pt;
        font-weight: 600;
        color: #64748b;
      }
      @bottom-right { content: none; }
    }
    @media print {
      * { -webkit-print-color-adjust: exact !important; print-color-adjust: exact !important; animation: none !important; transition: none !important; }
      body {
        background: #ffffff !important; color: #0f172a !important; height: auto !important; overflow: visible !important;
        --bg: #ffffff; --text: #0f172a; --muted: #475569; --border: #cbd5e1; --strong: #1d4ed8;
        --cloud-bg: linear-gradient(135deg, #f5f3ff 0%, #eef2ff 100%); --cloud-border: #6d28d9; --cloud-text: #1e1b4b;
        --key-bg: linear-gradient(135deg, #f0fdfa 0%, #ecfeff 100%); --key-border: #0f766e; --key-text: #134e4a;
        --trap-bg: linear-gradient(135deg, #fff1f2 0%, #fff7ed 100%); --trap-border: #c2410c; --trap-text: #7c2d12;
        --sticky-bg: linear-gradient(135deg, #fefce8 0%, #fef9c3 100%); --sticky-border: #ca8a04; --sticky-text: #422006;
        --table-head: #e2e8f0; --table-bg: #ffffff;
        --hl-bg: #fef08a; --hl-text: #0f172a;
        --t0-bd: #4338ca; --t0-bg: #e0e7ff; --t0-fg: #1e1b4b;
        --t1-bd: #0f766e; --t1-bg: #ccfbf1; --t1-fg: #134e4a;
        --t2-bd: #be123c; --t2-bg: #ffe4e6; --t2-fg: #881337;
        --t3-bd: #b45309; --t3-bg: #fef3c7; --t3-fg: #78350f;
        --t4-bd: #7e22ce; --t4-bg: #f3e8ff; --t4-fg: #581c87;
        --subj-fg: #be123c; --subj-bg: #fff1f2; --subj-bd: #fb7185;
        --chap-fg: #0f172a;
      }
      #authOverlay, header, .statusbar, .resume-banner, #logDrawer, #hoverRail, #librarySidebar, .study-bar, footer, .modal-bg, .screen-signature, #toastBox { display: none !important; }
      .workspace, .main-col { display: block !important; overflow: visible !important; height: auto !important; }
      main { overflow: visible !important; padding: 0 0 18px 0 !important; max-width: 100% !important; position: relative; z-index: 2; outline: none !important; }
      .doc-header { border-bottom: 2.5px solid #e11d48 !important; margin-bottom: 18px !important; }
      .doc-subject-row { text-align: center !important; margin-bottom: 20px !important; }
      .doc-subject { opacity: 1 !important; color: #be123c !important; background: #fff1f2 !important; border-color: #fb7185 !important; }
      .doc-chapter { text-align: left !important; color: #0f172a !important; font-size: 23px !important; opacity: 1 !important; }
      main h2, main h3 { page-break-after: avoid; opacity: 1 !important; }
      .thought-wrap, .shape-key, .shape-trap, .shape-sticky, .mermaid-card, .flip-card, table { page-break-inside: avoid; }
      .thought-cloud, .mermaid-card { box-shadow: none !important; }
      .shape-sticky::after { background: linear-gradient(135deg, #ca8a04 50%, #ffffff 50%) !important; }
      .flip-card { background: #f8fafc !important; margin-left: 0 !important; }
      .flip-hint { display: none !important; }
      .flip-a { display: block !important; color: #0f172a !important; }

      #printWatermark { display: flex !important; position: fixed; inset: 0; align-items: center; justify-content: center; flex-direction: column; gap: 10px; pointer-events: none; z-index: 0; opacity: 0.05; transform: rotate(-24deg); }
      #printWatermark img { width: 170px; height: 170px; }
      #printWatermark span { font-family: 'Plus Jakarta Sans', 'Segoe UI', sans-serif; font-size: 38px; font-weight: 800; letter-spacing: 3px; color: #0f172a; }

      #printFooter { display: flex !important; position: fixed; bottom: 0; right: 0; align-items: center; gap: 5px; font-family: 'Plus Jakarta Sans', 'Segoe UI', sans-serif; font-size: 9.5px; font-weight: 600; font-style: italic; color: #64748b; z-index: 5; background: rgba(255,255,255,0.9); padding: 2px 5px; border-radius: 4px; }
      #printFooter img { width: 13px; height: 13px; }
    }
  </style>
</head>
<body>
  <!-- ================= BIG-TECH LOGIN OVERLAY ================= -->
  <div id="authOverlay">
    <div class="aurora-bg">
      <div class="orb orb-1"></div>
      <div class="orb orb-2"></div>
      <div class="orb orb-3"></div>
    </div>

    <div class="auth-shell">
      <section class="auth-showcase">
        <div class="hero-brand">
          <img src="/assets/logo.svg" alt="LectureBrain" />
          <span>LECTURE<b>BRAIN</b></span>
        </div>
        <div class="hero-pill"><i></i> Live AI Study Studio &middot; Built for Long Lectures</div>
        <h1 class="hero-title">Turn live lectures into visual, exam-ready notes.</h1>
        <p class="hero-sub">Watches your slides, listens to Hinglish &amp; English speech, draws flowcharts, flags exam traps, and builds timed quizzes while you focus on understanding.</p>

        <div class="preview-stack">
          <div class="mini-card">
            <span class="mini-tag" style="background:rgba(99,102,241,0.22); color:#c7d2fe;">LIVE MAP</span>
            <span>Auto-drawn vector flowcharts &amp; crisp LaTeX equations</span>
          </div>
          <div class="mini-card">
            <span class="mini-tag" style="background:rgba(20,184,166,0.22); color:#5eead4;">CLOUD SYNC</span>
            <span>Private encrypted account sync across devices</span>
          </div>
          <div class="mini-card">
            <span class="mini-tag" style="background:rgba(139,92,246,0.25); color:#e9d5ff;">AI BRAIN</span>
            <span>Intuition clouds, yellow highlights &amp; 1-click PDF export</span>
          </div>
        </div>
      </section>

      <section class="auth-card">
        <div class="auth-card-head">
          <h2 id="authHeading">Welcome back</h2>
          <span class="cloud-pill" id="authCloudPill" onclick="openCloudSetup()" title="Configure Supabase OAuth & Cloud DB">Cloud Setup</span>
        </div>

        <div class="auth-tabs">
          <button class="auth-tab active" id="tabLogin" onclick="setAuthTab('login')">Sign In</button>
          <button class="auth-tab" id="tabRegister" onclick="setAuthTab('register')">Create Account</button>
        </div>

        <div class="oauth-grid">
          <button class="oauth-btn google-btn" onclick="startOAuth('google')">
            <svg viewBox="0 0 24 24"><path fill="#EA4335" d="M12 10.2v3.9h5.5c-.2 1.3-1.5 3.8-5.5 3.8-3.3 0-6-2.7-6-6s2.7-6 6-6c1.9 0 3.1.8 3.9 1.5l2.7-2.6C16.9 3.2 14.7 2.2 12 2.2 6.6 2.2 2.2 6.6 2.2 12S6.6 21.8 12 21.8c6.9 0 9.6-4.8 9.6-7.3 0-.5-.1-.9-.1-1.3H12z"/></svg>
            Continue with Google
          </button>
          <div class="oauth-row-2">
            <button class="oauth-btn" onclick="startOAuth('github')">
              <svg viewBox="0 0 24 24" fill="currentColor"><path d="M12 .5C5.65.5.5 5.65.5 12c0 5.08 3.29 9.39 7.86 10.91.58.11.79-.25.79-.56v-2.02c-3.2.7-3.87-1.36-3.87-1.36-.52-1.33-1.28-1.68-1.28-1.68-1.05-.72.08-.7.08-.7 1.16.08 1.77 1.19 1.77 1.19 1.03 1.77 2.7 1.26 3.36.96.1-.75.4-1.26.73-1.55-2.55-.29-5.23-1.28-5.23-5.68 0-1.25.45-2.28 1.18-3.08-.12-.29-.51-1.46.11-3.05 0 0 .97-.31 3.17 1.18a11 11 0 0 1 5.77 0c2.2-1.49 3.17-1.18 3.17-1.18.62 1.59.23 2.76.11 3.05.74.8 1.18 1.83 1.18 3.08 0 4.41-2.69 5.39-5.25 5.67.41.36.78 1.06.78 2.14v3.17c0 .31.21.68.8.56A11.52 11.52 0 0 0 23.5 12C23.5 5.65 18.35.5 12 .5z"/></svg>
              GitHub
            </button>
            <button class="oauth-btn" onclick="startOAuth('microsoft')">
              <svg viewBox="0 0 24 24"><rect x="2" y="2" width="9.5" height="9.5" fill="#F25022"/><rect x="12.5" y="2" width="9.5" height="9.5" fill="#7FBA00"/><rect x="2" y="12.5" width="9.5" height="9.5" fill="#00A4EF"/><rect x="12.5" y="12.5" width="9.5" height="9.5" fill="#FFB900"/></svg>
              Microsoft
            </button>
          </div>
        </div>

        <div class="auth-divider">or continue with email</div>

        <form class="auth-form" onsubmit="submitEmailAuth(event)">
          <input class="auth-input" id="authName" placeholder="Full Name (e.g. Utkarsh)" style="display:none;" />
          <input class="auth-input" id="authEmail" type="email" placeholder="Email address" required />
          <input class="auth-input" id="authPassword" type="password" placeholder="Password (min 6 characters)" required />
          <div class="auth-error" id="authError"></div>
          <div class="auth-ok" id="authOk"></div>
          <button class="auth-submit" id="authSubmitBtn" type="submit">Sign In to LectureBrain</button>
        </form>

        <div class="auth-footer">
          <span>Protected with PBKDF2 &amp; RLS</span>
          <button class="text-link" onclick="continueAsGuest()">Continue Offline &rarr;</button>
        </div>
      </section>
    </div>
  </div>

  <!-- ================= PRINT WATERMARK & FOOTER ================= -->
  <div id="printWatermark">
    <img src="/assets/logo.svg" alt="" />
    <span>LECTUREBRAIN</span>
  </div>
  <div id="printFooter">
    <img src="/assets/logo.svg" alt="" />
    <span>Live generated by LectureBrain</span>
  </div>
  <div id="toastBox"></div>

  <!-- ================= MAIN APP WORKSPACE ================= -->
  <header>
    <div class="top-row">
      <div class="left-group">
        <button class="lib-trigger" id="libBtn" onclick="toggleLibraryPin()" onmouseenter="openLibraryHover()" onmouseleave="scheduleLibraryClose()" title="Hover to peek Library, click to pin open">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><line x1="3" y1="6" x2="21" y2="6"/><line x1="3" y1="12" x2="17" y2="12"/><line x1="3" y1="18" x2="21" y2="18"/></svg>
          Library
        </button>
        <div class="brand">
          <img src="/assets/logo.svg" alt="LB" />
          <div>LECTURE<span>BRAIN</span></div>
        </div>
      </div>
      <div class="controls">
        <button onclick="pickVideoArea()" id="cropBtn" title="Draw exact box over your video player">Crop Video</button>
        <button onclick="togglePaperMode()" id="themeBtn" title="Switch Dark / Paper theme">Paper</button>
        <button onclick="toggleLogs()" title="Show live speed &amp; error logs">Log</button>
        <button onclick="exportPdf()" title="Save branded PDF">Export PDF</button>
        <button onclick="downloadMd()" title="Save Markdown">.md</button>
        <button onclick="openSettings()" title="Settings">Settings</button>
        <div class="profile-wrap">
          <div class="profile-chip" onclick="toggleProfileMenu()" title="Account &amp; Cloud Sync">
            <div class="profile-avatar" id="profAvatar">U</div>
            <span id="profName" style="font-size:11.5px; font-weight:700;">Account</span>
          </div>
          <div class="profile-menu" id="profileMenu">
            <div class="pm-info">
              <div class="pm-name" id="pmName">Student</div>
              <div class="pm-email" id="pmEmail">Offline Mode</div>
              <div class="pm-sync" id="pmSync">Local storage</div>
            </div>
            <button onclick="syncNow()">Sync Notes Now</button>
            <button onclick="openCloudSetup()">Cloud &amp; OAuth Setup</button>
            <button onclick="signOut()" style="color:#fda4af;">Sign Out</button>
          </div>
        </div>
      </div>
    </div>
    <div class="controls">
      <input id="subject" placeholder="Subject (e.g. Physics)" value="" style="flex:1; min-width:105px" />
      <input id="chapter" placeholder="Chapter Name" value="" style="flex:1.4; min-width:125px" />
      <button class="primary" id="startStopBtn" onclick="toggleStartStop()">Start</button>
      <button id="pauseBtn" onclick="togglePause()" style="display:none">Pause</button>
      <button onclick="forceTick()" title="Write a note right now">Capture Now</button>
    </div>
  </header>

  <div class="resume-banner" id="resumeBanner">
    <span id="resumeText">Continuing saved chapter...</span>
    <button onclick="clearResume()">Cancel Resume</button>
  </div>

  <div class="statusbar">
    <div>
      <span class="dot" id="liveDot"></span><span id="statusText">Ready</span>
      <span class="badge" id="styleBadge">Smart Concise</span>
      <span class="badge" id="cloudBadge">GEMINI</span>
      <span class="badge" id="areaBadge">LEFT HALF</span>
    </div>
    <div>
      <span id="statsText">Notes: 0</span> &nbsp;|&nbsp;
      <label><input type="checkbox" id="autoScroll" checked /> Auto-scroll</label>
    </div>
  </div>

  <div id="logDrawer">Waiting for activity...</div>

  <div class="workspace">
    <div id="hoverRail" onmouseenter="openLibraryHover()" onclick="toggleLibraryPin()" title="Hover or click for Past Lectures"></div>

    <aside id="librarySidebar" onmouseenter="cancelLibraryClose()" onmouseleave="scheduleLibraryClose()">
      <div class="lib-head">
        <span>Past Lectures</span>
        <div style="display:flex; gap:4px;">
          <button onclick="backToLive()" style="padding:2px 7px; font-size:10.5px;">Live</button>
          <button id="pinBtn" onclick="toggleLibraryPin()" style="padding:2px 7px; font-size:10.5px;">Pin</button>
        </div>
      </div>
      <input id="libSearch" placeholder="Search chapters or topics..." oninput="loadLibrary()" />
      <div class="lib-list" id="libList"></div>
    </aside>

    <div class="main-col">
      <div class="study-bar">
        <div class="controls">
          <button onclick="handleHighlightClick()" id="hlBtn" title="Select text to highlight, or click to toggle Highlighter Pen">Highlight</button>
          <button onclick="toggleDirectEdit()" id="editBtn" title="Click anywhere in notes to edit text directly">Edit</button>
          <button class="soft-violet" onclick="startQuiz()" id="quizBtn" title="Take a timed 5-question MCQ quiz">Quiz</button>
          <button class="soft-teal" onclick="exportAnki()" title="Download Anki CSV flashcards">Anki</button>
          <button class="soft-violet" onclick="runWrapUp()" id="wrapBtn" title="Append Revision Sheet + Top 5 Exam Questions">Wrap-Up</button>
        </div>
        <span id="viewingPill" style="font-size:11px; color:#a78bfa; font-weight:600;"></span>
      </div>

      <main id="notesContainer" onmouseup="onNotesMouseUp()" ondblclick="onNotesDoubleClick()"></main>
    </div>
  </div>

  <footer>
    <div id="askAnswer"></div>
    <div class="ask-row">
      <input id="askInput" placeholder="Ask AI Brain a doubt about this lecture..." onkeydown="if(event.key==='Enter') askBrain()" />
      <button class="primary" onclick="askBrain()">Ask</button>
    </div>
  </footer>

  <!-- Cloud & OAuth Setup Modal (Supabase Free Tier - 50k MAU) -->
  <div class="modal-bg" id="cloudModal">
    <div class="modal">
      <h3>Connect Cloud Auth &amp; Database</h3>
      <span class="hint">Paste your free <b>Supabase Project URL</b> and <b>Anon Public Key</b> once to activate live Google, GitHub, and Microsoft OAuth + encrypted cloud backup for up to 50,000 monthly active users.</span>
      <div class="field">
        <label>Supabase Project URL</label>
        <input id="sbUrl" placeholder="https://yourproject.supabase.co" />
      </div>
      <div class="field">
        <label>Supabase Anon Public Key</label>
        <input id="sbKey" type="password" placeholder="eyJhbGciOi..." />
      </div>
      <span class="hint">Redirect URL to whitelist in Supabase Auth: <code>http://127.0.0.1:8765/auth/callback</code></span>
      <div class="modal-actions">
        <button onclick="closeCloudSetup()">Cancel</button>
        <button class="primary" onclick="saveCloudSetup()">Save &amp; Activate Cloud</button>
      </div>
    </div>
  </div>

  <!-- Clean Custom Confirm Dialog -->
  <div class="modal-bg" id="confirmModal">
    <div class="modal" style="max-width:360px;">
      <h3 id="confirmTitle">Confirm</h3>
      <div id="confirmMsg" style="font-size:13px; color:var(--muted); line-height:1.5;"></div>
      <div class="modal-actions">
        <button onclick="closeConfirm(false)">Cancel</button>
        <button class="primary" onclick="closeConfirm(true)">Delete</button>
      </div>
    </div>
  </div>

  <!-- Interactive Timed Quiz Modal -->
  <div class="modal-bg" id="quizModal">
    <div class="modal wide">
      <div class="quiz-meta">
        <h3 style="margin:0;">Chapter Speed Quiz</h3>
        <span class="quiz-timer" id="quizTimer">03:00</span>
      </div>
      <div id="quizBody"></div>
      <div class="modal-actions">
        <button onclick="closeQuiz()">Close</button>
        <button class="primary" id="quizNextBtn" onclick="nextQuizQ()" style="display:none;">Next Question &rarr;</button>
      </div>
    </div>
  </div>

  <!-- Settings Modal -->
  <div class="modal-bg" id="settingsModal">
    <div class="modal">
      <h3>LectureBrain Settings</h3>

      <div class="section-lbl">Notes &amp; Visual Style</div>
      <div class="field">
        <label>Note Style</label>
        <select id="cfgStyle">
          <option value="smart_concise">Smart Concise (Balanced Exam Notes + Mascot Clouds)</option>
          <option value="detailed">Detailed Notes + Full AI Brain</option>
          <option value="short_revision">Short Revision Cheat-Sheet</option>
          <option value="flip_cards">Interactive Flip Cards (Q&amp;A)</option>
        </select>
      </div>
      <label class="check-row"><input type="checkbox" id="cfgDiagrams" checked /> Auto-draw Flowcharts &amp; Concept Diagrams (Mermaid)</label>
      <label class="check-row"><input type="checkbox" id="cfgScreenshots" /> Embed raw video screenshots in notes (Off = cleaner)</label>

      <div class="section-lbl">Multi-Model AI Brain Hub</div>
      <div class="field">
        <label>Engine Mode</label>
        <select id="cfgProvider">
          <option value="hybrid">Hybrid (Cloud Primary -&gt; Local Ollama Backup)</option>
          <option value="cloud">Cloud Only</option>
          <option value="ollama">Local Ollama Offline Only</option>
        </select>
      </div>
      <div class="field">
        <label>Cloud AI Provider</label>
        <select id="cfgCloudProvider" onchange="onCloudProviderChange()">
          <option value="gemini">Google Gemini (Free Vision - Default)</option>
          <option value="groq">Groq (Free Ultra-Fast Vision)</option>
          <option value="deepseek">DeepSeek (Smart Reasoner + Auto Vision Bridge)</option>
          <option value="kimi">Kimi / Moonshot AI (+ Auto Vision Bridge)</option>
          <option value="openrouter">OpenRouter (Free Multi-Model Router)</option>
          <option value="huggingface">Hugging Face Inference Router</option>
        </select>
      </div>
      <div class="field">
        <label id="cfgKeyLabel">API Key</label>
        <input id="cfgActiveKey" type="password" placeholder="Paste API key for selected provider" oninput="syncActiveKey()" />
        <span class="hint" id="cfgKeyHint"></span>
      </div>
      <div class="field">
        <label>Model ID (Editable)</label>
        <input id="cfgActiveModel" placeholder="Model name" oninput="syncActiveModel()" />
      </div>

      <div class="section-lbl">Audio &amp; Capture</div>
      <div class="field">
        <label>Speech-to-Text Engine</label>
        <select id="cfgSpeech">
          <option value="local_whisper">Local Whisper CPU (Free, 100% Offline)</option>
          <option value="groq_whisper">Groq Whisper-large-v3-turbo (&lt;1s Hinglish - needs Groq Key)</option>
        </select>
      </div>
      <div class="field">
        <label>Note Interval</label>
        <select id="cfgTick">
          <option value="30">Every 30 seconds</option>
          <option value="45">Every 45 seconds (Recommended)</option>
          <option value="60">Every 60 seconds</option>
        </select>
      </div>
      <div class="field">
        <label>Screen Area to Watch</label>
        <select id="cfgRegion">
          <option value="left_half">Left Half (Split-Screen)</option>
          <option value="custom">Custom Cropped Video Box</option>
          <option value="full">Full Screen</option>
          <option value="right_half">Right Half</option>
        </select>
      </div>
      <div class="field">
        <label>Obsidian Vault Folder (Optional auto-sync)</label>
        <input id="cfgObsidian" placeholder="e.g. C:/Users/You/Documents/MyVault" />
      </div>
      <div class="field" id="cfgHwInfo" style="color:#6ee7b7"></div>

      <div class="modal-actions">
        <button onclick="closeSettings()">Cancel</button>
        <button class="primary" onclick="saveSettings()">Save</button>
      </div>
    </div>
  </div>

  <script>
    const FENCE = String.fromCharCode(96).repeat(3);
    const STYLE_LABELS = { smart_concise: "Smart Concise", detailed: "Detailed + AI Brain", short_revision: "Short Revision", flip_cards: "Flip Cards" };
    const PROVIDER_HINTS = {
      gemini: "Get free key at aistudio.google.com",
      groq: "Get free key at console.groq.com (also unlocks <1s Groq Whisper)",
      deepseek: "Get key at platform.deepseek.com (auto-reads slides via Vision Bridge)",
      kimi: "Get key at platform.moonshot.ai (auto-reads slides via Vision Bridge)",
      openrouter: "Get free key at openrouter.ai/keys (use openrouter/free or any model ID)",
      huggingface: "Get free token at huggingface.co/settings/tokens",
    };

    const MASCOT_OWL = `<svg class="mascot mascot-owl" viewBox="0 0 36 36" fill="none"><circle cx="18" cy="19" r="13" fill="#7c3aed"/><path d="M9 11 L13 15 L8 16 Z" fill="#a78bfa"/><path d="M27 11 L23 15 L28 16 Z" fill="#a78bfa"/><circle cx="13.5" cy="18" r="3.6" fill="#fff"/><circle cx="22.5" cy="18" r="3.6" fill="#fff"/><circle class="eye" cx="14" cy="18" r="1.7" fill="#1e1b4b"/><circle class="eye" cx="22" cy="18" r="1.7" fill="#1e1b4b"/><path d="M16 22 L18 24.8 L20 22 Z" fill="#fbbf24"/><path d="M18 2 L19.4 5.5 L23 7 L19.4 8.5 L18 12 L16.6 8.5 L13 7 L16.6 5.5 Z" fill="#f43f5e"/></svg>`;
    const MASCOT_ATOM = `<svg class="mascot mascot-atom" viewBox="0 0 36 36" fill="none"><g class="ring"><ellipse cx="18" cy="18" rx="14" ry="6" stroke="#2dd4bf" stroke-width="2" transform="rotate(30 18 18)"/><ellipse cx="18" cy="18" rx="14" ry="6" stroke="#38bdf8" stroke-width="2" transform="rotate(-30 18 18)"/><ellipse cx="18" cy="18" rx="14" ry="6" stroke="#5eead4" stroke-width="1.8" transform="rotate(90 18 18)"/></g><circle cx="18" cy="18" r="4.5" fill="#14b8a6"/><circle cx="18" cy="18" r="2" fill="#ecfeff"/></svg>`;
    const MASCOT_TRAP = `<svg class="mascot mascot-trap" viewBox="0 0 36 36" fill="none"><path d="M18 4 L33 30 H3 Z" fill="#f97316" stroke="#fbbf24" stroke-width="2" stroke-linejoin="round"/><circle cx="15" cy="20" r="1.6" fill="#fff"/><circle cx="21" cy="20" r="1.6" fill="#fff"/><path d="M14.5 25.5 Q18 23 21.5 25.5" stroke="#fff" stroke-width="2" stroke-linecap="round"/><rect x="17" y="10.5" width="2" height="5.5" rx="1" fill="#fff"/></svg>`;
    const MASCOT_STAR = `<svg class="mascot mascot-star" viewBox="0 0 36 36" fill="none"><path d="M18 3 L22.2 12.2 L32 13.4 L24.8 20.2 L26.7 30 L18 25.1 L9.3 30 L11.2 20.2 L4 13.4 L13.8 12.2 Z" fill="#facc15" stroke="#eab308" stroke-width="1.8" stroke-linejoin="round"/><circle cx="15" cy="17.5" r="1.5" fill="#422006"/><circle cx="21" cy="17.5" r="1.5" fill="#422006"/><path d="M15.5 21.2 Q18 23.2 20.5 21.2" stroke="#422006" stroke-width="1.6" stroke-linecap="round"/></svg>`;

    let authTab = "login";
    let authState = { authenticated: false, user: null, cloud_configured: false };

    let lastMarkdown = "";
    let isRunning = false;
    let isPaused = false;
    let failCount = 0;
    let mermaidCounter = 0;
    let mermaidReady = false;
    let viewingSessionId = "";
    let resumeSessionId = "";
    let activeLiveSessionId = "";
    let draftKeys = {};
    let draftModels = {};

    let isEditMode = false;
    let isHighlightMode = false;
    let libPinned = false;
    let libCloseTimer = null;
    let toastTimer = null;
    let confirmResolve = null;

    let quizQuestions = [];
    let quizIdx = 0;
    let quizScore = 0;
    let quizSeconds = 180;
    let quizInterval = null;

    /* ================= AUTH & CLOUD SYNC ================= */
    function setAuthTab(tab) {
      authTab = tab;
      document.getElementById("tabLogin").classList.toggle("active", tab === "login");
      document.getElementById("tabRegister").classList.toggle("active", tab === "register");
      document.getElementById("authName").style.display = tab === "register" ? "block" : "none";
      document.getElementById("authHeading").textContent = tab === "register" ? "Create your account" : "Welcome back";
      document.getElementById("authSubmitBtn").textContent = tab === "register" ? "Create Free Account" : "Sign In to LectureBrain";
      hideAuthMessages();
    }

    function hideAuthMessages() {
      document.getElementById("authError").style.display = "none";
      document.getElementById("authOk").style.display = "none";
    }
    function showAuthError(msg) {
      const el = document.getElementById("authError");
      el.textContent = msg;
      el.style.display = "block";
    }
    function showAuthOk(msg) {
      const el = document.getElementById("authOk");
      el.textContent = msg;
      el.style.display = "block";
    }

    async function refreshAuth() {
      const st = await (await fetch("/api/auth/me")).json();
      authState = st;
      const pill = document.getElementById("authCloudPill");
      pill.textContent = st.cloud_configured ? "Cloud Ready" : "Cloud Setup";
      pill.classList.toggle("ready", Boolean(st.cloud_configured));

      const overlay = document.getElementById("authOverlay");
      if (st.authenticated && st.user) {
        overlay.classList.add("hidden");
        const u = st.user;
        document.getElementById("profName").textContent = (u.name || "User").split(" ")[0];
        document.getElementById("pmName").textContent = u.name || "Student";
        document.getElementById("pmEmail").textContent = u.email || "Offline Mode";
        document.getElementById("pmSync").textContent = st.sync_status || (u.mode === "cloud" ? "Cloud Sync Active" : "Local Storage");
        const av = document.getElementById("profAvatar");
        if (u.avatar_url) {
          av.innerHTML = `<img src="${u.avatar_url}" style="width:100%;height:100%;border-radius:50%;object-fit:cover;" />`;
        } else {
          av.textContent = (u.name || "U").charAt(0).toUpperCase();
        }
      } else {
        overlay.classList.remove("hidden");
      }
    }

    async function startOAuth(provider) {
      hideAuthMessages();
      const res = await (await fetch("/api/auth/oauth-url?provider=" + encodeURIComponent(provider))).json();
      if (res.ok && res.url) {
        window.location.href = res.url;
      } else if (res.needs_setup) {
        openCloudSetup();
        showToast("Connect Supabase URL & Anon Key once to enable " + provider.toUpperCase() + " login.", "info", 3800);
      } else {
        showAuthError(res.error || "Could not start OAuth sign-in.");
      }
    }

    async function submitEmailAuth(ev) {
      ev.preventDefault();
      hideAuthMessages();
      const btn = document.getElementById("authSubmitBtn");
      const old = btn.textContent;
      btn.disabled = true;
      btn.textContent = "Please wait...";
      try {
        const email = document.getElementById("authEmail").value.trim();
        const password = document.getElementById("authPassword").value;
        const name = document.getElementById("authName").value.trim();
        const endpoint = authTab === "register" ? "/api/auth/register" : "/api/auth/login";
        const body = authTab === "register" ? { name, email, password } : { email, password };
        const res = await api(endpoint, body);
        if (!res.ok) {
          showAuthError(res.error || "Authentication failed.");
          return;
        }
        if (res.confirm_email) {
          showAuthOk(res.message);
          setAuthTab("login");
          return;
        }
        await refreshAuth();
        showToast("Welcome to LectureBrain, " + (res.user?.name || "Student") + "!", "ok");
      } finally {
        btn.disabled = false;
        btn.textContent = old;
      }
    }

    async function continueAsGuest() {
      await api("/api/auth/guest");
      await refreshAuth();
      showToast("Running in Offline Local Mode.", "info");
    }

    function toggleProfileMenu() {
      document.getElementById("profileMenu").classList.toggle("open");
    }
    document.addEventListener("click", (e) => {
      if (!e.target.closest(".profile-wrap")) {
        document.getElementById("profileMenu").classList.remove("open");
      }
    });

    function openCloudSetup() {
      document.getElementById("profileMenu").classList.remove("open");
      document.getElementById("sbUrl").value = authState.supabase_url || "";
      document.getElementById("sbKey").value = "";
      document.getElementById("cloudModal").style.display = "flex";
    }
    function closeCloudSetup() { document.getElementById("cloudModal").style.display = "none"; }

    async function saveCloudSetup() {
      const url = document.getElementById("sbUrl").value.trim();
      const key = document.getElementById("sbKey").value.trim();
      if (!url || !key) {
        showToast("Enter both your Supabase Project URL and Anon Key.", "warn");
        return;
      }
      const res = await api("/api/auth/cloud-config", { supabase_url: url, supabase_anon_key: key });
      if (res.ok) {
        closeCloudSetup();
        await refreshAuth();
        showToast("Cloud OAuth & Database connected! You can now sign in with Google, GitHub, or Microsoft.", "ok", 3600);
      }
    }

    async function syncNow() {
      document.getElementById("profileMenu").classList.remove("open");
      showToast("Syncing chapters with cloud...", "info", 1800);
      const res = await api("/api/auth/sync");
      if (res.ok) {
        document.getElementById("pmSync").textContent = res.sync_status;
        showToast(`Synced! Uploaded ${res.pushed}, downloaded ${res.pulled} chapters.`, "ok", 3000);
        if (libPinned) loadLibrary();
      } else {
        showToast(res.message || "Cloud sync unavailable.", "warn", 3200);
      }
    }

    async function signOut() {
      document.getElementById("profileMenu").classList.remove("open");
      await api("/api/auth/logout");
      await refreshAuth();
      showToast("Signed out cleanly.", "info");
    }

    /* ================= CORE STUDIO LOGIC ================= */
    function initMermaid() {
      if (!mermaidReady && window.mermaid) {
        mermaid.initialize({
          startOnLoad: false, theme: "base", securityLevel: "loose",
          flowchart: { htmlLabels: false, curve: "basis", padding: 20, nodeSpacing: 38, rankSpacing: 44, useMaxWidth: true },
          themeVariables: {
            fontFamily: "Segoe UI, Arial, sans-serif", fontSize: "13px",
            primaryColor: "#ede9fe", primaryTextColor: "#1e1b4b", primaryBorderColor: "#6d28d9",
            lineColor: "#6366f1", secondaryColor: "#ccfbf1", tertiaryColor: "#ffe4e6", edgeLabelBackground: "#ffffff"
          }
        });
        mermaidReady = true;
      }
    }

    function showToast(msg, type = "info", duration = 2800) {
      const box = document.getElementById("toastBox");
      box.textContent = msg;
      box.className = "show" + (type === "warn" ? " warn" : type === "ok" ? " ok" : "");
      clearTimeout(toastTimer);
      toastTimer = setTimeout(() => { box.className = ""; }, duration);
    }

    function customConfirm(title, message) {
      return new Promise((resolve) => {
        confirmResolve = resolve;
        document.getElementById("confirmTitle").textContent = title;
        document.getElementById("confirmMsg").textContent = message;
        document.getElementById("confirmModal").style.display = "flex";
      });
    }
    function closeConfirm(val) {
      document.getElementById("confirmModal").style.display = "none";
      if (confirmResolve) { confirmResolve(val); confirmResolve = null; }
    }

    function currentTargetSession() { return viewingSessionId || activeLiveSessionId || ""; }
    function togglePaperMode() {
      const isPaper = document.body.classList.toggle("paper-mode");
      document.getElementById("themeBtn").textContent = isPaper ? "Dark" : "Paper";
    }

    function openLibraryHover() {
      clearTimeout(libCloseTimer);
      if (libPinned) return;
      const sb = document.getElementById("librarySidebar");
      if (!sb.classList.contains("hover-open")) { sb.classList.add("hover-open"); loadLibrary(); }
    }
    function cancelLibraryClose() { clearTimeout(libCloseTimer); }
    function scheduleLibraryClose() {
      if (libPinned) return;
      clearTimeout(libCloseTimer);
      libCloseTimer = setTimeout(() => { document.getElementById("librarySidebar").classList.remove("hover-open"); }, 240);
    }
    function toggleLibraryPin() {
      libPinned = !libPinned;
      const sb = document.getElementById("librarySidebar");
      sb.classList.toggle("pinned", libPinned);
      sb.classList.remove("hover-open");
      document.getElementById("libBtn").classList.toggle("pinned", libPinned);
      document.getElementById("pinBtn").textContent = libPinned ? "Unpin" : "Pin";
      if (libPinned) loadLibrary();
    }

    function sanitizeAndProtectMath(md) {
      let clean = md
        .replace(/^>\s*Generated live by LectureBrain.*$/gim, "")
        .replace(/^(#{2,3}\s+)\[\d{1,2}:\d{2}(?::\d{2})?\]\s*/gm, "$1")
        .replace(/^(#{2,3}\s+)(?:Clean Concise Topic Title|Short Specific Topic Heading)\s*:?\s*/gim, "$1")
        .replace(/`(\$\$[^`]+\$\$)`/g, "$1")
        .replace(/`(\$[^`\n]+\$)`/g, "$1")
        .replace(/\\\$([^$\n]+?)\\\$/g, "$$$1$$");

      const mathStore = [];
      clean = clean.replace(/\$\$([\s\S]+?)\$\$/g, (m) => { mathStore.push(m); return `@@LBMATH${mathStore.length - 1}@@`; });
      clean = clean.replace(/(?<!\\)\$([^$\n]+?)\$/g, (m) => { mathStore.push(m); return `@@LBMATH${mathStore.length - 1}@@`; });
      return { clean, mathStore };
    }
    function restoreMath(html, mathStore) { return html.replace(/@@LBMATH(\d+)@@/g, (_, idx) => mathStore[Number(idx)] || ""); }

    function stripLabel(html) {
      return html
        .replace(/\[!(BRAIN|KEY|FORMULA|TRAP|NOTE|TIP)\]/gi, "")
        .replace(/<strong>\s*(AI Brain[^<]*|Formula\s*\/\s*Key Fact|Key Formula\s*\/\s*Law|Must Remember|Exam Trap|Quick Tip|Note)\s*:?\s*<\/strong>\s*/i, "")
        .trim();
    }

    function upgradeDocumentHeader(el) {
      const h1 = el.querySelector("h1");
      if (!h1) return;
      const raw = h1.textContent.trim();
      if (/^Welcome to LectureBrain$/i.test(raw)) return;
      const parts = raw.split(/\s*(?:\||(?:\u00e2\u20ac[\u201c\u201d\u0094]?)|\u2014|\u2013|\s-\s)\s*/);
      let subj = "", chap = raw;
      if (parts.length >= 2 && parts[0].trim() && parts[1].trim()) {
        subj = parts[0].trim();
        chap = parts.slice(1).join(" ").trim();
      }
      const hdr = document.createElement("div");
      hdr.className = "doc-header";
      hdr.innerHTML = (subj ? `<div class="doc-subject-row"><div class="doc-subject">${subj}</div></div>` : "") + `<div class="doc-chapter">${chap}</div>`;
      h1.replaceWith(hdr);
    }

    function upgradeShapes(el) {
      el.querySelectorAll("blockquote").forEach((bq) => {
        const html = bq.innerHTML;
        if (/\[!BRAIN\]/i.test(html)) {
          const wrap = document.createElement("div");
          wrap.className = "thought-wrap"; wrap.dataset.callout = "BRAIN";
          wrap.innerHTML = `<div class="thought-cloud"><span contenteditable="false">${MASCOT_OWL}</span><div class="callout-body">${stripLabel(html)}</div></div><div class="thought-bubbles" contenteditable="false"><span class="b1"></span><span class="b2"></span></div>`;
          bq.replaceWith(wrap);
        } else if (/\[!(KEY|FORMULA)\]/i.test(html)) {
          const box = document.createElement("div");
          box.className = "shape-key"; box.dataset.callout = "KEY";
          box.innerHTML = `<span contenteditable="false">${MASCOT_ATOM}</span><div class="callout-body">${stripLabel(html)}</div>`;
          bq.replaceWith(box);
        } else if (/\[!TRAP\]/i.test(html)) {
          const box = document.createElement("div");
          box.className = "shape-trap"; box.dataset.callout = "TRAP";
          box.innerHTML = `<span contenteditable="false">${MASCOT_TRAP}</span><div class="callout-body">${stripLabel(html)}</div>`;
          bq.replaceWith(box);
        } else if (/\[!(NOTE|TIP)\]/i.test(html)) {
          const box = document.createElement("div");
          box.className = "shape-sticky"; box.dataset.callout = "NOTE";
          box.innerHTML = `<span contenteditable="false">${MASCOT_STAR}</span><div class="callout-body">${stripLabel(html)}</div>`;
          bq.replaceWith(box);
        }
      });
    }

    function upgradeHeadings(el) {
      let idx = 0;
      el.querySelectorAll("h3").forEach((h3) => {
        const cleanText = h3.textContent
          .replace(/^\[\d{1,2}:\d{2}(?::\d{2})?\]\s*/, "")
          .replace(/^(?:Clean Concise Topic Title|Short Specific Topic Heading)\s*:?\s*/i, "")
          .trim();
        h3.className = "t-" + (idx % 5);
        idx++;
        h3.innerHTML = `<span class="topic-dot" contenteditable="false"></span><span class="topic-lbl">${cleanText}</span>`;
      });
    }

    async function renderMd(el, md, addSignature = false) {
      initMermaid();
      const { clean, mathStore } = sanitizeAndProtectMath(md);
      const parsed = window.marked ? marked.parse(clean) : clean.replace(/\n/g, "<br>");
      el.innerHTML = restoreMath(parsed, mathStore);

      upgradeDocumentHeader(el);
      upgradeShapes(el);
      upgradeHeadings(el);

      el.querySelectorAll("mark.lb-hl").forEach((mk) => {
        mk.title = "Click to remove highlight";
        mk.onclick = async (ev) => {
          if (isEditMode) return;
          ev.stopPropagation();
          mk.replaceWith(document.createTextNode(mk.textContent));
          await persistDomAsMarkdown("Highlight removed");
        };
      });

      el.querySelectorAll("li").forEach((li) => {
        const html = li.innerHTML;
        if (html.includes("<strong>Q:</strong>") && html.includes("<strong>A:</strong>")) {
          const parts = html.split("<strong>A:</strong>");
          const qHtml = parts[0].replace("<strong>Q:</strong>", "").trim();
          const aHtml = parts.slice(1).join("<strong>A:</strong>").trim();
          li.className = "flip-card";
          li.innerHTML = `<div class="flip-q">Q: ${qHtml}</div><div class="flip-hint" contenteditable="false">Click card to reveal answer</div><div class="flip-a"><strong>Answer:</strong> ${aHtml}</div>`;
          li.onclick = () => { if (!isEditMode) li.classList.toggle("revealed"); };
        }
      });

      if (window.mermaid) {
        const blocks = el.querySelectorAll("pre > code.language-mermaid");
        for (const codeEl of blocks) {
          const pre = codeEl.parentElement;
          const graphDef = codeEl.textContent.trim();
          const id = "lb_m_" + (++mermaidCounter);
          try {
            const { svg } = await mermaid.render(id, graphDef);
            const box = document.createElement("div");
            box.className = "mermaid-card";
            box.setAttribute("contenteditable", "false");
            box.dataset.mermaid = graphDef;
            box.innerHTML = svg;
            pre.replaceWith(box);
          } catch (err) {
            const bad = document.getElementById("d" + id);
            if (bad) bad.remove();
          }
        }
      }

      if (window.renderMathInElement) {
        renderMathInElement(el, {
          delimiters: [{ left: "$$", right: "$$", display: true }, { left: "$", right: "$", display: false }],
          ignoredTags: ["script", "noscript", "style", "textarea", "pre", "code", "svg"],
        });
        el.querySelectorAll(".katex, .katex-display").forEach((k) => k.setAttribute("contenteditable", "false"));
      }

      if (addSignature) {
        const sig = document.createElement("div");
        sig.className = "screen-signature";
        sig.setAttribute("contenteditable", "false");
        sig.textContent = "Live generated by LectureBrain";
        el.appendChild(sig);
      }
    }

    function inlineToMd(node) {
      if (node.nodeType === 3) return node.textContent;
      if (node.nodeType !== 1) return "";
      const tag = node.tagName.toLowerCase();
      if (node.classList.contains("topic-dot") || node.classList.contains("flip-hint") || tag === "svg") return "";
      if (node.classList.contains("katex-display")) {
        const ann = node.querySelector('annotation[encoding="application/x-tex"]');
        return ann ? `$$${ann.textContent.trim()}$$` : node.textContent;
      }
      if (node.classList.contains("katex")) {
        const ann = node.querySelector('annotation[encoding="application/x-tex"]');
        return ann ? `$${ann.textContent.trim()}$` : node.textContent;
      }
      const inner = Array.from(node.childNodes).map(inlineToMd).join("");
      if (tag === "strong" || tag === "b") return inner.trim() ? `**${inner}**` : "";
      if (tag === "em" || tag === "i") return inner.trim() ? `*${inner}*` : "";
      if (tag === "code") return String.fromCharCode(96) + inner + String.fromCharCode(96);
      if (tag === "br") return "\n";
      if (tag === "mark") return `<mark class="lb-hl">${inner}</mark>`;
      return inner;
    }

    function domToMarkdown(container) {
      const blocks = [];
      for (const node of container.children) {
        if (node.classList.contains("screen-signature")) continue;
        if (node.classList.contains("doc-header")) {
          const s = (node.querySelector(".doc-subject")?.textContent || "").trim();
          const c = (node.querySelector(".doc-chapter")?.textContent || "").trim();
          blocks.push(s ? `# ${s} | ${c}` : `# ${c}`);
          continue;
        }
        if (node.classList.contains("mermaid-card")) {
          const code = node.dataset.mermaid || "";
          if (code) blocks.push(FENCE + "mermaid\n" + code + "\n" + FENCE);
          continue;
        }
        if (node.dataset && node.dataset.callout) {
          const body = node.querySelector(".callout-body");
          const lines = (body ? Array.from(body.childNodes).map(blockOrInline).join("\n") : "").trim().split("\n");
          const tag = node.dataset.callout;
          if (lines.length) {
            lines[0] = `> [!${tag}] ${lines[0]}`;
            for (let i = 1; i < lines.length; i++) lines[i] = `> ${lines[i]}`;
            blocks.push(lines.join("\n"));
          }
          continue;
        }
        const out = blockOrInline(node).trim();
        if (out) blocks.push(out);
      }
      return blocks.join("\n\n") + "\n";
    }

    function blockOrInline(node) {
      if (node.nodeType === 3) return node.textContent;
      if (node.nodeType !== 1) return "";
      const tag = node.tagName.toLowerCase();
      if (tag === "h1") return `# ${inlineToMd(node).trim()}`;
      if (tag === "h2") return `## ${inlineToMd(node).trim()}`;
      if (tag === "h3") return `### ${inlineToMd(node).trim()}`;
      if (tag === "h4") return `#### ${inlineToMd(node).trim()}`;
      if (tag === "hr") return "---";
      if (tag === "p") return inlineToMd(node).trim();
      if (tag === "ul" || tag === "ol") {
        const ordered = tag === "ol";
        return Array.from(node.children).map((li, i) => {
          if (li.classList.contains("flip-card")) {
            const q = inlineToMd(li.querySelector(".flip-q")).replace(/^Q:\s*/i, "").trim();
            const a = inlineToMd(li.querySelector(".flip-a")).replace(/^\*\*Answer:\*\*\s*/i, "").replace(/^Answer:\s*/i, "").trim();
            return `- **Q:** ${q}\n  **A:** ${a}`;
          }
          return (ordered ? `${i + 1}. ` : "- ") + inlineToMd(li).trim();
        }).join("\n");
      }
      if (tag === "table") {
        const rows = Array.from(node.querySelectorAll("tr")).map((tr) => Array.from(tr.children).map((td) => inlineToMd(td).replace(/\|/g, "\\|").trim()));
        if (!rows.length) return "";
        const lines = [`| ${rows[0].join(" | ")} |`, `| ${rows[0].map(() => "---").join(" | ")} |`];
        for (let i = 1; i < rows.length; i++) lines.push(`| ${rows[i].join(" | ")} |`);
        return lines.join("\n");
      }
      if (tag === "img") return `![Board](${node.getAttribute("src") || ""})`;
      return inlineToMd(node).trim();
    }

    async function persistDomAsMarkdown(toastMsg = "Changes saved") {
      const sid = currentTargetSession();
      if (!sid) { showToast("Start or open a saved chapter first to save edits.", "warn"); return false; }
      const el = document.getElementById("notesContainer");
      const newMd = domToMarkdown(el);
      const res = await api("/api/notes/save", { session_id: sid, markdown: newMd });
      if (res.ok) { lastMarkdown = newMd; if (toastMsg) showToast(toastMsg, "ok", 1800); return true; }
      showToast(res.message || "Could not save changes.", "warn");
      return false;
    }

    async function toggleDirectEdit() {
      const el = document.getElementById("notesContainer");
      const btn = document.getElementById("editBtn");
      if (!isEditMode) {
        if (!currentTargetSession()) { showToast("Start or open a lecture from Library first to edit.", "warn"); return; }
        if (isHighlightMode) setHighlightMode(false);
        isEditMode = true;
        el.setAttribute("contenteditable", "true");
        el.classList.add("editing-on");
        btn.classList.add("edit-active");
        btn.textContent = "Save & Done";
        showToast("Click anywhere in your notes to edit directly — click 'Save & Done' when finished.", "info", 3400);
      } else {
        isEditMode = false;
        el.removeAttribute("contenteditable");
        el.classList.remove("editing-on");
        btn.classList.remove("edit-active");
        btn.textContent = "Edit";
        await persistDomAsMarkdown("Notes saved!");
        await renderMd(el, lastMarkdown, true);
      }
    }
    function onNotesDoubleClick() { if (!isEditMode && !isHighlightMode && currentTargetSession()) toggleDirectEdit(); }

    function setHighlightMode(on) {
      isHighlightMode = on;
      document.getElementById("hlBtn").classList.toggle("hl-active", on);
      document.getElementById("notesContainer").classList.toggle("hl-cursor", on);
    }

    async function applyHighlightToSelection() {
      const sel = window.getSelection();
      if (!sel || sel.isCollapsed || !sel.toString().trim()) return false;
      const container = document.getElementById("notesContainer");
      const range = sel.getRangeAt(0);
      if (!container.contains(range.commonAncestorContainer)) return false;
      const mark = document.createElement("mark");
      mark.className = "lb-hl";
      try { range.surroundContents(mark); } catch (e) { mark.appendChild(range.extractContents()); range.insertNode(mark); }
      sel.removeAllRanges();
      await persistDomAsMarkdown("Highlighted! Click yellow text anytime to remove.");
      await renderMd(container, lastMarkdown, true);
      return true;
    }

    async function handleHighlightClick() {
      if (!currentTargetSession()) { showToast("Open or record a lecture first to highlight notes.", "warn"); return; }
      if (isEditMode) await toggleDirectEdit();
      if (await applyHighlightToSelection()) return;
      setHighlightMode(!isHighlightMode);
      showToast(isHighlightMode ? "Highlighter ON — drag across any text to highlight it." : "Highlighter OFF", isHighlightMode ? "ok" : "info", 2800);
    }
    async function onNotesMouseUp() { if (isHighlightMode && !isEditMode) await applyHighlightToSelection(); }

    async function api(path, body = null, method = "POST") {
      const opts = body ? { method, headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) } : { method };
      return (await fetch(path, opts)).json();
    }

    async function loadLibrary() {
      const q = document.getElementById("libSearch").value || "";
      const res = await (await fetch("/api/sessions?q=" + encodeURIComponent(q))).json();
      const list = document.getElementById("libList");
      list.innerHTML = "";
      if (!res.sessions || !res.sessions.length) {
        list.innerHTML = `<div style="font-size:12px; color:var(--muted); padding:8px;">No saved chapters yet.</div>`;
        return;
      }
      res.sessions.forEach((s) => {
        const card = document.createElement("div");
        card.className = "lib-item" + (viewingSessionId === s.id ? " selected" : "");
        card.innerHTML = `<div class="lib-title">${s.title}</div><div class="lib-meta"><span>${s.blocks} topics</span><span>${s.updated}</span></div><div class="lib-actions"><button class="soft-teal">Resume</button><button style="color:#f87171;">Delete</button></div>`;
        const btns = card.querySelectorAll("button");
        btns[0].onclick = (ev) => { ev.stopPropagation(); prepareResume(s.id, s.subject, s.chapter, s.title); };
        btns[1].onclick = (ev) => { ev.stopPropagation(); deleteSession(s.id); };
        card.onclick = () => openPastSession(s.id, s.title, s.subject, s.chapter);
        list.appendChild(card);
      });
    }

    async function openPastSession(id, title, subj, chap) {
      if (isEditMode) await toggleDirectEdit();
      viewingSessionId = id;
      const res = await (await fetch("/api/sessions/" + encodeURIComponent(id))).json();
      if (res.ok) {
        lastMarkdown = res.markdown;
        document.getElementById("viewingPill").textContent = "Viewing: " + title;
        if (subj) document.getElementById("subject").value = subj;
        if (chap) document.getElementById("chapter").value = chap;
        await renderMd(document.getElementById("notesContainer"), res.markdown, true);
        loadLibrary();
      }
    }

    function backToLive() { viewingSessionId = ""; lastMarkdown = ""; document.getElementById("viewingPill").textContent = ""; poll(); loadLibrary(); }
    function prepareResume(id, subj, chap, title) {
      resumeSessionId = id; viewingSessionId = id;
      document.getElementById("subject").value = subj || "";
      document.getElementById("chapter").value = chap || title || "";
      document.getElementById("resumeText").textContent = `Continuing "${title}" - click Start to append new notes`;
      document.getElementById("resumeBanner").style.display = "flex";
      openPastSession(id, title, subj, chap);
    }
    function clearResume() { resumeSessionId = ""; document.getElementById("resumeBanner").style.display = "none"; }

    async function deleteSession(id) {
      if (!(await customConfirm("Delete Saved Chapter", "This chapter and its notes will be removed permanently."))) return;
      const res = await api("/api/sessions/" + encodeURIComponent(id), null, "DELETE");
      if (!res.ok && res.error) showToast(res.error, "warn"); else showToast("Chapter deleted.", "ok");
      if (viewingSessionId === id) backToLive();
      loadLibrary();
    }

    async function pickVideoArea() {
      const btn = document.getElementById("cropBtn");
      const old = btn.textContent;
      btn.textContent = "Drag on screen..."; btn.disabled = true;
      try {
        const res = await api("/api/pick-region");
        if (res.ok) {
          document.getElementById("areaBadge").textContent = `CROP ${res.bbox.width}x${res.bbox.height}`;
          showToast(`Video area locked (${res.bbox.width}x${res.bbox.height})`, "ok");
        } else if (res.message && res.message !== "Selection cancelled.") showToast(res.message, "warn");
      } finally { btn.textContent = old; btn.disabled = false; }
    }

    async function startQuiz() {
      const btn = document.getElementById("quizBtn");
      const old = btn.textContent;
      btn.disabled = true; btn.textContent = "Building...";
      try {
        const res = await api("/api/quiz", { session_id: currentTargetSession() });
        if (!res.ok) { showToast(res.message || "Could not build quiz.", "warn"); return; }
        quizQuestions = res.questions; quizIdx = 0; quizScore = 0; quizSeconds = quizQuestions.length * 40;
        document.getElementById("quizModal").style.display = "flex";
        startQuizTimer(); renderQuizQuestion();
      } finally { btn.disabled = false; btn.textContent = old; }
    }
    function startQuizTimer() {
      clearInterval(quizInterval);
      const tick = () => {
        document.getElementById("quizTimer").textContent = `${String(Math.floor(quizSeconds / 60)).padStart(2, "0")}:${String(quizSeconds % 60).padStart(2, "0")}`;
        if (quizSeconds <= 0) { clearInterval(quizInterval); showQuizResult(); }
        quizSeconds--;
      };
      tick(); quizInterval = setInterval(tick, 1000);
    }
    function renderQuizQuestion() {
      const q = quizQuestions[quizIdx];
      document.getElementById("quizNextBtn").style.display = "none";
      const body = document.getElementById("quizBody");
      body.innerHTML = `<div class="hint">Question ${quizIdx + 1} of ${quizQuestions.length} &nbsp;|&nbsp; Score: ${quizScore}</div><div class="quiz-q">${q.q}</div><div class="quiz-opts" id="quizOpts"></div><div class="quiz-exp" id="quizExp"></div>`;
      const optsEl = document.getElementById("quizOpts");
      (q.options || []).forEach((opt, i) => {
        const b = document.createElement("button");
        b.className = "quiz-opt"; b.textContent = `${String.fromCharCode(65 + i)}. ${opt}`;
        b.onclick = () => selectQuizOpt(i, q.answer_index, q.explanation || "");
        optsEl.appendChild(b);
      });
      if (window.renderMathInElement) renderMathInElement(body, { delimiters: [{ left: "$$", right: "$$", display: true }, { left: "$", right: "$", display: false }] });
    }
    function selectQuizOpt(chosen, correct, explanation) {
      document.querySelectorAll("#quizOpts .quiz-opt").forEach((b, i) => { b.disabled = true; if (i === correct) b.classList.add("correct"); else if (i === chosen) b.classList.add("wrong"); });
      if (chosen === correct) quizScore++;
      const exp = document.getElementById("quizExp");
      exp.style.display = "block"; exp.innerHTML = `<strong>${chosen === correct ? "Correct!" : "Review:"}</strong> ${explanation}`;
      if (window.renderMathInElement) renderMathInElement(exp, { delimiters: [{ left: "$$", right: "$$", display: true }, { left: "$", right: "$", display: false }] });
      const nextBtn = document.getElementById("quizNextBtn");
      nextBtn.style.display = "inline-flex";
      nextBtn.textContent = quizIdx + 1 < quizQuestions.length ? "Next Question ->" : "See Final Score";
    }
    function nextQuizQ() { quizIdx++; if (quizIdx < quizQuestions.length) renderQuizQuestion(); else showQuizResult(); }
    function showQuizResult() {
      clearInterval(quizInterval); document.getElementById("quizNextBtn").style.display = "none";
      const pct = Math.round((quizScore / Math.max(1, quizQuestions.length)) * 100);
      document.getElementById("quizBody").innerHTML = `<div style="text-align:center; padding:18px 8px;"><div style="font-size:34px; font-weight:800; color:#8b5cf6;">${quizScore} / ${quizQuestions.length} (${pct}%)</div><p style="color:var(--muted); margin-top:8px;">${pct >= 80 ? "Strong chapter grip! You are exam-ready." : "Good run! Highlight the tricky bullets and try once more."}</p></div>`;
    }
    function closeQuiz() { clearInterval(quizInterval); document.getElementById("quizModal").style.display = "none"; }

    function exportAnki() { window.location = "/api/export-anki?session_id=" + encodeURIComponent(currentTargetSession()); }
    function downloadMd() { window.location = "/api/download?session_id=" + encodeURIComponent(currentTargetSession()); }
    async function exportPdf() {
      if (isEditMode) await toggleDirectEdit();
      const s = (document.querySelector(".doc-subject")?.textContent || document.getElementById("subject").value || "").trim();
      const c = (document.querySelector(".doc-chapter")?.textContent || document.getElementById("chapter").value || "").trim();
      const oldTitle = document.title;
      document.title = [s, c].filter(Boolean).join(" - ") || "Lecture Notes";
      window.print();
      setTimeout(() => { document.title = oldTitle; }, 1000);
    }
    async function runWrapUp() {
      const btn = document.getElementById("wrapBtn");
      const old = btn.textContent; btn.disabled = true; btn.textContent = "Writing...";
      try {
        const res = await api("/api/wrapup", { session_id: currentTargetSession() });
        if (!res.ok && res.message) showToast(res.message, "warn");
        else if (res.markdown) {
          lastMarkdown = res.markdown;
          await renderMd(document.getElementById("notesContainer"), res.markdown, true);
          showToast("Chapter Revision Sheet & Top 5 Questions added!", "ok");
        }
      } finally { btn.disabled = false; btn.textContent = old; }
    }

    function toggleLogs() {
      const d = document.getElementById("logDrawer");
      d.style.display = d.style.display === "block" ? "none" : "block";
      d.scrollTop = d.scrollHeight;
    }

    async function toggleStartStop() {
      if (isRunning) { await api("/api/stop"); if (libPinned) loadLibrary(); }
      else {
        if (isEditMode) await toggleDirectEdit();
        const resId = resumeSessionId; viewingSessionId = "";
        document.getElementById("viewingPill").textContent = "";
        await api("/api/start", { subject: document.getElementById("subject").value, chapter: document.getElementById("chapter").value, resume_session_id: resId });
        clearResume();
      }
      poll();
    }
    async function togglePause() { await api(isPaused ? "/api/resume" : "/api/pause"); poll(); }
    async function forceTick() { await api("/api/force-tick"); showToast("Capturing current window...", "info", 1600); }

    function onCloudProviderChange() {
      const p = document.getElementById("cfgCloudProvider").value;
      document.getElementById("cfgKeyLabel").textContent = `${p.toUpperCase()} API Key`;
      document.getElementById("cfgActiveKey").value = draftKeys[p] || "";
      document.getElementById("cfgActiveModel").value = draftModels[p] || "";
      document.getElementById("cfgKeyHint").textContent = PROVIDER_HINTS[p] || "";
    }
    function syncActiveKey() { draftKeys[document.getElementById("cfgCloudProvider").value] = document.getElementById("cfgActiveKey").value; }
    function syncActiveModel() { draftModels[document.getElementById("cfgCloudProvider").value] = document.getElementById("cfgActiveModel").value; }

    async function openSettings() {
      const s = await (await fetch("/api/settings")).json();
      draftKeys = Object.assign({}, s.api_keys || {}); draftModels = Object.assign({}, s.cloud_models || {});
      document.getElementById("cfgStyle").value = s.note_style || "smart_concise";
      document.getElementById("cfgDiagrams").checked = s.include_diagrams !== false;
      document.getElementById("cfgScreenshots").checked = Boolean(s.include_screenshots);
      document.getElementById("cfgProvider").value = s.provider === "gemini" ? "cloud" : (s.provider || "hybrid");
      document.getElementById("cfgCloudProvider").value = s.cloud_provider || "gemini";
      document.getElementById("cfgSpeech").value = s.speech_engine || "local_whisper";
      document.getElementById("cfgTick").value = String(s.tick_seconds || 45);
      document.getElementById("cfgRegion").value = s.capture_region || "left_half";
      document.getElementById("cfgObsidian").value = s.obsidian_vault_folder || "";
      document.getElementById("cfgHwInfo").textContent = `Offline Local GPU Backup: Ollama (${s.ollama_model})`;
      onCloudProviderChange();
      document.getElementById("settingsModal").style.display = "flex";
    }
    function closeSettings() { document.getElementById("settingsModal").style.display = "none"; }
    async function saveSettings() {
      syncActiveKey(); syncActiveModel();
      await api("/api/settings", {
        provider: document.getElementById("cfgProvider").value,
        cloud_provider: document.getElementById("cfgCloudProvider").value,
        api_keys: draftKeys, cloud_models: draftModels,
        speech_engine: document.getElementById("cfgSpeech").value,
        note_style: document.getElementById("cfgStyle").value,
        include_diagrams: document.getElementById("cfgDiagrams").checked,
        include_screenshots: document.getElementById("cfgScreenshots").checked,
        tick_seconds: parseInt(document.getElementById("cfgTick").value),
        capture_region: document.getElementById("cfgRegion").value,
        obsidian_vault_folder: document.getElementById("cfgObsidian").value,
      });
      closeSettings(); showToast("Settings saved!", "ok", 1800); poll();
    }

    async function askBrain() {
      const inp = document.getElementById("askInput");
      const q = inp.value.trim(); if (!q) return;
      const box = document.getElementById("askAnswer");
      box.style.display = "block"; box.innerHTML = "<em>Thinking...</em>";
      const res = await api("/api/ask", { question: q, session_id: currentTargetSession() });
      await renderMd(box, res.answer || "No answer.", false);
      inp.value = "";
    }

    async function poll() {
      try {
        const st = await (await fetch("/api/status")).json();
        failCount = 0; isRunning = st.running; isPaused = st.paused;
        activeLiveSessionId = st.active_session_id || "";
        document.getElementById("startStopBtn").textContent = isRunning ? "Stop" : "Start";
        document.getElementById("pauseBtn").style.display = isRunning ? "inline-flex" : "none";
        document.getElementById("pauseBtn").textContent = isPaused ? "Resume" : "Pause";
        document.getElementById("statusText").textContent = st.status_text;
        document.getElementById("styleBadge").textContent = STYLE_LABELS[st.note_style] || "Smart Concise";
        document.getElementById("cloudBadge").textContent = (st.cloud_provider || "gemini").toUpperCase();
        document.getElementById("areaBadge").textContent = (st.capture_region || "left_half").replace("_", " ").toUpperCase();
        document.getElementById("statsText").textContent = `Notes: ${st.total_notes} | Skipped: ${st.skipped_count}`;
        document.getElementById("liveDot").className = isRunning && !isPaused ? "dot live" : "dot";
        if (st.sync_status) document.getElementById("pmSync").textContent = st.sync_status;

        if (st.logs && st.logs.length) {
          const d = document.getElementById("logDrawer");
          d.textContent = st.logs.join("\n");
          if (d.style.display === "block") d.scrollTop = d.scrollHeight;
        }

        if (!viewingSessionId && !isEditMode) {
          const md = await (await fetch("/api/notes")).text();
          if (md !== lastMarkdown) {
            lastMarkdown = md;
            const el = document.getElementById("notesContainer");
            await renderMd(el, md, st.total_notes > 0);
            if (document.getElementById("autoScroll").checked) el.scrollTop = el.scrollHeight;
          }
        }
      } catch (e) {
        failCount++;
        if (failCount >= 2) {
          document.getElementById("liveDot").className = "dot err";
          document.getElementById("statusText").textContent = "Engine disconnected - close & reopen LectureBrain";
        }
      }
    }

    window.addEventListener("DOMContentLoaded", async () => {
      await refreshAuth();
      poll();
      setInterval(poll, 2000);
    });
  </script>
</body>
</html>
'@
[System.IO.File]::WriteAllText("$root\ui\index.html", $htmlCode, $utf8)

# 6. audit_test.py (Automated Pre-Flight Audit: Syntax, Dependencies, BOM, HTML Hygiene, Unit Tests & Live HTTP Endpoints)
$auditCode = @'
import json
import py_compile
import sqlite3
import sys
import tempfile
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT))

passed = 0
failed = 0


def check(name: str, fn):
    global passed, failed
    try:
        detail = fn()
        print(f"  [PASS] {name}" + (f" -> {detail}" if detail else ""))
        passed += 1
    except Exception as exc:
        print(f"  [FAIL] {name} -> {exc}")
        failed += 1


print("\n=== LECTUREBRAIN PRE-FLIGHT AUDIT ===")

def c_req():
    txt = (ROOT / "requirements.txt").read_text(encoding="utf-8")
    assert "av>=14.0.0,<19.0.0" in txt, "av<19 pin missing in requirements.txt"
    return "av<19 pinned permanently"

def c_libs():
    import av, faster_whisper, pyaudiowpatch, mss, PIL, fastapi, uvicorn
    major = int(av.__version__.split(".")[0])
    assert major < 19, f"av version {av.__version__} breaks faster-whisper"
    return f"av {av.__version__}, all core audio/vision/web libs OK"

def c_compile():
    files = list(ROOT.glob("*.py")) + list(ROOT.glob("*.pyw"))
    for f in files:
        py_compile.compile(str(f), doraise=True)
    return f"{len(files)} Python modules compiled with zero syntax errors"

def c_json():
    for fname in ("config.json", "auth_config.json"):
        raw = (ROOT / fname).read_bytes()
        assert not raw.startswith(b"\xef\xbb\xbf"), f"{fname} has UTF-8 BOM"
        json.loads(raw.decode("utf-8"))
    return "config.json & auth_config.json valid clean UTF-8"

def c_vendor():
    vdir = ROOT / "ui" / "vendor"
    needed = ("marked.min.js", "katex.min.js", "auto-render.min.js", "mermaid.min.js")
    found = [n for n in needed if (vdir / n).exists() and (vdir / n).stat().st_size > 1000]
    assert len(found) == len(needed), f"Missing cached JS: {set(needed) - set(found)}"
    return "4/4 local JS libs cached for instant offline boot"

def c_html():
    html = (ROOT / "ui" / "index.html").read_text(encoding="utf-8")
    assert "\u00e2\u20ac" not in html, "Found UTF-8 mojibake in index.html"
    assert "alert(" not in html, "Found raw browser alert() in index.html"
    assert "authOverlay" in html and "Continue with Google" in html, "Login UI missing"
    return "Clean ASCII HTML, zero browser alerts, login UI verified"

def c_auth_unit():
    from auth import AuthManager
    with tempfile.TemporaryDirectory() as td:
        am = AuthManager(Path(td))
        r1 = am.register("Test Student", "test@lecturebrain.app", "secret123")
        assert r1.get("ok"), f"Register failed: {r1}"
        am.logout()
        r2 = am.login("test@lecturebrain.app", "secret123")
        assert r2.get("ok") and r2["user"]["name"] == "Test Student", f"Login failed: {r2}"
        r3 = am.login("test@lecturebrain.app", "wrongpw")
        assert not r3.get("ok"), "Wrong password should fail"
    return "PBKDF2 register, login, wrong-password block & logout OK"

def c_memory_unit():
    from memory import LectureMemory
    with tempfile.TemporaryDirectory() as td:
        m = LectureMemory(Path(td) / "s1", "Physics", "Light")
        m.add_note("00:00:30", "angle i equals angle r", "### Laws of Reflection\n- $i = r$")
        md = m.read_markdown()
        assert "# Physics | Light" in md and "Generated live by" not in md, "Header format issue"
        rag = m.retrieve_relevant("angle reflection")
        assert "Laws of Reflection" in rag, "RAG search failed"
    return "Clean header, SQLite notes & RAG search OK"

def c_app_boot():
    t0 = time.time()
    import app as lb_app
    dt = time.time() - t0
    assert lb_app.app is not None
    return f"FastAPI + Worker + Auth imported in {dt:.2f}s"

check("1. requirements.txt lock", c_req)
check("2. Audio/Vision/Web packages", c_libs)
check("3. Python syntax (all modules)", c_compile)
check("4. Clean UTF-8 JSON configs", c_json)
check("5. Local JS vendor cache", c_vendor)
check("6. HTML & UI hygiene", c_html)
check("7. Auth security unit tests", c_auth_unit)
check("8. Memory & RAG unit tests", c_memory_unit)
check("9. Fast backend import speed", c_app_boot)

if "--http" in sys.argv:
    def c_http():
        endpoints = ["/", "/auth/callback", "/api/status", "/api/auth/me", "/api/sessions", "/api/settings"]
        for ep in endpoints:
            with urllib.request.urlopen(f"http://127.0.0.1:8765{ep}", timeout=4) as resp:
                assert resp.status == 200, f"{ep} returned {resp.status}"
        return f"{len(endpoints)}/{len(endpoints)} live endpoints returned 200 OK"
    check("10. Live HTTP server smoke test", c_http)

print(f"\nAUDIT SUMMARY: {passed} PASSED, {failed} FAILED\n")
sys.exit(0 if failed == 0 else 1)
'@
[System.IO.File]::WriteAllText("$root\audit_test.py", $auditCode, $utf8)

# 7. Run Pre-Flight Audit (Checks 1-9), then Launch App, then Run Live HTTP Check (Check 10)
& "$root\.venv\Scripts\python.exe" "$root\audit_test.py"
if ($LASTEXITCODE -eq 0) {
    Start-Process -FilePath "$root\.venv\Scripts\pythonw.exe" -ArgumentList "`"$root\desktop_app.pyw`"" -WorkingDirectory $root
    $t0 = Get-Date
    while (((Get-Date) - $t0).TotalSeconds -lt 8) {
        try { $tcp = New-Object System.Net.Sockets.TcpClient("127.0.0.1", 8765); $tcp.Close(); break } catch { Start-Sleep -Milliseconds 150 }
    }
    & "$root\.venv\Scripts\python.exe" "$root\audit_test.py" --http
}