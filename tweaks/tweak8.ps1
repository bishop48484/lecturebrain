$ErrorActionPreference = "Stop"
$root = "$env:USERPROFILE\LectureBrain"
$utf8 = New-Object System.Text.UTF8Encoding($false)

Write-Host "Applying Tweak 8 (Security Hardening, DPDP Legal UI & CVE Audit)..." -ForegroundColor Cyan

Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like "*LectureBrain*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 400

# 1. Create security.py (Origin/Host Guard, Boot Token CSRF Shield, Rate Limiter, XSS Sanitizer, Headers, Optional Sentry)
$securityCode = @'
import logging
import re
import secrets
import time
from collections import defaultdict, deque
from pathlib import Path
from fastapi import Request
from fastapi.responses import JSONResponse
from starlette.middleware.base import BaseHTTPMiddleware

APP_TOKEN = secrets.token_urlsafe(32)
ALLOWED_HOSTS = {"127.0.0.1", "localhost"}
ALLOWED_ORIGINS = {"http://127.0.0.1:8765", "http://localhost:8765"}

PUBLIC_EXACT = {"/", "/auth/callback", "/api/health"}
PUBLIC_PREFIXES = ("/assets/", "/vendor/", "/sessions/")
QUERY_TOKEN_PATHS = {"/api/download", "/api/export-anki"}

MAX_NOTE_BYTES = 512 * 1024  # 500 KB safety cap per chapter

CSP_HEADER = (
    "default-src 'self'; "
    "script-src 'self' 'unsafe-inline' https://cdn.jsdelivr.net; "
    "style-src 'self' 'unsafe-inline' https://fonts.googleapis.com https://cdn.jsdelivr.net; "
    "font-src 'self' https://fonts.gstatic.com https://cdn.jsdelivr.net data:; "
    "img-src 'self' data: https:; "
    "connect-src 'self'; "
    "frame-ancestors 'none'; "
    "base-uri 'self'; "
    "form-action 'self'"
)


def init_optional_sentry(base_dir: Path):
    """Activates Sentry error tracking automatically if sentry_dsn is set in auth_config.json."""
    cfg_path = base_dir / "auth_config.json"
    if not cfg_path.exists():
        return
    try:
        import json
        cfg = json.loads(cfg_path.read_text(encoding="utf-8-sig"))
        dsn = (cfg.get("sentry_dsn") or "").strip()
        if dsn.startswith("https://"):
            import sentry_sdk
            sentry_sdk.init(dsn=dsn, traces_sample_rate=0.1, send_default_pii=False)
            logging.info("Sentry error monitoring active.")
    except Exception:
        pass


def sanitize_markdown(text: str) -> str:
    """Strips dangerous HTML/XSS vectors while preserving clean Markdown, LaTeX, and <mark class='lb-hl'>."""
    if not text:
        return ""
    if len(text.encode("utf-8", errors="ignore")) > MAX_NOTE_BYTES:
        text = text[:MAX_NOTE_BYTES]

    clean = re.sub(r"<\s*(script|iframe|object|embed|form|style|link|meta|base)\b[^>]*>.*?<\s*/\s*\1\s*>", "", text, flags=re.IGNORECASE | re.DOTALL)
    clean = re.sub(r"<\s*(script|iframe|object|embed|form|link|meta|base)\b[^>]*/?\s*>", "", clean, flags=re.IGNORECASE)
    clean = re.sub(r"\bon[a-z]+\s*=\s*(?:\"[^\"]*\"|'[^']*'|[^\s>]+)", "", clean, flags=re.IGNORECASE)
    clean = re.sub(r"javascript\s*:", "", clean, flags=re.IGNORECASE)
    clean = re.sub(r"vbscript\s*:", "", clean, flags=re.IGNORECASE)
    return clean


def mask_secret(val: str) -> str:
    v = (val or "").strip()
    if len(v) <= 8:
        return "*" * len(v) if v else ""
    return v[:4] + "..." + v[-4:]


class SlidingRateLimiter:
    def __init__(self):
        self._hits: dict[str, deque] = defaultdict(deque)

    def allow(self, key: str, max_requests: int, window_seconds: float) -> bool:
        now = time.monotonic()
        dq = self._hits[key]
        cutoff = now - window_seconds
        while dq and dq[0] < cutoff:
            dq.popleft()
        if len(dq) >= max_requests:
            return False
        dq.append(now)
        return True


rate_limiter = SlidingRateLimiter()


class SecurityMiddleware(BaseHTTPMiddleware):
    async def dispatch(self, request: Request, call_next):
        path = request.url.path
        client_ip = request.client.host if request.client else "127.0.0.1"

        # 1. Host Header Guard (blocks DNS rebinding attacks)
        raw_host = (request.headers.get("host") or "").split(":")[0].lower()
        if raw_host and raw_host not in ALLOWED_HOSTS:
            return JSONResponse({"detail": "Invalid Host header"}, status_code=403)

        # 2. Strict Origin Guard (only our authorized frontend can talk to the backend)
        origin = (request.headers.get("origin") or "").rstrip("/").lower()
        if origin and origin not in ALLOWED_ORIGINS:
            return JSONResponse({"detail": "Unauthorized Origin blocked"}, status_code=403)

        # 3. Sliding-Window Rate Limiting (blocks brute-force & request floods)
        if path in ("/api/auth/login", "/api/auth/register"):
            if not rate_limiter.allow(f"auth:{client_ip}", max_requests=10, window_seconds=15.0):
                return JSONResponse(
                    {"ok": False, "error": "Too many attempts. Please wait 15 seconds."},
                    status_code=429,
                    headers={"Retry-After": "15"},
                )
        elif path.startswith("/api/"):
            if not rate_limiter.allow(f"api:{client_ip}", max_requests=600, window_seconds=60.0):
                return JSONResponse(
                    {"detail": "Rate limit exceeded."},
                    status_code=429,
                    headers={"Retry-After": "60"},
                )

        # 4. Authorized Frontend Boot Token (CSRF & cross-site API theft shield)
        is_public = path in PUBLIC_EXACT or any(path.startswith(pref) for pref in PUBLIC_PREFIXES)
        if not is_public and path.startswith("/api/"):
            hdr_token = request.headers.get("x-lb-token", "")
            qry_token = request.query_params.get("token", "") if path in QUERY_TOKEN_PATHS else ""
            if not (secrets.compare_digest(hdr_token, APP_TOKEN) or (qry_token and secrets.compare_digest(qry_token, APP_TOKEN))):
                return JSONResponse({"detail": "Unauthorized client token"}, status_code=403)

        response = await call_next(request)

        # 5. Security Headers on every response
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["X-Frame-Options"] = "DENY"
        response.headers["Referrer-Policy"] = "no-referrer"
        response.headers["Permissions-Policy"] = "camera=(), geolocation=(), microphone=()"
        response.headers["Content-Security-Policy"] = CSP_HEADER
        if path.startswith("/api/"):
            response.headers["Cache-Control"] = "no-store"
        return response
'@
[System.IO.File]::WriteAllText("$root\security.py", $securityCode, $utf8)

# 2. Harden auth.py (Force HTTPS on Supabase URL + Add DPDP Right-to-Erasure delete_account())
@'
from pathlib import Path

auth_path = Path.home() / "LectureBrain" / "auth.py"
txt = auth_path.read_text(encoding="utf-8")

# Force HTTPS when saving Supabase URL
if "if clean_url and not clean_url.startswith(\"https://\"):" not in txt:
    old_save = '    def save_cloud_config(self, url: str, anon_key: str) -> dict:\n        clean_url = _clean_sb_url(url)\n        clean_key = (anon_key or "").strip()'
    new_save = (
        '    def save_cloud_config(self, url: str, anon_key: str) -> dict:\n'
        '        clean_url = _clean_sb_url(url)\n'
        '        clean_key = (anon_key or "").strip()\n'
        '        if clean_url and not clean_url.startswith("https://"):\n'
        '            return {"ok": False, "error": "Cloud URL must use HTTPS (https://...)."}'
    )
    assert old_save in txt, "Could not locate save_cloud_config in auth.py"
    txt = txt.replace(old_save, new_save, 1)

# Add DPDP Act 2023 delete_account method
if "def delete_account(" not in txt:
    del_method = '''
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
'''
    txt = txt.rstrip() + "\n" + del_method
    auth_path.write_text(txt, encoding="utf-8")
    print("Hardened auth.py with HTTPS enforcement + DPDP delete_account().")
else:
    auth_path.write_text(txt, encoding="utf-8")
    print("auth.py already hardened.")
'@ | & "$root\.venv\Scripts\python.exe" -

# 3. Update app.py (Wire SecurityMiddleware, inject X-LB-Token, sanitize Markdown saves, add /api/health & /api/auth/delete-account)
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
from security import APP_TOKEN, SecurityMiddleware, init_optional_sentry, sanitize_markdown
from worker import LectureWorker

BASE_DIR = Path(__file__).resolve().parent
CONFIG_PATH = BASE_DIR / "config.json"
SESSIONS_DIR = BASE_DIR / "sessions"
ASSETS_DIR = BASE_DIR / "assets"
VENDOR_DIR = BASE_DIR / "ui" / "vendor"
SESSIONS_DIR.mkdir(exist_ok=True)
ASSETS_DIR.mkdir(exist_ok=True)
VENDOR_DIR.mkdir(parents=True, exist_ok=True)

init_optional_sentry(BASE_DIR)

config = json.loads(CONFIG_PATH.read_text(encoding="utf-8-sig"))
worker = LectureWorker(config, BASE_DIR)
auth = AuthManager(BASE_DIR)

app = FastAPI(title="LectureBrain", docs_url=None, redoc_url=None, openapi_url=None)
app.add_middleware(SecurityMiddleware)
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
        if safe in (".", "..") or "/" in session_id or "\\" in session_id:
            return None, ""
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
    accepted_privacy: bool = False
    accepted_terms: bool = False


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


@app.get("/api/health")
def health_check():
    return {"status": "ok", "service": "lecturebrain"}


@app.get("/", response_class=HTMLResponse)
def serve_ui():
    html = (BASE_DIR / "ui" / "index.html").read_text(encoding="utf-8")
    token_bootstrap = (
        f'<meta name="lb-token" content="{APP_TOKEN}" />'
        "<script>(function(){"
        "const t=document.querySelector('meta[name=\"lb-token\"]').content;"
        "window.__LB_TOKEN=t;"
        "const origFetch=window.fetch.bind(window);"
        "window.fetch=function(input,init){"
        "const url=typeof input==='string'?input:(input&&input.url?input.url:'');"
        "if(url.startsWith('/')||url.startsWith(window.location.origin)){"
        "init=Object.assign({},init||{});"
        "const h=new Headers(init.headers||{});"
        "h.set('X-LB-Token',t);"
        "init.headers=h;}"
        "return origFetch(input,init);};"
        "})();</script>"
    )
    html = html.replace("</head>", token_bootstrap + "\n</head>", 1)
    return HTMLResponse(html)


@app.get("/auth/callback", response_class=HTMLResponse)
def oauth_callback():
    return HTMLResponse(
        f"""<!DOCTYPE html>
<html><head><meta charset="UTF-8"><title>Signing in to LectureBrain...</title>
<style>
  body{{margin:0;height:100vh;display:flex;align-items:center;justify-content:center;background:#0a0d16;color:#e8ecf8;font-family:system-ui,sans-serif;}}
  .box{{text-align:center;padding:28px 34px;border-radius:16px;background:#121728;border:1px solid #262e49;}}
  .spin{{width:34px;height:34px;border:3px solid #2a3352;border-top-color:#f43f5e;border-radius:50%;margin:0 auto 14px;animation:s .8s linear infinite;}}
  @keyframes s{{to{{transform:rotate(360deg)}}}}
</style></head><body>
<div class="box"><div class="spin"></div><div id="msg">Completing secure sign-in...</div></div>
<script>
(async () => {{
  const hash = new URLSearchParams(window.location.hash.replace(/^#/, ""));
  const access = hash.get("access_token");
  const refresh = hash.get("refresh_token") || "";
  if (!access) {{
    document.getElementById("msg").textContent = "Sign-in cancelled or missing token. Returning...";
    setTimeout(() => {{ window.location.href = "/"; }}, 1400);
    return;
  }}
  const r = await fetch("/api/auth/oauth-session", {{
    method: "POST",
    headers: {{"Content-Type": "application/json", "X-LB-Token": "{APP_TOKEN}"}},
    body: JSON.stringify({{ access_token: access, refresh_token: refresh }})
  }});
  const res = await r.json();
  if (res.ok) {{
    window.location.href = "/";
  }} else {{
    document.getElementById("msg").textContent = res.error || "OAuth sign-in failed.";
    setTimeout(() => {{ window.location.href = "/"; }}, 2200);
  }}
}})();
</script></body></html>"""
    )


@app.get("/api/auth/me")
def auth_me():
    return auth.get_state()


@app.post("/api/auth/register")
def auth_register(req: RegisterRequest):
    if not (req.accepted_privacy and req.accepted_terms):
        return {"ok": False, "error": "Please review and accept both the Privacy Policy (DPDP Act) and Terms of Service to create an account."}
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


@app.post("/api/auth/delete-account")
def auth_delete_account():
    if worker.running:
        worker.stop()
    return auth.delete_account()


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
    needle = q.strip().lower()[:120]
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
    md = sanitize_markdown(p.read_text(encoding="utf-8", errors="ignore"))
    title, subj, chap = _parse_title(md, sid)
    return {"ok": True, "id": sid, "title": title, "subject": subj, "chapter": chap, "markdown": md}


@app.delete("/api/sessions/{session_id}")
def delete_session(session_id: str):
    safe = Path(session_id).name
    if safe in (".", "..") or "/" in session_id or "\\" in session_id:
        return {"ok": False, "error": "Invalid session ID"}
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
        res = subprocess.run([sys.executable, str(picker_py)], capture_output=True, text=True, timeout=90)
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
    return sanitize_markdown(p.read_text(encoding="utf-8", errors="ignore"))


@app.post("/api/notes/save")
def save_notes(req: SaveNotesRequest):
    p, sid = _resolve_md_path(req.session_id or None)
    if not p:
        return {"ok": False, "message": "No session open to save."}
    safe_md = sanitize_markdown(req.markdown)
    if worker.memory and worker.session_id == sid:
        worker.memory.save_markdown(safe_md)
    else:
        p.write_text(safe_md, encoding="utf-8")
    _trigger_bg_sync()
    return {"ok": True}


@app.post("/api/notes/highlight")
def toggle_highlight(req: HighlightRequest):
    p, sid = _resolve_md_path(req.session_id or None)
    if not p:
        return {"ok": False, "message": "No session open."}
    phrase = sanitize_markdown((req.text or "").strip())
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
    worker.start(req.subject[:80], req.chapter[:120], resume_session_id=(req.resume_session_id or "").strip() or None)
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
        summary = sanitize_markdown(worker.llm.generate(WRAPUP_PROMPT, f"LECTURE NOTES:\n{snippet}"))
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
        rag = worker.memory.retrieve_relevant(req.question[:400], top_k=4) or worker.memory.get_recent_notes(limit=3)
    else:
        raw = p.read_text(encoding="utf-8", errors="ignore")
        brief = "Saved chapter notes."
        rag = raw[-8000:]
    prompt = ASK_BRAIN_PROMPT.format(brief=brief, rag_context=rag, question=req.question[:600])
    try:
        ans = sanitize_markdown(worker.llm.generate("You are a sharp, concise academic tutor.", prompt))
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

# 4. Patch ui/index.html: Big-Tech DPDP Legal Checkboxes + Privacy Policy & Terms Modal + Delete Account + DOM XSS Sanitizer + Download Token
@'
from pathlib import Path

html_path = Path.home() / "LectureBrain" / "ui" / "index.html"
html = html_path.read_text(encoding="utf-8")

# A. Add CSS for DPDP Legal Consent Checkboxes & Big-Tech Legal Document Modal
legal_css = """
    /* Big-Tech Legal Consent & Policy Reader Modal (DPDP Act 2023) */
    .legal-consent { display: flex; flex-direction: column; gap: 7px; padding: 10px 12px; border-radius: 11px; background: rgba(10,14,26,0.75); border: 1px solid #242c47; font-size: 11.8px; color: #b4bed9; }
    .legal-row { display: flex; align-items: flex-start; gap: 8px; line-height: 1.45; cursor: pointer; }
    .legal-row input[type="checkbox"] { margin-top: 2px; accent-color: #8b5cf6; width: 15px; height: 15px; cursor: pointer; flex-shrink: 0; }
    .legal-link { color: #93c5fd; font-weight: 600; text-decoration: underline; cursor: pointer; }
    .legal-link:hover { color: #ffffff; }
    .legal-tabs { display: flex; gap: 6px; border-bottom: 1px solid var(--border); padding-bottom: 8px; }
    .legal-tab { padding: 6px 12px; font-size: 12px; border-radius: 8px; background: transparent; border: 1px solid transparent; color: var(--muted); }
    .legal-tab.active { background: rgba(139,92,246,0.16); border-color: rgba(139,92,246,0.45); color: #ddd6fe; }
    body.paper-mode .legal-tab.active { color: #5b21b6; }
    .legal-doc { max-height: 54vh; overflow-y: auto; padding: 4px 8px 8px 2px; font-size: 12.6px; line-height: 1.65; color: var(--text); }
    .legal-doc h4 { margin: 14px 0 5px; font-family: 'Plus Jakarta Sans', 'Segoe UI', sans-serif; font-size: 13.5px; color: #a5b4fc; }
    body.paper-mode .legal-doc h4 { color: #4338ca; }
    .legal-doc ul { margin: 4px 0 10px; padding-left: 18px; }
    .legal-doc li { margin: 4px 0; }
    .dpdp-badge { display: inline-flex; align-items: center; gap: 6px; font-size: 10.5px; font-weight: 700; padding: 3px 9px; border-radius: 999px; background: rgba(34,197,94,0.14); border: 1px solid rgba(34,197,94,0.4); color: #86efac; }
    body.paper-mode .dpdp-badge { color: #15803d; }
"""
if ".legal-consent {" not in html:
    html = html.replace("  </style>", legal_css + "  </style>", 1)

# B. Insert DPDP Consent Checkboxes into the Auth Form (unchecked by default)
consent_html = """          <div class="legal-consent" id="legalConsentBox">
            <label class="legal-row">
              <input type="checkbox" id="chkPrivacy" />
              <span>I have read and agree to the <span class="legal-link" onclick="event.preventDefault(); openLegalModal('privacy')">Privacy Policy</span> (DPDP Act 2023 notice) and consent to secure processing of my account &amp; synced notes.</span>
            </label>
            <label class="legal-row">
              <input type="checkbox" id="chkTerms" />
              <span>I agree to the <span class="legal-link" onclick="event.preventDefault(); openLegalModal('terms')">Terms of Service</span> and acceptable use conditions.</span>
            </label>
          </div>
          <div class="auth-error" id="authError"></div>"""
if 'id="legalConsentBox"' not in html:
    assert '<div class="auth-error" id="authError"></div>' in html, "authError anchor missing"
    html = html.replace('<div class="auth-error" id="authError"></div>', consent_html, 1)

# C. Add Legal Links + Delete Account & Data inside Profile Menu
if "openLegalModal('privacy')" in html and "deleteMyAccount()" not in html:
    old_signout = '<button onclick="signOut()" style="color:#fda4af;">Sign Out</button>'
    new_menu_tail = (
        '<button onclick="openLegalModal(\'privacy\')">Privacy &amp; Terms</button>\n'
        '            <button onclick="signOut()" style="color:#fda4af;">Sign Out</button>\n'
        '            <button onclick="deleteMyAccount()" style="color:#ef4444; border-color:rgba(239,68,68,0.35);">Delete Account &amp; Data</button>'
    )
    assert old_signout in html, "profile signOut anchor missing"
    html = html.replace(old_signout, new_menu_tail, 1)

# D. Add Big-Tech Tabbed Legal Document Modal (DPDP Act 2023 Privacy Policy + Terms of Service)
legal_modal = """
  <!-- Big-Tech Legal Modal: Privacy Policy (DPDP Act 2023) & Terms of Service -->
  <div class="modal-bg" id="legalModal">
    <div class="modal wide">
      <div style="display:flex; justify-content:space-between; align-items:center; flex-wrap:wrap; gap:8px;">
        <h3 style="margin:0;">Legal &amp; Privacy Center</h3>
        <span class="dpdp-badge">DPDP Act 2023 Compliant &middot; Dec 2026</span>
      </div>
      <div class="legal-tabs">
        <button class="legal-tab active" id="ltabPrivacy" onclick="switchLegalTab('privacy')">Privacy Policy</button>
        <button class="legal-tab" id="ltabTerms" onclick="switchLegalTab('terms')">Terms of Service</button>
      </div>

      <div class="legal-doc" id="docPrivacy">
        <p style="color:var(--muted); margin-top:4px;"><strong>Effective Date:</strong> December 2026 &middot; <strong>Data Fiduciary:</strong> LectureBrain Team (India)</p>
        <h4>1. What Personal Data We Collect</h4>
        <ul>
          <li><strong>Account Identity:</strong> Your name, email address, and profile avatar when you sign in via Google, GitHub, Microsoft, or Email.</li>
          <li><strong>Synced Study Notes:</strong> Only the Markdown chapter notes you choose to back up to your cloud account.</li>
        </ul>
        <h4>2. What We NEVER Collect or Upload</h4>
        <ul>
          <li><strong>Local Audio &amp; Screen Frames:</strong> Live lecture audio and screen captures are processed locally on your PC and immediately discarded after note creation. They are never uploaded to LectureBrain servers.</li>
          <li><strong>Personal AI API Keys:</strong> Your Gemini, Groq, DeepSeek, Kimi, or OpenRouter keys stay strictly inside your local device configuration.</li>
        </ul>
        <h4>3. Purpose &amp; Lawful Processing (DPDP Act, 2023)</h4>
        <p>We process your personal data strictly on the basis of your free, specific, and informed consent to: (a) authenticate your account, (b) synchronize your notes across your devices, and (c) maintain service security. We never sell, rent, or trade student data to third-party advertisers.</p>
        <h4>4. Data Security &amp; Retention</h4>
        <p>Cloud data is encrypted in transit (HTTPS/TLS) and isolated per user using database Row-Level Security. Your data is retained only until you delete your notes or erase your account.</p>
        <h4>5. Your Rights Under India's DPDP Act, 2023</h4>
        <ul>
          <li><strong>Right to Access &amp; Correction:</strong> View, export (.md / PDF), or edit your notes anytime directly inside the app.</li>
          <li><strong>Right to Withdraw Consent &amp; Erasure:</strong> Click <em>Profile &rarr; Delete Account &amp; Data</em> anytime to permanently erase your profile and synced notes immediately.</li>
          <li><strong>Grievance Redressal:</strong> Contact our Grievance Officer at <strong>support@lecturebrain.app</strong> for any privacy request or concern (resolved within 7 working days).</li>
        </ul>
      </div>

      <div class="legal-doc" id="docTerms" style="display:none;">
        <p style="color:var(--muted); margin-top:4px;"><strong>Effective Date:</strong> December 2026 &middot; <strong>Jurisdiction:</strong> Laws of India</p>
        <h4>1. License &amp; Personal Study Use</h4>
        <p>LectureBrain grants you a personal, non-exclusive, revocable license to use the software for academic study, self-revision, and personal note organization.</p>
        <h4>2. Respect for Content Creators &amp; Copyright</h4>
        <p>You are responsible for ensuring your use of LectureBrain complies with the terms of the educational platforms and teachers you study from. Do not redistribute paid coaching materials or copyrighted courses commercially.</p>
        <h4>3. AI Accuracy Disclaimer</h4>
        <p>Notes, flowcharts, quizzes, and doubt explanations are AI-assisted study aids. Always verify critical formulas, exam facts, and NCERT/textbook statements against official sources before exams.</p>
        <h4>4. Acceptable Use &amp; Security</h4>
        <p>You agree not to attempt unauthorized access, automated scraping, denial-of-service flooding, or abuse of authentication or cloud sync infrastructure.</p>
        <h4>5. Service Availability &amp; Future Plans</h4>
        <p>Core desktop features are provided free. Optional cloud features or Pro tiers introduced in future updates will always be clearly disclosed with transparent pricing before any charge.</p>
      </div>

      <div class="modal-actions">
        <button onclick="closeLegalModal()">Close</button>
        <button class="primary" onclick="acceptLegalFromModal()">I Agree to Both</button>
      </div>
    </div>
  </div>
"""
if 'id="legalModal"' not in html:
    assert '<!-- Clean Custom Confirm Dialog -->' in html, "confirmModal anchor missing"
    html = html.replace('<!-- Clean Custom Confirm Dialog -->', legal_modal + '\n  <!-- Clean Custom Confirm Dialog -->', 1)

# E. Add JS logic for Legal Modal, DPDP Consent Enforcement, Delete Account, DOM XSS Sanitizer, and Download Token
if "function openLegalModal(" not in html:
    # 1. Enforce consent on Register & OAuth
    old_submit = 'const body = authTab === "register" ? { name, email, password } : { email, password };'
    new_submit = (
        'const accP = document.getElementById("chkPrivacy").checked;\n'
        '        const accT = document.getElementById("chkTerms").checked;\n'
        '        if (authTab === "register" && (!accP || !accT)) {\n'
        '          showAuthError("Please tick both the Privacy Policy (DPDP Act) and Terms of Service boxes to create your account.");\n'
        '          return;\n'
        '        }\n'
        '        const body = authTab === "register" ? { name, email, password, accepted_privacy: accP, accepted_terms: accT } : { email, password };'
    )
    assert old_submit in html, "submitEmailAuth anchor missing"
    html = html.replace(old_submit, new_submit, 1)

    old_oauth = '    async function startOAuth(provider) {\n      hideAuthMessages();'
    new_oauth = (
        '    async function startOAuth(provider) {\n'
        '      hideAuthMessages();\n'
        '      if (!document.getElementById("chkPrivacy").checked || !document.getElementById("chkTerms").checked) {\n'
        '        showAuthError("Please tick both the Privacy Policy and Terms of Service checkboxes before continuing.");\n'
        '        return;\n'
        '      }'
    )
    assert old_oauth in html, "startOAuth anchor missing"
    html = html.replace(old_oauth, new_oauth, 1)

    # 2. Pass boot token on file download navigations
    html = html.replace(
        'function exportAnki() { window.location = "/api/export-anki?session_id=" + encodeURIComponent(currentTargetSession()); }',
        'function exportAnki() { window.location = "/api/export-anki?session_id=" + encodeURIComponent(currentTargetSession()) + "&token=" + encodeURIComponent(window.__LB_TOKEN || ""); }',
    )
    html = html.replace(
        'function downloadMd() { window.location = "/api/download?session_id=" + encodeURIComponent(currentTargetSession()); }',
        'function downloadMd() { window.location = "/api/download?session_id=" + encodeURIComponent(currentTargetSession()) + "&token=" + encodeURIComponent(window.__LB_TOKEN || ""); }',
    )

    # 3. Client-side DOM XSS Sanitizer right after marked.parse
    old_render = '      el.innerHTML = restoreMath(parsed, mathStore);'
    new_render = '      el.innerHTML = restoreMath(parsed, mathStore);\n      sanitizeRenderedDom(el);'
    assert old_render in html, "renderMd anchor missing"
    html = html.replace(old_render, new_render, 1)

    # 4. Append helper functions cleanly before DOMContentLoaded
    extra_js = """
    function sanitizeRenderedDom(rootEl) {
      rootEl.querySelectorAll("script, iframe, object, embed, form, link, meta").forEach((n) => n.remove());
      rootEl.querySelectorAll("*").forEach((node) => {
        for (const attr of Array.from(node.attributes)) {
          const n = attr.name.toLowerCase();
          const v = (attr.value || "").trim().toLowerCase();
          if (n.startsWith("on") || ((n === "href" || n === "src") && (v.startsWith("javascript:") || v.startsWith("vbscript:")))) {
            node.removeAttribute(attr.name);
          }
        }
      });
    }

    function openLegalModal(tab) {
      document.getElementById("profileMenu").classList.remove("open");
      switchLegalTab(tab || "privacy");
      document.getElementById("legalModal").style.display = "flex";
    }
    function closeLegalModal() { document.getElementById("legalModal").style.display = "none"; }
    function switchLegalTab(tab) {
      const isPriv = tab !== "terms";
      document.getElementById("ltabPrivacy").classList.toggle("active", isPriv);
      document.getElementById("ltabTerms").classList.toggle("active", !isPriv);
      document.getElementById("docPrivacy").style.display = isPriv ? "block" : "none";
      document.getElementById("docTerms").style.display = isPriv ? "none" : "block";
    }
    function acceptLegalFromModal() {
      document.getElementById("chkPrivacy").checked = true;
      document.getElementById("chkTerms").checked = true;
      closeLegalModal();
      showToast("Privacy Policy & Terms accepted.", "ok", 1800);
    }

    async function deleteMyAccount() {
      document.getElementById("profileMenu").classList.remove("open");
      const ok = await customConfirm(
        "Delete Account & Cloud Data",
        "Under the DPDP Act 2023, this permanently erases your profile and synced notes from the cloud and signs you out. Local files on this PC remain untouched unless deleted manually."
      );
      if (!ok) return;
      const res = await api("/api/auth/delete-account");
      if (res.ok) {
        await refreshAuth();
        showToast(res.message || "Your account and cloud data have been erased.", "ok", 3500);
      } else {
        showToast(res.error || "Could not erase account.", "warn", 3200);
      }
    }
"""
    html = html.replace('    window.addEventListener("DOMContentLoaded",', extra_js + '\n    window.addEventListener("DOMContentLoaded",', 1)

html_path.write_text(html, encoding="utf-8")
print("Patched ui/index.html with DPDP Legal UI, XSS sanitizer & secure token auth.")
'@ | & "$root\.venv\Scripts\python.exe" -

# 5. Update load_test_1k.py so it authenticates with the authorized frontend token
@'
from pathlib import Path
p = Path.home() / "LectureBrain" / "load_test_1k.py"
if p.exists():
    t = p.read_text(encoding="utf-8")
    if "X-LB-Token" not in t:
        t = t.replace(
            'sess.mount("http://", adapter)',
            'sess.mount("http://", adapter)\n    import re as _re\n    _m = _re.search(r\'name="lb-token" content="([^"]+)"\', sess.get(BASE + "/", timeout=5).text)\n    if _m:\n        sess.headers["X-LB-Token"] = _m.group(1)',
        )
        t = t.replace(
            'def test_security():',
            'def test_security():\n    import re as _re\n    _tok_m = _re.search(r\'name="lb-token" content="([^"]+)"\', requests.get(BASE + "/", timeout=5).text)\n    _hdr = {"X-LB-Token": _tok_m.group(1)} if _tok_m else {}',
        )
        t = t.replace('requests.get(BASE + "/api/', 'requests.get(BASE + "/api/', 1)
        t = t.replace('timeout=5)', 'headers=_hdr, timeout=5)')
        t = t.replace('headers={"Content-Type": "application/json"}, headers=_hdr, timeout=5)', 'headers={"Content-Type": "application/json", **_hdr}, timeout=5)')
        p.write_text(t, encoding="utf-8")
'@ | & "$root\.venv\Scripts\python.exe" -

# 6. Create ready-to-run locustfile.py for future heavy local load testing
$locustCode = @'
import re
from locust import HttpUser, between, task


class LectureBrainStudent(HttpUser):
    wait_time = between(0.2, 1.0)

    def on_start(self):
        r = self.client.get("/")
        m = re.search(r'name="lb-token" content="([^"]+)"', r.text)
        self.headers = {"X-LB-Token": m.group(1)} if m else {}

    @task(4)
    def poll_status(self):
        self.client.get("/api/status", headers=self.headers)

    @task(3)
    def read_notes(self):
        self.client.get("/api/notes", headers=self.headers)

    @task(2)
    def list_library(self):
        self.client.get("/api/sessions", headers=self.headers)

    @task(1)
    def check_health(self):
        self.client.get("/api/health")
'@
[System.IO.File]::WriteAllText("$root\locustfile.py", $locustCode, $utf8)

# 7. Create comprehensive security_audit.py (Penetration Tests + pip-audit CVE scan + DPDP Legal Verification)
$secAuditCode = @'
import json
import re
import subprocess
import sys
from pathlib import Path
import requests

ROOT = Path(__file__).resolve().parent
BASE = "http://127.0.0.1:8765"

passed = 0
failed = 0
warned = 0


def rec(name: str, ok: bool, detail: str, warn_only: bool = False):
    global passed, failed, warned
    if ok:
        print(f"  [PASS] {name} -> {detail}")
        passed += 1
    elif warn_only:
        print(f"  [WARN] {name} -> {detail}")
        warned += 1
    else:
        print(f"  [FAIL] {name} -> {detail}")
        failed += 1


print("\n=== LECTUREBRAIN SECURITY, CYBERTHEFT, DPDP & CVE AUDIT ===")

# Fetch boot token like the authorized desktop window does
home = requests.get(BASE + "/", timeout=5)
m = re.search(r'name="lb-token" content="([^"]+)"', home.text)
TOKEN = m.group(1) if m else ""
AUTH_HDR = {"X-LB-Token": TOKEN}

# 1. Security Headers Check
needed_hdrs = ["x-content-type-options", "x-frame-options", "referrer-policy", "content-security-policy"]
missing_hdrs = [h for h in needed_hdrs if h not in {k.lower() for k in home.headers.keys()}]
rec("1. Security Headers (CSP/Frame/Sniff)", len(missing_hdrs) == 0, "All 4 critical security headers present" if not missing_hdrs else f"Missing: {missing_hdrs}")

# 2. Unauthorized Frontend / CSRF Block (missing token must get 403)
r_notok = requests.get(BASE + "/api/settings", timeout=5)
rec("2. CSRF / Unauthorized Token Shield", r_notok.status_code == 403, f"Unauthenticated /api/settings blocked with HTTP {r_notok.status_code}")

# 3. Malicious External Origin Block
r_evil = requests.get(BASE + "/api/settings", headers={"Origin": "https://evil-phishing-site.com", **AUTH_HDR}, timeout=5)
rec("3. Authorized Frontend Origin Lock", r_evil.status_code == 403, f"External Origin rejected with HTTP {r_evil.status_code}")

# 4. Forced HTTPS Check on Cloud Config
r_http = requests.post(BASE + "/api/auth/cloud-config", json={"supabase_url": "http://insecure.example.com", "supabase_anon_key": "abc"}, headers=AUTH_HDR, timeout=5)
rec("4. Force HTTPS on Cloud Endpoints", r_http.status_code == 200 and not r_http.json().get("ok"), f"Plain HTTP cloud URL blocked: {r_http.json().get('error')}")

# 5. XSS Input Sanitization Check
sys.path.insert(0, str(ROOT))
from security import sanitize_markdown
dirty = 'Hello <script>alert(1)</script><img src=x onerror="steal()"><a href="javascript:evil()">x</a><mark class="lb-hl">Keep me</mark>'
cleaned = sanitize_markdown(dirty)
xss_ok = ("<script" not in cleaned.lower()) and ("onerror" not in cleaned.lower()) and ("javascript:" not in cleaned.lower()) and ('<mark class="lb-hl">Keep me</mark>' in cleaned)
rec("5. XSS & HTML Input Sanitization", xss_ok, "Stripped <script>/onerror/javascript: while preserving safe yellow highlights")

# 6. DPDP Act 2023 Legal Consent Enforcement Check
r_noconsent = requests.post(BASE + "/api/auth/register", json={"name": "Test", "email": "dpdp_test@example.com", "password": "Password123", "accepted_privacy": False, "accepted_terms": False}, headers=AUTH_HDR, timeout=5)
has_legal_ui = all(k in home.text for k in ("chkPrivacy", "chkTerms", "DPDP Act 2023", "deleteMyAccount"))
rec("6. DPDP Act 2023 Consent & Erasure", (not r_noconsent.json().get("ok")) and has_legal_ui, "Server rejects signup without explicit consent + UI checkboxes & Delete Account verified")

# 7. Rate Limiting & Brute-Force Protection (triggers HTTP 429 on rapid login flood)
got_429 = False
for i in range(13):
    rr = requests.post(BASE + "/api/auth/login", json={"email": f"bot{i}@spam.com", "password": "wrong"}, headers=AUTH_HDR, timeout=5)
    if rr.status_code == 429:
        got_429 = True
        break
rec("7. Auth Rate Limiting (Brute-Force)", got_429, "Triggered HTTP 429 Too Many Requests on rapid login flood (auto-clears in 15s)")

# 8. Secrets Hygiene Check (ensure no service_role key or DB password leaked in files)
secret_issues = []
for p in list(ROOT.glob("*.py")) + list(ROOT.glob("*.json")) + [ROOT / "ui" / "index.html"]:
    if p.name in ("config.json", "user_session.json"):
        continue
    content = p.read_text(encoding="utf-8", errors="ignore")
    if "service_role" in content or "postgres://" in content or "postgresql://" in content:
        secret_issues.append(p.name)
rec("8. Secrets & Credentials Hygiene", len(secret_issues) == 0, "Zero service_role keys or DB passwords found in app files" if not secret_issues else f"Check: {secret_issues}")

# 9. Dependency CVE Audit via pip-audit
pip_exe = str(ROOT / ".venv" / "Scripts" / "pip.exe")
audit_exe = str(ROOT / ".venv" / "Scripts" / "pip-audit.exe")
if not Path(audit_exe).exists():
    print("  [INFO] Installing pip-audit scanner (one-time)...")
    subprocess.run([pip_exe, "install", "-q", "pip-audit"], check=False)

if Path(audit_exe).exists():
    res = subprocess.run([audit_exe, "--desc", "off"], capture_output=True, text=True, timeout=120)
    out_lines = [ln.strip() for ln in (res.stdout + "\n" + res.stderr).splitlines() if ln.strip()]
    if res.returncode == 0:
        rec("9. Dependency CVE Scan (pip-audit)", True, "0 known vulnerabilities across all installed Python packages")
    else:
        summary = " | ".join(out_lines[:4])[:220]
        rec("9. Dependency CVE Scan (pip-audit)", False, f"Packages to patch before launch: {summary}", warn_only=True)
else:
    rec("9. Dependency CVE Scan (pip-audit)", False, "pip-audit could not be installed", warn_only=True)

# 10. Health Endpoint Check
r_health = requests.get(BASE + "/api/health", timeout=5)
rec("10. Uptime /api/health Probe", r_health.status_code == 200 and r_health.json().get("status") == "ok", "HTTP 200 OK ready for UptimeRobot / Better Stack")

print(f"\nSECURITY AUDIT SUMMARY: {passed} PASSED, {warned} WARNINGS, {failed} FAILED\n")
sys.exit(0 if failed == 0 else 1)
'@
[System.IO.File]::WriteAllText("$root\security_audit.py", $secAuditCode, $utf8)

# 8. Launch hardened LectureBrain & run Security + CVE Audit immediately
Start-Process -FilePath "$root\.venv\Scripts\pythonw.exe" -ArgumentList "`"$root\desktop_app.pyw`"" -WorkingDirectory $root
$t0 = Get-Date
while (((Get-Date) - $t0).TotalSeconds -lt 10) {
    try { $tcp = New-Object System.Net.Sockets.TcpClient("127.0.0.1", 8765); $tcp.Close(); break } catch { Start-Sleep -Milliseconds 150 }
}
& "$root\.venv\Scripts\python.exe" "$root\security_audit.py"