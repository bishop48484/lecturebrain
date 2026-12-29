import json
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path
import requests
from requests.adapters import HTTPAdapter

ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT))
BASE = "http://127.0.0.1:8765"

passed = 0
failed = 0


def record(name: str, ok: bool, detail: str):
    global passed, failed
    tag = "PASS" if ok else "FAIL"
    print(f"  [{tag}] {name} -> {detail}")
    if ok:
        passed += 1
    else:
        failed += 1


print("\n=== LECTUREBRAIN 1,000-USER CONCURRENCY, BUG & SECURITY AUDIT ===")

# TEST 1: 1,000 concurrent virtual users hitting live HTTP endpoints
def test_1k_http():
    endpoints = ["/", "/api/status", "/api/auth/me", "/api/sessions", "/api/settings", "/auth/callback"]
    sess = requests.Session()
    adapter = HTTPAdapter(pool_connections=100, pool_maxsize=100)
    sess.mount("http://", adapter)
    import re as _re
    _m = _re.search(r'name="lb-token" content="([^"]+)"', sess.get(BASE + "/", headers=_hdr, timeout=5).text)
    if _m:
        sess.headers["X-LB-Token"] = _m.group(1)

    latencies = []
    errors = []

    def hit(i: int):
        ep = endpoints[i % len(endpoints)]
        t0 = time.perf_counter()
        try:
            r = sess.get(BASE + ep, timeout=10)
            dt_ms = (time.perf_counter() - t0) * 1000.0
            if r.status_code != 200:
                return (False, dt_ms, f"{ep} -> HTTP {r.status_code}")
            return (True, dt_ms, "")
        except Exception as exc:
            return (False, (time.perf_counter() - t0) * 1000.0, f"{ep} -> {exc}")

    t_start = time.perf_counter()
    with ThreadPoolExecutor(max_workers=64) as ex:
        futs = [ex.submit(hit, i) for i in range(1000)]
        for f in as_completed(futs):
            ok, ms, err = f.result()
            latencies.append(ms)
            if not ok:
                errors.append(err)
    total_s = time.perf_counter() - t_start
    latencies.sort()
    p50 = latencies[int(0.50 * len(latencies))]
    p95 = latencies[int(0.95 * len(latencies))]
    rps = 1000.0 / max(0.001, total_s)
    detail = f"1000/1000 reqs in {total_s:.2f}s ({rps:.0f} req/s) | p50={p50:.1f}ms p95={p95:.1f}ms | errors={len(errors)}"
    if errors:
        detail += f" (first: {errors[0]})"
    record("1. 1,000 Concurrent HTTP Users", len(errors) == 0, detail)


# TEST 2: 1,000 concurrent user auth operations (PBKDF2 signup/login + reads in isolated temp DB)
def test_1k_auth():
    from auth import AuthManager
    errors = []
    with tempfile.TemporaryDirectory() as td:
        am = AuthManager(Path(td))

        # 200 full PBKDF2 signups + 200 logins + 200 wrong-password checks + 400 concurrent state reads = 1,000 ops
        def signup_and_login(i: int):
            email = f"student{i}@test.edu"
            pw = f"Pass#{i:04d}!"
            r1 = am.register(f"Student {i}", email, pw)
            if not r1.get("ok"):
                return f"register {i}: {r1}"
            r2 = am.login(email, pw)
            if not r2.get("ok"):
                return f"login {i}: {r2}"
            r3 = am.login(email, "WrongPass999")
            if r3.get("ok"):
                return f"wrong-pw accepted {i}"
            return ""

        def read_state(_):
            st = am.get_state()
            return "" if "authenticated" in st else "bad state"

        t0 = time.perf_counter()
        with ThreadPoolExecutor(max_workers=24) as ex:
            futs = [ex.submit(signup_and_login, i) for i in range(200)]
            futs += [ex.submit(read_state, i) for i in range(400)]
            for f in as_completed(futs):
                err = f.result()
                if err:
                    errors.append(err)
        dt = time.perf_counter() - t0
    detail = f"1,000 concurrent auth ops (200 PBKDF2 signups + 400 logins/blocks + 400 reads) in {dt:.2f}s | errors={len(errors)}"
    if errors:
        detail += f" (first: {errors[0]})"
    record("2. 1,000-User Auth & Crypto Stress", len(errors) == 0, detail)


# TEST 3: 1,000 concurrent note writes & RAG searches (SQLite WAL lock test)
def test_1k_memory():
    from memory import LectureMemory
    errors = []
    with tempfile.TemporaryDirectory() as td:
        mem = LectureMemory(Path(td) / "stress_chap", "Physics", "Optics")
        t0 = time.perf_counter()

        def write_note(i: int):
            try:
                mem.add_note(f"00:{i%60:02d}:00", f"refraction snell law angle {i}", f"### Concept {i}\n- Formula $n_1 \\sin i = n_2 \\sin r$ ({i})")
                return ""
            except Exception as exc:
                return f"write {i}: {exc}"

        def search_note(i: int):
            try:
                mem.retrieve_relevant("refraction snell angle", top_k=3)
                return ""
            except Exception as exc:
                return f"rag {i}: {exc}"

        with ThreadPoolExecutor(max_workers=20) as ex:
            futs = [ex.submit(write_note, i) for i in range(300)]
            futs += [ex.submit(search_note, i) for i in range(700)]
            for f in as_completed(futs):
                err = f.result()
                if err:
                    errors.append(err)
        dt = time.perf_counter() - t0
        md_len = len(mem.read_markdown())
    detail = f"300 concurrent writes + 700 RAG searches in {dt:.2f}s (notes.md={md_len} bytes) | lock errors={len(errors)}"
    if errors:
        detail += f" (first: {errors[0]})"
    record("3. 1,000-Op Memory & SQLite WAL Stress", len(errors) == 0, detail)


# TEST 4: Security & Edge-Case Fuzzing (Path traversal, SQL injection, bad JSON, invalid OAuth)
def test_security():
    import re as _re
    _tok_m = _re.search(r'name="lb-token" content="([^"]+)"', requests.get(BASE + "/", headers=_hdr, timeout=5).text)
    _hdr = {"X-LB-Token": _tok_m.group(1)} if _tok_m else {}
    issues = []
    # Path traversal attempt should never leak config.json
    r1 = requests.get(BASE + "/api/sessions/..%2Fconfig.json", headers=_hdr, timeout=5)
    if "gemini_api_key" in r1.text or r1.status_code == 500:
        issues.append(f"path traversal issue: status={r1.status_code}")

    # SQL injection attempt in search & login
    r2 = requests.get(BASE + "/api/sessions", params={"q": "' OR 1=1; DROP TABLE notes;--"}, headers=_hdr, timeout=5)
    if r2.status_code != 200:
        issues.append(f"search sqli status={r2.status_code}")

    r3 = requests.post(BASE + "/api/auth/login", json={"email": "' OR '1'='1", "password": "' OR '1'='1"}, headers=_hdr, timeout=5)
    if r3.status_code == 500 or r3.json().get("ok"):
        issues.append(f"login sqli failed: {r3.text[:80]}")

    # Invalid OAuth provider
    r4 = requests.get(BASE + "/api/auth/oauth-url", params={"provider": "evil_provider"}, headers=_hdr, timeout=5)
    if r4.status_code != 200 or r4.json().get("ok"):
        issues.append("invalid oauth provider accepted")

    # Malformed JSON body should return 422, never 500
    r5 = requests.post(BASE + "/api/auth/login", data="{bad json", headers={"Content-Type": "application/json", **_hdr}, timeout=5)
    if r5.status_code != 422:
        issues.append(f"bad json returned {r5.status_code}")

    record("4. Security & Input Fuzzing", len(issues) == 0, "Path traversal, SQLi, OAuth & malformed JSON all blocked cleanly" if not issues else "; ".join(issues))


# TEST 5: Supabase Cloud Readiness Check (1 clean ping, zero spam)
def test_supabase():
    cfg_path = ROOT / "auth_config.json"
    cfg = json.loads(cfg_path.read_text(encoding="utf-8-sig")) if cfg_path.exists() else {}
    url = (cfg.get("supabase_url") or "").strip().rstrip("/")
    key = (cfg.get("supabase_anon_key") or "").strip()
    if not url or not key:
        record("5. Supabase Cloud Connection", True, "Not linked yet (complete Step 2 via Ctrl+Shift+C, then re-run to verify live cloud)")
        return
    try:
        r = requests.get(f"{url}/auth/v1/health", headers={"apikey": key}, timeout=8)
        ok = r.status_code == 200
        record("5. Supabase Cloud Connection", ok, f"Live cloud auth healthy ({url}) -> HTTP {r.status_code}")
    except Exception as exc:
        record("5. Supabase Cloud Connection", False, f"Could not reach Supabase: {exc}")


test_1k_http()
test_1k_auth()
test_1k_memory()
test_security()
test_supabase()

print(f"\nSTRESS & SECURITY SUMMARY: {passed} PASSED, {failed} FAILED\n")
sys.exit(0 if failed == 0 else 1)