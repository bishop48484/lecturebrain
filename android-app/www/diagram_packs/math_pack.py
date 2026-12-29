"""
LectureBrain Offline Mathematics Vector Diagram Pack (100% Offline, Exam-Accurate SVGs)
"""
from __future__ import annotations
import html
import math

PRESETS: list[dict] = [
    {"id": "math|unit_circle", "subject": "Maths", "group": "Trigonometry", "label": "Unit Circle & ASTC Quadrant Signs", "keywords": "unit circle trigonometry astc quadrant sin cos tan angles radians"},
    {"id": "math|conic_parabola", "subject": "Maths", "group": "Conic Sections", "label": "Parabola (y^2 = 4ax) - Focus, Directrix & Latus Rectum", "keywords": "parabola conic section focus directrix latus rectum vertex coordinate geometry"},
    {"id": "math|conic_ellipse", "subject": "Maths", "group": "Conic Sections", "label": "Ellipse (x^2/a^2 + y^2/b^2 = 1) - Foci & Eccentricity", "keywords": "ellipse conic section foci major minor axis eccentricity coordinate geometry"},
    {"id": "math|derivative_tangent", "subject": "Maths", "group": "Calculus", "label": "Derivative as Slope of Tangent & Secant Limit", "keywords": "derivative calculus tangent secant slope limit dy dx differentiation"},
    {"id": "math|definite_integral", "subject": "Maths", "group": "Calculus", "label": "Definite Integral as Area Under Curve (Riemann Sum)", "keywords": "definite integral area under curve riemann sum integration calculus"},
    {"id": "math|normal_distribution", "subject": "Maths", "group": "Probability & Stats", "label": "Normal Distribution Bell Curve (68-95-99.7 Rule)", "keywords": "normal distribution bell curve gaussian standard deviation sigma probability statistics"},
]


def _wrap(w: int, h: int, title: str, body: str, note: str) -> str:
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}" '
        'font-family="Segoe UI, Arial, Helvetica, sans-serif">\n'
        '  <defs>\n'
        '    <marker id="mDark" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M0 1 L9 5 L0 9 z" fill="#0f172a"/></marker>\n'
        '    <marker id="mRed" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M0 1 L9 5 L0 9 z" fill="#e11d48"/></marker>\n'
        '  </defs>\n'
        f'  <rect x="0" y="0" width="{w}" height="{h}" rx="12" fill="#ffffff" stroke="#cbd5e1" stroke-width="1.2"/>\n'
        f'  <rect x="0" y="0" width="{w}" height="38" rx="12" fill="#0f172a"/>\n'
        f'  <rect x="0" y="20" width="{w}" height="18" fill="#0f172a"/>\n'
        f'  <line x1="0" y1="38" x2="{w}" y2="38" stroke="#6366f1" stroke-width="2.5"/>\n'
        f'  <text x="18" y="24" font-size="13.5" font-weight="700" fill="#f8fafc">{html.escape(title)}</text>\n'
        f'  <text x="{w-18}" y="24" text-anchor="end" font-size="10.5" fill="#a5b4fc" font-weight="600">MATHS OFFLINE VECTOR</text>\n'
        f'  {body}\n'
        f'  <rect x="18" y="{h-40}" width="{w-36}" height="28" rx="6" fill="#f8fafc" stroke="#e2e8f0" stroke-width="1"/>\n'
        f'  <text x="{w/2:.1f}" y="{h-22}" text-anchor="middle" font-size="11.5" fill="#334155" font-weight="600">{html.escape(note)}</text>\n'
        '</svg>'
    )


def _unit_circle():
    cx, cy, r = 360, 194, 108
    px = cx + r * math.cos(math.radians(40))
    py = cy - r * math.sin(math.radians(40))
    body = f"""
    <line x1="150" y1="{cy}" x2="570" y2="{cy}" stroke="#334155" stroke-width="1.8" marker-end="url(#mDark)"/>
    <line x1="{cx}" y1="330" x2="{cx}" y2="62" stroke="#334155" stroke-width="1.8" marker-end="url(#mDark)"/>
    <circle cx="{cx}" cy="{cy}" r="{r}" fill="#eef2ff" fill-opacity="0.45" stroke="#4f46e5" stroke-width="2.6"/>
    <line x1="{cx}" y1="{cy}" x2="{px:.1f}" y2="{py:.1f}" stroke="#e11d48" stroke-width="2.8"/>
    <line x1="{px:.1f}" y1="{py:.1f}" x2="{px:.1f}" y2="{cy}" stroke="#059669" stroke-width="2.2" stroke-dasharray="4,3"/>
    <line x1="{cx}" y1="{cy}" x2="{px:.1f}" y2="{cy}" stroke="#2563eb" stroke-width="2.6"/>
    <circle cx="{px:.1f}" cy="{py:.1f}" r="5" fill="#e11d48"/>
    <text x="{px+10:.1f}" y="{py-6:.1f}" font-size="12" font-weight="700" fill="#be123c">P(cos t, sin t)</text>
    <text x="{(cx+px)/2:.1f}" y="{cy+16}" text-anchor="middle" font-size="11.5" font-weight="700" fill="#1d4ed8">cos t</text>
    <text x="{px+8:.1f}" y="{(cy+py)/2+4:.1f}" font-size="11.5" font-weight="700" fill="#047857">sin t</text>
    <text x="530" y="102" font-size="12.5" font-weight="800" fill="#047857">Q1: ALL (+)</text>
    <text x="190" y="102" text-anchor="end" font-size="12.5" font-weight="800" fill="#1d4ed8">Q2: SIN, CSC (+)</text>
    <text x="190" y="294" text-anchor="end" font-size="12.5" font-weight="800" fill="#b45309">Q3: TAN, COT (+)</text>
    <text x="530" y="294" font-size="12.5" font-weight="800" fill="#be123c">Q4: COS, SEC (+)</text>
    <text x="{cx+r+10}" y="{cy-6}" font-size="11" font-weight="700" fill="#334155">(1, 0) 0 deg</text>
    <text x="{cx+8}" y="{cy-r-8}" font-size="11" font-weight="700" fill="#334155">(0, 1) pi/2</text>
    <text x="{cx-r-8}" y="{cy-6}" text-anchor="end" font-size="11" font-weight="700" fill="#334155">(-1, 0) pi</text>
    <text x="{cx+8}" y="{cy+r+16}" font-size="11" font-weight="700" fill="#334155">(0, -1) 3pi/2</text>
    """
    return _wrap(720, 390, "Unit Circle (r = 1) & ASTC Trigonometric Signs", body, "Identity: sin^2(t) + cos^2(t) = 1 | ASTC: All Silver Tea Cups"), "Unit Circle & ASTC Signs", "Standard reference for trigonometric quadrant signs and exact radian values."


def _conic_parabola():
    vx, vy, a = 310, 195, 72
    pts = []
    for i in range(-22, 23):
        y = i * 5.2
        x = (y * y) / (4.0 * a)
        pts.append(f"{vx + x:.1f},{vy - y:.1f}")
    body = f"""
    <line x1="120" y1="{vy}" x2="640" y2="{vy}" stroke="#334155" stroke-width="1.8" marker-end="url(#mDark)"/>
    <line x1="{vx}" y1="326" x2="{vx}" y2="66" stroke="#334155" stroke-width="1.8" marker-end="url(#mDark)"/>
    <line x1="{vx-a}" y1="74" x2="{vx-a}" y2="318" stroke="#059669" stroke-width="2.4" stroke-dasharray="6,4"/>
    <text x="{vx-a-10}" y="102" text-anchor="end" font-size="12" font-weight="700" fill="#047857">Directrix</text>
    <text x="{vx-a-10}" y="118" text-anchor="end" font-size="11.5" font-weight="700" fill="#047857">x = -a</text>
    <polyline points="{' '.join(pts)}" fill="none" stroke="#2563eb" stroke-width="3.2"/>
    <line x1="{vx+a}" y1="{vy-2*a}" x2="{vx+a}" y2="{vy+2*a}" stroke="#e11d48" stroke-width="2.2" stroke-dasharray="5,3"/>
    <circle cx="{vx+a}" cy="{vy}" r="5" fill="#e11d48"/>
    <text x="{vx+a+10}" y="{vy+18}" font-size="12" font-weight="700" fill="#be123c">Focus S(a, 0)</text>
    <circle cx="{vx}" cy="{vy}" r="4.5" fill="#0f172a"/>
    <text x="{vx-10}" y="{vy+18}" text-anchor="end" font-size="11.5" font-weight="700">Vertex (0,0)</text>
    <text x="{vx+a+10}" y="{vy-2*a+10}" font-size="11.5" font-weight="700" fill="#be123c">L(a, 2a)</text>
    <text x="{vx+a+10}" y="{vy+2*a-4}" font-size="11.5" font-weight="700" fill="#be123c">L'(a, -2a)</text>
    <text x="530" y="108" font-size="13.5" font-weight="800" fill="#1d4ed8">y^2 = 4ax</text>
    <text x="530" y="130" font-size="11.5" fill="#334155">Latus Rectum = 4a</text>
    <text x="530" y="148" font-size="11.5" fill="#334155">Eccentricity e = 1</text>
    """
    return _wrap(720, 390, "Standard Parabola (y^2 = 4ax) - Key Elements", body, "Parametric Point: (at^2, 2at) | Focal Distance PS = PM = x + a"), "Standard Parabola y^2 = 4ax", "Every point P on the parabola is equidistant from Focus S and Directrix."


def _conic_ellipse():
    cx, cy, a, b = 360, 195, 175, 102
    c = math.sqrt(a * a - b * b)
    body = f"""
    <line x1="115" y1="{cy}" x2="605" y2="{cy}" stroke="#334155" stroke-width="1.8" marker-end="url(#mDark)"/>
    <line x1="{cx}" y1="326" x2="{cx}" y2="66" stroke="#334155" stroke-width="1.8" marker-end="url(#mDark)"/>
    <ellipse cx="{cx}" cy="{cy}" rx="{a}" ry="{b}" fill="#eef2ff" fill-opacity="0.6" stroke="#4f46e5" stroke-width="3"/>
    <circle cx="{cx-c:.1f}" cy="{cy}" r="5" fill="#e11d48"/>
    <circle cx="{cx+c:.1f}" cy="{cy}" r="5" fill="#e11d48"/>
    <line x1="{cx-c:.1f}" y1="{cy}" x2="{cx+75}" y2="{cy-92}" stroke="#059669" stroke-width="2" stroke-dasharray="5,3"/>
    <line x1="{cx+c:.1f}" y1="{cy}" x2="{cx+75}" y2="{cy-92}" stroke="#059669" stroke-width="2" stroke-dasharray="5,3"/>
    <circle cx="{cx+75}" cy="{cy-92}" r="4.5" fill="#059669"/>
    <text x="{cx+86}" y="{cy-94}" font-size="12" font-weight="700" fill="#047857">P(x, y): PF1 + PF2 = 2a</text>
    <text x="{cx-c:.1f}" y="{cy+20}" text-anchor="middle" font-size="11.5" font-weight="700" fill="#be123c">F1(-ae, 0)</text>
    <text x="{cx+c:.1f}" y="{cy+20}" text-anchor="middle" font-size="11.5" font-weight="700" fill="#be123c">F2(ae, 0)</text>
    <text x="{cx+a+8}" y="{cy-8}" font-size="11.5" font-weight="700" fill="#1e3a8a">A(a, 0)</text>
    <text x="{cx-a-8}" y="{cy-8}" text-anchor="end" font-size="11.5" font-weight="700" fill="#1e3a8a">A'(-a, 0)</text>
    <text x="{cx+10}" y="{cy-b-8}" font-size="11.5" font-weight="700" fill="#1e3a8a">B(0, b)</text>
    <text x="{cx+10}" y="{cy+b+16}" font-size="11.5" font-weight="700" fill="#1e3a8a">B'(0, -b)</text>
    """
    return _wrap(720, 390, "Standard Ellipse (x^2/a^2 + y^2/b^2 = 1, a > b)", body, "b^2 = a^2(1 - e^2) | Major Axis = 2a | Minor Axis = 2b | Latus Rectum = 2b^2/a"), "Standard Ellipse", "Sum of focal distances PF1 + PF2 is constant (= 2a) for all points on the ellipse."


def _derivative_tangent():
    pts = [f"{110 + i*14:.1f},{300 - 0.00072*(i*14)**2:.1f}" for i in range(34)]
    body = f"""
    <line x1="90" y1="304" x2="640" y2="304" stroke="#0f172a" stroke-width="2" marker-end="url(#mDark)"/>
    <line x1="110" y1="322" x2="110" y2="66" stroke="#0f172a" stroke-width="2" marker-end="url(#mDark)"/>
    <polyline points="{' '.join(pts)}" fill="none" stroke="#2563eb" stroke-width="3.2"/>
    <line x1="180" y1="296" x2="540" y2="122" stroke="#e11d48" stroke-width="2.6"/>
    <line x1="286" y1="245" x2="500" y2="115" stroke="#059669" stroke-width="2.2" stroke-dasharray="6,4"/>
    <circle cx="310" cy="233" r="5.5" fill="#e11d48"/>
    <circle cx="468" cy="135" r="5" fill="#059669"/>
    <line x1="310" y1="233" x2="468" y2="233" stroke="#94a3b8" stroke-width="1.4" stroke-dasharray="4,3"/>
    <line x1="468" y1="233" x2="468" y2="135" stroke="#94a3b8" stroke-width="1.4" stroke-dasharray="4,3"/>
    <text x="389" y="250" text-anchor="middle" font-size="12" font-weight="700" fill="#475569">h = Delta x</text>
    <text x="478" y="190" font-size="12" font-weight="700" fill="#475569">Delta y</text>
    <text x="275" y="220" text-anchor="end" font-size="12" font-weight="700" fill="#be123c">P(x, f(x))</text>
    <text x="478" y="128" font-size="12" font-weight="700" fill="#047857">Q(x+h, f(x+h))</text>
    <text x="546" y="122" font-size="12" font-weight="700" fill="#be123c">Tangent (slope = f'(x))</text>
    <text x="150" y="98" font-size="12.5" font-weight="700" fill="#1d4ed8">As h -&gt; 0, Secant PQ -&gt; Tangent at P</text>
    """
    return _wrap(720, 390, "Geometric Meaning of Derivative (Slope of Tangent)", body, "f'(x) = dy/dx = lim (h -> 0) [ f(x + h) - f(x) ] / h"), "Derivative as Slope of Tangent", "Instantaneous rate of change equals the slope of the tangent line at x."


def _definite_integral():
    def _f(x_norm: float) -> float:
        return 190 - 75 * math.sin(x_norm * 2.5 + 0.5) - 30 * x_norm
    rects = []
    n = 10
    x0, x1 = 170.0, 550.0
    dx = (x1 - x0) / n
    for i in range(n):
        rx = x0 + i * dx
        ry = _f((i + 0.5) / n)
        rects.append(f'<rect x="{rx:.1f}" y="{ry:.1f}" width="{dx-2:.1f}" height="{302-ry:.1f}" fill="#c7d2fe" fill-opacity="0.72" stroke="#4f46e5" stroke-width="1.2"/>')
    cpts = [f"{120 + i*12:.1f},{_f((120 + i*12 - x0)/(x1 - x0)):.1f}" for i in range(42)]
    body = f"""
    <line x1="90" y1="302" x2="645" y2="302" stroke="#0f172a" stroke-width="2" marker-end="url(#mDark)"/>
    <line x1="115" y1="322" x2="115" y2="66" stroke="#0f172a" stroke-width="2" marker-end="url(#mDark)"/>
    {''.join(rects)}
    <polyline points="{' '.join(cpts)}" fill="none" stroke="#e11d48" stroke-width="3.2"/>
    <text x="{x0}" y="322" text-anchor="middle" font-size="12.5" font-weight="700" fill="#0f172a">x = a</text>
    <text x="{x1}" y="322" text-anchor="middle" font-size="12.5" font-weight="700" fill="#0f172a">x = b</text>
    <text x="580" y="130" font-size="13" font-weight="700" fill="#be123c">y = f(x)</text>
    <text x="360" y="254" text-anchor="middle" font-size="13.5" font-weight="800" fill="#312e81">Area = Integral from a to b of f(x) dx</text>
    <text x="360" y="274" text-anchor="middle" font-size="11.5" font-weight="600" fill="#4338ca">Strip width = dx | Strip height = f(x_i)</text>
    """
    return _wrap(720, 390, "Definite Integral - Area Under Curve (Riemann Sum)", body, "Fundamental Theorem of Calculus: Integral(a to b) f(x) dx = F(b) - F(a)"), "Definite Integral", "Limit of sum of rectangular strips f(x_i)*dx as n -> infinity."


def _normal_distribution():
    mu, sig = 360.0, 82.0
    pts = []
    for i in range(121):
        x = 90 + i * 4.5
        z = (x - mu) / sig
        y = 300 - 200 * math.exp(-0.5 * z * z)
        pts.append(f"{x:.1f},{y:.1f}")
    body = f"""
    <line x1="72" y1="300" x2="652" y2="300" stroke="#0f172a" stroke-width="2" marker-end="url(#mDark)"/>
    <polyline points="{' '.join(pts)}" fill="none" stroke="#2563eb" stroke-width="3.2"/>
    <line x1="{mu}" y1="98" x2="{mu}" y2="300" stroke="#e11d48" stroke-width="2" stroke-dasharray="5,3"/>
    <line x1="{mu-sig}" y1="178" x2="{mu-sig}" y2="300" stroke="#059669" stroke-width="1.6" stroke-dasharray="4,3"/>
    <line x1="{mu+sig}" y1="178" x2="{mu+sig}" y2="300" stroke="#059669" stroke-width="1.6" stroke-dasharray="4,3"/>
    <line x1="{mu-2*sig}" y1="272" x2="{mu-2*sig}" y2="300" stroke="#7c3aed" stroke-width="1.4" stroke-dasharray="4,3"/>
    <line x1="{mu+2*sig}" y1="272" x2="{mu+2*sig}" y2="300" stroke="#7c3aed" stroke-width="1.4" stroke-dasharray="4,3"/>
    <text x="{mu}" y="318" text-anchor="middle" font-size="11.5" font-weight="700" fill="#be123c">mu</text>
    <text x="{mu-sig}" y="318" text-anchor="middle" font-size="11" font-weight="700" fill="#047857">-1s</text>
    <text x="{mu+sig}" y="318" text-anchor="middle" font-size="11" font-weight="700" fill="#047857">+1s</text>
    <text x="{mu-2*sig}" y="318" text-anchor="middle" font-size="11" font-weight="700" fill="#6d28d9">-2s</text>
    <text x="{mu+2*sig}" y="318" text-anchor="middle" font-size="11" font-weight="700" fill="#6d28d9">+2s</text>
    <text x="{mu-3*sig}" y="318" text-anchor="middle" font-size="11" font-weight="700" fill="#475569">-3s</text>
    <text x="{mu+3*sig}" y="318" text-anchor="middle" font-size="11" font-weight="700" fill="#475569">+3s</text>
    <text x="{mu-40}" y="235" text-anchor="middle" font-size="12" font-weight="700" fill="#1e3a8a">34.1%</text>
    <text x="{mu+40}" y="235" text-anchor="middle" font-size="12" font-weight="700" fill="#1e3a8a">34.1%</text>
    <text x="{mu}" y="138" text-anchor="middle" font-size="12" font-weight="800" fill="#047857">&lt;-- 68.2% within +/-1 sigma --&gt;</text>
    <text x="{mu}" y="84" text-anchor="middle" font-size="12" font-weight="700" fill="#6d28d9">95.4% within +/-2 sigma  |  99.7% within +/-3 sigma</text>
    """
    return _wrap(720, 390, "Normal (Gaussian) Distribution & Empirical Rule", body, "Mean = Median = Mode = mu | Total Area = 1 | Z-score: Z = (X - mu) / sigma"), "Normal Distribution Curve", "Symmetric bell curve governed by mean (mu) and standard deviation (sigma)."


_DRAWERS = {
    "math|unit_circle": _unit_circle,
    "math|conic_parabola": _conic_parabola,
    "math|conic_ellipse": _conic_ellipse,
    "math|derivative_tangent": _derivative_tangent,
    "math|definite_integral": _definite_integral,
    "math|normal_distribution": _normal_distribution,
}


def render(spec: str) -> tuple[str, str, str] | None:
    fn = _DRAWERS.get(spec)
    return fn() if fn else None