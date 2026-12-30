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
from onboarding import check_system_readiness, verify_provider_key
from worker import LectureWorker

import os as _os, shutil as _shutil, sys as _sys
if getattr(_sys, "frozen", False):
    APP_DIR = Path(getattr(_sys, "_MEIPASS", Path(_sys.executable).resolve().parent))
    BASE_DIR = Path(_os.environ.get("LOCALAPPDATA", str(Path.home()))) / "LectureBrain"
    BASE_DIR.mkdir(parents=True, exist_ok=True)
    (BASE_DIR / "sessions").mkdir(parents=True, exist_ok=True)
    if (APP_DIR / "auth_config.json").exists():
        _shutil.copy2(APP_DIR / "auth_config.json", BASE_DIR / "auth_config.json")
    if not (BASE_DIR / "config.json").exists() and (APP_DIR / "config.default.json").exists():
        _shutil.copy2(APP_DIR / "config.default.json", BASE_DIR / "config.json")
else:
    APP_DIR = Path(__file__).resolve().parent
    BASE_DIR = APP_DIR

CONFIG_PATH = BASE_DIR / "config.json"
SESSIONS_DIR = BASE_DIR / "sessions"
SESSIONS_DIR.mkdir(parents=True, exist_ok=True)
ASSETS_DIR = APP_DIR / "assets"
VENDOR_DIR = APP_DIR / "ui" / "vendor"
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

class OnboardingKeyTestRequest(BaseModel):
    provider: str = "gemini"
    api_key: str = ""
    use_saved: bool = False


class OnboardingCompleteRequest(BaseModel):
    note_style: str = "smart_concise"
    capture_region: str = "left_half"
    mode: str = "gemini"
    api_key: str = ""
    skipped: bool = False


@app.get("/api/onboarding/status")
def onboarding_status():
    api_keys = dict(config.get("api_keys") or {})
    gem = (api_keys.get("gemini") or config.get("gemini_api_key") or "").strip()
    groq = (api_keys.get("groq") or "").strip()
    return {
        "completed": bool(config.get("onboarding_complete", False)),
        "note_style": config.get("note_style", "smart_concise"),
        "capture_region": config.get("capture_region", "left_half"),
        "cloud_provider": config.get("cloud_provider", "gemini"),
        "provider": config.get("provider", "hybrid"),
        "has_gemini_key": bool(gem),
        "has_groq_key": bool(groq),
    }


@app.get("/api/onboarding/system-check")
def onboarding_system_check():
    return check_system_readiness()


@app.post("/api/onboarding/test-key")
def onboarding_test_key(req: OnboardingKeyTestRequest):
    key = (req.api_key or "").strip()
    prov = (req.provider or "gemini").strip().lower()
    if not key and req.use_saved:
        api_keys = dict(config.get("api_keys") or {})
        if prov == "gemini":
            key = (api_keys.get("gemini") or config.get("gemini_api_key") or "").strip()
        else:
            key = (api_keys.get(prov) or "").strip()
    return verify_provider_key(prov, key)


@app.post("/api/onboarding/complete")
def onboarding_complete(req: OnboardingCompleteRequest):
    if not req.skipped:
        config["note_style"] = req.note_style or "smart_concise"
        if req.capture_region in ("left_half", "custom", "full", "right_half"):
            config["capture_region"] = req.capture_region

        api_keys = dict(config.get("api_keys") or {})
        clean_key = (req.api_key or "").strip()
        mode = (req.mode or "gemini").strip().lower()

        if mode == "offline":
            config["provider"] = "ollama"
        elif mode == "groq":
            config["provider"] = "hybrid"
            config["cloud_provider"] = "groq"
            if clean_key:
                api_keys["groq"] = clean_key
                config["speech_engine"] = "groq_whisper"
        else:
            config["provider"] = "hybrid"
            config["cloud_provider"] = "gemini"
            if clean_key:
                api_keys["gemini"] = clean_key
                config["gemini_api_key"] = clean_key

        config["api_keys"] = api_keys

    config["onboarding_complete"] = True
    CONFIG_PATH.write_text(json.dumps(config, indent=2), encoding="utf-8")
    worker.update_config(config)
    return {"ok": True}



@app.get("/", response_class=HTMLResponse)
def serve_ui():
    html = (APP_DIR / "ui" / "index.html").read_text(encoding="utf-8")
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
    _me = auth.get_state()
    try:
        _u = _me.get("user") if isinstance(_me, dict) else None
        _uid = str((_u or _me or {}).get("id") or "").strip() if isinstance(_me, dict) else ""
        if _uid:
            from pc_addons import switch_account_workspace as _lba_sync_acct
            if _lba_sync_acct(BASE_DIR, CONFIG_PATH, SESSIONS_DIR, _uid):
                import json as _lba_json
                _fresh_cfg = _lba_json.loads(CONFIG_PATH.read_text(encoding="utf-8")) if CONFIG_PATH.exists() else {}
                if "onboarding_complete" in _fresh_cfg:
                    config["onboarding_complete"] = bool(_fresh_cfg["onboarding_complete"])
    except Exception:
        pass
    return _me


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
    _ores = auth.get_oauth_url(provider, "http://127.0.0.1:8765/auth/callback")
    if isinstance(_ores, dict) and isinstance(_ores.get("url"), str) and "prompt=" not in _ores["url"]:
        _ores["url"] += ("&" if "?" in _ores["url"] else "?") + "prompt=select_account"
    return _ores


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
    res = auth.logout()
    try:
        from pc_addons import clear_local_account_state as _lba_clean_logout
        _lba_clean_logout(BASE_DIR, APP_DIR, CONFIG_PATH, SESSIONS_DIR, wipe_data=False)
    except Exception as _e:
        print("[LOGOUT_CLEAN_WARN]", _e)
    return res


@app.post("/api/auth/delete-account")
def auth_delete_account():
    if worker.running:
        worker.stop()
    try:
        from pc_addons import clear_local_account_state as _lba_clean_delete_acct
        _lba_clean_delete_acct(BASE_DIR, APP_DIR, CONFIG_PATH, SESSIONS_DIR, wipe_data=True)
    except Exception as _e:
        print("[DEL_ACCT_CLEAN_WARN]", _e)
    res = auth.delete_account()
    try:
        (BASE_DIR / "user_session.json").unlink(missing_ok=True)
    except Exception:
        pass
    return res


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
        "provider": config.get("provider", "hybrid"),
        "ollama_model": config.get("ollama_model", "qwen2.5:3b"),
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
    existed = target.exists() and target.is_dir()
    if existed:
        shutil.rmtree(target, ignore_errors=True)
    try:
        from pc_addons import tombstone_and_delete_cloud as _lba_mark_deleted
        _lba_mark_deleted(BASE_DIR, APP_DIR, safe)
    except Exception as _del_err:
        print("[DELETE_CLOUD_WARN]", _del_err)
    if existed:
        return {"ok": True}
    return {"ok": False, "error": "Not found"}


@app.get("/api/settings")
def get_settings():
    api_keys = dict(config.get("api_keys") or {})
    if config.get("gemini_api_key") and not api_keys.get("gemini"):
        api_keys["gemini"] = config["gemini_api_key"]
    cloud_models = dict(config.get("cloud_models") or {})
    cloud_models.setdefault("gemini", config.get("gemini_primary_model", "gemini-flash-lite-latest"))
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
    picker_cmd = [sys.executable, "--region-picker"] if getattr(sys, "frozen", False) else [sys.executable, str(APP_DIR / "region_picker.py")]
    try:
        res = subprocess.run(picker_cmd, capture_output=True, text=True, timeout=90)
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
            "4. Use **Highlight**, **Edit**, **Quiz**, **Tools** (Chapter Summary, Compress, Offline Engine), and **Export** anytime."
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
        return {"ok": False, "message": "Capture or open a lecture first before generating a Chapter Summary."}
    try:
        full_md = p.read_text(encoding="utf-8", errors="ignore")
        if len(full_md.strip()) < 80:
            return {"ok": False, "message": "Capture at least 1 note block first."}
        snippet = full_md[-14000:] if len(full_md) > 14000 else full_md
        worker.log("Generating Chapter Summary + Top 5 Exam Questions...")
        summary = sanitize_markdown(worker.llm.generate(WRAPUP_PROMPT, f"LECTURE NOTES:\n{snippet}"))
        if summary:
            new_md = full_md.rstrip() + "\n\n---\n\n" + summary.strip() + "\n"
            if worker.memory and worker.session_id == sid:
                worker.memory.save_markdown(new_md)
            else:
                p.write_text(new_md, encoding="utf-8")
            _trigger_bg_sync()
            worker.log("Chapter Summary appended cleanly.")
            return {"ok": True, "markdown": new_md}
        return {"ok": False, "message": "Empty response from AI."}
    except Exception as exc:
        worker.log(f"Chapter Summary error: {exc}")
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
    import html as _html
    import io as _io
    from datetime import datetime as _dt
    from fastapi.responses import Response as _Response
    try:
        from reportlab.lib import colors as _colors
        from reportlab.lib.pagesizes import A4 as _A4
        from reportlab.lib.styles import ParagraphStyle as _PStyle
        from reportlab.lib.units import mm as _mm
        from reportlab.pdfbase import pdfmetrics as _pdfmetrics
        from reportlab.pdfbase.ttfonts import TTFont as _TTFont
        from reportlab.platypus import KeepTogether as _KeepTogether, Paragraph as _Paragraph, SimpleDocTemplate as _Doc, Spacer as _Spacer, Table as _Table, TableStyle as _TStyle
    except Exception:
        return PlainTextResponse("Flashcard PDF export needs the 'reportlab' package. Run: pip install reportlab", status_code=500)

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
            return PlainTextResponse(f"Could not build Flashcards PDF: {exc}", status_code=500)

    if not pairs:
        return PlainTextResponse("No flashcards could be generated from these notes yet.", status_code=400)

    def _clean_card_text(s: str) -> str:
        s = re.sub(r"<mark[^>]*>(.*?)</mark>", r"\1", s, flags=re.I | re.S)
        s = re.sub(r"<[^>]+>", "", s)
        s = re.sub(r"\*\*(.+?)\*\*", r"\1", s)
        s = re.sub(r"`([^`]+)`", r"\1", s)
        s = re.sub(r"\$\$|\$", "", s)
        s = re.sub(r"\\frac\{([^}]+)\}\{([^}]+)\}", r"(\1)/(\2)", s)
        s = re.sub(r"\\sqrt\{([^}]+)\}", r"sqrt(\1)", s)
        repls = {
            "\\to": chr(8594), "\\rightarrow": chr(8594), "\\Rightarrow": "=>", "\\leftarrow": chr(8592),
            "\\leq": chr(8804), "\\le": chr(8804), "\\geq": chr(8805), "\\ge": chr(8805), "\\neq": chr(8800),
            "\\approx": chr(8776), "\\times": chr(215), "\\cdot": chr(183), "\\pm": chr(177), "\\infty": chr(8734),
            "\\alpha": chr(945), "\\beta": chr(946), "\\gamma": chr(947), "\\delta": chr(948), "\\Delta": chr(916),
            "\\theta": chr(952), "\\lambda": chr(955), "\\mu": chr(956), "\\pi": chr(960), "\\sigma": chr(963),
            "\\omega": chr(969), "\\Omega": chr(937), "^2": chr(178), "^3": chr(179),
        }
        for k, v in repls.items():
            s = s.replace(k, v)
        s = re.sub(r"\s+", " ", s).strip()
        return _html.escape(s)

    title_match = re.search(r"^#\s+(.+)$", full_md, flags=re.M)
    doc_title = title_match.group(1).strip() if title_match else (sid or "Lecture Notes")
    doc_title = re.sub(r"\*\*|\*|`", "", doc_title).strip()
    safe_name = re.sub(r"[^A-Za-z0-9_-]+", "_", doc_title).strip("_")[:50] or "LectureBrain"

    reg = "Helvetica"
    bold = "Helvetica-Bold"
    registered = set(_pdfmetrics.getRegisteredFontNames())
    font_candidates = [
        ("LB_UI", "LB_UI_B", r"C:\Windows\Fonts\segoeui.ttf", r"C:\Windows\Fonts\segoeuib.ttf"),
        ("LB_AR", "LB_AR_B", r"C:\Windows\Fonts\arial.ttf", r"C:\Windows\Fonts\arialbd.ttf"),
    ]
    for r_name, b_name, r_path, b_path in font_candidates:
        if Path(r_path).exists() and Path(b_path).exists():
            try:
                if r_name not in registered:
                    _pdfmetrics.registerFont(_TTFont(r_name, r_path))
                if b_name not in registered:
                    _pdfmetrics.registerFont(_TTFont(b_name, b_path))
                reg, bold = r_name, b_name
                break
            except Exception:
                pass

    buf = _io.BytesIO()
    doc = _Doc(
        buf,
        pagesize=_A4,
        leftMargin=14 * _mm,
        rightMargin=14 * _mm,
        topMargin=14 * _mm,
        bottomMargin=16 * _mm,
        title=f"{doc_title} - Flashcards",
        author="LectureBrain",
    )

    st_brand = _PStyle("lb_brand", fontName=bold, fontSize=9, leading=11, textColor=_colors.HexColor("#fda4af"))
    st_title = _PStyle("lb_title", fontName=bold, fontSize=17, leading=21, textColor=_colors.white, spaceBefore=2)
    st_meta = _PStyle("lb_meta", fontName=reg, fontSize=9, leading=12, textColor=_colors.HexColor("#cbd5e1"), spaceBefore=4)
    st_idx = _PStyle("lb_idx", fontName=bold, fontSize=7.5, leading=10, textColor=_colors.HexColor("#be123c"))
    st_q = _PStyle("lb_q", fontName=bold, fontSize=10.5, leading=14.5, textColor=_colors.HexColor("#0f172a"))
    st_lbl = _PStyle("lb_lbl", fontName=bold, fontSize=7.5, leading=10, textColor=_colors.HexColor("#475569"))
    st_a = _PStyle("lb_a", fontName=reg, fontSize=9.8, leading=14, textColor=_colors.HexColor("#1e293b"))

    header_tbl = _Table(
        [[[
            _Paragraph("LECTUREBRAIN  &#8226;  FLASHCARDS PDF", st_brand),
            _Paragraph(_html.escape(doc_title), st_title),
            _Paragraph(f"{len(pairs)} flashcards  &#8226;  Generated {_dt.now().strftime('%d %b %Y')}", st_meta),
        ]]],
        colWidths=[182 * _mm],
    )
    header_tbl.setStyle(_TStyle([
        ("BACKGROUND", (0, 0), (-1, -1), _colors.HexColor("#0f172a")),
        ("LINEBELOW", (0, 0), (-1, -1), 2.5, _colors.HexColor("#e11d48")),
        ("LEFTPADDING", (0, 0), (-1, -1), 12),
        ("RIGHTPADDING", (0, 0), (-1, -1), 12),
        ("TOPPADDING", (0, 0), (-1, -1), 11),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 11),
        ("ROUNDEDCORNERS", [6, 6, 6, 6]),
    ]))

    story = [header_tbl, _Spacer(1, 7 * _mm)]
    for i, (q_raw, a_raw) in enumerate(pairs, 1):
        q_txt = _clean_card_text(q_raw)
        a_txt = _clean_card_text(a_raw)
        card = _Table(
            [
                [[_Paragraph(f"CARD {i:02d}  &#8226;  QUESTION", st_idx), _Spacer(1, 2), _Paragraph(q_txt, st_q)]],
                [[_Paragraph("ANSWER", st_lbl), _Spacer(1, 2), _Paragraph(a_txt, st_a)]],
            ],
            colWidths=[182 * _mm],
        )
        card.setStyle(_TStyle([
            ("BACKGROUND", (0, 0), (0, 0), _colors.HexColor("#fff1f2")),
            ("BACKGROUND", (0, 1), (0, 1), _colors.HexColor("#ffffff")),
            ("BOX", (0, 0), (-1, -1), 0.7, _colors.HexColor("#cbd5e1")),
            ("LINEBEFORE", (0, 0), (0, -1), 3.0, _colors.HexColor("#e11d48")),
            ("LINEBELOW", (0, 0), (0, 0), 0.5, _colors.HexColor("#fecdd3")),
            ("LEFTPADDING", (0, 0), (-1, -1), 11),
            ("RIGHTPADDING", (0, 0), (-1, -1), 11),
            ("TOPPADDING", (0, 0), (-1, -1), 8),
            ("BOTTOMPADDING", (0, 0), (-1, -1), 8),
        ]))
        story.append(_KeepTogether([card, _Spacer(1, 4.2 * _mm)]))

    def _draw_footer(canvas, d):
        canvas.saveState()
        canvas.setFont(reg, 8)
        canvas.setFillColor(_colors.HexColor("#64748b"))
        canvas.drawString(14 * _mm, 8 * _mm, "Generated by LectureBrain  " + chr(8226) + "  lecturebrain.pages.dev")
        canvas.drawRightString(196 * _mm, 8 * _mm, f"Page {d.page}")
        canvas.restoreState()

    try:
        doc.build(story, onFirstPage=_draw_footer, onLaterPages=_draw_footer)
    except Exception as exc:
        return PlainTextResponse(f"Could not render Flashcards PDF: {exc}", status_code=500)
    return _Response(
        content=buf.getvalue(),
        media_type="application/pdf",
        headers={"Content-Disposition": f'attachment; filename="{safe_name}_Flashcards.pdf"'},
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

# --- v1.0.1: Quick Create Blank Note Session ---
from fastapi import Request as _LBV101Request

@app.post("/api/sessions/create")
async def create_blank_session(request: _LBV101Request):
 import re as _re
 from datetime import datetime as _dt
 try:
     body = await request.json()
 except Exception:
     body = {}
 subject = _re.sub(r"[\r\n|#]+", " ", str(body.get("subject") or "")).strip()[:60]
 chapter = _re.sub(r"[\r\n|#]+", " ", str(body.get("chapter") or "")).strip()[:90]
 if not chapter:
     return {"ok": False, "error": "Please enter a note or chapter title."}
 slug = _re.sub(r"[^A-Za-z0-9]+", "_", chapter).strip("_")[:38] or "Note"
 stamp = _dt.now().strftime("%Y%m%d_%H%M%S")
 sid = f"{stamp}_{slug}"
 folder = SESSIONS_DIR / sid
 n = 1
 while folder.exists():
     n += 1
     sid = f"{stamp}_{slug}_{n}"
     folder = SESSIONS_DIR / sid
 folder.mkdir(parents=True, exist_ok=True)
 header = f"# {subject} | {chapter}" if subject else f"# {chapter}"
 starter_md = f"{header}\n"
 (folder / "notes.md").write_text(starter_md, encoding="utf-8")
 title, subj, chap = _parse_title(starter_md, sid)
 return {"ok": True, "id": sid, "title": title, "subject": subj, "chapter": chap, "markdown": starter_md}
# --- v1.0.1: Rename Note Session Header ---
from fastapi import Request as _LBV101RenameReq

@app.post("/api/sessions/{session_id}/rename")
async def rename_session_note(session_id: str, request: _LBV101RenameReq):
 import re as _re
 try:
     body = await request.json()
 except Exception:
     body = {}
 p, sid = _resolve_md_path(session_id)
 if not p:
     return {"ok": False, "error": "Session not found."}
 subject = _re.sub(r"[\r\n|#]+", " ", str(body.get("subject") or "")).strip()[:60]
 chapter = _re.sub(r"[\r\n|#]+", " ", str(body.get("chapter") or "")).strip()[:90]
 if not chapter:
     return {"ok": False, "error": "Please enter a chapter or note title."}
 header = f"# {subject} | {chapter}" if subject else f"# {chapter}"
 md = p.read_text(encoding="utf-8", errors="ignore")
 if _re.search(r"^#\s+.*$", md, flags=_re.M):
     new_md = _re.sub(r"^#\s+.*$", lambda _: header, md, count=1, flags=_re.M)
 else:
     new_md = f"{header}\n\n{md}"
 safe_md = sanitize_markdown(new_md)
 if worker.memory and worker.session_id == sid:
     worker.memory.save_markdown(safe_md)
 else:
     p.write_text(safe_md, encoding="utf-8")
 title, subj, chap = _parse_title(safe_md, sid)
 return {"ok": True, "id": sid, "title": title, "subject": subj, "chapter": chap, "markdown": safe_md}

# --- v1.0.1 Restored Routes: Auto-Updater, Diagrams, Custom Upload & Auth Helpers ---
import base64 as _lb_b64, ctypes as _lb_ctypes, hashlib as _lb_hashlib, json as _lb_json, os as _lb_os, re as _lb_re, urllib.request as _lb_urlreq
from pathlib import Path as _LBPath
from fastapi import Request as _LBDiagRequest, Query as _LBQuery
from fastapi.responses import Response as _LBDiagResponse, PlainTextResponse as _LBPlain

APP_VERSION = "1.5.0"
UPDATE_MANIFEST_URL = "https://lecturebrain.pages.dev/version.json"
_LB_ALLOWED_UPDATE_PREFIXES = ("https://github.com/bishop48484/lecturebrain/", "https://lecturebrain.pages.dev/")
_lb_latest_update_url = "https://github.com/bishop48484/lecturebrain/releases/latest"

def _lb_parse_ver(v: str) -> tuple:
    nums = [int(x) for x in _lb_re.findall(r"\d+", str(v or "0"))[:4]]
    return tuple(nums + [0] * (4 - len(nums)))

def _lb_resolve_images_dir(session_id: str) -> tuple[_LBPath, str]:
    sid = _LBPath(str(session_id or "").strip()).name
    if not sid or sid in (".", ".."): sid = getattr(worker, "session_id", "") or "default"
    img_dir = SESSIONS_DIR / sid / "images"; img_dir.mkdir(parents=True, exist_ok=True)
    return img_dir, f"/sessions/{sid}/images"

def _lb_sanitize_svg_bytes(raw: bytes) -> bytes:
    t = raw.decode("utf-8", errors="ignore")
    t = _lb_re.sub(r"<script[\s\S]*?</script>", "", t, flags=_lb_re.I)
    t = _lb_re.sub(r"\son[a-z]+\s*=\s*(['\"]).*?\1", "", t, flags=_lb_re.I)
    return _lb_re.sub(r"javascript:", "", t, flags=_lb_re.I).encode("utf-8")

@app.get("/api/update/check")
def api_update_check():
    global _lb_latest_update_url
    import requests as _req
    try:
        resp = _req.get(UPDATE_MANIFEST_URL, timeout=6, headers={"Cache-Control": "no-cache", "User-Agent": f"LectureBrain/{APP_VERSION}"})
        if resp.status_code != 200: return {"ok": False, "current_version": APP_VERSION, "update_available": False}
        data = resp.json()
        latest = str(data.get("version") or APP_VERSION).strip()
        dl_url = str(data.get("download_url") or "").strip()
        rel_page = str(data.get("release_page") or "").strip()
        if dl_url and not dl_url.startswith(_LB_ALLOWED_UPDATE_PREFIXES): dl_url = ""
        if rel_page and not rel_page.startswith(_LB_ALLOWED_UPDATE_PREFIXES): rel_page = ""
        target = dl_url or rel_page or "https://github.com/bishop48484/lecturebrain/releases/latest"
        _lb_latest_update_url = target
        return {"ok": True, "current_version": APP_VERSION, "latest_version": latest, "update_available": _lb_parse_ver(latest) > _lb_parse_ver(APP_VERSION), "release_notes": str(data.get("release_notes") or "").strip()[:280], "download_url": target, "release_page": rel_page or "https://github.com/bishop48484/lecturebrain/releases/latest"}
    except Exception:
        return {"ok": False, "current_version": APP_VERSION, "update_available": False}

@app.post("/api/update/open-download")
def api_update_open_download():
    import webbrowser as _wb
    target = _lb_latest_update_url if _lb_latest_update_url.startswith(_LB_ALLOWED_UPDATE_PREFIXES) else "https://github.com/bishop48484/lecturebrain/releases/latest"
    _wb.open(target); return {"ok": True, "url": target}

@app.get("/api/diagrams/presets")
def api_diagram_presets():
    import diagrams as _d; return {"ok": True, "presets": _d.get_all_presets()}

@app.get("/api/diagrams/proxy")
def api_diagram_proxy(url: str = _LBQuery(default="")):
    import diagrams as _d
    raw, mime = _d.fetch_wikimedia_proxy(url)
    return _LBPlain("Image unavailable", status_code=404) if not raw else _LBDiagResponse(content=raw, media_type=mime, headers={"Cache-Control": "public, max-age=3600"})

@app.get("/api/diagrams/smart")
def api_diagram_smart(q: str = _LBQuery(default="")):
    import diagrams as _d
    spec = _d.match_offline_spec(q)
    if spec:
        svg, title, caption = _d.generate_any_svg(spec)
        return {"ok": True, "mode": "physics", "spec": spec, "title": title, "caption": caption, "svg": svg, "variants": _d.get_physics_variants(spec)}
    return {"ok": True, "mode": "wiki", "results": _d.search_wikimedia_diagrams(q, limit=6)}

@app.get("/api/diagrams/search")
def api_diagram_search(q: str = _LBQuery(default="")):
    import diagrams as _d; return {"ok": True, "results": _d.search_wikimedia_diagrams(q, limit=6)}

@app.post("/api/diagrams/physics")
async def api_diagram_physics(request: _LBDiagRequest):
    import diagrams as _d
    try: body = await request.json()
    except Exception: body = {}
    spec = str(body.get("spec") or "").strip()
    if not spec: return {"ok": False, "error": "Missing diagram spec."}
    try:
        img_dir, pref = _lb_resolve_images_dir(str(body.get("session_id") or ""))
        return _d.save_offline_diagram(spec, img_dir, pref)
    except Exception as exc: return {"ok": False, "error": str(exc)}

@app.post("/api/diagrams/insert-wiki")
async def api_diagram_insert_wiki(request: _LBDiagRequest):
    import diagrams as _d
    try: body = await request.json()
    except Exception: body = {}
    img_dir, pref = _lb_resolve_images_dir(str(body.get("session_id") or ""))
    return _d.download_wiki_diagram(str(body.get("url") or body.get("image_url") or ""), str(body.get("title") or "Scientific Diagram"), str(body.get("license") or "Wikimedia"), str(body.get("artist") or "Wikimedia"), img_dir, pref)

@app.post("/api/diagrams/auto-enrich")
async def api_diagram_auto_enrich(request: _LBDiagRequest):
    import diagrams as _d
    try: body = await request.json()
    except Exception: body = {}
    p, sid = _resolve_md_path(str(body.get("session_id") or ""))
    if not p: return {"ok": False, "error": "Session not found."}
    md = p.read_text(encoding="utf-8", errors="ignore")
    img_dir, pref = _lb_resolve_images_dir(sid)
    new_md = _d.resolve_diagram_tags(md, img_dir, pref)
    added = 1 if new_md != md else 0
    if new_md != md:
        safe_md = sanitize_markdown(new_md)
        if worker.memory and worker.session_id == sid: worker.memory.save_markdown(safe_md)
        else: p.write_text(safe_md, encoding="utf-8")
        md = safe_md
    return {"ok": True, "added": added, "markdown": md}

class _OPENFILENAMEW(_lb_ctypes.Structure):
    _fields_ = [("lStructSize",_lb_ctypes.c_uint32),("hwndOwner",_lb_ctypes.c_void_p),("hInstance",_lb_ctypes.c_void_p),("lpstrFilter",_lb_ctypes.c_wchar_p),("lpstrCustomFilter",_lb_ctypes.c_wchar_p),("nMaxCustFilter",_lb_ctypes.c_uint32),("nFilterIndex",_lb_ctypes.c_uint32),("lpstrFile",_lb_ctypes.c_wchar_p),("nMaxFile",_lb_ctypes.c_uint32),("lpstrFileTitle",_lb_ctypes.c_wchar_p),("nMaxFileTitle",_lb_ctypes.c_uint32),("lpstrInitialDir",_lb_ctypes.c_wchar_p),("lpstrTitle",_lb_ctypes.c_wchar_p),("Flags",_lb_ctypes.c_uint32),("nFileOffset",_lb_ctypes.c_uint16),("nFileExtension",_lb_ctypes.c_uint16),("lpstrDefExt",_lb_ctypes.c_wchar_p),("lCustData",_lb_ctypes.c_void_p),("lpfnHook",_lb_ctypes.c_void_p),("lpTemplateName",_lb_ctypes.c_wchar_p),("pvReserved",_lb_ctypes.c_void_p),("dwReserved",_lb_ctypes.c_uint32),("FlagsEx",_lb_ctypes.c_uint32)]

@app.post("/api/diagrams/browse")
async def api_diagram_browse(request: _LBDiagRequest):
    try: body = await request.json()
    except Exception: body = {}
    buf = _lb_ctypes.create_unicode_buffer(4096)
    ofn = _OPENFILENAMEW(lStructSize=_lb_ctypes.sizeof(_OPENFILENAMEW), lpstrFilter="Image Files (*.png;*.jpg;*.jpeg;*.webp;*.gif;*.svg)\0*.png;*.jpg;*.jpeg;*.webp;*.gif;*.svg\0All Files (*.*)\0*.*\0\0", lpstrFile=_lb_ctypes.cast(buf,_lb_ctypes.c_wchar_p), nMaxFile=4096, lpstrTitle="Select Diagram or Screenshot", Flags=0x00081008)
    if not _lb_ctypes.windll.comdlg32.GetOpenFileNameW(_lb_ctypes.byref(ofn)) or not buf.value: return {"ok": False, "cancelled": True}
    chosen = _LBPath(buf.value)
    if not chosen.exists(): return {"ok": False, "error": "Selected file not found."}
    raw, ext = chosen.read_bytes(), chosen.suffix.lower()
    mime = {".png":"image/png",".jpg":"image/jpeg",".jpeg":"image/jpeg",".webp":"image/webp",".gif":"image/gif",".svg":"image/svg+xml"}.get(ext,"image/png")
    if ext == ".svg": raw = _lb_sanitize_svg_bytes(raw)
    res = {"ok": True, "filename": chosen.name, "mime": mime, "data_url": f"data:{mime};base64,{_lb_b64.b64encode(raw).decode('ascii')}"}
    sid = str(body.get("session_id") or "").strip()
    if sid:
        img_dir, pref = _lb_resolve_images_dir(sid)
        fname = f"custom_{_lb_hashlib.sha1(raw).hexdigest()[:10]}{ext or '.png'}"
        (img_dir / fname).write_bytes(raw)
        res["url"] = f"{pref}/{fname}"; res["markdown"] = f"\n\n![{chosen.stem}]({res['url']})\n\n"
    return res

@app.post("/api/diagrams/upload")
async def api_diagram_upload(request: _LBDiagRequest):
    ct = (request.headers.get("content-type") or "").lower()
    raw, fname, sid, caption = b"", "diagram.png", "", ""
    if "multipart/form-data" in ct:
        form = await request.form(); sid = str(form.get("session_id") or "").strip(); caption = str(form.get("caption") or "").strip(); up = form.get("file")
        if up is not None: fname = getattr(up, "filename", "diagram.png") or "diagram.png"; raw = await up.read()
    else:
        try: body = await request.json()
        except Exception: body = {}
        sid = str(body.get("session_id") or "").strip(); caption = str(body.get("caption") or body.get("title") or "").strip(); fname = str(body.get("filename") or "diagram.png").strip()
        durl = str(body.get("data_url") or body.get("image") or body.get("b64") or "").strip()
        if "," in durl and durl.startswith("data:"):
            hdr, b64p = durl.split(",", 1)
            if "svg" in hdr: fname = _LBPath(fname).stem + ".svg"
            elif "jpeg" in hdr or "jpg" in hdr: fname = _LBPath(fname).stem + ".jpg"
            elif "webp" in hdr: fname = _LBPath(fname).stem + ".webp"
            raw = _lb_b64.b64decode(b64p)
        elif durl: raw = _lb_b64.b64decode(durl)
    if not raw or len(raw) > 15 * 1024 * 1024: return {"ok": False, "error": "Empty or oversized image (max 15 MB)."}
    ext = _LBPath(fname).suffix.lower()
    if ext not in (".png",".jpg",".jpeg",".webp",".gif",".svg"): ext = ".png"
    if ext == ".svg": raw = _lb_sanitize_svg_bytes(raw)
    img_dir, pref = _lb_resolve_images_dir(sid)
    out_name = f"custom_{_lb_hashlib.sha1(raw).hexdigest()[:10]}{ext}"
    (img_dir / out_name).write_bytes(raw)
    url, alt = f"{pref}/{out_name}", (caption or _LBPath(fname).stem or "Custom Diagram")
    return {"ok": True, "file": out_name, "url": url, "title": alt, "markdown": f"\n\n![{alt}]({url})\n\n"}

def _lb_supabase_post(path: str, payload: dict) -> dict:
    cfg_p = _LBPath(_lb_os.environ.get("LOCALAPPDATA", "")) / "LectureBrain" / "auth_config.json"
    if not cfg_p.exists(): cfg_p = BASE_DIR / "auth_config.json"
    if not cfg_p.exists(): return {"ok": False, "error": "Cloud auth not configured."}
    cfg = _lb_json.loads(cfg_p.read_text(encoding="utf-8"))
    url, key = str(cfg.get("supabase_url") or "").rstrip("/"), str(cfg.get("supabase_anon_key") or "").strip()
    if not url or not key: return {"ok": False, "error": "Cloud auth keys missing."}
    req = _lb_urlreq.Request(f"{url}{path}", data=_lb_json.dumps(payload).encode(), headers={"apikey": key, "Authorization": f"Bearer {key}", "Content-Type": "application/json"}, method="POST")
    try:
        with _lb_urlreq.urlopen(req, timeout=10) as resp: return {"ok": True, "status": resp.status}
    except Exception as exc: return {"ok": False, "error": str(exc)}

@app.post("/api/auth/forgot-password")
async def api_auth_forgot_password(request: _LBDiagRequest):
    try: body = await request.json()
    except Exception: body = {}
    email = str(body.get("email") or "").strip()
    if not email or "@" not in email: return {"ok": False, "error": "Enter a valid email address."}
    return _lb_supabase_post("/auth/v1/recover?redirect_to=https://lecturebrain.pages.dev/reset-password.html", {"email": email})

@app.post("/api/auth/resend-confirmation")
async def api_auth_resend_confirmation(request: _LBDiagRequest):
    try: body = await request.json()
    except Exception: body = {}
    email = str(body.get("email") or "").strip()
    if not email or "@" not in email: return {"ok": False, "error": "Enter a valid email address."}
    return _lb_supabase_post("/auth/v1/resend", {"type": "signup", "email": email, "options": {"emailRedirectTo": "https://lecturebrain.pages.dev/auth-confirmed.html"}})
# --- v1.1.0: Compress Engine & Offline Engine ---
@app.post("/api/condense")
def api_condense_notes(req: SessionActionRequest):
    from prompts import CONDENSE_PROMPT as _LB_CONDENSE_PROMPT
    p, sid = _resolve_md_path(req.session_id or None)
    if not p:
        return {"ok": False, "message": "Open a note chapter first before compressing."}
    try:
        full_md = p.read_text(encoding="utf-8", errors="ignore")
        if len(full_md.strip()) < 120:
            return {"ok": False, "message": "Note is already very short."}
        p.with_name("notes_pre_condense.md").write_text(full_md, encoding="utf-8")
        h1_match = re.search(r"^#\s+.*$", full_md, flags=re.M)
        h1_line = h1_match.group(0).strip() if h1_match else f"# {sid}"
        body = full_md[h1_match.end():].strip() if h1_match else full_md.strip()
        sections = re.split(r"(?m)(?=^###\s+)", body)
        chunks, cur = [], ""
        for sec in sections:
            if cur and len(cur) + len(sec) > 10500:
                chunks.append(cur.strip())
                cur = sec
            else:
                cur += ("\n\n" if cur else "") + sec
        if cur.strip():
            chunks.append(cur.strip())
        worker.log(f"Compressing notes ({len(full_md)} chars across {len(chunks)} part(s))...")
        parts = []
        for idx, ch in enumerate(chunks, 1):
            out_part = sanitize_markdown(worker.llm.generate(_LB_CONDENSE_PROMPT, f"HEADER: {h1_line}\nPART {idx}/{len(chunks)}:\n{ch}"))
            if out_part:
                out_part = re.sub(r"^#\s+.*\n?", "", out_part.strip(), count=1, flags=re.M).strip()
                parts.append(out_part)
        if not parts:
            return {"ok": False, "message": "AI returned an empty compressed sheet."}
        new_md = sanitize_markdown(h1_line + "\n\n" + "\n\n".join(parts) + "\n")
        if worker.memory and worker.session_id == sid:
            worker.memory.save_markdown(new_md)
        else:
            p.write_text(new_md, encoding="utf-8")
        _trigger_bg_sync()
        pct = max(1, round((1.0 - (len(new_md) / max(1, len(full_md)))) * 100))
        worker.log(f"Compressed notes cleanly ({len(full_md)} -> {len(new_md)} chars, ~{pct}% shorter).")
        return {"ok": True, "markdown": new_md, "before_chars": len(full_md), "after_chars": len(new_md), "saved_pct": pct}
    except Exception as exc:
        worker.log(f"Compress error: {exc}")
        return {"ok": False, "message": str(exc)}

@app.post("/api/condense/undo")
def api_condense_undo(req: SessionActionRequest):
    p, sid = _resolve_md_path(req.session_id or None)
    if not p:
        return {"ok": False, "message": "Open the compressed note first to undo."}
    bak = p.with_name("notes_pre_condense.md")
    if not bak.exists():
        return {"ok": False, "message": "No compress backup found for this note."}
    try:
        restored = sanitize_markdown(bak.read_text(encoding="utf-8", errors="ignore"))
        if worker.memory and worker.session_id == sid:
            worker.memory.save_markdown(restored)
        else:
            p.write_text(restored, encoding="utf-8")
        bak.unlink()
        _trigger_bg_sync()
        worker.log("Compress undone: original notes restored from backup.")
        return {"ok": True, "markdown": restored}
    except Exception as exc:
        return {"ok": False, "message": str(exc)}

@app.get("/api/local-ai/status")
def api_local_ai_status():
    import requests as _req
    url = str(config.get("ollama_url") or "http://127.0.0.1:11434").rstrip("/")
    cur_model = str(config.get("ollama_model") or "qwen2.5:3b")
    cur_mode = str(config.get("provider") or "hybrid").lower()
    try:
        resp = _req.get(f"{url}/api/tags", timeout=2.5)
        if resp.status_code == 200:
            models = [m.get("name", "") for m in (resp.json().get("models") or []) if m.get("name")]
            return {"ok": True, "running": True, "url": url, "models": models, "active_model": cur_model, "provider_mode": cur_mode}
    except Exception:
        pass
    return {"ok": True, "running": False, "url": url, "models": [], "active_model": cur_model, "provider_mode": cur_mode}

@app.post("/api/local-ai/use")
async def api_local_ai_use(request: _LBDiagRequest):
    try: body = await request.json()
    except Exception: body = {}
    mode = str(body.get("provider") or "local").strip().lower()
    if mode not in ("local", "hybrid", "cloud"):
        mode = "local"
    if mode == "local":
        mode = "ollama"
    model = str(body.get("model") or config.get("ollama_model") or "qwen2.5:3b").strip()[:80]
    config["provider"] = mode
    config["ollama_model"] = model
    try:
        CONFIG_PATH.write_text(json.dumps(config, indent=2), encoding="utf-8")
    except Exception:
        pass
    worker.llm.reload(config)
    return {"ok": True, "provider": mode, "model": model}
# --- v1.1.0 Direct A4 PDF Export Engine ---
@app.post("/api/export-pdf")
async def api_export_pdf(request: _LBDiagRequest):
    import pdf_engine as _lb_pdf
    try: body = await request.json()
    except Exception: body = {}
    sid = str(body.get("session_id") or "").strip()
    md_text = str(body.get("markdown") or "").strip()
    title = str(body.get("title") or "LectureBrain_Notes").strip()
    use_ink = True
    compact = bool(body.get("compact", True))
    p, resolved_sid = _resolve_md_path(sid or None)
    if p and p.exists():
        md_text = p.read_text(encoding="utf-8", errors="ignore")
        sid = resolved_sid or sid
    if not md_text:
        return _LBPlain("Open a chapter with notes first.", status_code=400)
    try:
        pdf_bytes = _lb_pdf.render_markdown_to_pdf(md_text, title=title, use_ink=use_ink, compact=compact, sessions_dir=SESSIONS_DIR, session_id=sid, base_dir=BASE_DIR)
        safe_name = _lb_re.sub(r"[^A-Za-z0-9 _-]+", "", title).strip() or "LectureBrain_Notes"
        disp = "attachment; filename=" + chr(34) + safe_name + ".pdf" + chr(34)
        worker.log(f"Exported native A4 PDF ({len(pdf_bytes)} bytes, ink={use_ink}, compact={compact})")
        return _LBDiagResponse(content=pdf_bytes, media_type="application/pdf", headers={"Content-Disposition": disp})
    except Exception as exc:
        worker.log(f"PDF Export error: {exc}")
        return _LBPlain(f"PDF render failed: {exc}", status_code=500)
# --- v1.2.0 Silent Auto-Updater Routes ---
@app.get("/api/auto-update/check")
async def api_auto_update_check(force: int = 0):
    import asyncio as _upd_aio, updater as _lb_upd
    return await _upd_aio.to_thread(_lb_upd.check_update, bool(force))
@app.post("/api/auto-update/start")
async def api_auto_update_start(request: _LBDiagRequest):
    import updater as _lb_upd
    try: body = await request.json()
    except Exception: body = {}
    return _lb_upd.start_update(str(body.get("download_url") or ""), str(body.get("sha256") or ""), str(body.get("version") or ""))
@app.get("/api/auto-update/status")
def api_auto_update_status():
    import updater as _lb_upd
    return _lb_upd.get_status()

# --- LB_PC_ADDONS_START ---
import traceback as _lba_tb
try:
    import sys as _lba_sys
    _lba_app_dir = APP_DIR if 'APP_DIR' in globals() else BASE_DIR
    _lba_base_dir = BASE_DIR if 'BASE_DIR' in globals() else _lba_app_dir
    if str(_lba_app_dir) not in _lba_sys.path:
        _lba_sys.path.insert(0, str(_lba_app_dir))
    from pc_addons import register_pc_addons as _register_pc_addons
    _lba_before = len(app.router.routes)
    _register_pc_addons(
        app, _lba_app_dir, _lba_base_dir, CONFIG_PATH, SESSIONS_DIR,
        auth, worker, _resolve_md_path, sanitize_markdown
    )
    _lba_added = list(app.router.routes[_lba_before:])
    if _lba_added:
        del app.router.routes[_lba_before:]
        _lba_pos = next(
            (i for i, _rt in enumerate(app.router.routes)
             if type(_rt).__name__ == "Mount" and getattr(_rt, "path", None) in ("", "/")),
            len(app.router.routes),
        )
        app.router.routes[_lba_pos:_lba_pos] = _lba_added
    print(f"[PC_ADDONS] Registered {len(_lba_added)} routes (hoisted before root mount)", flush=True)
except Exception as _lba_err:
    print(f"[PC_ADDONS_ERR] {_lba_err}", flush=True)
    _lba_tb.print_exc()
# --- LB_PC_ADDONS_END ---
