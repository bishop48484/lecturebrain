"""LectureBrain Silent Background Auto-Updater (Windows — Zero-PowerShell cmd.exe Handoff)."""
from __future__ import annotations
import hashlib, json, os, pathlib, re, ssl, subprocess, sys, tempfile, threading, time, urllib.parse, urllib.request

CURRENT_VERSION = "1.5.1"
MANIFEST_URLS = [
    "https://lecturebrain.pages.dev/version.json",
    "https://raw.githubusercontent.com/bishop48484/lecturebrain/main/website/version.json",
]
GH_API_URL = "https://api.github.com/repos/bishop48484/lecturebrain/releases/latest"
ALLOWED_HOSTS = (
    "github.com",
    "lecturebrain.pages.dev",
    "raw.githubusercontent.com",
    "objects.githubusercontent.com",
    "release-assets.githubusercontent.com",
)
_LOCK = threading.Lock()
_CACHE = {"ts": 0.0, "data": None}
_STATE = {
    "phase": "idle",
    "progress": 0,
    "downloaded_mb": 0.0,
    "total_mb": 0.0,
    "speed_mbps": 0.0,
    "message": "",
    "version": "",
    "error": "",
}


def get_current_version() -> str:
    return CURRENT_VERSION


def _ssl_ctx():
    try:
        import certifi
        return ssl.create_default_context(cafile=certifi.where())
    except Exception:
        return ssl.create_default_context()


def _parse_ver(v: str) -> tuple[int, int, int, int]:
    nums = [int(x) for x in re.findall(r"\d+", str(v or "0"))[:4]]
    while len(nums) < 4:
        nums.append(0)
    return (nums[0], nums[1], nums[2], nums[3])


def _is_allowed_url(url: str) -> bool:
    try:
        u = urllib.parse.urlparse(str(url or "").strip())
        host = (u.hostname or "").lower()
        return u.scheme == "https" and (host in ALLOWED_HOSTS or host.endswith(".githubusercontent.com"))
    except Exception:
        return False


def _fetch_json(url: str, timeout: float = 6.0):
    sep = "&" if "?" in url else "?"
    bust = f"{url}{sep}_t={int(time.time())}"
    req = urllib.request.Request(
        bust,
        headers={
            "User-Agent": "LectureBrain-Updater/" + CURRENT_VERSION,
            "Accept": "application/json",
            "Cache-Control": "no-cache",
        },
    )
    with urllib.request.urlopen(req, timeout=timeout, context=_ssl_ctx()) as resp:
        return json.loads(resp.read().decode("utf-8", errors="ignore"))


def _normalize_info(raw: dict) -> dict:
    latest = str(raw.get("version") or raw.get("tag_name") or "").strip().lstrip("vV")
    dl = str(raw.get("download_url") or "").strip()
    sha = str(raw.get("sha256") or "").strip().lower()
    sz = float(raw.get("size_mb") or 0.0)
    notes = str(raw.get("notes") or raw.get("changelog") or raw.get("body") or "").strip()
    page = str(raw.get("release_page") or raw.get("html_url") or "").strip()
    if not dl and isinstance(raw.get("assets"), list):
        for a in raw["assets"]:
            nm = str(a.get("name") or "").lower()
            if nm.endswith(".exe") and "setup" in nm:
                dl = str(a.get("browser_download_url") or "").strip()
                if not sz and a.get("size"):
                    sz = round(float(a["size"]) / (1024 * 1024), 2)
                break
    if latest and not dl:
        dl = f"https://github.com/bishop48484/lecturebrain/releases/download/v{latest}/LectureBrain_Setup.exe"
    if latest and not page:
        page = f"https://github.com/bishop48484/lecturebrain/releases/tag/v{latest}"
    avail = bool(latest and _parse_ver(latest) > _parse_ver(CURRENT_VERSION))
    return {
        "ok": True,
        "current_version": CURRENT_VERSION,
        "latest_version": latest or CURRENT_VERSION,
        "update_available": avail,
        "download_url": dl,
        "sha256": sha,
        "size_mb": round(sz, 2),
        "notes": notes[:2000],
        "release_page": page,
        "is_frozen": bool(getattr(sys, "frozen", False)),
    }


def check_update(force: bool = False) -> dict:
    now = time.time()
    if not force and _CACHE["data"] and (now - _CACHE["ts"]) < 300:
        return _CACHE["data"]
    last_err = ""
    for u in MANIFEST_URLS:
        try:
            data = _fetch_json(u, timeout=6.0)
            if isinstance(data, dict) and (data.get("version") or data.get("tag_name")):
                res = _normalize_info(data)
                _CACHE["ts"], _CACHE["data"] = now, res
                return res
        except Exception as exc:
            last_err = str(exc)
    try:
        data = _fetch_json(GH_API_URL, timeout=6.0)
        if isinstance(data, dict) and data.get("tag_name"):
            res = _normalize_info(data)
            _CACHE["ts"], _CACHE["data"] = now, res
            return res
    except Exception as exc:
        last_err = str(exc)
    return {
        "ok": False,
        "current_version": CURRENT_VERSION,
        "latest_version": CURRENT_VERSION,
        "update_available": False,
        "is_frozen": bool(getattr(sys, "frozen", False)),
        "error": last_err or "Offline",
    }


def get_status() -> dict:
    with _LOCK:
        return dict(_STATE)


def _set_state(**kw):
    with _LOCK:
        _STATE.update(kw)


def _clean_relaunch_env() -> dict[str, str]:
    """Strip all PyInstaller/Python env vars so the relaunched EXE never inherits stale _MEI paths."""
    env = dict(os.environ)
    for key in list(env.keys()):
        ku = key.upper()
        if ku.startswith(("_MEI", "_PYI_", "PYTHON")) or ku in ("TCL_LIBRARY", "TK_LIBRARY"):
            env.pop(key, None)
    return env


def _write_apply_cmd(cmd_path: pathlib.Path, log_dir: pathlib.Path):
    """Pure Windows cmd.exe updater script — zero PowerShell ExecutionPolicy or AMSI blocks."""
    log_file = log_dir / "update_apply.log"
    inno_log = log_dir / "inno_setup.log"
    lines = [
        "@echo off",
        "setlocal EnableDelayedExpansion",
        'set "OLDPID=%~1"',
        'set "SETUPEXE=%~2"',
        'set "INSTDIR=%~3"',
        f'set "LOG={log_file}"',
        f'set "INNOLOG={inno_log}"',
        'echo [%DATE% %TIME%] START OldPid=!OLDPID! Setup="!SETUPEXE!" Dir="!INSTDIR!" >> "%LOG%"',
        "set /a tries=0",
        ":wait_old",
        'if "!OLDPID!"=="" goto wait_done',
        'if "!OLDPID!"=="0" goto wait_done',
        'tasklist /FI "PID eq !OLDPID!" /NH 2>nul | find /I "!OLDPID!" >nul',
        "if errorlevel 1 goto wait_done",
        "set /a tries+=1",
        "if !tries! GEQ 12 (",
        '  echo [%DATE% %TIME%] Force closing OldPid=!OLDPID! >> "%LOG%"',
        '  taskkill /F /T /PID !OLDPID! >nul 2>&1',
        "  goto wait_done",
        ")",
        "ping -n 2 127.0.0.1 >nul",
        "goto wait_old",
        ":wait_done",
        'taskkill /F /IM LectureBrain.exe >nul 2>&1',
        "ping -n 2 127.0.0.1 >nul",
        'echo [%DATE% %TIME%] LAUNCHING INNO SETUP >> "%LOG%"',
        '"!SETUPEXE!" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /CLOSEAPPLICATIONS /FORCECLOSEAPPLICATIONS /DIR="!INSTDIR!" /LOG="!INNOLOG!"',
        'set "RC=!ERRORLEVEL!"',
        'echo [%DATE% %TIME%] SETUP_EXIT=!RC! >> "%LOG%"',
        'set "EXE=!INSTDIR!\\LectureBrain.exe"',
        'if not exist "!EXE!" set "EXE=%LOCALAPPDATA%\\Programs\\LectureBrain\\LectureBrain.exe"',
        'if exist "!EXE!" (',
        '  echo [%DATE% %TIME%] RELAUNCHING "!EXE!" >> "%LOG%"',
        '  start "" /D "!INSTDIR!" "!EXE!"',
        "  ping -n 4 127.0.0.1 >nul",
        '  tasklist /FI "IMAGENAME eq LectureBrain.exe" /NH 2>nul | find /I "LectureBrain.exe" >nul',
        "  if errorlevel 1 (",
        '    echo [%DATE% %TIME%] FALLBACK EXPLORER RELAUNCH >> "%LOG%"',
        '    explorer.exe "!EXE!"',
        "  )",
        ") else (",
        '  echo [%DATE% %TIME%] RELAUNCH_ERROR EXE NOT FOUND >> "%LOG%"',
        ")",
        'if "!RC!"=="0" del /f /q "!SETUPEXE!" >nul 2>&1',
        'echo [%DATE% %TIME%] DONE >> "%LOG%"',
        "endlocal",
        "exit /b 0",
    ]
    cmd_path.write_text("\r\n".join(lines) + "\r\n", encoding="ascii", errors="ignore")


def _worker_update(url: str, expected_sha: str, version: str):
    log_dir = pathlib.Path(os.environ.get("LOCALAPPDATA") or tempfile.gettempdir()) / "LectureBrain"
    log_dir.mkdir(parents=True, exist_ok=True)
    td = pathlib.Path(tempfile.gettempdir()) / "LectureBrain_Update"
    td.mkdir(parents=True, exist_ok=True)
    safe_v = re.sub(r"[^0-9A-Za-z._-]", "", version or "latest") or "latest"
    setup_exe = td / f"LectureBrain_Setup_{safe_v}.exe"
    try:
        _set_state(
            phase="downloading",
            progress=0,
            downloaded_mb=0.0,
            total_mb=0.0,
            speed_mbps=0.0,
            message=f"Downloading v{safe_v}...",
            version=safe_v,
            error="",
        )
        req = urllib.request.Request(url, headers={"User-Agent": "LectureBrain-Updater/" + CURRENT_VERSION})
        with urllib.request.urlopen(req, timeout=45, context=_ssl_ctx()) as resp:
            final_url = str(resp.geturl() or url)
            if not final_url.startswith("https://"):
                raise RuntimeError("Insecure redirect blocked.")
            total = int(resp.headers.get("Content-Length") or 0)
            h = hashlib.sha256()
            done = 0
            t0 = time.time()
            last_ui = 0.0
            with open(setup_exe, "wb") as fh:
                while True:
                    chunk = resp.read(131072)
                    if not chunk:
                        break
                    fh.write(chunk)
                    h.update(chunk)
                    done += len(chunk)
                    now = time.time()
                    if (now - last_ui) >= 0.15:
                        last_ui = now
                        dt = max(0.05, now - t0)
                        pct = int(min(99, (done * 100) / total)) if total > 0 else 50
                        spd = (done / (1024 * 1024)) / dt
                        _set_state(
                            progress=pct,
                            downloaded_mb=round(done / (1024 * 1024), 2),
                            total_mb=round(total / (1024 * 1024), 2),
                            speed_mbps=round(spd, 2),
                        )

        _set_state(phase="verifying", progress=99, message="Verifying SHA-256 integrity...")
        if not setup_exe.exists() or setup_exe.stat().st_size < 1000000:
            raise RuntimeError("Downloaded installer is incomplete.")
        with open(setup_exe, "rb") as fh:
            if fh.read(2) != b"MZ":
                raise RuntimeError("Downloaded file is not a valid Windows installer.")
        actual_sha = h.hexdigest().lower()
        if expected_sha and actual_sha != expected_sha.strip().lower():
            setup_exe.unlink(missing_ok=True)
            raise RuntimeError("SHA-256 mismatch - update aborted for safety.")

        if not getattr(sys, "frozen", False):
            _set_state(
                phase="ready_dev",
                progress=100,
                message=f"v{safe_v} downloaded and SHA-256 verified (dev source mode: auto-replace skipped).",
            )
            return

        install_dir = str(pathlib.Path(sys.executable).resolve().parent).rstrip("\\")
        cmd_path = log_dir / "apply_update.cmd"
        _write_apply_cmd(cmd_path, log_dir)
        _set_state(phase="installing", progress=100, message=f"Installing v{safe_v} silently and restarting...")

        cmd_exe = os.environ.get("ComSpec") or str(
            pathlib.Path(os.environ.get("SystemRoot", "C:\\Windows")) / "System32" / "cmd.exe"
        )
        clean_env = _clean_relaunch_env()
        si = subprocess.STARTUPINFO()
        si.dwFlags |= subprocess.STARTF_USESHOWWINDOW
        si.wShowWindow = 0
        # CREATE_NEW_PROCESS_GROUP | CREATE_NO_WINDOW (never mix DETACHED_PROCESS + CREATE_NO_WINDOW)
        cflags = 0x00000200 | 0x08000000
        proc = subprocess.Popen(
            [cmd_exe, "/d", "/c", str(cmd_path), str(os.getpid()), str(setup_exe), install_dir],
            cwd=str(log_dir),
            env=clean_env,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            startupinfo=si,
            creationflags=cflags,
            close_fds=True,
        )
        sp_log = log_dir / "updater_spawn.log"
        sp_log.write_text(
            f"[{time.strftime('%Y-%m-%d %H:%M:%S')}] Spawned cmd PID={proc.pid} old_pid={os.getpid()} setup={setup_exe} dir={install_dir}\n",
            encoding="utf-8",
        )
        time.sleep(1.8)
        os._exit(0)
    except Exception as exc:
        _set_state(phase="error", progress=0, message="", error=str(exc))


def start_update(download_url: str, sha256: str = "", version: str = "") -> dict:
    cur = get_status()
    if cur["phase"] in ("downloading", "verifying", "installing"):
        return {"ok": True, "already_running": True, "state": cur}
    url = str(download_url or "").strip()
    if not url:
        info = check_update(force=True)
        url = info.get("download_url") or ""
        sha256 = sha256 or info.get("sha256") or ""
        version = version or info.get("latest_version") or ""
    if not _is_allowed_url(url):
        return {"ok": False, "error": "Update URL is missing or untrusted."}
    t = threading.Thread(target=_worker_update, args=(url, sha256, version), daemon=True)
    t.start()
    return {"ok": True, "state": get_status()}