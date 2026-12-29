import importlib.util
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
