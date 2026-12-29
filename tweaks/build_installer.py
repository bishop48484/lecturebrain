import hashlib
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path.home() / "LectureBrain"
PY_EXE = ROOT / ".venv" / "Scripts" / "python.exe"
STAGING = ROOT / "build_staging"
DIST_DIR = ROOT / "dist"
RELEASE_DIR = ROOT / "release"

print("=== LectureBrain v1.0.0 Release Builder ===")


def find_iscc() -> Path:
    candidates = [
        Path(shutil.which("ISCC")) if shutil.which("ISCC") else None,
        Path.home() / "AppData" / "Local" / "Programs" / "Inno Setup 6" / "ISCC.exe",
        Path(r"C:\Program Files (x86)\Inno Setup 6\ISCC.exe"),
        Path(r"C:\Program Files\Inno Setup 6\ISCC.exe"),
    ]
    for p in candidates:
        if p and p.exists():
            return p
    raise FileNotFoundError("Inno Setup 6 (ISCC.exe) not found. Re-run winget install JRSoftware.InnoSetup.")


def patch_app_py() -> None:
    app_path = ROOT / "app.py"
    txt = app_path.read_text(encoding="utf-8")

    if "APP_DIR = Path(getattr(" not in txt:
        pat = re.compile(
            r'BASE_DIR\s*=\s*Path\(__file__\)\.resolve\(\)\.parent\s*\n'
            r'CONFIG_PATH\s*=\s*BASE_DIR\s*/\s*"config\.json"\s*\n'
            r'SESSIONS_DIR\s*=\s*BASE_DIR\s*/\s*"sessions"\s*\n'
            r'ASSETS_DIR\s*=\s*BASE_DIR\s*/\s*"assets"\s*\n'
            r'VENDOR_DIR\s*=\s*BASE_DIR\s*/\s*"ui"\s*/\s*"vendor"'
        )
        replacement = '''import os as _os, shutil as _shutil, sys as _sys
if getattr(_sys, "frozen", False):
    APP_DIR = Path(getattr(_sys, "_MEIPASS", Path(_sys.executable).resolve().parent))
    BASE_DIR = Path(_os.environ.get("LOCALAPPDATA", str(Path.home()))) / "LectureBrain"
    BASE_DIR.mkdir(parents=True, exist_ok=True)
    (BASE_DIR / "sessions").mkdir(parents=True, exist_ok=True)
    if (APP_DIR / "auth_config.json").exists():
        _shutil.copy2(APP_DIR / "auth_config.json", BASE_DIR / "auth_config.json")
    if not (BASE_DIR / "config.json").exists() and (APP_DIR / "config.default.json").exists():
        _shutil.copy2(APP_DIR / "config.default.json", BASE_DIR / "config.json")
else:
    APP_DIR = Path(__file__).resolve().parent
    BASE_DIR = APP_DIR

CONFIG_PATH = BASE_DIR / "config.json"
SESSIONS_DIR = BASE_DIR / "sessions"
SESSIONS_DIR.mkdir(parents=True, exist_ok=True)
ASSETS_DIR = APP_DIR / "assets"
VENDOR_DIR = APP_DIR / "ui" / "vendor"'''
        txt, n = pat.subn(replacement, txt, count=1)
        assert n == 1, "Could not locate BASE_DIR path block in app.py"

    txt = txt.replace('(BASE_DIR / "ui" / "index.html")', '(APP_DIR / "ui" / "index.html")')

    if '"--region-picker"' not in txt:
        old_picker = 'picker_py = BASE_DIR / "region_picker.py"'
        old_run = 'res = subprocess.run([sys.executable, str(picker_py)], capture_output=True, text=True, timeout=90)'
        assert old_picker in txt and old_run in txt, "Could not locate region_picker call in app.py"
        txt = txt.replace(
            old_picker,
            'picker_cmd = [sys.executable, "--region-picker"] if getattr(sys, "frozen", False) else [sys.executable, str(APP_DIR / "region_picker.py")]',
            1,
        )
        txt = txt.replace(
            old_run,
            'res = subprocess.run(picker_cmd, capture_output=True, text=True, timeout=90)',
            1,
        )

    app_path.write_text(txt, encoding="utf-8")
    print("[1/6] Patched app.py for frozen .exe paths and region picker")


def patch_desktop_app() -> None:
    desk_path = ROOT / "desktop_app.pyw"
    txt = desk_path.read_text(encoding="utf-8")

    if '"--region-picker"' not in txt:
        header = '''import os as _lb_os, sys as _lb_sys
from pathlib import Path as _lb_Path
if "--region-picker" in _lb_sys.argv:
    import runpy as _lb_runpy
    _lb_picker = _lb_Path(getattr(_lb_sys, "_MEIPASS", _lb_Path(_lb_sys.executable).resolve().parent)) / "region_picker.py"
    _lb_runpy.run_path(str(_lb_picker), run_name="__main__")
    _lb_sys.exit(0)

'''
        txt = header + txt

    if 'APP_DIR = Path(getattr(_lb_sys, "_MEIPASS"' not in txt:
        pat = re.compile(r'BASE_DIR\s*=\s*Path\(__file__\)\.resolve\(\)\.parent')
        replacement = '''if getattr(_lb_sys, "frozen", False):
    APP_DIR = Path(getattr(_lb_sys, "_MEIPASS", Path(_lb_sys.executable).resolve().parent))
    BASE_DIR = Path(_lb_os.environ.get("LOCALAPPDATA", str(Path.home()))) / "LectureBrain"
    BASE_DIR.mkdir(parents=True, exist_ok=True)
    if str(APP_DIR) not in _lb_sys.path:
        _lb_sys.path.insert(0, str(APP_DIR))
else:
    APP_DIR = Path(__file__).resolve().parent
    BASE_DIR = APP_DIR'''
        txt, n = pat.subn(replacement, txt, count=1)
        assert n == 1, "Could not locate BASE_DIR in desktop_app.pyw"

    desk_path.write_text(txt, encoding="utf-8")
    print("[2/6] Patched desktop_app.pyw for standalone launcher + region picker")


def make_clean_config_and_icon() -> tuple[Path, Path]:
    if STAGING.exists():
        shutil.rmtree(STAGING)
    STAGING.mkdir(parents=True, exist_ok=True)

    # Scrubbed default config for brand-new students
    raw_cfg = json.loads((ROOT / "config.json").read_text(encoding="utf-8-sig"))
    clean_cfg = dict(raw_cfg)
    clean_cfg["gemini_api_key"] = ""
    clean_cfg["api_keys"] = {}
    clean_cfg["onboarding_complete"] = False
    clean_cfg["capture_region"] = "left_half"
    clean_cfg.pop("custom_bbox", None)
    for k in list(clean_cfg.keys()):
        if any(s in k.lower() for s in ("secret", "token", "password", "api_key")):
            if k != "api_keys":
                clean_cfg[k] = ""

    default_cfg_path = STAGING / "config.default.json"
    default_cfg_path.write_text(json.dumps(clean_cfg, indent=2), encoding="utf-8")

    # App icon (.ico)
    ico_path = STAGING / "lecturebrain.ico"
    existing_ico = ROOT / "assets" / "logo.ico"
    existing_png = ROOT / "assets" / "logo.png"
    from PIL import Image, ImageDraw, ImageFont

    if existing_ico.exists():
        shutil.copy2(existing_ico, ico_path)
    elif existing_png.exists():
        im = Image.open(existing_png).convert("RGBA")
        im.save(ico_path, format="ICO", sizes=[(256, 256), (128, 128), (64, 64), (48, 48), (32, 32), (16, 16)])
    else:
        im = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
        dr = ImageDraw.Draw(im)
        dr.rounded_rectangle([12, 12, 244, 244], radius=52, fill=(13, 17, 29, 255), outline=(225, 29, 72, 255), width=10)
        dr.rounded_rectangle([42, 198, 214, 214], radius=8, fill=(225, 29, 72, 255))
        font = None
        for fp in (r"C:\Windows\Fonts\segoeuib.ttf", r"C:\Windows\Fonts\arialbd.ttf"):
            if Path(fp).exists():
                font = ImageFont.truetype(fp, 118)
                break
        font = font or ImageFont.load_default()
        bbox = dr.textbbox((0, 0), "LB", font=font)
        tw, th = bbox[2] - bbox[0], bbox[3] - bbox[1]
        dr.text(((256 - tw) / 2 - bbox[0], (200 - th) / 2 - bbox[1] + 6), "LB", fill=(248, 250, 252, 255), font=font)
        im.save(ico_path, format="ICO", sizes=[(256, 256), (128, 128), (64, 64), (48, 48), (32, 32), (16, 16)])

    print("[3/6] Prepared scrubbed config.default.json and Windows app icon")
    return default_cfg_path, ico_path


def run_pyinstaller(default_cfg_path: Path, ico_path: Path) -> Path:
    if (ROOT / "audit_test.py").exists():
        rc = subprocess.run([str(PY_EXE), str(ROOT / "audit_test.py")], cwd=str(ROOT)).returncode
        if rc != 0:
            raise RuntimeError("audit_test.py failed before build.")

    cmd = [
        str(PY_EXE), "-m", "PyInstaller",
        "--noconfirm", "--clean", "--onedir", "--windowed",
        "--name", "LectureBrain",
        "--icon", str(ico_path),
        "--workpath", str(STAGING / "pyi_work"),
        "--specpath", str(STAGING),
        "--distpath", str(DIST_DIR),
        "--add-data", f"{ROOT / 'ui'};ui",
        "--add-data", f"{ROOT / 'assets'};assets",
        "--add-data", f"{ROOT / 'region_picker.py'};.",
        "--add-data", f"{default_cfg_path};.",
    ]
    if (ROOT / "auth_config.json").exists():
        cmd += ["--add-data", f"{ROOT / 'auth_config.json'};."]

    hidden = [
        "app", "auth", "worker", "llm_client", "memory", "onboarding", "prompts", "security",
        "tkinter", "_tkinter",
        "uvicorn.logging", "uvicorn.loops", "uvicorn.loops.auto",
        "uvicorn.protocols", "uvicorn.protocols.http", "uvicorn.protocols.http.auto",
        "uvicorn.protocols.websockets", "uvicorn.protocols.websockets.auto",
        "uvicorn.lifespan", "uvicorn.lifespan.on",
        "sentry_sdk.integrations.fastapi", "sentry_sdk.integrations.starlette",
    ]
    for mod in hidden:
        cmd += ["--hidden-import", mod]

    collect_pkgs = [
        "faster_whisper", "ctranslate2", "onnxruntime", "tokenizers",
        "av", "pyaudiowpatch", "certifi", "huggingface_hub",
    ]
    for pkg in collect_pkgs:
        if importlib.util.find_spec(pkg) is not None:
            cmd += ["--collect-all", pkg]

    cmd.append(str(ROOT / "desktop_app.pyw"))
    print("[4/6] Running PyInstaller (takes ~1-3 min while bundling AI & audio engines)...")
    subprocess.run(cmd, cwd=str(ROOT), check=True)
    bundle_dir = DIST_DIR / "LectureBrain"
    assert (bundle_dir / "LectureBrain.exe").exists(), "LectureBrain.exe missing after PyInstaller"
    return bundle_dir


def zero_leak_audit(bundle_dir: Path) -> None:
    forbidden_names = {
        "config.json", "user_session.json", "users.db", "app.log",
        "audit_test.py", "security_audit.py", "load_test_1k.py", "locustfile.py",
    }
    forbidden_dirs = {"sessions", ".lb_window_profile", "app_window_profile"}
    for p in bundle_dir.rglob("*"):
        if p.is_file() and p.name in forbidden_names:
            raise RuntimeError(f"PRIVACY LEAK BLOCKED: Found forbidden file in bundle: {p}")
        if p.is_dir() and p.name in forbidden_dirs:
            raise RuntimeError(f"PRIVACY LEAK BLOCKED: Found forbidden folder in bundle: {p}")

    cfg_candidates = list(bundle_dir.rglob("config.default.json"))
    assert cfg_candidates, "config.default.json missing from bundle"
    cfg_text = cfg_candidates[0].read_text(encoding="utf-8")
    for pat in ("AIza", "gsk_", "sk-proj-", "sk-or-"):
        if pat in cfg_text:
            raise RuntimeError(f"API KEY LEAK BLOCKED: Found {pat} inside config.default.json")
    parsed = json.loads(cfg_text)
    assert parsed.get("onboarding_complete") is False, "onboarding_complete must be False in default config"
    print("[5/6] ZERO-LEAK PRIVACY AUDIT PASSED (no personal keys, DB, or notes in bundle)")


def build_inno_setup(iscc: Path, bundle_dir: Path, ico_path: Path) -> Path:
    RELEASE_DIR.mkdir(parents=True, exist_ok=True)
    iss_path = STAGING / "LectureBrain.iss"
    iss_content = f'''[Setup]
AppId={{{{8B9A3D12-5C41-4F7B-9A2D-1E7C90F3B41A}}}}
AppName=LectureBrain
AppVersion=1.0.0
AppPublisher=LectureBrain
AppSupportURL=https://github.com/bishop48484/lecturebrain-
AppUpdatesURL=https://github.com/bishop48484/lecturebrain-
DefaultDirName={{localappdata}}\\Programs\\LectureBrain
DefaultGroupName=LectureBrain
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir={RELEASE_DIR}
OutputBaseFilename=LectureBrain_Setup
SetupIconFile={ico_path}
UninstallDisplayIcon={{app}}\\LectureBrain.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=force
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{{cm:CreateDesktopIcon}}"; GroupDescription: "{{cm:AdditionalIcons}}"

[Files]
Source: "{bundle_dir}\\*"; DestDir: "{{app}}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{{autoprograms}}\\LectureBrain"; Filename: "{{app}}\\LectureBrain.exe"
Name: "{{autodesktop}}\\LectureBrain"; Filename: "{{app}}\\LectureBrain.exe"; Tasks: desktopicon

[Run]
Filename: "{{app}}\\LectureBrain.exe"; Description: "Launch LectureBrain"; Flags: nowait postinstall skipifsilent
'''
    iss_path.write_text(iss_content, encoding="utf-8")
    print("[6/6] Compiling LectureBrain_Setup.exe with Inno Setup 6...")
    subprocess.run([str(iscc), str(iss_path)], check=True)
    setup_exe = RELEASE_DIR / "LectureBrain_Setup.exe"
    assert setup_exe.exists(), "LectureBrain_Setup.exe was not created"
    return setup_exe


def main() -> None:
    iscc = find_iscc()
    patch_app_py()
    patch_desktop_app()
    default_cfg_path, ico_path = make_clean_config_and_icon()
    bundle_dir = run_pyinstaller(default_cfg_path, ico_path)
    zero_leak_audit(bundle_dir)
    setup_exe = build_inno_setup(iscc, bundle_dir, ico_path)

    size_mb = setup_exe.stat().st_size / (1024 * 1024)
    sha = hashlib.sha256(setup_exe.read_bytes()).hexdigest()
    print("\n========================================================")
    print("RELEASE BUILD COMPLETE!")
    print(f"Installer : {setup_exe}")
    print(f"Size      : {size_mb:.1f} MB")
    print(f"SHA-256   : {sha}")
    print("========================================================")
    os.startfile(str(RELEASE_DIR))


if __name__ == "__main__":
    main()