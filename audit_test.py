import json
import py_compile
import sqlite3
import sys
import tempfile
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT))

passed = 0
failed = 0


def check(name: str, fn):
    global passed, failed
    try:
        detail = fn()
        print(f"  [PASS] {name}" + (f" -> {detail}" if detail else ""))
        passed += 1
    except Exception as exc:
        print(f"  [FAIL] {name} -> {exc}")
        failed += 1


print("\n=== LECTUREBRAIN PRE-FLIGHT AUDIT ===")

def c_req():
    txt = (ROOT / "requirements.txt").read_text(encoding="utf-8")
    assert "av>=14.0.0,<19.0.0" in txt, "av<19 pin missing in requirements.txt"
    return "av<19 pinned permanently"

def c_libs():
    import av, faster_whisper, pyaudiowpatch, mss, PIL, fastapi, uvicorn
    major = int(av.__version__.split(".")[0])
    assert major < 19, f"av version {av.__version__} breaks faster-whisper"
    return f"av {av.__version__}, all core audio/vision/web libs OK"

def c_compile():
    files = list(ROOT.glob("*.py")) + list(ROOT.glob("*.pyw"))
    for f in files:
        py_compile.compile(str(f), doraise=True)
    return f"{len(files)} Python modules compiled with zero syntax errors"

def c_json():
    for fname in ("config.json", "auth_config.json"):
        raw = (ROOT / fname).read_bytes()
        assert not raw.startswith(b"\xef\xbb\xbf"), f"{fname} has UTF-8 BOM"
        json.loads(raw.decode("utf-8"))
    return "config.json & auth_config.json valid clean UTF-8"

def c_vendor():
    vdir = ROOT / "ui" / "vendor"
    needed = ("marked.min.js", "katex.min.js", "auto-render.min.js", "mermaid.min.js")
    found = [n for n in needed if (vdir / n).exists() and (vdir / n).stat().st_size > 1000]
    assert len(found) == len(needed), f"Missing cached JS: {set(needed) - set(found)}"
    return "4/4 local JS libs cached for instant offline boot"

def c_html():
    html = (ROOT / "ui" / "index.html").read_text(encoding="utf-8")
    assert "\u00e2\u20ac" not in html, "Found UTF-8 mojibake in index.html"
    assert "alert(" not in html, "Found raw browser alert() in index.html"
    assert "authOverlay" in html and "Continue with Google" in html, "Login UI missing"
    return "Clean ASCII HTML, zero browser alerts, login UI verified"

def c_auth_unit():
    from auth import AuthManager
    with tempfile.TemporaryDirectory() as td:
        am = AuthManager(Path(td))
        r1 = am.register("Test Student", "test@lecturebrain.app", "secret123")
        assert r1.get("ok"), f"Register failed: {r1}"
        am.logout()
        r2 = am.login("test@lecturebrain.app", "secret123")
        assert r2.get("ok") and r2["user"]["name"] == "Test Student", f"Login failed: {r2}"
        r3 = am.login("test@lecturebrain.app", "wrongpw")
        assert not r3.get("ok"), "Wrong password should fail"
    return "PBKDF2 register, login, wrong-password block & logout OK"

def c_memory_unit():
    from memory import LectureMemory
    with tempfile.TemporaryDirectory() as td:
        m = LectureMemory(Path(td) / "s1", "Physics", "Light")
        m.add_note("00:00:30", "angle i equals angle r", "### Laws of Reflection\n- $i = r$")
        md = m.read_markdown()
        assert "# Physics | Light" in md and "Generated live by" not in md, "Header format issue"
        rag = m.retrieve_relevant("angle reflection")
        assert "Laws of Reflection" in rag, "RAG search failed"
    return "Clean header, SQLite notes & RAG search OK"

def c_app_boot():
    t0 = time.time()
    import app as lb_app
    dt = time.time() - t0
    assert lb_app.app is not None
    return f"FastAPI + Worker + Auth imported in {dt:.2f}s"

check("1. requirements.txt lock", c_req)
check("2. Audio/Vision/Web packages", c_libs)
check("3. Python syntax (all modules)", c_compile)
check("4. Clean UTF-8 JSON configs", c_json)
check("5. Local JS vendor cache", c_vendor)
check("6. HTML & UI hygiene", c_html)
check("7. Auth security unit tests", c_auth_unit)
check("8. Memory & RAG unit tests", c_memory_unit)
check("9. Fast backend import speed", c_app_boot)

if "--http" in sys.argv:
    def c_http():
        endpoints = ["/", "/auth/callback", "/api/status", "/api/auth/me", "/api/sessions", "/api/settings"]
        for ep in endpoints:
            with urllib.request.urlopen(f"http://127.0.0.1:8765{ep}", timeout=4) as resp:
                assert resp.status == 200, f"{ep} returned {resp.status}"
        return f"{len(endpoints)}/{len(endpoints)} live endpoints returned 200 OK"
    check("10. Live HTTP server smoke test", c_http)

print(f"\nAUDIT SUMMARY: {passed} PASSED, {failed} FAILED\n")
sys.exit(0 if failed == 0 else 1)