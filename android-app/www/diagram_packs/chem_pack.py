"""
LectureBrain Offline Chemistry Vector Diagram Pack (100% Offline, Exam-Accurate SVGs)
"""
from __future__ import annotations
import html

PRESETS: list[dict] = [
    {"id": "chem|daniell_cell", "subject": "Chemistry", "group": "Electrochemistry", "label": "Daniell Galvanic Cell (Zn / Cu + Salt Bridge)", "keywords": "daniell galvanic electrochemical cell anode cathode salt bridge zinc copper redox"},
    {"id": "chem|orbital_shapes", "subject": "Chemistry", "group": "Atomic Structure", "label": "Atomic Orbitals - s, px, py, pz & dxy Shapes", "keywords": "atomic orbital shapes s p d px py pz dxy quantum chemistry electron cloud"},
    {"id": "chem|reaction_energy", "subject": "Chemistry", "group": "Chemical Kinetics", "label": "Activation Energy Profile (Uncatalyzed vs Catalyzed)", "keywords": "activation energy catalyst exothermic transition state enthalpy kinetics reaction coordinate"},
    {"id": "chem|benzene_resonance", "subject": "Chemistry", "group": "Organic Chemistry", "label": "Benzene Resonance & Delocalized Pi Ring", "keywords": "benzene kekule resonance hybrid aromatic delocalized pi electrons organic"},
    {"id": "chem|vsepr_geometries", "subject": "Chemistry", "group": "Chemical Bonding", "label": "VSEPR Molecular Geometries & Bond Angles", "keywords": "vsepr molecular geometry linear trigonal planar tetrahedral octahedral bond angle hybridization"},
    {"id": "chem|sn1_sn2", "subject": "Chemistry", "group": "Organic Chemistry", "label": "SN1 vs SN2 Substitution Mechanisms", "keywords": "sn1 sn2 nucleophilic substitution carbocation backside attack walden inversion organic"},
]


def _wrap(w: int, h: int, title: str, body: str, note: str) -> str:
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}" '
        'font-family="Segoe UI, Arial, Helvetica, sans-serif">\n'
        '  <defs>\n'
        '    <marker id="cRed" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M0 1 L9 5 L0 9 z" fill="#e11d48"/></marker>\n'
        '    <marker id="cBlue" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M0 1 L9 5 L0 9 z" fill="#2563eb"/></marker>\n'
        '    <marker id="cAmber" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M0 1 L9 5 L0 9 z" fill="#d97706"/></marker>\n'
        '    <marker id="cGreen" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M0 1 L9 5 L0 9 z" fill="#059669"/></marker>\n'
        '  </defs>\n'
        f'  <rect x="0" y="0" width="{w}" height="{h}" rx="12" fill="#ffffff" stroke="#cbd5e1" stroke-width="1.2"/>\n'
        f'  <rect x="0" y="0" width="{w}" height="38" rx="12" fill="#0f172a"/>\n'
        f'  <rect x="0" y="20" width="{w}" height="18" fill="#0f172a"/>\n'
        f'  <line x1="0" y1="38" x2="{w}" y2="38" stroke="#f59e0b" stroke-width="2.5"/>\n'
        f'  <text x="18" y="24" font-size="13.5" font-weight="700" fill="#f8fafc">{html.escape(title)}</text>\n'
        f'  <text x="{w-18}" y="24" text-anchor="end" font-size="10.5" fill="#fcd34d" font-weight="600">CHEMISTRY OFFLINE VECTOR</text>\n'
        f'  {body}\n'
        f'  <rect x="18" y="{h-40}" width="{w-36}" height="28" rx="6" fill="#f8fafc" stroke="#e2e8f0" stroke-width="1"/>\n'
        f'  <text x="{w/2:.1f}" y="{h-22}" text-anchor="middle" font-size="11.5" fill="#334155" font-weight="600">{html.escape(note)}</text>\n'
        '</svg>'
    )


def _daniell_cell():
    body = """
    <rect x="95" y="165" width="175" height="145" rx="8" fill="#f1f5f9" stroke="#334155" stroke-width="2.2"/>
    <rect x="97" y="210" width="171" height="98" rx="5" fill="#e2e8f0"/>
    <rect x="450" y="165" width="175" height="145" rx="8" fill="#eff6ff" stroke="#334155" stroke-width="2.2"/>
    <rect x="452" y="210" width="171" height="98" rx="5" fill="#bae6fd"/>
    <rect x="148" y="135" width="26" height="140" rx="3" fill="#94a3b8" stroke="#334155" stroke-width="2"/>
    <rect x="546" y="135" width="26" height="140" rx="3" fill="#ea580c" stroke="#9a3412" stroke-width="2"/>
    <path d="M 225 235 L 225 148 Q 225 126 248 126 L 472 126 Q 495 126 495 148 L 495 235" fill="none" stroke="#fef08a" stroke-width="18"/>
    <path d="M 225 235 L 225 148 Q 225 126 248 126 L 472 126 Q 495 126 495 148 L 495 235" fill="none" stroke="#b45309" stroke-width="2.2"/>
    <text x="360" y="130" text-anchor="middle" font-size="11" font-weight="700" fill="#78350f">Salt Bridge (KCl / KNO3)</text>
    <polyline points="161,135 161,80 330,80" fill="none" stroke="#0f172a" stroke-width="2.4"/>
    <polyline points="390,80 559,80 559,135" fill="none" stroke="#0f172a" stroke-width="2.4"/>
    <circle cx="360" cy="80" r="24" fill="#fef2f2" stroke="#e11d48" stroke-width="2.4"/>
    <text x="360" y="85" text-anchor="middle" font-size="12.5" font-weight="800" fill="#be123c">1.1 V</text>
    <line x1="205" y1="68" x2="295" y2="68" stroke="#2563eb" stroke-width="2.2" marker-end="url(#cBlue)"/>
    <text x="250" y="61" text-anchor="middle" font-size="11" font-weight="700" fill="#1d4ed8">e- flow</text>
    <line x1="515" y1="68" x2="425" y2="68" stroke="#e11d48" stroke-width="2.2" marker-end="url(#cRed)"/>
    <text x="470" y="61" text-anchor="middle" font-size="11" font-weight="700" fill="#be123c">Current (I)</text>
    <text x="182" y="294" text-anchor="middle" font-size="11.5" font-weight="700" fill="#334155">ZnSO4 (aq)</text>
    <text x="538" y="294" text-anchor="middle" font-size="11.5" font-weight="700" fill="#0369a1">CuSO4 (aq)</text>
    <text x="132" y="124" text-anchor="middle" font-size="12" font-weight="700" fill="#1e293b">Zn Anode (-)</text>
    <text x="588" y="124" text-anchor="middle" font-size="12" font-weight="700" fill="#9a3412">Cu Cathode (+)</text>
    <text x="182" y="328" text-anchor="middle" font-size="11" font-weight="700" fill="#1d4ed8">Oxidation: Zn -&gt; Zn2+ + 2e-</text>
    <text x="538" y="328" text-anchor="middle" font-size="11" font-weight="700" fill="#be123c">Reduction: Cu2+ + 2e- -&gt; Cu</text>
    """
    return _wrap(720, 390, "Daniell Galvanic Cell (Zn | Zn2+ || Cu2+ | Cu)", body, "LOAN Rule: Left Oxidation Anode Negative | E0_cell = E0_cathode - E0_anode = +1.10 V"), "Daniell Galvanic Cell", "Converts chemical energy of spontaneous redox reaction into electrical energy."


def _orbital_shapes():
    body = """
    <line x1="115" y1="120" x2="115" y2="255" stroke="#94a3b8" stroke-width="1.2"/><line x1="50" y1="188" x2="180" y2="188" stroke="#94a3b8" stroke-width="1.2"/>
    <circle cx="115" cy="188" r="46" fill="#dbeafe" stroke="#2563eb" stroke-width="2.5"/>
    <text x="115" y="278" text-anchor="middle" font-size="12.5" font-weight="700" fill="#1d4ed8">s-Orbital (l=0)</text>
    <text x="115" y="295" text-anchor="middle" font-size="10.5" fill="#475569">Spherical, non-directional</text>

    <line x1="300" y1="115" x2="300" y2="260" stroke="#94a3b8" stroke-width="1.2"/><line x1="225" y1="188" x2="375" y2="188" stroke="#94a3b8" stroke-width="1.2"/>
    <ellipse cx="266" cy="188" rx="34" ry="20" fill="#fecdd3" stroke="#e11d48" stroke-width="2.3"/>
    <ellipse cx="334" cy="188" rx="34" ry="20" fill="#bfdbfe" stroke="#2563eb" stroke-width="2.3"/>
    <text x="266" y="192" text-anchor="middle" font-size="13" font-weight="700" fill="#be123c">+</text>
    <text x="334" y="192" text-anchor="middle" font-size="13" font-weight="700" fill="#1d4ed8">-</text>
    <text x="300" y="278" text-anchor="middle" font-size="12.5" font-weight="700" fill="#be123c">px-Orbital (l=1)</text>
    <text x="300" y="295" text-anchor="middle" font-size="10.5" fill="#475569">Dumbbell, 1 nodal plane</text>

    <line x1="460" y1="115" x2="460" y2="260" stroke="#94a3b8" stroke-width="1.2"/><line x1="400" y1="188" x2="520" y2="188" stroke="#94a3b8" stroke-width="1.2"/>
    <ellipse cx="460" cy="154" rx="20" ry="34" fill="#fecdd3" stroke="#e11d48" stroke-width="2.3"/>
    <ellipse cx="460" cy="222" rx="20" ry="34" fill="#bfdbfe" stroke="#2563eb" stroke-width="2.3"/>
    <text x="460" y="278" text-anchor="middle" font-size="12.5" font-weight="700" fill="#be123c">py / pz Orbital</text>
    <text x="460" y="295" text-anchor="middle" font-size="10.5" fill="#475569">Along y or z axis</text>

    <line x1="615" y1="115" x2="615" y2="260" stroke="#94a3b8" stroke-width="1.2"/><line x1="548" y1="188" x2="682" y2="188" stroke="#94a3b8" stroke-width="1.2"/>
    <ellipse cx="590" cy="163" rx="28" ry="15" transform="rotate(45 590 163)" fill="#bbf7d0" stroke="#059669" stroke-width="2.2"/>
    <ellipse cx="640" cy="213" rx="28" ry="15" transform="rotate(45 640 213)" fill="#bbf7d0" stroke="#059669" stroke-width="2.2"/>
    <ellipse cx="640" cy="163" rx="28" ry="15" transform="rotate(-45 640 163)" fill="#fde68a" stroke="#d97706" stroke-width="2.2"/>
    <ellipse cx="590" cy="213" rx="28" ry="15" transform="rotate(-45 590 213)" fill="#fde68a" stroke="#d97706" stroke-width="2.2"/>
    <text x="615" y="278" text-anchor="middle" font-size="12.5" font-weight="700" fill="#047857">dxy-Orbital (l=2)</text>
    <text x="615" y="295" text-anchor="middle" font-size="10.5" fill="#475569">Double dumbbell, 2 nodes</text>
    """
    return _wrap(720, 390, "Shapes of Atomic Orbitals (s, p, d)", body, "Radial nodes = n - l - 1 | Angular nodes = l | Total nodes = n - 1"), "Shapes of Atomic Orbitals", "Boundary surface diagrams representing 90% electron probability regions."


def _reaction_energy():
    body = """
    <line x1="95" y1="312" x2="660" y2="312" stroke="#0f172a" stroke-width="2.2" marker-end="url(#cAmber)"/>
    <line x1="95" y1="312" x2="95" y2="68" stroke="#0f172a" stroke-width="2.2" marker-end="url(#cAmber)"/>
    <text x="378" y="334" text-anchor="middle" font-size="12" font-weight="700" fill="#334155">Reaction Coordinate (Progress of Reaction)</text>
    <text x="42" y="192" text-anchor="middle" font-size="12" font-weight="700" fill="#334155" transform="rotate(-90 42 192)">Potential Energy</text>
    <path d="M 110 210 L 200 210 C 260 210, 295 88, 365 88 C 435 88, 470 272, 535 272 L 635 272" fill="none" stroke="#e11d48" stroke-width="3.2"/>
    <path d="M 200 210 C 265 210, 305 148, 365 148 C 425 148, 468 272, 535 272" fill="none" stroke="#059669" stroke-width="3" stroke-dasharray="7,4"/>
    <line x1="110" y1="210" x2="540" y2="210" stroke="#94a3b8" stroke-width="1.2" stroke-dasharray="4,4"/>
    <line x1="365" y1="210" x2="365" y2="92" stroke="#e11d48" stroke-width="1.8" marker-end="url(#cRed)"/>
    <text x="375" y="122" font-size="11.5" font-weight="700" fill="#be123c">Ea (Uncatalyzed)</text>
    <line x1="322" y1="210" x2="322" y2="152" stroke="#059669" stroke-width="1.8" marker-end="url(#cGreen)"/>
    <text x="206" y="164" font-size="11.5" font-weight="700" fill="#047857">Ea' (With Catalyst)</text>
    <line x1="560" y1="210" x2="560" y2="269" stroke="#2563eb" stroke-width="2" marker-end="url(#cBlue)"/>
    <text x="572" y="246" font-size="12" font-weight="700" fill="#1d4ed8">Delta H &lt; 0</text>
    <text x="155" y="200" text-anchor="middle" font-size="12" font-weight="700" fill="#0f172a">Reactants (R)</text>
    <text x="595" y="294" text-anchor="middle" font-size="12" font-weight="700" fill="#0f172a">Products (P)</text>
    <text x="365" y="76" text-anchor="middle" font-size="11.5" font-weight="700" fill="#be123c">Transition State (Activated Complex)</text>
    """
    return _wrap(720, 390, "Reaction Energy Profile - Effect of Catalyst (Exothermic)", body, "Catalyst lowers Activation Energy (Ea) via alternate path; Delta H & equilibrium remain UNCHANGED"), "Activation Energy Profile", "Arrhenius Equation: k = A * exp(-Ea / RT)."


def _benzene_resonance():
    body = """
    <polygon points="155,120 205,149 205,207 155,236 105,207 105,149" fill="#eff6ff" stroke="#1d4ed8" stroke-width="2.6"/>
    <line x1="155" y1="130" x2="196" y2="154" stroke="#e11d48" stroke-width="2.6"/>
    <line x1="196" y1="202" x2="155" y2="226" stroke="#e11d48" stroke-width="2.6"/>
    <line x1="114" y1="202" x2="114" y2="154" stroke="#e11d48" stroke-width="2.6"/>
    <text x="155" y="264" text-anchor="middle" font-size="12" font-weight="700" fill="#334155">Kekule Structure I</text>

    <line x1="232" y1="178" x2="288" y2="178" stroke="#0f172a" stroke-width="2.4" marker-start="url(#cAmber)" marker-end="url(#cAmber)"/>

    <polygon points="365,120 415,149 415,207 365,236 315,207 315,149" fill="#eff6ff" stroke="#1d4ed8" stroke-width="2.6"/>
    <line x1="324" y1="154" x2="365" y2="130" stroke="#e11d48" stroke-width="2.6"/>
    <line x1="406" y1="154" x2="406" y2="202" stroke="#e11d48" stroke-width="2.6"/>
    <line x1="365" y1="226" x2="324" y2="202" stroke="#e11d48" stroke-width="2.6"/>
    <text x="365" y="264" text-anchor="middle" font-size="12" font-weight="700" fill="#334155">Kekule Structure II</text>

    <line x1="445" y1="172" x2="485" y2="172" stroke="#059669" stroke-width="2.5"/>
    <line x1="445" y1="184" x2="485" y2="184" stroke="#059669" stroke-width="2.5"/>

    <polygon points="575,120 625,149 625,207 575,236 525,207 525,149" fill="#ecfdf5" stroke="#059669" stroke-width="2.8"/>
    <circle cx="575" cy="178" r="34" fill="none" stroke="#e11d48" stroke-width="2.6" stroke-dasharray="6,4"/>
    <text x="575" y="264" text-anchor="middle" font-size="12.5" font-weight="700" fill="#047857">Resonance Hybrid</text>
    <text x="575" y="282" text-anchor="middle" font-size="11" fill="#475569">All C-C bonds = 139 pm</text>
    <text x="360" y="316" text-anchor="middle" font-size="12" font-weight="700" fill="#1e3a8a">sp2 Hybridized | Planar | 6 Delocalized pi-electrons (Huckel 4n+2, n=1)</text>
    """
    return _wrap(720, 390, "Benzene (C6H6) - Kekule Resonance & Hybrid Structure", body, "Bond Order = 1.5 | C-C Bond Length = 139 pm | Resonance Energy = 150 kJ/mol"), "Benzene Resonance Hybrid", "Aromatic stability makes benzene prefer electrophilic substitution over addition."


def _vsepr_geometries():
    body = """
    <line x1="58" y1="168" x2="154" y2="168" stroke="#0f172a" stroke-width="3"/>
    <circle cx="106" cy="168" r="14" fill="#2563eb"/><circle cx="58" cy="168" r="10" fill="#e11d48"/><circle cx="154" cy="168" r="10" fill="#e11d48"/>
    <text x="106" y="248" text-anchor="middle" font-size="12" font-weight="700" fill="#0f172a">Linear (sp)</text>
    <text x="106" y="266" text-anchor="middle" font-size="11" fill="#1d4ed8">180 deg | BeCl2, CO2</text>

    <line x1="270" y1="168" x2="270" y2="112" stroke="#0f172a" stroke-width="3"/>
    <line x1="270" y1="168" x2="222" y2="196" stroke="#0f172a" stroke-width="3"/>
    <line x1="270" y1="168" x2="318" y2="196" stroke="#0f172a" stroke-width="3"/>
    <circle cx="270" cy="168" r="14" fill="#2563eb"/><circle cx="270" cy="112" r="10" fill="#e11d48"/><circle cx="222" cy="196" r="10" fill="#e11d48"/><circle cx="318" cy="196" r="10" fill="#e11d48"/>
    <text x="270" y="248" text-anchor="middle" font-size="12" font-weight="700" fill="#0f172a">Trigonal Planar (sp2)</text>
    <text x="270" y="266" text-anchor="middle" font-size="11" fill="#1d4ed8">120 deg | BF3, BCl3</text>

    <line x1="448" y1="168" x2="448" y2="110" stroke="#0f172a" stroke-width="3"/>
    <line x1="448" y1="168" x2="400" y2="198" stroke="#0f172a" stroke-width="3"/>
    <line x1="448" y1="168" x2="496" y2="198" stroke="#0f172a" stroke-width="3"/>
    <line x1="448" y1="168" x2="478" y2="146" stroke="#64748b" stroke-width="2" stroke-dasharray="4,3"/>
    <circle cx="448" cy="168" r="14" fill="#2563eb"/><circle cx="448" cy="110" r="10" fill="#e11d48"/><circle cx="400" cy="198" r="10" fill="#e11d48"/><circle cx="496" cy="198" r="10" fill="#e11d48"/><circle cx="478" cy="146" r="9" fill="#f43f5e"/>
    <text x="448" y="248" text-anchor="middle" font-size="12" font-weight="700" fill="#0f172a">Tetrahedral (sp3)</text>
    <text x="448" y="266" text-anchor="middle" font-size="11" fill="#1d4ed8">109.5 deg | CH4, NH4+</text>

    <line x1="620" y1="110" x2="620" y2="226" stroke="#0f172a" stroke-width="2.8"/>
    <line x1="566" y1="168" x2="674" y2="168" stroke="#0f172a" stroke-width="2.8"/>
    <line x1="585" y1="142" x2="655" y2="194" stroke="#64748b" stroke-width="2.2" stroke-dasharray="4,3"/>
    <circle cx="620" cy="168" r="14" fill="#2563eb"/><circle cx="620" cy="110" r="9" fill="#e11d48"/><circle cx="620" cy="226" r="9" fill="#e11d48"/>
    <circle cx="566" cy="168" r="9" fill="#e11d48"/><circle cx="674" cy="168" r="9" fill="#e11d48"/><circle cx="585" cy="142" r="8" fill="#f43f5e"/><circle cx="655" cy="194" r="8" fill="#f43f5e"/>
    <text x="620" y="248" text-anchor="middle" font-size="12" font-weight="700" fill="#0f172a">Octahedral (sp3d2)</text>
    <text x="620" y="266" text-anchor="middle" font-size="11" fill="#1d4ed8">90 deg | SF6</text>
    """
    return _wrap(720, 390, "VSEPR Theory - Ideal Molecular Geometries", body, "Repulsion Order: Lone Pair-Lone Pair > Lone Pair-Bond Pair > Bond Pair-Bond Pair"), "VSEPR Molecular Geometries", "Zero-lone-pair ideal shapes predicted by Valence Shell Electron Pair Repulsion."


def _sn1_sn2():
    body = """
    <rect x="28" y="58" width="322" height="275" rx="10" fill="#eff6ff" stroke="#2563eb" stroke-width="2"/>
    <text x="189" y="84" text-anchor="middle" font-size="14" font-weight="800" fill="#1e3a8a">SN1 Mechanism (2-Step)</text>
    <text x="189" y="106" text-anchor="middle" font-size="11.5" font-weight="700" fill="#1d4ed8">Rate = k [R-X]  (Unimolecular)</text>
    <rect x="52" y="122" width="274" height="44" rx="8" fill="#ffffff" stroke="#93c5fd" stroke-width="1.5"/>
    <text x="189" y="141" text-anchor="middle" font-size="11.5" font-weight="700" fill="#0f172a">Step 1 (Slow, RDS): R-X -&gt; R+ + X-</text>
    <text x="189" y="158" text-anchor="middle" font-size="10.5" fill="#475569">Planar sp2 Carbocation Intermediate</text>
    <line x1="189" y1="168" x2="189" y2="196" stroke="#2563eb" stroke-width="2.2" marker-end="url(#cBlue)"/>
    <rect x="52" y="200" width="274" height="44" rx="8" fill="#ffffff" stroke="#93c5fd" stroke-width="1.5"/>
    <text x="189" y="219" text-anchor="middle" font-size="11.5" font-weight="700" fill="#0f172a">Step 2 (Fast): R+ + Nu- -&gt; R-Nu</text>
    <text x="189" y="236" text-anchor="middle" font-size="10.5" fill="#475569">Front &amp; Back attack -&gt; Racemization</text>
    <text x="189" y="274" text-anchor="middle" font-size="11.5" font-weight="700" fill="#1e40af">Reactivity: 3 deg &gt; 2 deg &gt; 1 deg</text>
    <text x="189" y="296" text-anchor="middle" font-size="11" fill="#334155">Favored by: Polar Protic Solvent (H2O, ROH)</text>

    <rect x="370" y="58" width="322" height="275" rx="10" fill="#fff1f2" stroke="#e11d48" stroke-width="2"/>
    <text x="531" y="84" text-anchor="middle" font-size="14" font-weight="800" fill="#881337">SN2 Mechanism (1-Step)</text>
    <text x="531" y="106" text-anchor="middle" font-size="11.5" font-weight="700" fill="#be123c">Rate = k [R-X][Nu-]  (Bimolecular)</text>
    <rect x="394" y="122" width="274" height="58" rx="8" fill="#ffffff" stroke="#fda4af" stroke-width="1.5"/>
    <text x="531" y="144" text-anchor="middle" font-size="11.5" font-weight="700" fill="#0f172a">Nu- --- C --- X  (Pentavalent TS)</text>
    <text x="531" y="164" text-anchor="middle" font-size="10.5" fill="#475569">Concerted 180 deg Backside Attack</text>
    <line x1="531" y1="182" x2="531" y2="206" stroke="#e11d48" stroke-width="2.2" marker-end="url(#cRed)"/>
    <rect x="394" y="210" width="274" height="36" rx="8" fill="#ffffff" stroke="#fda4af" stroke-width="1.5"/>
    <text x="531" y="232" text-anchor="middle" font-size="11.5" font-weight="700" fill="#be123c">100% Walden Inversion (Umbrella Flip)</text>
    <text x="531" y="274" text-anchor="middle" font-size="11.5" font-weight="700" fill="#9f1239">Reactivity: CH3X &gt; 1 deg &gt; 2 deg &gt; 3 deg</text>
    <text x="531" y="296" text-anchor="middle" font-size="11" fill="#334155">Favored by: Polar Aprotic (Acetone, DMSO)</text>
    """
    return _wrap(720, 390, "Nucleophilic Substitution: SN1 vs SN2 Comparison", body, "SN1 = Carbocation + Racemization (3 deg fastest) | SN2 = Backside Attack + Inversion (1 deg fastest)"), "SN1 vs SN2 Mechanisms", "High-yield JEE / NEET organic chemistry comparison."


_DRAWERS = {
    "chem|daniell_cell": _daniell_cell,
    "chem|orbital_shapes": _orbital_shapes,
    "chem|reaction_energy": _reaction_energy,
    "chem|benzene_resonance": _benzene_resonance,
    "chem|vsepr_geometries": _vsepr_geometries,
    "chem|sn1_sn2": _sn1_sn2,
}


def render(spec: str) -> tuple[str, str, str] | None:
    fn = _DRAWERS.get(spec)
    return fn() if fn else None