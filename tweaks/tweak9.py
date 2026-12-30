import re
import socket
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path.home() / "LectureBrain"
PY_EXE = ROOT / ".venv" / "Scripts" / "python.exe"
PYW_EXE = ROOT / ".venv" / "Scripts" / "pythonw.exe"

print("Applying Tweak 9 (First-Run Welcome Wizard + Live Key & Audio Checker)...")

# 1. Write onboarding.py
onboarding_code = r'''import importlib.util
import requests


def check_system_readiness() -> dict:
    # 1. Windows WASAPI Loopback Audio Check
    audio_ok = False
    audio_label = "Audio device not detected"
    try:
        import pyaudiowpatch as pyaudio
        p = pyaudio.PyAudio()
        try:
            wasapi = p.get_host_api_info_by_type(pyaudio.paWASAPI)
            default_spk = p.get_device_info_by_index(wasapi["defaultOutputDevice"])
            spk_name = default_spk.get("name", "Windows Audio")
            if default_spk.get("isLoopbackDevice"):
                audio_ok = True
                audio_label = spk_name
            else:
                matched = None
                first_lb = None
                for lb in p.get_loopback_device_info_generator():
                    if first_lb is None:
                        first_lb = lb
                    if spk_name in lb.get("name", ""):
                        matched = lb
                        break
                chosen = matched or first_lb
                if chosen:
                    audio_ok = True
                    audio_label = chosen.get("name", spk_name).replace(" [Loopback]", "")
                else:
                    audio_label = "No active speaker/headphone output found"
        finally:
            p.terminate()
    except Exception:
        audio_label = "Plug in headphones or enable Windows Speakers"

    # 2. Screen Capture Check
    screen_ok = False
    screen_label = "Display unavailable"
    try:
        import mss
        with mss.mss() as sct:
            mon = sct.monitors[1] if len(sct.monitors) > 1 else sct.monitors[0]
            screen_ok = True
            screen_label = f"{mon['width']}x{mon['height']} display ready"
    except Exception:
        screen_label = "Screen capture driver unavailable"

    # 3. Speech-to-Text Engine Check
    whisper_ok = importlib.util.find_spec("faster_whisper") is not None
    whisper_label = "Hinglish & English speech engine ready" if whisper_ok else "Speech module missing"

    # 4. Local Ollama Optional Check
    ollama_ok = False
    ollama_label = "Not running (optional)"
    try:
        r = requests.get("http://127.0.0.1:11434/api/tags", timeout=1.5)
        if r.status_code == 200:
            models = r.json().get("models") or []
            ollama_ok = True
            ollama_label = f"Offline AI active ({len(models)} model{'s' if len(models) != 1 else ''})"
    except Exception:
        pass

    return {
        "audio": {"ok": audio_ok, "label": audio_label},
        "screen": {"ok": screen_ok, "label": screen_label},
        "speech": {"ok": whisper_ok, "label": whisper_label},
        "ollama": {"ok": ollama_ok, "label": ollama_label},
    }


def verify_provider_key(provider: str, api_key: str) -> dict:
    prov = (provider or "gemini").strip().lower()
    key = (api_key or "").strip()

    if prov == "ollama":
        try:
            r = requests.get("http://127.0.0.1:11434/api/tags", timeout=3)
            if r.status_code == 200:
                models = r.json().get("models") or []
                return {"ok": True, "message": f"Offline Ollama is ready ({len(models)} local model(s) found)."}
            return {"ok": False, "message": "Ollama responded with an error. Make sure Ollama is open."}
        except Exception:
            return {"ok": False, "message": "Ollama is not running on this PC. Start Ollama or use a free Gemini/Groq key."}

    if not key:
        return {"ok": False, "message": "Paste your API key first before testing."}

    if prov == "gemini":
        try:
            r = requests.get(
                "https://generativelanguage.googleapis.com/v1beta/models",
                headers={"x-goog-api-key": key},
                timeout=10,
            )
            if r.status_code == 200:
                return {"ok": True, "message": "Gemini key verified! Free AI Brain is ready."}
            if r.status_code == 401:
                return {"ok": False, "message": "Key not active yet (new Google AI Studio keys can take up to 60 seconds). Wait a moment and tap Test Key again."}
            if r.status_code in (400, 403):
                return {"ok": False, "message": "Gemini rejected this key. Double-check you copied the full key from Google AI Studio."}
            return {"ok": False, "message": f"Gemini returned status {r.status_code}. Please try again."}
        except Exception as exc:
            return {"ok": False, "message": f"Could not reach Google AI right now: {exc}"}

    if prov == "groq":
        try:
            r = requests.get(
                "https://api.groq.com/openai/v1/models",
                headers={"Authorization": f"Bearer {key}"},
                timeout=10,
            )
            if r.status_code == 200:
                return {"ok": True, "message": "Groq key verified! Ultra-fast AI & speech ready."}
            if r.status_code == 401:
                return {"ok": False, "message": "Invalid Groq key. Make sure you copied the full key starting with gsk_."}
            return {"ok": False, "message": f"Groq returned status {r.status_code}. Please try again."}
        except Exception as exc:
            return {"ok": False, "message": f"Could not reach Groq right now: {exc}"}

    return {"ok": True, "message": "Key format saved."}
'''
(ROOT / "onboarding.py").write_text(onboarding_code, encoding="utf-8")
print("[1/4] Created onboarding.py")

# 2. Patch app.py
app_path = ROOT / "app.py"
txt = app_path.read_text(encoding="utf-8")

if "from onboarding import" not in txt:
    anchor_imp = "from security import APP_TOKEN, SecurityMiddleware, init_optional_sentry, sanitize_markdown"
    assert anchor_imp in txt, "security import anchor not found in app.py"
    txt = txt.replace(
        anchor_imp,
        anchor_imp + "\nfrom onboarding import check_system_readiness, verify_provider_key",
        1,
    )

if "/api/onboarding/status" not in txt:
    anchor_health = '@app.get("/api/health")\ndef health_check():\n    return {"status": "ok", "service": "lecturebrain"}'
    assert anchor_health in txt, "health_check anchor not found in app.py"
    wizard_routes = r'''

class OnboardingKeyTestRequest(BaseModel):
    provider: str = "gemini"
    api_key: str = ""
    use_saved: bool = False


class OnboardingCompleteRequest(BaseModel):
    note_style: str = "smart_concise"
    capture_region: str = "left_half"
    mode: str = "gemini"
    api_key: str = ""
    skipped: bool = False


@app.get("/api/onboarding/status")
def onboarding_status():
    api_keys = dict(config.get("api_keys") or {})
    gem = (api_keys.get("gemini") or config.get("gemini_api_key") or "").strip()
    groq = (api_keys.get("groq") or "").strip()
    return {
        "completed": bool(config.get("onboarding_complete", False)),
        "note_style": config.get("note_style", "smart_concise"),
        "capture_region": config.get("capture_region", "left_half"),
        "cloud_provider": config.get("cloud_provider", "gemini"),
        "provider": config.get("provider", "hybrid"),
        "has_gemini_key": bool(gem),
        "has_groq_key": bool(groq),
    }


@app.get("/api/onboarding/system-check")
def onboarding_system_check():
    return check_system_readiness()


@app.post("/api/onboarding/test-key")
def onboarding_test_key(req: OnboardingKeyTestRequest):
    key = (req.api_key or "").strip()
    prov = (req.provider or "gemini").strip().lower()
    if not key and req.use_saved:
        api_keys = dict(config.get("api_keys") or {})
        if prov == "gemini":
            key = (api_keys.get("gemini") or config.get("gemini_api_key") or "").strip()
        else:
            key = (api_keys.get(prov) or "").strip()
    return verify_provider_key(prov, key)


@app.post("/api/onboarding/complete")
def onboarding_complete(req: OnboardingCompleteRequest):
    if not req.skipped:
        config["note_style"] = req.note_style or "smart_concise"
        if req.capture_region in ("left_half", "custom", "full", "right_half"):
            config["capture_region"] = req.capture_region

        api_keys = dict(config.get("api_keys") or {})
        clean_key = (req.api_key or "").strip()
        mode = (req.mode or "gemini").strip().lower()

        if mode == "offline":
            config["provider"] = "ollama"
        elif mode == "groq":
            config["provider"] = "hybrid"
            config["cloud_provider"] = "groq"
            if clean_key:
                api_keys["groq"] = clean_key
                config["speech_engine"] = "groq_whisper"
        else:
            config["provider"] = "hybrid"
            config["cloud_provider"] = "gemini"
            if clean_key:
                api_keys["gemini"] = clean_key
                config["gemini_api_key"] = clean_key

        config["api_keys"] = api_keys

    config["onboarding_complete"] = True
    CONFIG_PATH.write_text(json.dumps(config, indent=2), encoding="utf-8")
    worker.update_config(config)
    return {"ok": True}
'''
    txt = txt.replace(anchor_health, anchor_health + wizard_routes, 1)

app_path.write_text(txt, encoding="utf-8")
print("[2/4] Patched app.py with Welcome Wizard endpoints")

# 3. Patch ui/index.html
html_path = ROOT / "ui" / "index.html"
html = html_path.read_text(encoding="utf-8")

wiz_css = r'''
    /* ================= FIRST-RUN WELCOME WIZARD ================= */
    #wizardModal { z-index: 115; }
    .wiz-card {
      max-width: 580px; width: 94%; padding: 24px 24px 20px; border-radius: 20px;
      background: rgba(16, 20, 36, 0.96); border: 1px solid rgba(148,163,184,0.22);
      box-shadow: 0 28px 70px rgba(0,0,0,0.65); position: relative; overflow: hidden;
    }
    body.paper-mode .wiz-card { background: #ffffff; border-color: #cbd5e1; }
    .wiz-card::before {
      content: ""; position: absolute; top: 0; left: 0; right: 0; height: 3px;
      background: linear-gradient(90deg, #f43f5e, #8b5cf6, #06b6d4);
    }
    .wiz-top { display: flex; justify-content: space-between; align-items: center; gap: 10px; }
    .wiz-steps { display: flex; align-items: center; gap: 8px; margin: 10px 0 4px; }
    .wiz-step-pill {
      flex: 1; text-align: center; padding: 6px 8px; border-radius: 999px; font-size: 11.5px; font-weight: 700;
      background: var(--surface); border: 1px solid var(--border); color: var(--muted);
      transition: all 0.2s ease;
    }
    .wiz-step-pill.active { background: rgba(139,92,246,0.2); border-color: #8b5cf6; color: #ddd6fe; }
    .wiz-step-pill.done { background: rgba(34,197,94,0.16); border-color: rgba(34,197,94,0.5); color: #86efac; }
    body.paper-mode .wiz-step-pill.active { color: #5b21b6; }
    body.paper-mode .wiz-step-pill.done { color: #15803d; }

    .wiz-pane { display: none; flex-direction: column; gap: 12px; animation: fadeSlideUp 0.25s ease; }
    .wiz-pane.active { display: flex; }
    .wiz-title { margin: 2px 0 0; font-family: 'Plus Jakarta Sans', 'Segoe UI', sans-serif; font-size: 19px; font-weight: 800; color: var(--text); }
    .wiz-sub { margin: 0; font-size: 12.8px; color: var(--muted); line-height: 1.5; }

    .wiz-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 9px; }
    @media (max-width: 560px) { .wiz-grid { grid-template-columns: 1fr; } }
    .wiz-choice {
      padding: 12px 13px; border-radius: 12px; cursor: pointer; text-align: left;
      background: var(--surface); border: 1.5px solid var(--border);
      display: flex; flex-direction: column; gap: 4px; transition: all 0.18s ease;
    }
    .wiz-choice:hover { border-color: #818cf8; transform: translateY(-1px); }
    .wiz-choice.selected { border-color: #8b5cf6; background: rgba(139,92,246,0.15); box-shadow: 0 0 0 2px rgba(139,92,246,0.2); }
    .wiz-choice-title { font-family: 'Plus Jakarta Sans', 'Segoe UI', sans-serif; font-weight: 700; font-size: 13px; color: var(--text); display: flex; justify-content: space-between; align-items: center; }
    .wiz-choice-desc { font-size: 11.5px; color: var(--muted); line-height: 1.4; }
    .wiz-rec { font-size: 9.5px; font-weight: 800; padding: 2px 7px; border-radius: 99px; background: rgba(244,63,94,0.2); color: #fda4af; }
    body.paper-mode .wiz-rec { color: #be123c; background: #ffe4e6; }

    .wiz-provider-row { display: grid; grid-template-columns: repeat(3, 1fr); gap: 8px; }
    .wiz-key-box { background: var(--surface); border: 1px solid var(--border); border-radius: 12px; padding: 13px; display: flex; flex-direction: column; gap: 9px; }
    .wiz-key-head { display: flex; justify-content: space-between; align-items: center; gap: 8px; flex-wrap: wrap; }
    .wiz-get-link {
      display: inline-flex; align-items: center; gap: 5px; text-decoration: none;
      font-size: 11.8px; font-weight: 700; padding: 5px 11px; border-radius: 8px;
      background: rgba(99,102,241,0.18); border: 1px solid rgba(129,140,248,0.5); color: #c7d2fe;
    }
    .wiz-get-link:hover { background: rgba(99,102,241,0.3); color: #ffffff; }
    body.paper-mode .wiz-get-link { color: #3730a3; background: #e0e7ff; }
    .wiz-key-input-row { display: flex; gap: 7px; }
    .wiz-key-input-row input { flex: 1; }
    .wiz-status-msg { font-size: 12px; padding: 8px 11px; border-radius: 9px; display: none; line-height: 1.45; }
    .wiz-status-msg.ok { display: block; background: rgba(34,197,94,0.14); border: 1px solid rgba(34,197,94,0.45); color: #86efac; }
    .wiz-status-msg.err { display: block; background: rgba(239,68,68,0.14); border: 1px solid rgba(239,68,68,0.45); color: #fda4af; }
    .wiz-status-msg.info { display: block; background: rgba(99,102,241,0.14); border: 1px solid rgba(129,140,248,0.45); color: #c7d2fe; }
    body.paper-mode .wiz-status-msg.ok { color: #15803d; }
    body.paper-mode .wiz-status-msg.err { color: #b91c1c; }
    body.paper-mode .wiz-status-msg.info { color: #3730a3; }

    .wiz-checks { display: flex; flex-direction: column; gap: 8px; }
    .wiz-check-row {
      display: flex; align-items: center; justify-content: space-between; gap: 10px;
      padding: 10px 13px; border-radius: 11px; background: var(--surface); border: 1px solid var(--border); font-size: 12.5px;
    }
    .wiz-check-badge { font-size: 11px; font-weight: 700; padding: 2px 9px; border-radius: 99px; }
    .wiz-check-badge.ok { background: rgba(34,197,94,0.16); color: #4ade80; }
    .wiz-check-badge.warn { background: rgba(245,158,11,0.16); color: #fbbf24; }
    .wiz-tips {
      display: grid; grid-template-columns: repeat(3, 1fr); gap: 8px; margin-top: 2px;
      font-size: 11.5px; color: var(--muted);
    }
    .wiz-tip { background: var(--surface); border: 1px solid var(--border); border-radius: 10px; padding: 9px 10px; line-height: 1.4; }
    .wiz-tip b { color: var(--text); display: block; margin-bottom: 2px; font-size: 12px; }
    .wiz-footer { display: flex; justify-content: space-between; align-items: center; margin-top: 8px; padding-top: 10px; border-top: 1px solid var(--border); }
'''
if "#wizardModal {" not in html:
    html = html.replace("  </style>", wiz_css + "  </style>", 1)

if "openWizardManual()" not in html:
    old_priv = '<button onclick="openLegalModal(\'privacy\')">Privacy &amp; Terms</button>'
    assert old_priv in html, "Profile menu anchor missing"
    html = html.replace(
        old_priv,
        '<button onclick="openWizardManual()">Setup Guide</button>\n            ' + old_priv,
        1,
    )

wiz_html = r'''
  <!-- First-Run Welcome Wizard (3-Step Guided Onboarding) -->
  <div class="modal-bg" id="wizardModal">
    <div class="modal wiz-card">
      <div class="wiz-top">
        <div class="brand">
          <img src="/assets/logo.svg" alt="LB" />
          <div>WELCOME TO LECTURE<span>BRAIN</span></div>
        </div>
        <span style="font-size:11.5px; color:var(--muted); font-weight:600;" id="wizCounter">Step 1 of 3</span>
      </div>

      <div class="wiz-steps">
        <div class="wiz-step-pill active" id="wpill1">1. Study Style</div>
        <div class="wiz-step-pill" id="wpill2">2. AI Brain</div>
        <div class="wiz-step-pill" id="wpill3">3. Audio Check</div>
      </div>

      <!-- STEP 1: STUDY STYLE -->
      <div class="wiz-pane active" id="wizPane1">
        <h3 class="wiz-title">How do you like your lecture notes?</h3>
        <p class="wiz-sub">Pick your default style. You can switch styles anytime in Settings.</p>
        <div class="wiz-grid" id="wizStyleGrid">
          <div class="wiz-choice selected" data-style="smart_concise" onclick="wizPickStyle('smart_concise')">
            <div class="wiz-choice-title"><span>Smart Exam Notes</span><span class="wiz-rec">BEST</span></div>
            <div class="wiz-choice-desc">Clean bullets, intuition clouds, flowcharts &amp; exam-trap alerts.</div>
          </div>
          <div class="wiz-choice" data-style="detailed" onclick="wizPickStyle('detailed')">
            <div class="wiz-choice-title"><span>Detailed Deep-Dive</span></div>
            <div class="wiz-choice-desc">Thorough step-by-step explanations and full concept breakdowns.</div>
          </div>
          <div class="wiz-choice" data-style="short_revision" onclick="wizPickStyle('short_revision')">
            <div class="wiz-choice-title"><span>Quick Revision Sheet</span></div>
            <div class="wiz-choice-desc">Ultra-crisp formulas and one-page last-night cheat sheets.</div>
          </div>
          <div class="wiz-choice" data-style="flip_cards" onclick="wizPickStyle('flip_cards')">
            <div class="wiz-choice-title"><span>Interactive Flip Cards</span></div>
            <div class="wiz-choice-desc">Active-recall Q&amp;A cards ready for 1-click Anki export.</div>
          </div>
        </div>

        <div class="field" style="margin-top:4px;">
          <label>Where do you normally play your lectures?</label>
          <select id="wizRegion">
            <option value="left_half">Left Half of Screen (YouTube / Coaching App on left, LectureBrain on right)</option>
            <option value="custom">Custom Cropped Video Box (draw box with Crop Video button)</option>
            <option value="full">Full Screen</option>
          </select>
        </div>
      </div>

      <!-- STEP 2: FREE AI BRAIN SETUP -->
      <div class="wiz-pane" id="wizPane2">
        <h3 class="wiz-title">Connect your free AI Brain</h3>
        <p class="wiz-sub">Your key stays strictly on your own PC and takes 30 seconds to create (no credit card needed).</p>

        <div class="wiz-provider-row">
          <div class="wiz-choice selected" data-mode="gemini" onclick="wizPickMode('gemini')">
            <div class="wiz-choice-title"><span>Google Gemini</span><span class="wiz-rec">FREE</span></div>
            <div class="wiz-choice-desc">Reads slides &amp; Hinglish best.</div>
          </div>
          <div class="wiz-choice" data-mode="groq" onclick="wizPickMode('groq')">
            <div class="wiz-choice-title"><span>Groq AI</span></div>
            <div class="wiz-choice-desc">Free &amp; ultra-fast notes.</div>
          </div>
          <div class="wiz-choice" data-mode="offline" onclick="wizPickMode('offline')">
            <div class="wiz-choice-title"><span>Offline Only</span></div>
            <div class="wiz-choice-desc">No key needed (local PC).</div>
          </div>
        </div>

        <div class="wiz-key-box" id="wizKeyPanel">
          <div class="wiz-key-head">
            <span style="font-size:12.5px; font-weight:700; color:var(--text);" id="wizKeyTitle">Google Gemini Free Key</span>
            <a class="wiz-get-link" id="wizGetKeyLink" href="https://aistudio.google.com/apikey" target="_blank" rel="noopener noreferrer">Get Free Key &rarr;</a>
          </div>
          <div class="hint" id="wizKeyHelp">1. Click <b>Get Free Key</b> &rarr; sign in with Google &rarr; click <b>Create API key</b>.<br/>2. Paste it below and click <b>Test Key</b>.</div>
          <div class="wiz-key-input-row">
            <input id="wizApiKey" type="password" placeholder="Paste your free key here..." />
            <button onclick="wizTestKey()" id="wizTestBtn">Test Key</button>
          </div>
          <div class="wiz-status-msg" id="wizKeyMsg"></div>
        </div>
      </div>

      <!-- STEP 3: SYSTEM AUDIO CHECK & READY -->
      <div class="wiz-pane" id="wizPane3">
        <h3 class="wiz-title">Quick system check</h3>
        <p class="wiz-sub">Making sure LectureBrain can hear your lectures and watch your slides cleanly.</p>

        <div class="wiz-checks">
          <div class="wiz-check-row">
            <div><b>Lecture Audio Capture</b><div class="hint" id="chkAudioTxt">Checking speakers &amp; headphones...</div></div>
            <span class="wiz-check-badge ok" id="chkAudioBadge">...</span>
          </div>
          <div class="wiz-check-row">
            <div><b>Hinglish &amp; English Speech Engine</b><div class="hint" id="chkSpeechTxt">Checking speech engine...</div></div>
            <span class="wiz-check-badge ok" id="chkSpeechBadge">...</span>
          </div>
          <div class="wiz-check-row">
            <div><b>Slide &amp; Board Vision</b><div class="hint" id="chkScreenTxt">Checking display...</div></div>
            <span class="wiz-check-badge ok" id="chkScreenBadge">...</span>
          </div>
        </div>

        <div class="wiz-tips">
          <div class="wiz-tip"><b>1. Play Lecture</b>Put YouTube or your class on the left half of your screen.</div>
          <div class="wiz-tip"><b>2. Name Chapter</b>Type Subject &amp; Chapter at the top and click <b>Start</b>.</div>
          <div class="wiz-tip"><b>3. Revise Faster</b>Highlight lines, take a timed Quiz, or export clean PDFs.</div>
        </div>
      </div>

      <div class="wiz-footer">
        <div>
          <button id="wizBackBtn" onclick="wizPrev()" style="display:none;">&larr; Back</button>
          <button class="text-link" id="wizSkipBtn" onclick="wizSkip()">Skip for now</button>
        </div>
        <div style="display:flex; gap:8px;">
          <button class="primary" id="wizNextBtn" onclick="wizNext()">Continue &rarr;</button>
        </div>
      </div>
    </div>
  </div>
'''
if 'id="wizardModal"' not in html:
    assert "<!-- Clean Custom Confirm Dialog -->" in html, "confirmModal anchor missing"
    html = html.replace("<!-- Clean Custom Confirm Dialog -->", wiz_html + "\n  <!-- Clean Custom Confirm Dialog -->", 1)

if "await checkOnboardingWizard();" not in html:
    pat = re.compile(r'(av\.textContent\s*=\s*\(u\.name \|\| "U"\)\.charAt\(0\)\.toUpperCase\(\);\s*\}\s*)(\}\s*else\s*\{)')
    html, count = pat.subn(r'\1        await checkOnboardingWizard();\n      \2', html, count=1)
    assert count == 1, "refreshAuth anchor missing in ui/index.html"

wiz_js = r'''
    /* ================= FIRST-RUN WELCOME WIZARD LOGIC ================= */
    let wizStep = 1;
    let wizStyle = "smart_concise";
    let wizMode = "gemini";
    let wizSavedFlags = { gemini: false, groq: false };
    let wizCheckedOnce = false;

    async function checkOnboardingWizard() {
      if (wizCheckedOnce) return;
      wizCheckedOnce = true;
      try {
        const st = await (await fetch("/api/onboarding/status")).json();
        wizSavedFlags = { gemini: Boolean(st.has_gemini_key), groq: Boolean(st.has_groq_key) };
        if (!st.completed) {
          openWizardWithState(st);
        }
      } catch (e) {}
    }

    async function openWizardManual() {
      document.getElementById("profileMenu").classList.remove("open");
      try {
        const st = await (await fetch("/api/onboarding/status")).json();
        wizSavedFlags = { gemini: Boolean(st.has_gemini_key), groq: Boolean(st.has_groq_key) };
        openWizardWithState(st);
      } catch (e) {
        openWizardWithState({});
      }
    }

    function openWizardWithState(st) {
      wizStep = 1;
      wizStyle = st.note_style || "smart_concise";
      wizMode = st.provider === "ollama" ? "offline" : (st.cloud_provider === "groq" ? "groq" : "gemini");
      document.getElementById("wizRegion").value = st.capture_region || "left_half";
      document.getElementById("wizApiKey").value = "";
      wizPickStyle(wizStyle);
      wizPickMode(wizMode);
      wizRenderStep();
      document.getElementById("wizardModal").style.display = "flex";
    }

    function wizPickStyle(style) {
      wizStyle = style;
      document.querySelectorAll("#wizStyleGrid .wiz-choice").forEach((el) => {
        el.classList.toggle("selected", el.dataset.style === style);
      });
    }

    function wizPickMode(mode) {
      wizMode = mode;
      document.querySelectorAll(".wiz-provider-row .wiz-choice").forEach((el) => {
        el.classList.toggle("selected", el.dataset.mode === mode);
      });
      const panel = document.getElementById("wizKeyPanel");
      const msg = document.getElementById("wizKeyMsg");
      msg.className = "wiz-status-msg";
      msg.textContent = "";

      if (mode === "offline") {
        panel.style.display = "block";
        document.getElementById("wizKeyTitle").textContent = "100% Offline Local Mode";
        document.getElementById("wizGetKeyLink").style.display = "none";
        document.getElementById("wizKeyHelp").innerHTML = "Uses local Ollama on your laptop with zero cloud AI calls. Click <b>Check Ollama</b> to test.";
        document.getElementById("wizApiKey").style.display = "none";
        document.getElementById("wizTestBtn").textContent = "Check Ollama";
      } else if (mode === "groq") {
        panel.style.display = "block";
        document.getElementById("wizKeyTitle").textContent = "Groq Free API Key";
        const lk = document.getElementById("wizGetKeyLink");
        lk.style.display = "inline-flex";
        lk.href = "https://console.groq.com/keys";
        document.getElementById("wizKeyHelp").innerHTML = "1. Click <b>Get Free Key</b> &rarr; sign up free &rarr; create a key starting with <code>gsk_</code>.<br/>2. Paste below and tap <b>Test Key</b>.";
        document.getElementById("wizApiKey").style.display = "block";
        document.getElementById("wizApiKey").placeholder = "gsk_...";
        document.getElementById("wizTestBtn").textContent = "Test Key";
        if (wizSavedFlags.groq) {
          msg.className = "wiz-status-msg info";
          msg.textContent = "A Groq key is already saved on this PC. Leave blank to keep it, or paste a new one.";
        }
      } else {
        panel.style.display = "block";
        document.getElementById("wizKeyTitle").textContent = "Google Gemini Free Key";
        const lk = document.getElementById("wizGetKeyLink");
        lk.style.display = "inline-flex";
        lk.href = "https://aistudio.google.com/apikey";
        document.getElementById("wizKeyHelp").innerHTML = "1. Click <b>Get Free Key</b> &rarr; sign in with Google &rarr; click <b>Create API key</b>.<br/>2. Paste below and tap <b>Test Key</b>.";
        document.getElementById("wizApiKey").style.display = "block";
        document.getElementById("wizApiKey").placeholder = "AIza...";
        document.getElementById("wizTestBtn").textContent = "Test Key";
        if (wizSavedFlags.gemini) {
          msg.className = "wiz-status-msg info";
          msg.textContent = "A Gemini key is already saved on this PC. Leave blank to keep it, or tap Test Key to verify.";
        }
      }
    }

    async function wizTestKey() {
      const btn = document.getElementById("wizTestBtn");
      const msg = document.getElementById("wizKeyMsg");
      const old = btn.textContent;
      btn.disabled = true;
      btn.textContent = "Checking...";
      msg.className = "wiz-status-msg info";
      msg.textContent = "Verifying connection...";
      try {
        const typed = document.getElementById("wizApiKey").value.trim();
        const prov = wizMode === "offline" ? "ollama" : wizMode;
        const useSaved = !typed && ((prov === "gemini" && wizSavedFlags.gemini) || (prov === "groq" && wizSavedFlags.groq));
        const r = await fetch("/api/onboarding/test-key", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ provider: prov, api_key: typed, use_saved: useSaved }),
        });
        const res = await r.json();
        msg.className = "wiz-status-msg " + (res.ok ? "ok" : "err");
        msg.textContent = res.message || (res.ok ? "Verified!" : "Check failed.");
      } catch (e) {
        msg.className = "wiz-status-msg err";
        msg.textContent = "Could not run check right now.";
      } finally {
        btn.disabled = false;
        btn.textContent = old;
      }
    }

    async function wizRunSystemChecks() {
      try {
        const res = await (await fetch("/api/onboarding/system-check")).json();
        const setRow = (txtId, badgeId, item) => {
          document.getElementById(txtId).textContent = item.label || "";
          const b = document.getElementById(badgeId);
          b.textContent = item.ok ? "Ready" : "Check";
          b.className = "wiz-check-badge " + (item.ok ? "ok" : "warn");
        };
        setRow("chkAudioTxt", "chkAudioBadge", res.audio);
        setRow("chkSpeechTxt", "chkSpeechBadge", res.speech);
        setRow("chkScreenTxt", "chkScreenBadge", res.screen);
      } catch (e) {}
    }

    function wizRenderStep() {
      document.getElementById("wizCounter").textContent = `Step ${wizStep} of 3`;
      [1, 2, 3].forEach((n) => {
        document.getElementById("wizPane" + n).classList.toggle("active", n === wizStep);
        const pill = document.getElementById("wpill" + n);
        pill.classList.toggle("active", n === wizStep);
        pill.classList.toggle("done", n < wizStep);
      });
      document.getElementById("wizBackBtn").style.display = wizStep > 1 ? "inline-flex" : "none";
      document.getElementById("wizSkipBtn").style.display = wizStep === 1 ? "inline-flex" : "none";
      document.getElementById("wizNextBtn").textContent = wizStep === 3 ? "Launch LectureBrain ->" : "Continue ->";
      if (wizStep === 3) wizRunSystemChecks();
    }

    function wizPrev() {
      if (wizStep > 1) { wizStep--; wizRenderStep(); }
    }

    async function wizNext() {
      if (wizStep < 3) {
        wizStep++;
        wizRenderStep();
        return;
      }
      const btn = document.getElementById("wizNextBtn");
      btn.disabled = true;
      btn.textContent = "Saving...";
      try {
        await fetch("/api/onboarding/complete", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            note_style: wizStyle,
            capture_region: document.getElementById("wizRegion").value,
            mode: wizMode,
            api_key: document.getElementById("wizApiKey").value.trim(),
            skipped: false,
          }),
        });
        document.getElementById("wizardModal").style.display = "none";
        showToast("All set! Type a Subject & Chapter and click Start.", "ok", 3200);
        poll();
      } finally {
        btn.disabled = false;
        btn.textContent = "Launch LectureBrain ->";
      }
    }

    async function wizSkip() {
      await fetch("/api/onboarding/complete", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ skipped: true }),
      });
      document.getElementById("wizardModal").style.display = "none";
      showToast("You can re-open Setup Guide anytime from your Profile menu.", "info", 2800);
    }
'''
if "function checkOnboardingWizard(" not in html:
    html = html.replace('    window.addEventListener("DOMContentLoaded",', wiz_js + '\n    window.addEventListener("DOMContentLoaded",', 1)

html_path.write_text(html, encoding="utf-8")
print("[3/4] Patched ui/index.html with 3-step Welcome Wizard")

# 4. Run offline audit (if present), relaunch LectureBrain, and verify Wizard + Security live
if (ROOT / "audit_test.py").exists():
    rc = subprocess.run([str(PY_EXE), str(ROOT / "audit_test.py")], cwd=str(ROOT)).returncode
    if rc != 0:
        sys.exit(rc)

DETACHED = 0x00000008
NEW_GROUP = 0x00000200
subprocess.Popen([str(PYW_EXE), str(ROOT / "desktop_app.pyw")], cwd=str(ROOT), creationflags=DETACHED | NEW_GROUP)

deadline = time.time() + 10.0
while time.time() < deadline:
    try:
        with socket.create_connection(("127.0.0.1", 8765), timeout=0.5):
            break
    except OSError:
        time.sleep(0.2)

import requests

home = requests.get("http://127.0.0.1:8765/", timeout=5).text
tok = re.search(r'name="lb-token" content="([^"]+)"', home).group(1)
hdr = {"X-LB-Token": tok}
st = requests.get("http://127.0.0.1:8765/api/onboarding/status", headers=hdr, timeout=5).json()
chk = requests.get("http://127.0.0.1:8765/api/onboarding/system-check", headers=hdr, timeout=5).json()
assert "completed" in st and chk["screen"]["ok"], f"Unexpected wizard status: {st} / {chk}"
print(f"[4/4] WIZARD LIVE CHECK PASSED -> audio: {chk['audio']['label']} | screen: {chk['screen']['label']}")

if (ROOT / "security_audit.py").exists():
    subprocess.run([str(PY_EXE), str(ROOT / "security_audit.py")], cwd=str(ROOT), check=True)

print("Tweak 9 complete!")