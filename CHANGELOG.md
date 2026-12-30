# Changelog

All notable releases of **LectureBrain** (Windows & Android).

## [v1.5.1] - 2026-12-30
- **Windows Silent Auto-Updater Fixed:** Replaced hidden PowerShell handoff with a clean `cmd.exe` runner (`%LOCALAPPDATA%\LectureBrain\apply_update.cmd`) that strips PyInstaller `_MEI` environment variables, closes locked processes, runs Inno Setup silently, and relaunches LectureBrain automatically.
- **Android Per-Account Wizard & Key Isolation:** Signing out and switching to a fresh account isolates API keys and triggers the full 3-step Setup Wizard before the animated tutorial.
- **Android Delete Account & Data:** Added an in-app confirmation modal in Profile to permanently erase cloud notes, local IndexedDB chapters, mistakes, and profile data.

## [v1.5.0] - 2026-12-30
- **Smart Diagram Studio & Own Image Upload:** Added Neural Network Architect, ML/Transformer Pipeline Engine, Circular Cycle Engine, Verified Textbook Atlas, crisp Arial-700 Vector SVG, and custom image upload (PC + Android).
- **Smart Ad & Repetition Filter:** Automatically skips ads, sponsor reads, coaching promos, and repeated explanations across slides, audio, and PDFs.
- **Coaching App Lecture Fusion & Resume Chapter:** Merge multi-part lectures and fuse teacher board PDFs with live Hinglish voice notes without duplicate titles or theory.
- **Scoped Ask Cortex + Multi-Reply Save + KaTeX Fix:** Save any reply across long chats, platform-specific Windows/Android guidance, off-topic guardrail, and transparent `.katex svg` rendering in Dark & Light modes.
- **Android Touch & Batch Upgrades:** Draggable floating Ask Cortex avatar on Notes, Free 2D focal pinch-to-zoom (up to 300%), and multi-photo Gallery batch scan.
- **PC Reader & Onboarding:** Fit-to-screen wide reader (`96vw`), 500% zoom with `Ctrl+`/`Ctrl-`/`Ctrl+0`, permanent delete tombstones, and 8-step animated pointing tutorial.

## [v1.4.0] - 2026-12-29
- **Signed Android Release & PC ↔ Phone Cloud Sync:** Unified Supabase cloud sync across Windows and Android with Google, GitHub, and Email authentication.
- **Study Suite Expansion:** Added Formula Vault, Import Class PDF, Ask Cortex with `Ctrl+V` screenshot / camera doubt solver, Walk Mode audio recap, Mistake Notebook + 1-3-7-21 Revision Radar, and Custom Study Timer.

## [v1.3.0] - 2026-12-28
- **Android Companion Architecture:** Introduced Capacitor Android app with native foreground live capture service (`LectureCaptureService.java`), Hinglish audio capture, and in-app APK updater.

## [v1.2.0] - 2026-12-27
- **Ink Reader & Visual Editor:** Added Ink paper mode, text highlighting, visual inline editing, A4 PDF export engine (`pdf_engine.py`), and Quiz/Flashcards.

## [v1.1.0] - 2026-12-26
- **Multi-Provider AI & Region Cropper:** Added interactive screen region cropper (`region_picker.py`), Gemini/Groq failover, and background slide deduplication.

## [v1.0.0] - 2026-12-25
- **Initial Windows Desktop Release:** Local-first FastAPI + PyWebView desktop study studio with live lecture transcription and structured Markdown notes.
