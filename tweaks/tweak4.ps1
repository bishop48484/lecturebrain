$ErrorActionPreference = "Stop"
$root = "$env:USERPROFILE\LectureBrain"
$utf8 = New-Object System.Text.UTF8Encoding($false)

Write-Host "Applying Tweak 4 (Branding, Visual Shapes, Pro PDF & Wrap-Up)..." -ForegroundColor Cyan

Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like "*LectureBrain*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 400

# 1. Generate crisp LectureBrain SVG + multi-resolution Windows .ico logo
New-Item -ItemType Directory -Path "$root\assets" -Force | Out-Null

$svgLogo = @'
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128">
  <defs>
    <linearGradient id="lbBg" x1="0%" y1="0%" x2="100%" y2="100%">
      <stop offset="0%" stop-color="#141620"/>
      <stop offset="100%" stop-color="#090a0f"/>
    </linearGradient>
    <linearGradient id="lbRed" x1="0%" y1="0%" x2="100%" y2="100%">
      <stop offset="0%" stop-color="#f43f5e"/>
      <stop offset="100%" stop-color="#dc2626"/>
    </linearGradient>
  </defs>
  <rect x="6" y="6" width="116" height="116" rx="28" fill="url(#lbBg)" stroke="#2b3042" stroke-width="4"/>
  <!-- Stylized geometric open-book + neural spark -->
  <path d="M26 42 C42 36, 56 40, 64 50 C72 40, 86 36, 102 42 L102 88 C86 82, 72 86, 64 95 C56 86, 42 82, 26 88 Z" fill="none" stroke="#f8fafc" stroke-width="6.5" stroke-linejoin="round"/>
  <line x1="64" y1="50" x2="64" y2="95" stroke="#f8fafc" stroke-width="5.5" stroke-linecap="round"/>
  <!-- Crimson neural spark above spine -->
  <path d="M64 20 L69 32 L81 36 L69 40 L64 52 L59 40 L47 36 L59 32 Z" fill="url(#lbRed)"/>
  <!-- Minimalist page lines -->
  <line x1="36" y1="57" x2="53" y2="60" stroke="#94a3b8" stroke-width="4" stroke-linecap="round"/>
  <line x1="36" y1="71" x2="53" y2="74" stroke="#94a3b8" stroke-width="4" stroke-linecap="round"/>
  <line x1="92" y1="57" x2="75" y2="60" stroke="#f43f5e" stroke-width="4" stroke-linecap="round"/>
  <line x1="92" y1="71" x2="75" y2="74" stroke="#94a3b8" stroke-width="4" stroke-linecap="round"/>
</svg>
'@
[System.IO.File]::WriteAllText("$root\assets\logo.svg", $svgLogo, $utf8)

$makeIconPy = @'
from pathlib import Path
from PIL import Image, ImageDraw

root = Path.home() / "LectureBrain"
assets = root / "assets"
assets.mkdir(exist_ok=True)

S = 512
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
d = ImageDraw.Draw(img)

# Obsidian rounded tile with subtle metallic border
d.rounded_rectangle([20, 20, S-20, S-20], radius=112, fill=(17, 19, 28, 255), outline=(56, 63, 86, 255), width=14)
# Inner crimson top glow bar
d.rounded_rectangle([140, 28, S-140, 42], radius=7, fill=(225, 29, 72, 230))

# Crisp geometric open-book frame (left & right pages)
left_poly = [(104, 176), (256, 212), (256, 392), (104, 356)]
right_poly = [(408, 176), (256, 212), (256, 392), (408, 356)]
d.polygon(left_poly, fill=(24, 28, 42, 255), outline=(244, 246, 250, 255), width=22)
d.polygon(right_poly, fill=(24, 28, 42, 255), outline=(244, 246, 250, 255), width=22)

# Clean notebook accent lines
d.line([(142, 244), (218, 262)], fill=(148, 163, 184, 255), width=16)
d.line([(142, 298), (218, 316)], fill=(148, 163, 184, 255), width=16)
d.line([(370, 244), (294, 262)], fill=(244, 63, 94, 255), width=16)
d.line([(370, 298), (294, 316)], fill=(148, 163, 184, 255), width=16)

# Crimson AI Brain diamond spark above spine
spark = [(256, 76), (278, 126), (328, 146), (278, 166), (256, 216), (234, 166), (184, 146), (234, 126)]
d.polygon(spark, fill=(225, 29, 72, 255))
d.ellipse([240, 130, 272, 162], fill=(255, 241, 242, 255))

ico_path = assets / "lecturebrain.ico"
img.save(ico_path, format="ICO", sizes=[(256,256), (128,128), (64,64), (48,48), (32,32), (16,16)])
img.resize((256, 256), Image.LANCZOS).save(assets / "logo.png", format="PNG")
print("Brand icon created:", ico_path)
'@
$makeIconPy | & "$root\.venv\Scripts\python.exe" -

# 2. Update Desktop Shortcut with the new professional icon
$desktop = [Environment]::GetFolderPath('Desktop')
$shortcutPath = "$desktop\LectureBrain.lnk"
$s = (New-Object -ComObject WScript.Shell).CreateShortcut($shortcutPath)
$s.TargetPath = "$root\.venv\Scripts\pythonw.exe"
$s.Arguments = "`"$root\desktop_app.pyw`""
$s.WorkingDirectory = $root
$s.IconLocation = "$root\assets\lecturebrain.ico,0"
$s.Save()
Write-Host "Updated Desktop shortcut icon at: $shortcutPath" -ForegroundColor Green

# 3. Clean out old "Generated live by LectureBrain (Notes + AI Brain)" line from memory.py
$memPath = "$root\memory.py"
$memText = [System.IO.File]::ReadAllText($memPath)
$memText = $memText.Replace("> Generated live by LectureBrain (Notes + AI Brain)\n\n", "")
$memText = $memText.Replace("> Generated live by LectureBrain (Notes + AI Brain)", "")
[System.IO.File]::WriteAllText($memPath, $memText, $utf8)

# 4. Update prompts.py (adds [!NOTE] sticky note + WRAPUP_PROMPT + cleaner callout format)
$promptsCode = @'
FENCE = chr(96) * 3

STYLE_INSTRUCTIONS = {
    "smart_concise": """STYLE: SMART CONCISE (Balanced Exam-Ready Visual Notes)
- Understand the concept and rewrite it cleanly in your own clear, student-friendly words (never robotically copy-paste raw slides).
- Include enough depth so a student can write complete, mark-scoring exam answers directly from these notes (keep definitions, laws, formulas, units, values, conditions, and examples taught).
- Mix visual formats naturally so notes feel like a topper's color-coded notebook:
  - 3 to 5 clear, well-developed bullets (bold key exam terms, include concrete examples/values/units).
  - Use a compact Markdown table whenever comparing 2+ items, scales, properties, or cases.
  - Put any core formula, constant, law, or must-memorize rule inside a Key Formula ribbon box:
    > [!KEY] ...
  - Put your 1-2 line intuitive analogy or mental model inside a Thinking Cloud (write the thought directly—do NOT start with "AI Brain:"):
    > [!BRAIN] ...
  - If there is an exam misconception or boundary condition, add a Trap card (write the warning directly—do NOT start with "Exam Trap:"):
    > [!TRAP] ...
  - If there is a handy mnemonic, trick, or side memory tip, put it on a Sticky Note:
    > [!NOTE] ...
- Format header:
### [{timestamp}] {short_topic_title}""",

    "detailed": """STYLE: DETAILED + AI BRAIN
- Capture complete definitions, step-by-step derivations, examples, numerical values, units, and edge conditions in clear {output_language}.
- Use Markdown tables for comparisons and structured sub-bullets for derivations.
- Format:
### [{timestamp}] {short_topic_title}
- Thorough, structured bullets covering all concepts, steps, and examples taught.
> [!KEY] (Core formula, law, or statement—include if applicable)
> [!BRAIN] (1-2 crisp lines explaining the deep intuition or mental model directly)
> [!TRAP] (1 line on common exam mistakes—omit if none applies)""",

    "short_revision": """STYLE: SHORT REVISION CHEAT-SHEET
- Rapid-revision bullets only (3 to 4 tight bullets max).
- Prioritize formulas, laws, units, values, exceptions, and exam keywords. Skip storytelling.
- Format:
### [{timestamp}] {short_topic_title}
- Tight keyword/formula bullets.
> [!KEY] (1-line summary formula or must-memorize value if applicable)""",

    "flip_cards": """STYLE: INTERACTIVE FLIP CARDS (ACTIVE RECALL)
- Convert the new concepts taught in this window into 2 to 3 crisp, exam-focused Question & Answer flashcards.
- Use this EXACT Markdown bullet format so the app renders clickable flip cards:
### [{timestamp}] {short_topic_title}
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
   - ALWAYS write a note if the teacher adds ANY new sub-point, definition, example, numerical value, unit, NCERT table/fact, derivation step, formula, exception, or deeper explanation—even if the main topic heading is the same as an earlier note!
   - Never repeat bullets already written verbatim; focus on the NEW information taught in this window.
2. GROUNDING: Never invent formulas or facts contradicting the teacher or slide. If the slide clarifies messy speech, trust the slide.
3. CLEAN LATEX MATH (VERY IMPORTANT):
   - Write inline math as $10^{{-10}}\\text{{ m}}$ and display math as $$E = mc^2$$.
   - NEVER wrap math expressions in backticks.
   - NEVER escape dollar signs with backslashes (write $x$, NOT \\$x\\$).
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

    visual_block = f"{num_images} slide/board frame(s) attached for your eyes only."
    if slide_ocr_text:
        visual_block += f"\n\n--- EXTRACTED SLIDE / BOARD TEXT ---\n{slide_ocr_text}"

    user_prompt = f"""SUBJECT: {subject or 'General'}
CHAPTER: {chapter or 'Live Lecture'}
TIMESTAMP: {timestamp}

--- ROLLING CHAPTER BRIEF ---
{rolling_brief or 'Start of lecture.'}

--- LAST 2 NOTES ALREADY WRITTEN (avoid repeating identical bullets; DO capture any new sub-points/examples/values) ---
{recent_notes or 'None yet.'}

--- RELEVANT EARLIER NOTES (RAG) ---
{rag_context or 'None yet.'}

--- LAST WINDOW TRANSCRIPT ---
{transcript}

--- VISUAL CONTEXT ---
{visual_block}

Write the structured note block for the new material covered in this window. Output `NO_NEW_INFO` ONLY if the entire window was pure filler/banter or 100% identical repetition with zero new facts, examples, or values."""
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

# 5. Patch worker.py to neatly Title-Case all-lowercase Subject & Chapter names
$wPath = "$root\worker.py"
$wText = [System.IO.File]::ReadAllText($wPath)
$oldSubj = 'subj = (subject or "").strip() or "General"'
$newSubj = 'raw_s = (subject or "").strip(); subj = raw_s.title() if (raw_s and raw_s.islower()) else (raw_s or "General")'
$oldChap = 'chap = (chapter or "").strip() or "Live Lecture"'
$newChap = 'raw_c = (chapter or "").strip(); chap = raw_c.title() if (raw_c and raw_c.islower()) else (raw_c or "Live Lecture")'
$wText = $wText.Replace($oldSubj, $newSubj).Replace($oldChap, $newChap)
[System.IO.File]::WriteAllText($wPath, $wText, $utf8)

# 6. Update app.py (mounts /assets + adds 1-click /api/wrapup endpoint)
$appCode = @'
import json
from pathlib import Path

from fastapi import FastAPI
from fastapi.responses import FileResponse, PlainTextResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel

from prompts import ASK_BRAIN_PROMPT, WRAPUP_PROMPT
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


class StartRequest(BaseModel):
    subject: str = ""
    chapter: str = ""


class AskRequest(BaseModel):
    question: str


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
        "engine": worker.llm.last_engine_used,
        "note_style": config.get("note_style", "smart_concise"),
        "cloud_provider": config.get("cloud_provider", "gemini"),
        "logs": worker.get_logs(),
    }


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


@app.get("/api/notes", response_class=PlainTextResponse)
def get_notes():
    if not worker.memory:
        return (
            "# Welcome to LectureBrain\n\n"
            "1. Type your **Subject** & **Chapter Name** in the top boxes.\n"
            "2. Snap your lecture video to the **left half** (`Win + Left`) and LectureBrain to the **right half** (`Win + Right`).\n"
            "3. Click **Start** to build live visual notes with **Thinking Clouds**, **Formula Ribbons**, **Sticky Notes**, and **Flowcharts**.\n"
            "4. When done, click **Wrap-Up** for a quick revision sheet & top exam questions, then **Export PDF**."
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


@app.post("/api/wrapup")
def generate_wrapup():
    if not worker.memory or worker.memory.total_notes == 0:
        return {"ok": False, "message": "Capture at least 1 note first before generating a Chapter Wrap-Up."}
    try:
        full_md = worker.memory.read_markdown()
        snippet = full_md[-14000:] if len(full_md) > 14000 else full_md
        worker.log("Generating Chapter Revision Sheet + Top 5 Exam Questions...")
        summary = worker.llm.generate(WRAPUP_PROMPT, f"LECTURE NOTES:\n{snippet}")
        if summary:
            addition = "\n\n---\n\n" + summary.strip() + "\n"
            with worker.memory.md_path.open("a", encoding="utf-8") as f:
                f.write(addition)
            obs = getattr(worker.memory, "obsidian_copy_path", None)
            if obs:
                try:
                    obs.write_text(worker.memory.read_markdown(), encoding="utf-8")
                except Exception:
                    pass
            worker.log("Chapter Wrap-Up appended cleanly.")
            return {"ok": True}
        return {"ok": False, "message": "Empty response from AI."}
    except Exception as exc:
        worker.log(f"Wrap-Up error: {exc}")
        return {"ok": False, "message": str(exc)}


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

# 7. ui/index.html (Real Thinking Cloud Shape + Sticky/Ribbon/Trap Shapes + Google Fonts + Colorful Headings & Flowcharts + Paper Mode + Branded PDF Watermark & Corner Signature)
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
      --bg: #0b0d14; --panel: #121520; --surface: #171b29; --border: #262c3f;
      --text: #e6e9f2; --muted: #8f98b2; --strong: #93c5fd;
      --accent: #e11d48; --accent-hover: #be123c; --ok: #22c55e; --err: #ef4444;
      --cloud-bg: linear-gradient(145deg, #1b1838, #141a33); --cloud-border: #7c6df2; --cloud-text: #ede9fe;
      --key-bg: #0d2226; --key-border: #14b8a6; --key-text: #ccfbf1;
      --trap-bg: #291519; --trap-border: #f59e0b; --trap-text: #fef3c7;
      --sticky-bg: #262112; --sticky-border: #eab308; --sticky-text: #fef9c3;
      --table-head: #1c2236; --table-bg: #111521;
    }
    body.paper-mode {
      --bg: #f8fafc; --panel: #ffffff; --surface: #ffffff; --border: #e2e8f0;
      --text: #1e293b; --muted: #64748b; --strong: #1d4ed8;
      --cloud-bg: linear-gradient(145deg, #f5f3ff, #eef2ff); --cloud-border: #7c3aed; --cloud-text: #312e81;
      --key-bg: #f0fdfa; --key-border: #0d9488; --key-text: #134e4a;
      --trap-bg: #fffbeb; --trap-border: #d97706; --trap-text: #78350f;
      --sticky-bg: #fefce8; --sticky-border: #ca8a04; --sticky-text: #422006;
      --table-head: #f1f5f9; --table-bg: #ffffff;
    }

    * { box-sizing: border-box; }
    body {
      margin: 0; font-family: 'Inter', system-ui, -apple-system, sans-serif;
      background: var(--bg); color: var(--text); height: 100vh; display: flex; flex-direction: column; overflow: hidden;
      transition: background 0.2s, color 0.2s;
    }
    header { background: var(--panel); border-bottom: 1px solid var(--border); padding: 9px 14px; display: flex; flex-direction: column; gap: 8px; }
    .top-row { display: flex; align-items: center; justify-content: space-between; gap: 8px; flex-wrap: wrap; }
    .brand { display: flex; align-items: center; gap: 8px; font-family: 'Plus Jakarta Sans', sans-serif; font-weight: 800; letter-spacing: 0.4px; font-size: 15.5px; color: var(--text); }
    .brand img { width: 24px; height: 24px; border-radius: 6px; }
    .brand span { color: var(--accent); }
    .controls { display: flex; gap: 6px; flex-wrap: wrap; align-items: center; }
    input, select {
      background: var(--bg); color: var(--text); border: 1px solid var(--border);
      border-radius: 7px; padding: 6px 10px; font-size: 13px; font-family: inherit;
    }
    button {
      background: var(--surface); color: var(--text); border: 1px solid var(--border);
      border-radius: 7px; padding: 5.5px 10px; font-size: 12px; font-weight: 600; cursor: pointer; font-family: inherit;
    }
    button.primary { background: var(--accent); color: #fff; border-color: var(--accent); }
    button.primary:hover { background: var(--accent-hover); }
    button.accent-soft { border-color: #6366f1; color: #a5b4fc; }
    body.paper-mode button.accent-soft { color: #4338ca; background: #eef2ff; }
    button:hover { opacity: 0.9; }

    .statusbar { background: var(--panel); border-bottom: 1px solid var(--border); padding: 5px 14px; font-size: 11.5px; color: var(--muted); display: flex; justify-content: space-between; align-items: center; gap: 8px; flex-wrap: wrap; }
    .dot { display: inline-block; width: 8px; height: 8px; border-radius: 50%; background: #64748b; margin-right: 6px; }
    .dot.live { background: var(--ok); box-shadow: 0 0 8px var(--ok); }
    .dot.err { background: var(--err); box-shadow: 0 0 8px var(--err); }
    .badge { background: var(--surface); color: var(--muted); border: 1px solid var(--border); border-radius: 5px; padding: 1px 6px; font-size: 10.5px; margin-left: 5px; font-weight: 600; }

    #logDrawer { display: none; background: #07080d; border-bottom: 1px solid var(--border); padding: 8px 14px; max-height: 150px; overflow-y: auto; font-family: 'JetBrains Mono', Consolas, monospace; font-size: 11px; color: #6ee7b7; white-space: pre-wrap; line-height: 1.45; }

    main { flex: 1; overflow-y: auto; padding: 20px 26px 36px; line-height: 1.7; position: relative; }
    main h1 {
      font-family: 'Plus Jakarta Sans', sans-serif; font-size: 23px; font-weight: 800; letter-spacing: -0.3px;
      margin: 4px 0 18px; padding-bottom: 10px; border-bottom: 2px solid var(--border);
      background: linear-gradient(90deg, #f43f5e, #818cf8); -webkit-background-clip: text; -webkit-text-fill-color: transparent;
    }
    body.paper-mode main h1 { background: linear-gradient(90deg, #be123c, #4338ca); -webkit-background-clip: text; -webkit-text-fill-color: transparent; }
    main h2 {
      font-family: 'Plus Jakarta Sans', sans-serif; font-size: 17.5px; font-weight: 800; color: #818cf8;
      margin: 24px 0 10px; display: flex; align-items: center; gap: 8px;
    }
    body.paper-mode main h2 { color: #4338ca; }
    main h3 {
      font-family: 'Plus Jakarta Sans', sans-serif; font-size: 15.5px; font-weight: 700;
      margin: 22px 0 10px; display: flex; align-items: center; gap: 9px; flex-wrap: wrap;
      padding-bottom: 6px; border-bottom: 1px dashed var(--border);
    }
    .ts-pill {
      font-family: 'JetBrains Mono', monospace; font-size: 11px; font-weight: 600;
      padding: 2px 8px; border-radius: 999px; color: #fff; letter-spacing: 0.3px;
    }
    .topic-text { font-weight: 800; letter-spacing: -0.2px; }
    main strong { color: var(--strong); font-weight: 600; }
    main ul, main ol { padding-left: 20px; margin: 8px 0 12px; }
    main li { margin: 5px 0; }
    main li::marker { color: var(--accent); font-weight: 700; }
    main img { max-width: 100%; border-radius: 10px; border: 1px solid var(--border); margin: 10px 0; }
    main hr { border: none; border-top: 1px solid var(--border); margin: 22px 0; }
    main blockquote { border-left: 3px solid var(--border); margin: 10px 0; padding-left: 12px; color: var(--muted); }

    /* 1. True Thinking Cloud (Organic billowy cloud + trailing thought bubbles, NO text header!) */
    .thought-wrap { position: relative; margin: 16px 0 28px 10px; max-width: 96%; }
    .thought-cloud {
      position: relative; background: var(--cloud-bg); color: var(--cloud-text);
      border: 1.8px solid var(--cloud-border);
      border-radius: 34px 40px 36px 28px / 28px 34px 28px 26px;
      padding: 13px 20px 13px 18px; font-size: 13.5px; line-height: 1.58;
      display: flex; align-items: flex-start; gap: 11px;
      box-shadow: 0 6px 20px rgba(124, 58, 237, 0.14);
    }
    .thought-cloud p { margin: 0; }
    .thought-icon { flex-shrink: 0; width: 20px; height: 20px; margin-top: 2px; color: #a78bfa; }
    body.paper-mode .thought-icon { color: #7c3aed; }
    .thought-bubbles { position: relative; height: 18px; margin-left: 22px; }
    .thought-bubbles span {
      position: absolute; display: block; border-radius: 50%;
      background: var(--cloud-bg); border: 1.6px solid var(--cloud-border);
    }
    .thought-bubbles .b1 { width: 13px; height: 13px; top: 2px; left: 8px; }
    .thought-bubbles .b2 { width: 8px; height: 8px; top: 13px; left: -2px; }

    /* 2. Formula / Key Fact Ribbon Card (Clean notched pill-accent shape) */
    .shape-key {
      position: relative; margin: 14px 0; padding: 12px 16px 12px 18px;
      background: var(--key-bg); color: var(--key-text);
      border: 1.5px solid var(--key-border); border-left: 6px solid var(--key-border);
      border-radius: 4px 14px 14px 4px; display: flex; align-items: flex-start; gap: 11px;
      font-size: 13.5px; line-height: 1.58;
    }
    .shape-key p { margin: 0; }
    .shape-key ul { margin: 4px 0 0; padding-left: 18px; }
    .shape-key strong { color: inherit; }
    .shape-icon { flex-shrink: 0; width: 19px; height: 19px; margin-top: 2px; }

    /* 3. Exam Trap Angled Caution Banner */
    .shape-trap {
      position: relative; margin: 14px 0; padding: 11px 16px;
      background: var(--trap-bg); color: var(--trap-text);
      border: 1.5px dashed var(--trap-border); border-left: 5px solid #e11d48;
      border-radius: 10px; display: flex; align-items: flex-start; gap: 11px;
      font-size: 13.2px; line-height: 1.55;
    }
    .shape-trap p { margin: 0; }
    .shape-trap strong { color: inherit; }

    /* 4. Folded-Corner Sticky Note (Mnemonics & Quick Tips) */
    .shape-sticky {
      position: relative; margin: 14px 0; padding: 12px 24px 12px 16px;
      background: var(--sticky-bg); color: var(--sticky-text);
      border: 1.5px solid var(--sticky-border); border-radius: 8px 8px 2px 8px;
      display: flex; align-items: flex-start; gap: 10px; font-size: 13.2px; line-height: 1.55;
    }
    .shape-sticky::after {
      content: ""; position: absolute; right: 0; bottom: 0; width: 18px; height: 18px;
      background: linear-gradient(135deg, var(--sticky-border) 50%, var(--bg) 50%);
      border-top-left-radius: 4px;
    }
    .shape-sticky p { margin: 0; }

    /* Clean Colorful Tables */
    main table { width: 100%; border-collapse: collapse; margin: 14px 0; font-size: 13px; background: var(--table-bg); border-radius: 10px; overflow: hidden; border: 1px solid var(--border); }
    main th, main td { border: 1px solid var(--border); padding: 8px 11px; text-align: left; }
    main th { background: var(--table-head); font-family: 'Plus Jakarta Sans', sans-serif; font-weight: 700; color: var(--text); }

    /* Designer Mermaid Flowchart Cards */
    .mermaid-card {
      background: #ffffff; color: #0f172a; border-radius: 14px; padding: 16px 14px; margin: 16px 0;
      overflow-x: auto; text-align: center; border: 1.5px solid var(--border);
      box-shadow: 0 4px 16px rgba(15, 23, 42, 0.08);
    }
    .mermaid-card svg { max-width: 100%; height: auto; }
    .mermaid-card .node rect, .mermaid-card .node polygon { rx: 10px; ry: 10px; }

    /* Flip Cards */
    .flip-card { list-style: none; background: var(--surface); border: 1px solid var(--border); border-left: 4px solid var(--accent); border-radius: 10px; padding: 12px 15px; margin: 10px 0 10px -18px; cursor: pointer; }
    .flip-q { font-weight: 600; color: var(--text); }
    .flip-hint { font-size: 11px; color: var(--muted); margin-top: 5px; }
    .flip-a { display: none; margin-top: 8px; padding-top: 8px; border-top: 1px dashed var(--border); }
    .flip-card.revealed .flip-a { display: block; }
    .flip-card.revealed .flip-hint { display: none; }

    .screen-signature {
      margin-top: 28px; text-align: right; font-family: 'Plus Jakarta Sans', sans-serif;
      font-size: 11px; font-style: italic; color: var(--muted); opacity: 0.8;
    }

    /* Print-Only Watermark & Bottom-Corner Signature (Hidden on Screen) */
    #printWatermark, #printFooter { display: none; }

    footer { background: var(--panel); border-top: 1px solid var(--border); padding: 9px 14px; display: flex; flex-direction: column; gap: 8px; }
    .ask-row { display: flex; gap: 8px; }
    .ask-row input { flex: 1; }
    #askAnswer { display: none; background: var(--surface); border: 1px solid var(--border); border-radius: 8px; padding: 10px 12px; max-height: 180px; overflow-y: auto; font-size: 13px; }
    .modal-bg { display: none; position: fixed; inset: 0; background: rgba(0,0,0,0.72); align-items: center; justify-content: center; z-index: 50; }
    .modal { background: var(--panel); border: 1px solid var(--border); border-radius: 12px; width: 92%; max-width: 460px; max-height: 92vh; overflow-y: auto; padding: 18px; display: flex; flex-direction: column; gap: 10px; }
    .modal h3 { margin: 0 0 2px; color: var(--text); font-family: 'Plus Jakarta Sans', sans-serif; }
    .section-lbl { font-size: 11px; font-weight: 700; text-transform: uppercase; letter-spacing: 0.6px; color: var(--accent); margin-top: 6px; border-bottom: 1px solid var(--border); padding-bottom: 3px; }
    .field { display: flex; flex-direction: column; gap: 4px; font-size: 12px; color: var(--muted); }
    .hint { font-size: 11px; color: var(--muted); opacity: 0.85; }
    .check-row { display: flex; align-items: center; gap: 8px; font-size: 12.5px; color: var(--text); cursor: pointer; }
    .modal-actions { display: flex; justify-content: flex-end; gap: 8px; margin-top: 8px; }

    /* Branded White-Paper PDF Export */
    @page {
      size: A4;
      margin: 15mm 14mm 17mm 14mm;
      @top-left { content: none; }
      @top-right { content: none; }
      @bottom-left { content: none; }
      @bottom-right { content: none; }
    }
    @media print {
      * { -webkit-print-color-adjust: exact !important; print-color-adjust: exact !important; }
      body {
        background: #ffffff !important; color: #1e293b !important; height: auto !important; overflow: visible !important;
        --bg: #ffffff; --text: #1e293b; --muted: #64748b; --border: #cbd5e1; --strong: #1d4ed8;
        --cloud-bg: linear-gradient(145deg, #f5f3ff, #eef2ff); --cloud-border: #7c3aed; --cloud-text: #2e1065;
        --key-bg: #f0fdfa; --key-border: #0d9488; --key-text: #134e4a;
        --trap-bg: #fffbeb; --trap-border: #d97706; --trap-text: #78350f;
        --sticky-bg: #fefce8; --sticky-border: #ca8a04; --sticky-text: #422006;
        --table-head: #f1f5f9; --table-bg: #ffffff;
      }
      header, .statusbar, #logDrawer, footer, .modal-bg, .screen-signature { display: none !important; }
      main { overflow: visible !important; padding: 0 0 18px 0 !important; max-width: 100% !important; position: relative; z-index: 2; }
      main h1 {
        background: none !important; -webkit-text-fill-color: #0f172a !important; color: #0f172a !important;
        border-bottom: 2.5px solid #e11d48 !important; font-size: 22px !important;
      }
      main h2 { color: #4338ca !important; page-break-after: avoid; }
      main h3 { page-break-after: avoid; border-bottom-color: #cbd5e1 !important; }
      .thought-wrap, .shape-key, .shape-trap, .shape-sticky, .mermaid-card, .flip-card, table { page-break-inside: avoid; }
      .thought-cloud { box-shadow: none !important; }
      .shape-sticky::after { background: linear-gradient(135deg, #ca8a04 50%, #ffffff 50%) !important; }
      .mermaid-card { box-shadow: none !important; border-color: #cbd5e1 !important; }
      .flip-card { background: #f8fafc !important; margin-left: 0 !important; }
      .flip-hint { display: none !important; }
      .flip-a { display: block !important; color: #1e293b !important; }

      /* Light centered brand watermark on every PDF page */
      #printWatermark {
        display: flex !important; position: fixed; inset: 0; align-items: center; justify-content: center;
        flex-direction: column; gap: 10px; pointer-events: none; z-index: 0; opacity: 0.055;
        transform: rotate(-24deg);
      }
      #printWatermark img { width: 170px; height: 170px; }
      #printWatermark span { font-family: 'Plus Jakarta Sans', sans-serif; font-size: 38px; font-weight: 800; letter-spacing: 3px; color: #0f172a; }

      /* Stylish bottom-right corner signature on every PDF page */
      #printFooter {
        display: flex !important; position: fixed; bottom: 0; right: 0; align-items: center; gap: 6px;
        font-family: 'Plus Jakarta Sans', sans-serif; font-size: 10px; font-weight: 600; font-style: italic;
        color: #64748b; z-index: 5; background: rgba(255,255,255,0.85); padding: 2px 4px; border-radius: 4px;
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
        <button onclick="forceTick()" title="Write a note right now">Capture Now</button>
        <button class="accent-soft" id="wrapBtn" onclick="runWrapUp()" title="Append Chapter Revision Sheet + Top 5 Exam Questions">&#10024; Wrap-Up</button>
        <button onclick="togglePaperMode()" id="themeBtn" title="Switch Dark / Paper reading theme">Paper</button>
        <button onclick="toggleLogs()" title="Show live speed &amp; error logs">Log</button>
        <button onclick="exportPdf()" title="Save branded printable PDF">Export PDF</button>
        <button onclick="window.location='/api/download'" title="Save Markdown notes">.md</button>
        <button onclick="openSettings()" title="Settings">&#9881;</button>
      </div>
    </div>
    <div class="controls">
      <input id="subject" placeholder="Subject (e.g. Chemistry)" value="" style="flex:1; min-width:110px" />
      <input id="chapter" placeholder="Chapter Name" value="" style="flex:1.4; min-width:130px" />
      <button class="primary" id="startStopBtn" onclick="toggleStartStop()">Start</button>
      <button id="pauseBtn" onclick="togglePause()" style="display:none">Pause</button>
    </div>
  </header>

  <div class="statusbar">
    <div>
      <span class="dot" id="liveDot"></span><span id="statusText">Ready</span>
      <span class="badge" id="styleBadge">Smart Concise</span>
      <span class="badge" id="cloudBadge">GEMINI</span>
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

      <div class="section-lbl">Notes &amp; Visual Style</div>
      <div class="field">
        <label>Note Style</label>
        <select id="cfgStyle">
          <option value="smart_concise">Smart Concise (Balanced Exam Notes + Thinking Clouds)</option>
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
        <label>Screen Area to Watch (AI reads slides silently)</label>
        <select id="cfgRegion">
          <option value="left_half">Left Half (Split-Screen Recommended)</option>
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
          primaryColor: "#eef2ff",
          primaryTextColor: "#1e1b4b",
          primaryBorderColor: "#4f46e5",
          lineColor: "#6366f1",
          secondaryColor: "#f0fdfa",
          tertiaryColor: "#fff1f2",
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
    const HEADING_PALETTE = [
      { pill: "#4f46e5", titleDark: "#a5b4fc", titleLight: "#3730a3" },
      { pill: "#0d9488", titleDark: "#5eead4", titleLight: "#0f766e" },
      { pill: "#e11d48", titleDark: "#fda4af", titleLight: "#be123c" },
      { pill: "#d97706", titleDark: "#fcd34d", titleLight: "#b45309" },
    ];

    const ICON_SPARK = `<svg class="thought-icon" viewBox="0 0 24 24" fill="currentColor"><path d="M12 2l2.4 6.6L21 11l-6.6 2.4L12 20l-2.4-6.6L3 11l6.6-2.4L12 2z"/></svg>`;
    const ICON_KEY = `<svg class="shape-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z"/></svg>`;
    const ICON_TRAP = `<svg class="shape-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M10.29 3.86L1.82 18a2 2 0 0 0 1.71 3h16.94a2 2 0 0 0 1.71-3L13.71 3.86a2 2 0 0 0-3.42 0z"/><line x1="12" y1="9" x2="12" y2="13"/><line x1="12" y1="17" x2="12.01" y2="17"/></svg>`;
    const ICON_PIN = `<svg class="shape-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 20h9"/><path d="M16.5 3.5a2.121 2.121 0 1 1 3 3L7 19l-4 1 1-4L16.5 3.5z"/></svg>`;

    let lastMarkdown = "";
    let isRunning = false;
    let isPaused = false;
    let failCount = 0;
    let mermaidCounter = 0;
    let draftKeys = {};
    let draftModels = {};

    function togglePaperMode() {
      const isPaper = document.body.classList.toggle("paper-mode");
      document.getElementById("themeBtn").textContent = isPaper ? "Dark" : "Paper";
      recolorHeadings();
    }

    function sanitizeAndProtectMath(md) {
      let clean = md
        .replace(/^>\s*Generated live by LectureBrain.*$/gim, "")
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
            `<div class="thought-cloud">${ICON_SPARK}<div>${stripLabel(html)}</div></div>` +
            `<div class="thought-bubbles"><span class="b1"></span><span class="b2"></span></div>`;
          bq.replaceWith(wrap);
        } else if (/\[!(KEY|FORMULA)\]/i.test(html)) {
          const box = document.createElement("div");
          box.className = "shape-key";
          box.innerHTML = `${ICON_KEY}<div>${stripLabel(html)}</div>`;
          bq.replaceWith(box);
        } else if (/\[!TRAP\]/i.test(html)) {
          const box = document.createElement("div");
          box.className = "shape-trap";
          box.innerHTML = `${ICON_TRAP}<div>${stripLabel(html)}</div>`;
          bq.replaceWith(box);
        } else if (/\[!(NOTE|TIP)\]/i.test(html)) {
          const box = document.createElement("div");
          box.className = "shape-sticky";
          box.innerHTML = `${ICON_PIN}<div>${stripLabel(html)}</div>`;
          bq.replaceWith(box);
        }
      });
    }

    function upgradeHeadings(el) {
      let idx = 0;
      const isPaper = document.body.classList.contains("paper-mode");
      el.querySelectorAll("h3").forEach((h3) => {
        const txt = h3.textContent.trim();
        const m = txt.match(/^\[(\d{2}:\d{2}:\d{2})\]\s*(.+)$/);
        const pal = HEADING_PALETTE[idx % HEADING_PALETTE.length];
        idx++;
        if (m) {
          h3.dataset.pal = String((idx - 1) % HEADING_PALETTE.length);
          h3.innerHTML =
            `<span class="ts-pill" style="background:${pal.pill}">${m[1]}</span>` +
            `<span class="topic-text" style="color:${isPaper ? pal.titleLight : pal.titleDark}">${m[2]}</span>`;
        }
      });
    }

    function recolorHeadings() {
      const isPaper = document.body.classList.contains("paper-mode");
      document.querySelectorAll("#notesContainer h3[data-pal]").forEach((h3) => {
        const pal = HEADING_PALETTE[Number(h3.dataset.pal) || 0];
        const t = h3.querySelector(".topic-text");
        if (t) t.style.color = isPaper ? pal.titleLight : pal.titleDark;
      });
    }

    async function renderMd(el, md, addSignature = false) {
      const { clean, mathStore } = sanitizeAndProtectMath(md);
      const parsed = window.marked ? marked.parse(clean) : clean.replace(/\n/g, "<br>");
      el.innerHTML = restoreMath(parsed, mathStore);

      upgradeShapes(el);
      upgradeHeadings(el);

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

    function exportPdf() {
      const subj = (document.getElementById("subject").value || "").trim();
      const chap = (document.getElementById("chapter").value || "").trim();
      const oldTitle = document.title;
      const niceTitle = [subj, chap].filter(Boolean).join(" - ") || "Lecture Notes";
      document.title = niceTitle;
      window.print();
      setTimeout(() => { document.title = oldTitle; }, 1000);
    }

    async function runWrapUp() {
      const btn = document.getElementById("wrapBtn");
      const old = btn.innerHTML;
      btn.disabled = true;
      btn.textContent = "Writing Wrap-Up...";
      try {
        const res = await api("/api/wrapup");
        if (!res.ok && res.message) alert(res.message);
        await poll();
      } finally {
        btn.disabled = false;
        btn.innerHTML = old;
      }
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

    function onCloudProviderChange() {
      const p = document.getElementById("cfgCloudProvider").value;
      document.getElementById("cfgKeyLabel").textContent = `${p.toUpperCase()} API Key`;
      document.getElementById("cfgActiveKey").value = draftKeys[p] || "";
      document.getElementById("cfgActiveModel").value = draftModels[p] || "";
      document.getElementById("cfgKeyHint").textContent = PROVIDER_HINTS[p] || "";
    }

    function syncActiveKey() {
      const p = document.getElementById("cfgCloudProvider").value;
      draftKeys[p] = document.getElementById("cfgActiveKey").value;
    }

    function syncActiveModel() {
      const p = document.getElementById("cfgCloudProvider").value;
      draftModels[p] = document.getElementById("cfgActiveModel").value;
    }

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
      const res = await api("/api/ask", { question: q });
      await renderMd(box, res.answer || "No answer.", false);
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
        document.getElementById("cloudBadge").textContent = (st.cloud_provider || "gemini").toUpperCase();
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
          await renderMd(el, md, st.total_notes > 0);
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

# 8. Self-test & Launch
& "$root\.venv\Scripts\python.exe" -c "import sys; sys.path.insert(0, r'$root'); import app; print('TWEAK 4 INSTALLED SUCCESSFULLY!')"
if ($LASTEXITCODE -eq 0) {
    Start-Process -FilePath "$root\.venv\Scripts\pythonw.exe" -ArgumentList "`"$root\desktop_app.pyw`"" -WorkingDirectory $root
}