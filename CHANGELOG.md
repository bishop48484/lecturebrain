# Changelog

Complete sequential version history for **LectureBrain** (Windows & Android), listed in order with no gaps.

## [v1.5.4-android] - 2026-12-30
- **Mobile Login Legal Links:** Added clickable **Privacy Policy** and **Terms of Service** consent links directly inside the Android sign-in / sign-up screen (`#authOverlay`), opening cleanly in the external browser.
- **Deep Crimson Burgundy Website Overhaul:** Redesigned `lecturebrain.pages.dev` using Deep Crimson Burgundy (`#790B13`) and minimal Warm Ivory Cream (`#FFF0DC`) accents, live Ivory toggle, lecture-to-notes simulator, real SVG Diagram Studio explorer with zoom lightbox, Ask Cortex sandbox, Windows/Android switcher, Support/Docs/Read-Only AI Access section, and live manifest sync.

## [v1.5.3] - 2026-12-30
- **Help & Support Center (Windows & Android):** Added compact **Help & Support** button at the bottom of Profile with platform-specific FAQs, **Ask Cortex (App Guide)**, **Replay Tour**, **Report a Bug** & **Request a Feature** links, **Email Support** (`lecturebrain.support@gmail.com` + Copy), Website/Changelog links, and privacy-safe **Copy System Info**.
- **Professional GitHub Issue Templates:** Added YAML issue forms under `.github/ISSUE_TEMPLATE/` (`bug_report.yml`, `feature_request.yml`, `config.yml`).
- **Synchronized Release:** Aligned Windows PC and Android at `v1.5.3`.

## [v1.5.2-android] - 2026-12-30
- **Android Delete Account Modal Fixed:** Replaced native `window.prompt()` (auto-cancelled by Android WebView) with an in-app confirmation modal (`Type DELETE`).
- **Website Footer Cleanup:** Removed the Reset Password link from the footer of `lecturebrain.pages.dev` (email recovery page remains active for reset emails).

## [v1.5.1] - 2026-12-30
- **Windows Silent Auto-Updater Fixed:** Replaced hidden PowerShell handoff with a detached `cmd.exe` runner (`%LOCALAPPDATA%\LectureBrain\apply_update.cmd`) that strips PyInstaller `_MEI` env vars, closes locked processes (`CloseApplications=force`), runs Inno Setup silently, and relaunches automatically.
- **Android Per-Account Wizard & Key Isolation:** Signing out and switching to a fresh account isolates API keys and triggers the full 3-step Setup Wizard before the animated tutorial.
- **Android Delete Account & Data:** Added account deletion control in Profile to erase cloud notes, local IndexedDB chapters, mistakes, and profile data.

## [v1.5.0] - 2026-12-30
- **Smart Diagram Studio & Own Image Upload:** Neural Network Architect, ML/Transformer Pipeline Engine, Circular Cycle Engine, Verified Textbook Atlas (Wikimedia Commons), crisp Vector SVG, and custom image upload (PC + Android).
- **Smart Ad & Repetition Filter:** Skips ads, sponsor reads, coaching promos, and repeated explanations across slides, audio, and PDFs.
- **Coaching App Lecture Fusion & Resume Chapter:** Merge multi-part lectures and fuse teacher board PDFs with live Hinglish voice notes cleanly.
- **Scoped Ask Cortex + Multi-Reply Save + KaTeX SVG Fix:** Save any reply across long chats, platform-specific Windows/Android guidance, polite off-topic guardrail, and transparent `.katex svg` rendering in Dark & Light modes.
- **Android Touch & Batch Upgrades:** Draggable floating Ask Cortex avatar on Notes, Free 2D focal pinch-to-zoom (up to 300%), and multi-photo Gallery batch scan (up to 100 images silently guarded).
- **PC Reader & Onboarding:** Fit-to-screen wide reader (`96vw`), 500% zoom with `Ctrl+`/`Ctrl-`/`Ctrl+0`, permanent delete tombstones, and 8-step animated tutorial.

## [v1.4.0] - 2026-12-29
- **Signed Android Release & PC-to-Phone Cloud Sync:** Unified Supabase cloud sync across Windows and Android with Google, GitHub, and Email authentication.
- **Study Suite Expansion:** Added Formula Vault, Import Class PDF, Ask Cortex with `Ctrl+V` screenshot / camera solver, Walk Mode audio recap, Mistake Notebook + 1-3-7-21 Revision Radar, and Custom Study Timer.

## [v1.3.0] - 2026-12-29 (Internal Bridge Milestone - Shipped Inside v1.4.0)
- **Android Companion Architecture:** Built the Capacitor Android app shell, native foreground live capture service (`LectureCaptureService.java`), Hinglish audio pipeline, and initial in-app APK updater before shipping in `v1.4.0`.

## [v1.2.0] - 2026-12-29
- **Ink Reader & Visual Editor:** Added Ink paper reading mode, text highlighting, visual inline editing, A4 PDF export engine (`pdf_engine.py`), and Quiz/Flashcards.

## [v1.1.0] - 2026-12-29
- **Multi-Provider AI & Region Cropper:** Added interactive screen region cropper (`region_picker.py`), Gemini/Groq failover, and background slide deduplication.

## [v1.0.1] - 2026-12-28
- **Quick Create & Stability Patch:** Added Quick Create blank note session endpoint (`/api/sessions/create`), packaging refinements, and early Windows updater checks.

## [v1.0.0] - 2026-12-28
- **Initial Windows Desktop Release:** Local-first FastAPI + PyWebView desktop study studio with live lecture capture, transcription, and structured Markdown notes.
