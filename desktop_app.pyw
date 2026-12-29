import os as _lb_os, sys as _lb_sys
from pathlib import Path as _lb_Path
if "--region-picker" in _lb_sys.argv:
    import runpy as _lb_runpy
    _lb_picker = _lb_Path(getattr(_lb_sys, "_MEIPASS", _lb_Path(_lb_sys.executable).resolve().parent)) / "region_picker.py"
    _lb_runpy.run_path(str(_lb_picker), run_name="__main__")
    _lb_sys.exit(0)

import ctypes
import inspect
import logging
import os
import shutil
import socket
import subprocess
import sys
import threading
import time
import webbrowser
from pathlib import Path

if getattr(_lb_sys, "frozen", False):
    APP_DIR = Path(getattr(_lb_sys, "_MEIPASS", Path(_lb_sys.executable).resolve().parent))
    BASE_DIR = Path(_lb_os.environ.get("LOCALAPPDATA", str(Path.home()))) / "LectureBrain"
    BASE_DIR.mkdir(parents=True, exist_ok=True)
    if str(APP_DIR) not in _lb_sys.path:
        _lb_sys.path.insert(0, str(APP_DIR))
else:
    APP_DIR = Path(__file__).resolve().parent
    BASE_DIR = APP_DIR
sys.path.insert(0, str(BASE_DIR))

# Fix pythonw.exe crash: Uvicorn crashes if stdout/stderr are None
LOG_FILE = BASE_DIR / "app.log"
if sys.stdout is None or sys.stderr is None:
    _log_stream = open(LOG_FILE, "a", encoding="utf-8", buffering=1)
    if sys.stdout is None:
        sys.stdout = _log_stream
    if sys.stderr is None:
        sys.stderr = _log_stream

logging.basicConfig(
    filename=str(LOG_FILE),
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s",
)

try:
    ctypes.windll.shell32.SetCurrentProcessExplicitAppUserModelID("LectureBrain.Desktop.App")
except Exception:
    pass

HOST = "127.0.0.1"
PORT = 8765
URL = f"http://{HOST}:{PORT}"


def _port_open(timeout: float = 0.06) -> bool:
    try:
        with socket.create_connection((HOST, PORT), timeout=timeout):
            return True
    except OSError:
        return False


def _find_app_browser() -> str | None:
    candidates = [
        Path(os.environ.get("PROGRAMFILES(X86)", r"C:\Program Files (x86)")) / "Microsoft" / "Edge" / "Application" / "msedge.exe",
        Path(os.environ.get("PROGRAMFILES", r"C:\Program Files")) / "Microsoft" / "Edge" / "Application" / "msedge.exe",
        Path(os.environ.get("PROGRAMFILES", r"C:\Program Files")) / "Google" / "Chrome" / "Application" / "chrome.exe",
        Path(os.environ.get("PROGRAMFILES(X86)", r"C:\Program Files (x86)")) / "Google" / "Chrome" / "Application" / "chrome.exe",
        Path(os.environ.get("LOCALAPPDATA", "")) / "BraveSoftware" / "Brave-Browser" / "Application" / "brave.exe",
        Path(os.environ.get("PROGRAMFILES", r"C:\Program Files")) / "BraveSoftware" / "Brave-Browser" / "Application" / "brave.exe",
    ]
    for p in candidates:
        if p.exists():
            return str(p)
    return shutil.which("msedge") or shutil.which("chrome") or shutil.which("brave")


def _launch_app_window(browser_exe: str) -> subprocess.Popen:
    profile_dir = BASE_DIR / ".lb_window_profile"
    profile_dir.mkdir(exist_ok=True)
    return subprocess.Popen([
        browser_exe,
        f"--app={URL}",
        f"--user-data-dir={profile_dir}",
        "--new-window",
        "--window-size=980,920",
        "--no-first-run",
        "--no-default-browser-check",
    ])


def _open_native_window() -> bool:
    try:
        import webview

        if hasattr(webview, "settings"):
            webview.settings["ALLOW_DOWNLOADS"] = True
            webview.settings["OPEN_EXTERNAL_LINKS_IN_BROWSER"] = True
            webview.settings["OPEN_DEVTOOLS_IN_DEBUG"] = False

        cw_sig = inspect.signature(webview.create_window)
        cw_kwargs = {"width": 980, "height": 920}
        if "min_size" in cw_sig.parameters:
            cw_kwargs["min_size"] = (760, 620)
        if "background_color" in cw_sig.parameters:
            cw_kwargs["background_color"] = "#090b12"
        if "text_select" in cw_sig.parameters:
            cw_kwargs["text_select"] = True
        if "confirm_close" in cw_sig.parameters:
            cw_kwargs["confirm_close"] = False

        webview.create_window("LectureBrain", URL, **cw_kwargs)

        st_sig = inspect.signature(webview.start)
        st_kwargs = {"gui": "edgechromium", "debug": False}
        if "private_mode" in st_sig.parameters:
            st_kwargs["private_mode"] = False
        if "storage_path" in st_sig.parameters:
            prof = BASE_DIR / ".lb_webview_profile"
            prof.mkdir(parents=True, exist_ok=True)
            st_kwargs["storage_path"] = str(prof)
        if "icon" in st_sig.parameters:
            ico = APP_DIR / "assets" / "lecturebrain.ico"
            if ico.exists():
                st_kwargs["icon"] = str(ico)

        webview.start(**st_kwargs)
        return True
    except Exception:
        logging.exception("Native WebView2 window failed; falling back to browser app mode")
        return False


def main():
    browser_exe = _find_app_browser()

    # If LectureBrain is already running in background, just open a native window
    if _port_open():
        if not _open_native_window():
            if browser_exe:
                _launch_app_window(browser_exe)
            else:
                webbrowser.open(URL)
        return

    server_ref = {"server": None, "worker": None, "error": None}

    def run_server():
        try:
            import uvicorn
            from app import app, worker

            server_ref["worker"] = worker
            # log_config=None avoids Uvicorn's isatty() crash under pythonw.exe
            cfg = uvicorn.Config(app, host=HOST, port=PORT, log_config=None)
            srv = uvicorn.Server(cfg)
            server_ref["server"] = srv
            srv.run()
        except Exception as exc:
            server_ref["error"] = str(exc)
            logging.exception("Backend server failed")

    threading.Thread(target=run_server, daemon=True).start()

    deadline = time.time() + 15.0
    while time.time() < deadline:
        if server_ref["error"]:
            break
        if _port_open(timeout=0.05):
            break
        time.sleep(0.05)

    if server_ref["error"] or not _port_open():
        msg = server_ref["error"] or "Local server did not start on port 8765. Check app.log."
        try:
            ctypes.windll.user32.MessageBoxW(0, msg, "LectureBrain Startup Error", 0x10)
        except Exception:
            pass
        os._exit(1)

    try:
        if not _open_native_window():
            if browser_exe:
                t_start = time.time()
                proc = _launch_app_window(browser_exe)
                proc.wait()
                if time.time() - t_start < 1.5:
                    while server_ref["server"] and not server_ref["server"].should_exit:
                        time.sleep(1)
            else:
                webbrowser.open(URL)
                while server_ref["server"] and not server_ref["server"].should_exit:
                    time.sleep(1)
    finally:
        if server_ref["worker"]:
            try:
                server_ref["worker"].stop()
            except Exception:
                pass
        if server_ref["server"]:
            server_ref["server"].should_exit = True
        os._exit(0)


if __name__ == "__main__":
    main()
