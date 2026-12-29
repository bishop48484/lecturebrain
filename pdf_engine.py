"""LectureBrain Native A4 Vector PDF Engine (Zero-Browser ReportLab)."""
from __future__ import annotations
import html as _html, io, os, pathlib, re, xml.etree.ElementTree as ET
from reportlab.graphics.shapes import Circle, Drawing, Ellipse, Line, Path, Polygon, PolyLine, Rect, String
from reportlab.lib import colors
from reportlab.lib.enums import TA_CENTER
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.units import mm
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import Image as RLImage, KeepTogether, Paragraph, SimpleDocTemplate, Spacer, Table, TableStyle
_FONTS_READY = False
_F_SANS, _F_SANS_B, _F_INK = "Helvetica", "Helvetica-Bold", "Helvetica"
def _init_fonts(base_dir: pathlib.Path | None = None):
    global _FONTS_READY, _F_SANS, _F_SANS_B, _F_INK
    if _FONTS_READY: return
    win = pathlib.Path(os.environ.get("WINDIR", r"C:\Windows")) / "Fonts"
    for name, cands in (("LBSans", [win / "segoeui.ttf", win / "arial.ttf"]), ("LBSansB", [win / "segoeuib.ttf", win / "arialbd.ttf"])):
        for p in cands:
            if p.exists():
                try: pdfmetrics.registerFont(TTFont(name, str(p))); break
                except Exception: pass
    reg = set(pdfmetrics.getRegisteredFontNames())
    if "LBSans" in reg: _F_SANS = "LBSans"
    if "LBSansB" in reg: _F_SANS_B = "LBSansB"
    if "LBSans" in reg:
        try: pdfmetrics.registerFontFamily("LBSans", normal="LBSans", bold=_F_SANS_B, italic="LBSans", boldItalic=_F_SANS_B)
        except Exception: pass
    ink_cands = []
    if base_dir: ink_cands.append(base_dir / "ui" / "vendor" / "patrick-hand.ttf")
    ink_cands += [pathlib.Path(__file__).resolve().parent / "ui" / "vendor" / "patrick-hand.ttf", win / "segoepr.ttf", win / "comic.ttf"]
    for p in ink_cands:
        if p.exists():
            try:
                pdfmetrics.registerFont(TTFont("LBInk", str(p)))
                pdfmetrics.registerFontFamily("LBInk", normal="LBInk", bold="LBInk", italic="LBInk", boldItalic="LBInk")
                _F_INK = "LBInk"; break
            except Exception: pass
    if _F_INK == "Helvetica": _F_INK = _F_SANS
    _FONTS_READY = True
_LATEX_MAP = {
    "alpha": chr(0x03B1), "beta": chr(0x03B2), "gamma": chr(0x03B3), "delta": chr(0x03B4), "Delta": chr(0x0394),
    "theta": chr(0x03B8), "lambda": chr(0x03BB), "mu": chr(0x03BC), "pi": chr(0x03C0), "sigma": chr(0x03C3),
    "omega": chr(0x03C9), "Omega": chr(0x03A9), "phi": chr(0x03C6), "rho": chr(0x03C1), "eta": chr(0x03B7),
    "times": chr(0x00D7), "cdot": chr(0x00B7), "div": chr(0x00F7), "pm": chr(0x00B1), "mp": chr(0x2213),
    "le": chr(0x2264), "leq": chr(0x2264), "ge": chr(0x2265), "geq": chr(0x2265), "neq": chr(0x2260),
    "approx": chr(0x2248), "propto": chr(0x221D), "infty": chr(0x221E), "degree": chr(0x00B0), "circ": chr(0x00B0),
    "rightarrow": chr(0x2192), "to": chr(0x2192), "leftarrow": chr(0x2190), "Rightarrow": chr(0x21D2), "leftrightarrow": chr(0x2194),
}
def _tex_to_rl(expr: str) -> str:
    s = (expr or "").strip()
    for _ in range(3):
        s = re.sub(r"\\frac\{([^{}]+)\}\{([^{}]+)\}", lambda m: "(" + m.group(1) + ")/(" + m.group(2) + ")", s)
        s = re.sub(r"\\sqrt\{([^{}]+)\}", lambda m: chr(0x221A) + "(" + m.group(1) + ")", s)
        s = re.sub(r"\\text\{([^{}]+)\}", lambda m: m.group(1), s)
        s = re.sub(r"\\mathrm\{([^{}]+)\}", lambda m: m.group(1), s)
    for k, v in _LATEX_MAP.items():
        s = re.sub(r"\\" + k + r"\b", lambda _m, val=v: val, s)
    s = re.sub(r"\\(left|right|quad|qquad|,|;|!)", " ", s)
    s = _html.escape(s)
    s = re.sub(r"\^\{([^{}]+)\}", lambda m: "<super>" + m.group(1) + "</super>", s)
    s = re.sub(r"\^([A-Za-z0-9+\-])", lambda m: "<super>" + m.group(1) + "</super>", s)
    s = re.sub(r"_\{([^{}]+)\}", lambda m: "<sub>" + m.group(1) + "</sub>", s)
    s = re.sub(r"_([A-Za-z0-9+\-])", lambda m: "<sub>" + m.group(1) + "</sub>", s)
    s = s.replace("{", "").replace("}", "").replace("\\", "")
    return f"<font name=\"{_F_SANS}\"><b>{s}</b></font>"
def _inline_md(text: str, use_ink: bool) -> str:
    tokens = []
    def _hold_math(m):
        idx = len(tokens); tokens.append(_tex_to_rl(m.group(1))); return f"@@TOK{idx}@@"
    def _hold_code(m):
        idx = len(tokens); tokens.append(f"<font name=\"Courier\">{_html.escape(m.group(1))}</font>"); return f"@@TOK{idx}@@"
    s = re.sub(r"\$\$(.+?)\$\$", _hold_math, text or "")
    s = re.sub(r"\$(.+?)\$", _hold_math, s)
    s = re.sub(r"`([^`]+)`", _hold_code, s)
    s = _html.escape(s)
    if use_ink:
        s = re.sub(r"\*\*([^*]+)\*\*", lambda m: "<b>" + m.group(1) + "</b>", s)
        s = re.sub(r"(?<!\*)\*([^*]+)\*(?!\*)", lambda m: "<u><b>" + m.group(1) + "</b></u>", s)
        s = re.sub(r"\b(Eg\.?:)", lambda m: "<u><b>" + m.group(1) + "</b></u>", s)
    else:
        s = re.sub(r"\*\*([^*]+)\*\*", lambda m: f"<font name=\"{_F_SANS_B}\" color=\"#1D4ED8\">{m.group(1)}</font>", s)
        s = re.sub(r"(?<!\*)\*([^*]+)\*(?!\*)", lambda m: "<i>" + m.group(1) + "</i>", s)
    arr = f"<font name=\"{_F_SANS}\">{chr(0x2192)}</font>"
    s = s.replace(chr(0x2192), arr).replace("-&gt;", arr)
    for idx, val in enumerate(tokens):
        s = s.replace(f"@@TOK{idx}@@", val)
    return s
def _safe_para(markup: str, style):
    try: return Paragraph(markup, style)
    except Exception: return Paragraph(_html.escape(re.sub(r"<[^>]+>", "", markup or "")), style)
def _parse_color(val: str | None):
    v = (val or "").strip().lower()
    if not v or v == "none" or v == "transparent": return None
    try: return colors.HexColor(v) if v.startswith("#") else getattr(colors, v, None)
    except Exception: return None
def _add_svg_path(d, d_str: str, fx, fy, fl, st, swid):
    toks = re.findall(r"[MLQZmlqz]|-?\d+(?:\.\d+)?", d_str or "")
    if not toks: return
    p = Path(fillColor=fl, strokeColor=st, strokeWidth=swid)
    i, cx, cy, cmd = 0, 0.0, 0.0, ""
    while i < len(toks):
        if toks[i].isalpha(): cmd = toks[i]; i += 1; continue
        if cmd == "M" and i + 1 < len(toks):
            cx, cy = float(toks[i]), float(toks[i+1]); p.moveTo(fx(cx), fy(cy)); i += 2; cmd = "L"
        elif cmd == "L" and i + 1 < len(toks):
            cx, cy = float(toks[i]), float(toks[i+1]); p.lineTo(fx(cx), fy(cy)); i += 2
        elif cmd == "Q" and i + 3 < len(toks):
            qx, qy, nx, ny = float(toks[i]), float(toks[i+1]), float(toks[i+2]), float(toks[i+3])
            c1x, c1y = cx + (2.0/3.0)*(qx - cx), cy + (2.0/3.0)*(qy - cy)
            c2x, c2y = nx + (2.0/3.0)*(qx - nx), ny + (2.0/3.0)*(qy - ny)
            p.curveTo(fx(c1x), fy(c1y), fx(c2x), fy(c2y), fx(nx), fy(ny))
            cx, cy = nx, ny; i += 4
        else: i += 1
    if "Z" in toks or "z" in toks: p.closePath()
    d.add(p)
def _svg_to_drawing(svg_path: pathlib.Path, max_w: float, max_h: float):
    try:
        root = ET.fromstring(svg_path.read_text(encoding="utf-8", errors="ignore"))
        vb = (root.attrib.get("viewBox") or "0 0 640 360").replace(",", " ").split()
        sw = float(vb[2]) if len(vb) >= 4 else float(re.sub(r"[^0-9.]", "", root.attrib.get("width", "640")) or 640)
        sh = float(vb[3]) if len(vb) >= 4 else float(re.sub(r"[^0-9.]", "", root.attrib.get("height", "360")) or 360)
        sc = min(max_w / max(1.0, sw), max_h / max(1.0, sh))
        d = Drawing(sw * sc, sh * sc)
        def fx(x): return float(x) * sc
        def fy(y): return (sh - float(y)) * sc
        for el in root.iter():
            tag = el.tag.split("}")[-1].lower()
            st, fl = _parse_color(el.attrib.get("stroke")), _parse_color(el.attrib.get("fill"))
            swid = float(el.attrib.get("stroke-width", "1.4")) * sc
            if tag == "rect":
                w, h = float(el.attrib.get("width", 0)) * sc, float(el.attrib.get("height", 0)) * sc
                d.add(Rect(fx(el.attrib.get("x", 0)), fy(float(el.attrib.get("y", 0)) + float(el.attrib.get("height", 0))), w, h, fillColor=fl, strokeColor=st, strokeWidth=swid))
            elif tag == "line":
                d.add(Line(fx(el.attrib.get("x1", 0)), fy(el.attrib.get("y1", 0)), fx(el.attrib.get("x2", 0)), fy(el.attrib.get("y2", 0)), strokeColor=st or colors.black, strokeWidth=swid))
            elif tag == "path":
                try: _add_svg_path(d, el.attrib.get("d", ""), fx, fy, fl, st, swid)
                except Exception: pass
            elif tag == "circle":
                d.add(Circle(fx(el.attrib.get("cx", 0)), fy(el.attrib.get("cy", 0)), float(el.attrib.get("r", 3)) * sc, fillColor=fl, strokeColor=st, strokeWidth=swid))
            elif tag == "ellipse":
                d.add(Ellipse(fx(el.attrib.get("cx", 0)), fy(el.attrib.get("cy", 0)), float(el.attrib.get("rx", 4)) * sc, float(el.attrib.get("ry", 4)) * sc, fillColor=fl, strokeColor=st, strokeWidth=swid))
            elif tag in ("polygon", "polyline"):
                nums = [float(n) for n in re.findall(r"-?\d+(?:\.\d+)?", el.attrib.get("points", ""))]
                pts = []
                for i in range(0, len(nums) - 1, 2): pts += [fx(nums[i]), fy(nums[i+1])]
                if len(pts) >= 4:
                    d.add(Polygon(pts, fillColor=fl, strokeColor=st, strokeWidth=swid) if tag == "polygon" else PolyLine(pts, strokeColor=st or colors.black, strokeWidth=swid))
            elif tag == "text" and (el.text or "").strip():
                anc = {"middle": "middle", "end": "end"}.get((el.attrib.get("text-anchor") or "").lower(), "start")
                fsz = max(5.5, float(re.sub(r"[^0-9.]", "", el.attrib.get("font-size", "11")) or 11) * sc)
                d.add(String(fx(el.attrib.get("x", 0)), fy(el.attrib.get("y", 0)), (el.text or "").strip(), fontName=_F_SANS, fontSize=fsz, fillColor=fl or colors.HexColor("#0F172A"), textAnchor=anc))
        return d
    except Exception: return None
def _make_img_flowable(url: str, sessions_dir: pathlib.Path | None, session_id: str, max_w: float, max_h: float):
    m = re.search(r"/sessions/([^/]+)/images/([^/?#]+)", url or "")
    img_path = None
    if m and sessions_dir: img_path = sessions_dir / m.group(1) / "images" / m.group(2)
    elif sessions_dir and session_id: img_path = sessions_dir / session_id / "images" / pathlib.Path(url or "").name
    if not img_path or not img_path.exists(): return None
    if img_path.suffix.lower() == ".svg": return _svg_to_drawing(img_path, max_w, max_h)
    try:
        from PIL import Image as PILImage
        with PILImage.open(img_path) as im:
            im = im.convert("RGB"); iw, ih = im.size
            sc = min(max_w / max(1, iw), max_h / max(1, ih))
            buf = io.BytesIO(); im.save(buf, format="PNG"); buf.seek(0)
            return RLImage(buf, width=iw * sc, height=ih * sc)
    except Exception: return None
def render_markdown_to_pdf(md_text: str, title: str = "Lecture Notes", use_ink: bool = False, compact: bool = True, sessions_dir: pathlib.Path | None = None, session_id: str = "", base_dir: pathlib.Path | None = None) -> bytes:
    _init_fonts(base_dir)
    buf = io.BytesIO()
    margin_x = 15 * mm if compact else 17 * mm
    margin_y = 14 * mm if compact else 16 * mm
    doc = SimpleDocTemplate(buf, pagesize=A4, leftMargin=margin_x, rightMargin=margin_x, topMargin=margin_y, bottomMargin=margin_y, title=title)
    usable_w = A4[0] - 2 * margin_x
    body_font = _F_INK if use_ink else _F_SANS
    body_sz = (11.2 if compact else 12.6) if use_ink else (9.6 if compact else 10.6)
    body_lead = body_sz * (1.30 if compact else 1.38)
    st_subj = ParagraphStyle("LBSubj", fontName=_F_SANS_B, fontSize=8.5, leading=11, textColor=colors.HexColor("#BE123C"), alignment=TA_CENTER)
    st_chap = ParagraphStyle("LBChap", fontName=body_font if use_ink else _F_SANS_B, fontSize=18 if use_ink else 16.5, leading=22, textColor=colors.HexColor("#0F172A"), spaceAfter=4)
    st_h2 = ParagraphStyle("LBH2", fontName=body_font if use_ink else _F_SANS_B, fontSize=13.5 if use_ink else 11.5, leading=16, textColor=colors.HexColor("#5B21B6" if use_ink else "#1E1B4B"), spaceBefore=8, spaceAfter=3, keepWithNext=True)
    st_body = ParagraphStyle("LBBody", fontName=body_font, fontSize=body_sz, leading=body_lead, textColor=colors.HexColor("#111827"), spaceAfter=2.5)
    st_bul = ParagraphStyle("LBBul", parent=st_body, leftIndent=11, firstLineIndent=-11, spaceAfter=2.2)
    st_cell = ParagraphStyle("LBCell", fontName=body_font, fontSize=max(8.8, body_sz - 0.6), leading=max(11.5, body_lead - 0.8), textColor=colors.HexColor("#111827"))
    st_th = ParagraphStyle("LBTh", fontName=body_font if use_ink else _F_SANS_B, fontSize=max(9.2, body_sz), leading=max(12, body_lead), alignment=TA_CENTER, textColor=colors.HexColor("#111827"))
    st_cap = ParagraphStyle("LBCap", fontName=_F_SANS, fontSize=8.2, leading=10.5, alignment=TA_CENTER, textColor=colors.HexColor("#475569"), spaceAfter=4)
    story = []
    lines = (md_text or "").replace("\r\n", "\n").split("\n")
    i, n, tbl_count, in_code = 0, len(lines), 0, False
    while i < n:
        s = lines[i].strip()
        if s.startswith("```"): in_code = not in_code; i += 1; continue
        if in_code or not s or s == "---" or s == "***": i += 1; continue
        if s.startswith("# ") and not s.startswith("## "):
            raw_h = s[2:].strip()
            if "|" in raw_h:
                subj, chap = [p.strip() for p in raw_h.split("|", 1)]
                pill = Table([[_safe_para(_html.escape(subj.upper()), st_subj)]], colWidths=[min(70 * mm, max(32 * mm, len(subj) * 3.1 * mm + 12 * mm))])
                pill.setStyle(TableStyle([("BACKGROUND", (0,0), (-1,-1), colors.HexColor("#FFF1F2")), ("BOX", (0,0), (-1,-1), 0.9, colors.HexColor("#FB7185")), ("TOPPADDING", (0,0), (-1,-1), 2), ("BOTTOMPADDING", (0,0), (-1,-1), 2), ("ALIGN", (0,0), (-1,-1), "CENTER")]))
                pill.hAlign = "CENTER"
                story += [pill, Spacer(1, 3 * mm), _safe_para(_html.escape(chap), st_chap)]
            else: story.append(_safe_para(_html.escape(raw_h), st_chap))
            rule = Table([[""]], colWidths=[usable_w], rowHeights=[1.6])
            rule.setStyle(TableStyle([("BACKGROUND", (0,0), (-1,-1), colors.HexColor("#E11D48"))]))
            story += [rule, Spacer(1, 3.5 * mm)]; i += 1; continue
        if s.startswith("## ") or s.startswith("### "):
            htxt = re.sub(r"^#{2,4}\s+", "", s).strip()
            if use_ink:
                htbl = Table([[_safe_para(_inline_md(htxt, True), st_h2)]], colWidths=[usable_w])
                htbl.setStyle(TableStyle([("LINEBELOW", (0,0), (-1,-1), 1.1, colors.HexColor("#7C3AED")), ("LEFTPADDING", (0,0), (-1,-1), 0), ("RIGHTPADDING", (0,0), (-1,-1), 0), ("TOPPADDING", (0,0), (-1,-1), 4), ("BOTTOMPADDING", (0,0), (-1,-1), 2)]))
                story.append(htbl)
            else:
                htbl = Table([[_safe_para(_inline_md(htxt, False), st_h2)]], colWidths=[usable_w])
                htbl.setStyle(TableStyle([("BACKGROUND", (0,0), (-1,-1), colors.HexColor("#EEF2FF")), ("LINEBEFORE", (0,0), (0,-1), 2.5, colors.HexColor("#4338CA")), ("LEFTPADDING", (0,0), (-1,-1), 7), ("TOPPADDING", (0,0), (-1,-1), 3), ("BOTTOMPADDING", (0,0), (-1,-1), 3)]))
                story += [Spacer(1, 2.5 * mm), htbl, Spacer(1, 1.5 * mm)]
            i += 1; continue
        if s.startswith("![") and "](" in s:
            m_im = re.match(r"!\[([^\]]*)\]\(([^)]+)\)", s)
            if m_im:
                fl = _make_img_flowable(m_im.group(2), sessions_dir, session_id, usable_w, 66 * mm)
                if fl:
                    fl.hAlign = "CENTER"; grp = [Spacer(1, 2 * mm), fl]
                    if m_im.group(1): grp.append(_safe_para(_html.escape(m_im.group(1)), st_cap))
                    story.append(KeepTogether(grp))
            i += 1; continue
        if s.startswith("|") and "|" in s[1:]:
            rows_raw = []
            while i < n and lines[i].strip().startswith("|"): rows_raw.append(lines[i].strip()); i += 1
            parsed = []
            for rline in rows_raw:
                cells = [c.strip() for c in rline.strip("|").split("|")]
                if all(re.match(r"^:?-{2,}:?$", c or "") for c in cells): continue
                parsed.append(cells)
            if parsed:
                ncols = max(len(r) for r in parsed); tbl_count += 1; data = []
                for r_idx, row in enumerate(parsed):
                    row = row + [""] * (ncols - len(row))
                    st_use = st_th if r_idx == 0 else st_cell
                    data.append([_safe_para(_inline_md(c, use_ink), st_use) for c in row])
                t = Table(data, colWidths=[usable_w / ncols] * ncols, repeatRows=1)
                ts = [("GRID", (0,0), (-1,-1), 0.9 if use_ink else 0.6, colors.HexColor("#1F2937" if use_ink else "#94A3B8")), ("VALIGN", (0,0), (-1,-1), "TOP"), ("TOPPADDING", (0,0), (-1,-1), 4), ("BOTTOMPADDING", (0,0), (-1,-1), 4), ("LEFTPADDING", (0,0), (-1,-1), 6), ("RIGHTPADDING", (0,0), (-1,-1), 6)]
                if use_ink:
                    if tbl_count % 2 == 1:
                        ts.append(("BACKGROUND", (0,0), (0,0), colors.HexColor("#FEF9C3")))
                        if ncols > 1: ts.append(("BACKGROUND", (1,0), (1,0), colors.HexColor("#E0F2FE")))
                        if ncols > 2: ts.append(("BACKGROUND", (2,0), (-1,0), colors.HexColor("#F3E8FF")))
                    else:
                        ts.append(("BACKGROUND", (0,0), (0,0), colors.HexColor("#FFEDD5")))
                        if ncols > 1: ts.append(("BACKGROUND", (1,0), (1,0), colors.HexColor("#ECFCCB")))
                        if ncols > 2: ts.append(("BACKGROUND", (2,0), (-1,0), colors.HexColor("#E0E7FF")))
                else: ts.append(("BACKGROUND", (0,0), (-1,0), colors.HexColor("#E2E8F0")))
                t.setStyle(TableStyle(ts))
                story += [Spacer(1, 2 * mm), t, Spacer(1, 2.5 * mm)]
            continue
        if s.startswith(">"):
            q_lines = []
            while i < n and lines[i].strip().startswith(">"): q_lines.append(lines[i].strip().lstrip(">").strip()); i += 1
            qtxt, kind = " ".join(q_lines), "KEY"
            mk = re.match(r"^\[!(KEY|TRAP|BRAIN|NOTE)\]\s*", qtxt, re.I)
            if mk: kind = mk.group(1).upper(); qtxt = qtxt[mk.end():].strip()
            bg_c, bd_c = {"KEY": ("#ECFEFF", "#0284C7"), "TRAP": ("#FFF1F2", "#DC2626"), "NOTE": ("#FEFCE8", "#CA8A04"), "BRAIN": ("#F5F3FF", "#7C3AED")}.get(kind, ("#F8FAFC", "#475569"))
            box = Table([[_safe_para(_inline_md(qtxt, use_ink), st_body)]], colWidths=[usable_w])
            box.setStyle(TableStyle([("BACKGROUND", (0,0), (-1,-1), colors.HexColor(bg_c)), ("BOX", (0,0), (-1,-1), 0.7, colors.HexColor("#CBD5E1")), ("LINEBEFORE", (0,0), (0,-1), 3.0, colors.HexColor(bd_c)), ("LEFTPADDING", (0,0), (-1,-1), 8), ("RIGHTPADDING", (0,0), (-1,-1), 8), ("TOPPADDING", (0,0), (-1,-1), 4.5), ("BOTTOMPADDING", (0,0), (-1,-1), 4.5)]))
            story += [Spacer(1, 1.5 * mm), KeepTogether([box]), Spacer(1, 2 * mm)]; continue
        mb = re.match(r"^[-*]\s+(.+)$", s)
        if mb:
            item = mb.group(1).strip()
            if use_ink:
                mt = re.match(r"^\*\*([^*:]+):?\*\*:?\s*(.*)$", item)
                if mt: txt = f"<font color=\"#DC2626\"><b>* {_html.escape(mt.group(1).strip())}</b> <font name=\"{_F_SANS}\">{chr(0x2192)}</font></font> {_inline_md(mt.group(2), True)}"
                else: txt = f"<font color=\"#DC2626\"><b>*</b></font> {_inline_md(item, True)}"
            else: txt = f"<font color=\"#E11D48\">{chr(0x2022)}</font> {_inline_md(item, False)}"
            story.append(_safe_para(txt, st_bul)); i += 1; continue
        mn = re.match(r"^(\d+\.)\s+(.+)$", s)
        if mn: story.append(_safe_para(f"<b>{mn.group(1)}</b> {_inline_md(mn.group(2), use_ink)}", st_bul)); i += 1; continue
        story.append(_safe_para(_inline_md(s, use_ink), st_body)); i += 1
    if not story: story.append(_safe_para("Empty Chapter", st_body))
    def _draw_footer(canv, doc_obj):
        canv.saveState(); canv.setFont(_F_SANS, 7.8); canv.setFillColor(colors.HexColor("#64748B"))
        canv.drawString(margin_x, 8 * mm, "LectureBrain")
        canv.drawRightString(A4[0] - margin_x, 8 * mm, f"Page {doc_obj.page}")
        canv.restoreState()
    doc.build(story, onFirstPage=_draw_footer, onLaterPages=_draw_footer)
    return buf.getvalue()
