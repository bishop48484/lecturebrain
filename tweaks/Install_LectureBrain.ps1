$ErrorActionPreference = "Stop"

Write-Host "=================================================" -ForegroundColor Cyan
Write-Host "   LectureBrain - Desktop Software Installer     " -ForegroundColor Cyan
Write-Host "   Gemini 4 + Auto Local Ollama Offline Backup   " -ForegroundColor Cyan
Write-Host "=================================================" -ForegroundColor Cyan
Write-Host ""

function Write-Utf8NoBom {
    param([string]$Path, [string]$Content)
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Content, $utf8NoBom)
}

# --- 1. Auto-detect PC Hardware for Local Fallback ---
$vramMB = 0
try {
    $smi = & nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits 2>$null
    if ($smi) { $vramMB = [int](($smi | Select-Object -First 1).Trim()) }
} catch { $vramMB = 0 }

$ramGB = 8
try {
    $ramGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
} catch { $ramGB = 8 }

if ($vramMB -ge 11000) {
    $hwTier = "High GPU ($([math]::Round($vramMB/1024))GB VRAM)"
    $ollamaModel = "gemma4:12b"
    $whisperModel = "small"
} elseif ($vramMB -ge 5500) {
    $hwTier = "Mid GPU ($([math]::Round($vramMB/1024))GB VRAM)"
    $ollamaModel = "qwen3.5:4b"
    $whisperModel = "small"
} elseif ($ramGB -ge 14) {
    $hwTier = "CPU Laptop (${ramGB}GB RAM)"
    $ollamaModel = "qwen3.5:2b"
    $whisperModel = "base"
} else {
    $hwTier = "Basic Laptop (${ramGB}GB RAM)"
    $ollamaModel = "qwen3.5:0.8b"
    $whisperModel = "tiny"
}

Write-Host "[Hardware Detected] $hwTier" -ForegroundColor Green
Write-Host " -> Auto Offline Model : $ollamaModel" -ForegroundColor Yellow
Write-Host " -> Auto Speech Engine : faster-whisper ($whisperModel)" -ForegroundColor Yellow
Write-Host ""

# --- 2. Check / Install Python 3.12 ---
$pyCmd = $null
foreach ($cand in @("python", "py")) {
    try {
        $ver = & $cand --version 2>$null
        if ($ver -match "Python 3\.(1[0-9]|[9])") { $pyCmd = $cand; break }
    } catch {}
}
if (-not $pyCmd) {
    Write-Host "Installing Python 3.12 automatically..." -ForegroundColor Yellow
    winget install -e --id Python.Python.3.12 --accept-package-agreements --accept-source-agreements
    $env:Path = [System.Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [System.Environment]::GetEnvironmentVariable("Path","User")
    $pyCmd = "python"
}

# --- 3. Check / Optional Install Ollama ---
$hasOllama = $false
try {
    if (& ollama --version 2>$null) { $hasOllama = $true }
} catch {}

if (-not $hasOllama) {
    $ans = Read-Host "Install Ollama for free offline backup during 8-10hr lectures? (Y/N)"
    if ($ans -match "^[Yy]") {
        Write-Host "Installing Ollama..." -ForegroundColor Yellow
        winget install -e --id Ollama.Ollama --accept-package-agreements --accept-source-agreements
        $env:Path = [System.Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [System.Environment]::GetEnvironmentVariable("Path","User")
        $hasOllama = $true
    }
}

# --- 4. Ask for Gemini API Key ---
Write-Host ""
$geminiKey = Read-Host "Paste your Gemini API Key (or press Enter to add it later inside the app)"
$geminiKey = $geminiKey.Trim()

# --- 5. Install cleanly into C:\Users\<You>\LectureBrain ---
$root = Join-Path $env:USERPROFILE "LectureBrain"
New-Item -ItemType Directory -Path $root -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $root "ui") -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $root "sessions") -Force | Out-Null

Write-Host "`nCreating software files in $root ..." -ForegroundColor Green

# requirements.txt
Write-Utf8NoBom (Join-Path $root "requirements.txt") @'
fastapi>=0.115.0
uvicorn>=0.32.0
google-genai>=2.34.0
faster-whisper>=1.1.0
PyAudioWPatch>=0.2.12.7
mss>=9.0.1
Pillow>=10.4.0
numpy>=1.26.0
requests>=2.32.0
'@

# config.json
$cfgObj = [ordered]@{
    provider               = if ($geminiKey) { "hybrid" } else { "ollama" }
    hardware_tier          = $hwTier
    gemini_api_key         = $geminiKey
    gemini_primary_model   = "gemini-4-hydrogen"
    gemini_fallback_model  = "gemini-3.8-flash"
    ollama_url             = "http://127.0.0.1:11434"
    ollama_model           = $ollamaModel
    whisper_model          = $whisperModel
    tick_seconds           = 45
    audio_overlap_seconds  = 4
    silence_rms_threshold  = 120
    frame_sample_seconds   = 5
    frame_diff_threshold   = 8.0
    max_frames_per_tick    = 2
    monitor_index          = 1
    output_language        = "English"
    compact_every_n_notes  = 15
    obsidian_vault_folder  = ""
}
Write-Utf8NoBom (Join-Path $root "config.json") ($cfgObj | ConvertTo-Json -Depth 5)

# prompts.py
Write-Utf8NoBom (Join-Path $root "prompts.py") @'
SYSTEM_PROMPT = """You are LectureBrain, an elite academic note-taker and subject tutor watching a live lecture alongside a student.
Your job is to give the student TWO simultaneous benefits in every note block:
1. Crisp, exam-ready lecture notes grounded strictly in what the teacher said and wrote on the board/slides (translate spoken Hinglish/regional phrasing cleanly into clear {output_language} while preserving exact technical terms and formulas).
2. Your own expert reasoning ("AI Brain") - short intuition, hidden connections, derivation logic, and common exam traps - so the student understands deeper without pausing the lecture.

STRICT RULES:
- If the transcript and screenshots contain ONLY banter, greetings, mic/audio checks, ads, breaks, motivation talk, or exact repetition of what is already in the Rolling Brief, respond with ONLY the exact text: NO_NEW_INFO
- Never invent formulas or facts that contradict the teacher or board. If a board equation clarifies messy speech, trust the board equation.
- Use standard LaTeX for math: inline `$E = mc^2$` and display `$$...$$`.
- Keep every block scannable, dense, and zero-fluff so a student can read it in 10 seconds while listening.

OUTPUT FORMAT (Markdown, use ONLY when new chapter-relevant substance appeared):
### [{timestamp}] {short_topic_title}

**Lecture Notes**
- Bullet points of core definitions, derivation steps, formulas, or examples covered in this window.

**AI Brain (Intuition & Traps)**
- **Why it works:** 1-2 crisp lines explaining the underlying mental model or link to earlier concepts.
- **Exam trap / edge case:** 1 line on what students usually mess up here (omit only if none applies).
"""

def build_tick_prompt(
    subject: str,
    chapter: str,
    timestamp: str,
    rolling_brief: str,
    rag_context: str,
    transcript: str,
    num_images: int,
    output_language: str = "English",
) -> tuple[str, str]:
    sys_prompt = SYSTEM_PROMPT.format(
        output_language=output_language,
        timestamp=timestamp,
        short_topic_title="Concise Topic Title",
    )
    user_prompt = f"""SUBJECT: {subject or 'General'}
CHAPTER: {chapter or 'Live Lecture'}
TIMESTAMP: {timestamp}

--- ROLLING CHAPTER BRIEF (what was already covered) ---
{rolling_brief or 'Start of lecture.'}

--- RELEVANT EARLIER NOTES (RAG memory) ---
{rag_context or 'None yet.'}

--- LAST WINDOW TRANSCRIPT ---
{transcript}

--- ATTACHED CHANGED BOARD/SLIDE SCREENSHOTS ---
{num_images} screenshot(s) attached showing new visual changes during this window.

Analyze the transcript and screenshots. Output `NO_NEW_INFO` if there is nothing genuinely new/important for this chapter. Otherwise, write the structured Markdown note block."""
    return sys_prompt, user_prompt


COMPACT_PROMPT = """Compress the following running lecture brief and recent note blocks into a tight, structured Chapter Brief (under 250 words).
Keep ONLY:
1. Current sub-topic
2. Active formulas/symbols defined so far
3. Key concepts already covered (so the note-taker does not repeat them)

Output plain concise bullet points only."""


ASK_BRAIN_PROMPT = """You are LectureBrain Tutor. Answer the student's doubt clearly, concisely, and directly using the live lecture context below plus your deep subject knowledge.
Use LaTeX (`$...$` / `$$...$$`) for equations. Keep it practical so the student can get back to the lecture quickly.

--- CHAPTER BRIEF ---
{brief}

--- RELEVANT LECTURE NOTES (RAG) ---
{rag_context}

--- STUDENT DOUBT ---
{question}
"""
'@

# memory.py
Write-Utf8NoBom (Join-Path $root "memory.py") @'
import json
import math
import os
import re
import sqlite3
import threading
from collections import Counter
from pathlib import Path

STOPWORDS = {
    "the", "is", "in", "at", "of", "a", "an", "and", "or", "to", "for", "on",
    "with", "as", "by", "this", "that", "it", "be", "are", "was", "were",
    "from", "we", "you", "they", "he", "she", "so", "if", "not", "but", "can",
    "will", "have", "has", "had", "do", "does", "did", "about", "into", "then",
}


def _tokenize(text: str) -> list[str]:
    tokens = re.findall(r"[a-zA-Z0-9_]+", text.lower())
    return [t for t in tokens if len(t) > 2 and t not in STOPWORDS]


class LectureMemory:
    def __init__(self, session_dir: Path, subject: str, chapter: str, obsidian_copy_path: Path | None = None):
        self.session_dir = session_dir
        self.session_dir.mkdir(parents=True, exist_ok=True)
        (self.session_dir / "images").mkdir(exist_ok=True)

        self.db_path = self.session_dir / "memory.db"
        self.md_path = self.session_dir / "notes.md"
        self.brief_path = self.session_dir / "brief.json"
        self.obsidian_copy_path = obsidian_copy_path
        self.lock = threading.Lock()

        self.subject = subject or "General"
        self.chapter = chapter or "Live Lecture"
        self.rolling_brief = ""
        self.notes_since_compact = 0
        self.total_notes = 0

        self._init_db()
        self._init_markdown()

    def _init_db(self):
        with sqlite3.connect(self.db_path) as conn:
            conn.execute(
                """
                CREATE TABLE IF NOT EXISTS note_blocks (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    timestamp TEXT NOT NULL,
                    transcript TEXT NOT NULL,
                    markdown TEXT NOT NULL,
                    tokens_json TEXT NOT NULL
                )
                """
            )
            conn.commit()

    def _init_markdown(self):
        if not self.md_path.exists():
            header = (
                f"# {self.subject} - {self.chapter}\n\n"
                f"> Generated live by **LectureBrain** (Notes + AI Brain)\n\n---\n\n"
            )
            self._write_atomic(self.md_path, header)
            if self.obsidian_copy_path:
                self.obsidian_copy_path.parent.mkdir(parents=True, exist_ok=True)
                self._write_atomic(self.obsidian_copy_path, header)

    @staticmethod
    def _write_atomic(path: Path, text: str):
        tmp = path.with_suffix(path.suffix + ".tmp")
        tmp.write_text(text, encoding="utf-8")
        os.replace(tmp, path)

    def add_note(self, timestamp: str, transcript: str, markdown: str, image_rel_paths: list[str]):
        block = markdown.strip()
        if image_rel_paths:
            img_lines = "\n".join(
                f"![Board snapshot {timestamp}](/sessions/{self.session_dir.name}/{rel})"
                for rel in image_rel_paths
            )
            block = f"{block}\n\n{img_lines}"
        block_with_sep = f"{block}\n\n---\n\n"
        tokens = _tokenize(transcript + " " + markdown)

        with self.lock:
            with sqlite3.connect(self.db_path) as conn:
                conn.execute(
                    "INSERT INTO note_blocks (timestamp, transcript, markdown, tokens_json) VALUES (?, ?, ?, ?)",
                    (timestamp, transcript, block, json.dumps(tokens)),
                )
                conn.commit()

            current = self.md_path.read_text(encoding="utf-8") if self.md_path.exists() else ""
            self._write_atomic(self.md_path, current + block_with_sep)

            if self.obsidian_copy_path:
                obs_block = markdown.strip()
                if image_rel_paths:
                    abs_imgs = "\n".join(
                        f"![Board snapshot {timestamp}]({(self.session_dir / rel).as_posix()})"
                        for rel in image_rel_paths
                    )
                    obs_block = f"{obs_block}\n\n{abs_imgs}"
                obs_curr = self.obsidian_copy_path.read_text(encoding="utf-8") if self.obsidian_copy_path.exists() else ""
                self._write_atomic(self.obsidian_copy_path, obs_curr + obs_block + "\n\n---\n\n")

            self.total_notes += 1
            self.notes_since_compact += 1

    def retrieve_relevant(self, query_text: str, top_k: int = 3) -> str:
        query_tokens = Counter(_tokenize(query_text))
        if not query_tokens:
            return ""
        with self.lock:
            with sqlite3.connect(self.db_path) as conn:
                rows = conn.execute("SELECT id, timestamp, markdown, tokens_json FROM note_blocks").fetchall()
        if not rows:
            return ""

        n_docs = len(rows)
        doc_freq = Counter()
        parsed_docs = []
        for row_id, ts, md, tok_json in rows:
            toks = Counter(json.loads(tok_json))
            parsed_docs.append((row_id, ts, md, toks))
            for t in toks:
                doc_freq[t] += 1

        scored = []
        for row_id, ts, md, toks in parsed_docs:
            score = 0.0
            for qt, qcount in query_tokens.items():
                if qt in toks:
                    idf = math.log((n_docs + 1) / (doc_freq[qt] + 1)) + 1.0
                    score += (1 + math.log(toks[qt])) * idf * qcount
            if score > 0:
                scored.append((score, ts, md))

        scored.sort(key=lambda x: x[0], reverse=True)
        return "\n\n".join(md for _, _, md in scored[:top_k])

    def get_recent_notes(self, limit: int = 15) -> str:
        with self.lock:
            with sqlite3.connect(self.db_path) as conn:
                rows = conn.execute("SELECT markdown FROM note_blocks ORDER BY id DESC LIMIT ?", (limit,)).fetchall()
        return "\n\n".join(r[0] for r in reversed(rows))

    def set_brief(self, brief_text: str):
        with self.lock:
            self.rolling_brief = brief_text.strip()
            self.notes_since_compact = 0
            self.brief_path.write_text(
                json.dumps({"brief": self.rolling_brief, "total_notes": self.total_notes}, indent=2),
                encoding="utf-8",
            )

    def read_markdown(self) -> str:
        with self.lock:
            return self.md_path.read_text(encoding="utf-8") if self.md_path.exists() else ""
'@

# llm_client.py (Gemini 4 primary + Ollama local fallback)
Write-Utf8NoBom (Join-Path $root "llm_client.py") @'
import base64
import os
import time
from pathlib import Path
import requests
from google import genai
from google.genai import types


class LLMClient:
    def __init__(self, config: dict):
        self.reload(config)

    def reload(self, config: dict):
        self.config = config
        self.provider = config.get("provider", "hybrid").lower()
        self.api_key = config.get("gemini_api_key") or os.environ.get("GEMINI_API_KEY", "")
        self.gemini_primary = config.get("gemini_primary_model", "gemini-4-hydrogen")
        self.gemini_fallback = config.get("gemini_fallback_model", "gemini-3.8-flash")
        self.ollama_url = config.get("ollama_url", "http://127.0.0.1:11434").rstrip("/")
        self.ollama_model = config.get("ollama_model", "qwen3.5:4b")
        self.last_engine_used = "Ready"
        self._cloud_cooldown_until = 0.0
        self._genai_client = genai.Client(api_key=self.api_key) if self.api_key else None

    def _call_gemini(self, model_name: str, system_prompt: str, user_prompt: str, image_paths: list[Path]) -> str:
        if not self._genai_client:
            raise RuntimeError("Gemini API key missing (click Settings gear icon to add it).")
        contents: list = [user_prompt]
        for img_path in image_paths:
            if img_path.exists():
                contents.append(types.Part.from_bytes(data=img_path.read_bytes(), mime_type="image/jpeg"))
        resp = self._genai_client.models.generate_content(
            model=model_name,
            contents=contents,
            config=types.GenerateContentConfig(
                system_instruction=system_prompt,
                temperature=0.2,
            ),
        )
        self._cloud_cooldown_until = 0.0
        self.last_engine_used = f"Gemini ({model_name})"
        return (resp.text or "").strip()

    def _call_ollama(self, system_prompt: str, user_prompt: str, image_paths: list[Path]) -> str:
        b64_images = [base64.b64encode(p.read_bytes()).decode("utf-8") for p in image_paths if p.exists()]
        user_msg: dict = {"role": "user", "content": user_prompt}
        if b64_images:
            user_msg["images"] = b64_images

        payload = {
            "model": self.ollama_model,
            "messages": [{"role": "system", "content": system_prompt}, user_msg],
            "stream": False,
            "options": {"num_ctx": 8192, "temperature": 0.2},
        }
        try:
            r = requests.post(f"{self.ollama_url}/api/chat", json=payload, timeout=180)
            r.raise_for_status()
        except requests.exceptions.ConnectionError:
            raise RuntimeError("Ollama is not running on this PC.")
        self.last_engine_used = f"Local Ollama ({self.ollama_model})"
        return r.json().get("message", {}).get("content", "").strip()

    def generate(self, system_prompt: str, user_prompt: str, image_paths: list[Path] | None = None) -> str:
        imgs = image_paths or []
        errors = []

        use_gemini = self.provider in ("gemini", "hybrid") and self._genai_client
        if use_gemini and (self.provider == "gemini" or time.time() >= self._cloud_cooldown_until):
            for model in (self.gemini_primary, self.gemini_fallback):
                try:
                    return self._call_gemini(model, system_prompt, user_prompt, imgs)
                except Exception as exc:
                    err_str = str(exc)
                    errors.append(f"{model}: {err_str}")
                    if "429" in err_str or "RESOURCE_EXHAUSTED" in err_str.upper():
                        self._cloud_cooldown_until = time.time() + 300

        if self.provider in ("ollama", "hybrid"):
            try:
                return self._call_ollama(system_prompt, user_prompt, imgs)
            except Exception as exc:
                errors.append(f"Ollama: {exc}")

        raise RuntimeError(" | ".join(errors) or "Add a Gemini API key in Settings or start Ollama.")
'@

# worker.py
Write-Utf8NoBom (Join-Path $root "worker.py") @'
import os
import tempfile
import threading
import time
import wave
from datetime import datetime
from pathlib import Path

import mss
import numpy as np
from faster_whisper import WhisperModel
from PIL import Image

try:
    import pyaudiowpatch as pyaudio
except ImportError:
    pyaudio = None

from llm_client import LLMClient
from memory import LectureMemory
from prompts import COMPACT_PROMPT, build_tick_prompt


def _format_elapsed(seconds: float) -> str:
    s = int(max(0, seconds))
    h, rem = divmod(s, 3600)
    m, sec = divmod(rem, 60)
    return f"{h:02d}:{m:02d}:{sec:02d}"


def _detect_whisper_device() -> tuple[str, str]:
    try:
        import ctranslate2
        if ctranslate2.get_cuda_device_count() > 0:
            return "cuda", "int8_float16"
    except Exception:
        pass
    return "cpu", "int8"


class LectureWorker:
    def __init__(self, config: dict, base_dir: Path):
        self.config = config
        self.base_dir = base_dir
        self.sessions_root = base_dir / "sessions"
        self.sessions_root.mkdir(exist_ok=True)

        self.llm = LLMClient(config)
        self.whisper: WhisperModel | None = None
        self.memory: LectureMemory | None = None

        self.running = False
        self.paused = False
        self.status_text = "Ready - play your lecture and click Start"
        self.tick_count = 0
        self.skipped_count = 0
        self.start_time = 0.0
        self.session_id = ""

        self._audio_lock = threading.Lock()
        self._audio_chunks: list[bytes] = []
        self._overlap_chunks: list[bytes] = []
        self._sample_rate = 48000
        self._channels = 2
        self._sample_width = 2

        self._frame_lock = threading.Lock()
        self._pending_frames: list[Image.Image] = []
        self._last_gray_thumb: np.ndarray | None = None

        self._stop_event = threading.Event()
        self._force_tick_event = threading.Event()
        self._threads: list[threading.Thread] = []

    def update_config(self, new_config: dict):
        self.config = new_config
        self.llm.reload(new_config)

    def start(self, subject: str, chapter: str):
        if self.running:
            return
        self.running = True
        self.paused = False
        self._stop_event.clear()
        self._force_tick_event.clear()
        self.status_text = "Starting speech engine (first time may take ~1 min)..."
        threading.Thread(target=self._boot_session, args=(subject, chapter), daemon=True).start()

    def _boot_session(self, subject: str, chapter: str):
        try:
            if self.whisper is None:
                device, compute_type = _detect_whisper_device()
                model_size = self.config.get("whisper_model", "small")
                self.status_text = f"Loading speech engine ({model_size} on {device})..."
                self.whisper = WhisperModel(model_size, device=device, compute_type=compute_type)

            if self._stop_event.is_set():
                return

            safe_name = "".join(c if c.isalnum() or c in "-_ " else "" for c in (chapter or subject or "lecture")).strip()
            safe_name = safe_name.replace(" ", "_")[:40] or "lecture"
            stamp = datetime.now().strftime("%Y%m%d_%H%M%S")
            self.session_id = f"{stamp}_{safe_name}"
            session_dir = self.sessions_root / self.session_id

            obs_path = None
            obs_folder = (self.config.get("obsidian_vault_folder") or "").strip()
            if obs_folder:
                obs_path = Path(obs_folder) / f"{self.session_id}.md"

            self.memory = LectureMemory(session_dir, subject, chapter, obsidian_copy_path=obs_path)
            self.tick_count = 0
            self.skipped_count = 0
            self.start_time = time.time()
            self._audio_chunks.clear()
            self._overlap_chunks.clear()
            self._pending_frames.clear()
            self._last_gray_thumb = None

            self._threads = [
                threading.Thread(target=self._audio_loop, daemon=True),
                threading.Thread(target=self._screen_loop, daemon=True),
                threading.Thread(target=self._tick_loop, daemon=True),
            ]
            for t in self._threads:
                t.start()
            self.status_text = "Listening & watching lecture in background..."
        except Exception as exc:
            self.running = False
            self.status_text = f"Startup error: {exc}"

    def pause(self):
        self.paused = True
        self.status_text = "Paused"

    def resume(self):
        self.paused = False
        self.status_text = "Listening & watching lecture in background..."

    def force_tick(self):
        if self.running:
            self._force_tick_event.set()

    def stop(self):
        if not self.running:
            return
        self.running = False
        self._stop_event.set()
        self._force_tick_event.set()
        for t in self._threads:
            t.join(timeout=3)
        self._threads.clear()
        self.status_text = "Stopped - notes saved"

    def _get_loopback_device(self, p):
        try:
            return p.get_default_wasapi_loopback()
        except Exception:
            wasapi_info = p.get_host_api_info_by_type(pyaudio.paWASAPI)
            default_speakers = p.get_device_info_by_index(wasapi_info["defaultOutputDevice"])
            if default_speakers.get("isLoopbackDevice"):
                return default_speakers
            for loopback in p.get_loopback_device_info_generator():
                if default_speakers["name"] in loopback["name"]:
                    return loopback
            raise RuntimeError("No Windows speaker audio device found.")

    def _audio_loop(self):
        if pyaudio is None:
            self.status_text = "Audio error: PyAudioWPatch missing."
            return
        try:
            with pyaudio.PyAudio() as p:
                dev = self._get_loopback_device(p)
                self._channels = int(dev["maxInputChannels"])
                self._sample_rate = int(dev["defaultSampleRate"])
                self._sample_width = p.get_sample_size(pyaudio.paInt16)

                def callback(in_data, frame_count, time_info, status):
                    if not self.paused:
                        with self._audio_lock:
                            self._audio_chunks.append(in_data)
                    return (in_data, pyaudio.paContinue)

                with p.open(
                    format=pyaudio.paInt16,
                    channels=self._channels,
                    rate=self._sample_rate,
                    frames_per_buffer=1024,
                    input=True,
                    input_device_index=dev["index"],
                    stream_callback=callback,
                ):
                    while not self._stop_event.is_set():
                        time.sleep(0.25)
        except Exception as exc:
            self.status_text = f"Audio error: {exc}"

    def _screen_loop(self):
        sample_every = float(self.config.get("frame_sample_seconds", 5))
        diff_thresh = float(self.config.get("frame_diff_threshold", 8.0))
        max_keep = int(self.config.get("max_frames_per_tick", 2))
        mon_idx = int(self.config.get("monitor_index", 1))

        with mss.mss() as sct:
            while not self._stop_event.is_set():
                if not self.paused:
                    try:
                        monitors = sct.monitors
                        mon = monitors[mon_idx] if mon_idx < len(monitors) else monitors[1]
                        shot = sct.grab(mon)
                        img = Image.frombytes("RGB", shot.size, shot.bgra, "raw", "BGRX")
                        thumb = np.asarray(img.convert("L").resize((160, 90)), dtype=np.float32)

                        changed = True
                        if self._last_gray_thumb is not None:
                            diff = float(np.mean(np.abs(thumb - self._last_gray_thumb)))
                            changed = diff >= diff_thresh

                        if changed:
                            self._last_gray_thumb = thumb
                            img.thumbnail((1280, 720))
                            with self._frame_lock:
                                self._pending_frames.append(img)
                                if len(self._pending_frames) > max_keep:
                                    self._pending_frames = self._pending_frames[-max_keep:]
                    except Exception:
                        pass
                self._stop_event.wait(sample_every)

    def _tick_loop(self):
        while not self._stop_event.is_set():
            tick_sec = int(self.config.get("tick_seconds", 45))
            self._force_tick_event.wait(timeout=tick_sec)
            self._force_tick_event.clear()
            if self._stop_event.is_set():
                break
            if self.paused:
                continue
            self._process_tick()

    def _process_tick(self):
        self.tick_count += 1
        ts = _format_elapsed(time.time() - self.start_time)

        with self._audio_lock:
            new_chunks = self._audio_chunks
            self._audio_chunks = []

        if not new_chunks:
            self.skipped_count += 1
            self.status_text = f"[{ts}] Quiet - skipped"
            return

        overlap_sec = int(self.config.get("audio_overlap_seconds", 4))
        bytes_per_sec = self._sample_rate * self._channels * self._sample_width
        tail_bytes_needed = overlap_sec * bytes_per_sec

        combined_bytes = b"".join(self._overlap_chunks + new_chunks)
        new_bytes_only = b"".join(new_chunks)
        self._overlap_chunks = [new_bytes_only[-tail_bytes_needed:]] if len(new_bytes_only) > tail_bytes_needed else [new_bytes_only]

        samples = np.frombuffer(new_bytes_only, dtype=np.int16).astype(np.float32)
        rms = float(np.sqrt(np.mean(samples ** 2))) if samples.size else 0.0
        if rms < float(self.config.get("silence_rms_threshold", 120)):
            self.skipped_count += 1
            self.status_text = f"[{ts}] Silent window - skipped"
            return

        with self._frame_lock:
            frames = self._pending_frames
            self._pending_frames = []

        tmp_wav = None
        temp_img_paths: list[Path] = []
        try:
            self.status_text = f"[{ts}] Transcribing..."
            fd, tmp_wav_str = tempfile.mkstemp(suffix=".wav")
            os.close(fd)
            tmp_wav = Path(tmp_wav_str)
            with wave.open(str(tmp_wav), "wb") as wf:
                wf.setnchannels(self._channels)
                wf.setsampwidth(self._sample_width)
                wf.setframerate(self._sample_rate)
                wf.writeframes(combined_bytes)

            segments, _ = self.whisper.transcribe(str(tmp_wav), vad_filter=True, beam_size=1)
            transcript = " ".join(seg.text.strip() for seg in segments if seg.text.strip()).strip()
            if len(transcript) < 15:
                self.skipped_count += 1
                self.status_text = f"[{ts}] No speech - skipped"
                return

            for idx, im in enumerate(frames):
                p = Path(tempfile.gettempdir()) / f"lb_{self.session_id}_{self.tick_count}_{idx}.jpg"
                im.save(p, format="JPEG", quality=80)
                temp_img_paths.append(p)

            self.status_text = f"[{ts}] Writing notes..."
            rag_ctx = self.memory.retrieve_relevant(transcript, top_k=3)
            sys_prompt, user_prompt = build_tick_prompt(
                subject=self.memory.subject,
                chapter=self.memory.chapter,
                timestamp=ts,
                rolling_brief=self.memory.rolling_brief,
                rag_context=rag_ctx,
                transcript=transcript,
                num_images=len(temp_img_paths),
                output_language=self.config.get("output_language", "English"),
            )

            output = self.llm.generate(sys_prompt, user_prompt, temp_img_paths)
            if not output or "NO_NEW_INFO" in output.upper()[:30]:
                self.skipped_count += 1
                self.status_text = f"[{ts}] Filler skipped"
                return

            saved_rel_paths = []
            if temp_img_paths:
                best_src = temp_img_paths[-1]
                rel = f"images/tick_{self.tick_count:04d}.jpg"
                dest = self.memory.session_dir / rel
                dest.write_bytes(best_src.read_bytes())
                saved_rel_paths.append(rel)

            self.memory.add_note(ts, transcript, output, saved_rel_paths)
            self.status_text = f"[{ts}] Note added ({self.llm.last_engine_used})"

            compact_n = int(self.config.get("compact_every_n_notes", 15))
            if self.memory.notes_since_compact >= compact_n:
                self._compact_brief()

        except Exception as exc:
            self.status_text = f"[{ts}] Error: {exc}"
        finally:
            if tmp_wav and tmp_wav.exists():
                tmp_wav.unlink(missing_ok=True)
            for p in temp_img_paths:
                p.unlink(missing_ok=True)

    def _compact_brief(self):
        try:
            recent = self.memory.get_recent_notes(limit=15)
            user_text = f"PREVIOUS BRIEF:\n{self.memory.rolling_brief}\n\nRECENT NOTES:\n{recent}"
            new_brief = self.llm.generate(COMPACT_PROMPT, user_text)
            if new_brief:
                self.memory.set_brief(new_brief)
        except Exception:
            pass
'@

# app.py
Write-Utf8NoBom (Join-Path $root "app.py") @'
import json
from pathlib import Path

from fastapi import FastAPI
from fastapi.responses import FileResponse, PlainTextResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel

from prompts import ASK_BRAIN_PROMPT
from worker import LectureWorker

BASE_DIR = Path(__file__).resolve().parent
CONFIG_PATH = BASE_DIR / "config.json"
SESSIONS_DIR = BASE_DIR / "sessions"
SESSIONS_DIR.mkdir(exist_ok=True)

config = json.loads(CONFIG_PATH.read_text(encoding="utf-8"))
worker = LectureWorker(config, BASE_DIR)

app = FastAPI(title="LectureBrain")
app.mount("/sessions", StaticFiles(directory=str(SESSIONS_DIR)), name="sessions")


class StartRequest(BaseModel):
    subject: str = "Physics"
    chapter: str = "Live Lecture"


class AskRequest(BaseModel):
    question: str


class SettingsRequest(BaseModel):
    gemini_api_key: str = ""
    provider: str = "hybrid"
    tick_seconds: int = 45
    obsidian_vault_folder: str = ""


@app.get("/")
def serve_ui():
    return FileResponse(BASE_DIR / "ui" / "index.html")


@app.get("/api/status")
def get_status():
    return {
        "running": worker.running,
        "paused": worker.paused,
        "status_text": worker.status_text,
        "skipped_count": worker.skipped_count,
        "total_notes": worker.memory.total_notes if worker.memory else 0,
        "engine": worker.llm.last_engine_used,
    }


@app.get("/api/settings")
def get_settings():
    return {
        "gemini_api_key": config.get("gemini_api_key", ""),
        "provider": config.get("provider", "hybrid"),
        "tick_seconds": config.get("tick_seconds", 45),
        "obsidian_vault_folder": config.get("obsidian_vault_folder", ""),
        "hardware_tier": config.get("hardware_tier", "Auto"),
        "ollama_model": config.get("ollama_model", "qwen3.5:4b"),
    }


@app.post("/api/settings")
def save_settings(req: SettingsRequest):
    config["gemini_api_key"] = req.gemini_api_key.strip()
    config["provider"] = req.provider
    config["tick_seconds"] = max(20, min(180, int(req.tick_seconds)))
    config["obsidian_vault_folder"] = req.obsidian_vault_folder.strip().replace("\\", "/")
    CONFIG_PATH.write_text(json.dumps(config, indent=2), encoding="utf-8")
    worker.update_config(config)
    return {"ok": True}


@app.get("/api/notes", response_class=PlainTextResponse)
def get_notes():
    if not worker.memory:
        return (
            "# Welcome to LectureBrain\n\n"
            "1. Open your lecture (YouTube, Zoom, or recorded video).\n"
            "2. Type your **Subject** & **Chapter** above and click **Start**.\n"
            "3. Keep this window beside your video — or minimize it and let it write notes silently in the background.\n\n"
            "> Need to add/change your Gemini API key or speed? Click the **Settings (⚙)** icon at the top right."
        )
    return worker.memory.read_markdown()


@app.post("/api/start")
def start_session(req: StartRequest):
    worker.start(req.subject, req.chapter)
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
    return {"ok": True}


@app.post("/api/force-tick")
def force_tick():
    worker.force_tick()
    return {"ok": True}


@app.post("/api/ask")
def ask_brain(req: AskRequest):
    if not worker.memory:
        return {"answer": "Click **Start** on a lecture first so LectureBrain has live context."}
    rag = worker.memory.retrieve_relevant(req.question, top_k=4)
    prompt = ASK_BRAIN_PROMPT.format(
        brief=worker.memory.rolling_brief or "Early in lecture.",
        rag_context=rag or worker.memory.get_recent_notes(limit=3),
        question=req.question,
    )
    try:
        ans = worker.llm.generate("You are a sharp, concise academic tutor.", prompt)
        return {"answer": ans}
    except Exception as exc:
        return {"answer": f"Could not answer right now: {exc}"}


@app.get("/api/download")
def download_md():
    if not worker.memory or not worker.memory.md_path.exists():
        return PlainTextResponse("No active session notes yet.", status_code=404)
    return FileResponse(worker.memory.md_path, media_type="text/markdown", filename=f"{worker.session_id}.md")
'@

# desktop_app.pyw (Runs silently in background + opens clean standalone desktop app window)
Write-Utf8NoBom (Join-Path $root "desktop_app.pyw") @'
import os
import socket
import subprocess
import sys
import threading
import time
import webbrowser
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent
LOG_FILE = BASE_DIR / "app.log"
log_fp = open(LOG_FILE, "a", encoding="utf-8", buffering=1)
sys.stdout = log_fp
sys.stderr = log_fp

import uvicorn
from app import app, worker

HOST = "127.0.0.1"
PORT = 8765
URL = f"http://{HOST}:{PORT}"


def is_port_open(host: str, port: int) -> bool:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.settimeout(0.5)
        return s.connect_ex((host, port)) == 0


def find_app_browser() -> str | None:
    candidates = [
        Path(os.environ.get("PROGRAMFILES(X86)", "")) / "Microsoft/Edge/Application/msedge.exe",
        Path(os.environ.get("PROGRAMFILES", "")) / "Microsoft/Edge/Application/msedge.exe",
        Path(os.environ.get("PROGRAMFILES", "")) / "Google/Chrome/Application/chrome.exe",
        Path(os.environ.get("PROGRAMFILES(X86)", "")) / "Google/Chrome/Application/chrome.exe",
        Path(os.environ.get("LOCALAPPDATA", "")) / "BraveSoftware/Brave-Browser/Application/brave.exe",
        Path(os.environ.get("PROGRAMFILES", "")) / "BraveSoftware/Brave-Browser/Application/brave.exe",
    ]
    for c in candidates:
        if c.exists():
            return str(c)
    return None


def main():
    already_running = is_port_open(HOST, PORT)
    if not already_running:
        uv_cfg = uvicorn.Config(app, host=HOST, port=PORT, log_level="warning")
        server = uvicorn.Server(uv_cfg)
        server.install_signal_handlers = lambda: None
        threading.Thread(target=server.run, daemon=True).start()
        for _ in range(40):
            if is_port_open(HOST, PORT):
                break
            time.sleep(0.25)

    browser = find_app_browser()
    profile_dir = BASE_DIR / "app_window_profile"
    profile_dir.mkdir(exist_ok=True)

    if browser:
        proc = subprocess.Popen([
            browser,
            f"--app={URL}",
            f"--user-data-dir={profile_dir}",
            "--window-size=560,900",
            "--no-first-run",
            "--no-default-browser-check",
        ])
        proc.wait()
        if not already_running:
            worker.stop()
        os._exit(0)
    else:
        webbrowser.open(URL)
        while True:
            time.sleep(1)


if __name__ == "__main__":
    main()
'@

# ui/index.html (Clean standalone desktop UI with in-app Settings modal)
Write-Utf8NoBom (Join-Path $root "ui\index.html") @'
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>LectureBrain</title>
  <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.css" />
  <script src="https://cdn.jsdelivr.net/npm/marked/marked.min.js"></script>
  <script src="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.js"></script>
  <script src="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/contrib/auto-render.min.js"></script>
  <style>
    :root {
      --bg: #0b0c10; --panel: #13151c; --border: #252834;
      --text: #e8eaef; --muted: #9aa0b0; --accent: #dc2626; --accent-hover: #b91c1c; --ok: #22c55e;
    }
    * { box-sizing: border-box; }
    body { margin: 0; font-family: system-ui, -apple-system, Segoe UI, sans-serif; background: var(--bg); color: var(--text); height: 100vh; display: flex; flex-direction: column; overflow: hidden; }
    header { background: var(--panel); border-bottom: 1px solid var(--border); padding: 10px 14px; display: flex; flex-direction: column; gap: 8px; }
    .top-row { display: flex; align-items: center; justify-content: space-between; gap: 8px; }
    .brand { font-weight: 800; letter-spacing: 0.6px; font-size: 15px; color: #fff; }
    .brand span { color: var(--accent); }
    .controls { display: flex; gap: 6px; flex-wrap: wrap; align-items: center; }
    input, select { background: var(--bg); color: var(--text); border: 1px solid var(--border); border-radius: 6px; padding: 6px 9px; font-size: 13px; }
    button { background: var(--border); color: var(--text); border: none; border-radius: 6px; padding: 6px 11px; font-size: 12.5px; font-weight: 600; cursor: pointer; }
    button.primary { background: var(--accent); color: #fff; }
    button.primary:hover { background: var(--accent-hover); }
    button:hover { opacity: 0.9; }
    .statusbar { background: #101218; border-bottom: 1px solid var(--border); padding: 6px 14px; font-size: 11.5px; color: var(--muted); display: flex; justify-content: space-between; align-items: center; gap: 8px; }
    .dot { display: inline-block; width: 8px; height: 8px; border-radius: 50%; background: #64748b; margin-right: 6px; }
    .dot.live { background: var(--ok); box-shadow: 0 0 8px var(--ok); }
    main { flex: 1; overflow-y: auto; padding: 16px 20px; line-height: 1.65; }
    main h1, main h2, main h3 { color: #fff; margin-top: 18px; }
    main h3 { border-left: 3px solid var(--accent); padding-left: 10px; font-size: 15.5px; }
    main img { max-width: 100%; border-radius: 8px; border: 1px solid var(--border); margin: 8px 0; }
    main hr { border: none; border-top: 1px solid var(--border); margin: 18px 0; }
    main blockquote { border-left: 3px solid var(--border); margin: 8px 0; padding-left: 12px; color: var(--muted); }
    footer { background: var(--panel); border-top: 1px solid var(--border); padding: 10px 14px; display: flex; flex-direction: column; gap: 8px; }
    .ask-row { display: flex; gap: 8px; }
    .ask-row input { flex: 1; }
    #askAnswer { display: none; background: #0f1117; border: 1px solid var(--border); border-radius: 8px; padding: 10px 12px; max-height: 180px; overflow-y: auto; font-size: 13px; }
    .modal-bg { display: none; position: fixed; inset: 0; background: rgba(0,0,0,0.72); align-items: center; justify-content: center; z-index: 50; }
    .modal { background: var(--panel); border: 1px solid var(--border); border-radius: 10px; width: 92%; max-width: 420px; padding: 18px; display: flex; flex-direction: column; gap: 11px; }
    .modal h3 { margin: 0 0 4px; color: #fff; }
    .field { display: flex; flex-direction: column; gap: 4px; font-size: 12px; color: var(--muted); }
    .modal-actions { display: flex; justify-content: flex-end; gap: 8px; margin-top: 6px; }
  </style>
</head>
<body>
  <header>
    <div class="top-row">
      <div class="brand">LECTURE<span>BRAIN</span></div>
      <div class="controls">
        <button onclick="forceTick()" title="Write a note right now">Capture Now</button>
        <button onclick="window.location='/api/download'" title="Save Markdown notes">Export .md</button>
        <button onclick="openSettings()" title="Settings">&#9881; Settings</button>
      </div>
    </div>
    <div class="controls">
      <input id="subject" placeholder="Subject" value="Physics" style="flex:1; min-width:90px" />
      <input id="chapter" placeholder="Chapter name" value="Live Lecture" style="flex:1.4; min-width:120px" />
      <button class="primary" id="startStopBtn" onclick="toggleStartStop()">Start</button>
      <button id="pauseBtn" onclick="togglePause()" style="display:none">Pause</button>
    </div>
  </header>

  <div class="statusbar">
    <div><span class="dot" id="liveDot"></span><span id="statusText">Ready</span></div>
    <div>
      <span id="statsText">Notes: 0</span> &nbsp;|&nbsp;
      <label><input type="checkbox" id="autoScroll" checked /> Auto-scroll</label>
    </div>
  </div>

  <main id="notesContainer"></main>

  <footer>
    <div id="askAnswer"></div>
    <div class="ask-row">
      <input id="askInput" placeholder="Ask AI Brain a doubt about this lecture..." onkeydown="if(event.key==='Enter') askBrain()" />
      <button class="primary" onclick="askBrain()">Ask</button>
    </div>
  </footer>

  <div class="modal-bg" id="settingsModal">
    <div class="modal">
      <h3>LectureBrain Settings</h3>
      <div class="field">
        <label>Gemini API Key (from aistudio.google.com)</label>
        <input id="cfgKey" type="password" placeholder="Paste Gemini API key here" />
      </div>
      <div class="field">
        <label>AI Mode</label>
        <select id="cfgProvider">
          <option value="hybrid">Hybrid (Gemini 4 -> Local Ollama Backup)</option>
          <option value="gemini">Gemini 4 Cloud Only</option>
          <option value="ollama">Local Ollama Offline Only</option>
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
    let lastMarkdown = "";
    let isRunning = false;
    let isPaused = false;

    async function api(path, body = null) {
      const opts = body ? { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) } : { method: "POST" };
      return (await fetch(path, opts)).json();
    }

    async function toggleStartStop() {
      if (isRunning) {
        await api("/api/stop");
      } else {
        await api("/api/start", {
          subject: document.getElementById("subject").value,
          chapter: document.getElementById("chapter").value,
        });
      }
      poll();
    }

    async function togglePause() {
      await api(isPaused ? "/api/resume" : "/api/pause");
      poll();
    }

    async function forceTick() { await api("/api/force-tick"); }

    async function openSettings() {
      const s = await (await fetch("/api/settings")).json();
      document.getElementById("cfgKey").value = s.gemini_api_key || "";
      document.getElementById("cfgProvider").value = s.provider || "hybrid";
      document.getElementById("cfgTick").value = String(s.tick_seconds || 45);
      document.getElementById("cfgObsidian").value = s.obsidian_vault_folder || "";
      document.getElementById("cfgHwInfo").textContent = `Detected PC: ${s.hardware_tier} | Offline backup: ${s.ollama_model}`;
      document.getElementById("settingsModal").style.display = "flex";
    }

    function closeSettings() { document.getElementById("settingsModal").style.display = "none"; }

    async function saveSettings() {
      await api("/api/settings", {
        gemini_api_key: document.getElementById("cfgKey").value,
        provider: document.getElementById("cfgProvider").value,
        tick_seconds: parseInt(document.getElementById("cfgTick").value),
        obsidian_vault_folder: document.getElementById("cfgObsidian").value,
      });
      closeSettings();
      poll();
    }

    async function askBrain() {
      const inp = document.getElementById("askInput");
      const q = inp.value.trim();
      if (!q) return;
      const box = document.getElementById("askAnswer");
      box.style.display = "block";
      box.innerHTML = "<em>Thinking...</em>";
      const res = await api("/api/ask", { question: q });
      box.innerHTML = marked.parse(res.answer || "No answer.");
      renderMathInElement(box, { delimiters: [{left:"$$",right:"$$",display:true},{left:"$",right:"$",display:false}] });
      inp.value = "";
    }

    async function poll() {
      try {
        const st = await (await fetch("/api/status")).json();
        isRunning = st.running;
        isPaused = st.paused;
        document.getElementById("startStopBtn").textContent = isRunning ? "Stop" : "Start";
        document.getElementById("pauseBtn").style.display = isRunning ? "inline-block" : "none";
        document.getElementById("pauseBtn").textContent = isPaused ? "Resume" : "Pause";
        document.getElementById("statusText").textContent = st.status_text;
        document.getElementById("statsText").textContent = `Notes: ${st.total_notes}`;
        document.getElementById("liveDot").className = isRunning && !isPaused ? "dot live" : "dot";

        const md = await (await fetch("/api/notes")).text();
        if (md !== lastMarkdown) {
          lastMarkdown = md;
          const el = document.getElementById("notesContainer");
          el.innerHTML = marked.parse(md);
          renderMathInElement(el, { delimiters: [{left:"$$",right:"$$",display:true},{left:"$",right:"$",display:false}] });
          if (document.getElementById("autoScroll").checked) {
            el.scrollTop = el.scrollHeight;
          }
        }
      } catch (e) {}
    }

    poll();
    setInterval(poll, 3000);
  </script>
</body>
</html>
'@

# --- 6. Pull Ollama Fallback Model ---
if ($hasOllama) {
    Write-Host "`nDownloading offline backup model ($ollamaModel)..." -ForegroundColor Cyan
    try {
        & ollama pull $ollamaModel
    } catch {
        Write-Host "Skipped Ollama model pull for now (open Ollama app later and run: ollama pull $ollamaModel)." -ForegroundColor Yellow
    }
}

# --- 7. Create Virtual Env & Install Packages ---
Write-Host "`nInstalling software libraries (takes 2-3 mins once)..." -ForegroundColor Cyan
Push-Location $root
& $pyCmd -m venv .venv
$venvPy = Join-Path $root ".venv\Scripts\python.exe"
$venvPyw = Join-Path $root ".venv\Scripts\pythonw.exe"
& $venvPy -m pip install --upgrade pip
& $venvPy -m pip install -r requirements.txt
Pop-Location

# --- 8. Create Clean Desktop Shortcut Icon ---
$WshShell = New-Object -ComObject WScript.Shell
$shortcutPath = Join-Path $env:USERPROFILE "Desktop\LectureBrain.lnk"
$Shortcut = $WshShell.CreateShortcut($shortcutPath)
$Shortcut.TargetPath = $venvPyw
$Shortcut.Arguments = "`"$(Join-Path $root 'desktop_app.pyw')`""
$Shortcut.WorkingDirectory = $root
$Shortcut.Description = "LectureBrain - Live AI Lecture Note-Taker"
$Shortcut.Save()

Write-Host "`n=================================================" -ForegroundColor Green
Write-Host " Installation Complete!                          " -ForegroundColor Green
Write-Host " A 'LectureBrain' icon is now on your Desktop.   " -ForegroundColor Green
Write-Host " Launching LectureBrain now...                   " -ForegroundColor Green
Write-Host "=================================================" -ForegroundColor Green

Start-Process -FilePath $venvPyw -ArgumentList "`"$(Join-Path $root 'desktop_app.pyw')`"" -WorkingDirectory $root