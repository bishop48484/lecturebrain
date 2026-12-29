import io
import queue
import re
import tempfile
import threading
import time
import wave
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


def _clean_note_output(text: str) -> str:
    # Remove any accidental leading [00:01:00] timestamps from headings
    t = re.sub(r"^(#{2,3}\s+)\[\d{1,2}:\d{2}(?::\d{2})?\]\s*", r"\1", text.strip(), flags=re.MULTILINE); return re.sub(r"^(#{2,3}\s+)(?:Clean Concise Topic Title|Short Specific Topic Heading)\s*:?\s*", r"\1", t, flags=re.MULTILINE | re.IGNORECASE)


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
        import requests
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