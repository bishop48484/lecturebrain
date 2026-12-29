$ErrorActionPreference = "Stop"
$root = "$env:USERPROFILE\LectureBrain"
$utf8 = New-Object System.Text.UTF8Encoding($false)

Write-Host "Applying Tweak 6 (PDF Polish, Direct Edit, Hover Library, Fast Boot)..." -ForegroundColor Cyan

Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like "*LectureBrain*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 400

# 1. Cache JS libraries locally in ui\vendor so startup never stalls on CDN downloads
$vendorDir = "$root\ui\vendor"
New-Item -ItemType Directory -Path $vendorDir -Force | Out-Null
$vendorFiles = @{
    "marked.min.js"      = "https://cdn.jsdelivr.net/npm/marked/marked.min.js"
    "katex.min.js"       = "https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.js"
    "auto-render.min.js" = "https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/contrib/auto-render.min.js"
    "mermaid.min.js"     = "https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.min.js"
}
foreach ($name in $vendorFiles.Keys) {
    $dest = Join-Path $vendorDir $name
    if (-not (Test-Path $dest) -or (Get-Item $dest).Length -lt 1000) {
        try {
            Write-Host "Caching $name locally for instant startup..." -ForegroundColor DarkCyan
            Invoke-WebRequest -Uri $vendorFiles[$name] -OutFile $dest -UseBasicParsing -TimeoutSec 25
        } catch {
            Write-Host "Skipped caching $name (will use CDN fallback)." -ForegroundColor Yellow
        }
    }
}

# 2. Clean pure-ASCII memory.py (no garbled dash, clean Subject | Chapter header)
$memoryCode = @'
import math
import re
import sqlite3
from collections import Counter
from datetime import datetime
from pathlib import Path


def _tokenize(text: str) -> list[str]:
    return [w for w in re.findall(r"[a-zA-Z0-9]+", (text or "").lower()) if len(w) > 2]


class LectureMemory:
    def __init__(
        self,
        session_dir: Path,
        subject: str,
        chapter: str,
        obsidian_copy_path: Path | None = None,
        resume: bool = False,
    ):
        self.session_dir = Path(session_dir)
        self.session_dir.mkdir(parents=True, exist_ok=True)
        (self.session_dir / "images").mkdir(exist_ok=True)

        self.subject = (subject or "").strip() or "General"
        self.chapter = (chapter or "").strip() or "Live Lecture"
        self.obsidian_copy_path = obsidian_copy_path

        self.md_path = self.session_dir / "notes.md"
        self.db_path = self.session_dir / "memory.db"
        self.rolling_brief = ""
        self.total_notes = 0
        self.notes_since_compact = 0

        self._init_db()

        if resume and self.md_path.exists():
            self._load_existing()
            banner = f"\n\n---\n\n## Continued Session ({datetime.now().strftime('%d %b %Y')})\n\n"
            with self.md_path.open("a", encoding="utf-8") as f:
                f.write(banner)
            self._sync_obsidian()
        elif not self.md_path.exists():
            title = f"# {self.subject} | {self.chapter}\n\n"
            self.md_path.write_text(title, encoding="utf-8")
            self._sync_obsidian()
        else:
            self._load_existing()

    def _connect(self):
        return sqlite3.connect(str(self.db_path), check_same_thread=False)

    def _init_db(self):
        with self._connect() as conn:
            conn.execute(
                """CREATE TABLE IF NOT EXISTS notes (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    ts TEXT,
                    transcript TEXT,
                    markdown TEXT
                )"""
            )
            conn.execute(
                """CREATE TABLE IF NOT EXISTS meta (
                    key TEXT PRIMARY KEY,
                    value TEXT
                )"""
            )
            conn.commit()

    def _load_existing(self):
        with self._connect() as conn:
            row = conn.execute("SELECT COUNT(*) FROM notes").fetchone()
            self.total_notes = int(row[0]) if row else 0
            b_row = conn.execute("SELECT value FROM meta WHERE key='rolling_brief'").fetchone()
            if b_row and b_row[0]:
                self.rolling_brief = b_row[0]

        if self.total_notes == 0 and self.md_path.exists():
            text = self.md_path.read_text(encoding="utf-8", errors="ignore")
            sections = [s.strip() for s in re.split(r"\n---\n", text) if s.strip()]
            self.total_notes = max(1, len(sections) - 1) if len(sections) > 1 else (1 if "### " in text else 0)
            if not self.rolling_brief:
                self.rolling_brief = text[-1800:]

    def _sync_obsidian(self):
        if self.obsidian_copy_path:
            try:
                self.obsidian_copy_path.parent.mkdir(parents=True, exist_ok=True)
                self.obsidian_copy_path.write_text(self.read_markdown(), encoding="utf-8")
            except Exception:
                pass

    def add_note(self, ts: str, transcript: str, note_md: str, image_rel_paths: list[str] | None = None):
        block = note_md.strip()
        if image_rel_paths:
            imgs = "\n".join(f"![Board](/sessions/{self.session_dir.name}/{rel})" for rel in image_rel_paths)
            block = f"{block}\n\n{imgs}"

        with self._connect() as conn:
            conn.execute(
                "INSERT INTO notes (ts, transcript, markdown) VALUES (?, ?, ?)",
                (ts, transcript, block),
            )
            conn.commit()

        with self.md_path.open("a", encoding="utf-8") as f:
            f.write(block + "\n\n---\n\n")

        self.total_notes += 1
        self.notes_since_compact += 1
        self._sync_obsidian()

    def read_markdown(self) -> str:
        if not self.md_path.exists():
            return ""
        return self.md_path.read_text(encoding="utf-8", errors="ignore")

    def save_markdown(self, new_md: str):
        self.md_path.write_text(new_md, encoding="utf-8")
        self._sync_obsidian()

    def get_recent_notes(self, limit: int = 3) -> str:
        with self._connect() as conn:
            rows = conn.execute(
                "SELECT markdown FROM notes ORDER BY id DESC LIMIT ?", (limit,)
            ).fetchall()
        if rows:
            return "\n\n".join(r[0] for r in reversed(rows))
        raw = self.read_markdown()
        return raw[-2200:] if raw else ""

    def set_brief(self, brief_text: str):
        self.rolling_brief = brief_text.strip()
        self.notes_since_compact = 0
        with self._connect() as conn:
            conn.execute(
                "INSERT OR REPLACE INTO meta (key, value) VALUES ('rolling_brief', ?)",
                (self.rolling_brief,),
            )
            conn.commit()

    def retrieve_relevant(self, query: str, top_k: int = 3) -> str:
        q_tokens = Counter(_tokenize(query))
        if not q_tokens:
            return ""
        with self._connect() as conn:
            rows = conn.execute("SELECT id, transcript, markdown FROM notes").fetchall()
        if not rows:
            return ""

        scored = []
        for _, tr, md in rows:
            doc_tokens = Counter(_tokenize((tr or "") + " " + (md or "")))
            if not doc_tokens:
                continue
            dot = sum(q_tokens[w] * doc_tokens[w] for w in q_tokens if w in doc_tokens)
            if dot <= 0:
                continue
            norm = math.sqrt(sum(v * v for v in q_tokens.values())) * math.sqrt(sum(v * v for v in doc_tokens.values()))
            score = dot / norm if norm else 0.0
            scored.append((score, md))

        scored.sort(key=lambda x: x[0], reverse=True)
        return "\n\n".join(md for _, md in scored[:top_k])
'@
[System.IO.File]::WriteAllText("$root\memory.py", $memoryCode, $utf8)

# 3. Fix prompts.py so it NEVER prints "Clean Concise Topic Title:" literally
$pPath = "$root\prompts.py"
$pText = [System.IO.File]::ReadAllText($pPath)
$pText = $pText.Replace('short_topic_title="Clean Concise Topic Title"', 'short_topic_title="<Write a short specific topic heading here>"')
$pText = $pText.Replace('### {short_topic_title}', '### <Short Specific Topic Heading>')
[System.IO.File]::WriteAllText($pPath, $pText, $utf8)

# 4. Lazy-import requests in llm_client.py & worker.py + strip accidental placeholder headings
$llmPath = "$root\llm_client.py"
$llmText = [System.IO.File]::ReadAllText($llmPath)
if ($llmText -match "(?m)^import requests\r?\n") {
    $llmText = $llmText -replace "(?m)^import requests\r?\n", ""
    $llmText = $llmText.Replace('def _call_openai_compat(', "def _call_openai_compat(")
    $llmText = $llmText.Replace('meta = OPENAI_COMPAT_ENDPOINTS.get(provider_name)', "import requests`n        meta = OPENAI_COMPAT_ENDPOINTS.get(provider_name)")
    $llmText = $llmText.Replace('b64_images = [base64.b64encode', "import requests`n        b64_images = [base64.b64encode")
    [System.IO.File]::WriteAllText($llmPath, $llmText, $utf8)
}

$wPath = "$root\worker.py"
$wText = [System.IO.File]::ReadAllText($wPath)
$wText = $wText -replace "(?m)^import requests\r?\n", ""
$wText = $wText.Replace('groq_key = self.llm.get_key("groq")', "import requests`n        groq_key = self.llm.get_key(`"groq`")")
$oldClean = 'return re.sub(r"^(#{2,3}\s+)\[\d{1,2}:\d{2}(?::\d{2})?\]\s*", r"\1", text.strip(), flags=re.MULTILINE)'
$newClean = 't = re.sub(r"^(#{2,3}\s+)\[\d{1,2}:\d{2}(?::\d{2})?\]\s*", r"\1", text.strip(), flags=re.MULTILINE); return re.sub(r"^(#{2,3}\s+)(?:Clean Concise Topic Title|Short Specific Topic Heading)\s*:?\s*", r"\1", t, flags=re.MULTILINE | re.IGNORECASE)'
$wText = $wText.Replace($oldClean, $newClean)
[System.IO.File]::WriteAllText($wPath, $wText, $utf8)

# 5. Fast-boot desktop_app.pyw (127.0.0.1 instant 40ms poll, zero IPv6 localhost stall, fast Edge/Chrome app mode)
$desktopCode = @'
import logging
import os
import shutil
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(BASE_DIR))

HOST = "127.0.0.1"
PORT = 8765
URL = f"http://{HOST}:{PORT}"

logging.basicConfig(
    filename=str(BASE_DIR / "app.log"),
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s",
)


def _port_open(timeout: float = 0.08) -> bool:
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
    ]
    for p in candidates:
        if p.exists():
            return str(p)
    return shutil.which("msedge") or shutil.which("chrome")


def _launch_browser_window(browser_exe: str) -> subprocess.Popen:
    profile_dir = BASE_DIR / ".app_profile"
    profile_dir.mkdir(exist_ok=True)
    args = [
        browser_exe,
        f"--app={URL}",
        f"--user-data-dir={profile_dir}",
        "--window-size=940,980",
        "--no-first-run",
        "--no-default-browser-check",
        "--disable-extensions",
        "--disable-background-mode",
    ]
    return subprocess.Popen(args)


def main():
    already_running = _port_open(timeout=0.08)
    browser_exe = _find_app_browser()

    if already_running:
        if browser_exe:
            _launch_browser_window(browser_exe)
        else:
            import webbrowser
            webbrowser.open(URL)
        return

    server_ref = {"server": None, "worker": None}

    def run_server():
        try:
            import uvicorn
            from app import app, worker

            server_ref["worker"] = worker
            cfg = uvicorn.Config(app, host=HOST, port=PORT, log_level="warning")
            srv = uvicorn.Server(cfg)
            server_ref["server"] = srv
            srv.run()
        except Exception:
            logging.exception("Backend server failed")

    t = threading.Thread(target=run_server, daemon=True)
    t.start()

    # Fast 40ms socket readiness check (eliminates IPv6 localhost lag)
    deadline = time.time() + 15.0
    while time.time() < deadline:
        if _port_open(timeout=0.05):
            break
        time.sleep(0.04)

    try:
        if browser_exe:
            proc = _launch_browser_window(browser_exe)
            proc.wait()
        else:
            import webview
            webview.create_window("LectureBrain", URL, width=940, height=960, min_size=(540, 560))
            webview.start()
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
'@
[System.IO.File]::WriteAllText("$root\desktop_app.pyw", $desktopCode, $utf8)

# 6. Mount /vendor in app.py + clean title parser supporting "|", "-", em-dash, and old garbled dashes
$appPath = "$root\app.py"
$appText = [System.IO.File]::ReadAllText($appPath)
if ($appText -notmatch '/vendor') {
    $appText = $appText.Replace(
        'ASSETS_DIR = BASE_DIR / "assets"',
        'ASSETS_DIR = BASE_DIR / "assets"' + "`n" + 'VENDOR_DIR = BASE_DIR / "ui" / "vendor"'
    )
    $appText = $appText.Replace(
        'ASSETS_DIR.mkdir(exist_ok=True)',
        'ASSETS_DIR.mkdir(exist_ok=True)' + "`n" + 'VENDOR_DIR.mkdir(parents=True, exist_ok=True)'
    )
    $appText = $appText.Replace(
        'app.mount("/assets", StaticFiles(directory=str(ASSETS_DIR)), name="assets")',
        'app.mount("/assets", StaticFiles(directory=str(ASSETS_DIR)), name="assets")' + "`n" + 'app.mount("/vendor", StaticFiles(directory=str(VENDOR_DIR)), name="vendor")'
    )
}
$oldParser = @'
def _parse_title(md: str, fallback: str) -> tuple[str, str, str]:
    first = ""
    for line in md.splitlines():
        if line.strip().startswith("# "):
            first = line.strip()[2:].strip()
            break
    title = first or fallback.replace("_", " ")
    sep = "—" if "—" in title else (" - " if " - " in title else None)
    if sep:
        parts = title.split(sep, 1)
        return title, parts[0].strip(), parts[1].strip()
    return title, "", title
'@
$newParser = @'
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
'@
# Replace _parse_title cleanly with regex
$appText = [regex]::Replace($appText, 'def _parse_title\(.*?\n    return title, "", title', $newParser, [System.Text.RegularExpressions.RegexOptions]::Singleline)
[System.IO.File]::WriteAllText($appPath, $appText, $utf8)

# 7. ui/index.html (100% pure ASCII + Top-Center Subject & Top-Left Chapter + PDF Page Numbers + Crisp PDF Colors + Direct Click-to-Edit + Smart Highlighter + Left Hover Sidebar + Zero Browser Alerts + Local Fast Scripts + Smooth UI Animations)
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
    button svg { width: 13.5px; height: 13.5px; flex-shrink: 0; }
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

    /* Workspace + Left Hover-Open / Click-Pin Library Sidebar */
    .workspace { flex: 1; display: flex; min-height: 0; overflow: hidden; position: relative; }
    #hoverRail {
      position: absolute; left: 0; top: 0; bottom: 0; width: 12px; z-index: 28;
      display: flex; align-items: center; justify-content: center; cursor: pointer;
    }
    #hoverRail::after {
      content: ""; width: 4px; height: 48px; border-radius: 99px;
      background: rgba(129, 140, 248, 0.35); transition: background 0.2s, height 0.2s, width 0.2s;
    }
    #hoverRail:hover::after { background: #818cf8; height: 76px; width: 5px; }

    #librarySidebar {
      position: absolute; left: 0; top: 0; bottom: 0; width: 256px; z-index: 32;
      background: var(--panel); border-right: 1px solid var(--border);
      display: flex; flex-direction: column; padding: 11px; gap: 8px;
      transform: translateX(-102%); opacity: 0; pointer-events: none;
      box-shadow: 12px 0 32px rgba(0, 0, 0, 0.42);
      transition: transform 0.28s cubic-bezier(0.22, 1, 0.36, 1), opacity 0.22s ease;
    }
    #librarySidebar.hover-open, #librarySidebar.pinned {
      transform: translateX(0); opacity: 1; pointer-events: auto;
    }
    #librarySidebar.pinned { position: relative; box-shadow: none; flex-shrink: 0; }

    .lib-head { display: flex; justify-content: space-between; align-items: center; font-family: 'Plus Jakarta Sans', sans-serif; font-weight: 800; font-size: 13px; }
    .lib-list { flex: 1; overflow-y: auto; display: flex; flex-direction: column; gap: 6px; padding-right: 2px; }
    .lib-item {
      background: var(--surface); border: 1px solid var(--border); border-radius: 10px;
      padding: 8px 10px; cursor: pointer; display: flex; flex-direction: column; gap: 4px;
      transition: transform 0.16s ease, border-color 0.2s ease, box-shadow 0.2s ease;
    }
    .lib-item:hover { transform: translateX(3px); border-color: #8b5cf6; box-shadow: 0 4px 12px rgba(139,92,246,0.16); }
    .lib-item.selected { border-color: #8b5cf6; background: rgba(139,92,246,0.1); }
    .lib-title { font-weight: 700; font-size: 12.2px; color: var(--text); line-height: 1.3; }
    .lib-meta { font-size: 10.5px; color: var(--muted); display: flex; justify-content: space-between; }
    .lib-actions { display: flex; gap: 5px; margin-top: 2px; }
    .lib-actions button { padding: 2.5px 7px; font-size: 10.5px; }

    .main-col { flex: 1; display: flex; flex-direction: column; min-width: 0; overflow: hidden; }
    .study-bar {
      background: var(--surface); border-bottom: 1px solid var(--border);
      padding: 6px 16px; display: flex; align-items: center; justify-content: space-between; gap: 6px; flex-wrap: wrap;
    }
    main { flex: 1; overflow-y: auto; padding: 20px 28px 40px; line-height: 1.72; position: relative; scroll-behavior: smooth; }
    main.editing-on { outline: 2px dashed rgba(34,197,94,0.55); outline-offset: -8px; background: rgba(34,197,94,0.02); }
    main.hl-cursor { cursor: text; }

    /* Dedicated Clean Two-Tier Document Header (Top-Center Subject + Spaced Top-Left Chapter) */
    .doc-header { margin: 0 0 22px 0; padding-bottom: 14px; border-bottom: 2px solid var(--border); animation: fadeSlideUp 0.35s ease; }
    .doc-subject-row { text-align: center; margin-bottom: 20px; }
    .doc-subject {
      display: inline-block; font-family: 'Plus Jakarta Sans', 'Segoe UI', sans-serif;
      font-size: 14.5px; font-weight: 800; letter-spacing: 2.6px; text-transform: uppercase;
      color: var(--subj-fg); background: var(--subj-bg); border: 1.5px solid var(--subj-bd);
      padding: 5px 20px; border-radius: 999px;
    }
    .doc-chapter {
      text-align: left; font-family: 'Plus Jakarta Sans', 'Segoe UI', sans-serif;
      font-size: 25px; font-weight: 800; letter-spacing: -0.4px; color: var(--chap-fg);
      margin: 0; line-height: 1.25;
    }

    main h1 { font-family: 'Plus Jakarta Sans', 'Segoe UI', sans-serif; font-size: 23px; font-weight: 800; color: var(--chap-fg); margin: 4px 0 16px; }
    main h2 {
      font-family: 'Plus Jakarta Sans', 'Segoe UI', sans-serif; font-size: 17px; font-weight: 800;
      color: var(--t4-fg); background: var(--t4-bg); border-left: 4px solid var(--t4-bd);
      margin: 24px 0 10px; padding: 7px 13px; border-radius: 9px;
    }
    main h3 {
      font-family: 'Plus Jakarta Sans', 'Segoe UI', sans-serif; font-size: 15.8px; font-weight: 800;
      margin: 22px 0 10px; padding: 7px 13px; border-radius: 10px;
      display: flex; align-items: center; gap: 9px; border-left: 4px solid var(--t0-bd);
      background: var(--t0-bg); color: var(--t0-fg);
      animation: fadeSlideUp 0.3s ease;
    }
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
    mark.lb-hl { background: var(--hl-bg); color: var(--hl-text); padding: 1px 4px; border-radius: 4px; cursor: pointer; transition: opacity 0.15s; }
    mark.lb-hl:hover { opacity: 0.78; }

    /* Smooth UI & Mascot Animations */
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

    /* Visual Callout Shapes */
    .thought-wrap { position: relative; margin: 16px 0 30px 6px; max-width: 97%; animation: fadeSlideUp 0.35s ease; }
    .thought-cloud {
      position: relative; background: var(--cloud-bg); color: var(--cloud-text);
      border: 2px solid var(--cloud-border);
      border-radius: 36px 42px 38px 28px / 28px 34px 28px 26px;
      padding: 13px 20px 13px 16px; font-size: 13.6px; line-height: 1.6;
      display: flex; align-items: center; gap: 12px;
      box-shadow: 0 6px 22px rgba(139, 92, 246, 0.16);
      transition: transform 0.22s ease, box-shadow 0.22s ease;
    }
    .thought-cloud:hover { transform: translateY(-2px); box-shadow: 0 10px 26px rgba(139, 92, 246, 0.24); }
    .thought-cloud p, .shape-key p, .shape-trap p, .shape-sticky p { margin: 0; }
    .thought-cloud strong, .shape-key strong, .shape-trap strong, .shape-sticky strong { color: inherit; }
    .callout-body { flex: 1; min-width: 0; }
    .thought-bubbles { position: relative; height: 20px; margin-left: 26px; user-select: none; }
    .thought-bubbles span {
      position: absolute; display: block; border-radius: 50%;
      background: var(--cloud-bg); border: 1.8px solid var(--cloud-border);
      animation: bubbleFloat 3s ease-in-out infinite;
    }
    .thought-bubbles .b1 { width: 14px; height: 14px; top: 2px; left: 10px; }
    .thought-bubbles .b2 { width: 8px; height: 8px; top: 14px; left: -1px; animation-delay: 0.4s; }

    .shape-key {
      position: relative; margin: 14px 0; padding: 12px 16px;
      background: var(--key-bg); color: var(--key-text);
      border: 1.6px solid var(--key-border); border-left: 6px solid var(--key-border);
      border-radius: 6px 16px 16px 6px; display: flex; align-items: center; gap: 12px;
      font-size: 13.6px; line-height: 1.58; animation: fadeSlideUp 0.32s ease;
    }
    .shape-key ul { margin: 4px 0 0; padding-left: 18px; }
    .shape-trap {
      position: relative; margin: 14px 0; padding: 12px 16px;
      background: var(--trap-bg); color: var(--trap-text);
      border: 1.6px dashed var(--trap-border); border-left: 6px solid #e11d48;
      border-radius: 12px; display: flex; align-items: center; gap: 12px;
      font-size: 13.4px; line-height: 1.55; animation: fadeSlideUp 0.32s ease;
    }
    .shape-sticky {
      position: relative; margin: 14px 0; padding: 12px 24px 12px 15px;
      background: var(--sticky-bg); color: var(--sticky-text);
      border: 1.6px solid var(--sticky-border); border-radius: 10px 10px 3px 10px;
      display: flex; align-items: center; gap: 11px; font-size: 13.3px; line-height: 1.55;
      animation: fadeSlideUp 0.32s ease;
    }
    .shape-sticky::after {
      content: ""; position: absolute; right: 0; bottom: 0; width: 18px; height: 18px;
      background: linear-gradient(135deg, var(--sticky-border) 50%, var(--bg) 50%);
      border-top-left-radius: 4px;
    }

    main table { width: 100%; border-collapse: collapse; margin: 14px 0; font-size: 13px; background: var(--table-bg); border-radius: 10px; overflow: hidden; border: 1px solid var(--border); }
    main th, main td { border: 1px solid var(--border); padding: 8px 11px; text-align: left; }
    main th { background: var(--table-head); font-family: 'Plus Jakarta Sans', sans-serif; font-weight: 700; }

    .mermaid-card {
      background: #ffffff; color: #0f172a; border-radius: 14px;
      padding: 18px 16px; margin: 16px 0; overflow-x: auto; text-align: center;
      border: 2px solid #c7d2fe; box-shadow: 0 4px 16px rgba(99, 102, 241, 0.1);
      animation: fadeSlideUp 0.35s ease;
    }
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

    /* Custom In-App Animated Toast (Replaces ugly 127.0.0.1:8765 browser alert!) */
    #toastBox {
      position: fixed; bottom: 68px; left: 50%; transform: translateX(-50%) translateY(20px);
      background: #181d31; color: #f8fafc; border: 1px solid #6366f1;
      border-radius: 999px; padding: 9px 18px; font-size: 12.5px; font-weight: 600;
      box-shadow: 0 10px 28px rgba(0,0,0,0.45); z-index: 90; opacity: 0; pointer-events: none;
      transition: opacity 0.22s ease, transform 0.28s cubic-bezier(0.22,1,0.36,1);
      display: flex; align-items: center; gap: 8px; max-width: 88vw; text-align: center;
    }
    #toastBox.show { opacity: 1; transform: translateX(-50%) translateY(0); }
    #toastBox.warn { border-color: #f59e0b; background: #291c0e; color: #fef3c7; }
    #toastBox.ok { border-color: #22c55e; background: #0e2418; color: #dcfce7; }

    footer { background: var(--panel); border-top: 1px solid var(--border); padding: 8px 12px; display: flex; flex-direction: column; gap: 7px; z-index: 25; }
    .ask-row { display: flex; gap: 7px; }
    .ask-row input { flex: 1; }
    #askAnswer { display: none; background: var(--surface); border: 1px solid var(--border); border-radius: 8px; padding: 10px 12px; max-height: 170px; overflow-y: auto; font-size: 13px; }

    .modal-bg { display: none; position: fixed; inset: 0; background: rgba(0,0,0,0.72); backdrop-filter: blur(4px); align-items: center; justify-content: center; z-index: 70; }
    .modal { background: var(--panel); border: 1px solid var(--border); border-radius: 14px; width: 93%; max-width: 480px; max-height: 92vh; overflow-y: auto; padding: 18px; display: flex; flex-direction: column; gap: 10px; animation: modalPop 0.24s cubic-bezier(0.22,1,0.36,1); }
    .modal.wide { max-width: 640px; }
    .modal h3 { margin: 0 0 2px; color: var(--text); font-family: 'Plus Jakarta Sans', sans-serif; }
    .section-lbl { font-size: 11px; font-weight: 700; text-transform: uppercase; letter-spacing: 0.6px; color: var(--accent); margin-top: 6px; border-bottom: 1px solid var(--border); padding-bottom: 3px; }
    .field { display: flex; flex-direction: column; gap: 4px; font-size: 12px; color: var(--muted); }
    .hint { font-size: 11px; color: var(--muted); opacity: 0.85; }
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

    /* Branded Print PDF: High-Contrast Solid Headings + Page Numbers + Watermark + Corner Signature */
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
      header, .statusbar, .resume-banner, #logDrawer, #hoverRail, #librarySidebar, .study-bar, footer, .modal-bg, .screen-signature, #toastBox { display: none !important; }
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

      #printWatermark {
        display: flex !important; position: fixed; inset: 0; align-items: center; justify-content: center;
        flex-direction: column; gap: 10px; pointer-events: none; z-index: 0; opacity: 0.05; transform: rotate(-24deg);
      }
      #printWatermark img { width: 170px; height: 170px; }
      #printWatermark span { font-family: 'Plus Jakarta Sans', 'Segoe UI', sans-serif; font-size: 38px; font-weight: 800; letter-spacing: 3px; color: #0f172a; }

      #printFooter {
        display: flex !important; position: fixed; bottom: 0; right: 0; align-items: center; gap: 5px;
        font-family: 'Plus Jakarta Sans', 'Segoe UI', sans-serif; font-size: 9.5px; font-weight: 600; font-style: italic;
        color: #64748b; z-index: 5; background: rgba(255,255,255,0.9); padding: 2px 5px; border-radius: 4px;
      }
      #printFooter img { width: 13px; height: 13px; }
    }
  </style>
</head>
<body>
  <div id="printWatermark">
    <img src="/assets/logo.svg" alt="" />
    <span>LECTUREBRAIN</span>
  </div>
  <div id="printFooter">
    <img src="/assets/logo.svg" alt="" />
    <span>Live generated by LectureBrain</span>
  </div>
  <div id="toastBox"></div>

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

  <!-- Clean Custom Confirm Dialog (Replaces browser confirm) -->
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
      <label class="check-row">
        <input type="checkbox" id="cfgDiagrams" checked />
        Auto-draw Flowcharts &amp; Concept Diagrams (Mermaid)
      </label>
      <label class="check-row">
        <input type="checkbox" id="cfgScreenshots" />
        Embed raw video screenshots in notes (Off = cleaner)
      </label>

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
    const STYLE_LABELS = {
      smart_concise: "Smart Concise",
      detailed: "Detailed + AI Brain",
      short_revision: "Short Revision",
      flip_cards: "Flip Cards",
    };
    const PROVIDER_HINTS = {
      gemini: "Get free key at aistudio.google.com",
      groq: "Get free key at console.groq.com (also unlocks <1s Groq Whisper)",
      deepseek: "Get key at platform.deepseek.com (auto-reads slides via Vision Bridge)",
      kimi: "Get key at platform.moonshot.ai (auto-reads slides via Vision Bridge)",
      openrouter: "Get free key at openrouter.ai/keys (use openrouter/free or any model ID)",
      huggingface: "Get free token at huggingface.co/settings/tokens",
    };

    const MASCOT_OWL = `<svg class="mascot mascot-owl" viewBox="0 0 36 36" fill="none">
      <circle cx="18" cy="19" r="13" fill="#7c3aed"/>
      <path d="M9 11 L13 15 L8 16 Z" fill="#a78bfa"/>
      <path d="M27 11 L23 15 L28 16 Z" fill="#a78bfa"/>
      <circle cx="13.5" cy="18" r="3.6" fill="#fff"/>
      <circle cx="22.5" cy="18" r="3.6" fill="#fff"/>
      <circle class="eye" cx="14" cy="18" r="1.7" fill="#1e1b4b"/>
      <circle class="eye" cx="22" cy="18" r="1.7" fill="#1e1b4b"/>
      <path d="M16 22 L18 24.8 L20 22 Z" fill="#fbbf24"/>
      <path d="M18 2 L19.4 5.5 L23 7 L19.4 8.5 L18 12 L16.6 8.5 L13 7 L16.6 5.5 Z" fill="#f43f5e"/>
    </svg>`;
    const MASCOT_ATOM = `<svg class="mascot mascot-atom" viewBox="0 0 36 36" fill="none">
      <g class="ring">
        <ellipse cx="18" cy="18" rx="14" ry="6" stroke="#2dd4bf" stroke-width="2" transform="rotate(30 18 18)"/>
        <ellipse cx="18" cy="18" rx="14" ry="6" stroke="#38bdf8" stroke-width="2" transform="rotate(-30 18 18)"/>
        <ellipse cx="18" cy="18" rx="14" ry="6" stroke="#5eead4" stroke-width="1.8" transform="rotate(90 18 18)"/>
      </g>
      <circle cx="18" cy="18" r="4.5" fill="#14b8a6"/>
      <circle cx="18" cy="18" r="2" fill="#ecfeff"/>
    </svg>`;
    const MASCOT_TRAP = `<svg class="mascot mascot-trap" viewBox="0 0 36 36" fill="none">
      <path d="M18 4 L33 30 H3 Z" fill="#f97316" stroke="#fbbf24" stroke-width="2" stroke-linejoin="round"/>
      <circle cx="15" cy="20" r="1.6" fill="#fff"/>
      <circle cx="21" cy="20" r="1.6" fill="#fff"/>
      <path d="M14.5 25.5 Q18 23 21.5 25.5" stroke="#fff" stroke-width="2" stroke-linecap="round"/>
      <rect x="17" y="10.5" width="2" height="5.5" rx="1" fill="#fff"/>
    </svg>`;
    const MASCOT_STAR = `<svg class="mascot mascot-star" viewBox="0 0 36 36" fill="none">
      <path d="M18 3 L22.2 12.2 L32 13.4 L24.8 20.2 L26.7 30 L18 25.1 L9.3 30 L11.2 20.2 L4 13.4 L13.8 12.2 Z" fill="#facc15" stroke="#eab308" stroke-width="1.8" stroke-linejoin="round"/>
      <circle cx="15" cy="17.5" r="1.5" fill="#422006"/>
      <circle cx="21" cy="17.5" r="1.5" fill="#422006"/>
      <path d="M15.5 21.2 Q18 23.2 20.5 21.2" stroke="#422006" stroke-width="1.6" stroke-linecap="round"/>
    </svg>`;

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

    function initMermaid() {
      if (!mermaidReady && window.mermaid) {
        mermaid.initialize({
          startOnLoad: false,
          theme: "base",
          securityLevel: "loose",
          flowchart: { htmlLabels: false, curve: "basis", padding: 20, nodeSpacing: 38, rankSpacing: 44, useMaxWidth: true },
          themeVariables: {
            fontFamily: "Segoe UI, Arial, sans-serif",
            fontSize: "13px",
            primaryColor: "#ede9fe",
            primaryTextColor: "#1e1b4b",
            primaryBorderColor: "#6d28d9",
            lineColor: "#6366f1",
            secondaryColor: "#ccfbf1",
            tertiaryColor: "#ffe4e6",
            edgeLabelBackground: "#ffffff"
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

    /* Hover-to-open & Click-to-pin Left Library Sidebar */
    function openLibraryHover() {
      clearTimeout(libCloseTimer);
      if (libPinned) return;
      const sb = document.getElementById("librarySidebar");
      if (!sb.classList.contains("hover-open")) {
        sb.classList.add("hover-open");
        loadLibrary();
      }
    }
    function cancelLibraryClose() { clearTimeout(libCloseTimer); }
    function scheduleLibraryClose() {
      if (libPinned) return;
      clearTimeout(libCloseTimer);
      libCloseTimer = setTimeout(() => {
        document.getElementById("librarySidebar").classList.remove("hover-open");
      }, 240);
    }
    function toggleLibraryPin() {
      libPinned = !libPinned;
      const sb = document.getElementById("librarySidebar");
      const btn = document.getElementById("libBtn");
      const pinBtn = document.getElementById("pinBtn");
      sb.classList.toggle("pinned", libPinned);
      sb.classList.remove("hover-open");
      btn.classList.toggle("pinned", libPinned);
      pinBtn.textContent = libPinned ? "Unpin" : "Pin";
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
      clean = clean.replace(/\$\$([\s\S]+?)\$\$/g, (m) => {
        mathStore.push(m);
        return `@@LBMATH${mathStore.length - 1}@@`;
      });
      clean = clean.replace(/(?<!\\)\$([^$\n]+?)\$/g, (m) => {
        mathStore.push(m);
        return `@@LBMATH${mathStore.length - 1}@@`;
      });
      return { clean, mathStore };
    }

    function restoreMath(html, mathStore) {
      return html.replace(/@@LBMATH(\d+)@@/g, (_, idx) => mathStore[Number(idx)] || "");
    }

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

      // Split cleanly on |, em-dash, garbled dash, or " - "
      const parts = raw.split(/\s*(?:\||(?:\u00e2\u20ac[\u201c\u201d\u0094]?)|\u2014|\u2013|\s-\s)\s*/);
      let subj = "", chap = raw;
      if (parts.length >= 2 && parts[0].trim() && parts[1].trim()) {
        subj = parts[0].trim();
        chap = parts.slice(1).join(" ").trim();
      }
      const hdr = document.createElement("div");
      hdr.className = "doc-header";
      hdr.innerHTML =
        (subj ? `<div class="doc-subject-row"><div class="doc-subject">${subj}</div></div>` : "") +
        `<div class="doc-chapter">${chap}</div>`;
      h1.replaceWith(hdr);
    }

    function upgradeShapes(el) {
      el.querySelectorAll("blockquote").forEach((bq) => {
        const html = bq.innerHTML;
        if (/\[!BRAIN\]/i.test(html)) {
          const wrap = document.createElement("div");
          wrap.className = "thought-wrap";
          wrap.dataset.callout = "BRAIN";
          wrap.innerHTML =
            `<div class="thought-cloud"><span contenteditable="false">${MASCOT_OWL}</span><div class="callout-body">${stripLabel(html)}</div></div>` +
            `<div class="thought-bubbles" contenteditable="false"><span class="b1"></span><span class="b2"></span></div>`;
          bq.replaceWith(wrap);
        } else if (/\[!(KEY|FORMULA)\]/i.test(html)) {
          const box = document.createElement("div");
          box.className = "shape-key";
          box.dataset.callout = "KEY";
          box.innerHTML = `<span contenteditable="false">${MASCOT_ATOM}</span><div class="callout-body">${stripLabel(html)}</div>`;
          bq.replaceWith(box);
        } else if (/\[!TRAP\]/i.test(html)) {
          const box = document.createElement("div");
          box.className = "shape-trap";
          box.dataset.callout = "TRAP";
          box.innerHTML = `<span contenteditable="false">${MASCOT_TRAP}</span><div class="callout-body">${stripLabel(html)}</div>`;
          bq.replaceWith(box);
        } else if (/\[!(NOTE|TIP)\]/i.test(html)) {
          const box = document.createElement("div");
          box.className = "shape-sticky";
          box.dataset.callout = "NOTE";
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
          const txt = document.createTextNode(mk.textContent);
          mk.replaceWith(txt);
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
          li.innerHTML =
            `<div class="flip-q">Q: ${qHtml}</div>` +
            `<div class="flip-hint" contenteditable="false">Click card to reveal answer</div>` +
            `<div class="flip-a"><strong>Answer:</strong> ${aHtml}</div>`;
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

    /* Lossless DOM -> Markdown Serializer for Direct Click-to-Edit & Visual Highlighting */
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
      if (tag === "code") return `\`${inner}\``;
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
          if (code) blocks.push("```mermaid\n" + code + "\n```");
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
          const prefix = ordered ? `${i + 1}. ` : "- ";
          return prefix + inlineToMd(li).trim();
        }).join("\n");
      }
      if (tag === "table") {
        const rows = Array.from(node.querySelectorAll("tr")).map((tr) =>
          Array.from(tr.children).map((td) => inlineToMd(td).replace(/\|/g, "\\|").trim())
        );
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
      if (!sid) {
        showToast("Start or open a saved chapter first to save edits.", "warn");
        return false;
      }
      const el = document.getElementById("notesContainer");
      const newMd = domToMarkdown(el);
      const res = await api("/api/notes/save", { session_id: sid, markdown: newMd });
      if (res.ok) {
        lastMarkdown = newMd;
        if (toastMsg) showToast(toastMsg, "ok", 1800);
        return true;
      }
      showToast(res.message || "Could not save changes.", "warn");
      return false;
    }

    /* Direct Click-to-Type Edit Mode */
    async function toggleDirectEdit() {
      const el = document.getElementById("notesContainer");
      const btn = document.getElementById("editBtn");
      if (!isEditMode) {
        if (!currentTargetSession()) {
          showToast("Start or open a lecture from Library first to edit.", "warn");
          return;
        }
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

    function onNotesDoubleClick() {
      if (!isEditMode && !isHighlightMode && currentTargetSession()) {
        toggleDirectEdit();
      }
    }

    /* Smart Yellow Highlighter (Works on selection OR Pen Mode) */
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
      try {
        range.surroundContents(mark);
      } catch (e) {
        const frag = range.extractContents();
        mark.appendChild(frag);
        range.insertNode(mark);
      }
      sel.removeAllRanges();
      await persistDomAsMarkdown("Highlighted! Click yellow text anytime to remove.");
      await renderMd(container, lastMarkdown, true);
      return true;
    }

    async function handleHighlightClick() {
      if (!currentTargetSession()) {
        showToast("Open or record a lecture first to highlight notes.", "warn");
        return;
      }
      if (isEditMode) await toggleDirectEdit();
      const didHighlight = await applyHighlightToSelection();
      if (didHighlight) return;
      setHighlightMode(!isHighlightMode);
      showToast(
        isHighlightMode
          ? "Highlighter ON — drag your mouse across any text to highlight it."
          : "Highlighter OFF",
        isHighlightMode ? "ok" : "info",
        2800
      );
    }

    async function onNotesMouseUp() {
      if (isHighlightMode && !isEditMode) {
        await applyHighlightToSelection();
      }
    }

    async function api(path, body = null, method = "POST") {
      const opts = body ? { method, headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) } : { method };
      return (await fetch(path, opts)).json();
    }

    /* Library Sidebar & Resume Chapter */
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
        card.innerHTML =
          `<div class="lib-title">${s.title}</div>` +
          `<div class="lib-meta"><span>${s.blocks} topics</span><span>${s.updated}</span></div>` +
          `<div class="lib-actions">` +
            `<button class="soft-teal">Resume</button>` +
            `<button style="color:#f87171;">Delete</button>` +
          `</div>`;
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

    function backToLive() {
      viewingSessionId = "";
      lastMarkdown = "";
      document.getElementById("viewingPill").textContent = "";
      poll();
      loadLibrary();
    }

    function prepareResume(id, subj, chap, title) {
      resumeSessionId = id;
      viewingSessionId = id;
      document.getElementById("subject").value = subj || "";
      document.getElementById("chapter").value = chap || title || "";
      document.getElementById("resumeText").textContent = `Continuing "${title}" - click Start to append new notes`;
      document.getElementById("resumeBanner").style.display = "flex";
      openPastSession(id, title, subj, chap);
    }
    function clearResume() { resumeSessionId = ""; document.getElementById("resumeBanner").style.display = "none"; }

    async function deleteSession(id) {
      const ok = await customConfirm("Delete Saved Chapter", "This chapter and its notes will be removed permanently.");
      if (!ok) return;
      const res = await api("/api/sessions/" + encodeURIComponent(id), null, "DELETE");
      if (!res.ok && res.error) showToast(res.error, "warn");
      else showToast("Chapter deleted.", "ok");
      if (viewingSessionId === id) backToLive();
      loadLibrary();
    }

    /* Video Area Cropper */
    async function pickVideoArea() {
      const btn = document.getElementById("cropBtn");
      const old = btn.textContent;
      btn.textContent = "Drag on screen...";
      btn.disabled = true;
      try {
        const res = await api("/api/pick-region");
        if (res.ok) {
          document.getElementById("areaBadge").textContent = `CROP ${res.bbox.width}x${res.bbox.height}`;
          showToast(`Video area locked (${res.bbox.width}x${res.bbox.height})`, "ok");
        } else if (res.message && res.message !== "Selection cancelled.") {
          showToast(res.message, "warn");
        }
      } finally {
        btn.textContent = old;
        btn.disabled = false;
      }
    }

    /* Interactive Timed MCQ Quiz */
    async function startQuiz() {
      const btn = document.getElementById("quizBtn");
      const old = btn.textContent;
      btn.disabled = true;
      btn.textContent = "Building...";
      try {
        const res = await api("/api/quiz", { session_id: currentTargetSession() });
        if (!res.ok) { showToast(res.message || "Could not build quiz.", "warn"); return; }
        quizQuestions = res.questions;
        quizIdx = 0; quizScore = 0; quizSeconds = quizQuestions.length * 40;
        document.getElementById("quizModal").style.display = "flex";
        startQuizTimer();
        renderQuizQuestion();
      } finally {
        btn.disabled = false;
        btn.textContent = old;
      }
    }

    function startQuizTimer() {
      clearInterval(quizInterval);
      const tick = () => {
        const m = String(Math.floor(quizSeconds / 60)).padStart(2, "0");
        const s = String(quizSeconds % 60).padStart(2, "0");
        document.getElementById("quizTimer").textContent = `${m}:${s}`;
        if (quizSeconds <= 0) { clearInterval(quizInterval); showQuizResult(); }
        quizSeconds--;
      };
      tick();
      quizInterval = setInterval(tick, 1000);
    }

    function renderQuizQuestion() {
      const q = quizQuestions[quizIdx];
      document.getElementById("quizNextBtn").style.display = "none";
      const body = document.getElementById("quizBody");
      body.innerHTML =
        `<div class="hint">Question ${quizIdx + 1} of ${quizQuestions.length} &nbsp;|&nbsp; Score: ${quizScore}</div>` +
        `<div class="quiz-q">${q.q}</div>` +
        `<div class="quiz-opts" id="quizOpts"></div>` +
        `<div class="quiz-exp" id="quizExp"></div>`;
      const optsEl = document.getElementById("quizOpts");
      (q.options || []).forEach((opt, i) => {
        const b = document.createElement("button");
        b.className = "quiz-opt";
        b.textContent = `${String.fromCharCode(65 + i)}. ${opt}`;
        b.onclick = () => selectQuizOpt(i, q.answer_index, q.explanation || "");
        optsEl.appendChild(b);
      });
      if (window.renderMathInElement) {
        renderMathInElement(body, { delimiters: [{ left: "$$", right: "$$", display: true }, { left: "$", right: "$", display: false }] });
      }
    }

    function selectQuizOpt(chosen, correct, explanation) {
      document.querySelectorAll("#quizOpts .quiz-opt").forEach((b, i) => {
        b.disabled = true;
        if (i === correct) b.classList.add("correct");
        else if (i === chosen) b.classList.add("wrong");
      });
      if (chosen === correct) quizScore++;
      const exp = document.getElementById("quizExp");
      exp.style.display = "block";
      exp.innerHTML = `<strong>${chosen === correct ? "Correct!" : "Review:"}</strong> ${explanation}`;
      if (window.renderMathInElement) {
        renderMathInElement(exp, { delimiters: [{ left: "$$", right: "$$", display: true }, { left: "$", right: "$", display: false }] });
      }
      const nextBtn = document.getElementById("quizNextBtn");
      nextBtn.style.display = "inline-flex";
      nextBtn.textContent = quizIdx + 1 < quizQuestions.length ? "Next Question ->" : "See Final Score";
    }

    function nextQuizQ() { quizIdx++; if (quizIdx < quizQuestions.length) renderQuizQuestion(); else showQuizResult(); }
    function showQuizResult() {
      clearInterval(quizInterval);
      document.getElementById("quizNextBtn").style.display = "none";
      const pct = Math.round((quizScore / Math.max(1, quizQuestions.length)) * 100);
      document.getElementById("quizBody").innerHTML =
        `<div style="text-align:center; padding:18px 8px;">` +
          `<div style="font-size:34px; font-weight:800; color:#8b5cf6;">${quizScore} / ${quizQuestions.length} (${pct}%)</div>` +
          `<p style="color:var(--muted); margin-top:8px;">${pct >= 80 ? "Strong chapter grip! You are exam-ready." : "Good run! Highlight the tricky bullets and try once more."}</p>` +
        `</div>`;
    }
    function closeQuiz() { clearInterval(quizInterval); document.getElementById("quizModal").style.display = "none"; }

    /* Anki, Wrap-Up, PDF & Markdown Export */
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
      const old = btn.textContent;
      btn.disabled = true;
      btn.textContent = "Writing...";
      try {
        const res = await api("/api/wrapup", { session_id: currentTargetSession() });
        if (!res.ok && res.message) showToast(res.message, "warn");
        else if (res.markdown) {
          lastMarkdown = res.markdown;
          await renderMd(document.getElementById("notesContainer"), res.markdown, true);
          showToast("Chapter Revision Sheet & Top 5 Questions added!", "ok");
        }
      } finally {
        btn.disabled = false;
        btn.textContent = old;
      }
    }

    function toggleLogs() {
      const d = document.getElementById("logDrawer");
      d.style.display = d.style.display === "block" ? "none" : "block";
      d.scrollTop = d.scrollHeight;
    }

    async function toggleStartStop() {
      if (isRunning) {
        await api("/api/stop");
        if (libPinned) loadLibrary();
      } else {
        if (isEditMode) await toggleDirectEdit();
        const resId = resumeSessionId;
        viewingSessionId = "";
        document.getElementById("viewingPill").textContent = "";
        await api("/api/start", {
          subject: document.getElementById("subject").value,
          chapter: document.getElementById("chapter").value,
          resume_session_id: resId,
        });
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
      draftKeys = Object.assign({}, s.api_keys || {});
      draftModels = Object.assign({}, s.cloud_models || {});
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
        api_keys: draftKeys,
        cloud_models: draftModels,
        speech_engine: document.getElementById("cfgSpeech").value,
        note_style: document.getElementById("cfgStyle").value,
        include_diagrams: document.getElementById("cfgDiagrams").checked,
        include_screenshots: document.getElementById("cfgScreenshots").checked,
        tick_seconds: parseInt(document.getElementById("cfgTick").value),
        capture_region: document.getElementById("cfgRegion").value,
        obsidian_vault_folder: document.getElementById("cfgObsidian").value,
      });
      closeSettings();
      showToast("Settings saved!", "ok", 1800);
      poll();
    }

    async function askBrain() {
      const inp = document.getElementById("askInput");
      const q = inp.value.trim();
      if (!q) return;
      const box = document.getElementById("askAnswer");
      box.style.display = "block";
      box.innerHTML = "<em>Thinking...</em>";
      const res = await api("/api/ask", { question: q, session_id: currentTargetSession() });
      await renderMd(box, res.answer || "No answer.", false);
      inp.value = "";
    }

    async function poll() {
      try {
        const st = await (await fetch("/api/status")).json();
        failCount = 0;
        isRunning = st.running;
        isPaused = st.paused;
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

    window.addEventListener("DOMContentLoaded", () => {
      poll();
      setInterval(poll, 2000);
    });
  </script>
</body>
</html>
'@
[System.IO.File]::WriteAllText("$root\ui\index.html", $htmlCode, $utf8)

# 8. Measure pure backend boot time & Launch
& "$root\.venv\Scripts\python.exe" -c "import time, sys; t0=time.time(); sys.path.insert(0, r'$root'); import app; print(f'TWEAK 6 INSTALLED! Backend boot: {time.time()-t0:.2f}s')"
if ($LASTEXITCODE -eq 0) {
    Start-Process -FilePath "$root\.venv\Scripts\pythonw.exe" -ArgumentList "`"$root\desktop_app.pyw`"" -WorkingDirectory $root
}