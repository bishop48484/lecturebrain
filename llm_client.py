import base64
import os
import time
from concurrent.futures import ThreadPoolExecutor, TimeoutError as FutureTimeout
from pathlib import Path

from prompts import SLIDE_OCR_PROMPT

OPENAI_COMPAT_ENDPOINTS = {
    "groq": {
        "url": "https://api.groq.com/openai/v1/chat/completions",
        "env": "GROQ_API_KEY",
        "default_model": "meta-llama/llama-4-scout-17b-16e-instruct",
        "vision": True,
    },
    "deepseek": {
        "url": "https://api.deepseek.com/chat/completions",
        "env": "DEEPSEEK_API_KEY",
        "default_model": "deepseek-chat",
        "vision": False,
    },
    "kimi": {
        "url": "https://api.moonshot.ai/v1/chat/completions",
        "env": "MOONSHOT_API_KEY",
        "default_model": "moonshot-v1-8k",
        "vision": False,
    },
    "openrouter": {
        "url": "https://openrouter.ai/api/v1/chat/completions",
        "env": "OPENROUTER_API_KEY",
        "default_model": "openrouter/free",
        "vision": True,
    },
    "huggingface": {
        "url": "https://router.huggingface.co/v1/chat/completions",
        "env": "HF_TOKEN",
        "default_model": "Qwen/Qwen2.5-VL-72B-Instruct",
        "vision": True,
    },
}


def _fast_thinking_level(model_name: str) -> str:
    m = model_name.lower()
    if any(k in m for k in ("flash-lite", "helium", "3.6-flash")):
        return "MINIMAL"
    return "LOW"


class LLMClient:
    def __init__(self, config: dict):
        self.reload(config)

    def reload(self, config: dict):
        self.config = config
        self.provider_mode = config.get("provider", "hybrid").lower()
        self.cloud_provider = config.get("cloud_provider", "gemini").lower()
        self.api_keys = dict(config.get("api_keys") or {})
        if config.get("gemini_api_key") and not self.api_keys.get("gemini"):
            self.api_keys["gemini"] = config["gemini_api_key"]
        self.cloud_models = dict(config.get("cloud_models") or {})

        self.gemini_primary = self.cloud_models.get("gemini") or config.get("gemini_primary_model", "gemini-flash-lite-latest")
        self.gemini_fallback = config.get("gemini_fallback_model", "gemini-helium")
        self.ollama_url = config.get("ollama_url", "http://127.0.0.1:11434").rstrip("/")
        self.ollama_model = config.get("ollama_model", "qwen3.5:2b")

        self.last_engine_used = "Ready"
        self._cloud_cooldown_until = 0.0
        self._genai_client = None
        self._genai_types = None

    def get_key(self, name: str) -> str:
        val = (self.api_keys.get(name) or "").strip()
        if val:
            return val
        if name == "gemini":
            return (self.config.get("gemini_api_key") or os.environ.get("GEMINI_API_KEY", "")).strip()
        meta = OPENAI_COMPAT_ENDPOINTS.get(name, {})
        return os.environ.get(meta.get("env", ""), "").strip()

    def cloud_supports_vision(self) -> bool:
        if self.cloud_provider == "gemini":
            return True
        meta = OPENAI_COMPAT_ENDPOINTS.get(self.cloud_provider, {})
        if self.cloud_provider == "huggingface":
            m = (self.cloud_models.get("huggingface") or meta.get("default_model", "")).lower()
            return any(k in m for k in ("vl", "vision", "gemma-4", "gemma-3", "llama-4", "pixtral", "internvl"))
        return bool(meta.get("vision", False))

    def extract_slide_text(self, image_paths: list[Path]) -> str:
        """2-stage Vision Bridge: reads slide text/equations for text-only brains like DeepSeek or Kimi."""
        valid = [p for p in image_paths if p.exists()]
        if not valid:
            return ""
        # Try fast Gemini vision first if key is available, else local Ollama GPU
        if self.get_key("gemini"):
            try:
                txt = self._call_gemini("gemini-flash-lite-latest", SLIDE_OCR_PROMPT, "Extract slide content.", valid, timeout=18)
                return "" if txt.upper() == "NONE" else txt
            except Exception:
                pass
        try:
            txt = self._call_ollama(SLIDE_OCR_PROMPT, "Extract slide content.", valid, timeout=35)
            return "" if txt.upper() == "NONE" else txt
        except Exception:
            return ""

    def _ensure_genai(self):
        key = self.get_key("gemini")
        if self._genai_client is None and key:
            from google import genai
            from google.genai import types
            self._genai_client = genai.Client(api_key=key)
            self._genai_types = types

    def _call_gemini(self, model_name: str, system_prompt: str, user_prompt: str, image_paths: list[Path], timeout: int = 35) -> str:
        if not self.get_key("gemini"):
            raise RuntimeError("Gemini API key missing (add it in Settings).")
        self._ensure_genai()
        types = self._genai_types
        contents: list = [user_prompt]
        for img_path in image_paths:
            if img_path.exists():
                contents.append(types.Part.from_bytes(data=img_path.read_bytes(), mime_type="image/jpeg"))

        level = _fast_thinking_level(model_name)

        def _run():
            return self._genai_client.models.generate_content(
                model=model_name,
                contents=contents,
                config=types.GenerateContentConfig(
                    system_instruction=system_prompt,
                    thinking_config=types.ThinkingConfig(thinking_level=level),
                ),
            )

        import random as _lb_gem_retry
        resp = None
        last_exc = None
        for _att in range(3):
            pool = ThreadPoolExecutor(max_workers=1)
            fut = pool.submit(_run)
            try:
                resp = fut.result(timeout=max(timeout, 45))
                pool.shutdown(wait=False)
                last_exc = None
                break
            except FutureTimeout:
                pool.shutdown(wait=False)
                last_exc = RuntimeError(f"{model_name} timed out after {max(timeout, 45)}s")
                if _att < 2:
                    time.sleep(1.3 * (2 ** _att) + _lb_gem_retry.uniform(0.1, 0.4))
                    continue
            except Exception as _ge:
                pool.shutdown(wait=False)
                last_exc = _ge
                _gs = str(_ge).lower()
                if any(k in _gs for k in ("429", "resource_exhausted", "500", "502", "503", "504", "unavailable", "deadline", "temporarily")) and _att < 2:
                    time.sleep(1.5 * (2 ** _att) + _lb_gem_retry.uniform(0.15, 0.55))
                    continue
                raise
        if last_exc is not None:
            raise last_exc

        self._cloud_cooldown_until = 0.0
        self.last_engine_used = f"Gemini ({model_name})"
        return (resp.text or "").strip()

    def _call_openai_compat(self, provider_name: str, system_prompt: str, user_prompt: str, image_paths: list[Path], timeout: int = 45) -> str:
        import requests
        meta = OPENAI_COMPAT_ENDPOINTS.get(provider_name)
        if not meta:
            raise RuntimeError(f"Unknown cloud provider: {provider_name}")
        api_key = self.get_key(provider_name)
        if not api_key:
            raise RuntimeError(f"{provider_name.title()} API key missing (add it in Settings).")

        model = (self.cloud_models.get(provider_name) or meta["default_model"]).strip()
        use_imgs = [p for p in image_paths if p.exists()] if self.cloud_supports_vision() else []

        def _post(with_images: bool):
            if with_images and use_imgs:
                content: list | str = [{"type": "text", "text": user_prompt}]
                for img_path in use_imgs:
                    b64 = base64.b64encode(img_path.read_bytes()).decode("utf-8")
                    content.append({"type": "image_url", "image_url": {"url": f"data:image/jpeg;base64,{b64}"}})
            else:
                content = user_prompt

            headers = {"Authorization": f"Bearer {api_key}", "Content-Type": "application/json"}
            if provider_name == "openrouter":
                headers["HTTP-Referer"] = "http://127.0.0.1:8765"
                headers["X-Title"] = "LectureBrain"

            payload = {
                "model": model,
                "messages": [
                    {"role": "system", "content": system_prompt},
                    {"role": "user", "content": content},
                ],
                "temperature": 0.2,
            }
            return requests.post(meta["url"], headers=headers, json=payload, timeout=timeout)

        r = _post(with_images=True)
        # If chosen model rejects images (e.g., text-only model on OpenRouter/HF), retry cleanly as text
        if r.status_code == 400 and use_imgs:
            r = _post(with_images=False)

        if r.status_code in (402, 429):
            self._cloud_cooldown_until = time.time() + 300
            raise RuntimeError(f"{provider_name.title()} rate/quota limit ({r.status_code})")
        r.raise_for_status()
        data = r.json()
        actual = data.get("model", model)
        self._cloud_cooldown_until = 0.0
        self.last_engine_used = f"{provider_name.title()} ({actual})"
        return (data["choices"][0]["message"]["content"] or "").strip()

    def _call_ollama(self, system_prompt: str, user_prompt: str, image_paths: list[Path], timeout: int = 90) -> str:
        import requests
        b64_images = [base64.b64encode(p.read_bytes()).decode("utf-8") for p in image_paths if p.exists()]
        user_msg: dict = {"role": "user", "content": user_prompt}
        if b64_images:
            user_msg["images"] = b64_images
        payload = {
            "model": self.ollama_model,
            "messages": [{"role": "system", "content": system_prompt}, user_msg],
            "stream": False,
            "think": False,
            "options": {"num_ctx": 8192, "temperature": 0.2},
        }
        try:
            r = requests.post(f"{self.ollama_url}/api/chat", json=payload, timeout=timeout)
            r.raise_for_status()
        except requests.exceptions.ConnectionError:
            raise RuntimeError("Ollama is not running.")
        self.last_engine_used = f"Local Ollama ({self.ollama_model})"
        return r.json().get("message", {}).get("content", "").strip()

    def generate(self, system_prompt: str, user_prompt: str, image_paths: list[Path] | None = None) -> str:
        imgs = image_paths or []
        errors = []
        mode = self.provider_mode

        use_cloud = mode in ("cloud", "gemini", "hybrid")
        if use_cloud and (mode != "hybrid" or time.time() >= self._cloud_cooldown_until):
            if self.cloud_provider == "gemini":
                models = list(dict.fromkeys([self.gemini_primary, self.gemini_fallback]))
                for m in models:
                    try:
                        return self._call_gemini(m, system_prompt, user_prompt, imgs)
                    except Exception as exc:
                        err_str = str(exc)
                        errors.append(f"{m}: {err_str}")
                        if "429" in err_str or "RESOURCE_EXHAUSTED" in err_str.upper():
                            self._cloud_cooldown_until = time.time() + 300
            else:
                try:
                    return self._call_openai_compat(self.cloud_provider, system_prompt, user_prompt, imgs)
                except Exception as exc:
                    errors.append(f"{self.cloud_provider}: {exc}")

        if mode in ("ollama", "hybrid"):
            try:
                return self._call_ollama(system_prompt, user_prompt, imgs)
            except Exception as exc:
                errors.append(f"Ollama: {exc}")

        raise RuntimeError(" | ".join(errors) or "No AI backend configured. Check Settings.")