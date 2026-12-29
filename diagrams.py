"""LectureBrain Hybrid Scientific Diagram Engine (Offline Vector SVG + Wikimedia Proxy)."""
from __future__ import annotations
import hashlib, html, importlib, json, pathlib, re, urllib.parse, urllib.request
from typing import Any

USER_AGENT = "LectureBrain/1.0.1 (https://lecturebrain.pages.dev)"

PHYSICS_PRESETS: list[dict[str, str]] = [
    {"id": "mirror|concave|beyond_c", "subject": "Physics", "group": "Ray Optics", "label": "Concave Mirror: Object Beyond C", "keywords": "concave mirror beyond c real inverted diminished"},
    {"id": "mirror|concave|at_c", "subject": "Physics", "group": "Ray Optics", "label": "Concave Mirror: Object at C", "keywords": "concave mirror at c same size real inverted"},
    {"id": "mirror|concave|between_c_f", "subject": "Physics", "group": "Ray Optics", "label": "Concave Mirror: Object Between C and F", "keywords": "concave mirror between c f magnified"},
    {"id": "mirror|concave|at_f", "subject": "Physics", "group": "Ray Optics", "label": "Concave Mirror: Object at Focus F", "keywords": "concave mirror at f focus infinity"},
    {"id": "mirror|concave|between_f_p", "subject": "Physics", "group": "Ray Optics", "label": "Concave Mirror: Object Between F and Pole", "keywords": "concave mirror between f p virtual erect"},
    {"id": "mirror|convex|any", "subject": "Physics", "group": "Ray Optics", "label": "Convex Mirror Ray Diagram", "keywords": "convex mirror diverging virtual erect diminished"},
    {"id": "lens|convex|beyond_2f", "subject": "Physics", "group": "Ray Optics", "label": "Convex Lens: Object Beyond 2F", "keywords": "convex lens beyond 2f real inverted diminished"},
    {"id": "lens|convex|at_2f", "subject": "Physics", "group": "Ray Optics", "label": "Convex Lens: Object at 2F", "keywords": "convex lens at 2f same size"},
    {"id": "lens|convex|between_f_2f", "subject": "Physics", "group": "Ray Optics", "label": "Convex Lens: Object Between F and 2F", "keywords": "convex lens between f 2f magnified"},
    {"id": "lens|convex|at_f", "subject": "Physics", "group": "Ray Optics", "label": "Convex Lens: Object at Focus F", "keywords": "convex lens at f focus infinity"},
    {"id": "lens|convex|between_f_o", "subject": "Physics", "group": "Ray Optics", "label": "Convex Lens: Object Between F and Optical Centre", "keywords": "convex lens magnifying virtual erect"},
    {"id": "lens|concave|any", "subject": "Physics", "group": "Ray Optics", "label": "Concave Diverging Lens", "keywords": "concave lens diverging virtual erect"},
    {"id": "prism|deviation", "subject": "Physics", "group": "Ray Optics", "label": "Glass Prism & Angle of Deviation", "keywords": "prism refraction minimum deviation"},
    {"id": "refraction|snell", "subject": "Physics", "group": "Ray Optics", "label": "Snell's Law Refraction at Plane Interface", "keywords": "snell law refraction interface normal"},
    {"id": "refraction|tir", "subject": "Physics", "group": "Ray Optics", "label": "Total Internal Reflection (TIR) & Critical Angle", "keywords": "total internal reflection tir critical angle"},
    {"id": "optics|ydse", "subject": "Physics", "group": "Wave Optics", "label": "Young's Double Slit Experiment (YDSE)", "keywords": "ydse young double slit interference fringe"},
    {"id": "mechanics|inclined_plane", "subject": "Physics", "group": "Mechanics", "label": "Inclined Plane Free Body Diagram", "keywords": "inclined plane fbd friction mg sin cos"},
    {"id": "mechanics|projectile", "subject": "Physics", "group": "Mechanics", "label": "Projectile Motion Trajectory", "keywords": "projectile motion range max height parabola"},
    {"id": "modern|bohr_atom", "subject": "Physics", "group": "Modern Physics", "label": "Bohr Atom & Hydrogen Spectral Series", "keywords": "bohr atom hydrogen spectrum lyman balmer"},
    {"id": "circuit|series", "subject": "Physics", "group": "Current Electricity", "label": "Resistors in Series DC Circuit", "keywords": "series circuit resistors voltage divider"},
    {"id": "circuit|parallel", "subject": "Physics", "group": "Current Electricity", "label": "Resistors in Parallel DC Circuit", "keywords": "parallel circuit resistors branch current"},
    {"id": "circuit|wheatstone", "subject": "Physics", "group": "Current Electricity", "label": "Balanced Wheatstone Bridge", "keywords": "wheatstone bridge galvanometer null deflection"},
]
_EXTRA_PACKS_CACHE: list[tuple[str, Any]] | None = None

def _svg_wrap(w: int, h: int, title: str, body: str, note: str = "") -> str:
    t, n = html.escape(title), html.escape(note)
    n_el = f'<text x="{w//2}" y="{h-14}" text-anchor="middle" font-size="11.5" font-weight="600" fill="#475569">{n}</text>' if note else ""
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}" font-family="Segoe UI, Arial, sans-serif">'
            f'<rect width="{w}" height="{h}" rx="12" fill="#ffffff" stroke="#e2e8f0" stroke-width="1.5"/>'
            f'<text x="{w//2}" y="26" text-anchor="middle" font-size="15" font-weight="700" fill="#0f172a">{t}</text>{body}{n_el}</svg>')

def _extend_ray(x1: float, y1: float, x2: float, y2: float, t_end: float = 1.6) -> tuple[float, float]:
    return (x1 + (x2 - x1) * t_end, y1 + (y2 - y1) * t_end)

def _draw_mirror_concave(case: str) -> tuple[str, str, str]:
    px, py, f_len = 465, 195, 105
    fx, cx = px - f_len, px - 2 * f_len
    cfg = {
        "beyond_c": (165, 62, "Object Beyond C", "Image: Between C & F | Real, Inverted, Diminished"),
        "at_c": (cx, 58, "Object at C", "Image: At C | Real, Inverted, Same Size"),
        "between_c_f": (305, 52, "Object Between C & F", "Image: Beyond C | Real, Inverted, Magnified"),
        "at_f": (fx, 56, "Object at Focus F", "Image: At Infinity | Reflected Rays Parallel"),
        "between_f_p": (412, 46, "Object Between F & Pole", "Image: Behind Mirror | Virtual, Erect, Magnified"),
    }
    ox, oh, label, note = cfg.get(case, cfg["beyond_c"])
    oy, u = py - oh, px - ox
    body = [
        f'<line x1="36" y1="{py}" x2="604" y2="{py}" stroke="#64748b" stroke-width="1.6" stroke-dasharray="6,4"/>',
        f'<path d="M {px-14} 72 Q {px+20} {py} {px-14} 318" fill="none" stroke="#0284c7" stroke-width="4.5"/>',
        f'<circle cx="{cx}" cy="{py}" r="4" fill="#0f172a"/><text x="{cx}" y="{py+18}" text-anchor="middle" font-size="12" font-weight="700">C</text>',
        f'<circle cx="{fx}" cy="{py}" r="4" fill="#0f172a"/><text x="{fx}" y="{py+18}" text-anchor="middle" font-size="12" font-weight="700">F</text>',
        f'<circle cx="{px}" cy="{py}" r="4" fill="#0f172a"/><text x="{px+12}" y="{py+16}" font-size="12" font-weight="700">P</text>',
        f'<line x1="{ox}" y1="{py}" x2="{ox}" y2="{oy}" stroke="#0f172a" stroke-width="3.2"/><text x="{ox}" y="{oy-10}" text-anchor="middle" font-size="11.5" font-weight="700">Object</text>',
        f'<line x1="{ox}" y1="{oy}" x2="{px}" y2="{oy}" stroke="#e11d48" stroke-width="2.2"/>',
    ]
    if abs(u - f_len) < 2:
        rx, ry = _extend_ray(px, oy, fx, py, 2.3)
        rx2, ry2 = _extend_ray(px, py, ox, py + oh, 1.5)
        body += [f'<line x1="{px}" y1="{oy}" x2="{rx:.1f}" y2="{ry:.1f}" stroke="#2563eb" stroke-width="2.2"/>',
                 f'<line x1="{ox}" y1="{oy}" x2="{px}" y2="{py}" stroke="#e11d48" stroke-width="2"/>',
                 f'<line x1="{px}" y1="{py}" x2="{rx2:.1f}" y2="{ry2:.1f}" stroke="#2563eb" stroke-width="2"/>']
    else:
        v = (u * f_len) / (u - f_len)
        ix, iy = max(55, min(585, px - v)), max(70, min(325, py + (v / u) * oh))
        dash = "" if v > 0 else ' stroke-dasharray="5,4"'
        body += [f'<line x1="{px}" y1="{oy}" x2="{ix:.1f}" y2="{iy:.1f}" stroke="#2563eb" stroke-width="2.1"{dash}/>',
                 f'<line x1="{ox}" y1="{oy}" x2="{px}" y2="{py}" stroke="#e11d48" stroke-width="1.9"/>',
                 f'<line x1="{px}" y1="{py}" x2="{ix:.1f}" y2="{iy:.1f}" stroke="#2563eb" stroke-width="1.9"{dash}/>',
                 f'<line x1="{ix:.1f}" y1="{py}" x2="{ix:.1f}" y2="{iy:.1f}" stroke="#059669" stroke-width="3.1"{dash}/>',
                 f'<text x="{ix:.1f}" y="{iy + (16 if v > 0 else -8):.1f}" text-anchor="middle" font-size="11.5" font-weight="700" fill="#047857">Image</text>']
    title = f"Concave Mirror - {label}"
    return _svg_wrap(640, 360, title, "".join(body), note), title, note

def _draw_mirror_convex() -> tuple[str, str, str]:
    px, py, fx, cx = 360, 195, 455, 550
    body = (f'<line x1="36" y1="{py}" x2="604" y2="{py}" stroke="#64748b" stroke-width="1.6" stroke-dasharray="6,4"/>'
            f'<path d="M {px+14} 75 Q {px-18} {py} {px+14} 315" fill="none" stroke="#0284c7" stroke-width="4.5"/>'
            f'<circle cx="{px}" cy="{py}" r="4"/><text x="{px-14}" y="{py+17}" font-size="12" font-weight="700">P</text>'
            f'<circle cx="{fx}" cy="{py}" r="4"/><text x="{fx}" y="{py+18}" text-anchor="middle" font-size="12" font-weight="700">F</text>'
            f'<circle cx="{cx}" cy="{py}" r="4"/><text x="{cx}" y="{py+18}" text-anchor="middle" font-size="12" font-weight="700">C</text>'
            '<line x1="180" y1="195" x2="180" y2="130" stroke="#0f172a" stroke-width="3.2"/><text x="180" y="120" text-anchor="middle" font-size="11.5" font-weight="700">Object</text>'
            f'<line x1="180" y1="130" x2="{px}" y2="130" stroke="#e11d48" stroke-width="2.2"/>'
            f'<line x1="{px}" y1="130" x2="225" y2="66" stroke="#2563eb" stroke-width="2.2"/>'
            f'<line x1="{px}" y1="130" x2="{fx}" y2="{py}" stroke="#2563eb" stroke-width="1.8" stroke-dasharray="5,4"/>'
            '<line x1="415" y1="195" x2="415" y2="168" stroke="#059669" stroke-width="3" stroke-dasharray="4,3"/><text x="415" y="160" text-anchor="middle" font-size="11.5" font-weight="700" fill="#047857">Image</text>')
    return _svg_wrap(640, 360, "Convex Mirror Ray Diagram", body, "Image: Between P & F behind mirror | Always Virtual, Erect, Diminished"), "Convex Mirror Ray Diagram", "Always Virtual, Erect, Diminished"

def _draw_lens_convex(case: str) -> tuple[str, str, str]:
    ox_c, py, f = 320, 195, 95
    cfg = {
        "beyond_2f": (95, 58, "Object Beyond 2F", "Image: Between F2 & 2F2 | Real, Inverted, Diminished"),
        "at_2f": (ox_c - 2*f, 54, "Object at 2F1", "Image: At 2F2 | Real, Inverted, Same Size"),
        "between_f_2f": (180, 48, "Object Between F1 & 2F1", "Image: Beyond 2F2 | Real, Inverted, Magnified"),
        "at_f": (ox_c - f, 54, "Object at Focus F1", "Image: At Infinity | Parallel Refracted Rays"),
        "between_f_o": (268, 42, "Object Between F1 & O", "Image: Same Side | Virtual, Erect, Magnified"),
    }
    ox, oh, label, note = cfg.get(case, cfg["beyond_2f"])
    oy, u = py - oh, ox_c - ox
    body = [f'<line x1="28" y1="{py}" x2="612" y2="{py}" stroke="#64748b" stroke-width="1.6" stroke-dasharray="6,4"/>',
            f'<path d="M {ox_c} 68 Q {ox_c+26} {py} {ox_c} 322 Q {ox_c-26} {py} {ox_c} 68 Z" fill="#e0f2fe" stroke="#0284c7" stroke-width="2.5"/>']
    for lx, nm in ((ox_c-2*f,"2F1"),(ox_c-f,"F1"),(ox_c,"O"),(ox_c+f,"F2"),(ox_c+2*f,"2F2")):
        body.append(f'<circle cx="{lx}" cy="{py}" r="3.8"/><text x="{lx}" y="{py+18}" text-anchor="middle" font-size="11.5" font-weight="700">{nm}</text>')
    body += [f'<line x1="{ox}" y1="{py}" x2="{ox}" y2="{oy}" stroke="#0f172a" stroke-width="3.2"/><text x="{ox}" y="{oy-10}" text-anchor="middle" font-size="11.5" font-weight="700">Object</text>',
             f'<line x1="{ox}" y1="{oy}" x2="{ox_c}" y2="{oy}" stroke="#e11d48" stroke-width="2.2"/>']
    if abs(u - f) < 2:
        rx, ry = _extend_ray(ox_c, oy, ox_c+f, py, 2.2)
        rx2, ry2 = _extend_ray(ox, oy, ox_c, py, 2.5)
        body += [f'<line x1="{ox_c}" y1="{oy}" x2="{rx:.1f}" y2="{ry:.1f}" stroke="#2563eb" stroke-width="2.2"/>',
                 f'<line x1="{ox}" y1="{oy}" x2="{rx2:.1f}" y2="{ry2:.1f}" stroke="#e11d48" stroke-width="2"/>']
    else:
        v = (u * f) / (u - f)
        ix, iy = max(52, min(595, ox_c + v)), max(72, min(325, py + (v / u) * oh))
        dash = "" if v > 0 else ' stroke-dasharray="5,4"'
        body += [f'<line x1="{ox_c}" y1="{oy}" x2="{ix:.1f}" y2="{iy:.1f}" stroke="#2563eb" stroke-width="2.1"{dash}/>',
                 f'<line x1="{ox}" y1="{oy}" x2="{ix:.1f}" y2="{iy:.1f}" stroke="#e11d48" stroke-width="1.9"{dash}/>',
                 f'<line x1="{ix:.1f}" y1="{py}" x2="{ix:.1f}" y2="{iy:.1f}" stroke="#059669" stroke-width="3.1"{dash}/>',
                 f'<text x="{ix:.1f}" y="{iy + (16 if v > 0 else -8):.1f}" text-anchor="middle" font-size="11.5" font-weight="700" fill="#047857">Image</text>']
    title = f"Convex Lens - {label}"
    return _svg_wrap(640, 360, title, "".join(body), note), title, note

def _draw_lens_concave() -> tuple[str, str, str]:
    cx, py, f = 330, 195, 100
    body = (f'<line x1="28" y1="{py}" x2="612" y2="{py}" stroke="#64748b" stroke-width="1.6" stroke-dasharray="6,4"/>'
            f'<path d="M {cx-16} 72 Q {cx-4} {py} {cx-16} 318 L {cx+16} 318 Q {cx+4} {py} {cx+16} 72 Z" fill="#e0f2fe" stroke="#0284c7" stroke-width="2.4"/>'
            f'<circle cx="{cx-f}" cy="{py}" r="4"/><text x="{cx-f}" y="{py+18}" text-anchor="middle" font-size="11.5" font-weight="700">F1</text>'
            f'<circle cx="{cx}" cy="{py}" r="4"/><text x="{cx}" y="{py+18}" text-anchor="middle" font-size="11.5" font-weight="700">O</text>'
            f'<circle cx="{cx+f}" cy="{py}" r="4"/><text x="{cx+f}" y="{py+18}" text-anchor="middle" font-size="11.5" font-weight="700">F2</text>'
            '<line x1="155" y1="195" x2="155" y2="130" stroke="#0f172a" stroke-width="3.2"/><text x="155" y="120" text-anchor="middle" font-size="11.5" font-weight="700">Object</text>'
            f'<line x1="155" y1="130" x2="{cx}" y2="130" stroke="#e11d48" stroke-width="2.2"/>'
            f'<line x1="{cx}" y1="130" x2="540" y2="66" stroke="#2563eb" stroke-width="2.2"/>'
            f'<line x1="{cx}" y1="130" x2="{cx-f}" y2="{py}" stroke="#2563eb" stroke-width="1.8" stroke-dasharray="5,4"/>'
            '<line x1="155" y1="130" x2="510" y2="262" stroke="#e11d48" stroke-width="1.9"/>'
            '<line x1="266" y1="195" x2="266" y2="171" stroke="#059669" stroke-width="3" stroke-dasharray="4,3"/><text x="266" y="163" text-anchor="middle" font-size="11.5" font-weight="700" fill="#047857">Image</text>')
    return _svg_wrap(640, 360, "Concave (Diverging) Lens Ray Diagram", body, "Image: Between F1 & O | Always Virtual, Erect, Diminished"), "Concave Lens", "Always Virtual, Erect, Diminished"

def _draw_prism() -> tuple[str, str, str]:
    body = ('<polygon points="320,66 190,290 450,290" fill="#e0f2fe" stroke="#0284c7" stroke-width="2.6"/>'
            '<line x1="78" y1="226" x2="255" y2="180" stroke="#e11d48" stroke-width="2.6"/>'
            '<line x1="255" y1="180" x2="385" y2="180" stroke="#2563eb" stroke-width="2.6"/>'
            '<line x1="385" y1="180" x2="562" y2="226" stroke="#059669" stroke-width="2.6"/>'
            '<text x="320" y="102" text-anchor="middle" font-size="14" font-weight="700" fill="#0c4a6e">A</text>'
            '<text x="150" y="196" font-size="12" font-weight="700" fill="#e11d48">Incident Ray (i)</text>'
            '<text x="488" y="196" text-anchor="middle" font-size="12" font-weight="700" fill="#047857">Emergent Ray (e)</text>')
    return _svg_wrap(640, 360, "Refraction Through a Glass Prism", body, "delta = i + e - A | At minimum deviation: i = e, r1 = r2 = A/2"), "Glass Prism", "delta = i + e - A"

def _draw_refraction_plane(is_tir: bool = False) -> tuple[str, str, str]:
    if not is_tir:
        body = ('<rect x="44" y="180" width="552" height="132" fill="#e0f2fe"/><line x1="44" y1="180" x2="596" y2="180" stroke="#0284c7" stroke-width="2.4"/>'
                '<line x1="320" y1="62" x2="320" y2="306" stroke="#64748b" stroke-width="1.6" stroke-dasharray="6,4"/>'
                '<line x1="175" y1="74" x2="320" y2="180" stroke="#e11d48" stroke-width="2.8"/><line x1="320" y1="180" x2="395" y2="300" stroke="#2563eb" stroke-width="2.8"/>'
                '<text x="90" y="110" font-size="12.5" font-weight="700">Rarer (n1)</text><text x="90" y="232" font-size="12.5" font-weight="700" fill="#0369a1">Denser (n2)</text>')
        return _svg_wrap(640, 360, "Snell's Law of Refraction", body, "n1 sin(i) = n2 sin(r)"), "Snell's Law", "n1 sin(i) = n2 sin(r)"
    body = ('<rect x="44" y="182" width="552" height="130" fill="#e0f2fe"/><line x1="44" y1="182" x2="596" y2="182" stroke="#0284c7" stroke-width="2.4"/>'
            '<line x1="320" y1="68" x2="320" y2="306" stroke="#64748b" stroke-width="1.6" stroke-dasharray="6,4"/>'
            '<line x1="165" y1="296" x2="320" y2="182" stroke="#e11d48" stroke-width="2.8"/><line x1="320" y1="182" x2="475" y2="296" stroke="#059669" stroke-width="2.8"/>'
            '<text x="235" y="275" font-size="12" font-weight="700" fill="#e11d48">i &gt; ic</text><text x="415" y="275" font-size="12" font-weight="700" fill="#047857">Totally Reflected</text>')
    return _svg_wrap(640, 360, "Total Internal Reflection (TIR)", body, "sin(ic) = n2 / n1 | Requires Denser to Rarer & i > ic"), "Total Internal Reflection", "sin(ic) = n2 / n1"

def _draw_ydse() -> tuple[str, str, str]:
    body = ('<rect x="170" y="72" width="12" height="82" fill="#0f172a"/><rect x="170" y="172" width="12" height="44" fill="#0f172a"/><rect x="170" y="234" width="12" height="78" fill="#0f172a"/>'
            '<line x1="510" y1="68" x2="510" y2="314" stroke="#0f172a" stroke-width="4"/><line x1="182" y1="163" x2="510" y2="122" stroke="#e11d48" stroke-width="2.2"/>'
            '<line x1="182" y1="225" x2="510" y2="122" stroke="#2563eb" stroke-width="2.2"/><circle cx="510" cy="122" r="5" fill="#e11d48"/>'
            '<text x="148" y="167" font-size="12" font-weight="700">S1</text><text x="148" y="229" font-size="12" font-weight="700">S2</text><text x="530" y="126" font-size="12" font-weight="700" fill="#e11d48">P (y)</text>')
    return _svg_wrap(640, 360, "Young's Double Slit Experiment (YDSE)", body, "Fringe width beta = lambda * D / d"), "YDSE", "beta = lambda * D / d"

def _draw_inclined_plane() -> tuple[str, str, str]:
    body = ('<polygon points="105,296 520,296 520,126" fill="#f1f5f9" stroke="#334155" stroke-width="2.5"/>'
            '<g transform="translate(325,204) rotate(-22.3)"><rect x="-34" y="-28" width="68" height="36" rx="5" fill="#e0f2fe" stroke="#0284c7" stroke-width="2.4"/>'
            '<line x1="0" y1="-28" x2="0" y2="-94" stroke="#059669" stroke-width="2.6"/><text x="10" y="-80" font-size="12" font-weight="700" fill="#047857">N = mg cos(theta)</text>'
            '<line x1="-34" y1="-10" x2="-110" y2="-10" stroke="#e11d48" stroke-width="2.6"/><text x="-112" y="-18" font-size="11.5" font-weight="700" fill="#e11d48">mg sin(theta)</text></g>'
            '<line x1="325" y1="204" x2="325" y2="292" stroke="#0f172a" stroke-width="2.6"/><text x="335" y="280" font-size="12.5" font-weight="700">mg</text>')
    return _svg_wrap(640, 360, "Inclined Plane Free Body Diagram", body, "N = mg cos(theta) | Net down-incline force: mg sin(theta) - f"), "Inclined Plane FBD", "N = mg cos(theta)"

def _draw_projectile() -> tuple[str, str, str]:
    body = ('<line x1="64" y1="286" x2="576" y2="286" stroke="#334155" stroke-width="2.2"/><line x1="64" y1="286" x2="64" y2="66" stroke="#334155" stroke-width="2.2"/>'
            '<path d="M 64 286 Q 314 10 564 286" fill="none" stroke="#e11d48" stroke-width="3"/>'
            '<line x1="314" y1="148" x2="314" y2="286" stroke="#059669" stroke-width="1.8" stroke-dasharray="5,4"/><circle cx="314" cy="148" r="5" fill="#e11d48"/>'
            '<text x="326" y="220" font-size="12" font-weight="700" fill="#047857">H_max</text><text x="314" y="308" text-anchor="middle" font-size="12.5" font-weight="700">Range R</text>')
    return _svg_wrap(640, 360, "Projectile Motion Trajectory", body, "T = 2u sin(theta)/g | H = u^2 sin^2(theta)/(2g) | R = u^2 sin(2*theta)/g"), "Projectile Motion", "Parabolic Trajectory"

def _draw_bohr_atom() -> tuple[str, str, str]:
    cx, cy = 225, 195
    body = [f'<circle cx="{cx}" cy="{cy}" r="14" fill="#e11d48"/><text x="{cx}" y="{cy+4}" text-anchor="middle" font-size="11" font-weight="700" fill="#fff">+Ze</text>']
    for r, lbl in ((44,"n=1"),(78,"n=2"),(110,"n=3"),(138,"n=4")):
        body.append(f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="none" stroke="#64748b" stroke-width="1.6" stroke-dasharray="4,3"/><text x="{cx+r+4}" y="{cy+4}" font-size="10.5" font-weight="700">{lbl}</text>')
    for n, y, en in ((1,290,"-13.6 eV"),(2,200,"-3.4 eV"),(3,145,"-1.51 eV"),(4,108,"-0.85 eV")):
        body.append(f'<line x1="415" y1="{y}" x2="565" y2="{y}" stroke="#0f172a" stroke-width="2"/><text x="572" y="{y+4}" font-size="11" font-weight="700">n={n} ({en})</text>')
    body += ['<line x1="445" y1="200" x2="445" y2="288" stroke="#7c3aed" stroke-width="2.4"/><line x1="505" y1="145" x2="505" y2="198" stroke="#e11d48" stroke-width="2.4"/>']
    return _svg_wrap(640, 360, "Bohr Atom & Hydrogen Spectral Series", "".join(body), "En = -13.6 * Z^2 / n^2 eV"), "Bohr Atom", "Lyman (UV), Balmer (Visible), Paschen (IR)"

def _resistor_h(x: int, y: int, label: str, w: int = 84) -> str:
    step = w / 6.0
    pts = [f"{x},{y}"] + [f"{x+i*step:.1f},{y+(-10 if i%2 else 10)}" for i in range(1, 6)] + [f"{x+w},{y}"]
    return f'<polyline points="{" ".join(pts)}" fill="none" stroke="#0284c7" stroke-width="2.5"/><text x="{x+w/2:.1f}" y="{y-16}" text-anchor="middle" font-size="12" font-weight="700">{html.escape(label)}</text>'

def _draw_circuit(kind: str) -> tuple[str, str, str]:
    if kind == "series":
        body = ('<line x1="90" y1="120" x2="150" y2="120" stroke="#0f172a" stroke-width="2.2"/>' + _resistor_h(150,120,"R1")
                + '<line x1="234" y1="120" x2="278" y2="120" stroke="#0f172a" stroke-width="2.2"/>' + _resistor_h(278,120,"R2")
                + '<line x1="362" y1="120" x2="406" y2="120" stroke="#0f172a" stroke-width="2.2"/>' + _resistor_h(406,120,"R3")
                + '<polyline points="490,120 550,120 550,265 316,265" fill="none" stroke="#0f172a" stroke-width="2.2"/>'
                + '<polyline points="90,120 90,265 300,265" fill="none" stroke="#0f172a" stroke-width="2.2"/>'
                + '<line x1="300" y1="244" x2="300" y2="286" stroke="#e11d48" stroke-width="3.2"/><line x1="316" y1="254" x2="316" y2="276" stroke="#0f172a" stroke-width="3.2"/>')
        return _svg_wrap(640, 360, "Resistors in Series DC Circuit", body, "Req = R1 + R2 + R3 | Same current I"), "Series Circuit", "Req = R1 + R2 + R3"
    if kind == "parallel":
        body = ('<line x1="145" y1="95" x2="145" y2="235" stroke="#0f172a" stroke-width="2.4"/><line x1="495" y1="95" x2="495" y2="235" stroke="#0f172a" stroke-width="2.4"/>'
                + ''.join(f'<line x1="145" y1="{y}" x2="278" y2="{y}" stroke="#0f172a" stroke-width="2.2"/>{_resistor_h(278,y,f"R{i}")}<line x1="362" y1="{y}" x2="495" y2="{y}" stroke="#0f172a" stroke-width="2.2"/>' for i, y in ((1,95),(2,165),(3,235)))
                + '<polyline points="145,165 95,165 95,292 300,292" fill="none" stroke="#0f172a" stroke-width="2.2"/>'
                + '<polyline points="495,165 545,165 545,292 318,292" fill="none" stroke="#0f172a" stroke-width="2.2"/>'
                + '<line x1="300" y1="274" x2="300" y2="310" stroke="#e11d48" stroke-width="3.2"/><line x1="318" y1="283" x2="318" y2="301" stroke="#0f172a" stroke-width="3.2"/>')
        return _svg_wrap(640, 360, "Resistors in Parallel DC Circuit", body, "1/Req = 1/R1 + 1/R2 + 1/R3 | Same voltage V"), "Parallel Circuit", "1/Req = 1/R1 + 1/R2 + 1/R3"
    body = ('<polygon points="320,76 475,186 320,296 165,186" fill="none" stroke="#0284c7" stroke-width="2.8"/>'
            '<line x1="320" y1="76" x2="320" y2="296" stroke="#e11d48" stroke-width="2.4"/><circle cx="320" cy="186" r="22" fill="#fff" stroke="#e11d48" stroke-width="2.6"/>'
            '<text x="320" y="191" text-anchor="middle" font-size="15" font-weight="700" fill="#e11d48">G</text>'
            '<line x1="76" y1="186" x2="165" y2="186" stroke="#0f172a" stroke-width="2.4"/><line x1="475" y1="186" x2="564" y2="186" stroke="#0f172a" stroke-width="2.4"/>'
            '<text x="228" y="122" font-size="14" font-weight="700">P</text><text x="404" y="122" font-size="14" font-weight="700">Q</text>'
            '<text x="228" y="262" font-size="14" font-weight="700">R</text><text x="404" y="262" font-size="14" font-weight="700">S</text>')
    return _svg_wrap(640, 360, "Balanced Wheatstone Bridge", body, "Null deflection (Ig = 0) when P / Q = R / S"), "Wheatstone Bridge", "P / Q = R / S"

def match_physics_spec(text: str) -> str | None:
    q = (text or "").lower()
    if not q.strip(): return None
    if "wheatstone" in q: return "circuit|wheatstone"
    if "parallel" in q and ("circuit" in q or "resistor" in q): return "circuit|parallel"
    if "series" in q and ("circuit" in q or "resistor" in q): return "circuit|series"
    if "bohr" in q or "lyman" in q or "balmer" in q: return "modern|bohr_atom"
    if "projectile" in q or "trajectory" in q: return "mechanics|projectile"
    if "incline" in q or "free body" in q: return "mechanics|inclined_plane"
    if "ydse" in q or "double slit" in q: return "optics|ydse"
    if "total internal" in q or "tir" in q or "critical angle" in q: return "refraction|tir"
    if "snell" in q: return "refraction|snell"
    if "prism" in q: return "prism|deviation"
    if "convex mirror" in q: return "mirror|convex|any"
    if "concave lens" in q or "diverging lens" in q: return "lens|concave|any"
    if "concave mirror" in q:
        if "pole" in q or "virtual" in q: return "mirror|concave|between_f_p"
        if "at f" in q or "focus" in q: return "mirror|concave|at_f"
        if "between c" in q: return "mirror|concave|between_c_f"
        if "at c" in q: return "mirror|concave|at_c"
        return "mirror|concave|beyond_c"
    if "convex lens" in q or "converging lens" in q:
        if "optical" in q or "virtual" in q: return "lens|convex|between_f_o"
        if "at f" in q or "focus" in q: return "lens|convex|at_f"
        if "between f" in q: return "lens|convex|between_f_2f"
        if "at 2f" in q: return "lens|convex|at_2f"
        return "lens|convex|beyond_2f"
    return None

def get_physics_variants(spec: str) -> list[dict[str, str]]:
    parts = (spec or "").split("|")
    if len(parts) >= 2 and parts[0] in ("mirror", "lens"):
        pref = f"{parts[0]}|{parts[1]}|"
        return [p for p in PHYSICS_PRESETS if p["id"].startswith(pref)]
    return []

def generate_physics_svg(spec: str) -> tuple[str, str, str]:
    s = (spec or "").strip().lower()
    if s.startswith("mirror|concave|"): return _draw_mirror_concave(s.split("|", 2)[2])
    if s.startswith("mirror|convex"): return _draw_mirror_convex()
    if s.startswith("lens|convex|"): return _draw_lens_convex(s.split("|", 2)[2])
    if s.startswith("lens|concave"): return _draw_lens_concave()
    if s == "prism|deviation": return _draw_prism()
    if s == "refraction|snell": return _draw_refraction_plane(False)
    if s == "refraction|tir": return _draw_refraction_plane(True)
    if s == "optics|ydse": return _draw_ydse()
    if s == "mechanics|inclined_plane": return _draw_inclined_plane()
    if s == "mechanics|projectile": return _draw_projectile()
    if s == "modern|bohr_atom": return _draw_bohr_atom()
    if s.startswith("circuit|"): return _draw_circuit(s.split("|", 1)[1])
    raise ValueError(f"Unknown physics diagram spec: {spec}")

def _load_extra_packs() -> list[tuple[str, Any]]:
    global _EXTRA_PACKS_CACHE
    if _EXTRA_PACKS_CACHE is not None: return _EXTRA_PACKS_CACHE
    packs = []
    for mod_name in ("diagram_packs.bio_pack", "diagram_packs.chem_pack", "diagram_packs.math_pack", "diagram_packs.cs_pack"):
        try: packs.append((mod_name, importlib.import_module(mod_name)))
        except Exception: pass
    _EXTRA_PACKS_CACHE = packs
    return packs

def get_all_presets() -> list[dict[str, str]]:
    items = [dict(p) for p in PHYSICS_PRESETS]
    for _, mod in _load_extra_packs():
        for p in getattr(mod, "PRESETS", []): items.append(dict(p))
    return items

def match_offline_spec(text: str) -> str | None:
    hit = match_physics_spec(text)
    if hit: return hit
    q = (text or "").strip().lower()
    if not q: return None
    for _, mod in _load_extra_packs():
        fn = getattr(mod, "match_spec", None)
        if callable(fn):
            res = fn(q)
            if res: return res
    toks = {t for t in re.findall(r"[a-z0-9]+", q) if len(t) >= 2}
    best_id, best_sc = None, 0
    for p in get_all_presets():
        hay = f"{p.get('label','')} {p.get('keywords','')} {p.get('id','')}".lower()
        sc = sum(2 for t in toks if t in hay)
        if sc > best_sc and sc >= 4: best_id, best_sc = p["id"], sc
    return best_id

def generate_any_svg(spec: str) -> tuple[str, str, str]:
    s = (spec or "").strip()
    if any(s.startswith(p) for p in ("mirror|","lens|","prism|","refraction|","optics|","mechanics|","modern|","circuit|")):
        return generate_physics_svg(s)
    for _, mod in _load_extra_packs():
        for fn_name in ("render", "generate_svg", "generate"):
            fn = getattr(mod, fn_name, None)
            if callable(fn):
                try:
                    res = fn(s)
                    if res and isinstance(res, tuple) and len(res) >= 3 and res[0]:
                        return str(res[0]), str(res[1]), str(res[2])
                except Exception: pass
    raise ValueError(f"Unsupported offline diagram spec: {spec}")

def save_offline_diagram(spec: str, images_dir: pathlib.Path, url_prefix: str) -> dict[str, str]:
    svg, title, caption = generate_any_svg(spec)
    images_dir = pathlib.Path(images_dir); images_dir.mkdir(parents=True, exist_ok=True)
    slug = re.sub(r"[^a-z0-9]+", "_", spec.lower()).strip("_") or "diagram"
    fname = f"diag_{slug}_{hashlib.sha1(spec.encode()).hexdigest()[:8]}.svg"
    (images_dir / fname).write_text(svg, encoding="utf-8")
    url = f"{url_prefix.rstrip('/')}/{fname}"
    return {"ok": True, "file": fname, "url": url, "title": title, "caption": caption, "markdown": f"\n\n![{title}]({url})\n*{caption}*\n\n", "svg": svg}

save_physics_diagram = save_offline_diagram

def _strip_html(s: str) -> str:
    return re.sub(r"<[^>]+>", "", html.unescape(s or "")).strip()

def _valid_image_bytes(raw: bytes, mime: str) -> bool:
    if not raw or len(raw) < 64: return False
    if "svg" in (mime or "").lower() or raw.lstrip()[:256].lower().startswith((b"<svg", b"<?xml")):
        return b"<svg" in raw[:2048].lower()
    return raw.startswith((b"\x89PNG", b"\xff\xd8\xff", b"GIF8", b"RIFF"))

def fetch_wikimedia_proxy(image_url: str) -> tuple[bytes | None, str]:
    u = (image_url or "").strip()
    if not u.startswith(("https://upload.wikimedia.org/", "https://commons.wikimedia.org/")): return None, ""
    try:
        with urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent": USER_AGENT}), timeout=10) as resp:
            raw, mime = resp.read(8 * 1024 * 1024), resp.headers.get("Content-Type", "image/png").split(";")[0].strip()
        if _valid_image_bytes(raw, mime): return raw, mime
    except Exception: pass
    return None, ""

def search_wikimedia_diagrams(query: str, limit: int = 6) -> list[dict[str, Any]]:
    clean_q = re.sub(r"[^A-Za-z0-9\s-]", " ", query or "").strip()
    if not clean_q: return []
    try:
        qs = urllib.parse.urlencode({"action":"query","format":"json","generator":"search","gsrsearch":f"{clean_q} diagram","gsrnamespace":"6","gsrlimit":"10","prop":"imageinfo","iiprop":"url|extmetadata","iiurlwidth":"800"})
        with urllib.request.urlopen(urllib.request.Request(f"https://commons.wikimedia.org/w/api.php?{qs}", headers={"User-Agent": USER_AGENT}), timeout=8) as resp:
            pages = list((json.loads(resp.read().decode("utf-8", errors="ignore")).get("query") or {}).get("pages", {}).values())
        out = []
        for p in pages:
            title = str(p.get("title") or "")
            info = (p.get("imageinfo") or [{}])[0]
            url = str(info.get("thumburl") or info.get("url") or "")
            if not url or not title.lower().endswith((".svg",".png",".jpg",".jpeg")): continue
            meta = info.get("extmetadata") or {}
            out.append({"title": title.replace("File:","").rsplit(".",1)[0].replace("_"," "), "url": url, "full_url": str(info.get("url") or url), "license": _strip_html((meta.get("LicenseShortName") or {}).get("value","Wikimedia")), "artist": _strip_html((meta.get("Artist") or {}).get("value","Wikimedia"))[:80]})
            if len(out) >= limit: break
        return out
    except Exception: return []

def download_wiki_diagram(image_url: str, title: str, license_name: str, artist: str, images_dir: pathlib.Path, url_prefix: str) -> dict[str, Any]:
    raw, mime = fetch_wikimedia_proxy(image_url)
    if not raw: return {"ok": False, "error": "Could not download diagram from Wikimedia."}
    ext = ".svg" if "svg" in mime else (".jpg" if "jpeg" in mime else ".png")
    images_dir = pathlib.Path(images_dir); images_dir.mkdir(parents=True, exist_ok=True)
    fname = f"wiki_{hashlib.sha1(image_url.encode()).hexdigest()[:10]}{ext}"
    (images_dir / fname).write_bytes(raw)
    url = f"{url_prefix.rstrip('/')}/{fname}"
    ct = (title or "Scientific Diagram").strip()
    cred = f"{ct} ({license_name or 'Wikimedia'})"
    return {"ok": True, "file": fname, "url": url, "title": ct, "caption": cred, "markdown": f"\n\n![{ct}]({url})\n*{cred}*\n\n"}

def resolve_diagram_tags(md_text: str, images_dir: pathlib.Path, url_prefix: str) -> str:
    if not md_text: return md_text
    def _repl(m):
        raw_q = m.group(1).strip()
        spec = raw_q if "|" in raw_q else match_offline_spec(raw_q)
        if not spec: return ""
        try: return save_offline_diagram(spec, images_dir, url_prefix)["markdown"]
        except Exception: return ""
    return re.sub(r"\[\[DIAGRAM:\s*([^\]]+)\]\]", _repl, md_text, flags=re.IGNORECASE)