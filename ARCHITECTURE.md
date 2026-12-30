# LectureBrain Architecture

LectureBrain is a local-first cross-platform study studio built with a **Python FastAPI + PyWebView** desktop app for Windows and a **Capacitor + Vanilla JS + Native Java** app for Android, sharing a **Supabase** cloud sync layer and **GitHub Releases + Cloudflare Pages** distribution.

## 1. Windows Desktop Architecture
- `desktop_app.pyw`: PyWebView native window launcher and local FastAPI lifecycle manager.
- `app.py`: Core FastAPI server, session storage, capture endpoints, and update checks.
- `pc_addons.py`: Modular addon router (`/api/addons/*`) for Scoped Ask Cortex, Diagram Studio, Coaching App Lecture Fusion, Formula Vault, Mistake Radar, Cloud Sync, Permanent Delete tombstones, and Per-Account Isolation.
- `diagram_studio.py`: Deterministic SVG compilers (Neural Network Architect, ML/Transformer Pipeline, Circular Cycle), Wikimedia Commons Textbook Atlas resolver, and SVG overlap/typography auditor.
- `llm_client.py` & `prompts.py`: Multi-provider AI client (Gemini primary + Groq/OpenAI-compatible failover) with exponential backoff + jitter retries and platform-scoped prompts.
- `updater.py`: Zero-browser Windows silent auto-updater using SHA-256 verification and a detached `cmd.exe` Inno Setup handoff (`%LOCALAPPDATA%\LectureBrain\apply_update.cmd`).
- `ui/index.html`, `ui/addons.js`, `ui/addons.css`: Desktop frontend (wide Ink reader, 500% zoom, `Ctrl +/-/0` shortcuts, multi-reply Cortex drawer, 8-step animated tutorial).
- `build_release.py`: PyInstaller `--onedir` + Inno Setup 6 (`ISCC.exe`) release builder.

## 2. Android Mobile Architecture
- `android-app/www/index.html`, `app.js`, `styles.css`: Core Capacitor mobile UI, IndexedDB chapter store, Supabase cloud sync, multi-photo batch scan, and in-app APK updater.
- `android-app/www/android_addons.js`, `android_addons.css`: Mobile Parity Studio (Diagram Studio, Gallery/Camera image upload, Free 2D focal pinch-to-zoom up to 300%, draggable floating Ask Cortex avatar, zero-jitter Home Lecture Fusion, and 8-step animated tutorial).
- `android-app/android/app/src/main/java/dev/lecturebrain/app/LectureCaptureService.java`: Native Android foreground service for live slide/audio capture.

## 3. Distribution & Website
- `website/index.html`: Public landing page hosted on Cloudflare Pages (`https://lecturebrain.pages.dev`).
- `website/version.json` & `website/android_version.json`: Live update manifests with SHA-256 checksums.
