"""LectureBrain v1.0.1 Production Windows Installer & Uninstaller Builder."""
from __future__ import annotations
import hashlib, json, os, pathlib, shutil, subprocess

APP_VERSION = "1.5.3"
ROOT = pathlib.Path(__file__).resolve().parent
PY_EXE = ROOT / ".venv" / "Scripts" / "python.exe"
STAGING, DIST_DIR, RELEASE_DIR = ROOT / "build_staging", ROOT / "dist", ROOT / "release"
COLLECT_ALL = ["faster_whisper","ctranslate2","onnxruntime","tokenizers","av","pyaudiowpatch","certifi","huggingface_hub","webview","pythonnet","clr_loader","reportlab","sentry_sdk"]

ISS_TEMPLATE = r"""[Setup]
AppId={{8D6B4F30-4C5E-4F17-9A1F-8E3B9A62E101}}
AppName=LectureBrain
AppVersion=__APP_VERSION__
AppPublisher=Utkarsh Gupta
AppPublisherURL=https://lecturebrain.pages.dev
AppSupportURL=https://github.com/bishop48484/lecturebrain/issues
DefaultDirName={localappdata}\Programs\LectureBrain
DefaultGroupName=LectureBrain
PrivilegesRequired=lowest
OutputDir=__RELEASE_DIR__
OutputBaseFilename=LectureBrain_Setup
SetupIconFile=__ICON_FILE__
UninstallDisplayIcon={app}\LectureBrain.exe
Compression=lzma2/normal
SolidCompression=yes
WizardStyle=modern
CloseApplications=force
CloseApplicationsFilter=*.exe,*.dll

[Tasks]
Name: "desktopicon"; Description: "Create a Desktop shortcut"; GroupDescription: "Additional icons:"

[Files]
Source: "__DIST_APP__\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\LectureBrain"; Filename: "{app}\LectureBrain.exe"
Name: "{group}\Uninstall LectureBrain"; Filename: "{uninstallexe}"
Name: "{userdesktop}\LectureBrain"; Filename: "{app}\LectureBrain.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\LectureBrain.exe"; Description: "Launch LectureBrain"; Flags: nowait postinstall skipifsilent
"""

def find_iscc() -> pathlib.Path:
    for p in (pathlib.Path(os.environ.get("LOCALAPPDATA",""))/"Programs"/"Inno Setup 6"/"ISCC.exe", pathlib.Path(r"C:\Program Files (x86)\Inno Setup 6\ISCC.exe"), pathlib.Path(r"C:\Program Files\Inno Setup 6\ISCC.exe")):
        if p.exists(): return p
    found = shutil.which("ISCC.exe")
    if found: return pathlib.Path(found)
    raise FileNotFoundError("Inno Setup 6 (ISCC.exe) not found.")

def main() -> int:
    print(f"=== LectureBrain v{APP_VERSION} Installer Builder ===")
    iscc = find_iscc()
    (ROOT / "config.default.json").write_text(json.dumps({"api_provider":"gemini","api_keys":{"gemini":"","groq":""},"gemini_api_key":"","interval_seconds":150,"whisper_model":"base","capture_region":None,"onboarding_complete":False}, indent=2) + "\n", encoding="utf-8")
    icon_file = ROOT / "assets" / "lecturebrain.ico"
    if subprocess.run([str(PY_EXE), str(ROOT / "audit_test.py")], cwd=str(ROOT)).returncode != 0: return 1
    if STAGING.exists(): shutil.rmtree(STAGING, ignore_errors=True)
    if (DIST_DIR / "LectureBrain").exists(): shutil.rmtree(DIST_DIR / "LectureBrain", ignore_errors=True)
    cmd = [str(PY_EXE),"-m","PyInstaller","--noconfirm","--clean","--onedir","--windowed","--name","LectureBrain","--icon",str(icon_file),"--workpath",str(STAGING/"work"),"--distpath",str(DIST_DIR),"--specpath",str(STAGING),"--add-data",f"{ROOT/'ui'};ui","--add-data",f"{ROOT/'assets'};assets","--add-data",f"{ROOT/'diagram_packs'};diagram_packs","--add-data",f"{ROOT/'config.default.json'};.","--add-data",f"{ROOT/'region_picker.py'};."]
    if (ROOT / "auth_config.json").exists(): cmd += ["--add-data", f"{ROOT/'auth_config.json'};."]
    for pkg in COLLECT_ALL: cmd += ["--collect-all", pkg]
    for hid in ("diagrams","pdf_engine", "updater","pc_addons","diagram_studio","diagram_packs.bio_pack","diagram_packs.chem_pack","diagram_packs.math_pack","diagram_packs.cs_pack"): cmd += ["--hidden-import", hid]
    cmd.append(str(ROOT / "desktop_app.pyw"))
    if subprocess.run(cmd, cwd=str(ROOT)).returncode != 0: return 1
    dist_app = DIST_DIR / "LectureBrain"
    assert (dist_app / "LectureBrain.exe").exists() and not (dist_app / "_internal" / "config.json").exists()
    RELEASE_DIR.mkdir(parents=True, exist_ok=True)
    iss_path = STAGING / "LectureBrain.iss"
    iss_path.write_text(ISS_TEMPLATE.replace("__APP_VERSION__", APP_VERSION).replace("__RELEASE_DIR__", str(RELEASE_DIR)).replace("__ICON_FILE__", str(icon_file)).replace("__DIST_APP__", str(dist_app)), encoding="utf-8")
    if subprocess.run([str(iscc), str(iss_path)], cwd=str(ROOT)).returncode != 0: return 1
    exe = RELEASE_DIR / "LectureBrain_Setup.exe"
    h = hashlib.sha256()
    with exe.open("rb") as f:
        for ch in iter(lambda: f.read(1024*1024), b""): h.update(ch)
    print(f"BUILD OK: {exe} ({exe.stat().st_size/(1024*1024):.1f} MB) SHA-256={h.hexdigest()}")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())