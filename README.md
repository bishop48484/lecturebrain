# LectureBrain v1.1.0

**AI-powered desktop study companion and live lecture note-taker for Windows.**
Capture live lectures, build structured exam-ready notes with diagrams and formulas, compress chapters into high-yield sheets, and export native A4 PDFs (**Light** & **Ink** styles) using Cloud AI (Gemini / Groq) or 100% offline Local AI (Ollama).

[![Download v1.1.0](https://img.shields.io/badge/Download-v1.1.0_Windows_Setup-e11d48?style=for-the-badge)](https://github.com/bishop48484/lecturebrain/releases/tag/v1.1.0) [![Browse Source Code](https://img.shields.io/badge/Browse-Source_Code-1e293b?style=for-the-badge&logo=github)](https://github.com/bishop48484/lecturebrain/tree/main) [![Website](https://img.shields.io/badge/Website-lecturebrain.pages.dev-2563eb?style=for-the-badge)](https://lecturebrain.pages.dev)

---

## Release Highlights (v1.1.0)

- **Native A4 Vector PDF Engine (`pdf_engine.py`)** - Zero-browser ReportLab PDF export in **Light** and **Ink** notebook styles with Compact/Standard density, formulas, comparison tables, and vector SVG diagrams.
- **Flagship Matte-Black & Crimson UI (`ui/index.html`)** - Clean toolbar with **Tools**, **Unified Export**, **Engine Status Pill**, **Spotlight**, and **Dark / Light / Ink** themes.
- **High-Yield Brief & Chapter Compress (`prompts.py`, `app.py`)** - Anti-bloat exam note style plus 1-click **Compress Chapter** and **Restore Original** undo backup.
- **Offline Engine (Local AI)** - Native Ollama integration (`qwen2.5:3b`, `qwen3.5:2b`, `gemma3:4b`) with Cloud / Hybrid / Offline modes.
- **60-Second Interactive Setup & API Guide** - Built-in animated walkthrough on the Login screen, 3-step Setup Wizard, and Tools menu.

---

## Browse Source Code

| File / Folder | Purpose |
| :--- | :--- |
| [`app.py`](app.py) | FastAPI backend, live capture routes, RAG search, Compress & Undo APIs |
| [`pdf_engine.py`](pdf_engine.py) | Native zero-browser A4 vector PDF renderer (Light & Ink styles) |
| [`prompts.py`](prompts.py) | High-Yield Brief, Balanced Notes, and Compress prompt templates |
| [`diagrams.py`](diagrams.py) | Offline SVG diagram engine and figure matching |
| [`ui/index.html`](ui/index.html) | Desktop UI, themes, Unified Export modal, and 60s Setup Guide |
| [`desktop_app.pyw`](desktop_app.pyw) | Windows desktop launcher and isolated app window wrapper |
| [`build_release.py`](build_release.py) | PyInstaller + Inno Setup release compiler |
| [`audit_test.py`](audit_test.py) | 9-point pre-flight syntax, security, auth, and RAG audit suite |
| [`website/`](website/) | Landing page and `version.json` update manifest |

---

## Installer Verification (v1.1.0)

- **File:** `LectureBrain_Setup.exe` (`94.37 MB`)
- **SHA-256:** `a93a7ba172accbfd96a4832b04022fc099e830a4643b7e443bc50798633c8a0a`

---

## Run From Source

```bash
python -m venv .venv
.venv\Scripts\activate
pip install -r requirements.txt
python desktop_app.pyw
```
