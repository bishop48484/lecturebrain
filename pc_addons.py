"""LectureBrain PC Parity Addons (Ask Cortex, Profile, Cloud Sync, Formula Vault, Import PDF, Walk Mode, Mistakes & Revision Radar)."""
from __future__ import annotations

import base64
import asyncio
import mimetypes
import subprocess
import tempfile
import threading
import uuid
import json
import os
import re
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Tuple

from fastapi import APIRouter, FastAPI, Request
from fastapi.responses import FileResponse, JSONResponse

_MODELS_CACHE: Dict[str, Any] = {"key": "", "ts": 0.0, "models": []}


def _read_json(path: Path, default: Any) -> Any:
    try:
        if path.exists():
            return json.loads(path.read_text(encoding="utf-8", errors="ignore"))
    except Exception:
        pass
    return default


def _write_json(path: Path, data: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def _http_json(
    url: str,
    method: str = "GET",
    headers: Optional[Dict[str, str]] = None,
    payload: Optional[Any] = None,
    timeout: int = 45,
) -> Tuple[int, Any]:
    """HTTP JSON client with heavy-load transient retry & jitter backoff (429/5xx)."""
    import random as _lba_retry_backoff
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    hdrs = dict(headers or {})
    if data is not None and "Content-Type" not in hdrs:
        hdrs["Content-Type"] = "application/json"
    last_code, last_body = 0, {"error": "Network unreachable"}
    max_attempts = 3 if method.upper() in ("GET", "POST") else 1
    for attempt in range(max_attempts):
        req = urllib.request.Request(url, data=data, headers=hdrs, method=method)
        try:
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                raw = resp.read().decode("utf-8", errors="ignore")
                try:
                    return resp.status, (json.loads(raw) if raw.strip() else {})
                except Exception:
                    return resp.status, raw
        except urllib.error.HTTPError as he:
            raw = he.read().decode("utf-8", errors="ignore") if he.fp else ""
            try:
                parsed = json.loads(raw) if raw.strip() else {"error": str(he)}
            except Exception:
                parsed = {"error": raw or str(he)}
            last_code, last_body = he.code, parsed
            if he.code in (429, 500, 502, 503, 504) and attempt < max_attempts - 1:
                ra = 0.0
                try:
                    ra = float((he.headers or {}).get("Retry-After") or 0)
                except Exception:
                    ra = 0.0
                delay = min(8.0, max(ra, (1.4 * (2 ** attempt)) + _lba_retry_backoff.uniform(0.15, 0.6)))
                time.sleep(delay)
                continue
            return he.code, parsed
        except Exception as exc:
            last_code, last_body = 0, {"error": str(exc)}
            if attempt < max_attempts - 1:
                time.sleep((1.2 * (2 ** attempt)) + _lba_retry_backoff.uniform(0.1, 0.45))
                continue
            return 0, {"error": str(exc)}
    return last_code, last_body


def _get_api_keys(config_path: Path) -> Dict[str, str]:
    cfg = _read_json(config_path, {})
    ak = cfg.get("api_keys") if isinstance(cfg.get("api_keys"), dict) else {}
    gemini = str(ak.get("gemini") or cfg.get("gemini_api_key") or os.environ.get("GEMINI_API_KEY") or "").strip()
    groq = str(ak.get("groq") or os.environ.get("GROQ_API_KEY") or "").strip()
    openrouter = str(ak.get("openrouter") or os.environ.get("OPENROUTER_API_KEY") or "").strip()
    return {"gemini": gemini, "groq": groq, "openrouter": openrouter}


def _discover_gemini_models(api_key: str) -> List[str]:
    now = time.time()
    if _MODELS_CACHE["key"] == api_key and (now - _MODELS_CACHE["ts"]) < 600 and _MODELS_CACHE["models"]:
        return list(_MODELS_CACHE["models"])
    code, data = _http_json(
        f"https://generativelanguage.googleapis.com/v1beta/models?key={urllib.parse.quote(api_key)}",
        timeout=12,
    )
    out: List[str] = []
    if code == 200 and isinstance(data, dict):
        for m in data.get("models") or []:
            nm = str(m.get("name") or "").replace("models/", "")
            meth = m.get("supportedGenerationMethods") or []
            if "generateContent" not in meth or not nm:
                continue
            if re.search(r"embedding|imagen|tts|aqa|veo|lyria|robotics|computer-use|image-generation|customtools", nm, re.I):
                continue
            out.append(nm)
    _MODELS_CACHE.update({"key": api_key, "ts": now, "models": out})
    return list(out)


def _call_gemini_or_backup(
    config_path: Path,
    prompt: str,
    extra_parts: Optional[List[Dict[str, Any]]] = None,
    mode: str = "smart",
    temperature: float = 0.35,
    fallback_worker: Any = None,
) -> str:
    keys = _get_api_keys(config_path)
    gkey = keys["gemini"]
    parts: List[Dict[str, Any]] = [{"text": prompt}]
    if extra_parts:
        parts.extend(extra_parts)

    last_err = "Connect a Gemini or Groq key in Settings first."
    if gkey:
        try:
            discovered = _discover_gemini_models(gkey)
        except Exception:
            discovered = []
        if mode == "smart":
            pref = [
                "gemini-3-flash-preview",
                "gemini-3.1-pro-preview",
                "gemini-pro-latest",
                "gemma-4-31b-it",
                "gemini-flash-latest",
                "gemini-flash-lite-latest",
            ]
        else:
            pref = [
                "gemini-flash-lite-latest",
                "gemini-3-flash-preview",
                "gemini-flash-latest",
                "gemini-pro-latest",
                "gemma-4-31b-it",
            ]
        cands: List[str] = []
        for m in pref:
            if not discovered or m in discovered:
                cands.append(m)
        for m in discovered:
            if re.search(r"2\.(0|5)|customtools", m, re.I):
                continue
            if m not in cands and len(cands) < 8:
                cands.append(m)
        if not cands:
            cands = ["gemini-flash-lite-latest"]

        payload = {
            "contents": [{"role": "user", "parts": parts}],
            "generationConfig": {"temperature": temperature},
        }
        for model in cands:
            ep = f"https://generativelanguage.googleapis.com/v1beta/models/{urllib.parse.quote(model)}:generateContent?key={urllib.parse.quote(gkey)}"
            try:
                code, resp = _http_json(ep, method="POST", payload=payload, timeout=40)
            except Exception as exc:
                last_err = f"Timeout/network: {exc}"
                continue
            if 200 <= code < 300 and isinstance(resp, dict):
                c0 = (resp.get("candidates") or [{}])[0]
                rparts = (c0.get("content") or {}).get("parts") or []
                txt = "".join(str(p.get("text") or "") for p in rparts).strip()
                if txt:
                    return txt
            elif code in (401, 403):
                raise RuntimeError("Invalid Gemini API key — please check Settings.")
            elif code == 429:
                last_err = "Free AI rate limit reached — retrying backup."
            else:
                last_err = f"AI busy (HTTP {code})"

    # Text fallback to Groq / OpenRouter / existing worker LLM
    has_binary = bool(extra_parts)
    if not has_binary and keys["groq"]:
        code, resp = _http_json(
            "https://api.groq.com/openai/v1/chat/completions",
            method="POST",
            headers={"Authorization": f"Bearer {keys['groq']}"},
            payload={
                "model": "llama-3.3-70b-versatile",
                "messages": [{"role": "user", "content": prompt}],
                "temperature": temperature,
            },
            timeout=35,
        )
        if 200 <= code < 300 and isinstance(resp, dict):
            txt = str((((resp.get("choices") or [{}])[0].get("message") or {}).get("content") or "")).strip()
            if txt:
                return txt

    if not has_binary and keys["openrouter"]:
        code, resp = _http_json(
            "https://openrouter.ai/api/v1/chat/completions",
            method="POST",
            headers={"Authorization": f"Bearer {keys['openrouter']}"},
            payload={
                "model": "meta-llama/llama-3.3-70b-instruct:free",
                "messages": [{"role": "user", "content": prompt}],
                "temperature": temperature,
            },
            timeout=35,
        )
        if 200 <= code < 300 and isinstance(resp, dict):
            txt = str((((resp.get("choices") or [{}])[0].get("message") or {}).get("content") or "")).strip()
            if txt:
                return txt

    if not has_binary and fallback_worker is not None and getattr(fallback_worker, "llm", None) is not None:
        try:
            txt = str(fallback_worker.llm.generate("You are Cortex, an expert academic tutor.", prompt) or "").strip()
            if txt:
                return txt
        except Exception:
            pass

    raise RuntimeError(last_err)


def _extract_subject_chapter(sid: str, md: str) -> Tuple[str, str]:
    for line in md.splitlines()[:12]:
        s = line.strip()
        if s.startswith("# "):
            hdr = s[2:].strip()
            for sep in ("|", "—", " - ", ":"):
                if sep in hdr:
                    a, b = hdr.split(sep, 1)
                    if a.strip() and b.strip():
                        return a.strip()[:60], b.strip()[:90]
            return "Study", hdr[:90]
    cleaned = re.sub(r"^\d{8}_\d{6}_", "", sid).replace("_", " ").strip()
    return "Study", (cleaned or sid)[:90]


def _load_supabase_ctx(base_dir: Path, app_dir: Path) -> Tuple[str, str, Dict[str, Any], Path]:
    ac = _read_json(base_dir / "auth_config.json", {})
    if not ac.get("supabase_url"):
        ac = _read_json(app_dir / "auth_config.json", {})
    url = str(ac.get("supabase_url") or "").strip().rstrip("/")
    key = str(ac.get("supabase_anon_key") or "").strip()
    sess_path = base_dir / "user_session.json"
    sess = _read_json(sess_path, {})
    return url, key, sess, sess_path


def _refresh_sb_session(url: str, key: str, sess: Dict[str, Any], sess_path: Path) -> Dict[str, Any]:
    rt = str(sess.get("refresh_token") or "").strip()
    if not (url and key and rt):
        return sess
    code, data = _http_json(
        f"{url}/auth/v1/token?grant_type=refresh_token",
        method="POST",
        headers={"apikey": key},
        payload={"refresh_token": rt},
        timeout=15,
    )
    if 200 <= code < 300 and isinstance(data, dict) and data.get("access_token"):
        sess["access_token"] = data["access_token"]
        if data.get("refresh_token"):
            sess["refresh_token"] = data["refresh_token"]
        u = data.get("user") or {}
        if u.get("id"):
            sess["id"] = u["id"]
        _write_json(sess_path, sess)
    return sess


def _sb_req(
    url: str,
    key: str,
    sess: Dict[str, Any],
    sess_path: Path,
    path_and_q: str,
    method: str = "GET",
    payload: Any = None,
    extra_headers: Optional[Dict[str, str]] = None,
) -> Tuple[int, Any]:
    tok = str(sess.get("access_token") or "").strip()
    hdrs = {"apikey": key, "Authorization": f"Bearer {tok}"}
    if extra_headers:
        hdrs.update(extra_headers)
    code, res = _http_json(url + path_and_q, method=method, headers=hdrs, payload=payload, timeout=25)
    if code == 401 and sess.get("refresh_token"):
        sess = _refresh_sb_session(url, key, sess, sess_path)
        tok2 = str(sess.get("access_token") or "").strip()
        if tok2:
            hdrs["Authorization"] = f"Bearer {tok2}"
            code, res = _http_json(url + path_and_q, method=method, headers=hdrs, payload=payload, timeout=25)
    return code, res




def _load_tombstones(base_dir: Path) -> List[str]:
    arr = _read_json(base_dir / "deleted_sessions.json", [])
    return [str(x) for x in arr if x] if isinstance(arr, list) else []


def _save_tombstones(base_dir: Path, ids: List[str]) -> None:
    uniq = sorted(set(str(x) for x in ids if x))[-500:]
    _write_json(base_dir / "deleted_sessions.json", uniq)


def tombstone_and_delete_cloud(base_dir: Path, app_dir: Path, sid: str) -> Dict[str, Any]:
    safe = re.sub(r"[^A-Za-z0-9_-]+", "_", str(sid or "").strip())
    if not safe:
        return {"ok": False}
    tombs = _load_tombstones(base_dir)
    if safe not in tombs:
        tombs.append(safe)
        _save_tombstones(base_dir, tombs)
    mp = base_dir / "addons_meta.json"
    meta = _read_json(mp, {})
    if isinstance(meta, dict) and safe in meta:
        meta.pop(safe, None)
        _write_json(mp, meta)
    url, key, sess, sess_path = _load_supabase_ctx(base_dir, app_dir)
    if url and key and sess.get("access_token") and sess.get("id"):
        uid = urllib.parse.quote(str(sess["id"]), safe="")
        q_sid = urllib.parse.quote(safe, safe="")
        for ep in (
            f"/rest/v1/lb_cloud_notes?id=eq.{q_sid}&user_id=eq.{uid}",
            f"/rest/v1/lecture_notes?session_id=eq.{q_sid}&user_id=eq.{uid}",
        ):
            try:
                _sb_req(url, key, sess, sess_path, ep, method="DELETE")
            except Exception:
                pass
    return {"ok": True, "tombstoned": safe}


def _sanitize_svg(raw_text: str) -> str:
    txt = str(raw_text or "").strip()
    m = re.search(r"<svg\b[\s\S]*?</svg>", txt, re.I)
    if not m:
        return ""
    svg = m.group(0)
    svg = re.sub(r"<script\b[\s\S]*?</script>", "", svg, flags=re.I)
    svg = re.sub(r"<foreignObject\b[\s\S]*?</foreignObject>", "", svg, flags=re.I)
    svg = re.sub(r"""\son[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)""", "", svg, flags=re.I)
    svg = re.sub(r"""(?:xlink:)?href\s*=\s*["']\s*(?:javascript:|https?:|data:)[^"']*["']""", "", svg, flags=re.I)
    if "xmlns=" not in svg.split(">", 1)[0]:
        svg = re.sub(r"<svg\b", '<svg xmlns="http://www.w3.org/2000/svg"', svg, count=1, flags=re.I)
    if "viewBox=" not in svg.split(">", 1)[0]:
        svg = re.sub(r"<svg\b", '<svg viewBox="0 0 720 420"', svg, count=1, flags=re.I)
    return svg.strip()






def _safe_uid_folder(uid: str) -> str:
    return re.sub(r"[^A-Za-z0-9_-]+", "_", str(uid or "").strip())[:64]


def _stash_workspace(base_dir: Path, sessions_dir: Path, owner_uid: str) -> None:
    import shutil as _sh
    safe = _safe_uid_folder(owner_uid)
    if not safe:
        return
    vault = base_dir / "accounts" / safe
    v_sess = vault / "sessions"
    if v_sess.exists():
        _sh.rmtree(v_sess, ignore_errors=True)
    vault.mkdir(parents=True, exist_ok=True)
    if sessions_dir.exists():
        _sh.copytree(sessions_dir, v_sess, dirs_exist_ok=True)
    for fn in ("profile.json", "addons_meta.json", "mistakes.json", "deleted_sessions.json"):
        src = base_dir / fn
        if src.exists():
            _sh.copy2(src, vault / fn)


def _clear_active_workspace(base_dir: Path, sessions_dir: Path) -> None:
    import shutil as _sh
    if sessions_dir.exists():
        for ch in list(sessions_dir.iterdir()):
            try:
                if ch.is_dir():
                    _sh.rmtree(ch, ignore_errors=True)
                else:
                    ch.unlink(missing_ok=True)
            except Exception:
                pass
    for fn in ("profile.json", "addons_meta.json", "mistakes.json", "deleted_sessions.json"):
        try:
            (base_dir / fn).unlink(missing_ok=True)
        except Exception:
            pass


def switch_account_workspace(base_dir: Path, config_path: Path, sessions_dir: Path, new_uid: str) -> bool:
    """Isolate local sessions per account so switching/creating an account NEVER leaks old notes."""
    import shutil as _sh
    owner_file = base_dir / "active_account.json"
    cur_owner = str(_read_json(owner_file, {}).get("uid") or "").strip()
    new_uid = str(new_uid or "").strip()
    if cur_owner == new_uid:
        return False

    # 1. Stash previous account's local workspace safely (if it belonged to a real account)
    if cur_owner:
        _stash_workspace(base_dir, sessions_dir, cur_owner)

    # 2. Clear active workspace cleanly so zero notes leak to the next user
    _clear_active_workspace(base_dir, sessions_dir)

    # 3. Restore new account's stashed workspace if they logged in on this PC before
    restored = False
    if new_uid:
        vault = base_dir / "accounts" / _safe_uid_folder(new_uid)
        if vault.exists():
            v_sess = vault / "sessions"
            if v_sess.exists():
                _sh.copytree(v_sess, sessions_dir, dirs_exist_ok=True)
            for fn in ("profile.json", "addons_meta.json", "mistakes.json", "deleted_sessions.json"):
                if (vault / fn).exists():
                    _sh.copy2(vault / fn, base_dir / fn)
            restored = True
        else:
            # Brand-new account on this PC -> reset onboarding wizard flag so 3-step guide + tour run cleanly!
            cfg = _read_json(config_path, {})
            if isinstance(cfg, dict):
                cfg["onboarding_complete"] = False
                _write_json(config_path, cfg)

    _write_json(owner_file, {"uid": new_uid, "switched_at": int(time.time() * 1000), "restored": restored})
    return True


def clear_local_account_state(
    base_dir: Path,
    app_dir: Path,
    config_path: Path,
    sessions_dir: Path,
    wipe_data: bool = False,
) -> Dict[str, Any]:
    import shutil as _sh
    url, key, sess, sess_path = _load_supabase_ctx(base_dir, app_dir)
    # Revoke Supabase session best-effort
    if url and key and sess.get("access_token"):
        try:
            if wipe_data and sess.get("id"):
                uid = urllib.parse.quote(str(sess["id"]), safe="")
                for ep in (
                    f"/rest/v1/lb_cloud_notes?user_id=eq.{uid}",
                    f"/rest/v1/lecture_notes?user_id=eq.{uid}",
                ):
                    try:
                        _sb_req(url, key, sess, sess_path, ep, method="DELETE")
                    except Exception:
                        pass
            _sb_req(url, key, sess, sess_path, "/auth/v1/logout", method="POST", payload={})
        except Exception:
            pass
    prev_uid = str(sess.get("id") or _read_json(base_dir / "active_account.json", {}).get("uid") or "").strip()
    if not wipe_data and prev_uid:
        _stash_workspace(base_dir, sessions_dir, prev_uid)
    elif wipe_data and prev_uid:
        _sh.rmtree(base_dir / "accounts" / _safe_uid_folder(prev_uid), ignore_errors=True)
    _clear_active_workspace(base_dir, sessions_dir)
    _write_json(base_dir / "active_account.json", {"uid": "", "switched_at": int(time.time() * 1000)})
    try:
        (base_dir / "user_session.json").unlink(missing_ok=True)
    except Exception:
        pass
    if wipe_data:
        for fn in ("addons_meta.json", "mistakes.json", "deleted_sessions.json"):
            try:
                (base_dir / fn).unlink(missing_ok=True)
            except Exception:
                pass
        if sessions_dir and sessions_dir.exists():
            for child in list(sessions_dir.iterdir()):
                try:
                    if child.is_dir():
                        _sh.rmtree(child, ignore_errors=True)
                    else:
                        child.unlink(missing_ok=True)
                except Exception:
                    pass
        # Reset onboarding_complete so a fresh account runs the 3-step login wizard cleanly
        cfg = _read_json(config_path, {})
        if isinstance(cfg, dict):
            cfg["onboarding_complete"] = False
            _write_json(config_path, cfg)
    return {"ok": True, "wiped": wipe_data}


def _http_bytes(url: str, timeout: int = 18) -> Tuple[int, bytes, str]:
    req = urllib.request.Request(
        url,
        headers={"User-Agent": "LectureBrain/1.4 (Educational Study App; https://lecturebrain.pages.dev)"},
        method="GET",
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            ctype = str(resp.headers.get("Content-Type") or "").split(";")[0].strip().lower()
            return resp.status, resp.read(), ctype
    except urllib.error.HTTPError as he:
        return he.code, b"", ""
    except Exception:
        return 0, b"", ""


def _search_wikimedia_diagram(query: str) -> Optional[Dict[str, Any]]:
    q_clean = re.sub(r"[^A-Za-z0-9\s\-+()]", " ", str(query or "")).strip()
    if not q_clean:
        return None
    stop = {"the","a","an","of","in","on","at","to","for","with","and","or","its","their","by","from","cross","section","diagram","showing","labeled","labelled","detailed","simple","human","structure","surrounding","draw","make","please"}
    core = [w for w in re.findall(r"[A-Za-z0-9]+", q_clean.lower()) if len(w) > 2 and w not in stop]
    queries = []
    if len(q_clean.split()) <= 5:
        queries.extend([q_clean + " diagram", q_clean])
    if len(core) >= 2:
        queries.append(" ".join(core[:3]) + " diagram")
        queries.append(" ".join(core[:2]))
    if core:
        queries.append(core[0] + " diagram")
    queries = list(dict.fromkeys(q.strip() for q in queries if q.strip()))
    for q_try in queries:
        qs = urllib.parse.urlencode({
            "action": "query",
            "generator": "search",
            "gsrnamespace": "6",
            "gsrlimit": "12",
            "gsrsearch": q_try,
            "prop": "imageinfo",
            "iiprop": "url|mime|size",
            "iiurlwidth": "1100",
            "format": "json",
        })
        code, data = _http_json(
            "https://commons.wikimedia.org/w/api.php?" + qs,
            headers={"User-Agent": "LectureBrain/1.4 (Educational Study App; https://lecturebrain.pages.dev)"},
            timeout=15,
        )
        if code != 200 or not isinstance(data, dict):
            continue
        pages = ((data.get("query") or {}).get("pages") or {}).values()
        best = None
        best_score = -999
        for pg in pages:
            title = str(pg.get("title") or "")
            tl = title.lower()
            ii_list = pg.get("imageinfo") or []
            if not ii_list:
                continue
            ii = ii_list[0]
            mime = str(ii.get("mime") or "").lower()
            if not (mime.startswith("image/svg") or mime in ("image/png", "image/jpeg")):
                continue
            # Filter out non-English or irrelevant files
            if re.search(r"[-_\s](fr|de|es|ru|ar|zh|ja|ko|pt|it|pl|nl|tr|uk|he|fa|hi|ta|te|bn|ca|cs|sv|hu|ro|vi)\.(svg|png|jpg)$", tl):
                continue
            if any(bad in tl for bad in ("logo", "icon", "flag", "map_of", "coat_of_arms", "portrait", "photo", "statue", "stamp", "coin")):
                continue
            w = int(ii.get("width") or 0)
            h = int(ii.get("height") or 0)
            if w and h and (w < 240 or h < 180):
                continue
            score = 0
            if "svg" in mime:
                score += 35
            elif mime == "image/png":
                score += 20
            if any(k in tl for k in ("diagram", "scheme", "schematic", "anatomy", "structure", "labeled", "labelled", "cycle", "cross_section")):
                score += 25
            if re.search(r"[-_\s]en\.(svg|png)$", tl):
                score += 20
            if any(k in tl for k in ("unlabeled", "blank", "no_labels", "unlabelled", "mute", "numbered")):
                score -= 22
            if "openstax" in tl or "baus" in tl or "cnxx" in tl or "gray" in tl:
                score += 18
            # Boost matching query words
            for tok in re.findall(r"[a-z]{3,}", q_clean.lower()):
                if tok in tl:
                    score += 8
            if score > best_score:
                best_score = score
                best = (title, ii, mime)
        if best and best_score >= 18:
            title, ii, mime = best
            dl_url = str(ii.get("thumburl") or ii.get("url") or "").strip()
            if not dl_url:
                continue
            sc, raw_b, ctype = _http_bytes(dl_url, timeout=18)
            if sc == 200 and raw_b and len(raw_b) < 6_000_000:
                if "svg" in ctype or dl_url.lower().endswith(".svg"):
                    svg_txt = _sanitize_svg(raw_b.decode("utf-8", errors="ignore"))
                    if svg_txt:
                        clean_title = re.sub(r"^File:", "", title, flags=re.I)
                        clean_title = re.sub(r"\.[^.]+$", "", clean_title).replace("_", " ").strip()
                        return {
                            "title": clean_title[:70],
                            "svg": svg_txt,
                            "image_data_url": "",
                            "data_url": "data:image/svg+xml;base64," + base64.b64encode(svg_txt.encode("utf-8")).decode("ascii"),
                            "source_label": "Verified Textbook Atlas (Wikimedia Commons)",
                        }
                else:
                    real_mime = ctype if ctype.startswith("image/") else "image/png"
                    d_url = f"data:{real_mime};base64," + base64.b64encode(raw_b).decode("ascii")
                    clean_title = re.sub(r"^File:", "", title, flags=re.I)
                    clean_title = re.sub(r"\.[^.]+$", "", clean_title).replace("_", " ").strip()
                    return {
                        "title": clean_title[:70],
                        "svg": "",
                        "image_data_url": d_url,
                        "data_url": d_url,
                        "source_label": "Verified Textbook Atlas (Wikimedia Commons)",
                    }
    return None


def register_pc_addons(
    app: FastAPI,
    app_dir: Path,
    base_dir: Path,
    config_path: Path,
    sessions_dir: Path,
    auth_mgr: Any,
    worker: Any,
    resolve_md_path: Callable[[Optional[str]], Tuple[Optional[Path], Optional[str]]],
    sanitize_markdown: Callable[[str], str],
) -> None:
    # Direct app route registration
    profile_path = base_dir / "profile.json"
    meta_path = base_dir / "addons_meta.json"
    mistakes_path = base_dir / "mistakes.json"

    def load_meta() -> Dict[str, Dict[str, Any]]:
        d = _read_json(meta_path, {})
        return d if isinstance(d, dict) else {}

    def save_meta(d: Dict[str, Dict[str, Any]]) -> None:
        _write_json(meta_path, d)

    def list_local_sessions() -> List[Dict[str, Any]]:
        meta = load_meta()
        out: List[Dict[str, Any]] = []
        if not sessions_dir.exists():
            return out
        for d in sessions_dir.iterdir():
            if not d.is_dir():
                continue
            md_p = d / "notes.md"
            if not md_p.exists():
                continue
            sid = d.name
            md = md_p.read_text(encoding="utf-8", errors="ignore")
            m = meta.get(sid) or {}
            subj, chap = _extract_subject_chapter(sid, md)
            if m.get("subject"):
                subj = str(m["subject"])
            if m.get("chapter"):
                chap = str(m["chapter"])
            mtime_ms = int(md_p.stat().st_mtime * 1000)
            out.append({
                "id": sid,
                "path": md_p,
                "subject": subj,
                "chapter": chap,
                "markdown": md,
                "pinned": bool(m.get("pinned", False)),
                "review_stage": int(m.get("review_stage", 0)),
                "next_review_at": int(m.get("next_review_at", mtime_ms + 86400000)),
                "updated_at": max(mtime_ms, int(m.get("updated_at", 0))),
            })
        out.sort(key=lambda x: (not x["pinned"], -x["updated_at"]))
        return out

    # Serve modular frontend files directly (works in source & PyInstaller builds)
    @app.get("/addons.css")
    def serve_addons_css():
        return FileResponse(app_dir / "ui" / "addons.css", media_type="text/css")

    @app.get("/addons.js")
    def serve_addons_js():
        return FileResponse(app_dir / "ui" / "addons.js", media_type="application/javascript")


    # 0. NATIVE WINDOWS FILE PICKER (Bypasses WebView2 blocked <input type="file"> dialogs)
    _pick_lock = threading.Lock()
    _picked_pdfs: Dict[str, Path] = {}

    def _open_native_picker(kind: str) -> Dict[str, Any]:
        if kind == "probe":
            return {"ok": True, "native_picker": True}
        if not _pick_lock.acquire(blocking=False):
            return {"ok": False, "busy": True, "message": "File picker is already open."}
        tmp_path: Optional[Path] = None
        try:
            fd, tmp_name = tempfile.mkstemp(prefix="lb_pick_", suffix=".txt")
            os.close(fd)
            tmp_path = Path(tmp_name)
            if kind == "pdf":
                flt = "PDF Files (*.pdf)|*.pdf|All Files (*.*)|*.*"
                title = "Select Class Notes PDF"
            else:
                flt = "Image Files (*.png;*.jpg;*.jpeg;*.webp;*.bmp;*.gif)|*.png;*.jpg;*.jpeg;*.webp;*.bmp;*.gif|All Files (*.*)|*.*"
                title = "Select Image"
            out_esc = str(tmp_path).replace("'", "''")
            flt_esc = flt.replace("'", "''")
            ttl_esc = title.replace("'", "''")
            ps_code = (
                "Add-Type -AssemblyName System.Windows.Forms; "
                "Add-Type -AssemblyName System.Drawing; "
                "[System.Windows.Forms.Application]::EnableVisualStyles(); "
                "$f = New-Object System.Windows.Forms.Form; "
                "$f.TopMost = $true; $f.ShowInTaskbar = $false; "
                "$f.FormBorderStyle = 'None'; $f.Size = New-Object System.Drawing.Size(1,1); "
                "$f.StartPosition = 'CenterScreen'; $f.Opacity = 0.0; "
                "$f.Show(); $f.Activate(); $f.BringToFront(); "
                "$d = New-Object System.Windows.Forms.OpenFileDialog; "
                f"$d.Title = '{ttl_esc}'; "
                f"$d.Filter = '{flt_esc}'; "
                "$d.Multiselect = $false; "
                "$d.RestoreDirectory = $true; "
                "$res = $d.ShowDialog($f); "
                "$f.Close(); $f.Dispose(); "
                "if ($res -eq [System.Windows.Forms.DialogResult]::OK -and $d.FileName) { "
                f"[System.IO.File]::WriteAllText('{out_esc}', $d.FileName, [System.Text.UTF8Encoding]::new($false)) "
                "}"
            )
            cflags = getattr(subprocess, "CREATE_NO_WINDOW", 0)
            subprocess.run(
                ["powershell.exe", "-NoProfile", "-STA", "-ExecutionPolicy", "Bypass", "-Command", ps_code],
                creationflags=cflags,
                timeout=180,
                check=False,
            )
            chosen_str = tmp_path.read_text(encoding="utf-8", errors="ignore").strip()
            if not chosen_str:
                return {"ok": False, "cancelled": True}
            chosen = Path(chosen_str)
            if not chosen.exists() or not chosen.is_file():
                return {"ok": False, "message": "Selected file could not be opened."}
            size_b = chosen.stat().st_size
            if size_b > 15 * 1024 * 1024:
                return {"ok": False, "message": "Please select a file under 15 MB."}
            if kind == "pdf":
                tok = uuid.uuid4().hex
                _picked_pdfs[tok] = chosen
                return {
                    "ok": True,
                    "kind": "pdf",
                    "pdf_token": tok,
                    "name": chosen.name,
                    "size_mb": round(size_b / (1024 * 1024), 2),
                }
            raw = chosen.read_bytes()
            mime = mimetypes.guess_type(chosen.name)[0] or "image/jpeg"
            if not mime.startswith("image/"):
                mime = "image/jpeg"
            b64 = base64.b64encode(raw).decode("ascii")
            return {
                "ok": True,
                "kind": "image",
                "name": chosen.name,
                "mime": mime,
                "data_url": f"data:{mime};base64,{b64}",
                "size_mb": round(size_b / (1024 * 1024), 2),
            }
        except subprocess.TimeoutExpired:
            return {"ok": False, "cancelled": True, "message": "File picker timed out."}
        except Exception as exc:
            return {"ok": False, "message": f"File picker error: {exc}"}
        finally:
            if tmp_path and tmp_path.exists():
                try:
                    tmp_path.unlink()
                except Exception:
                    pass
            _pick_lock.release()

    @app.post("/api/addons/pick-file")
    async def api_pick_file(request: Request):
        try:
            body = await request.json()
        except Exception:
            body = {}
        kind = str(body.get("kind") or "image").strip().lower()
        return await asyncio.to_thread(_open_native_picker, kind)

    # 1. PROFILE (GET/SAVE + PFP + STATS + SUPABASE METADATA SYNC)
    @app.post("/api/addons/profile/get")
    def api_profile_get():
        sess = _read_json(base_dir / "user_session.json", {})
        cur_uid = str(sess.get("id") or "").strip()
        switched = False
        if cur_uid:
            switched = switch_account_workspace(base_dir, config_path, sessions_dir, cur_uid)
        prof = _read_json(profile_path, {})
        items = list_local_sessions()
        now_ms = int(time.time() * 1000)
        due_cnt = sum(1 for x in items if x["next_review_at"] and now_ms >= x["next_review_at"])
        mistakes = _read_json(mistakes_path, [])
        return {
            "ok": True,
            "profile": {
                "name": prof.get("name") or sess.get("name") or "Student",
                "goal": prof.get("goal") or "",
                "email": prof.get("email") or sess.get("email") or "",
                "phone": prof.get("phone") or "",
                "avatar": prof.get("avatar") or sess.get("avatar_url") or "",
            },
            "stats": {
                "chapters": len(items),
                "pinned": sum(1 for x in items if x["pinned"]),
                "due": due_cnt,
                "mistakes": len(mistakes) if isinstance(mistakes, list) else 0,
            },
            "logged_in": bool(sess.get("access_token") and sess.get("id")),
            "workspace_switched": switched,
            "user_id": cur_uid,
        }

    @app.post("/api/addons/profile/save")
    async def api_profile_save(request: Request):
        body = await request.json()
        prof = _read_json(profile_path, {})
        for k in ("name", "goal", "email", "phone"):
            if k in body:
                prof[k] = str(body.get(k) or "").strip()[:140]
        if "avatar" in body:
            av = str(body.get("avatar") or "")
            if av == "" or av.startswith("data:image/") or av.startswith("https://"):
                prof["avatar"] = av[:350000]
        _write_json(profile_path, prof)

        # Mirror display name into local user_session.json & Supabase user_metadata
        url, key, sess, sess_path = _load_supabase_ctx(base_dir, app_dir)
        if sess.get("id"):
            if prof.get("name"):
                sess["name"] = prof["name"]
                _write_json(sess_path, sess)
            if url and key and sess.get("access_token"):
                try:
                    _sb_req(
                        url, key, sess, sess_path, "/auth/v1/user", method="PUT",
                        payload={"data": {"name": prof.get("name", ""), "full_name": prof.get("name", ""), "goal": prof.get("goal", ""), "phone": prof.get("phone", "")}},
                    )
                except Exception:
                    pass
        return {"ok": True, "profile": prof}

    # 2. ASK CORTEX (STANDALONE FULL-KNOWLEDGE ENGINE + SNAP-A-DOUBT + SAVE TO CHAPTER)
    @app.post("/api/addons/cortex")
    async def api_ask_cortex(request: Request):
        body = await request.json()
        q = str(body.get("question") or "").strip()[:1200]
        img_b64 = str(body.get("image_base64") or "").strip()
        img_mime = str(body.get("image_mime") or "image/jpeg").strip()
        sid = str(body.get("session_id") or "").strip()
        if not q and not img_b64:
            return {"ok": False, "answer": "Type a question or paste a screenshot (Ctrl+V)."}

        ctx_line = ""
        if sid:
            p, real_sid = resolve_md_path(sid)
            if p and p.exists():
                subj, chap = _extract_subject_chapter(real_sid or sid, p.read_text(encoding="utf-8", errors="ignore")[:600])
                ctx_line = f"Current study context: {subj} - {chap}.\n"

        prompt = (
            "You are Cortex, the AI Study Tutor & Windows App Guide built into LectureBrain for Windows PC.\nALLOWED SCOPE (STRICT — ONLY THESE TWO AREAS):\n1. ACADEMICS & STUDY: Answer ANY academic doubt across all subjects (Physics, Chemistry, Maths, Biology, CS/AI/ML, Engineering, Medicine, Economics, Commerce, History, Literature, Languages, competitive & board exams) — inside OR outside the current chapter notes. Explain concepts, derive formulas in LaTeX ($...$ or $$...$$), solve attached numerical/diagram screenshots step-by-step, and clarify diagrams clearly.\n2. HOW TO USE LECTUREBRAIN (WINDOWS PC ONLY — give concise PC steps only; NEVER list Android/mobile steps unless the user explicitly asks about mobile):\n   - Live Lecture Capture: Enter Subject & Chapter at the top and click Start; automatically skips ads, sponsor plugs, and repeated explanations.\n   - Coaching App Lecture Fusion: Record the teacher's live Hinglish audio during class, then open Tools -> Import Class PDF -> set Import Mode to 'Fuse into Open Chapter' to merge board slides with spoken shortcuts.\n   - Smart Diagram Studio & Own Image: Click 'Diagram / Image' on the toolbar to generate Neural Networks, ML/Transformer Pipelines, Cycles (Krebs/Calvin), verified Biology/Anatomy textbook figures, Physics/Math vectors, or click '+ Upload Own Image' to drop a local image.\n   - Ask Cortex & Screenshots: Type in the bottom Ask Cortex bar or press Win+Shift+S then Ctrl+V to paste any doubt screenshot, and click '+ Save to Chapter' on any reply to pin it to your open chapter.\n   - Reader & Study Suite: Highlight selected text, Visual Edit, Quiz & Flashcards, Zoom up to 500% with A+/A- or Ctrl+/Ctrl-/Ctrl+0, Tools -> Formula Vault, Mistake Notebook & 1-3-7-21 Revision Radar, Walk Mode, Study Timer, Export A4 PDF, Cloud Sync, Permanent Delete, Account Isolation, and Tools -> Check for Updates (in-app silent update).\nOFF-TOPIC GUARDRAIL (MANDATORY):\n- If the user asks anything unrelated to academics/studying or using LectureBrain (casual chitchat, gossip, movies/games, dating/personal advice, jokes, random stories, news, politics, or non-study tasks), DO NOT answer it. Reply in ONE polite sentence only:\n  'I am Cortex, LectureBrain's academic tutor and app guide — I can only help with study doubts, diagrams, numericals, or how to use LectureBrain.'\n"
            "Answer directly from your complete subject knowledge (do NOT restrict yourself only to chapter notes).\n"
            f"{ctx_line}"
            "For academic questions, show clear step-by-step reasoning, crisp bullets, exact formulas in LaTeX ($...$), and a clean final answer.\n\n"
            f"Question: {q or 'Solve or explain this attached problem/diagram step-by-step.'}"
        )
        extras = [{"inlineData": {"mimeType": img_mime, "data": img_b64}}] if img_b64 else None
        try:
            ans = _call_gemini_or_backup(config_path, prompt, extra_parts=extras, mode="smart", temperature=0.4, fallback_worker=worker)
            return {"ok": True, "answer": sanitize_markdown(ans)}
        except Exception as exc:
            return {"ok": False, "answer": f"Cortex couldn't answer right now: {exc}"}

    @app.post("/api/addons/open-external")
    async def api_open_external(request: Request):
        import webbrowser as _wb
        body = await request.json()
        url = str(body.get("url") or "").strip()
        allowed = (
            "https://github.com/bishop48484/lecturebrain",
            "https://lecturebrain.pages.dev",
            "mailto:lecturebrain.support@gmail.com",
        )
        if not any(url.startswith(p) for p in allowed):
            return {"ok": False, "message": "Blocked unsupported external link."}
        try:
            _wb.open(url)
            return {"ok": True}
        except Exception as exc:
            return {"ok": False, "message": str(exc)}

    @app.post("/api/addons/save-to-chapter")
    async def api_save_to_chapter(request: Request):
        body = await request.json()
        sid = str(body.get("session_id") or "").strip()
        q = str(body.get("question") or "Solved Doubt").strip()[:160]
        ans = sanitize_markdown(str(body.get("answer") or "").strip())
        if not ans:
            return {"ok": False, "message": "Nothing to save."}
        p, real_sid = resolve_md_path(sid or None)
        if not p or not p.exists():
            return {"ok": False, "message": "Open a chapter first to save this solution."}
        cur = p.read_text(encoding="utf-8", errors="ignore").rstrip()
        block = f"\n\n### Solved Doubt: {q}\n{ans}\n"
        new_md = cur + block
        if worker and getattr(worker, "memory", None) and getattr(worker, "session_id", "") == real_sid:
            worker.memory.save_markdown(new_md)
        else:
            p.write_text(new_md, encoding="utf-8")
        meta = load_meta()
        entry = meta.get(real_sid or sid, {})
        entry["updated_at"] = int(time.time() * 1000)
        meta[real_sid or sid] = entry
        save_meta(meta)
        return {"ok": True, "session_id": real_sid or sid}

    # 3. PC <-> PHONE TWO-WAY CLOUD SYNC (SUPABASE lb_cloud_notes)
    @app.post("/api/addons/cloud-sync")
    def api_cloud_sync():
        url, key, sess, sess_path = _load_supabase_ctx(base_dir, app_dir)
        if not (url and key and sess.get("access_token") and sess.get("id")):
            return {"ok": False, "status": "Sign in to sync across PC & Phone"}
        uid = str(sess["id"])
        code, remote = _sb_req(url, key, sess, sess_path, "/rest/v1/lb_cloud_notes?select=*&order=updated_at.desc", method="GET")
        if code == 404:
            return {"ok": False, "status": "Run Cloud Sync SQL in Supabase first"}
        if not (200 <= code < 300) or not isinstance(remote, list):
            return {"ok": False, "status": f"Cloud sync paused (HTTP {code})"}

        local_list = list_local_sessions()
        local_map = {x["id"]: x for x in local_list}
        remote_map: Dict[str, Dict[str, Any]] = {}
        meta = load_meta()
        pulled = 0
        pushed = 0

        tomb_set = set(_load_tombstones(base_dir))
        for rm in remote:
            rid = str(rm.get("id") or "").strip()
            if not rid:
                continue
            safe_id = re.sub(r"[^A-Za-z0-9_-]+", "_", rid)[:80]
            if safe_id in tomb_set or rid in tomb_set:
                try:
                    q_rid = urllib.parse.quote(rid, safe="")
                    q_uid = urllib.parse.quote(uid, safe="")
                    _sb_req(url, key, sess, sess_path, f"/rest/v1/lb_cloud_notes?id=eq.{q_rid}&user_id=eq.{q_uid}", method="DELETE")
                except Exception:
                    pass
                continue
            remote_map[safe_id] = rm
            loc = local_map.get(safe_id)
            rm_upd = int(rm.get("updated_at") or 0)
            if not loc or rm_upd > loc["updated_at"]:
                subj = str(rm.get("subject") or "Study").strip()
                chap = str(rm.get("chapter") or "Untitled").strip()
                md = str(rm.get("markdown") or "").strip()
                if md and not md.lstrip().startswith("# "):
                    md = f"# {subj} | {chap}\n\n{md}\n"
                sdir = sessions_dir / safe_id
                sdir.mkdir(parents=True, exist_ok=True)
                (sdir / "notes.md").write_text(sanitize_markdown(md), encoding="utf-8")
                meta[safe_id] = {
                    "subject": subj,
                    "chapter": chap,
                    "pinned": bool(rm.get("pinned", False)),
                    "review_stage": int(rm.get("review_stage") or 0),
                    "next_review_at": int(rm.get("next_review_at") or (int(time.time() * 1000) + 86400000)),
                    "updated_at": rm_upd or int(time.time() * 1000),
                }
                pulled += 1

        for sid, loc in local_map.items():
            rm = remote_map.get(sid)
            rm_upd = int((rm or {}).get("updated_at") or 0)
            if not rm or loc["updated_at"] > rm_upd:
                row = {
                    "user_id": uid,
                    "id": sid,
                    "subject": loc["subject"],
                    "chapter": loc["chapter"],
                    "markdown": loc["markdown"],
                    "edited_html": "",
                    "plain_text": "",
                    "pinned": loc["pinned"],
                    "review_stage": loc["review_stage"],
                    "next_review_at": loc["next_review_at"],
                    "updated_at": loc["updated_at"],
                }
                pc, _ = _sb_req(
                    url, key, sess, sess_path, "/rest/v1/lb_cloud_notes?on_conflict=user_id,id",
                    method="POST", payload=row, extra_headers={"Prefer": "resolution=merge-duplicates,return=minimal"},
                )
                if 200 <= pc < 300:
                    pushed += 1

        save_meta(meta)
        return {
            "ok": True,
            "pulled": pulled,
            "pushed": pushed,
            "status": f"Synced ({pulled} pulled, {pushed} uploaded)",
        }

    # 4. FORMULA VAULT (1-CLICK SUBJECT CHEAT SHEET)
    @app.post("/api/addons/formula-vault/list")
    def api_vault_list():
        groups: Dict[str, int] = {}
        for x in list_local_sessions():
            if "formula vault" in x["chapter"].lower():
                continue
            groups[x["subject"]] = groups.get(x["subject"], 0) + 1
        return {"ok": True, "subjects": [{"subject": k, "count": v} for k, v in sorted(groups.items())]}

    @app.post("/api/addons/formula-vault/build")
    async def api_vault_build(request: Request):
        body = await request.json()
        subject = str(body.get("subject") or "").strip()
        chaps = [x for x in list_local_sessions() if x["subject"].lower() == subject.lower() and "formula vault" not in x["chapter"].lower()]
        if not chaps:
            return {"ok": False, "message": "No chapters found for that subject."}
        combined = "\n\n".join(f"### {c['chapter']}\n{c['markdown'][:2600]}" for c in chaps)[:16000]
        prompt = (
            "You are LectureBrain's Formula Vault engine.\n"
            f"Compile EVERY key formula, equation, physical constant, law, reaction condition, and sign convention from the {subject} chapters below into a crisp, printable 1-2 page Ink Formula Cheat Sheet.\n"
            "Group by chapter (## Chapter Name), put ALL math in LaTeX ($...$), use compact tables for constants/comparisons, and add > [!TRAP] for common exam traps. Return ONLY Markdown.\n\n"
            + combined
        )
        try:
            md = sanitize_markdown(_call_gemini_or_backup(config_path, prompt, mode="fast", temperature=0.25, fallback_worker=worker))
            sid = "vault_" + re.sub(r"[^a-z0-9]+", "_", subject.lower()).strip("_")
            sdir = sessions_dir / sid
            sdir.mkdir(parents=True, exist_ok=True)
            full_md = f"# {subject} | {subject} — Formula Vault\n\n{md}\n"
            (sdir / "notes.md").write_text(full_md, encoding="utf-8")
            meta = load_meta()
            meta[sid] = {
                "subject": subject,
                "chapter": f"{subject} — Formula Vault",
                "pinned": True,
                "review_stage": 0,
                "next_review_at": int(time.time() * 1000) + 86400000,
                "updated_at": int(time.time() * 1000),
            }
            save_meta(meta)
            return {"ok": True, "session_id": sid}
        except Exception as exc:
            return {"ok": False, "message": str(exc)}

    # 5. IMPORT CLASS NOTES PDF (Coaching Apps BOARD PDFs -> INK NOTES)
    @app.post("/api/addons/import-pdf")
    async def api_import_pdf(request: Request):
        body = await request.json()
        b64 = str(body.get("pdf_base64") or "").strip()
        pdf_token = str(body.get("pdf_token") or "").strip()
        if not b64 and pdf_token and pdf_token in _picked_pdfs:
            _pf = _picked_pdfs.get(pdf_token)
            if _pf and _pf.exists():
                b64 = base64.b64encode(_pf.read_bytes()).decode("ascii")
        subject = re.sub(r"[\r\n|#]+", " ", str(body.get("subject") or "Study")).strip()[:60] or "Study"
        chapter = re.sub(r"[\r\n|#]+", " ", str(body.get("chapter") or "Class Notes")).strip()[:90] or "Class Notes"
        preset = str(body.get("preset") or "brief").strip()
        if not b64:
            return {"ok": False, "message": "Select a PDF file first."}
        if len(b64) > 22_000_000:
            return {"ok": False, "message": "Keep PDF under 15 MB."}
        rules = {
            "brief": "High-Yield Brief exam notes: crisp bullets (**Term:** concise definition), compact comparison tables, bold LaTeX formulas ($...$), and > [!KEY] callout.",
            "balanced": "Balanced Notes organized by ## sections, clear bullets, LaTeX formulas ($...$), tables, and > [!KEY] takeaways.",
            "deep": "Comprehensive study notes with derivations, worked examples, LaTeX formulas ($...$), tables, and > [!TRAP] exam traps.",
        }
        fuse_sid = str(body.get("fuse_session_id") or "").strip()
        existing_md = ""
        fuse_path = None
        if fuse_sid:
            fuse_path, fuse_sid = resolve_md_path(fuse_sid)
            if fuse_path and fuse_path.exists():
                existing_md = fuse_path.read_text(encoding="utf-8", errors="ignore")
        if existing_md:
            prompt = (
                f"You are LectureBrain Lecture Fusion Engine.\nSubject: {subject}\nChapter: {chapter}\n"
                "TASK: Merge the attached teacher/coaching board notes PDF with the student's EXISTING SPOKEN LECTURE NOTES below into ONE unified, non-repetitive, exam-ready Ink Markdown chapter.\n"
                "RULES:\n"
                "1. Combine exact formulas, board questions, and derivations from the PDF with the teacher's spoken explanations, shortcuts, and exam traps from the existing notes.\n"
                "2. DEDUPLICATE thoroughly — never repeat the same heading, title, or explanation twice.\n"
                "3. IGNORE all ads, coaching batch promos, watermarks, Telegram/app plugs, and non-academic filler.\n"
                f"4. {rules.get(preset, rules['brief'])}\n"
                "Return ONLY clean Markdown (start from ## sections, no # title). Use $...$ for math.\n\n"
                f"EXISTING LECTURE NOTES:\n{existing_md[:12000]}"
            )
        else:
            prompt = (
                f"You are LectureBrain.\nSubject: {subject}\nChapter: {chapter}\n"
                "Read every page of this teacher/coaching board notes PDF (including handwritten slides) and convert it into clean, exam-ready Ink Markdown notes.\n"
                "IGNORE coaching ads, batch promotions, watermarks, Telegram links, and filler. Never repeat the same topic twice.\n"
                f"{rules.get(preset, rules['brief'])}\nReturn ONLY clean Markdown (start from ## sections, no # title). Use $...$ for math."
            )
        try:
            md = sanitize_markdown(
                _call_gemini_or_backup(
                    config_path, prompt, extra_parts=[{"inlineData": {"mimeType": "application/pdf", "data": b64}}], mode="fast", temperature=0.3
                )
            )
            if fuse_path and fuse_sid:
                sid = fuse_sid
                first_hdr = next((ln.strip() for ln in existing_md.splitlines() if ln.strip().startswith("# ")), f"# {subject} | {chapter}")
                fuse_path.write_text(f"{first_hdr}\n\n{md}\n", encoding="utf-8")
            else:
                slug = re.sub(r"[^A-Za-z0-9_-]+", "_", chapter)[:36].strip("_") or "PDF_Notes"
                sid = datetime.now().strftime("%Y%m%d_%H%M%S_") + slug
                sdir = sessions_dir / sid
                sdir.mkdir(parents=True, exist_ok=True)
                (sdir / "notes.md").write_text(f"# {subject} | {chapter}\n\n{md}\n", encoding="utf-8")
            meta = load_meta()
            meta[sid] = {
                "subject": subject,
                "chapter": chapter,
                "pinned": False,
                "review_stage": 0,
                "next_review_at": int(time.time() * 1000) + 86400000,
                "updated_at": int(time.time() * 1000),
            }
            save_meta(meta)
            return {"ok": True, "session_id": sid}
        except Exception as exc:
            return {"ok": False, "message": str(exc)}

    # 6. WALK MODE (2-MIN SPOKEN AI AUDIO RECAP)
    @app.post("/api/addons/recap")
    async def api_walk_recap(request: Request):
        body = await request.json()
        sid = str(body.get("session_id") or "").strip()
        p, real_sid = resolve_md_path(sid or None)
        if not p or not p.exists():
            return {"ok": False, "message": "Open a chapter first."}
        md = p.read_text(encoding="utf-8", errors="ignore")[:7000]
        subj, chap = _extract_subject_chapter(real_sid or sid, md)
        prompt = (
            "Write a clear, natural 2-minute spoken revision script (220-280 words) summarizing this chapter for a student listening with earphones. "
            "Spell out formulas in plain spoken English (zero LaTeX symbols, zero markdown bullets).\n\n"
            f"Chapter: {subj} - {chap}\n{md}"
        )
        try:
            script = _call_gemini_or_backup(config_path, prompt, mode="fast", temperature=0.4, fallback_worker=worker)
            return {"ok": True, "script": script, "title": chap}
        except Exception as exc:
            return {"ok": False, "message": str(exc)}

    # 7. MISTAKE NOTEBOOK & 1-3-7-21 REVISION RADAR
    @app.post("/api/addons/radar/list")
    def api_radar_list():
        now_ms = int(time.time() * 1000)
        items = list_local_sessions()
        mistakes = _read_json(mistakes_path, [])
        if not isinstance(mistakes, list):
            mistakes = []
        return {
            "ok": True,
            "chapters": [
                {
                    "id": x["id"],
                    "subject": x["subject"],
                    "chapter": x["chapter"],
                    "due": bool(x["next_review_at"] and now_ms >= x["next_review_at"]),
                    "review_stage": x["review_stage"],
                    "next_review_at": x["next_review_at"],
                }
                for x in items
            ],
            "mistakes": mistakes,
        }

    @app.post("/api/addons/radar/mark-revised")
    async def api_mark_revised(request: Request):
        body = await request.json()
        sid = str(body.get("session_id") or "").strip()
        p, real_sid = resolve_md_path(sid or None)
        target = real_sid or sid
        if not target:
            return {"ok": False, "message": "Open a chapter first."}
        days_sched = [1, 3, 7, 21]
        meta = load_meta()
        cur = meta.get(target) or {}
        stg = int(cur.get("review_stage", 0))
        days = days_sched[min(stg, len(days_sched) - 1)]
        cur["review_stage"] = min(len(days_sched) - 1, stg + 1)
        cur["next_review_at"] = int(time.time() * 1000) + days * 86400000
        cur["updated_at"] = int(time.time() * 1000)
        meta[target] = cur
        save_meta(meta)
        return {"ok": True, "days": days}

    @app.post("/api/addons/mistakes/save")
    async def api_mistakes_save(request: Request):
        body = await request.json()
        arr = _read_json(mistakes_path, [])
        if not isinstance(arr, list):
            arr = []
        action = str(body.get("action") or "add")
        if action == "clear":
            arr = []
        elif action == "remove":
            mid = str(body.get("id") or "")
            arr = [x for x in arr if x.get("id") != mid]
        elif action == "add":
            q = str(body.get("q") or "").strip()
            if q and not any(x.get("q") == q for x in arr):
                arr.insert(0, {
                    "id": f"m_{int(time.time()*1000)}",
                    "subject": str(body.get("subject") or "Study"),
                    "chapter": str(body.get("chapter") or "Chapter"),
                    "q": q,
                    "opts": body.get("opts") or [],
                    "ans": int(body.get("ans") or 0),
                    "exp": str(body.get("exp") or ""),
                })
                arr = arr[:120]
        _write_json(mistakes_path, arr)
        return {"ok": True, "count": len(arr), "mistakes": arr}

    # 8. UNIVERSAL PRECISION DIAGRAM STUDIO (NEURAL NETS, ML PIPELINES, CYCLES, ATLAS & SELF-AUDITING VECTOR)
    @app.post("/api/addons/diagram/generate")
    async def api_diagram_generate(request: Request):
        body = await request.json()
        topic = str(body.get("prompt") or "").strip()[:800]
        sid = str(body.get("session_id") or "").strip()
        auto_mode = bool(body.get("auto_from_chapter"))
        engine_pref = str(body.get("engine") or "auto").strip().lower()
        detail_pref = str(body.get("detail") or "detailed").strip().lower()
        chap_ctx = ""
        if sid:
            p, _ = resolve_md_path(sid)
            if p and p.exists():
                chap_ctx = p.read_text(encoding="utf-8", errors="ignore")[:5000]
        try:
            import diagram_studio as _ds
            return _ds.generate_smart_diagram(
                topic=topic,
                chap_ctx=chap_ctx,
                auto_mode=auto_mode,
                engine_pref=engine_pref,
                detail_pref=detail_pref,
                call_ai=lambda pr, mode="smart", temperature=0.2: _call_gemini_or_backup(
                    config_path, pr, mode=mode, temperature=temperature, fallback_worker=worker
                ),
                search_atlas=_search_wikimedia_diagram,
            )
        except Exception as exc:
            return {"ok": False, "message": str(exc)}

    @app.post("/api/addons/diagram/insert")
    async def api_diagram_insert(request: Request):
        body = await request.json()
        sid = str(body.get("session_id") or "").strip()
        title = re.sub(r"[\r\n\[\]()]+", " ", str(body.get("title") or "Diagram")).strip()[:70] or "Diagram"
        svg_raw = str(body.get("svg") or "").strip()
        img_data_url = str(body.get("image_data_url") or "").strip()

        p, real_sid = resolve_md_path(sid or None)
        if not p or not p.exists():
            return {"ok": False, "message": "Open a chapter first to insert a diagram."}
        d_dir = p.parent / "diagrams"
        d_dir.mkdir(parents=True, exist_ok=True)
        stamp = datetime.now().strftime("%Y%m%d_%H%M%S")
        slug = re.sub(r"[^A-Za-z0-9_-]+", "_", title.lower()).strip("_")[:28] or "diagram"

        if svg_raw:
            clean = _sanitize_svg(svg_raw)
            if not clean:
                return {"ok": False, "message": "Invalid SVG diagram."}
            fname = f"{stamp}_{slug}.svg"
            (d_dir / fname).write_text(clean, encoding="utf-8")
        elif img_data_url.startswith("data:image/"):
            m = re.match(r"^data:image/(png|jpeg|jpg|webp|gif);base64,(.+)$", img_data_url, re.I | re.S)
            if not m:
                return {"ok": False, "message": "Unsupported image format."}
            ext = "jpg" if m.group(1).lower() in ("jpeg", "jpg") else m.group(1).lower()
            fname = f"{stamp}_{slug}.{ext}"
            (d_dir / fname).write_bytes(base64.b64decode(m.group(2)))
        else:
            return {"ok": False, "message": "No diagram or image provided."}

        rel_url = f"/sessions/{real_sid}/diagrams/{fname}"
        cur = p.read_text(encoding="utf-8", errors="ignore").rstrip()
        new_md = f"{cur}\n\n![{title}]({rel_url})\n"
        if worker and getattr(worker, "memory", None) and getattr(worker, "session_id", "") == real_sid:
            worker.memory.save_markdown(new_md)
        else:
            p.write_text(new_md, encoding="utf-8")
        return {"ok": True, "session_id": real_sid, "url": rel_url}

    # 9. WELCOME EXAMPLE NOTE SEED (IDEMPOTENT)
    @app.post("/api/addons/welcome-seed")
    async def api_welcome_seed(request: Request):
        try:
            body = await request.json()
        except Exception:
            body = {}
        force = bool(body.get("force"))
        existing = list_local_sessions()
        if existing and not force:
            return {"ok": True, "created": False, "session_id": existing[0]["id"]}
        sid = "welcome_lecturebrain_guide"
        sdir = sessions_dir / sid
        sdir.mkdir(parents=True, exist_ok=True)
        welcome_md = (
            "# LectureBrain | Welcome & Quick Study Guide\n\n"
            "## What LectureBrain Does for You\n"
            "- **Live Lecture Capture:** Enter Subject & Chapter, click **Start**, and watch YouTube or desktop lectures while LectureBrain writes clean Ink notes automatically.\n"
            "- **Smart Ad & Repetition Filter:** YouTube ads, sponsor plugs, coupon popups, and repeated explanations are filtered automatically — zero noise in your notes.\n"
            "- **Coaching Apps (Coaching Apps — Lecture Fusion):** Record the teacher's Hinglish voice during class, then open **Tools -> Import Class PDF -> Fuse into Current Chapter** to merge the teacher's board PDF with spoken shortcuts!\n\n"
            "## Try These Tools Right Now\n"
            '- **Highlight:** Select any phrase like <mark class="lb-hl">first law of thermodynamics</mark> and tap **Highlight**.\n'
            "- **Ask Cortex:** Press **Ctrl + V** in the bottom bar to paste any tough numerical screenshot and tap **+ Save to Chapter**.\n"
            "- **AI Diagram Engine (Beta):** Click **AI Diagram** in the toolbar to generate crisp vector diagrams for *any* subject, or upload your own diagram image.\n"
            "- **Formula Vault & Radar:** Compile a 1-click subject Formula Cheat Sheet and track 1-3-7-21 day revisions.\n\n"
            "## Sample Formula & Exam Callout\n"
            "$$\\Delta U = Q - W \\qquad | \\qquad \\eta = 1 - \\frac{T_C}{T_H}$$\n\n"
            "> [!KEY] Sign in with the same Google, GitHub, or Email account on Windows & Android to keep all chapters synced automatically.\n"
        )
        (sdir / "notes.md").write_text(welcome_md, encoding="utf-8")
        tombs = [t for t in _load_tombstones(base_dir) if t != sid]
        _save_tombstones(base_dir, tombs)
        meta = load_meta()
        meta[sid] = {
            "subject": "LectureBrain",
            "chapter": "Welcome & Quick Study Guide",
            "pinned": False,
            "review_stage": 0,
            "next_review_at": int(time.time() * 1000) + 7 * 86400000,
            "updated_at": int(time.time() * 1000),
        }
        save_meta(meta)
        return {"ok": True, "created": True, "session_id": sid}

    # 10. FRESH ACCOUNT STATUS CHECK (0 CLOUD NOTES IN SUPABASE -> TRIGGER 3-STEP WIZARD + WELCOME + TOUR)
    @app.post("/api/addons/fresh-account-status")
    def api_fresh_account_status():
        sess = _read_json(base_dir / "user_session.json", {})
        uid = str(sess.get("id") or "").strip()
        if not uid:
            return {"ok": True, "logged_in": False, "is_fresh": False}
        switched = switch_account_workspace(base_dir, config_path, sessions_dir, uid)
        local_non_welcome = [s for s in list_local_sessions() if s.get("id") != "welcome_lecturebrain_guide"]
        cloud_count = 0
        url, key, sb_sess, sb_path = _load_supabase_ctx(base_dir, app_dir)
        if url and key and sb_sess.get("access_token") and uid:
            q_uid = urllib.parse.quote(uid, safe="")
            for ep in (
                f"/rest/v1/lb_cloud_notes?user_id=eq.{q_uid}&select=id&limit=5",
                f"/rest/v1/lecture_notes?user_id=eq.{q_uid}&select=session_id&limit=5",
            ):
                try:
                    sc, rows = _sb_req(url, key, sb_sess, sb_path, ep, method="GET")
                    if sc == 200 and isinstance(rows, list):
                        cloud_count += len(rows)
                except Exception:
                    pass
        toured_file = base_dir / "toured_accounts.json"
        toured_list = _read_json(toured_file, [])
        if not isinstance(toured_list, list):
            toured_list = []
        already_toured = uid in toured_list
        is_fresh = (cloud_count == 0 and len(local_non_welcome) == 0 and not already_toured)
        return {
            "ok": True,
            "logged_in": True,
            "user_id": uid,
            "workspace_switched": switched,
            "cloud_count": cloud_count,
            "local_count": len(local_non_welcome),
            "already_toured": already_toured,
            "is_fresh": is_fresh,
        }

    @app.post("/api/addons/mark-toured")
    def api_mark_toured():
        sess = _read_json(base_dir / "user_session.json", {})
        uid = str(sess.get("id") or "").strip()
        if uid:
            tf = base_dir / "toured_accounts.json"
            arr = _read_json(tf, [])
            if not isinstance(arr, list):
                arr = []
            if uid not in arr:
                arr.append(uid)
                _write_json(tf, arr[-200:])
        return {"ok": True}

