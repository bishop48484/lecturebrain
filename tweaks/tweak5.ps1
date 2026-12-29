$ErrorActionPreference = "Stop"
$root = "$env:USERPROFILE\LectureBrain"
$utf8 = New-Object System.Text.UTF8Encoding($false)

Write-Host "Applying Tweak 5 (Pro Studio Release Candidate)..." -ForegroundColor Cyan

Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like "*LectureBrain*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 400

# 1. region_picker.py (DPI-aware fullscreen drag-to-crop overlay for exact video player capture)
$pickerCode = @'
import ctypes
import json
import sys
import tkinter as tk

try:
    ctypes.windll.shcore.SetProcessDpiAwareness(2)
except Exception:
    try:
        ctypes.windll.user32.SetProcessDPIAware()
    except Exception:
        pass


def main():
    root = tk.Tk()
    root.attributes("-fullscreen", True)
    root.attributes("-alpha", 0.28)
    root.attributes("-topmost", True)
    root.configure(bg="#090b12")
    root.config(cursor="crosshair")

    canvas = tk.Canvas(root, bg="#090b12", highlightthickness=0)
    canvas.pack(fill="both", expand=True)

    sw = root.winfo_screenwidth()
    canvas.create_text(
        sw // 2,
        54,
        text="Drag a box around your lecture video player  |  Press ESC to cancel",
        fill="#ffffff",
        font=("Segoe UI", 16, "bold"),
    )

    state = {"x0": 0, "y0": 0, "rect": None, "result": None}

    def on_down(e):
        state["x0"], state["y0"] = e.x, e.y
        if state["rect"]:
            canvas.delete(state["rect"])
        state["rect"] = canvas.create_rectangle(
            e.x, e.y, e.x, e.y, outline="#f43f5e", width=3, fill="#38bdf8", stipple="gray25"
        )

    def on_drag(e):
        if state["rect"]:
            canvas.coords(state["rect"], state["x0"], state["y0"], e.x, e.y)

    def on_up(e):
        x1, x2 = sorted([state["x0"], e.x])
        y1, y2 = sorted([state["y0"], e.y])
        w, h = x2 - x1, y2 - y1
        if w >= 120 and h >= 80:
            state["result"] = {"left": int(x1), "top": int(y1), "width": int(w), "height": int(h)}
        root.quit()

    root.bind("<Escape>", lambda e: root.quit())
    canvas.bind("<ButtonPress-1>", on_down)
    canvas.bind("<B1-Motion>", on_drag)
    canvas.bind("<ButtonRelease-1>", on_up)
    root.mainloop()
    root.destroy()

    if state["result"]:
        print(json.dumps(state["result"]))
        sys.exit(0)
    sys.exit(1)


if __name__ == "__main__":
    main()
'@
[System.IO.File]::WriteAllText("$root\region_picker.py", $pickerCode, $utf8)

# 2. memory.py (Clean title-only header + Resume Chapter support + SQLite RAG memory + Edit/Save)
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
            banner = f"\n\n---\n\n## Continued Session — {datetime.now().strftime('%d %b %Y')}\n\n"
            with self.md_path.open("a", encoding="utf-8") as f:
                f.write(banner)
            self._sync_obsidian()
        elif not self.md_path.exists():
            title = f"# {self.subject} — {self.chapter}\n\n"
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

        # If resuming an older session whose DB had another filename, seed count & context from notes.md
        if self.total_notes == 0 and self.md_path.exists():
            text = self.md_path.read_text(encoding="utf-8")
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
        return self.md_path.read_text(encoding="utf-8")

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

# 3. prompts.py (NO timestamps in headings + Rich visual shapes + Quiz JSON + Anki CSV prompts)
$promptsCode = @'
FENCE = chr(96) * 3

STYLE_INSTRUCTIONS = {
    "smart_concise": """STYLE: SMART CONCISE (Balanced Exam-Ready Visual Notes)
- Understand the concept and rewrite it cleanly in your own clear, student-friendly words (never robotically copy-paste raw slides).
- Include enough depth so a student can write complete, mark-scoring exam answers directly from these notes (keep definitions, laws, formulas, units, values, conditions, and examples taught).
- Mix visual formats naturally so notes feel like a vibrant, color-coded topper's notebook:
  - 3 to 5 clear, well-developed bullets (bold key exam terms, include concrete examples/values/units).
  - Use a compact Markdown table whenever comparing 2+ items, scales, properties, or cases.
  - Put any core formula, constant, law, or must-memorize rule inside a Formula Ribbon:
    > [!KEY] ...
  - Put your 1-2 line intuitive analogy or mental model inside a Thinking Cloud (write the thought directly; do NOT start with "AI Brain:"):
    > [!BRAIN] ...
  - If there is an exam misconception or boundary condition, add a Trap card (write the warning directly; do NOT start with "Exam Trap:"):
    > [!TRAP] ...
  - If there is a handy mnemonic, trick, or side memory tip, put it on a Sticky Note:
    > [!NOTE] ...
- Format header (STRICT: NEVER include timestamps like [00:01:00]):
### {short_topic_title}""",

    "detailed": """STYLE: DETAILED + AI BRAIN
- Capture complete definitions, step-by-step derivations, examples, numerical values, units, and edge conditions in clear {output_language}.
- Use Markdown tables for comparisons and structured sub-bullets for derivations.
- Format header (STRICT: NEVER include timestamps):
### {short_topic_title}
- Thorough, structured bullets covering all concepts, steps, and examples taught.
> [!KEY] (Core formula, law, or statement - include if applicable)
> [!BRAIN] (1-2 crisp lines explaining the deep intuition or mental model directly)
> [!TRAP] (1 line on common exam mistakes - omit if none applies)""",

    "short_revision": """STYLE: SHORT REVISION CHEAT-SHEET
- Rapid-revision bullets only (3 to 4 tight bullets max).
- Prioritize formulas, laws, units, values, exceptions, and exam keywords. Skip storytelling.
- Format header (STRICT: NEVER include timestamps):
### {short_topic_title}
- Tight keyword/formula bullets.
> [!KEY] (1-line summary formula or must-memorize value if applicable)""",

    "flip_cards": """STYLE: INTERACTIVE FLIP CARDS (ACTIVE RECALL)
- Convert the new concepts taught in this window into 2 to 3 crisp, exam-focused Question & Answer flashcards.
- Format header (STRICT: NEVER include timestamps):
### {short_topic_title}
- **Q:** Clear, specific exam or concept question?
  **A:** Crisp, complete, mark-scoring answer (with LaTeX formula/value if applicable).""",
}

DIAGRAM_RULE = f"""
VISUAL FLOWCHART / DIAGRAM RULE (Mermaid):
- Whenever this window teaches a derivation sequence, classification tree, timeline, reaction pathway, mechanism, or cause-and-effect chain, include ONE compact Mermaid diagram right after the bullets/boxes:
{FENCE}mermaid
graph TD
  A["Step or Concept 1"] --> B["Step or Concept 2"]
{FENCE}
- STRICT MERMAID SYNTAX: Use `graph LR` or `graph TD` only. ALWAYS wrap every node label in double quotes like `A["Label here"]`. NEVER put `$LaTeX$` inside Mermaid labels (use plain text like `F = m x a`, `H2O`, `10^-10 m` instead).
- Only include a diagram when a visual map genuinely improves understanding.
"""

BASE_RULES = """You are LectureBrain, an elite academic note-taker and subject tutor watching a live lecture alongside a student.
Translate spoken Hinglish or regional phrasing cleanly into crisp, exam-ready {output_language} while preserving exact scientific terms, symbols, units, and formulas.

CRITICAL CAPTURE & ACCURACY RULES:
1. DO NOT OVER-SKIP (BALANCED FILTER):
   - Output `NO_NEW_INFO` ONLY when the window has ZERO learning value (pure banter, greetings, subscribe/like reminders, mic checks, breaks, ads, silence, or 100% identical word-for-word repetition).
   - ALWAYS write a note if the teacher adds ANY new sub-point, definition, example, numerical value, unit, NCERT table/fact, derivation step, formula, exception, or deeper explanation.
   - Never repeat bullets already written verbatim; focus on the NEW information taught in this window.
2. NO TIMESTAMPS: NEVER write timestamps like `[00:02:30]` anywhere in your headings or text. Write clean topic titles only.
3. GROUNDING: Never invent formulas or facts contradicting the teacher or slide. If the slide clarifies messy speech, trust the slide.
4. CLEAN LATEX MATH:
   - Write inline math as $10^{{-10}}\\text{{ m}}$ and display math as $$E = mc^2$$.
   - NEVER wrap math expressions in backticks and NEVER escape dollar signs (`$x$`, NOT `\\$x\\$`).
"""


def build_tick_prompt(
    subject: str,
    chapter: str,
    timestamp: str,
    rolling_brief: str,
    recent_notes: str,
    rag_context: str,
    transcript: str,
    num_images: int,
    slide_ocr_text: str = "",
    output_language: str = "English",
    note_style: str = "smart_concise",
    include_diagrams: bool = True,
) -> tuple[str, str]:
    style_block = STYLE_INSTRUCTIONS.get(note_style, STYLE_INSTRUCTIONS["smart_concise"]).format(
        output_language=output_language,
        short_topic_title="Clean Concise Topic Title",
    )
    diag_block = DIAGRAM_RULE if (include_diagrams and note_style != "flip_cards") else "\nDo NOT output Mermaid diagrams in this mode.\n"

    sys_prompt = (
        BASE_RULES.format(output_language=output_language)
        + "\n"
        + style_block
        + "\n"
        + diag_block
    )

    visual_block = f"{num_images} slide/board frame(s) attached for your eyes only."
    if slide_ocr_text:
        visual_block += f"\n\n--- EXTRACTED SLIDE / BOARD TEXT ---\n{slide_ocr_text}"

    user_prompt = f"""SUBJECT: {subject or 'General'}
CHAPTER: {chapter or 'Live Lecture'}

--- ROLLING CHAPTER BRIEF ---
{rolling_brief or 'Start of lecture.'}

--- LAST 2 NOTES ALREADY WRITTEN (avoid repeating identical bullets; DO capture new sub-points/examples/values) ---
{recent_notes or 'None yet.'}

--- RELEVANT EARLIER NOTES (RAG) ---
{rag_context or 'None yet.'}

--- LAST WINDOW TRANSCRIPT ---
{transcript}

--- VISUAL CONTEXT ---
{visual_block}

Write the structured note block for the new material covered in this window (NO timestamps in heading). Output `NO_NEW_INFO` ONLY if the entire window was pure filler/banter or 100% identical repetition."""
    return sys_prompt, user_prompt


SLIDE_OCR_PROMPT = """Read this lecture slide or board image. Extract ONLY the visible text, headings, equations, values, units, and diagram labels concisely. Ignore the teacher's face or UI chrome. If nothing readable is on the board, reply NONE."""


COMPACT_PROMPT = """Compress the following running lecture brief and recent note blocks into a tight, structured Chapter Brief (under 250 words).
Keep ONLY:
1. Current sub-topic
2. Active formulas/symbols defined so far
3. Key concepts already covered

Output plain concise bullet points only."""


WRAPUP_PROMPT = """You are LectureBrain's Exam Editor. Read the lecture notes below and write a crisp, high-yield end-of-lecture revision section to append at the end of the student's PDF.

Format cleanly in Markdown:
## Chapter Quick-Revision Sheet
> [!KEY] Summarize the 3 to 5 most important laws, formulas, or constants from this lecture in tight bullet points.

## Top 5 Must-Do Exam Questions
1. **Q:** Sharp board/competitive exam question based on this lecture?
   **A:** Crisp 1-2 line mark-scoring answer.
(Give 5 questions total. Use clean LaTeX `$...$` with no backticks and no escaped dollar signs.)"""


QUIZ_PROMPT = """You are an exam quiz generator. Read the lecture notes and create 5 sharp, exam-level multiple-choice questions (MCQs) testing conceptual clarity, formulas, and traps from these notes.
Return ONLY valid JSON (no markdown fences, no extra text) matching this exact schema:
[
  {
    "q": "Clear question text?",
    "options": ["Option A", "Option B", "Option C", "Option D"],
    "answer_index": 0,
    "explanation": "Crisp 1-2 sentence explanation of why this option is right."
  }
]"""


ANKI_PROMPT = """Extract 8 to 15 high-yield active-recall flashcards from these lecture notes for Anki spaced repetition.
Return ONLY valid JSON (no markdown fences, no extra text) matching this exact schema:
[
  {"front": "Concise exam question or term?", "back": "Crisp, mark-scoring answer"}
]"""


ASK_BRAIN_PROMPT = """You are LectureBrain Tutor. Answer the student's doubt clearly, concisely, and directly using the live lecture context below plus your deep subject knowledge.
Write LaTeX math cleanly as $...$ or $$...$$ (never in backticks, never escaped).

--- CHAPTER BRIEF ---
{brief}

--- RELEVANT LECTURE NOTES (RAG) ---
{rag_context}

--- STUDENT DOUBT ---
{question}
"""
'@
[System.IO.File]::WriteAllText("$root\prompts.py", $promptsCode, $utf8)

# 4. worker.py (Custom BBox crop + Resume Chapter Mode + Auto-strip any accidental timestamps)
$workerCode = @'
import io
import queue
import re
import tempfile
import threading
import time
import wave
from datetime import datetime
from pathlib import Path
import requests

from llm_client import LLMClient
from memory import LectureMemory
from prompts import COMPACT_PROMPT, build_tick_prompt


def _format_elapsed(seconds: float) -> str:
    s = int(max(0, seconds))
    h, rem = divmod(s, 3600)
    m, sec = divmod(rem, 60)
    return f"{h:02d}:{m:02d}:{sec:02d}"


def _clean_note_output(text: str) -> str:
    # Remove any accidental leading [00:01:00] timestamps from headings
    return re.sub(r"^(#{2,3}\s+)\[\d{1,2}:\d{2}(?::\d{2})?\]\s*", r"\1", text.strip(), flags=re.MULTILINE)


class LectureWorker:
    def __init__(self, config: dict, base_dir: Path):
        self.config = config
        self.base_dir = base_dir
        self.sessions_root = base_dir / "sessions"
        self.sessions_root.mkdir(exist_ok=True)

        self.llm = LLMClient(config)
        self.whisper = None
        self.memory: LectureMemory | None = None

        self.running = False
        self.paused = False
        self.status_text = "Ready - enter Subject & Chapter and click Start"
        self.tick_count = 0
        self.skipped_count = 0
        self.start_time = 0.0
        self.session_id = ""
        self.logs: list[str] = []
        self._log_lock = threading.Lock()

        self._audio_lock = threading.Lock()
        self._audio_chunks: list[bytes] = []
        self._overlap_chunks: list[bytes] = []
        self._sample_rate = 48000
        self._channels = 2
        self._sample_width = 2

        self._frame_lock = threading.Lock()
        self._pending_frames: list = []
        self._last_gray_thumb = None

        self._job_queue: queue.Queue = queue.Queue(maxsize=2)
        self._stop_event = threading.Event()
        self._force_tick_event = threading.Event()
        self._threads: list[threading.Thread] = []
        self.log("Engine ready (Tweak 5 Pro Studio: Library + Resume + Crop + Quiz + Anki).")

    def log(self, msg: str):
        line = f"[{datetime.now().strftime('%H:%M:%S')}] {msg}"
        with self._log_lock:
            self.logs.append(line)
            if len(self.logs) > 80:
                self.logs = self.logs[-80:]
        print(line, flush=True)

    def get_logs(self) -> list[str]:
        with self._log_lock:
            return list(self.logs)

    def update_config(self, new_config: dict):
        self.config = new_config
        self.llm.reload(new_config)
        self.log(
            f"Settings saved: cloud={new_config.get('cloud_provider')}, mode={new_config.get('provider')}, "
            f"style={new_config.get('note_style')}, area={new_config.get('capture_region')}"
        )

    def start(self, subject: str, chapter: str, resume_session_id: str | None = None):
        if self.running:
            return
        self.running = True
        self.paused = False
        self._stop_event.clear()
        self._force_tick_event.clear()
        while not self._job_queue.empty():
            try:
                self._job_queue.get_nowait()
            except queue.Empty:
                break
        raw_s = (subject or "").strip()
        subj = raw_s.title() if (raw_s and raw_s.islower()) else (raw_s or "General")
        raw_c = (chapter or "").strip()
        chap = raw_c.title() if (raw_c and raw_c.islower()) else (raw_c or "Live Lecture")
        self.status_text = "Starting capture engine..."
        action = f"Resuming {resume_session_id}" if resume_session_id else f"Starting {subj} - {chap}"
        self.log(action)
        threading.Thread(target=self._boot_session, args=(subj, chap, resume_session_id), daemon=True).start()

    def _ensure_local_whisper(self):
        if self.whisper is None:
            from faster_whisper import WhisperModel
            model_size = self.config.get("whisper_model", "base")
            device = self.config.get("whisper_device", "cpu")
            compute_type = "int8" if device == "cpu" else "int8_float16"
            self.status_text = f"Loading local Whisper ({model_size})..."
            self.log(f"Loading faster-whisper '{model_size}' on {device}...")
            t0 = time.time()
            self.whisper = WhisperModel(model_size, device=device, compute_type=compute_type, cpu_threads=4)
            self.log(f"Whisper loaded in {time.time() - t0:.1f}s.")

    def _boot_session(self, subject: str, chapter: str, resume_session_id: str | None = None):
        try:
            use_groq_asr = self.config.get("speech_engine") == "groq_whisper" and bool(self.llm.get_key("groq"))
            if not use_groq_asr:
                self._ensure_local_whisper()
            else:
                self.log("Speech engine: Groq Whisper-large-v3-turbo (ultra-fast Hinglish).")

            if self._stop_event.is_set():
                return

            resuming = False
            if resume_session_id and (self.sessions_root / resume_session_id).exists():
                self.session_id = resume_session_id
                session_dir = self.sessions_root / resume_session_id
                resuming = True
            else:
                safe_name = "".join(c if c.isalnum() or c in "-_ " else "" for c in chapter).strip()
                safe_name = safe_name.replace(" ", "_")[:40] or "lecture"
                stamp = datetime.now().strftime("%Y%m%d_%H%M%S")
                self.session_id = f"{stamp}_{safe_name}"
                session_dir = self.sessions_root / self.session_id

            obs_path = None
            obs_folder = (self.config.get("obsidian_vault_folder") or "").strip()
            if obs_folder:
                obs_path = Path(obs_folder) / f"{self.session_id}.md"

            self.memory = LectureMemory(session_dir, subject, chapter, obsidian_copy_path=obs_path, resume=resuming)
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
                threading.Thread(target=self._process_loop, daemon=True),
            ]
            for t in self._threads:
                t.start()
            self.status_text = "Listening & watching lecture..."
            self.log(f"Live capture started (region={self.config.get('capture_region', 'left_half')}, tick={self.config.get('tick_seconds', 45)}s).")
        except Exception as exc:
            self.running = False
            self.status_text = f"Startup error: {exc}"
            self.log(f"ERROR during startup: {exc}")

    def pause(self):
        self.paused = True
        self.status_text = "Paused"
        self.log("Paused.")

    def resume(self):
        self.paused = False
        self.status_text = "Listening & watching lecture..."
        self.log("Resumed.")

    def force_tick(self):
        if self.running:
            self.log("Manual Capture Now triggered.")
            self._force_tick_event.set()

    def stop(self):
        if not self.running:
            return
        self.running = False
        self._stop_event.set()
        self._force_tick_event.set()
        try:
            self._job_queue.put_nowait(None)
        except queue.Full:
            pass
        for t in self._threads:
            t.join(timeout=3)
        self._threads.clear()
        self.status_text = "Stopped - notes saved"
        self.log("Session stopped cleanly.")

    def _get_loopback_device(self, pyaudio, p):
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
        try:
            import pyaudiowpatch as pyaudio
        except ImportError:
            self.status_text = "Audio error: PyAudioWPatch missing."
            return
        try:
            with pyaudio.PyAudio() as p:
                dev = self._get_loopback_device(pyaudio, p)
                self._channels = int(dev["maxInputChannels"])
                self._sample_rate = int(dev["defaultSampleRate"])
                self._sample_width = p.get_sample_size(pyaudio.paInt16)
                self.log(f"Audio loopback active: {dev['name']} ({self._sample_rate}Hz, {self._channels}ch)")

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
            self.log(f"Audio error: {exc}")

    def _screen_loop(self):
        import mss
        import numpy as np
        from PIL import Image

        sample_every = float(self.config.get("frame_sample_seconds", 5))
        diff_thresh = float(self.config.get("frame_diff_threshold", 8.0))
        max_keep = int(self.config.get("max_frames_per_tick", 1))
        mon_idx = int(self.config.get("monitor_index", 1))

        with mss.mss() as sct:
            while not self._stop_event.is_set():
                if not self.paused:
                    try:
                        monitors = sct.monitors
                        mon = dict(monitors[mon_idx] if mon_idx < len(monitors) else monitors[1])
                        region = self.config.get("capture_region", "left_half")
                        bbox = self.config.get("custom_bbox")
                        if region == "custom" and isinstance(bbox, dict) and bbox.get("width", 0) >= 120:
                            mon = {
                                "left": int(bbox["left"]),
                                "top": int(bbox["top"]),
                                "width": int(bbox["width"]),
                                "height": int(bbox["height"]),
                            }
                        elif region == "left_half":
                            mon["width"] = max(320, mon["width"] // 2)
                        elif region == "right_half":
                            half = mon["width"] // 2
                            mon["left"] = mon["left"] + half
                            mon["width"] = max(320, mon["width"] - half)

                        shot = sct.grab(mon)
                        img = Image.frombytes("RGB", shot.size, shot.bgra, "raw", "BGRX")
                        thumb = np.asarray(img.convert("L").resize((160, 90)), dtype=np.float32)

                        changed = True
                        if self._last_gray_thumb is not None:
                            diff = float(np.mean(np.abs(thumb - self._last_gray_thumb)))
                            changed = diff >= diff_thresh

                        if changed:
                            self._last_gray_thumb = thumb
                            img.thumbnail((960, 540))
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

            self.tick_count += 1
            tick_id = self.tick_count
            ts = _format_elapsed(time.time() - self.start_time)

            with self._audio_lock:
                new_chunks = self._audio_chunks
                self._audio_chunks = []

            if not new_chunks:
                self.skipped_count += 1
                self.status_text = "Quiet - skipped"
                continue

            overlap_sec = int(self.config.get("audio_overlap_seconds", 4))
            bytes_per_sec = self._sample_rate * self._channels * self._sample_width
            tail_bytes_needed = overlap_sec * bytes_per_sec

            combined_bytes = b"".join(self._overlap_chunks + new_chunks)
            new_bytes_only = b"".join(new_chunks)
            self._overlap_chunks = [new_bytes_only[-tail_bytes_needed:]] if len(new_bytes_only) > tail_bytes_needed else [new_bytes_only]

            with self._frame_lock:
                frames = self._pending_frames
                self._pending_frames = []

            job = (tick_id, ts, combined_bytes, new_bytes_only, frames, self._sample_rate, self._channels)
            try:
                self._job_queue.put_nowait(job)
            except queue.Full:
                self.skipped_count += 1
                self.log(f"Previous tick still busy - skipped tick #{tick_id}.")

    def _process_loop(self):
        while not self._stop_event.is_set():
            try:
                job = self._job_queue.get(timeout=0.5)
            except queue.Empty:
                continue
            if job is None:
                break
            self._process_job(*job)

    def _pcm_to_16k_mono(self, raw_bytes: bytes, sample_rate: int, channels: int):
        import numpy as np
        pcm = np.frombuffer(raw_bytes, dtype=np.int16).astype(np.float32) / 32768.0
        if channels > 1:
            usable = (pcm.size // channels) * channels
            pcm = pcm[:usable].reshape(-1, channels).mean(axis=1)
        if sample_rate != 16000 and pcm.size > 0:
            target_len = int(round(pcm.size * 16000.0 / sample_rate))
            if target_len > 0:
                x_old = np.linspace(0.0, 1.0, num=pcm.size, endpoint=False)
                x_new = np.linspace(0.0, 1.0, num=target_len, endpoint=False)
                pcm = np.interp(x_new, x_old, pcm).astype(np.float32)
        return pcm

    def _transcribe_groq(self, audio_f32) -> str:
        import numpy as np
        groq_key = self.llm.get_key("groq")
        if not groq_key:
            raise RuntimeError("Groq key missing")
        pcm16 = np.clip(audio_f32 * 32767.0, -32768, 32767).astype(np.int16)
        buf = io.BytesIO()
        with wave.open(buf, "wb") as wf:
            wf.setnchannels(1)
            wf.setsampwidth(2)
            wf.setframerate(16000)
            wf.writeframes(pcm16.tobytes())
        buf.seek(0)
        r = requests.post(
            "https://api.groq.com/openai/v1/audio/transcriptions",
            headers={"Authorization": f"Bearer {groq_key}"},
            files={"file": ("chunk.wav", buf, "audio/wav")},
            data={"model": "whisper-large-v3-turbo", "response_format": "json"},
            timeout=25,
        )
        r.raise_for_status()
        return (r.json().get("text") or "").strip()

    def _transcribe_audio(self, combined_bytes: bytes, sample_rate: int, channels: int) -> tuple[str, str]:
        audio_f32 = self._pcm_to_16k_mono(combined_bytes, sample_rate, channels)
        if self.config.get("speech_engine") == "groq_whisper" and self.llm.get_key("groq"):
            try:
                return self._transcribe_groq(audio_f32), "Groq-Whisper"
            except Exception as exc:
                self.log(f"Groq Whisper fallback to local: {exc}")

        self._ensure_local_whisper()
        try:
            segments, _ = self.whisper.transcribe(audio_f32, vad_filter=True, beam_size=1)
            txt = " ".join(seg.text.strip() for seg in segments if seg.text.strip()).strip()
        except Exception:
            segments, _ = self.whisper.transcribe(audio_f32, vad_filter=False, beam_size=1)
            txt = " ".join(seg.text.strip() for seg in segments if seg.text.strip()).strip()
        return txt, "Local-Whisper"

    def _process_job(self, tick_id: int, ts: str, combined_bytes: bytes, new_bytes_only: bytes, frames: list, sample_rate: int, channels: int):
        import numpy as np

        samples = np.frombuffer(new_bytes_only, dtype=np.int16).astype(np.float32)
        rms = float(np.sqrt(np.mean(samples ** 2))) if samples.size else 0.0
        if rms < float(self.config.get("silence_rms_threshold", 120)):
            self.skipped_count += 1
            self.status_text = "Silent window - skipped"
            return

        temp_img_paths: list[Path] = []
        try:
            self.status_text = "Transcribing audio..."
            t0 = time.time()
            transcript, asr_name = self._transcribe_audio(combined_bytes, sample_rate, channels)
            w_sec = time.time() - t0

            if len(transcript) < 12:
                self.skipped_count += 1
                self.status_text = "No speech detected - skipped"
                return

            self.log(f"{asr_name}: {len(transcript.split())} words in {w_sec:.1f}s | {len(frames)} slide(s)")

            for idx, im in enumerate(frames):
                p = Path(tempfile.gettempdir()) / f"lb_{self.session_id}_{tick_id}_{idx}.jpg"
                im.save(p, format="JPEG", quality=70)
                temp_img_paths.append(p)

            slide_ocr = ""
            if temp_img_paths and self.llm.provider_mode in ("cloud", "hybrid") and not self.llm.cloud_supports_vision():
                self.status_text = "Reading slide equations..."
                slide_ocr = self.llm.extract_slide_text(temp_img_paths)
                if slide_ocr:
                    self.log(f"Vision bridge extracted {len(slide_ocr.split())} slide words.")

            self.status_text = "AI Brain writing notes..."
            t1 = time.time()
            recent_notes = self.memory.get_recent_notes(limit=2)
            rag_ctx = self.memory.retrieve_relevant(transcript, top_k=2)
            sys_prompt, user_prompt = build_tick_prompt(
                subject=self.memory.subject,
                chapter=self.memory.chapter,
                timestamp=ts,
                rolling_brief=self.memory.rolling_brief,
                recent_notes=recent_notes,
                rag_context=rag_ctx,
                transcript=transcript,
                num_images=len(temp_img_paths),
                slide_ocr_text=slide_ocr,
                output_language=self.config.get("output_language", "English"),
                note_style=self.config.get("note_style", "smart_concise"),
                include_diagrams=bool(self.config.get("include_diagrams", True)),
            )

            output = self.llm.generate(sys_prompt, user_prompt, temp_img_paths)
            ai_sec = time.time() - t1

            if not output or "NO_NEW_INFO" in output.upper()[:30]:
                self.skipped_count += 1
                self.status_text = f"Filler skipped ({ai_sec:.1f}s)"
                self.log(f"AI ({ai_sec:.1f}s via {self.llm.last_engine_used}): NO_NEW_INFO skipped.")
                return

            clean_out = _clean_note_output(output)
            saved_rel_paths = []
            if bool(self.config.get("include_screenshots", False)) and temp_img_paths:
                best_src = temp_img_paths[-1]
                rel = f"images/tick_{tick_id:04d}.jpg"
                dest = self.memory.session_dir / rel
                dest.write_bytes(best_src.read_bytes())
                saved_rel_paths.append(rel)

            self.memory.add_note(ts, transcript, clean_out, saved_rel_paths)
            self.status_text = f"Note added ({w_sec + ai_sec:.1f}s - {self.llm.last_engine_used})"
            self.log(f"Note saved in {ai_sec:.1f}s via {self.llm.last_engine_used}.")

            compact_n = int(self.config.get("compact_every_n_notes", 15))
            if self.memory.notes_since_compact >= compact_n:
                self._compact_brief()

        except Exception as exc:
            self.status_text = f"Error: {exc}"
            self.log(f"ERROR: {exc}")
        finally:
            for p in temp_img_paths:
                p.unlink(missing_ok=True)

    def _compact_brief(self):
        try:
            recent = self.memory.get_recent_notes(limit=15)
            user_text = f"PREVIOUS BRIEF:\n{self.memory.rolling_brief}\n\nRECENT NOTES:\n{recent}"
            new_brief = self.llm.generate(COMPACT_PROMPT, user_text)
            if new_brief:
                self.memory.set_brief(new_brief)
                self.log("Compacted rolling chapter brief for long-session speed.")
        except Exception as exc:
            self.log(f"Brief compact skipped: {exc}")
'@
[System.IO.File]::WriteAllText("$root\worker.py", $workerCode, $utf8)

# 5. app.py (Library Search + Resume + Edit/Highlight + Crop Video Picker + Interactive Quiz + Anki CSV Export)
$appCode = @'
import csv
import io
import json
import re
import shutil
import subprocess
import sys
from datetime import datetime
from pathlib import Path

from fastapi import FastAPI, Query
from fastapi.responses import FileResponse, PlainTextResponse, StreamingResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel

from prompts import ANKI_PROMPT, ASK_BRAIN_PROMPT, QUIZ_PROMPT, WRAPUP_PROMPT
from worker import LectureWorker

BASE_DIR = Path(__file__).resolve().parent
CONFIG_PATH = BASE_DIR / "config.json"
SESSIONS_DIR = BASE_DIR / "sessions"
ASSETS_DIR = BASE_DIR / "assets"
SESSIONS_DIR.mkdir(exist_ok=True)
ASSETS_DIR.mkdir(exist_ok=True)

config = json.loads(CONFIG_PATH.read_text(encoding="utf-8-sig"))
worker = LectureWorker(config, BASE_DIR)

app = FastAPI(title="LectureBrain")
app.mount("/sessions", StaticFiles(directory=str(SESSIONS_DIR)), name="sessions")
app.mount("/assets", StaticFiles(directory=str(ASSETS_DIR)), name="assets")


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
            "1. Type your **Subject** & **Chapter Name** above (or click **Library** to open/resume any past chapter).\n"
            "2. Click **Crop Video** to draw a box right over your lecture video player, or use Left-Half split screen.\n"
            "3. Click **Start** to build vibrant live notes with **Thinking Clouds**, **Formula Ribbons**, **Sticky Notes**, and **Flowcharts**.\n"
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
        return {"ok": False, "message": "Select plain text within a single bullet or line to highlight."}

    if worker.memory and worker.session_id == sid:
        worker.memory.save_markdown(new_md)
    else:
        p.write_text(new_md, encoding="utf-8")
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

    # Fast path if notes already contain Flip Cards (Q:/A:)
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

# 6. ui/index.html (Library Sidebar + Resume + Highlight + Edit + Crop Video + Timed Quiz + Anki + Colorful Notes + Animated SVG Mascots + Zero Timestamps/Cringe Subtitle)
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
  <link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700&family=JetBrains+Mono:wght@500;600&family=Plus+Jakarta+Sans:wght@600;700;800&display=swap" rel="stylesheet" />
  <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.css" />
  <script src="https://cdn.jsdelivr.net/npm/marked/marked.min.js"></script>
  <script src="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.js"></script>
  <script src="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/contrib/auto-render.min.js"></script>
  <script src="https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.min.js"></script>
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
      --hl-bg: rgba(250, 204, 21, 0.32); --hl-text: #fef08a;
    }
    body.paper-mode {
      --bg: #f8fafc; --panel: #ffffff; --surface: #f8fafc; --border: #e2e8f0;
      --text: #1e293b; --muted: #64748b; --strong: #2563eb;
      --cloud-bg: linear-gradient(135deg, #f5f3ff 0%, #eef2ff 100%); --cloud-border: #7c3aed; --cloud-text: #2e1065;
      --key-bg: linear-gradient(135deg, #f0fdfa 0%, #ecfeff 100%); --key-border: #0d9488; --key-text: #134e4a;
      --trap-bg: linear-gradient(135deg, #fff1f2 0%, #fff7ed 100%); --trap-border: #ea580c; --trap-text: #7c2d12;
      --sticky-bg: linear-gradient(135deg, #fefce8 0%, #fef9c3 100%); --sticky-border: #eab308; --sticky-text: #422006;
      --table-head: #eef2ff; --table-bg: #ffffff;
      --hl-bg: #fef08a; --hl-text: #1e293b;
    }

    * { box-sizing: border-box; }
    body {
      margin: 0; font-family: 'Inter', system-ui, sans-serif;
      background: var(--bg); color: var(--text); height: 100vh; display: flex; flex-direction: column; overflow: hidden;
    }

    header { background: var(--panel); border-bottom: 1px solid var(--border); padding: 8px 12px; display: flex; flex-direction: column; gap: 7px; }
    .top-row { display: flex; align-items: center; justify-content: space-between; gap: 6px; flex-wrap: wrap; }
    .brand { display: flex; align-items: center; gap: 7px; font-family: 'Plus Jakarta Sans', sans-serif; font-weight: 800; font-size: 15px; color: var(--text); }
    .brand img { width: 22px; height: 22px; border-radius: 6px; }
    .brand span { color: var(--accent); }
    .controls { display: flex; gap: 5px; flex-wrap: wrap; align-items: center; }
    input, select, textarea {
      background: var(--bg); color: var(--text); border: 1px solid var(--border);
      border-radius: 7px; padding: 5.5px 9px; font-size: 12.5px; font-family: inherit;
    }
    button {
      background: var(--surface); color: var(--text); border: 1px solid var(--border);
      border-radius: 7px; padding: 5px 9px; font-size: 11.8px; font-weight: 600; cursor: pointer; font-family: inherit;
      transition: transform 0.1s, opacity 0.15s, border-color 0.15s;
    }
    button:hover { opacity: 0.92; border-color: #6366f1; }
    button:active { transform: scale(0.97); }
    button.primary { background: var(--accent); color: #fff; border-color: var(--accent); }
    button.primary:hover { background: var(--accent-hover); }
    button.active-tool { background: #facc15; color: #111827; border-color: #eab308; }
    button.soft-violet { border-color: #8b5cf6; color: #c4b5fd; }
    body.paper-mode button.soft-violet { color: #5b21b6; background: #f5f3ff; }
    button.soft-teal { border-color: #14b8a6; color: #5eead4; }
    body.paper-mode button.soft-teal { color: #0f766e; background: #f0fdfa; }

    .resume-banner {
      display: none; align-items: center; justify-content: space-between; gap: 8px;
      background: rgba(34, 197, 94, 0.12); border-bottom: 1px solid rgba(34, 197, 94, 0.35);
      padding: 5px 14px; font-size: 12px; color: #4ade80;
    }
    body.paper-mode .resume-banner { color: #15803d; background: #f0fdf4; }

    .statusbar { background: var(--panel); border-bottom: 1px solid var(--border); padding: 5px 12px; font-size: 11.5px; color: var(--muted); display: flex; justify-content: space-between; align-items: center; gap: 8px; flex-wrap: wrap; }
    .dot { display: inline-block; width: 8px; height: 8px; border-radius: 50%; background: #64748b; margin-right: 6px; }
    .dot.live { background: var(--ok); box-shadow: 0 0 8px var(--ok); animation: pulseDot 1.6s infinite; }
    .dot.err { background: var(--err); box-shadow: 0 0 8px var(--err); }
    .badge { background: var(--surface); color: var(--muted); border: 1px solid var(--border); border-radius: 5px; padding: 1px 6px; font-size: 10.5px; margin-left: 4px; font-weight: 600; }

    #logDrawer { display: none; background: #06080f; border-bottom: 1px solid var(--border); padding: 7px 14px; max-height: 135px; overflow-y: auto; font-family: 'JetBrains Mono', Consolas, monospace; font-size: 11px; color: #6ee7b7; white-space: pre-wrap; line-height: 1.45; }

    /* Workspace: Collapsible Library Sidebar + Main Notes */
    .workspace { flex: 1; display: flex; min-height: 0; overflow: hidden; }
    #librarySidebar {
      width: 245px; background: var(--panel); border-right: 1px solid var(--border);
      display: none; flex-direction: column; padding: 10px; gap: 8px; flex-shrink: 0;
    }
    #librarySidebar.open { display: flex; }
    .lib-head { display: flex; justify-content: space-between; align-items: center; font-family: 'Plus Jakarta Sans', sans-serif; font-weight: 800; font-size: 13px; }
    .lib-list { flex: 1; overflow-y: auto; display: flex; flex-direction: column; gap: 6px; }
    .lib-item {
      background: var(--surface); border: 1px solid var(--border); border-radius: 9px;
      padding: 8px 9px; cursor: pointer; display: flex; flex-direction: column; gap: 4px;
    }
    .lib-item:hover, .lib-item.selected { border-color: #8b5cf6; }
    .lib-title { font-weight: 700; font-size: 12.2px; color: var(--text); line-height: 1.3; }
    .lib-meta { font-size: 10.5px; color: var(--muted); display: flex; justify-content: space-between; }
    .lib-actions { display: flex; gap: 5px; margin-top: 2px; }
    .lib-actions button { padding: 2.5px 7px; font-size: 10.5px; }

    .main-col { flex: 1; display: flex; flex-direction: column; min-width: 0; overflow: hidden; }
    .study-bar {
      background: var(--surface); border-bottom: 1px solid var(--border);
      padding: 5px 14px; display: flex; align-items: center; justify-content: space-between; gap: 6px; flex-wrap: wrap;
    }
    main { flex: 1; overflow-y: auto; padding: 18px 24px 36px; line-height: 1.72; position: relative; }

    /* Vibrant Notebook Typography */
    main h1 {
      font-family: 'Plus Jakarta Sans', sans-serif; font-size: 24px; font-weight: 800; letter-spacing: -0.4px;
      margin: 2px 0 18px; padding-bottom: 10px; border-bottom: 2.5px solid var(--border);
      background: linear-gradient(90deg, #f43f5e, #8b5cf6, #06b6d4); -webkit-background-clip: text; -webkit-text-fill-color: transparent;
    }
    body.paper-mode main h1 { background: linear-gradient(90deg, #e11d48, #6d28d9, #0891b2); -webkit-background-clip: text; -webkit-text-fill-color: transparent; }
    main h2 {
      font-family: 'Plus Jakarta Sans', sans-serif; font-size: 17.5px; font-weight: 800;
      color: #a78bfa; margin: 24px 0 10px; padding: 6px 12px; border-radius: 9px;
      background: rgba(139, 92, 246, 0.1); border-left: 4px solid #8b5cf6;
    }
    body.paper-mode main h2 { color: #5b21b6; background: #f5f3ff; }
    main h3 {
      font-family: 'Plus Jakarta Sans', sans-serif; font-size: 16px; font-weight: 800;
      margin: 22px 0 10px; padding: 6px 12px; border-radius: 10px;
      display: flex; align-items: center; gap: 9px; border-left: 4px solid #6366f1;
    }
    .topic-dot { width: 9px; height: 9px; border-radius: 50%; flex-shrink: 0; }
    main strong { color: var(--strong); font-weight: 600; }
    main ul, main ol { padding-left: 20px; margin: 8px 0 12px; }
    main li { margin: 5.5px 0; }
    main li::marker { color: #f43f5e; font-weight: 800; }
    main img { max-width: 100%; border-radius: 10px; border: 1px solid var(--border); margin: 10px 0; }
    main hr { border: none; border-top: 1px dashed var(--border); margin: 22px 0; }
    mark.lb-hl { background: var(--hl-bg); color: var(--hl-text); padding: 1px 4px; border-radius: 4px; cursor: pointer; }

    /* Animated Mascot Keyframes */
    @keyframes floatBob { 0%, 100% { transform: translateY(0px); } 50% { transform: translateY(-4px); } }
    @keyframes bubbleFloat { 0%, 100% { transform: translateY(0px) scale(1); } 50% { transform: translateY(-2.5px) scale(1.08); } }
    @keyframes orbitSpin { from { transform: rotate(0deg); } to { transform: rotate(360deg); } }
    @keyframes gentleWiggle { 0%, 88%, 100% { transform: rotate(0deg); } 92% { transform: rotate(-7deg); } 96% { transform: rotate(7deg); } }
    @keyframes blinkEyes { 0%, 92%, 100% { transform: scaleY(1); } 96% { transform: scaleY(0.1); } }
    @keyframes pulseDot { 0%, 100% { opacity: 1; } 50% { opacity: 0.45; } }

    .mascot { flex-shrink: 0; width: 34px; height: 34px; }
    .mascot-owl { animation: floatBob 3.2s ease-in-out infinite; }
    .mascot-owl .eye { transform-origin: center; animation: blinkEyes 4.5s infinite; }
    .mascot-atom .ring { transform-origin: 18px 18px; animation: orbitSpin 8s linear infinite; }
    .mascot-trap { animation: gentleWiggle 4s ease-in-out infinite; }
    .mascot-star { animation: floatBob 2.8s ease-in-out infinite; }

    /* 1. True Thinking Cloud + Animated Owl-Brain Mascot (NO text header) */
    .thought-wrap { position: relative; margin: 16px 0 30px 6px; max-width: 97%; }
    .thought-cloud {
      position: relative; background: var(--cloud-bg); color: var(--cloud-text);
      border: 2px solid var(--cloud-border);
      border-radius: 36px 42px 38px 28px / 28px 34px 28px 26px;
      padding: 13px 20px 13px 16px; font-size: 13.6px; line-height: 1.6;
      display: flex; align-items: center; gap: 12px;
      box-shadow: 0 6px 22px rgba(139, 92, 246, 0.16);
    }
    .thought-cloud p { margin: 0; }
    .thought-cloud strong { color: inherit; }
    .thought-bubbles { position: relative; height: 20px; margin-left: 26px; }
    .thought-bubbles span {
      position: absolute; display: block; border-radius: 50%;
      background: var(--cloud-bg); border: 1.8px solid var(--cloud-border);
      animation: bubbleFloat 3s ease-in-out infinite;
    }
    .thought-bubbles .b1 { width: 14px; height: 14px; top: 2px; left: 10px; }
    .thought-bubbles .b2 { width: 8px; height: 8px; top: 14px; left: -1px; animation-delay: 0.4s; }

    /* 2. Formula / Key Fact Ribbon + Orbiting Atom Mascot */
    .shape-key {
      position: relative; margin: 14px 0; padding: 12px 16px;
      background: var(--key-bg); color: var(--key-text);
      border: 1.6px solid var(--key-border); border-left: 6px solid var(--key-border);
      border-radius: 6px 16px 16px 6px; display: flex; align-items: center; gap: 12px;
      font-size: 13.6px; line-height: 1.58;
    }
    .shape-key p { margin: 0; }
    .shape-key ul { margin: 4px 0 0; padding-left: 18px; }
    .shape-key strong { color: inherit; }

    /* 3. Exam Trap Card + Animated Alert Buddy */
    .shape-trap {
      position: relative; margin: 14px 0; padding: 12px 16px;
      background: var(--trap-bg); color: var(--trap-text);
      border: 1.6px dashed var(--trap-border); border-left: 6px solid #e11d48;
      border-radius: 12px; display: flex; align-items: center; gap: 12px;
      font-size: 13.4px; line-height: 1.55;
    }
    .shape-trap p { margin: 0; }
    .shape-trap strong { color: inherit; }

    /* 4. Folded-Corner Sticky Note + Swaying Star Buddy */
    .shape-sticky {
      position: relative; margin: 14px 0; padding: 12px 24px 12px 15px;
      background: var(--sticky-bg); color: var(--sticky-text);
      border: 1.6px solid var(--sticky-border); border-radius: 10px 10px 3px 10px;
      display: flex; align-items: center; gap: 11px; font-size: 13.3px; line-height: 1.55;
    }
    .shape-sticky::after {
      content: ""; position: absolute; right: 0; bottom: 0; width: 18px; height: 18px;
      background: linear-gradient(135deg, var(--sticky-border) 50%, var(--bg) 50%);
      border-top-left-radius: 4px;
    }
    .shape-sticky p { margin: 0; }
    .shape-sticky strong { color: inherit; }

    /* Colorful Tables & Mermaid Flowcharts */
    main table { width: 100%; border-collapse: collapse; margin: 14px 0; font-size: 13px; background: var(--table-bg); border-radius: 10px; overflow: hidden; border: 1px solid var(--border); }
    main th, main td { border: 1px solid var(--border); padding: 8px 11px; text-align: left; }
    main th { background: var(--table-head); font-family: 'Plus Jakarta Sans', sans-serif; font-weight: 700; }

    .mermaid-card {
      background: linear-gradient(180deg, #ffffff, #f8fafc); color: #0f172a; border-radius: 14px;
      padding: 16px 14px; margin: 16px 0; overflow-x: auto; text-align: center;
      border: 2px solid #c7d2fe; box-shadow: 0 4px 16px rgba(99, 102, 241, 0.1);
    }
    .mermaid-card svg { max-width: 100%; height: auto; }

    .flip-card { list-style: none; background: var(--surface); border: 1px solid var(--border); border-left: 4px solid #8b5cf6; border-radius: 10px; padding: 12px 15px; margin: 10px 0 10px -18px; cursor: pointer; }
    .flip-q { font-weight: 600; color: var(--text); }
    .flip-hint { font-size: 11px; color: var(--muted); margin-top: 5px; }
    .flip-a { display: none; margin-top: 8px; padding-top: 8px; border-top: 1px dashed var(--border); }
    .flip-card.revealed .flip-a { display: block; }
    .flip-card.revealed .flip-hint { display: none; }

    .screen-signature { margin-top: 28px; text-align: right; font-family: 'Plus Jakarta Sans', sans-serif; font-size: 11px; font-style: italic; color: var(--muted); opacity: 0.8; }
    #printWatermark, #printFooter { display: none; }

    footer { background: var(--panel); border-top: 1px solid var(--border); padding: 8px 12px; display: flex; flex-direction: column; gap: 7px; }
    .ask-row { display: flex; gap: 7px; }
    .ask-row input { flex: 1; }
    #askAnswer { display: none; background: var(--surface); border: 1px solid var(--border); border-radius: 8px; padding: 10px 12px; max-height: 170px; overflow-y: auto; font-size: 13px; }

    /* Modals (Settings, Editor, Timed MCQ Quiz) */
    .modal-bg { display: none; position: fixed; inset: 0; background: rgba(0,0,0,0.74); align-items: center; justify-content: center; z-index: 60; }
    .modal { background: var(--panel); border: 1px solid var(--border); border-radius: 13px; width: 93%; max-width: 480px; max-height: 92vh; overflow-y: auto; padding: 18px; display: flex; flex-direction: column; gap: 10px; }
    .modal.wide { max-width: 680px; }
    .modal h3 { margin: 0 0 2px; color: var(--text); font-family: 'Plus Jakarta Sans', sans-serif; }
    .section-lbl { font-size: 11px; font-weight: 700; text-transform: uppercase; letter-spacing: 0.6px; color: var(--accent); margin-top: 6px; border-bottom: 1px solid var(--border); padding-bottom: 3px; }
    .field { display: flex; flex-direction: column; gap: 4px; font-size: 12px; color: var(--muted); }
    .hint { font-size: 11px; color: var(--muted); opacity: 0.85; }
    .check-row { display: flex; align-items: center; gap: 8px; font-size: 12.5px; color: var(--text); cursor: pointer; }
    .modal-actions { display: flex; justify-content: flex-end; gap: 8px; margin-top: 8px; }

    /* Interactive Quiz Styling */
    .quiz-meta { display: flex; justify-content: space-between; align-items: center; font-size: 12px; color: var(--muted); }
    .quiz-timer { font-family: 'JetBrains Mono', monospace; font-weight: 700; color: #f43f5e; background: rgba(244,63,94,0.12); padding: 3px 9px; border-radius: 99px; }
    .quiz-q { font-family: 'Plus Jakarta Sans', sans-serif; font-size: 15px; font-weight: 700; line-height: 1.5; margin: 6px 0; }
    .quiz-opts { display: flex; flex-direction: column; gap: 8px; }
    .quiz-opt { text-align: left; padding: 10px 12px; font-size: 13px; font-weight: 500; border-radius: 9px; background: var(--surface); border: 1.5px solid var(--border); }
    .quiz-opt.correct { background: rgba(34,197,94,0.18); border-color: #22c55e; color: #4ade80; }
    body.paper-mode .quiz-opt.correct { color: #15803d; }
    .quiz-opt.wrong { background: rgba(239,68,68,0.16); border-color: #ef4444; color: #f87171; }
    .quiz-exp { display: none; font-size: 12.5px; padding: 10px 12px; border-radius: 9px; background: rgba(99,102,241,0.12); border: 1px solid rgba(99,102,241,0.35); line-height: 1.5; }

    @page { size: A4; margin: 14mm 14mm 17mm 14mm; }
    @media print {
      * { -webkit-print-color-adjust: exact !important; print-color-adjust: exact !important; animation: none !important; }
      body {
        background: #ffffff !important; color: #1e293b !important; height: auto !important; overflow: visible !important;
        --bg: #ffffff; --text: #1e293b; --muted: #64748b; --border: #cbd5e1; --strong: #1d4ed8;
        --cloud-bg: linear-gradient(135deg, #f5f3ff 0%, #eef2ff 100%); --cloud-border: #7c3aed; --cloud-text: #2e1065;
        --key-bg: linear-gradient(135deg, #f0fdfa 0%, #ecfeff 100%); --key-border: #0d9488; --key-text: #134e4a;
        --trap-bg: linear-gradient(135deg, #fff1f2 0%, #fff7ed 100%); --trap-border: #ea580c; --trap-text: #7c2d12;
        --sticky-bg: linear-gradient(135deg, #fefce8 0%, #fef9c3 100%); --sticky-border: #eab308; --sticky-text: #422006;
        --table-head: #eef2ff; --table-bg: #ffffff;
        --hl-bg: #fef08a; --hl-text: #1e293b;
      }
      header, .statusbar, .resume-banner, #logDrawer, #librarySidebar, .study-bar, footer, .modal-bg, .screen-signature { display: none !important; }
      .workspace, .main-col { display: block !important; overflow: visible !important; height: auto !important; }
      main { overflow: visible !important; padding: 0 0 18px 0 !important; max-width: 100% !important; position: relative; z-index: 2; }
      main h1 { background: none !important; -webkit-text-fill-color: #0f172a !important; color: #0f172a !important; border-bottom: 2.5px solid #e11d48 !important; font-size: 22px !important; }
      main h2, main h3 { page-break-after: avoid; }
      .thought-wrap, .shape-key, .shape-trap, .shape-sticky, .mermaid-card, .flip-card, table { page-break-inside: avoid; }
      .thought-cloud, .mermaid-card { box-shadow: none !important; }
      .shape-sticky::after { background: linear-gradient(135deg, #eab308 50%, #ffffff 50%) !important; }
      .flip-card { background: #f8fafc !important; margin-left: 0 !important; }
      .flip-hint { display: none !important; }
      .flip-a { display: block !important; color: #1e293b !important; }

      #printWatermark {
        display: flex !important; position: fixed; inset: 0; align-items: center; justify-content: center;
        flex-direction: column; gap: 10px; pointer-events: none; z-index: 0; opacity: 0.055; transform: rotate(-24deg);
      }
      #printWatermark img { width: 170px; height: 170px; }
      #printWatermark span { font-family: 'Plus Jakarta Sans', sans-serif; font-size: 38px; font-weight: 800; letter-spacing: 3px; color: #0f172a; }

      #printFooter {
        display: flex !important; position: fixed; bottom: 0; right: 0; align-items: center; gap: 6px;
        font-family: 'Plus Jakarta Sans', sans-serif; font-size: 10px; font-weight: 600; font-style: italic;
        color: #64748b; z-index: 5; background: rgba(255,255,255,0.88); padding: 2px 5px; border-radius: 4px;
      }
      #printFooter img { width: 14px; height: 14px; }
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

  <header>
    <div class="top-row">
      <div class="brand">
        <img src="/assets/logo.svg" alt="LB" />
        <div>LECTURE<span>BRAIN</span></div>
      </div>
      <div class="controls">
        <button onclick="toggleLibrary()" id="libBtn" title="Browse &amp; resume past chapters">&#128218; Library</button>
        <button onclick="pickVideoArea()" id="cropBtn" title="Draw exact box over your video player">&#9986; Crop Video</button>
        <button onclick="togglePaperMode()" id="themeBtn" title="Switch Dark / Paper theme">Paper</button>
        <button onclick="toggleLogs()" title="Show live speed &amp; error logs">Log</button>
        <button onclick="exportPdf()" title="Save branded PDF">Export PDF</button>
        <button onclick="downloadMd()" title="Save Markdown">.md</button>
        <button onclick="openSettings()" title="Settings">&#9881;</button>
      </div>
    </div>
    <div class="controls">
      <input id="subject" placeholder="Subject (e.g. Chemistry)" value="" style="flex:1; min-width:105px" />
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
    <aside id="librarySidebar">
      <div class="lib-head">
        <span>Past Lectures</span>
        <button onclick="backToLive()" style="padding:2px 7px; font-size:10.5px;">Live View</button>
      </div>
      <input id="libSearch" placeholder="Search chapters or topics..." oninput="loadLibrary()" />
      <div class="lib-list" id="libList"></div>
    </aside>

    <div class="main-col">
      <div class="study-bar">
        <div class="controls">
          <button onclick="highlightSelection()" id="hlBtn" title="Select text and click to yellow-highlight (or toggle mode)">&#128397; Highlight</button>
          <button onclick="openEditor()" title="Edit notes text directly">&#9998; Edit</button>
          <button class="soft-violet" onclick="startQuiz()" id="quizBtn" title="Take a timed 5-question MCQ quiz">&#9889; Quiz</button>
          <button class="soft-teal" onclick="exportAnki()" title="Download Anki CSV flashcards">&#127183; Anki</button>
          <button class="soft-violet" onclick="runWrapUp()" id="wrapBtn" title="Append Revision Sheet + Top 5 Exam Questions">&#10024; Wrap-Up</button>
        </div>
        <span id="viewingPill" style="font-size:11px; color:#a78bfa; font-weight:600;"></span>
      </div>

      <main id="notesContainer"></main>
    </div>
  </div>

  <footer>
    <div id="askAnswer"></div>
    <div class="ask-row">
      <input id="askInput" placeholder="Ask AI Brain a doubt about this lecture..." onkeydown="if(event.key==='Enter') askBrain()" />
      <button class="primary" onclick="askBrain()">Ask</button>
    </div>
  </footer>

  <!-- Edit Notes Modal -->
  <div class="modal-bg" id="editorModal">
    <div class="modal wide">
      <h3>Edit Chapter Notes</h3>
      <span class="hint">Edit any bullet, formula, or heading below. Changes save directly to your notes and PDF.</span>
      <textarea id="editorArea" rows="16" style="width:100%; font-family:'JetBrains Mono', monospace; font-size:12px; line-height:1.55;"></textarea>
      <div class="modal-actions">
        <button onclick="closeEditor()">Cancel</button>
        <button class="primary" onclick="saveEditor()">Save Changes</button>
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
          <option value="hybrid">Hybrid (Cloud Primary -> Local Ollama Backup)</option>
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
    if (window.mermaid) {
      mermaid.initialize({
        startOnLoad: false,
        theme: "base",
        securityLevel: "loose",
        flowchart: { curve: "basis", padding: 14, nodeSpacing: 34, rankSpacing: 42 },
        themeVariables: {
          fontFamily: "Plus Jakarta Sans, Inter, system-ui, sans-serif",
          fontSize: "13.5px",
          primaryColor: "#ede9fe",
          primaryTextColor: "#1e1b4b",
          primaryBorderColor: "#7c3aed",
          lineColor: "#6366f1",
          secondaryColor: "#ccfbf1",
          tertiaryColor: "#ffe4e6",
          edgeLabelBackground: "#ffffff"
        }
      });
    }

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

    const TOPIC_THEMES = [
      { border: "#6366f1", dot: "#818cf8", bgDark: "rgba(99,102,241,0.13)", bgLight: "#eef2ff", textDark: "#c7d2fe", textLight: "#3730a3" },
      { border: "#14b8a6", dot: "#2dd4bf", bgDark: "rgba(20,184,166,0.13)", bgLight: "#f0fdfa", textDark: "#99f6e4", textLight: "#0f766e" },
      { border: "#f43f5e", dot: "#fb7185", bgDark: "rgba(244,63,94,0.13)", bgLight: "#fff1f2", textDark: "#fecdd3", textLight: "#be123c" },
      { border: "#f59e0b", dot: "#fbbf24", bgDark: "rgba(245,158,11,0.13)", bgLight: "#fffbeb", textDark: "#fde68a", textLight: "#b45309" },
      { border: "#a855f7", dot: "#c084fc", bgDark: "rgba(168,85,247,0.13)", bgLight: "#faf5ff", textDark: "#e9d5ff", textLight: "#6b21a8" },
    ];

    /* Animated Vector Study Mascots */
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
    let viewingSessionId = "";
    let resumeSessionId = "";
    let activeLiveSessionId = "";
    let draftKeys = {};
    let draftModels = {};

    // Quiz state
    let quizQuestions = [];
    let quizIdx = 0;
    let quizScore = 0;
    let quizSeconds = 180;
    let quizInterval = null;

    function currentTargetSession() {
      return viewingSessionId || activeLiveSessionId || "";
    }

    function togglePaperMode() {
      const isPaper = document.body.classList.toggle("paper-mode");
      document.getElementById("themeBtn").textContent = isPaper ? "Dark" : "Paper";
      recolorHeadings();
    }

    function sanitizeAndProtectMath(md) {
      let clean = md
        .replace(/^>\s*Generated live by LectureBrain.*$/gim, "")
        .replace(/^(#{2,3}\s+)\[\d{1,2}:\d{2}(?::\d{2})?\]\s*/gm, "$1")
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

    function upgradeShapes(el) {
      el.querySelectorAll("blockquote").forEach((bq) => {
        const html = bq.innerHTML;
        if (/\[!BRAIN\]/i.test(html)) {
          const wrap = document.createElement("div");
          wrap.className = "thought-wrap";
          wrap.innerHTML =
            `<div class="thought-cloud">${MASCOT_OWL}<div>${stripLabel(html)}</div></div>` +
            `<div class="thought-bubbles"><span class="b1"></span><span class="b2"></span></div>`;
          bq.replaceWith(wrap);
        } else if (/\[!(KEY|FORMULA)\]/i.test(html)) {
          const box = document.createElement("div");
          box.className = "shape-key";
          box.innerHTML = `${MASCOT_ATOM}<div>${stripLabel(html)}</div>`;
          bq.replaceWith(box);
        } else if (/\[!TRAP\]/i.test(html)) {
          const box = document.createElement("div");
          box.className = "shape-trap";
          box.innerHTML = `${MASCOT_TRAP}<div>${stripLabel(html)}</div>`;
          bq.replaceWith(box);
        } else if (/\[!(NOTE|TIP)\]/i.test(html)) {
          const box = document.createElement("div");
          box.className = "shape-sticky";
          box.innerHTML = `${MASCOT_STAR}<div>${stripLabel(html)}</div>`;
          bq.replaceWith(box);
        }
      });
    }

    function upgradeHeadings(el) {
      let idx = 0;
      const isPaper = document.body.classList.contains("paper-mode");
      el.querySelectorAll("h3").forEach((h3) => {
        const cleanText = h3.textContent.replace(/^\[\d{1,2}:\d{2}(?::\d{2})?\]\s*/, "").trim();
        const pal = TOPIC_THEMES[idx % TOPIC_THEMES.length];
        h3.dataset.pal = String(idx % TOPIC_THEMES.length);
        idx++;
        h3.style.borderLeftColor = pal.border;
        h3.style.background = isPaper ? pal.bgLight : pal.bgDark;
        h3.style.color = isPaper ? pal.textLight : pal.textDark;
        h3.innerHTML = `<span class="topic-dot" style="background:${pal.dot}"></span><span>${cleanText}</span>`;
      });
    }

    function recolorHeadings() {
      const isPaper = document.body.classList.contains("paper-mode");
      document.querySelectorAll("#notesContainer h3[data-pal]").forEach((h3) => {
        const pal = TOPIC_THEMES[Number(h3.dataset.pal) || 0];
        h3.style.background = isPaper ? pal.bgLight : pal.bgDark;
        h3.style.color = isPaper ? pal.textLight : pal.textDark;
      });
    }

    async function renderMd(el, md, addSignature = false) {
      const { clean, mathStore } = sanitizeAndProtectMath(md);
      const parsed = window.marked ? marked.parse(clean) : clean.replace(/\n/g, "<br>");
      el.innerHTML = restoreMath(parsed, mathStore);

      upgradeShapes(el);
      upgradeHeadings(el);

      // Click existing yellow highlight to remove it
      el.querySelectorAll("mark.lb-hl").forEach((mk) => {
        mk.title = "Click to remove highlight";
        mk.onclick = async (ev) => {
          ev.stopPropagation();
          const res = await api("/api/notes/highlight", { session_id: currentTargetSession(), text: mk.textContent, remove: true });
          if (res.ok && res.markdown) {
            lastMarkdown = res.markdown;
            await renderMd(el, res.markdown, addSignature);
          }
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
            `<div class="flip-hint">Click card to reveal answer</div>` +
            `<div class="flip-a"><strong>Answer:</strong> ${aHtml}</div>`;
          li.onclick = () => li.classList.toggle("revealed");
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
      }

      if (addSignature) {
        const sig = document.createElement("div");
        sig.className = "screen-signature";
        sig.textContent = "Live generated by LectureBrain";
        el.appendChild(sig);
      }
    }

    async function api(path, body = null, method = "POST") {
      const opts = body ? { method, headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) } : { method };
      return (await fetch(path, opts)).json();
    }

    /* Library Sidebar & Resume Chapter */
    function toggleLibrary() {
      const sb = document.getElementById("librarySidebar");
      sb.classList.toggle("open");
      if (sb.classList.contains("open")) loadLibrary();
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
        card.innerHTML =
          `<div class="lib-title">${s.title}</div>` +
          `<div class="lib-meta"><span>${s.blocks} topics</span><span>${s.updated}</span></div>` +
          `<div class="lib-actions">` +
            `<button class="soft-teal" onclick="event.stopPropagation(); prepareResume('${s.id}', ${JSON.stringify(s.subject)}, ${JSON.stringify(s.chapter)}, ${JSON.stringify(s.title)})">Resume</button>` +
            `<button onclick="event.stopPropagation(); deleteSession('${s.id}')" style="color:#f87171;">Delete</button>` +
          `</div>`;
        card.onclick = () => openPastSession(s.id, s.title, s.subject, s.chapter);
        list.appendChild(card);
      });
    }

    async function openPastSession(id, title, subj, chap) {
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
      document.getElementById("resumeText").textContent = `Ready to continue "${title}" — click Start to append Day 2 notes!`;
      document.getElementById("resumeBanner").style.display = "flex";
      openPastSession(id, title, subj, chap);
    }

    function clearResume() {
      resumeSessionId = "";
      document.getElementById("resumeBanner").style.display = "none";
    }

    async function deleteSession(id) {
      if (!confirm("Delete this saved chapter permanently?")) return;
      const res = await api("/api/sessions/" + encodeURIComponent(id), null, "DELETE");
      if (!res.ok && res.error) alert(res.error);
      if (viewingSessionId === id) backToLive();
      loadLibrary();
    }

    /* Highlight & Live Editor */
    async function highlightSelection() {
      const sel = window.getSelection().toString().trim();
      if (!sel) {
        alert("Select any phrase inside your notes with your mouse, then click Highlight!");
        return;
      }
      const res = await api("/api/notes/highlight", { session_id: currentTargetSession(), text: sel });
      if (res.ok && res.markdown) {
        lastMarkdown = res.markdown;
        window.getSelection().removeAllRanges();
        await renderMd(document.getElementById("notesContainer"), res.markdown, true);
      } else if (res.message) {
        alert(res.message);
      }
    }

    async function openEditor() {
      const sid = currentTargetSession();
      const md = await (await fetch("/api/notes?session_id=" + encodeURIComponent(sid))).text();
      document.getElementById("editorArea").value = md;
      document.getElementById("editorModal").style.display = "flex";
    }
    function closeEditor() { document.getElementById("editorModal").style.display = "none"; }
    async function saveEditor() {
      const md = document.getElementById("editorArea").value;
      const res = await api("/api/notes/save", { session_id: currentTargetSession(), markdown: md });
      if (res.ok) {
        lastMarkdown = md;
        await renderMd(document.getElementById("notesContainer"), md, true);
        closeEditor();
      } else {
        alert(res.message || "Could not save.");
      }
    }

    /* Video Area Cropper */
    async function pickVideoArea() {
      const btn = document.getElementById("cropBtn");
      const old = btn.innerHTML;
      btn.textContent = "Drag box on screen...";
      btn.disabled = true;
      try {
        const res = await api("/api/pick-region");
        if (res.ok) {
          document.getElementById("areaBadge").textContent = `CROP ${res.bbox.width}x${res.bbox.height}`;
        } else if (res.message && res.message !== "Selection cancelled.") {
          alert(res.message);
        }
      } finally {
        btn.innerHTML = old;
        btn.disabled = false;
      }
    }

    /* Interactive Timed MCQ Quiz */
    async function startQuiz() {
      const btn = document.getElementById("quizBtn");
      const old = btn.innerHTML;
      btn.disabled = true;
      btn.textContent = "Building Quiz...";
      try {
        const res = await api("/api/quiz", { session_id: currentTargetSession() });
        if (!res.ok) {
          alert(res.message || "Could not build quiz.");
          return;
        }
        quizQuestions = res.questions;
        quizIdx = 0;
        quizScore = 0;
        quizSeconds = quizQuestions.length * 40;
        document.getElementById("quizModal").style.display = "flex";
        startQuizTimer();
        renderQuizQuestion();
      } finally {
        btn.disabled = false;
        btn.innerHTML = old;
      }
    }

    function startQuizTimer() {
      clearInterval(quizInterval);
      const tick = () => {
        const m = String(Math.floor(quizSeconds / 60)).padStart(2, "0");
        const s = String(quizSeconds % 60).padStart(2, "0");
        document.getElementById("quizTimer").textContent = `${m}:${s}`;
        if (quizSeconds <= 0) {
          clearInterval(quizInterval);
          showQuizResult();
        }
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
      const buttons = document.querySelectorAll("#quizOpts .quiz-opt");
      buttons.forEach((b, i) => {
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
      nextBtn.style.display = "inline-block";
      nextBtn.textContent = quizIdx + 1 < quizQuestions.length ? "Next Question ->" : "See Final Score";
    }

    function nextQuizQ() {
      quizIdx++;
      if (quizIdx < quizQuestions.length) renderQuizQuestion();
      else showQuizResult();
    }

    function showQuizResult() {
      clearInterval(quizInterval);
      document.getElementById("quizNextBtn").style.display = "none";
      const pct = Math.round((quizScore / Math.max(1, quizQuestions.length)) * 100);
      document.getElementById("quizBody").innerHTML =
        `<div style="text-align:center; padding:18px 8px;">` +
          `<div style="font-size:34px; font-weight:800; color:#8b5cf6;">${quizScore} / ${quizQuestions.length} (${pct}%)</div>` +
          `<p style="color:var(--muted); margin-top:8px;">${pct >= 80 ? "Strong chapter grip! You are exam-ready." : "Good run! Highlight the tricky bullets above and test once more."}</p>` +
        `</div>`;
    }
    function closeQuiz() { clearInterval(quizInterval); document.getElementById("quizModal").style.display = "none"; }

    /* Anki, Wrap-Up, PDF & Markdown Export */
    function exportAnki() {
      const sid = currentTargetSession();
      window.location = "/api/export-anki?session_id=" + encodeURIComponent(sid);
    }

    function downloadMd() {
      const sid = currentTargetSession();
      window.location = "/api/download?session_id=" + encodeURIComponent(sid);
    }

    function exportPdf() {
      const h1 = document.querySelector("#notesContainer h1");
      const oldTitle = document.title;
      const fallback = [document.getElementById("subject").value, document.getElementById("chapter").value].filter(Boolean).join(" - ");
      document.title = (h1 ? h1.textContent.trim() : fallback) || "Lecture Notes";
      window.print();
      setTimeout(() => { document.title = oldTitle; }, 1000);
    }

    async function runWrapUp() {
      const btn = document.getElementById("wrapBtn");
      const old = btn.innerHTML;
      btn.disabled = true;
      btn.textContent = "Writing...";
      try {
        const res = await api("/api/wrapup", { session_id: currentTargetSession() });
        if (!res.ok && res.message) alert(res.message);
        else if (res.markdown) {
          lastMarkdown = res.markdown;
          await renderMd(document.getElementById("notesContainer"), res.markdown, true);
        }
      } finally {
        btn.disabled = false;
        btn.innerHTML = old;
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
        if (document.getElementById("librarySidebar").classList.contains("open")) loadLibrary();
      } else {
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

    async function togglePause() {
      await api(isPaused ? "/api/resume" : "/api/pause");
      poll();
    }

    async function forceTick() { await api("/api/force-tick"); }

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
      syncActiveKey();
      syncActiveModel();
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
        document.getElementById("pauseBtn").style.display = isRunning ? "inline-block" : "none";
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

        if (!viewingSessionId) {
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

    poll();
    setInterval(poll, 2000);
  </script>
</body>
</html>
'@
[System.IO.File]::WriteAllText("$root\ui\index.html", $htmlCode, $utf8)

# 7. Verify & Launch
& "$root\.venv\Scripts\python.exe" -c "import sys; sys.path.insert(0, r'$root'); import app; print('TWEAK 5 PRO STUDIO INSTALLED SUCCESSFULLY!')"
if ($LASTEXITCODE -eq 0) {
    Start-Process -FilePath "$root\.venv\Scripts\pythonw.exe" -ArgumentList "`"$root\desktop_app.pyw`"" -WorkingDirectory $root
}