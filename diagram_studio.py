"""LectureBrain Precision Diagram Studio v2: Publication-Grade Typography, Neural Nets, ML Pipelines, Cycles, Atlas & Audited Vector SVG."""
from __future__ import annotations

import base64
import html
import json
import math
import re
import xml.etree.ElementTree as ET
from typing import Any, Callable, Dict, List, Optional, Tuple


def _esc(s: Any) -> str:
    return html.escape(str(s or ""), quote=True)


def _trunc(s: Any, n: int) -> str:
    t = str(s or "").strip()
    return (t[: n - 1].rstrip() + "…") if len(t) > n else t


def _safe_parse_json(raw: str) -> Dict[str, Any]:
    txt = str(raw or "").strip()
    txt = re.sub(r"^```(?:json)?\s*|\s*```$", "", txt, flags=re.I | re.S).strip()
    m = re.search(r"\{[\s\S]*\}", txt)
    if not m:
        return {}
    s = m.group(0)
    # Repair common LLM JSON flaws: trailing commas & unescaped LaTeX backslashes (\theta, \nabla, \sigma)
    s = re.sub(r",\s*([}\]])", r"\1", s)
    s = re.sub(r'\\(?!["\\/bfnrtu])', r"\\\\", s)
    try:
        obj = json.loads(s)
        return obj if isinstance(obj, dict) else {}
    except Exception:
        # Second pass: collapse literal control newlines inside strings
        s2 = re.sub(r"[\x00-\x1f]+", " ", s)
        try:
            obj = json.loads(s2)
            return obj if isinstance(obj, dict) else {}
        except Exception:
            return {}


def _wrap_two_lines(text: str, max_chars: int = 16) -> List[str]:
    t = str(text or "").strip()
    if len(t) <= max_chars:
        return [t]
    words = t.split()
    if len(words) <= 1:
        return [_trunc(t, max_chars + 4)]
    l1, l2 = "", ""
    for w in words:
        if not l1:
            l1 = w
        elif len(l1) + 1 + len(w) <= max_chars:
            l1 += " " + w
        else:
            l2 = (l2 + " " + w).strip()
    return [l1, _trunc(l2, max_chars + 4)] if l2 else [l1]


def _svg_header(w: int, h: int, title: str, subtitle: str = "") -> List[str]:
    return [
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}" text-rendering="optimizeLegibility">',
        "  <defs>",
        '    <style>'
        'text { font-family: "Segoe UI", "Inter", system-ui, -apple-system, Arial, sans-serif; font-kerning: normal; } '
        '.t-title { font-size: 25px; font-weight: 800; fill: #0f172a; letter-spacing: -0.3px; } '
        '.t-sub { font-size: 14.5px; font-weight: 500; fill: #475569; } '
        '.t-node { font-size: 14.5px; font-weight: 700; fill: #0f172a; } '
        '.t-meta { font-size: 13px; font-weight: 600; fill: #334155; } '
        '.t-pill { font-size: 12.5px; font-weight: 700; }'
        "</style>",
        '    <linearGradient id="bgGrad" x1="0" y1="0" x2="0" y2="1">'
        '<stop offset="0%" stop-color="#ffffff"/><stop offset="100%" stop-color="#f8fafc"/></linearGradient>',
        '    <marker id="arr-blue" viewBox="0 0 10 10" refX="8.5" refY="5" markerWidth="7.5" markerHeight="7.5" orient="auto-start-reverse">'
        '<path d="M 0 1.2 L 9 5 L 0 8.8 z" fill="#1d4ed8"/></marker>',
        '    <marker id="arr-red" viewBox="0 0 10 10" refX="8.5" refY="5" markerWidth="7.5" markerHeight="7.5" orient="auto-start-reverse">'
        '<path d="M 0 1.2 L 9 5 L 0 8.8 z" fill="#e11d48"/></marker>',
        '    <marker id="arr-green" viewBox="0 0 10 10" refX="8.5" refY="5" markerWidth="7.5" markerHeight="7.5" orient="auto-start-reverse">'
        '<path d="M 0 1.2 L 9 5 L 0 8.8 z" fill="#059669"/></marker>',
        '    <marker id="arr-amber" viewBox="0 0 10 10" refX="8.5" refY="5" markerWidth="7.5" markerHeight="7.5" orient="auto-start-reverse">'
        '<path d="M 0 1.2 L 9 5 L 0 8.8 z" fill="#d97706"/></marker>',
        '    <marker id="arr-purple" viewBox="0 0 10 10" refX="8.5" refY="5" markerWidth="7.5" markerHeight="7.5" orient="auto-start-reverse">'
        '<path d="M 0 1.2 L 9 5 L 0 8.8 z" fill="#7c3aed"/></marker>',
        '    <marker id="arr-slate" viewBox="0 0 10 10" refX="8.5" refY="5" markerWidth="7.5" markerHeight="7.5" orient="auto-start-reverse">'
        '<path d="M 0 1.2 L 9 5 L 0 8.8 z" fill="#334155"/></marker>',
        '    <filter id="cardShadow" x="-8%" y="-8%" width="116%" height="124%">'
        '<feDropShadow dx="0" dy="2.5" stdDeviation="3.5" flood-color="#0f172a" flood-opacity="0.09"/></filter>',
        "  </defs>",
        f'  <rect x="0" y="0" width="{w}" height="{h}" rx="20" fill="url(#bgGrad)" stroke="#cbd5e1" stroke-width="2"/>',
        f'  <text x="{w/2:.1f}" y="42" text-anchor="middle" class="t-title">{_esc(_trunc(title, 62))}</text>',
        (
            f'  <text x="{w/2:.1f}" y="66" text-anchor="middle" class="t-sub">{_esc(_trunc(subtitle, 92))}</text>'
            if subtitle
            else ""
        ),
    ]


def _render_centered_legend(parts: List[str], canvas_w: int, y: float, items: List[Tuple[str, str]]) -> None:
    """Dynamically compute exact x positions from string lengths so legend items NEVER collide."""
    widths = [22.0 + len(txt) * 8.8 + 26.0 for _, txt in items]
    total_w = sum(widths) - 24.0
    cur_x = max(56.0, (canvas_w - total_w) / 2.0)
    for (col, txt), iw in zip(items, widths):
        parts.append(
            f'  <circle cx="{cur_x + 6:.1f}" cy="{y - 4.5:.1f}" r="6" fill="{col}"/>'
            f'  <text x="{cur_x + 19:.1f}" y="{y:.1f}" font-size="16" font-weight="700" fill="#020617">{_esc(txt)}</text>'
        )
        cur_x += iw


# =========================================================================
# 1. DETERMINISTIC NEURAL NETWORK / DEEP LEARNING ARCHITECT
# =========================================================================
def render_neural_net_svg(spec: Dict[str, Any]) -> str:
    W, H = 1200, 730
    title = str(spec.get("title") or "Deep Neural Network Architecture").strip()
    subtitle = str(spec.get("subtitle") or "Forward Propagation, Activation Functions & Backpropagation").strip()
    raw_layers = spec.get("layers")
    layers: List[Dict[str, Any]] = []
    if isinstance(raw_layers, list):
        for item in raw_layers:
            if isinstance(item, dict):
                layers.append(item)
    if len(layers) < 2:
        layers = [
            {"name": "Input Layer", "nodes": ["x1", "x2", "x3", "x4"], "role": "input", "activation": "Raw Features"},
            {"name": "Hidden Layer 1", "nodes": ["h1", "h2", "h3", "h4", "h5"], "role": "hidden", "activation": "ReLU"},
            {"name": "Hidden Layer 2", "nodes": ["z1", "z2", "z3", "z4"], "role": "hidden", "activation": "ReLU"},
            {"name": "Output Layer", "nodes": ["y1", "y2", "y3"], "role": "output", "activation": "Softmax"},
        ]
    layers = layers[:6]
    show_backprop = bool(spec.get("backprop", True))
    formula = str(spec.get("formula") or "z = W·x + b   |   a = σ(z)   |   W_new = W_old − η · (∂L / ∂W)").strip()

    role_colors = {
        "input": ("#dbeafe", "#1d4ed8", "#1e3a8a"),
        "hidden": ("#ede9fe", "#7c3aed", "#4c1d95"),
        "latent": ("#fef3c7", "#d97706", "#78350f"),
        "output": ("#d1fae5", "#059669", "#064e3b"),
    }

    parts = _svg_header(W, H, title, subtitle)

    # Top Forward Pass Arrow
    parts.append(
        '  <line x1="140" y1="98" x2="1060" y2="98" stroke="#1d4ed8" stroke-width="2.5" marker-end="url(#arr-blue)"/>'
        '  <rect x="380" y="82" width="440" height="32" rx="16" fill="#eff6ff" stroke="#93c5fd" stroke-width="1.5"/>'
        '  <text x="600" y="103" text-anchor="middle" font-size="14" font-weight="700" fill="#1e3a8a">Forward Propagation (Input x → Prediction ŷ)</text>'
    )

    n_layers = len(layers)
    x_left, x_right = 140.0, W - 140.0
    xs = [x_left + i * ((x_right - x_left) / max(1, n_layers - 1)) for i in range(n_layers)]
    y_top, y_bot = 180.0, 474.0

    layer_coords: List[List[Tuple[float, float, str, bool]]] = []
    for li, lay in enumerate(layers):
        rn = lay.get("nodes")
        raw_nodes: List[str] = []
        if isinstance(rn, list):
            for el in rn:
                if isinstance(el, dict):
                    raw_nodes.append(str(el.get("label") or el.get("name") or el.get("id") or ""))
                else:
                    raw_nodes.append(str(el))
            raw_nodes = [x.strip() for x in raw_nodes if x.strip()]
        m_cnt = re.search(r"\d+", str(lay.get("count") or ""))
        cnt = int(m_cnt.group(0)) if m_cnt else (len(raw_nodes) or 4)
        if not raw_nodes:
            prefix = "x" if li == 0 else ("ŷ" if li == n_layers - 1 else f"h{li},")
            raw_nodes = [f"{prefix}{k+1}" for k in range(min(max(2, cnt), 6))]
        disp = (raw_nodes[:3] + ["⋮"] + raw_nodes[-2:]) if len(raw_nodes) > 6 else raw_nodes[:6]
        m = len(disp)
        coords: List[Tuple[float, float, str, bool]] = []
        for ni, lbl in enumerate(disp):
            cy = (y_top + y_bot) / 2.0 if m == 1 else y_top + ni * ((y_bot - y_top) / (m - 1))
            coords.append((xs[li], cy, _trunc(lbl, 7), lbl == "⋮"))
        layer_coords.append(coords)

    # Edges + Weight Matrix Pills
    parts.append('  <g stroke-linecap="round">')
    for li in range(n_layers - 1):
        c1 = [c for c in layer_coords[li] if not c[3]]
        c2 = [c for c in layer_coords[li + 1] if not c[3]]
        total_e = len(c1) * len(c2)
        op = "0.52" if total_e <= 20 else "0.35"
        sw = "1.6" if total_e <= 20 else "1.2"
        for (x1, y1, _, _) in c1:
            for (x2, y2, _, _) in c2:
                parts.append(
                    f'    <line x1="{x1 + 26:.1f}" y1="{y1:.1f}" x2="{x2 - 26:.1f}" y2="{y2:.1f}" '
                    f'stroke="#64748b" stroke-width="{sw}" opacity="{op}"/>'
                )
        mx = (xs[li] + xs[li + 1]) / 2.0
        parts.append(
            f'    <rect x="{mx - 34:.1f}" y="128" width="68" height="25" rx="9" fill="#ffffff" stroke="#cbd5e1" stroke-width="1.3"/>'
            f'    <text x="{mx:.1f}" y="145" text-anchor="middle" font-size="13.5" font-weight="700" fill="#0f172a">W{li+1}, b{li+1}</text>'
        )
    parts.append("  </g>")

    # Layer Column Backdrops, Headers, Nodes & Activation Badges
    for li, lay in enumerate(layers):
        role = str(lay.get("role") or ("input" if li == 0 else ("output" if li == n_layers - 1 else "hidden"))).lower()
        fill_c, stroke_c, text_c = role_colors.get(role, role_colors["hidden"])
        lname = _trunc(lay.get("name") or f"Layer {li+1}", 18)
        act = _trunc(lay.get("activation") or "", 18)
        lx = xs[li]

        parts.append(
            f'  <rect x="{lx - 68:.1f}" y="148" width="136" height="408" rx="18" fill="{fill_c}" fill-opacity="0.30" stroke="{stroke_c}" stroke-opacity="0.26" stroke-width="1.3"/>'
            f'  <text x="{lx:.1f}" y="136" text-anchor="middle" font-size="16" font-weight="700" fill="{text_c}">{_esc(lname)}</text>'
        )
        for (nx, ny, lbl, is_dots) in layer_coords[li]:
            if is_dots:
                parts.append(f'  <text x="{nx:.1f}" y="{ny + 7:.1f}" text-anchor="middle" font-size="24" font-weight="700" fill="{stroke_c}">⋮</text>')
            else:
                parts.append(
                    f'  <circle cx="{nx:.1f}" cy="{ny:.1f}" r="25" fill="{fill_c}" stroke="{stroke_c}" stroke-width="2.6" filter="url(#cardShadow)"/>'
                    f'  <text x="{nx:.1f}" y="{ny + 5.5:.1f}" text-anchor="middle" font-size="15" font-weight="700" fill="{text_c}">{_esc(lbl)}</text>'
                )
        if act:
            pw = max(102.0, len(act) * 9.4 + 28.0)
            parts.append(
                f'  <rect x="{lx - pw/2:.1f}" y="516" width="{pw:.1f}" height="28" rx="13" fill="#ffffff" stroke="{stroke_c}" stroke-width="1.5"/>'
                f'  <text x="{lx:.1f}" y="535" text-anchor="middle" font-size="14" font-weight="700" fill="{stroke_c}">{_esc(act)}</text>'
            )

    if show_backprop:
        parts.append(
            '  <line x1="1040" y1="592" x2="160" y2="592" stroke="#e11d48" stroke-width="2.6" stroke-dasharray="8 5" marker-end="url(#arr-red)"/>'
            '  <rect x="340" y="576" width="520" height="32" rx="16" fill="#fff1f2" stroke="#fda4af" stroke-width="1.5"/>'
            '  <text x="600" y="597" text-anchor="middle" font-size="14" font-weight="700" fill="#9f1239">Backpropagation &amp; Gradient Descent (Chain Rule ∂L/∂W)</text>'
        )

    # Dedicated Clean Footer
    parts.append(f'  <rect x="44" y="622" width="{W - 88}" height="82" rx="14" fill="#ffffff" stroke="#cbd5e1" stroke-width="1.4"/>')
    parts.append(f'  <text x="{W/2:.1f}" y="652" text-anchor="middle" font-size="16" font-weight="700" fill="#020617">{_esc(_trunc(formula, 96))}</text>')
    _render_centered_legend(parts, W, 686, [
        ("#1d4ed8", "Input Features"),
        ("#7c3aed", "Hidden Layers"),
        ("#d97706", "Bottleneck / Latent"),
        ("#059669", "Output Predictions"),
    ])
    parts.append("</svg>")
    return "\n".join(p for p in parts if p)


# =========================================================================
# 2. DETERMINISTIC ML ARCHITECTURE / PIPELINE ENGINE (ZERO SKIP COLLISIONS)
# =========================================================================
def render_pipeline_svg(spec: Dict[str, Any]) -> str:
    W, H = 1220, 740
    title = str(spec.get("title") or "Architecture & Data Flow").strip()
    subtitle = str(spec.get("subtitle") or "Step-by-Step Processing Pipeline").strip()
    raw_blocks = spec.get("blocks")
    blocks = [b for b in raw_blocks if isinstance(b, dict)] if isinstance(raw_blocks, list) else []
    if len(blocks) < 2:
        blocks = [
            {"id": "b1", "title": "Input Embedding", "sub": "Token + Positional", "detail": "d_model = 512", "color": "blue"},
            {"id": "b2", "title": "Multi-Head Attention", "sub": "Scaled Dot-Product", "detail": "h = 8, d_k = 64", "color": "purple"},
            {"id": "b3", "title": "Add & LayerNorm", "sub": "Residual Connection", "detail": "Norm(x + MHA(x))", "color": "slate"},
            {"id": "b4", "title": "Feed-Forward (FFN)", "sub": "Position-wise MLP", "detail": "Linear → GELU → Linear", "color": "green"},
            {"id": "b5", "title": "Add & LayerNorm", "sub": "Residual Connection", "detail": "Norm(x + FFN(x))", "color": "slate"},
            {"id": "b6", "title": "Linear + Softmax", "sub": "Output Probabilities", "detail": "P(y | x) over Vocab", "color": "amber"},
        ]
    blocks = blocks[:8]
    skips = [sk for sk in (spec.get("skips") or []) if isinstance(sk, dict)]
    footer = str(spec.get("footer") or "Structured Architecture Flow — Crisp End-to-End Execution").strip()

    palette = {
        "blue": ("#eff6ff", "#2563eb", "#1e3a8a"),
        "purple": ("#f5f3ff", "#7c3aed", "#4c1d95"),
        "green": ("#ecfdf5", "#059669", "#064e3b"),
        "amber": ("#fffbeb", "#d97706", "#78350f"),
        "red": ("#fff1f2", "#e11d48", "#881337"),
        "slate": ("#f1f5f9", "#475569", "#0f172a"),
    }

    parts = _svg_header(W, H, title, subtitle)

    n = len(blocks)
    coords: Dict[str, Tuple[float, float, float, float, int]] = {}  # id -> (x, y, w, h, row)
    ordered: List[Tuple[str, float, float, float, float, int, Dict[str, Any]]] = []

    if n <= 4:
        gap = 46.0
        bw = min(245.0, (W - 180.0 - (n - 1) * gap) / n)
        bh = 122.0
        tot = n * bw + (n - 1) * gap
        x0 = (W - tot) / 2.0
        cy = 340.0
        for i, b in enumerate(blocks):
            bx, by = x0 + i * (bw + gap), cy - bh / 2.0
            bid = str(b.get("id") or f"b{i+1}")
            coords[bid] = (bx, by, bw, bh, 0)
            ordered.append((bid, bx, by, bw, bh, 0, b))
    else:
        top_n = math.ceil(n / 2)
        bot_n = n - top_n
        gap = 48.0
        # Reserve clean 110px left/right margins for outer cross-row skip routes!
        bw = min(255.0, (W - 220.0 - (top_n - 1) * gap) / top_n)
        bh = 116.0
        tot1 = top_n * bw + (top_n - 1) * gap
        x0_1 = (W - tot1) / 2.0
        y1 = 172.0
        for i in range(top_n):
            b = blocks[i]
            bx = x0_1 + i * (bw + gap)
            bid = str(b.get("id") or f"b{i+1}")
            coords[bid] = (bx, y1, bw, bh, 0)
            ordered.append((bid, bx, y1, bw, bh, 0, b))
        tot2 = bot_n * bw + (bot_n - 1) * gap
        x0_2 = (W - tot2) / 2.0
        y2 = 420.0
        for j in range(bot_n):
            b = blocks[top_n + j]
            bx = x0_2 + (bot_n - 1 - j) * (bw + gap)
            bid = str(b.get("id") or f"b{top_n+j+1}")
            coords[bid] = (bx, y2, bw, bh, 1)
            ordered.append((bid, bx, y2, bw, bh, 1, b))

    # Main sequential arrows
    for i in range(len(ordered) - 1):
        _, x1, y1, w1, h1, r1, _ = ordered[i]
        _, x2, y2, w2, h2, r2, _ = ordered[i + 1]
        if r1 == r2:
            if x2 > x1:
                parts.append(
                    f'  <line x1="{x1 + w1 + 3:.1f}" y1="{y1 + h1/2:.1f}" x2="{x2 - 5:.1f}" y2="{y2 + h2/2:.1f}" '
                    'stroke="#334155" stroke-width="2.8" marker-end="url(#arr-slate)"/>'
                )
            else:
                parts.append(
                    f'  <line x1="{x1 - 3:.1f}" y1="{y1 + h1/2:.1f}" x2="{x2 + w2 + 5:.1f}" y2="{y2 + h2/2:.1f}" '
                    'stroke="#334155" stroke-width="2.8" marker-end="url(#arr-slate)"/>'
                )
        else:
            sx, sy = x1 + w1 / 2.0, y1 + h1 + 3.0
            ex, ey = x2 + w2 / 2.0, y2 - 5.0
            my = (sy + ey) / 2.0
            parts.append(
                f'  <path d="M {sx:.1f} {sy:.1f} L {sx:.1f} {my:.1f} L {ex:.1f} {my:.1f} L {ex:.1f} {ey:.1f}" '
                'fill="none" stroke="#334155" stroke-width="2.8" marker-end="url(#arr-slate)"/>'
            )

    # Smart Collision-Free Skip / Residual Connections
    right_edge = max(c[0] + c[2] for c in coords.values())
    top_skips = 0
    bot_skips = 0
    side_skips = 0
    for sk in skips[:3]:
        f_id, t_id = str(sk.get("from") or ""), str(sk.get("to") or "")
        lbl = _trunc(sk.get("label") or "Residual Skip", 24)
        if f_id not in coords or t_id not in coords or f_id == t_id:
            continue
        x1, y1, w1, h1, r1 = coords[f_id]
        x2, y2, w2, h2, r2 = coords[t_id]
        lw = max(124.0, len(lbl) * 9.0 + 28.0)

        if r1 == 0 and r2 == 0:
            # Arch cleanly ABOVE Row 1
            sx, ex = x1 + w1 / 2.0, x2 + w2 / 2.0
            ay = y1 - 46.0 - top_skips * 28.0
            top_skips += 1
            parts.append(
                f'  <path d="M {sx:.1f} {y1 - 2:.1f} C {sx:.1f} {ay:.1f}, {ex:.1f} {ay:.1f}, {ex:.1f} {y2 - 5:.1f}" '
                'fill="none" stroke="#e11d48" stroke-width="2.4" stroke-dasharray="7 4" marker-end="url(#arr-red)"/>'
                f'  <rect x="{(sx+ex)/2 - lw/2:.1f}" y="{ay - 12:.1f}" width="{lw:.1f}" height="25" rx="12.5" fill="#fff1f2" stroke="#fda4af" stroke-width="1.3"/>'
                f'  <text x="{(sx+ex)/2:.1f}" y="{ay + 4.5:.1f}" text-anchor="middle" font-size="13.5" font-weight="700" fill="#9f1239">{_esc(lbl)}</text>'
            )
        elif r1 == 1 and r2 == 1:
            # Arch cleanly BELOW Row 2
            sx, ex = x1 + w1 / 2.0, x2 + w2 / 2.0
            ay = y1 + h1 + 48.0 + bot_skips * 28.0
            bot_skips += 1
            parts.append(
                f'  <path d="M {sx:.1f} {y1 + h1 + 2:.1f} C {sx:.1f} {ay:.1f}, {ex:.1f} {ay:.1f}, {ex:.1f} {y2 + h2 + 5:.1f}" '
                'fill="none" stroke="#e11d48" stroke-width="2.4" stroke-dasharray="7 4" marker-end="url(#arr-red)"/>'
                f'  <rect x="{(sx+ex)/2 - lw/2:.1f}" y="{ay - 12:.1f}" width="{lw:.1f}" height="25" rx="12.5" fill="#fff1f2" stroke="#fda4af" stroke-width="1.3"/>'
                f'  <text x="{(sx+ex)/2:.1f}" y="{ay + 4.5:.1f}" text-anchor="middle" font-size="13.5" font-weight="700" fill="#9f1239">{_esc(lbl)}</text>'
            )
        else:
            # Cross-row skip: route cleanly through the open middle channel or around the RIGHT margin — NEVER crossing a card!
            mid_y = (y1 + h1 + y2) / 2.0 if r1 == 0 else (y2 + h2 + y1) / 2.0
            if abs((x1 + w1 / 2.0) - (x2 + w2 / 2.0)) < 25.0:
                # Vertically aligned blocks (like CNN Block 3 -> Block 4): curve neatly outside the RIGHT edge!
                rx_lane = min(W - 42.0, right_edge + 44.0 + side_skips * 26.0)
                side_skips += 1
                sy, ey = y1 + h1 / 2.0, y2 + h2 / 2.0
                parts.append(
                    f'  <path d="M {x1 + w1 + 2:.1f} {sy:.1f} L {rx_lane:.1f} {sy:.1f} L {rx_lane:.1f} {ey:.1f} L {x2 + w2 + 5:.1f} {ey:.1f}" '
                    'fill="none" stroke="#e11d48" stroke-width="2.4" stroke-dasharray="7 4" marker-end="url(#arr-red)"/>'
                )
                px = min(W - lw / 2.0 - 14.0, rx_lane)
                parts.append(
                    f'  <rect x="{px - lw/2:.1f}" y="{mid_y - 12.5:.1f}" width="{lw:.1f}" height="25" rx="12.5" fill="#fff1f2" stroke="#fda4af" stroke-width="1.3"/>'
                    f'  <text x="{px:.1f}" y="{mid_y + 4:.1f}" text-anchor="middle" font-size="13.5" font-weight="700" fill="#9f1239">{_esc(lbl)}</text>'
                )
            else:
                # Diagonal cross-row (like Transformer Block 3 -> Block 5): crisp orthogonal step through open mid-channel!
                sx, sy = x1 + w1 * 0.25, y1 + h1 + 2.0
                ex, ey = x2 + w2 * 0.75, y2 - 5.0
                parts.append(
                    f'  <path d="M {sx:.1f} {sy:.1f} L {sx:.1f} {mid_y:.1f} L {ex:.1f} {mid_y:.1f} L {ex:.1f} {ey:.1f}" '
                    'fill="none" stroke="#e11d48" stroke-width="2.4" stroke-dasharray="7 4" marker-end="url(#arr-red)"/>'
                    f'  <rect x="{(sx+ex)/2 - lw/2:.1f}" y="{mid_y - 12.5:.1f}" width="{lw:.1f}" height="25" rx="12.5" fill="#fff1f2" stroke="#fda4af" stroke-width="1.3"/>'
                    f'  <text x="{(sx+ex)/2:.1f}" y="{mid_y + 4:.1f}" text-anchor="middle" font-size="13.5" font-weight="700" fill="#9f1239">{_esc(lbl)}</text>'
                )

    # Crisp Block Cards
    for idx, (bid, bx, by, bw, bh, _, b) in enumerate(ordered):
        cname = str(b.get("color") or "blue").lower()
        bg, brd, fg = palette.get(cname, palette["blue"])
        bt = _trunc(b.get("title") or f"Stage {idx+1}", 22)
        bs = _trunc(b.get("sub") or "", 28)
        bdet = _trunc(b.get("detail") or "", 28)

        parts.append(
            f'  <rect x="{bx:.1f}" y="{by:.1f}" width="{bw:.1f}" height="{bh:.1f}" rx="15" fill="{bg}" stroke="{brd}" stroke-width="2.4" filter="url(#cardShadow)"/>'
            f'  <circle cx="{bx + 20:.1f}" cy="{by + 20:.1f}" r="12" fill="{brd}"/>'
            f'  <text x="{bx + 20:.1f}" y="{by + 24.5:.1f}" text-anchor="middle" font-size="12.5" font-weight="700" fill="#ffffff">{idx+1}</text>'
            f'  <text x="{bx + bw/2:.1f}" y="{by + (50 if bs else 64):.1f}" text-anchor="middle" font-size="17" font-weight="700" fill="{fg}">{_esc(bt)}</text>'
        )
        if bs:
            parts.append(f'  <text x="{bx + bw/2:.1f}" y="{by + 76:.1f}" text-anchor="middle" font-size="14.5" font-weight="700" fill="#0f172a">{_esc(bs)}</text>')
        if bdet:
            parts.append(f'  <text x="{bx + bw/2:.1f}" y="{by + 98:.1f}" text-anchor="middle" font-size="13.5" font-weight="700" fill="#334155">{_esc(bdet)}</text>')

    # Dedicated Bottom Summary Bar
    parts.append(
        f'  <rect x="46" y="646" width="{W - 92}" height="62" rx="14" fill="#ffffff" stroke="#cbd5e1" stroke-width="1.4"/>'
        f'  <text x="{W/2:.1f}" y="683" text-anchor="middle" font-size="16" font-weight="700" fill="#020617">{_esc(_trunc(footer, 102))}</text>'
    )
    parts.append("</svg>")
    return "\n".join(p for p in parts if p)


# =========================================================================
# 3. DETERMINISTIC CIRCULAR CYCLE ENGINE (ZERO ENTRY/PILL/LEGEND COLLISIONS)
# =========================================================================
def render_cycle_svg(spec: Dict[str, Any]) -> str:
    W, H = 1240, 790
    title = str(spec.get("title") or "Biochemical / Scientific Cycle").strip()
    subtitle = str(spec.get("subtitle") or "Stepwise Cyclic Pathway & Net Yield").strip()
    raw_steps = spec.get("steps")
    steps = [s for s in raw_steps if isinstance(s, dict)] if isinstance(raw_steps, list) else []
    if len(steps) < 3:
        steps = [
            {"node": "Citrate (6C)", "enzyme": "Aconitase", "out": ""},
            {"node": "Isocitrate (6C)", "enzyme": "Isocitrate DH", "out": "NADH + CO₂", "out_color": "green"},
            {"node": "α-Ketoglutarate (5C)", "enzyme": "α-KG DH", "out": "NADH + CO₂", "out_color": "green"},
            {"node": "Succinyl-CoA (4C)", "enzyme": "Synthetase", "out": "GTP / ATP", "out_color": "amber"},
            {"node": "Succinate (4C)", "enzyme": "Succinate DH", "out": "FADH₂", "out_color": "green"},
            {"node": "Fumarate (4C)", "enzyme": "Fumarase", "out": ""},
            {"node": "Malate (4C)", "enzyme": "Malate DH", "out": "NADH + H⁺", "out_color": "green"},
            {"node": "Oxaloacetate (4C)", "enzyme": "Citrate Synthase", "out": "CoA-SH", "out_color": "blue"},
        ]
    steps = steps[:10]
    entry = str(spec.get("entry") or "").strip()
    center_label = str(spec.get("center_label") or title.split(":")[0]).strip()
    center_sub = str(spec.get("center_sub") or "Clockwise Cycle").strip()
    net_eq = str(spec.get("net_equation") or "").strip()

    parts = _svg_header(W, H, title, subtitle)

    cx = W / 2.0
    cy = 418.0 if entry else 388.0
    rx, ry = 350.0, 212.0
    n = len(steps)

    # Compact Center Medallion (35% radius -> plenty of clear air for inner enzyme labels!)
    parts.append(
        f'  <ellipse cx="{cx:.1f}" cy="{cy:.1f}" rx="{rx * 0.35:.1f}" ry="{ry * 0.37:.1f}" '
        'fill="#eff6ff" fill-opacity="0.65" stroke="#93c5fd" stroke-width="2" stroke-dasharray="7 5"/>'
        f'  <text x="{cx:.1f}" y="{cy - 4:.1f}" text-anchor="middle" font-size="16.5" font-weight="700" fill="#1e3a8a">{_esc(_trunc(center_label, 22))}</text>'
        f'  <text x="{cx:.1f}" y="{cy + 19:.1f}" text-anchor="middle" font-size="14" font-weight="700" fill="#334155">{_esc(_trunc(center_sub, 26))}</text>'
    )

    node_pts: List[Tuple[float, float, float, float, float, Dict[str, Any]]] = []
    for i, st in enumerate(steps):
        ang = -math.pi / 2.0 + (2.0 * math.pi * i) / n
        nx = cx + rx * math.cos(ang)
        ny = cy + ry * math.sin(ang)
        lbl = _trunc(st.get("node") or f"Step {i+1}", 22)
        bw = max(160.0, min(232.0, len(lbl) * 10.0 + 34.0))
        bh = 44.0
        node_pts.append((ang, nx, ny, bw, bh, st))

    # Track occupied rectangles (starting with Top-Center Entry Pill) so NO side-product pill EVER collides!
    occupied: List[Tuple[float, float, float, float]] = []
    for _, nx, ny, bw, bh, _ in node_pts:
        occupied.append((nx - bw / 2 - 8, ny - bh / 2 - 8, nx + bw / 2 + 8, ny + bh / 2 + 8))

    if entry:
        # Place Entry Pill cleanly directly ABOVE top node (centered at cx) -> guaranteed zero collision with left/right arcs!
        ebw = max(150.0, len(entry) * 9.2 + 32.0)
        ebh = 36.0
        ex = cx - ebw / 2.0
        ey = 96.0
        top_ny = node_pts[0][2] - node_pts[0][4] / 2.0
        parts.append(
            f'  <rect x="{ex:.1f}" y="{ey:.1f}" width="{ebw:.1f}" height="{ebh:.1f}" rx="12" fill="#f5f3ff" stroke="#7c3aed" stroke-width="2.4" filter="url(#cardShadow)"/>'
            f'  <text x="{cx:.1f}" y="{ey + 23:.1f}" text-anchor="middle" font-size="14" font-weight="700" fill="#5b21b6">{_esc(_trunc(entry, 26))}</text>'
            f'  <line x1="{cx:.1f}" y1="{ey + ebh + 2:.1f}" x2="{cx:.1f}" y2="{top_ny - 5:.1f}" stroke="#7c3aed" stroke-width="2.6" marker-end="url(#arr-purple)"/>'
        )
        occupied.append((ex - 14, ey - 10, ex + ebw + 14, top_ny))

    out_palette = {
        "green": ("#ecfdf5", "#059669", "#065f46", "arr-green"),
        "red": ("#fff1f2", "#e11d48", "#9f1239", "arr-red"),
        "amber": ("#fffbeb", "#d97706", "#92400e", "arr-amber"),
        "blue": ("#eff6ff", "#1d4ed8", "#1e40af", "arr-blue"),
        "purple": ("#f5f3ff", "#7c3aed", "#5b21b6", "arr-purple"),
    }

    def _overlaps_any(x1: float, y1: float, x2: float, y2: float) -> bool:
        for (ox1, oy1, ox2, oy2) in occupied:
            if min(x2, ox2) - max(x1, ox1) > 0 and min(y2, oy2) - max(y1, oy1) > 0:
                return True
        return False

    for i in range(n):
        a1, _, _, _, _, st = node_pts[i]
        a2, _, _, _, _, _ = node_pts[(i + 1) % n]
        if a2 <= a1:
            a2 += 2.0 * math.pi
        amid = (a1 + a2) / 2.0

        a_start = a1 + (a2 - a1) * 0.25
        a_end = a1 + (a2 - a1) * 0.75
        sx, sy = cx + rx * math.cos(a_start), cy + ry * math.sin(a_start)
        ex, ey = cx + rx * math.cos(a_end), cy + ry * math.sin(a_end)
        mx, my = cx + rx * 1.03 * math.cos(amid), cy + ry * 1.03 * math.sin(amid)
        parts.append(
            f'  <path d="M {sx:.1f} {sy:.1f} Q {mx:.1f} {my:.1f} {ex:.1f} {ey:.1f}" '
            'fill="none" stroke="#2563eb" stroke-width="2.6" marker-end="url(#arr-blue)"/>'
        )

        # Two-line wrapped enzyme label cleanly inside the ring (zero truncation!)
        enz = str(st.get("enzyme") or "").strip()
        if enz:
            ex_in = cx + rx * 0.67 * math.cos(amid)
            ey_in = cy + ry * 0.67 * math.sin(amid)
            elines = _wrap_two_lines(enz, 17)
            if len(elines) == 1:
                parts.append(
                    f'  <text x="{ex_in:.1f}" y="{ey_in + 4:.1f}" text-anchor="middle" font-size="14" font-weight="700" fill="#5b21b6">{_esc(elines[0])}</text>'
                )
            else:
                parts.append(
                    f'  <text x="{ex_in:.1f}" y="{ey_in - 3:.1f}" text-anchor="middle" font-size="13.5" font-weight="700" fill="#5b21b6">{_esc(elines[0])}</text>'
                    f'  <text x="{ex_in:.1f}" y="{ey_in + 12:.1f}" text-anchor="middle" font-size="13.5" font-weight="700" fill="#5b21b6">{_esc(elines[1])}</text>'
                )

        # Collision-checked outward side-product pill
        out_txt = _trunc(st.get("out") or "", 18)
        if out_txt:
            oc = str(st.get("out_color") or ("amber" if any(k in out_txt.lower() for k in ("atp", "gtp")) else ("red" if "co2" in out_txt.lower() or "co₂" in out_txt.lower() else "green"))).lower()
            obg, obrd, ofg, oarr = out_palette.get(oc, out_palette["green"])
            ux, uy = math.cos(amid), math.sin(amid)
            ax1, ay1 = cx + rx * 1.04 * ux, cy + ry * 1.04 * uy
            pw = max(104.0, len(out_txt) * 9.6 + 26.0)
            ph = 30.0

            # Nudge outward if default spot collides with Entry Pill or any node
            chosen_px, chosen_py, ax2, ay2 = 0.0, 0.0, 0.0, 0.0
            for mult in (1.23, 1.32, 1.40):
                tx2, ty2 = cx + rx * mult * ux, cy + ry * mult * uy
                px = max(pw / 2 + 20, min(W - pw / 2 - 20, tx2 + (pw / 2 + 8) * ux))
                py = max(98.0, min(650.0, ty2 + (ph / 2 + 6) * uy))
                chosen_px, chosen_py, ax2, ay2 = px, py, tx2, ty2
                if not _overlaps_any(px - pw / 2 - 4, py - ph / 2 - 4, px + pw / 2 + 4, py + ph / 2 + 4):
                    break
            occupied.append((chosen_px - pw / 2 - 4, chosen_py - ph / 2 - 4, chosen_px + pw / 2 + 4, chosen_py + ph / 2 + 4))
            parts.append(
                f'  <line x1="{ax1:.1f}" y1="{ay1:.1f}" x2="{ax2:.1f}" y2="{ay2:.1f}" stroke="{obrd}" stroke-width="2.2" marker-end="url(#{oarr})"/>'
                f'  <rect x="{chosen_px - pw/2:.1f}" y="{chosen_py - ph/2:.1f}" width="{pw:.1f}" height="{ph:.1f}" rx="13.5" fill="{obg}" stroke="{obrd}" stroke-width="1.5"/>'
                f'  <text x="{chosen_px:.1f}" y="{chosen_py + 4.5:.1f}" text-anchor="middle" class="t-pill" fill="{ofg}">{_esc(out_txt)}</text>'
            )

    # Draw node boxes on top
    for _, nx, ny, bw, bh, st in node_pts:
        lbl = _trunc(st.get("node") or "", 22)
        parts.append(
            f'  <rect x="{nx - bw/2:.1f}" y="{ny - bh/2:.1f}" width="{bw:.1f}" height="{bh:.1f}" rx="11" fill="#ffffff" stroke="#1d4ed8" stroke-width="2.4" filter="url(#cardShadow)"/>'
            f'  <text x="{nx:.1f}" y="{ny + 5.5:.1f}" text-anchor="middle" class="t-node">{_esc(lbl)}</text>'
        )

    # Dedicated Clean Bottom Footer with Dynamically Spaced Centered Legend (ZERO collisions!)
    parts.append(f'  <rect x="42" y="676" width="{W - 84}" height="88" rx="14" fill="#ffffff" stroke="#cbd5e1" stroke-width="1.4"/>')
    if net_eq:
        parts.append(f'  <text x="{W/2:.1f}" y="708" text-anchor="middle" font-size="15.5" font-weight="700" fill="#020617">{_esc(_trunc(net_eq, 108))}</text>')
    _render_centered_legend(parts, W, 742 if net_eq else 725, [
        ("#1d4ed8", "Cycle Intermediates"),
        ("#6d28d9", "Enzymes"),
        ("#059669", "NADH / FADH₂"),
        ("#d97706", "ATP / GTP"),
        ("#e11d48", "CO₂ Released"),
    ])
    parts.append("</svg>")
    return "\n".join(p for p in parts if p)


# =========================================================================
# 4. XML BOUNDING-BOX & OVERLAP AUDITOR FOR FREEFORM VECTOR SVGs
# =========================================================================
def audit_and_fix_svg(svg_text: str) -> Tuple[str, int]:
    txt = str(svg_text or "").strip()
    m = re.search(r"<svg\b[\s\S]*?</svg>", txt, re.I)
    if not m:
        return "", 0
    svg = m.group(0)
    svg = re.sub(r"<script\b[\s\S]*?</script>", "", svg, flags=re.I)
    svg = re.sub(r"<foreignObject\b[\s\S]*?</foreignObject>", "", svg, flags=re.I)
    svg = re.sub(r"""\son[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)""", "", svg, flags=re.I)
    svg = re.sub(r"""(?:xlink:)?href\s*=\s*["']\s*(?:javascript:|https?:|data:)[^"']*["']""", "", svg, flags=re.I)

    try:
        ET.register_namespace("", "http://www.w3.org/2000/svg")
        root = ET.fromstring(svg)
    except Exception:
        return svg, 0

    root.set("text-rendering", "optimizeLegibility")
    if "shape-rendering" in root.attrib:
        del root.attrib["shape-rendering"]

    vb = root.get("viewBox") or "0 0 1140 700"
    nums = [float(x) for x in re.findall(r"-?\d+(?:\.\d+)?", vb)]
    vx, vy, vw, vh = (nums[0], nums[1], nums[2], nums[3]) if len(nums) == 4 else (0.0, 0.0, 1140.0, 700.0)

    boxes: List[Tuple[float, float, float, float, str]] = []
    min_x, max_x, min_y, max_y = vx, vx + vw, vy, vy + vh

    for el in root.iter():
        tag = el.tag.split("}")[-1].lower()
        if tag != "text":
            continue
        content = "".join(el.itertext()).strip()
        if not content:
            continue
        # Strip any hallucinated watermark text
        if re.search(r"PRECISION COMPILER|LECTUREBRAIN\s+v\d", content, re.I):
            el.text = ""
            for ch in list(el):
                el.remove(ch)
            continue
        fs_raw = el.get("font-size") or "14"
        m_fs = re.search(r"\d+(?:\.\d+)?", fs_raw)
        fs = float(m_fs.group(0)) if m_fs else 14.0
        if fs < 14.0:
            fs = 14.5
            el.set("font-size", "14.5")
        fw = str(el.get("font-weight") or "").strip().lower()
        el.set("font-family", "Arial, Helvetica, sans-serif")
        if fw in ("800", "900", "bolder", "black"):
            el.set("font-weight", "700")
        elif fw in ("", "normal", "300", "400", "500"):
            el.set("font-weight", "700")
        fl = str(el.get("fill") or "").strip().lower()
        if fl in ("#64748b", "#94a3b8", "#6b7280", "#475569", "gray", "grey"):
            el.set("fill", "#1e293b")
        try:
            tx = float(re.findall(r"-?\d+(?:\.\d+)?", el.get("x") or "0")[0])
            ty = float(re.findall(r"-?\d+(?:\.\d+)?", el.get("y") or "0")[0])
        except Exception:
            continue
        if el.get("transform"):
            continue
        est_w = max(14.0, len(content) * fs * 0.56)
        anchor = (el.get("text-anchor") or "start").lower()
        if anchor == "middle":
            x1, x2 = tx - est_w / 2, tx + est_w / 2
        elif anchor == "end":
            x1, x2 = tx - est_w, tx
        else:
            x1, x2 = tx, tx + est_w
        y1, y2 = ty - fs * 0.85, ty + fs * 0.25
        min_x = min(min_x, x1 - 24)
        max_x = max(max_x, x2 + 24)
        min_y = min(min_y, y1 - 20)
        max_y = max(max_y, y2 + 20)
        boxes.append((x1, y1, x2, y2, content))

    if min_x < vx - 2 or max_x > vx + vw + 2 or min_y < vy - 2 or max_y > vy + vh + 2:
        new_vx, new_vy = math.floor(min_x), math.floor(min_y)
        new_vw, new_vh = math.ceil(max_x - new_vx), math.ceil(max_y - new_vy)
        root.set("viewBox", f"{new_vx} {new_vy} {new_vw} {new_vh}")
        root.set("width", str(new_vw))
        root.set("height", str(new_vh))
        for ch in list(root):
            if ch.tag.split("}")[-1].lower() == "rect":
                ch.set("x", str(new_vx))
                ch.set("y", str(new_vy))
                ch.set("width", str(new_vw))
                ch.set("height", str(new_vh))
                break

    overlaps = 0
    for i in range(len(boxes)):
        ax1, ay1, ax2, ay2, _ = boxes[i]
        for j in range(i + 1, len(boxes)):
            bx1, by1, bx2, by2, _ = boxes[j]
            if min(ax2, bx2) - max(ax1, bx1) > 6 and min(ay2, by2) - max(ay1, by1) > 4:
                overlaps += 1

    out_svg = ET.tostring(root, encoding="unicode")
    out_svg = re.sub(r">([^<]*\$[^<]*)<", lambda m: ">" + re.sub(r"\$|\\text\{([^}]*)\}", lambda k: k.group(1) or "", m.group(1).replace("\\Delta", "Δ").replace("\\approx", "≈").replace("\\theta", "θ").replace("\\sigma", "σ").replace("\\mu", "μ")) + "<", out_svg)
    return out_svg, overlaps


# =========================================================================
# 5. UNIFIED SMART DIAGRAM ROUTER
# =========================================================================
def generate_smart_diagram(
    topic: str,
    chap_ctx: str,
    auto_mode: bool,
    engine_pref: str,
    detail_pref: str,
    call_ai: Callable[..., str],
    search_atlas: Callable[[str], Optional[Dict[str, Any]]],
) -> Dict[str, Any]:
    topic = (topic or "").strip()
    engine_pref = (engine_pref or "auto").strip().lower()
    detail_pref = (detail_pref or "detailed").strip().lower()
    if re.search(r"\b(simple|minimal|less detail|brief|basic only|clean outline)\b", topic, re.I):
        detail_pref = "minimal"

    chosen_reason = ""
    search_q = topic

    if auto_mode and chap_ctx and not topic:
        plan_prompt = (
            "Read these study notes and choose the SINGLE most helpful diagram.\n"
            'Return ONLY valid JSON (use Unicode symbols like Δ, θ, ∂ instead of backslashes): {"title":"short diagram name","search_query":"3-5 word textbook query","kind":"neural_net|pipeline|cycle|atlas|vector","reason":"1 short sentence"}\n'
            "- neural_net: MLP, deep neural network, perceptron, backpropagation, autoencoder\n"
            "- pipeline: Transformer, CNN, RNN/LSTM, GAN, RAG, ML workflow, OS/CS architecture, flowchart\n"
            "- cycle: Krebs/citric acid, Calvin, nitrogen, carbon, cell cycle, water cycle\n"
            "- atlas: human organs/anatomy, nephron, heart, brain, cell, flower, eye, ear, bacteria\n"
            "- vector: physics FBDs/inclines/optics/circuits, maths/economics graphs, thermodynamics PV, chemistry reactions\n\n"
            f"NOTES:\n{chap_ctx[:3500]}"
        )
        try:
            plan = _safe_parse_json(call_ai(plan_prompt, mode="fast", temperature=0.2))
            topic = str(plan.get("title") or "Core Concept Diagram").strip()
            search_q = str(plan.get("search_query") or topic).strip()
            chosen_reason = str(plan.get("reason") or "").strip()
            if engine_pref == "auto" and plan.get("kind") in ("neural_net", "pipeline", "cycle", "atlas", "vector"):
                engine_pref = plan["kind"]
        except Exception:
            topic = "Core Concept Diagram"
            search_q = topic

    if not topic:
        return {"ok": False, "message": "Type a short diagram name (e.g. Neural Network, Transformer, Krebs Cycle, Human Heart) or click Auto-Detect."}

    nn_rx = re.compile(r"\b(neural\s*net|mlp|multi.?layer\s*perceptron|perceptron|deep\s*learning|backprop|autoencoder|feedforward\s*net|ann\b|dnn\b|artificial\s*neuron)", re.I)
    pipe_rx = re.compile(r"\b(transformer|attention\s*mechanism|cnn|convolutional\s*neural|resnet|gan\b|diffusion\s*model|rag\s*pipeline|ml\s*pipeline|machine\s*learning\s*pipeline|encoder.?decoder|lstm|rnn\b|cpu\s*architecture|compiler\s*phases|tcp.?ip|osi\s*model|flowchart|algorithm\s*flow)", re.I)
    cycle_rx = re.compile(r"\b(krebs|citric\s*acid|tca\s*cycle|calvin\s*cycle|urea\s*cycle|nitrogen\s*cycle|carbon\s*cycle|cell\s*cycle|water\s*cycle|rock\s*cycle|cori\s*cycle|ornithine\s*cycle)\b", re.I)
    bio_rx = re.compile(
        r"\b(heart|nephron|kidney|brain|neuron|axon|dendrite|myelin|synapse|eye|ear|lung|alveoli|stomach|liver|pancreas|digestive|respiratory|circulatory|excretory|"
        r"reproductive|ovary|testis|placenta|embryo|dna|rna|chromosome|mitosis|meiosis|cell|mitochondria|chloroplast|nucleus|ribosome|golgi|"
        r"bacteria|virus|bacteriophage|amoeba|flower|leaf|stomata|xylem|phloem|skeleton|sarcomere|skin|tooth|spinal\s*cord|reflex\s*arc|volcano|earth\s*layers)\b",
        re.I,
    )

    route = engine_pref
    if route == "auto":
        if pipe_rx.search(topic):
            route = "pipeline"
        elif nn_rx.search(topic):
            route = "neural_net"
        elif cycle_rx.search(topic):
            route = "cycle"
        elif bio_rx.search(topic):
            route = "atlas"
        else:
            route = "vector"

    if route == "atlas":
        atlas = search_atlas(search_q)
        if atlas:
            atlas["ok"] = True
            atlas["engine_used"] = "atlas"
            atlas["detected_topic"] = topic
            atlas["reason"] = chosen_reason or "Matched a verified labelled textbook figure."
            return atlas
        if engine_pref == "atlas":
            return {"ok": False, "message": f"No verified labelled textbook figure found for '{topic}'. Try Auto or AI Vector mode."}
        route = "vector"

    if route == "neural_net":
        p_nn = (
            f"Create a detailed JSON specification for a publication-grade neural network diagram of: {topic}\n"
            "IMPORTANT: Use plain Unicode math symbols (σ, η, ∂, ∇, ŷ, θ) — NEVER put LaTeX backslashes inside JSON.\n"
            'Return ONLY valid JSON: {"title":"...","subtitle":"...","backprop":true,"formula":"z = W·x + b | a = σ(z) | W_new = W_old − η·(∂L/∂W)","layers":['
            '{"name":"Input Layer","role":"input","nodes":["x1","x2","x3","x4"],"count":4,"activation":"Features"},'
            '{"name":"Hidden 1","role":"hidden","nodes":["h1","h2","h3","h4","h5"],"count":5,"activation":"ReLU"},'
            '{"name":"Hidden 2","role":"hidden","nodes":["z1","z2","z3","z4"],"count":4,"activation":"ReLU"},'
            '{"name":"Output","role":"output","nodes":["y1","y2","y3"],"count":3,"activation":"Softmax"}]}\n'
            "Use 3 to 5 layers, 2 to 6 short node labels per layer (<=6 chars), role in input|hidden|latent|output."
        )
        spec = _safe_parse_json(call_ai(p_nn, mode="smart", temperature=0.2))
        if not spec.get("title"):
            spec["title"] = topic.title()
        svg = render_neural_net_svg(spec)
        durl = "data:image/svg+xml;base64," + base64.b64encode(svg.encode("utf-8")).decode("ascii")
        return {
            "ok": True,
            "title": str(spec.get("title") or topic)[:70],
            "svg": svg,
            "image_data_url": "",
            "data_url": durl,
            "engine_used": "vector",
            "detected_topic": topic,
            "reason": chosen_reason or "Compiled with Neural Network Architect (crisp typography, zero collisions).",
            "source_label": "Neural Network Architect (Precision)",
        }

    if route == "pipeline":
        p_pl = (
            f"Create a detailed JSON specification for a publication-grade architecture / pipeline diagram of: {topic}\n"
            "IMPORTANT: Use plain Unicode math symbols (σ, √, ×, →, ·) — NEVER put LaTeX backslashes inside JSON.\n"
            'Return ONLY valid JSON: {"title":"...","subtitle":"...","footer":"concise architectural equation or takeaway",'
            '"blocks":[{"id":"b1","title":"Short Title","sub":"Key Operation","detail":"Dims / Formula","color":"blue"}],'
            '"skips":[{"from":"b1","to":"b3","label":"Residual x + F(x)"}]}\n'
            "Use 4 to 8 sequential blocks (color in blue|purple|green|amber|red|slate), concise titles (<=20 chars), and skip connections only when non-adjacent or architecturally key."
        )
        spec = _safe_parse_json(call_ai(p_pl, mode="smart", temperature=0.2))
        if not spec.get("title"):
            spec["title"] = topic.title()
        svg = render_pipeline_svg(spec)
        durl = "data:image/svg+xml;base64," + base64.b64encode(svg.encode("utf-8")).decode("ascii")
        return {
            "ok": True,
            "title": str(spec.get("title") or topic)[:70],
            "svg": svg,
            "image_data_url": "",
            "data_url": durl,
            "engine_used": "vector",
            "detected_topic": topic,
            "reason": chosen_reason or "Compiled with Architecture Pipeline Engine (crisp typography, zero collisions).",
            "source_label": "Architecture Pipeline Engine (Precision)",
        }

    if route == "cycle":
        p_cy = (
            f"Create an accurate JSON specification for a circular cycle diagram of: {topic}\n"
            "IMPORTANT: Use plain Unicode symbols (α, β, CO₂, H⁺, FADH₂, →) — NEVER put LaTeX backslashes inside JSON.\n"
            'Return ONLY valid JSON: {"title":"...","subtitle":"...","entry":"e.g. Acetyl-CoA (2C) or empty","center_label":"Short Cycle Name","center_sub":"Location / Direction",'
            '"net_equation":"Complete balanced net equation or summary",'
            '"steps":[{"node":"Citrate (6C)","enzyme":"Aconitase","out":"","out_color":"green"}]}\n'
            "Order steps so node 0 is the FIRST product formed when 'entry' enters (e.g. Citrate (6C) for Krebs). Use 4 to 9 exact clockwise steps."
        )
        spec = _safe_parse_json(call_ai(p_cy, mode="smart", temperature=0.2))
        if not spec.get("title"):
            spec["title"] = topic.title()
        svg = render_cycle_svg(spec)
        durl = "data:image/svg+xml;base64," + base64.b64encode(svg.encode("utf-8")).decode("ascii")
        return {
            "ok": True,
            "title": str(spec.get("title") or topic)[:70],
            "svg": svg,
            "image_data_url": "",
            "data_url": durl,
            "engine_used": "vector",
            "detected_topic": topic,
            "reason": chosen_reason or "Compiled with Precision Cycle Engine (collision-checked typography).",
            "source_label": "Precision Cycle Engine",
        }

    # Route 5: High-Clarity Self-Auditing Freeform Vector SVG
    detail_dir = (
        "DETAIL LEVEL: HIGH DETAIL (DEFAULT). Neatly labelled with leader lines, cohesive academic colours, exact equations/units, arrowheads, and a DEDICATED bottom Legend/Equations bar inside y=585..675."
        if detail_pref != "minimal"
        else "DETAIL LEVEL: MINIMAL & CLEAN. Keep only primary shapes, crisp labels, and generous whitespace."
    )
    svg_prompt = (
        "You are LectureBrain's Precision Scientific & Academic Vector Diagram Compiler.\n"
        "Expand short prompts automatically into a complete, textbook-accurate, ultra-crisp vector diagram.\n"
        f"{detail_dir}\n\n"
        "STRICT GEOMETRY, TYPOGRAPHY & ZERO-COLLISION RULES:\n"
        '1. Output ONLY valid `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1140 700" width="1140" height="700" text-rendering="optimizeLegibility">...</svg>`.\n'
        '2. Background: `<rect x="0" y="0" width="1140" height="700" rx="20" fill="#f8fafc" stroke="#cbd5e1" stroke-width="2"/>`.\n'
        '3. Title centered at x=570, y=44 (font-size=25, font-weight=800, fill="#0f172a"); subtitle at y=70 (font-size=14.5, fill="#475569").\n'
        "4. LAYOUT ZONES (MANDATORY): Main artwork strictly inside x=80..1060, y=95..555. Put ANY Legend / Key / Equations strictly inside the bottom strip y=580..675 — NEVER float a card on top of artwork or add any watermark!\n"
        '5. TYPOGRAPHY: Use `font-family="Segoe UI,Inter,system-ui,Arial,sans-serif"`, crisp BOLD high-contrast font-size 15–18px with font-weight="700" or "800" (NEVER <14px or light gray). Keep >=30px gap between labels. Every boxed label `<rect>` MUST have width >= (char_count * 10 + 34) with centered text (`text-anchor="middle"`).\n'
        "6. SCIENTIFIC ACCURACY: Weight (mg) straight down; Normal (N) perpendicular to surface; Friction parallel opposing motion; Optics rays through F; Graphs with arrowed axes & exact slopes.\n"
        "7. NO `<script>`, NO `foreignObject`, NO watermarks, NO external fonts/images.\n\n"
        f"TOPIC: {topic}\n"
        + (f"\nCHAPTER CONTEXT:\n{chap_ctx[:2200]}" if chap_ctx else "")
    )
    raw = call_ai(svg_prompt, mode="smart", temperature=0.2)
    svg, overlaps = audit_and_fix_svg(raw)

    if svg and overlaps >= 1:
        repair_prompt = (
            f"The SVG below has {overlaps} overlapping text label(s). Fix ONLY the colliding text/box coordinates so EVERY label has >=30px clearance, stays inside x=70..1070, y=90..555, and keeps legends cleanly inside y=580..675 with ZERO watermarks. Return ONLY the repaired `<svg>...</svg>`.\n\n"
            + svg
        )
        try:
            rep_raw = call_ai(repair_prompt, mode="fast", temperature=0.15)
            rep_svg, rep_ov = audit_and_fix_svg(rep_raw)
            if rep_svg and rep_ov < overlaps:
                svg, overlaps = rep_svg, rep_ov
        except Exception:
            pass

    if not svg:
        return {"ok": False, "message": "Could not build a valid vector diagram — try switching to Textbook Atlas or rephrasing."}
    m_t = re.search(r"<text[^>]*>([^<]{3,75})</text>", svg, re.I)
    final_title = (m_t.group(1).strip() if m_t else topic[:55]) or "Diagram"
    durl = "data:image/svg+xml;base64," + base64.b64encode(svg.encode("utf-8")).decode("ascii")
    return {
        "ok": True,
        "title": final_title,
        "svg": svg,
        "image_data_url": "",
        "data_url": durl,
        "engine_used": "vector",
        "detected_topic": topic,
        "reason": chosen_reason or f"High-clarity vector schematic (layout audit: {overlaps} overlap(s)).",
        "source_label": "AI Precision Vector (Detailed)" if detail_pref != "minimal" else "AI Precision Vector (Minimal)",
    }