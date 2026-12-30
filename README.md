<div align="center">

<img src="https://lecturebrain.pages.dev/logo-192.png" alt="LectureBrain Logo" width="92" height="92" />

# LectureBrain

**Local-First AI Study Studio for Windows (`v1.5.3`) & Android (`v1.5.4`)**
Convert live lectures, coaching classes, PDFs, and textbook photos into clean, exam-ready **Ink** notes with **Smart Diagram Studio**, **Scoped Ask Cortex**, and **PC-to-Phone Cloud Sync**.

[![Website](https://img.shields.io/badge/Website-lecturebrain.pages.dev-790B13?style=for-the-badge)](https://lecturebrain.pages.dev)
[![Windows](https://img.shields.io/badge/Windows-v1.5.3-2563eb?style=for-the-badge)](https://github.com/bishop48484/lecturebrain/releases/download/v1.5.3/LectureBrain_Setup.exe)
[![Android](https://img.shields.io/badge/Android-v1.5.4-059669?style=for-the-badge)](https://lecturebrain.pages.dev/LectureBrain.apk)
[![Issues](https://img.shields.io/github/issues/bishop48484/lecturebrain?style=for-the-badge&color=0f172a)](https://github.com/bishop48484/lecturebrain/issues)

</div>

<p align="center">
  <img src="_github_repo_files/social-preview.png" alt="LectureBrain Preview" width="880" />
</p>

---

## Download Latest Builds

| Platform | Version | File | SHA-256 |
| :--- | :---: | :--- | :--- |
| **Windows 10 / 11 (64-bit)** | `v1.5.3` | [LectureBrain_Setup.exe](https://github.com/bishop48484/lecturebrain/releases/download/v1.5.3/LectureBrain_Setup.exe) (95.0 MB) | `9c9a6a2f10e4710c5c5244576d8c1d7c17c87a3b17fd25c96d46a55cf1e859be` |
| **Android 8.0+** | `v1.5.4` | [LectureBrain.apk](https://lecturebrain.pages.dev/LectureBrain.apk) (4.39 MB) | `7cc810c0e8097878ecb659dc58b560f9977915997d36c19bc7c21f5124076ea5` |

Both apps verify updates via SHA-256 and update silently inside the app without browser detours.

---

## Highlights

| Feature | Windows PC (`v1.5.3`) | Android (`v1.5.4`) |
| :--- | :--- | :--- |
| **Ad-Free & Zero-Repetition Capture** | Live slide + Hinglish audio capture | Foreground service slide + Hinglish audio |
| **Coaching App Lecture Fusion** | Tools -> Import Class PDF -> Fuse | Home -> Chapter Save Mode -> Fuse Teacher PDF |
| **Smart Diagram Studio** | Neural Nets, Pipelines, Cycles, Atlas, Vector + Upload | Neural Nets, Pipelines, Cycles, Atlas, Vector + Gallery/Camera |
| **Scoped Ask Cortex AI** | Bottom bar + `Ctrl+V` screenshot + save any reply | Floating draggable avatar + camera + save any reply |
| **Reader & Zoom** | Fit-to-screen wide reader (`96vw`), `500%` + `Ctrl+/-/0` | Free 2D focal pinch-to-zoom (`300%`) + double-tap reset |
| **Batch Scan** | PDF & image import | Multi-photo Gallery batch (up to 100 photos) |
| **Privacy & Support** | Isolated accounts, Delete, Help & Support | Isolated accounts, Delete Account modal, Legal links on login, Help & Support |

---

## Sample Verified Diagrams

| VSEPR Geometries | Daniell Cell | Convex Lens Optics | Series DC Circuit |
| :---: | :---: | :---: | :---: |
| <img src="https://lecturebrain.pages.dev/assets/diagrams/chem_vsepr_geometries.svg" width="210" alt="VSEPR Geometries" /> | <img src="https://lecturebrain.pages.dev/assets/diagrams/chem_daniell_cell.svg" width="210" alt="Daniell Cell" /> | <img src="https://lecturebrain.pages.dev/assets/diagrams/convex_lens_between_f_2f.svg" width="210" alt="Convex Lens Optics" /> | <img src="https://lecturebrain.pages.dev/assets/diagrams/circuit_series_dc.svg" width="210" alt="Series DC Circuit" /> |

---

## Run from Source (Windows Dev)

```powershell
git clone https://github.com/bishop48484/lecturebrain.git
cd lecturebrain
python -m venv .venv
.\.venv\Scripts\activate
pip install -r requirements.txt
pythonw desktop_app.pyw
```

---

## Support, Docs & Read-Only AI Access

- **Full Version History (Gap-Free):** [`CHANGELOG.md`](CHANGELOG.md)
- **System Architecture:** [`ARCHITECTURE.md`](ARCHITECTURE.md)
- **Bug Reports & Features:** [Open a GitHub Issue](https://github.com/bishop48484/lecturebrain/issues/new/choose) (pre-filled forms in Profile -> Help & Support)
- **Email Support:** `lecturebrain.support@gmail.com`
- **Read-Only AI Codebase Index:** [`llms.txt`](llms.txt) (live at `https://lecturebrain.pages.dev/llms.txt`)
- **Legal:** [Privacy Policy](https://lecturebrain.pages.dev/privacy.html) | [Terms of Service](https://lecturebrain.pages.dev/terms.html)
