import threading
from contextlib import closing
import math
import re
import sqlite3
from collections import Counter
from datetime import datetime
from pathlib import Path


def _tokenize(text: str) -> list[str]:
    return [w for w in re.findall(r"[a-zA-Z0-9]+", (text or "").lower()) if len(w) > 2]


class LectureMemory:
    def __init__(
        self,
        session_dir: Path,
        subject: str,
        chapter: str,
        obsidian_copy_path: Path | None = None,
        resume: bool = False,
    ):
        self.session_dir = Path(session_dir)
        self.session_dir.mkdir(parents=True, exist_ok=True)
        (self.session_dir / "images").mkdir(exist_ok=True)

        self.subject = (subject or "").strip() or "General"
        self.chapter = (chapter or "").strip() or "Live Lecture"
        self.obsidian_copy_path = obsidian_copy_path

        self.md_path = self.session_dir / "notes.md"
        self.db_path = self.session_dir / "memory.db"
        self.rolling_brief = ""
        self.total_notes = 0
        self.notes_since_compact = 0
        self._io_lock = threading.Lock()

        self._init_db()

        if resume and self.md_path.exists():
            self._load_existing()
            existing = self.md_path.read_text(encoding="utf-8", errors="ignore")
            has_body = bool(re.sub(r"^\s*#\s+.*$", "", existing, count=1, flags=re.M).strip())
            if has_body:
                banner = f"\n\n---\n\n## Continued Session ({datetime.now().strftime('%d %b %Y')})\n\n"
                with self.md_path.open("a", encoding="utf-8") as f:
                    f.write(banner)
            self._sync_obsidian()
        elif not self.md_path.exists():
            title = f"# {self.subject} | {self.chapter}\n\n"
            self.md_path.write_text(title, encoding="utf-8")
            self._sync_obsidian()
        else:
            self._load_existing()

    def _connect(self):
        conn = sqlite3.connect(str(self.db_path), timeout=15.0, check_same_thread=False)
        conn.execute("PRAGMA busy_timeout=15000")
        return conn

    def _init_db(self):
        with closing(self._connect()) as conn:
            conn.execute("PRAGMA journal_mode=WAL")
            conn.execute(
                """CREATE TABLE IF NOT EXISTS notes (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    ts TEXT,
                    transcript TEXT,
                    markdown TEXT
                )"""
            )
            conn.execute(
                """CREATE TABLE IF NOT EXISTS meta (
                    key TEXT PRIMARY KEY,
                    value TEXT
                )"""
            )
            conn.commit()

    def _load_existing(self):
        with closing(self._connect()) as conn:
            row = conn.execute("SELECT COUNT(*) FROM notes").fetchone()
            self.total_notes = int(row[0]) if row else 0
            b_row = conn.execute("SELECT value FROM meta WHERE key='rolling_brief'").fetchone()
            if b_row and b_row[0]:
                self.rolling_brief = b_row[0]

        if self.total_notes == 0 and self.md_path.exists():
            text = self.md_path.read_text(encoding="utf-8", errors="ignore")
            sections = [s.strip() for s in re.split(r"\n---\n", text) if s.strip()]
            self.total_notes = max(1, len(sections) - 1) if len(sections) > 1 else (1 if "### " in text else 0)
            if not self.rolling_brief:
                self.rolling_brief = text[-1800:]

    def _sync_obsidian(self):
        if self.obsidian_copy_path:
            try:
                self.obsidian_copy_path.parent.mkdir(parents=True, exist_ok=True)
                self.obsidian_copy_path.write_text(self.read_markdown(), encoding="utf-8")
            except Exception:
                pass

    def add_note(self, ts: str, transcript: str, note_md: str, image_rel_paths: list[str] | None = None):
        block = note_md.strip()
        if image_rel_paths:
            imgs = "\n".join(f"![Board](/sessions/{self.session_dir.name}/{rel})" for rel in image_rel_paths)
            block = f"{block}\n\n{imgs}"

        with closing(self._connect()) as conn:
            conn.execute(
                "INSERT INTO notes (ts, transcript, markdown) VALUES (?, ?, ?)",
                (ts, transcript, block),
            )
            conn.commit()

        with self._io_lock:
            with self.md_path.open("a", encoding="utf-8") as f:
                f.write(block + "\n\n---\n\n")

        self.total_notes += 1
        self.notes_since_compact += 1
        self._sync_obsidian()

    def read_markdown(self) -> str:
        if not self.md_path.exists():
            return ""
        return self.md_path.read_text(encoding="utf-8", errors="ignore")

    def save_markdown(self, new_md: str):
        self.md_path.write_text(new_md, encoding="utf-8")
        self._sync_obsidian()

    def get_recent_notes(self, limit: int = 3) -> str:
        with closing(self._connect()) as conn:
            rows = conn.execute(
                "SELECT markdown FROM notes ORDER BY id DESC LIMIT ?", (limit,)
            ).fetchall()
        if rows:
            return "\n\n".join(r[0] for r in reversed(rows))
        raw = self.read_markdown()
        return raw[-2200:] if raw else ""

    def set_brief(self, brief_text: str):
        self.rolling_brief = brief_text.strip()
        self.notes_since_compact = 0
        self._io_lock = threading.Lock()
        with closing(self._connect()) as conn:
            conn.execute(
                "INSERT OR REPLACE INTO meta (key, value) VALUES ('rolling_brief', ?)",
                (self.rolling_brief,),
            )
            conn.commit()

    def retrieve_relevant(self, query: str, top_k: int = 3) -> str:
        q_tokens = Counter(_tokenize(query))
        if not q_tokens:
            return ""
        with closing(self._connect()) as conn:
            rows = conn.execute("SELECT id, transcript, markdown FROM notes").fetchall()
        if not rows:
            return ""

        scored = []
        for _, tr, md in rows:
            doc_tokens = Counter(_tokenize((tr or "") + " " + (md or "")))
            if not doc_tokens:
                continue
            dot = sum(q_tokens[w] * doc_tokens[w] for w in q_tokens if w in doc_tokens)
            if dot <= 0:
                continue
            norm = math.sqrt(sum(v * v for v in q_tokens.values())) * math.sqrt(sum(v * v for v in doc_tokens.values()))
            score = dot / norm if norm else 0.0
            scored.append((score, md))

        scored.sort(key=lambda x: x[0], reverse=True)
        return "\n\n".join(md for _, md in scored[:top_k])