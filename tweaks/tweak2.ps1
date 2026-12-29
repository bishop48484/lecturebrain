$ErrorActionPreference = "Stop"
$root = "$env:USERPROFILE\LectureBrain"
$utf8 = New-Object System.Text.UTF8Encoding($false)

Write-Host "Applying Tweak 2 to LectureBrain..." -ForegroundColor Cyan

Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like "*LectureBrain*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 400

# 1. Update config.json (keeps your API key & settings)
$cfgPath = "$root\config.json"
$cfg = Get-Content $cfgPath -Raw | ConvertFrom-Json
$cfg | Add-Member -NotePropertyName "note_style" -NotePropertyValue "smart_concise" -Force
$cfg | Add-Member -NotePropertyName "include_diagrams" -NotePropertyValue $true -Force
$cfg | Add-Member -NotePropertyName "include_screenshots" -NotePropertyValue $false -Force
[System.IO.File]::WriteAllText($cfgPath, ($cfg | ConvertTo-Json -Depth 5), $utf8)

# 2. prompts.py (4 Note Styles + Strict Deduplication + Mermaid Flowcharts)
$promptsCode = @'
FENCE = chr(96) * 3

STYLE_INSTRUCTIONS = {
    "smart_concise": """STYLE: SMART CONCISE (Default Exam-Ready Distillation)
- Do NOT copy-paste every line from the slide. Understand the concept and rewrite it cleanly in your own crisp, easy-to-remember words.
- Compress lengthy explanations into tight, high-yield bullets so an entire chapter stays short, scannable, and stress-free - while NEVER dropping any exam-scoring definition, keyword, condition, or formula.
- Format:
### [{timestamp}] {short_topic_title}
- 2 to 4 crisp, high-yield bullets (bold key exam terms, use LaTeX `$...$` / `$$...$$` for math/formulas).
- **AI Brain:** 1-2 sharp lines giving the core intuition, memory hook, or common exam trap.""",

    "detailed": """STYLE: DETAILED + AI BRAIN
- Capture complete definitions, step-by-step derivations, examples, and conditions cleanly in clear {output_language}.
- Format:
### [{timestamp}] {short_topic_title}

**Lecture Notes**
- Thorough, structured bullets covering definitions, derivation steps, formulas, and numerical/conceptual examples.

**AI Brain (Intuition & Traps)**
- **Why it works:** 1-2 crisp lines explaining the underlying mental model or link to earlier concepts.
- **Exam trap / edge case:** 1 line on what students commonly get wrong (omit only if none applies).""",

    "short_revision": """STYLE: SHORT REVISION CHEAT-SHEET
- Ultra-compact, rapid-revision bullets only. Maximum 3 short bullets per window.
- Prioritize formulas, laws, exceptions, and exact keywords needed to score marks in exams. Skip storytelling and extra prose.
- Format:
### [{timestamp}] {short_topic_title}
- Tight keyword/formula bullets only.""",

    "flip_cards": """STYLE: INTERACTIVE FLIP CARDS (ACTIVE RECALL)
- Convert the new concepts taught in this window into 1 to 3 crisp, exam-focused Question & Answer flashcards.
- Use this EXACT Markdown bullet format for every card so the app turns them into clickable flip cards:
### [{timestamp}] {short_topic_title}
- **Q:** Clear, specific exam or concept question?
  **A:** Crisp, direct, mark-scoring answer (with LaTeX formula if applicable).""",
}

DIAGRAM_RULE = f"""
VISUAL FLOWCHART / DIAGRAM RULE (Mermaid):
- Whenever this window teaches a derivation sequence, classification tree, timeline, reaction pathway, mechanism, or cause-and-effect chain, include ONE compact Mermaid diagram right after the bullets:
{FENCE}mermaid
graph LR
  A["Step or Concept 1"] --> B["Step or Concept 2"]
{FENCE}
- STRICT MERMAID SYNTAX: Use `graph LR` or `graph TD` only. ALWAYS wrap every node label in double quotes like `A["Label here"]`. NEVER put `$LaTeX$` inside Mermaid labels (use plain text like `F = m x a`, `H2O`, `Delta E` instead).
- Do NOT force a diagram for a single simple sentence or definition; only include one when a visual map genuinely improves understanding.
"""

BASE_RULES = """You are LectureBrain, an elite academic note-taker and subject tutor watching a live lecture alongside a student.
Translate spoken Hinglish or regional phrasing cleanly into crisp, exam-ready {output_language} while keeping exact technical terms, chemical/physics symbols, and formulas accurate.

CRITICAL RULES:
1. STRICT DEDUPLICATION: Read "LAST 3 NOTES ALREADY WRITTEN" and "ROLLING CHAPTER BRIEF" carefully. If the teacher is still talking about, re-explaining, or repeating the EXACT same concept already covered in those notes with no genuinely new sub-topic, formula, law, or exam point, respond with ONLY the exact text: NO_NEW_INFO
2. ZERO FILLER: If the window contains only banter, greetings, mic checks, ads, breaks, or motivation talk, respond with ONLY: NO_NEW_INFO
3. GROUNDING: Never invent formulas or facts contradicting the teacher or slide. If the slide clarifies messy audio, trust the slide.
4. MATH FORMATTING: Use standard LaTeX (`$E = mc^2$` inline, `$$...$$` display) in text bullets.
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
    output_language: str = "English",
    note_style: str = "smart_concise",
    include_diagrams: bool = True,
) -> tuple[str, str]:
    style_block = STYLE_INSTRUCTIONS.get(note_style, STYLE_INSTRUCTIONS["smart_concise"]).format(
        output_language=output_language,
        timestamp=timestamp,
        short_topic_title="Concise Topic Title",
    )
    diag_block = DIAGRAM_RULE if (include_diagrams and note_style != "flip_cards") else "\nDo NOT output Mermaid diagrams in this mode.\n"

    sys_prompt = (
        BASE_RULES.format(output_language=output_language)
        + "\n"
        + style_block
        + "\n"
        + diag_block
    )

    user_prompt = f"""SUBJECT: {subject or 'General'}
CHAPTER: {chapter or 'Live Lecture'}
TIMESTAMP: {timestamp}

--- ROLLING CHAPTER BRIEF ---
{rolling_brief or 'Start of lecture.'}

--- LAST 3 NOTES ALREADY WRITTEN (DO NOT REPEAT THESE POINTS) ---
{recent_notes or 'None yet.'}

--- RELEVANT EARLIER NOTES (RAG) ---
{rag_context or 'None yet.'}

--- LAST WINDOW TRANSCRIPT ---
{transcript}

--- VISUAL CONTEXT ---
{num_images} slide/board frame(s) attached for your eyes only (do not mention screenshots in your output).

Check carefully if genuinely NEW chapter material appeared that is NOT already in the last 3 notes. If repeated or filler, output ONLY `NO_NEW_INFO`. Otherwise write the note block strictly in the requested style."""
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
[System.IO.File]::WriteAllText("$root\prompts.py", $promptsCode, $utf8)

# 3. worker.py (deduplication + note styles + silent slide reading without pasting messy screenshots)
$workerCode = @'
import queue
import tempfile
import threading
import time
from datetime import datetime
from pathlib import Path

from llm_client import LLMClient
from memory import LectureMemory
from prompts import COMPACT_PROMPT, build_tick_prompt


def _format_elapsed(seconds: float) -> str:
    s = int(max(0, seconds))
    h, rem = divmod(s, 3600)
    m, sec = divmod(rem, 60)
    return f"{h:02d}:{m:02d}:{sec:02d}"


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
        self.status_text = "Ready - play your lecture and click Start"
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
        self.log("Engine ready (Tweak 2: Smart Concise + Diagrams + Dedup).")

    def log(self, msg: str):
        line = f"[{datetime.now().strftime('%H:%M:%S')}] {msg}"
        with self._log_lock:
            self.logs.append(line)
            if len(self.logs) > 60:
                self.logs = self.logs[-60:]
        print(line, flush=True)

    def get_logs(self) -> list[str]:
        with self._log_lock:
            return list(self.logs)

    def update_config(self, new_config: dict):
        self.config = new_config
        self.llm.reload(new_config)
        self.log(
            f"Settings saved: style={new_config.get('note_style')}, "
            f"diagrams={new_config.get('include_diagrams')}, "
            f"screenshots={new_config.get('include_screenshots')}, "
            f"mode={new_config.get('provider')}"
        )

    def start(self, subject: str, chapter: str):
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
        self.status_text = "Starting speech engine..."
        self.log(f"Starting session: {subject} - {chapter} (style={self.config.get('note_style', 'smart_concise')})")
        threading.Thread(target=self._boot_session, args=(subject, chapter), daemon=True).start()

    def _boot_session(self, subject: str, chapter: str):
        try:
            if self.whisper is None:
                from faster_whisper import WhisperModel
                model_size = self.config.get("whisper_model", "base")
                device = self.config.get("whisper_device", "cpu")
                compute_type = "int8" if device == "cpu" else "int8_float16"
                self.status_text = f"Loading Whisper ({model_size} on {device})..."
                self.log(f"Loading faster-whisper '{model_size}' on {device}...")
                t0 = time.time()
                self.whisper = WhisperModel(model_size, device=device, compute_type=compute_type, cpu_threads=4)
                self.log(f"Whisper loaded in {time.time() - t0:.1f}s.")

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
            self.log("ERROR: PyAudioWPatch missing.")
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
                        if region == "left_half":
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
                self.status_text = f"[{ts}] Quiet - skipped"
                self.log(f"[{ts}] No audio captured - skipped.")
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
                self.log(f"[{ts}] Previous tick still running - skipped tick #{tick_id}.")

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

    def _process_job(self, tick_id: int, ts: str, combined_bytes: bytes, new_bytes_only: bytes, frames: list, sample_rate: int, channels: int):
        import numpy as np

        samples = np.frombuffer(new_bytes_only, dtype=np.int16).astype(np.float32)
        rms = float(np.sqrt(np.mean(samples ** 2))) if samples.size else 0.0
        if rms < float(self.config.get("silence_rms_threshold", 120)):
            self.skipped_count += 1
            self.status_text = f"[{ts}] Silent window - skipped"
            self.log(f"[{ts}] Silent audio (RMS={rms:.0f}) - skipped.")
            return

        temp_img_paths: list[Path] = []
        try:
            self.status_text = f"[{ts}] Transcribing..."
            t0 = time.time()
            audio_f32 = self._pcm_to_16k_mono(combined_bytes, sample_rate, channels)
            try:
                segments, _ = self.whisper.transcribe(audio_f32, vad_filter=True, beam_size=1)
                transcript = " ".join(seg.text.strip() for seg in segments if seg.text.strip()).strip()
            except Exception:
                segments, _ = self.whisper.transcribe(audio_f32, vad_filter=False, beam_size=1)
                transcript = " ".join(seg.text.strip() for seg in segments if seg.text.strip()).strip()
            w_sec = time.time() - t0

            if len(transcript) < 15:
                self.skipped_count += 1
                self.status_text = f"[{ts}] No speech detected - skipped"
                self.log(f"[{ts}] Whisper ({w_sec:.1f}s): no usable speech.")
                return

            word_count = len(transcript.split())
            self.log(f"[{ts}] Whisper: {word_count} words in {w_sec:.1f}s | {len(frames)} slide frame(s) read")

            for idx, im in enumerate(frames):
                p = Path(tempfile.gettempdir()) / f"lb_{self.session_id}_{tick_id}_{idx}.jpg"
                im.save(p, format="JPEG", quality=70)
                temp_img_paths.append(p)

            self.status_text = f"[{ts}] AI Brain writing notes..."
            t1 = time.time()
            recent_notes = self.memory.get_recent_notes(limit=3)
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
                output_language=self.config.get("output_language", "English"),
                note_style=self.config.get("note_style", "smart_concise"),
                include_diagrams=bool(self.config.get("include_diagrams", True)),
            )

            output = self.llm.generate(sys_prompt, user_prompt, temp_img_paths)
            ai_sec = time.time() - t1

            if not output or "NO_NEW_INFO" in output.upper()[:30]:
                self.skipped_count += 1
                self.status_text = f"[{ts}] Duplicate/filler skipped ({ai_sec:.1f}s)"
                self.log(f"[{ts}] AI ({ai_sec:.1f}s via {self.llm.last_engine_used}): NO_NEW_INFO skipped.")
                return

            saved_rel_paths = []
            if bool(self.config.get("include_screenshots", False)) and temp_img_paths:
                best_src = temp_img_paths[-1]
                rel = f"images/tick_{tick_id:04d}.jpg"
                dest = self.memory.session_dir / rel
                dest.write_bytes(best_src.read_bytes())
                saved_rel_paths.append(rel)

            self.memory.add_note(ts, transcript, output, saved_rel_paths)
            self.status_text = f"[{ts}] Note added ({w_sec + ai_sec:.1f}s - {self.llm.last_engine_used})"
            self.log(f"[{ts}] Note saved in {ai_sec:.1f}s via {self.llm.last_engine_used}.")

            compact_n = int(self.config.get("compact_every_n_notes", 15))
            if self.memory.notes_since_compact >= compact_n:
                self._compact_brief()

        except Exception as exc:
            self.status_text = f"[{ts}] Error: {exc}"
            self.log(f"[{ts}] ERROR: {exc}")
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

# 4. app.py (Settings API for Note Style, Diagrams, Screenshots)
$appCode = @'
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

config = json.loads(CONFIG_PATH.read_text(encoding="utf-8-sig"))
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
        "engine": worker.llm.last_engine_used,
        "note_style": config.get("note_style", "smart_concise"),
        "logs": worker.get_logs(),
    }


@app.get("/api/settings")
def get_settings():
    return {
        "gemini_api_key": config.get("gemini_api_key", ""),
        "provider": config.get("provider", "hybrid"),
        "tick_seconds": config.get("tick_seconds", 45),
        "capture_region": config.get("capture_region", "left_half"),
        "note_style": config.get("note_style", "smart_concise"),
        "include_diagrams": bool(config.get("include_diagrams", True)),
        "include_screenshots": bool(config.get("include_screenshots", False)),
        "obsidian_vault_folder": config.get("obsidian_vault_folder", ""),
        "hardware_tier": config.get("hardware_tier", "Auto"),
        "ollama_model": config.get("ollama_model", "qwen3.5:2b"),
        "gemini_primary_model": config.get("gemini_primary_model", "gemini-3.5-flash-lite"),
    }


@app.post("/api/settings")
def save_settings(req: SettingsRequest):
    config["gemini_api_key"] = req.gemini_api_key.strip()
    config["provider"] = req.provider
    config["tick_seconds"] = max(20, min(180, int(req.tick_seconds)))
    config["capture_region"] = req.capture_region
    config["note_style"] = req.note_style
    config["include_diagrams"] = bool(req.include_diagrams)
    config["include_screenshots"] = bool(req.include_screenshots)
    config["obsidian_vault_folder"] = req.obsidian_vault_folder.strip().replace("\\", "/")
    CONFIG_PATH.write_text(json.dumps(config, indent=2), encoding="utf-8")
    worker.update_config(config)
    return {"ok": True}


@app.get("/api/notes", response_class=PlainTextResponse)
def get_notes():
    if not worker.memory:
        return (
            "# Welcome to LectureBrain\n\n"
            "1. Snap your lecture video to the **left half** (`Win + Left`) and LectureBrain to the **right half** (`Win + Right`).\n"
            "2. Enter your **Subject** & **Chapter** above and click **Start**.\n"
            "3. Switch between **Smart Concise**, **Detailed + AI Brain**, **Short Revision**, and **Flip Cards** anytime in **Settings**.\n"
            "4. Click **Export PDF** after finishing your lecture to save a clean, printable PDF with math & flowcharts."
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
[System.IO.File]::WriteAllText("$root\app.py", $appCode, $utf8)

# 5. ui/index.html (Mermaid vector flowcharts + Interactive Flip Cards + Clean Export PDF)
$htmlCode = @'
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
  <script src="https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.min.js"></script>
  <style>
    :root {
      --bg: #0b0c10; --panel: #13151c; --border: #252834;
      --text: #e8eaef; --muted: #9aa0b0; --accent: #dc2626; --accent-hover: #b91c1c; --ok: #22c55e; --err: #ef4444;
    }
    * { box-sizing: border-box; }
    body { margin: 0; font-family: system-ui, -apple-system, Segoe UI, sans-serif; background: var(--bg); color: var(--text); height: 100vh; display: flex; flex-direction: column; overflow: hidden; }
    header { background: var(--panel); border-bottom: 1px solid var(--border); padding: 10px 14px; display: flex; flex-direction: column; gap: 8px; }
    .top-row { display: flex; align-items: center; justify-content: space-between; gap: 8px; flex-wrap: wrap; }
    .brand { font-weight: 800; letter-spacing: 0.6px; font-size: 15px; color: #fff; }
    .brand span { color: var(--accent); }
    .controls { display: flex; gap: 6px; flex-wrap: wrap; align-items: center; }
    input, select { background: var(--bg); color: var(--text); border: 1px solid var(--border); border-radius: 6px; padding: 6px 9px; font-size: 13px; }
    button { background: var(--border); color: var(--text); border: none; border-radius: 6px; padding: 6px 10px; font-size: 12.5px; font-weight: 600; cursor: pointer; }
    button.primary { background: var(--accent); color: #fff; }
    button.primary:hover { background: var(--accent-hover); }
    button:hover { opacity: 0.9; }
    .statusbar { background: #101218; border-bottom: 1px solid var(--border); padding: 6px 14px; font-size: 11.5px; color: var(--muted); display: flex; justify-content: space-between; align-items: center; gap: 8px; flex-wrap: wrap; }
    .dot { display: inline-block; width: 8px; height: 8px; border-radius: 50%; background: #64748b; margin-right: 6px; }
    .dot.live { background: var(--ok); box-shadow: 0 0 8px var(--ok); }
    .dot.err { background: var(--err); box-shadow: 0 0 8px var(--err); }
    .badge { background: #1d202b; color: #cbd5e1; border: 1px solid var(--border); border-radius: 4px; padding: 1px 6px; font-size: 11px; margin-left: 6px; }
    #logDrawer { display: none; background: #07080b; border-bottom: 1px solid var(--border); padding: 8px 14px; max-height: 150px; overflow-y: auto; font-family: ui-monospace, Consolas, monospace; font-size: 11px; color: #a7f3d0; white-space: pre-wrap; line-height: 1.45; }
    main { flex: 1; overflow-y: auto; padding: 16px 20px; line-height: 1.65; }
    main h1, main h2, main h3 { color: #fff; margin-top: 18px; }
    main h3 { border-left: 3px solid var(--accent); padding-left: 10px; font-size: 15.5px; }
    main img { max-width: 100%; border-radius: 8px; border: 1px solid var(--border); margin: 8px 0; }
    main hr { border: none; border-top: 1px solid var(--border); margin: 18px 0; }
    main blockquote { border-left: 3px solid var(--border); margin: 8px 0; padding-left: 12px; color: var(--muted); }
    .mermaid-card { background: #ffffff; color: #111827; border-radius: 8px; padding: 12px; margin: 12px 0; overflow-x: auto; text-align: center; border: 1px solid var(--border); }
    .mermaid-card svg { max-width: 100%; height: auto; }
    .flip-card { list-style: none; background: #151822; border: 1px solid #2b3040; border-left: 3px solid var(--accent); border-radius: 8px; padding: 11px 14px; margin: 10px 0 10px -18px; cursor: pointer; transition: border-color 0.15s; }
    .flip-card:hover { border-color: #64748b; }
    .flip-q { font-weight: 600; color: #fff; }
    .flip-hint { font-size: 11px; color: var(--muted); margin-top: 5px; }
    .flip-a { display: none; margin-top: 8px; padding-top: 8px; border-top: 1px dashed #2d3345; color: #cbd5e1; }
    .flip-card.revealed .flip-a { display: block; }
    .flip-card.revealed .flip-hint { display: none; }
    footer { background: var(--panel); border-top: 1px solid var(--border); padding: 10px 14px; display: flex; flex-direction: column; gap: 8px; }
    .ask-row { display: flex; gap: 8px; }
    .ask-row input { flex: 1; }
    #askAnswer { display: none; background: #0f1117; border: 1px solid var(--border); border-radius: 8px; padding: 10px 12px; max-height: 180px; overflow-y: auto; font-size: 13px; }
    .modal-bg { display: none; position: fixed; inset: 0; background: rgba(0,0,0,0.72); align-items: center; justify-content: center; z-index: 50; }
    .modal { background: var(--panel); border: 1px solid var(--border); border-radius: 10px; width: 92%; max-width: 440px; max-height: 92vh; overflow-y: auto; padding: 18px; display: flex; flex-direction: column; gap: 11px; }
    .modal h3 { margin: 0 0 4px; color: #fff; }
    .field { display: flex; flex-direction: column; gap: 4px; font-size: 12px; color: var(--muted); }
    .check-row { display: flex; align-items: center; gap: 8px; font-size: 12.5px; color: var(--text); cursor: pointer; }
    .modal-actions { display: flex; justify-content: flex-end; gap: 8px; margin-top: 6px; }

    @media print {
      body { background: #ffffff !important; color: #111827 !important; height: auto !important; overflow: visible !important; }
      header, .statusbar, #logDrawer, footer, .modal-bg { display: none !important; }
      main { overflow: visible !important; padding: 0 !important; max-width: 100% !important; color: #111827 !important; }
      main h1, main h2, main h3 { color: #0f172a !important; page-break-after: avoid; }
      main h3 { border-left: 3px solid #dc2626 !important; }
      main hr { border-top: 1px solid #cbd5e1 !important; }
      main blockquote { color: #475569 !important; border-left: 3px solid #94a3b8 !important; }
      .mermaid-card { border: 1px solid #cbd5e1 !important; page-break-inside: avoid; }
      .flip-card { background: #f8fafc !important; border: 1px solid #cbd5e1 !important; border-left: 3px solid #dc2626 !important; margin-left: 0 !important; page-break-inside: avoid; }
      .flip-q { color: #0f172a !important; }
      .flip-hint { display: none !important; }
      .flip-a { display: block !important; color: #1e293b !important; border-top-color: #cbd5e1 !important; }
    }
  </style>
</head>
<body>
  <header>
    <div class="top-row">
      <div class="brand">LECTURE<span>BRAIN</span></div>
      <div class="controls">
        <button onclick="forceTick()" title="Write a note right now">Capture Now</button>
        <button onclick="toggleLogs()" title="Show live speed & error logs">Log</button>
        <button onclick="exportPdf()" title="Save clean printable PDF">Export PDF</button>
        <button onclick="window.location='/api/download'" title="Save Markdown notes">.md</button>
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
    <div>
      <span class="dot" id="liveDot"></span><span id="statusText">Ready</span>
      <span class="badge" id="styleBadge">Smart Concise</span>
    </div>
    <div>
      <span id="statsText">Notes: 0</span> &nbsp;|&nbsp;
      <label><input type="checkbox" id="autoScroll" checked /> Auto-scroll</label>
    </div>
  </div>

  <div id="logDrawer">Waiting for activity...</div>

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
        <label>Note Style</label>
        <select id="cfgStyle">
          <option value="smart_concise">Smart Concise (Distilled + 1-line AI Brain)</option>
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
        Embed raw video screenshots in notes (Off = cleaner notes)
      </label>
      <div class="field">
        <label>AI Mode</label>
        <select id="cfgProvider">
          <option value="hybrid">Hybrid (Gemini Cloud -> Local Ollama Backup)</option>
          <option value="gemini">Gemini Cloud Only</option>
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
        <label>Screen Area to Watch (AI reads slides silently)</label>
        <select id="cfgRegion">
          <option value="left_half">Left Half (Split-Screen Recommended)</option>
          <option value="full">Full Screen</option>
          <option value="right_half">Right Half</option>
        </select>
      </div>
      <div class="field">
        <label>Gemini API Key (from aistudio.google.com)</label>
        <input id="cfgKey" type="password" placeholder="Paste Gemini API key here" />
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
      mermaid.initialize({ startOnLoad: false, theme: "default", securityLevel: "loose" });
    }

    const STYLE_LABELS = {
      smart_concise: "Smart Concise",
      detailed: "Detailed + AI Brain",
      short_revision: "Short Revision",
      flip_cards: "Flip Cards",
    };

    let lastMarkdown = "";
    let isRunning = false;
    let isPaused = false;
    let failCount = 0;
    let mermaidCounter = 0;

    async function renderMd(el, md) {
      el.innerHTML = window.marked ? marked.parse(md) : md.replace(/\n/g, "<br>");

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
    }

    function exportPdf() {
      const subj = (document.getElementById("subject").value || "Lecture").trim();
      const chap = (document.getElementById("chapter").value || "Notes").trim();
      const oldTitle = document.title;
      document.title = `${subj} - ${chap} (LectureBrain)`;
      window.print();
      setTimeout(() => { document.title = oldTitle; }, 1000);
    }

    async function api(path, body = null) {
      const opts = body ? { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) } : { method: "POST" };
      return (await fetch(path, opts)).json();
    }

    function toggleLogs() {
      const d = document.getElementById("logDrawer");
      d.style.display = d.style.display === "block" ? "none" : "block";
      d.scrollTop = d.scrollHeight;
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
      document.getElementById("cfgStyle").value = s.note_style || "smart_concise";
      document.getElementById("cfgDiagrams").checked = s.include_diagrams !== false;
      document.getElementById("cfgScreenshots").checked = Boolean(s.include_screenshots);
      document.getElementById("cfgKey").value = s.gemini_api_key || "";
      document.getElementById("cfgProvider").value = s.provider || "hybrid";
      document.getElementById("cfgTick").value = String(s.tick_seconds || 45);
      document.getElementById("cfgRegion").value = s.capture_region || "left_half";
      document.getElementById("cfgObsidian").value = s.obsidian_vault_folder || "";
      document.getElementById("cfgHwInfo").textContent = `Primary: ${s.gemini_primary_model} | Offline: ${s.ollama_model}`;
      document.getElementById("settingsModal").style.display = "flex";
    }

    function closeSettings() { document.getElementById("settingsModal").style.display = "none"; }

    async function saveSettings() {
      await api("/api/settings", {
        note_style: document.getElementById("cfgStyle").value,
        include_diagrams: document.getElementById("cfgDiagrams").checked,
        include_screenshots: document.getElementById("cfgScreenshots").checked,
        gemini_api_key: document.getElementById("cfgKey").value,
        provider: document.getElementById("cfgProvider").value,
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
      const res = await api("/api/ask", { question: q });
      await renderMd(box, res.answer || "No answer.");
      inp.value = "";
    }

    async function poll() {
      try {
        const st = await (await fetch("/api/status")).json();
        failCount = 0;
        isRunning = st.running;
        isPaused = st.paused;
        document.getElementById("startStopBtn").textContent = isRunning ? "Stop" : "Start";
        document.getElementById("pauseBtn").style.display = isRunning ? "inline-block" : "none";
        document.getElementById("pauseBtn").textContent = isPaused ? "Resume" : "Pause";
        document.getElementById("statusText").textContent = st.status_text;
        document.getElementById("styleBadge").textContent = STYLE_LABELS[st.note_style] || "Smart Concise";
        document.getElementById("statsText").textContent = `Notes: ${st.total_notes} | Skipped: ${st.skipped_count}`;
        document.getElementById("liveDot").className = isRunning && !isPaused ? "dot live" : "dot";

        if (st.logs && st.logs.length) {
          const d = document.getElementById("logDrawer");
          d.textContent = st.logs.join("\n");
          if (d.style.display === "block") d.scrollTop = d.scrollHeight;
        }

        const md = await (await fetch("/api/notes")).text();
        if (md !== lastMarkdown) {
          lastMarkdown = md;
          const el = document.getElementById("notesContainer");
          await renderMd(el, md);
          if (document.getElementById("autoScroll").checked) {
            el.scrollTop = el.scrollHeight;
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

# 6. Verify & Launch
& "$root\.venv\Scripts\python.exe" -c "import sys; sys.path.insert(0, r'$root'); import app; print('TWEAK 2 INSTALLED SUCCESSFULLY!')"
if ($LASTEXITCODE -eq 0) {
    Start-Process -FilePath "$root\.venv\Scripts\pythonw.exe" -ArgumentList "`"$root\desktop_app.pyw`"" -WorkingDirectory $root
}