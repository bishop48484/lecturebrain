import logging
import re
import secrets
import time
from collections import defaultdict, deque
from pathlib import Path
from fastapi import Request
from fastapi.responses import JSONResponse
from starlette.middleware.base import BaseHTTPMiddleware

APP_TOKEN = secrets.token_urlsafe(32)
ALLOWED_HOSTS = {"127.0.0.1", "localhost"}
ALLOWED_ORIGINS = {"http://127.0.0.1:8765", "http://localhost:8765"}

PUBLIC_EXACT = {"/", "/auth/callback", "/api/health"}
PUBLIC_PREFIXES = ("/assets/", "/vendor/", "/sessions/")
QUERY_TOKEN_PATHS = {"/api/download", "/api/export-anki"}

MAX_NOTE_BYTES = 512 * 1024  # 500 KB safety cap per chapter

CSP_HEADER = (
    "default-src 'self'; "
    "script-src 'self' 'unsafe-inline' https://cdn.jsdelivr.net; "
    "style-src 'self' 'unsafe-inline' https://fonts.googleapis.com https://cdn.jsdelivr.net; "
    "font-src 'self' https://fonts.gstatic.com https://cdn.jsdelivr.net data:; "
    "img-src 'self' data: https:; "
    "connect-src 'self'; "
    "frame-ancestors 'none'; "
    "base-uri 'self'; "
    "form-action 'self'"
)


def init_optional_sentry(base_dir: Path):
    """Activates Sentry error tracking automatically if sentry_dsn is set in auth_config.json."""
    cfg_path = base_dir / "auth_config.json"
    if not cfg_path.exists():
        return
    try:
        import json
        cfg = json.loads(cfg_path.read_text(encoding="utf-8-sig"))
        dsn = (cfg.get("sentry_dsn") or "").strip()
        if dsn.startswith("https://"):
            import sentry_sdk
            sentry_sdk.init(dsn=dsn, traces_sample_rate=0.1, data_collection={"user_info": False})
            logging.info("Sentry error monitoring active.")
    except Exception:
        pass


def sanitize_markdown(text: str) -> str:
    """Strips dangerous HTML/XSS vectors while preserving clean Markdown, LaTeX, and <mark class='lb-hl'>."""
    if not text:
        return ""
    if len(text.encode("utf-8", errors="ignore")) > MAX_NOTE_BYTES:
        text = text[:MAX_NOTE_BYTES]

    clean = re.sub(r"<\s*(script|iframe|object|embed|form|style|link|meta|base)\b[^>]*>.*?<\s*/\s*\1\s*>", "", text, flags=re.IGNORECASE | re.DOTALL)
    clean = re.sub(r"<\s*(script|iframe|object|embed|form|link|meta|base)\b[^>]*/?\s*>", "", clean, flags=re.IGNORECASE)
    clean = re.sub(r"\bon[a-z]+\s*=\s*(?:\"[^\"]*\"|'[^']*'|[^\s>]+)", "", clean, flags=re.IGNORECASE)
    clean = re.sub(r"javascript\s*:", "", clean, flags=re.IGNORECASE)
    clean = re.sub(r"vbscript\s*:", "", clean, flags=re.IGNORECASE)
    return clean


def mask_secret(val: str) -> str:
    v = (val or "").strip()
    if len(v) <= 8:
        return "*" * len(v) if v else ""
    return v[:4] + "..." + v[-4:]


class SlidingRateLimiter:
    def __init__(self):
        self._hits: dict[str, deque] = defaultdict(deque)

    def allow(self, key: str, max_requests: int, window_seconds: float) -> bool:
        now = time.monotonic()
        dq = self._hits[key]
        cutoff = now - window_seconds
        while dq and dq[0] < cutoff:
            dq.popleft()
        if len(dq) >= max_requests:
            return False
        dq.append(now)
        return True


rate_limiter = SlidingRateLimiter()


class SecurityMiddleware(BaseHTTPMiddleware):
    async def dispatch(self, request: Request, call_next):
        path = request.url.path
        client_ip = request.client.host if request.client else "127.0.0.1"

        # 1. Host Header Guard (blocks DNS rebinding attacks)
        raw_host = (request.headers.get("host") or "").split(":")[0].lower()
        if raw_host and raw_host not in ALLOWED_HOSTS:
            return JSONResponse({"detail": "Invalid Host header"}, status_code=403)

        # 2. Strict Origin Guard (only our authorized frontend can talk to the backend)
        origin = (request.headers.get("origin") or "").rstrip("/").lower()
        if origin and origin not in ALLOWED_ORIGINS:
            return JSONResponse({"detail": "Unauthorized Origin blocked"}, status_code=403)

        # 3. Sliding-Window Rate Limiting (blocks brute-force & request floods)
        if path in ("/api/auth/login", "/api/auth/register"):
            if not rate_limiter.allow(f"auth:{client_ip}", max_requests=10, window_seconds=15.0):
                return JSONResponse(
                    {"ok": False, "error": "Too many attempts. Please wait 15 seconds."},
                    status_code=429,
                    headers={"Retry-After": "15"},
                )
        elif path.startswith("/api/"):
            if not rate_limiter.allow(f"api:{client_ip}", max_requests=600, window_seconds=60.0):
                return JSONResponse(
                    {"detail": "Rate limit exceeded."},
                    status_code=429,
                    headers={"Retry-After": "60"},
                )

        # 4. Authorized Frontend Boot Token (CSRF & cross-site API theft shield)
        is_public = path in PUBLIC_EXACT or any(path.startswith(pref) for pref in PUBLIC_PREFIXES)
        if not is_public and path.startswith("/api/"):
            hdr_token = request.headers.get("x-lb-token", "")
            qry_token = request.query_params.get("token", "") if path in QUERY_TOKEN_PATHS else ""
            if not (secrets.compare_digest(hdr_token, APP_TOKEN) or (qry_token and secrets.compare_digest(qry_token, APP_TOKEN))):
                return JSONResponse({"detail": "Unauthorized client token"}, status_code=403)

        response = await call_next(request)

        # 5. Security Headers on every response
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["X-Frame-Options"] = "DENY"
        response.headers["Referrer-Policy"] = "no-referrer"
        response.headers["Permissions-Policy"] = "camera=(), geolocation=(), microphone=()"
        response.headers["Content-Security-Policy"] = CSP_HEADER
        if path.startswith("/api/"):
            response.headers["Cache-Control"] = "no-store"
        return response