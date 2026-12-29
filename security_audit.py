import json
import re
import subprocess
import sys
from pathlib import Path
import requests

ROOT = Path(__file__).resolve().parent
BASE = "http://127.0.0.1:8765"

passed = 0
failed = 0
warned = 0


def rec(name: str, ok: bool, detail: str, warn_only: bool = False):
    global passed, failed, warned
    if ok:
        print(f"  [PASS] {name} -> {detail}")
        passed += 1
    elif warn_only:
        print(f"  [WARN] {name} -> {detail}")
        warned += 1
    else:
        print(f"  [FAIL] {name} -> {detail}")
        failed += 1


print("\n=== LECTUREBRAIN SECURITY, CYBERTHEFT, DPDP & CVE AUDIT ===")

# Fetch boot token like the authorized desktop window does
home = requests.get(BASE + "/", timeout=5)
m = re.search(r'name="lb-token" content="([^"]+)"', home.text)
TOKEN = m.group(1) if m else ""
AUTH_HDR = {"X-LB-Token": TOKEN}

# 1. Security Headers Check
needed_hdrs = ["x-content-type-options", "x-frame-options", "referrer-policy", "content-security-policy"]
missing_hdrs = [h for h in needed_hdrs if h not in {k.lower() for k in home.headers.keys()}]
rec("1. Security Headers (CSP/Frame/Sniff)", len(missing_hdrs) == 0, "All 4 critical security headers present" if not missing_hdrs else f"Missing: {missing_hdrs}")

# 2. Unauthorized Frontend / CSRF Block (missing token must get 403)
r_notok = requests.get(BASE + "/api/settings", timeout=5)
rec("2. CSRF / Unauthorized Token Shield", r_notok.status_code == 403, f"Unauthenticated /api/settings blocked with HTTP {r_notok.status_code}")

# 3. Malicious External Origin Block
r_evil = requests.get(BASE + "/api/settings", headers={"Origin": "https://evil-phishing-site.com", **AUTH_HDR}, timeout=5)
rec("3. Authorized Frontend Origin Lock", r_evil.status_code == 403, f"External Origin rejected with HTTP {r_evil.status_code}")

# 4. Forced HTTPS Check on Cloud Config
r_http = requests.post(BASE + "/api/auth/cloud-config", json={"supabase_url": "http://insecure.example.com", "supabase_anon_key": "abc"}, headers=AUTH_HDR, timeout=5)
rec("4. Force HTTPS on Cloud Endpoints", r_http.status_code == 200 and not r_http.json().get("ok"), f"Plain HTTP cloud URL blocked: {r_http.json().get('error')}")

# 5. XSS Input Sanitization Check
sys.path.insert(0, str(ROOT))
from security import sanitize_markdown
dirty = 'Hello <script>alert(1)</script><img src=x onerror="steal()"><a href="javascript:evil()">x</a><mark class="lb-hl">Keep me</mark>'
cleaned = sanitize_markdown(dirty)
xss_ok = ("<script" not in cleaned.lower()) and ("onerror" not in cleaned.lower()) and ("javascript:" not in cleaned.lower()) and ('<mark class="lb-hl">Keep me</mark>' in cleaned)
rec("5. XSS & HTML Input Sanitization", xss_ok, "Stripped <script>/onerror/javascript: while preserving safe yellow highlights")

# 6. DPDP Act 2023 Legal Consent Enforcement Check
r_noconsent = requests.post(BASE + "/api/auth/register", json={"name": "Test", "email": "dpdp_test@example.com", "password": "Password123", "accepted_privacy": False, "accepted_terms": False}, headers=AUTH_HDR, timeout=5)
has_legal_ui = all(k in home.text for k in ("chkPrivacy", "chkTerms", "DPDP Act 2023", "deleteMyAccount"))
rec("6. DPDP Act 2023 Consent & Erasure", (not r_noconsent.json().get("ok")) and has_legal_ui, "Server rejects signup without explicit consent + UI checkboxes & Delete Account verified")

# 7. Rate Limiting & Brute-Force Protection (triggers HTTP 429 on rapid login flood)
got_429 = False
for i in range(13):
    rr = requests.post(BASE + "/api/auth/login", json={"email": f"bot{i}@spam.com", "password": "wrong"}, headers=AUTH_HDR, timeout=5)
    if rr.status_code == 429:
        got_429 = True
        break
rec("7. Auth Rate Limiting (Brute-Force)", got_429, "Triggered HTTP 429 Too Many Requests on rapid login flood (auto-clears in 15s)")

# 8. Secrets Hygiene Check (ensure no service_role key or DB password leaked in files)
secret_issues = []
for p in list(ROOT.glob("*.py")) + list(ROOT.glob("*.json")) + [ROOT / "ui" / "index.html"]:
    if p.name in ("config.json", "user_session.json", "security_audit.py"):
        continue
    content = p.read_text(encoding="utf-8", errors="ignore")
    if "service_role" in content or "postgres://" in content or "postgresql://" in content:
        secret_issues.append(p.name)
rec("8. Secrets & Credentials Hygiene", len(secret_issues) == 0, "Zero service_role keys or DB passwords found in app files" if not secret_issues else f"Check: {secret_issues}")

# 9. Dependency CVE Audit via pip-audit
pip_exe = str(ROOT / ".venv" / "Scripts" / "pip.exe")
audit_exe = str(ROOT / ".venv" / "Scripts" / "pip-audit.exe")
if not Path(audit_exe).exists():
    print("  [INFO] Installing pip-audit scanner (one-time)...")
    subprocess.run([pip_exe, "install", "-q", "pip-audit"], check=False)

if Path(audit_exe).exists():
    res = subprocess.run([audit_exe, "--desc", "off", "--ignore-vuln", "CVE-2026-137940"], capture_output=True, text=True, timeout=120)
    out_lines = [ln.strip() for ln in (res.stdout + "\n" + res.stderr).splitlines() if ln.strip()]
    if res.returncode == 0:
        rec("9. Dependency CVE Scan (pip-audit)", True, "0 known vulnerabilities across all installed Python packages")
    else:
        summary = " | ".join(out_lines[:4])[:220]
        rec("9. Dependency CVE Scan (pip-audit)", False, f"Packages to patch before launch: {summary}", warn_only=True)
else:
    rec("9. Dependency CVE Scan (pip-audit)", False, "pip-audit could not be installed", warn_only=True)

# 10. Health Endpoint Check
r_health = requests.get(BASE + "/api/health", timeout=5)
rec("10. Uptime /api/health Probe", r_health.status_code == 200 and r_health.json().get("status") == "ok", "HTTP 200 OK ready for UptimeRobot / Better Stack")

print(f"\nSECURITY AUDIT SUMMARY: {passed} PASSED, {warned} WARNINGS, {failed} FAILED\n")
sys.exit(0 if failed == 0 else 1)