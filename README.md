# LectureBrain v1.2.0

**AI-powered desktop study companion and live lecture note-taker for Windows.**
Capture live lectures, generate structured **Ink** notes with diagrams and formulas across multiple detail lengths, compress chapters into high-yield sheets, export native A4 vector PDFs, and receive silent in-app background updates using Cloud AI (Gemini / Groq) or offline Local AI (Ollama).

[![Download v1.2.0](https://img.shields.io/badge/Download-v1.2.0_Windows_Setup-e11d48?style=for-the-badge)](https://github.com/bishop48484/lecturebrain/releases/tag/v1.2.0) [![Browse Source Code](https://img.shields.io/badge/Browse-Source_Code-1e293b?style=for-the-badge&logo=github)](https://github.com/bishop48484/lecturebrain/tree/main) [![Website](https://img.shields.io/badge/Website-lecturebrain.pages.dev-2563eb?style=for-the-badge)](https://lecturebrain.pages.dev)

---

## Release Highlights (v1.2.0)

- **Silent In-App Auto-Updater (`updater.py`)** - Checks for new releases automatically, downloads in the background with a progress bar, verifies SHA-256 integrity, installs silently per-user, and restarts LectureBrain automatically.
- **Ink-Only Note Format + Dark / Light Reading Toggle** - Notes consistently generate and export in clean **Ink** format across every length preset (High-Yield Brief, Balanced Notes, Comprehensive, Quick Review, Flashcards), while a single **Dark / Light** switcher adapts only the reading surface.
- **Native A4 Vector PDF Engine (`pdf_engine.py`)** - Zero-browser ReportLab A4 PDF export in **Ink** style with Compact/Standard density, math symbols, pastel tables, and vector SVG diagrams.
- **Flagship Matte-Black & Crimson UI (`ui/index.html`)** - Decluttered toolbar with **Tools**, simplified **Export** modal, live **Engine Status Pill**, **Spotlight**, **Compress Chapter**, and **Restore Original**.
- **Offline Engine (Local AI)** - Native Ollama integration (`qwen2.5:3b`, `qwen3.5:2b`, `gemma3:4b`) with Cloud / Hybrid / Offline modes.
- **60-Second Interactive Setup & API Guide** - Built-in animated walkthrough on the Login screen, 3-step Setup Wizard, and Tools menu.

---

## Browse Source Code

| File / Folder | Purpose |
| :--- | :--- |
| [`app.py`](app.py) | FastAPI backend, live capture routes, RAG search, Compress, Undo & updater APIs |
| [`updater.py`](updater.py) | Silent background Windows auto-updater with SHA-256 verification |
| [`pdf_engine.py`](pdf_engine.py) | Native zero-browser A4 vector PDF renderer (Ink style) |
| [`prompts.py`](prompts.py) | High-Yield Brief, Balanced Notes, and Compress prompt templates |
| [`diagrams.py`](diagrams.py) | Offline SVG diagram engine and figure matching |
| [`ui/index.html`](ui/index.html) | Desktop UI, Dark/Light Ink reader, Export modal, updater modal & 60s Guide |
| [`desktop_app.pyw`](desktop_app.pyw) | Windows desktop launcher and isolated app window wrapper |
| [`build_release.py`](build_release.py) | PyInstaller + Inno Setup release compiler |
| [`audit_test.py`](audit_test.py) | 9-point pre-flight syntax, security, auth, and RAG audit suite |
| [`website/`](website/) | Landing page and `version.json` update manifest |

---

## Installer Verification (v1.2.0)

- **File:** `LectureBrain_Setup.exe` (`94.39 MB`)
- **SHA-256:** `801a9a23db7913dfb019a2a723958608c5506c0fa32dd4ec2c30d33811979775`

---

## Run From Source

```bash
python -m venv .venv
.venv\Scripts\activate
pip install -r requirements.txt
python desktop_app.pyw
```
