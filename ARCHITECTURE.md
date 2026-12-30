# LectureBrain Architecture

LectureBrain is a local-first cross-platform study studio built with **Python FastAPI + PyWebView** on Windows (`v1.5.3`) and **Capacitor + Vanilla JS + Native Java** on Android (`v1.5.4`), sharing **Supabase** cloud sync and **GitHub Releases + Cloudflare Pages** distribution.

## 1. Windows Desktop (`v1.5.3`)
- `desktop_app.pyw` - PyWebView native window launcher and local FastAPI lifecycle manager.
- `app.py` - Core FastAPI server, session storage, capture endpoints, and update checks.
- `pc_addons.py` - Addon router (`/api/addons/*`) for Scoped Ask Cortex, Diagram Studio, Coaching App Lecture Fusion, Formula Vault, Mistake Radar, Cloud Sync, Permanent Delete tombstones, Per-Account Isolation, and safe external link opening (`/api/addons/open-external`).
- `diagram_studio.py` - Deterministic SVG compilers (Neural Network, ML/Transformer Pipeline, Circular Cycle), Wikimedia Commons Textbook Atlas resolver, and SVG overlap auditor.
- `llm_client.py` & `prompts.py` - Multi-provider AI client (Gemini primary + Groq/OpenAI-compatible failover) with exponential backoff + jitter retries and platform-scoped prompts.
- `updater.py` - Zero-browser Windows silent auto-updater with SHA-256 verification and detached `cmd.exe` Inno Setup handoff (`%LOCALAPPDATA%\LectureBrain\apply_update.cmd`).
- `ui/index.html`, `ui/addons.js`, `ui/addons.css` - Wide Ink reader (`96vw`), 500% zoom + `Ctrl +/-/0`, multi-reply Cortex drawer, 8-step tour, and Help & Support modal.
- `build_release.py` - PyInstaller `--onedir` + Inno Setup 6 (`ISCC.exe`) release builder.

## 2. Android Mobile (`v1.5.4`)
- `android-app/www/index.html`, `app.js`, `styles.css` - Capacitor mobile shell, IndexedDB chapter store, Supabase cloud sync, per-account key & wizard isolation, Delete Account & Data modal, Privacy/Terms legal links on login, multi-photo batch scan (up to 100 images), and in-app APK updater.
- `android-app/www/android_addons.js`, `android_addons.css` - Mobile Parity Studio (Diagram Studio, Gallery/Camera upload, Free 2D focal pinch-to-zoom up to 300%, draggable floating Ask Cortex avatar, Home Lecture Fusion, 8-step animated tour, and Help & Support modal).
- `android-app/android/app/src/main/java/dev/lecturebrain/app/LectureCaptureService.java` - Native foreground service for live slide/audio capture.

## 3. Distribution, Website & Community
- `website/index.html` - Deep Crimson Burgundy (`#790B13`) & Warm Ivory Cream (`#FFF0DC`) interactive landing page hosted on Cloudflare Pages (`https://lecturebrain.pages.dev`).
- `website/version.json` & `website/android_version.json` - Live SHA-256 update manifests.
- `website/privacy.html` & `website/terms.html` - Legal policies linked from website footer and Android login screen.
- `.github/ISSUE_TEMPLATE/` - Pre-filled Bug Report & Feature Request forms linked from Profile -> Help & Support.
