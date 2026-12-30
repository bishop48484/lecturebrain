"""LectureBrain Silent Background Auto-Updater (Windows)."""
from __future__ import annotations
import hashlib, json, os, pathlib, re, ssl, subprocess, sys, tempfile, threading, time, urllib.parse, urllib.request
CURRENT_VERSION = "1.5.0"
MANIFEST_URLS = [
    "https://lecturebrain.pages.dev/version.json",
    "https://raw.githubusercontent.com/bishop48484/lecturebrain/main/website/version.json",
]
GH_API_URL = "https://api.github.com/repos/bishop48484/lecturebrain/releases/latest"
ALLOWED_HOSTS = ("github.com", "lecturebrain.pages.dev", "raw.githubusercontent.com", "objects.githubusercontent.com", "release-assets.githubusercontent.com")
_LOCK = threading.Lock()
_CACHE = {"ts": 0.0, "data": None}
_STATE = {"phase": "idle", "progress": 0, "downloaded_mb": 0.0, "total_mb": 0.0, "speed_mbps": 0.0, "message": "", "version": "", "error": ""}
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
    while len(nums) < 4: nums.append(0)
    return (nums[0], nums[1], nums[2], nums[3])
def _is_allowed_url(url: str) -> bool:
    try:
        u = urllib.parse.urlparse(str(url or "").strip())
        host = (u.hostname or "").lower()
        return u.scheme == "https" and (host in ALLOWED_HOSTS or host.endswith(".githubusercontent.com"))
    except Exception:
        return False
def _fetch_json(url: str, timeout: float = 6.0):
    req = urllib.request.Request(url, headers={"User-Agent": "LectureBrain-Updater/" + CURRENT_VERSION, "Accept": "application/json"})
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
                if not sz and a.get("size"): sz = round(float(a["size"]) / (1024 * 1024), 2)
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
    if not force and _CACHE["data"] and (now - _CACHE["ts"]) < 600:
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
    return {"ok": False, "current_version": CURRENT_VERSION, "latest_version": CURRENT_VERSION, "update_available": False, "is_frozen": bool(getattr(sys, "frozen", False)), "error": last_err or "Offline"}
def get_status() -> dict:
    with _LOCK:
        return dict(_STATE)
def _set_state(**kw):
    with _LOCK:
        _STATE.update(kw)
def _write_apply_script(ps_path: pathlib.Path):
    lines = [
        "param([int]$OldPid, [string]$SetupExe, [string]$InstallDir)",
        "$ErrorActionPreference = 'Continue'",
        "$logDir = Join-Path $env:LOCALAPPDATA 'LectureBrain'",
        "New-Item -ItemType Directory -Path $logDir -Force | Out-Null",
        "$log = Join-Path $logDir 'update_apply.log'",
        "$innoLog = Join-Path $logDir 'inno_setup.log'",
        "function Log([string]$m) { Add-Content -Path $log -Value ('[' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '] ' + $m) -Encoding UTF8 }",
        "Log ('START OldPid=' + $OldPid + ' Setup=' + $SetupExe + ' InstallDir=' + $InstallDir)",
        "$deadline = (Get-Date).AddSeconds(30)",
        "while ($OldPid -gt 0 -and (Get-Process -Id $OldPid -ErrorAction SilentlyContinue) -and ((Get-Date) -lt $deadline)) { Start-Sleep -Milliseconds 300 }",
        "if ($OldPid -gt 0 -and (Get-Process -Id $OldPid -ErrorAction SilentlyContinue)) { Stop-Process -Id $OldPid -Force -ErrorAction SilentlyContinue; Start-Sleep -Seconds 1 }",
        "Start-Sleep -Milliseconds 600",
        "$cleanDir = ($InstallDir -replace '\"', '').TrimEnd([char]92)",
        "$q = [char]34",
        "$argStr = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /CLOSEAPPLICATIONS /FORCECLOSEAPPLICATIONS /LOG=' + $q + $innoLog + $q",
        "if ($cleanDir) { $argStr += ' /DIR=' + $q + $cleanDir + $q }",
        "Log ('ARGS: ' + $argStr)",
        "$exitCode = -1",
        "try {",
        "  $psi = New-Object System.Diagnostics.ProcessStartInfo",
        "  $psi.FileName = $SetupExe",
        "  $psi.Arguments = $argStr",
        "  $psi.UseShellExecute = $false",
        "  $psi.CreateNoWindow = $true",
        "  $proc = [System.Diagnostics.Process]::Start($psi)",
        "  if ($proc) { $proc.WaitForExit(); $exitCode = $proc.ExitCode }",
        "} catch { Log ('SETUP_EXC: ' + $_.Exception.Message) }",
        "Log ('SETUP_EXIT=' + $exitCode)",
        "$exePath = if ($cleanDir) { Join-Path $cleanDir 'LectureBrain.exe' } else { '' }",
        "if (-not $exePath -or -not (Test-Path $exePath)) {",
        "  $exePath = @(\"$env:LOCALAPPDATA\\Programs\\LectureBrain\\LectureBrain.exe\", 'C:\\Program Files\\LectureBrain\\LectureBrain.exe', 'C:\\Program Files (x86)\\LectureBrain\\LectureBrain.exe') | Where-Object { Test-Path $_ } | Select-Object -First 1",
        "}",
        "if ($exePath -and (Test-Path $exePath)) {",
        "foreach ($v in @('_MEIPASS2','_PYI_APPLICATION_HOME_DIR','_PYI_ARCHIVE_FILE','_PYI_SPLASH_IPC','PYTHONHOME','PYTHONPATH')) { Remove-Item ('Env:' + $v) -ErrorAction SilentlyContinue }",
        "  Log ('RELAUNCH: ' + $exePath + ' size=' + (Get-Item $exePath).Length)",
        "  try { Start-Process -FilePath $exePath -WorkingDirectory (Split-Path $exePath -Parent) } catch { Log ('RELAUNCH_EXC: ' + $_.Exception.Message); Start-Process 'explorer.exe' -ArgumentList ($q + $exePath + $q) }",
        "} else { Log 'RELAUNCH_ERROR: exe not found' }",
        "Start-Sleep -Seconds 3",
        "if ($exitCode -eq 0) {",
        "  Remove-Item $SetupExe -Force -ErrorAction SilentlyContinue",
        "  Remove-Item $MyInvocation.MyCommand.Path -Force -ErrorAction SilentlyContinue",
        "}",
        "Log 'DONE'"
]
    ps_path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def _worker_update(url: str, expected_sha: str, version: str):
    td = pathlib.Path(tempfile.gettempdir()) / "LectureBrain_Update"
    td.mkdir(parents=True, exist_ok=True)
    safe_v = re.sub(r"[^0-9A-Za-z._-]", "", version or "latest") or "latest"
    setup_exe = td / f"LectureBrain_Setup_{safe_v}.exe"
    try:
        _set_state(phase="downloading", progress=0, downloaded_mb=0.0, total_mb=0.0, speed_mbps=0.0, message=f"Downloading v{safe_v}...", version=safe_v, error="")
        req = urllib.request.Request(url, headers={"User-Agent": "LectureBrain-Updater/" + CURRENT_VERSION})
        with urllib.request.urlopen(req, timeout=30, context=_ssl_ctx()) as resp:
            final_url = str(resp.geturl() or url)
            if not final_url.startswith("https://"): raise RuntimeError("Insecure redirect blocked.")
            total = int(resp.headers.get("Content-Length") or 0)
            h = hashlib.sha256()
            done = 0
            t0 = time.time()
            last_ui = 0.0
            with open(setup_exe, "wb") as fh:
                while True:
                    chunk = resp.read(131072)
                    if not chunk: break
                    fh.write(chunk)
                    h.update(chunk)
                    done += len(chunk)
                    now = time.time()
                    if (now - last_ui) >= 0.15:
                        last_ui = now
                        dt = max(0.05, now - t0)
                        pct = int(min(99, (done * 100) / total)) if total > 0 else 50
                        spd = (done / (1024 * 1024)) / dt
                        _set_state(progress=pct, downloaded_mb=round(done / (1024 * 1024), 2), total_mb=round(total / (1024 * 1024), 2), speed_mbps=round(spd, 2))
        _set_state(phase="verifying", progress=99, message="Verifying SHA-256 integrity...")
        if not setup_exe.exists() or setup_exe.stat().st_size < 1000000:
            raise RuntimeError("Downloaded installer is incomplete.")
        with open(setup_exe, "rb") as fh:
            if fh.read(2) != b"MZ": raise RuntimeError("Downloaded file is not a valid Windows installer.")
        actual_sha = h.hexdigest().lower()
        if expected_sha and actual_sha != expected_sha.strip().lower():
            setup_exe.unlink(missing_ok=True)
            raise RuntimeError("SHA-256 mismatch - update aborted for safety.")
        if not getattr(sys, "frozen", False):
            _set_state(phase="ready_dev", progress=100, message=f"v{safe_v} downloaded and SHA-256 verified (dev source mode: auto-replace skipped).")
            return
        install_dir = str(pathlib.Path(sys.executable).resolve().parent)
        ps_path = td / "apply_update.ps1"
        _write_apply_script(ps_path)
        _set_state(phase="installing", progress=100, message=f"Installing v{safe_v} silently and restarting...")
        import ctypes as _ct
        ps_exe = str(pathlib.Path(os.environ.get("SystemRoot", "C:\\Windows")) / "System32" / "WindowsPowerShell" / "v1.0" / "powershell.exe")
        if not pathlib.Path(ps_exe).exists(): ps_exe = "powershell.exe"
        clean_dir = str(install_dir).rstrip("\\")
        arg_str = f'-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{ps_path}" -OldPid {os.getpid()} -SetupExe "{setup_exe}" -InstallDir "{clean_dir}"'
        sp_log = pathlib.Path(os.environ.get("LOCALAPPDATA", str(td))) / "LectureBrain" / "updater_spawn.log"
        sp_log.parent.mkdir(parents=True, exist_ok=True)
        shell_ok = False
        try:
            _se = _ct.windll.shell32.ShellExecuteW
            _se.restype = _ct.c_size_t
            rc = int(_se(None, "open", ps_exe, arg_str, str(td), 0))
            shell_ok = rc > 32
            sp_log.write_text(f"ShellExecuteW rc={rc} ps={ps_exe}\nargs={arg_str}\n", encoding="utf-8")
        except Exception as _se_err:
            sp_log.write_text(f"ShellExecuteW err={_se_err}\n", encoding="utf-8")
        if not shell_ok:
            cflags = 0x00000200 | 0x08000000
            subprocess.Popen([ps_exe, "-NoProfile", "-ExecutionPolicy", "Bypass", "-WindowStyle", "Hidden", "-File", str(ps_path), "-OldPid", str(os.getpid()), "-SetupExe", str(setup_exe), "-InstallDir", clean_dir], cwd=str(td), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, creationflags=cflags, close_fds=True)
            with open(sp_log, "a", encoding="utf-8") as _lf: _lf.write("Fallback Popen launched\n")
        time.sleep(2.8)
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
