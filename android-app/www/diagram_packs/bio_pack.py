"""
LectureBrain Offline Biology Vector Diagram Pack (100% Offline, Exam-Accurate SVGs)
"""
from __future__ import annotations
import html

PRESETS: list[dict] = [
    {"id": "bio|human_heart", "subject": "Biology", "group": "Human Physiology", "label": "Human Heart - 4 Chambers & Double Circulation", "keywords": "heart human heart circulation atrium ventricle aorta pulmonary vena cava cardiac"},
    {"id": "bio|nephron", "subject": "Biology", "group": "Human Physiology", "label": "Nephron - Urine Formation & Filtration", "keywords": "nephron kidney bowman capsule glomerulus pct dct loop of henle excretion"},
    {"id": "bio|neuron", "subject": "Biology", "group": "Neural Control", "label": "Neuron - Nerve Cell & Impulse Conduction", "keywords": "neuron nerve cell axon dendrite myelin sheath ranvier synapse soma"},
    {"id": "bio|plant_cell", "subject": "Biology", "group": "Cell Biology", "label": "Plant Cell - Organelles & Cell Wall", "keywords": "plant cell chloroplast vacuole cell wall eukaryote organelle"},
    {"id": "bio|animal_cell", "subject": "Biology", "group": "Cell Biology", "label": "Animal Cell - Eukaryotic Organelles", "keywords": "animal cell mitochondria nucleus golgi lysosome ribosome organelle"},
    {"id": "bio|dna_replication", "subject": "Biology", "group": "Molecular Genetics", "label": "DNA Replication Fork (Leading & Lagging Strand)", "keywords": "dna replication fork okazaki leading lagging helicase polymerase genetics"},
    {"id": "bio|antibody", "subject": "Biology", "group": "Human Health", "label": "Antibody Molecule (H2L2 Structure)", "keywords": "antibody immunoglobulin h2l2 heavy light chain antigen immunity"},
    {"id": "bio|lac_operon", "subject": "Biology", "group": "Molecular Genetics", "label": "Lac Operon - Gene Regulation (OFF vs ON)", "keywords": "lac operon repressor operator promoter lactose gene regulation transcription"},
]


def _wrap(w: int, h: int, title: str, body: str, note: str) -> str:
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}" '
        'font-family="Segoe UI, Arial, Helvetica, sans-serif">\n'
        '  <defs>\n'
        '    <marker id="bRed" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M0 1 L9 5 L0 9 z" fill="#e11d48"/></marker>\n'
        '    <marker id="bBlue" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M0 1 L9 5 L0 9 z" fill="#2563eb"/></marker>\n'
        '    <marker id="bGreen" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M0 1 L9 5 L0 9 z" fill="#059669"/></marker>\n'
        '    <marker id="bDark" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M0 1 L9 5 L0 9 z" fill="#0f172a"/></marker>\n'
        '  </defs>\n'
        f'  <rect x="0" y="0" width="{w}" height="{h}" rx="12" fill="#ffffff" stroke="#cbd5e1" stroke-width="1.2"/>\n'
        f'  <rect x="0" y="0" width="{w}" height="38" rx="12" fill="#0f172a"/>\n'
        f'  <rect x="0" y="20" width="{w}" height="18" fill="#0f172a"/>\n'
        f'  <line x1="0" y1="38" x2="{w}" y2="38" stroke="#10b981" stroke-width="2.5"/>\n'
        f'  <text x="18" y="24" font-size="13.5" font-weight="700" fill="#f8fafc">{html.escape(title)}</text>\n'
        f'  <text x="{w-18}" y="24" text-anchor="end" font-size="10.5" fill="#6ee7b7" font-weight="600">BIOLOGY OFFLINE VECTOR</text>\n'
        f'  {body}\n'
        f'  <rect x="18" y="{h-40}" width="{w-36}" height="28" rx="6" fill="#f8fafc" stroke="#e2e8f0" stroke-width="1"/>\n'
        f'  <text x="{w/2:.1f}" y="{h-22}" text-anchor="middle" font-size="11.5" fill="#334155" font-weight="600">{html.escape(note)}</text>\n'
        '</svg>'
    )


def _human_heart():
    body = """
    <rect x="230" y="108" width="128" height="86" rx="16" fill="#dbeafe" stroke="#2563eb" stroke-width="2.4"/>
    <rect x="230" y="202" width="128" height="106" rx="18" fill="#bfdbfe" stroke="#1d4ed8" stroke-width="2.4"/>
    <rect x="364" y="108" width="128" height="86" rx="16" fill="#ffe4e6" stroke="#e11d48" stroke-width="2.4"/>
    <rect x="364" y="202" width="128" height="106" rx="18" fill="#fecdd3" stroke="#be123c" stroke-width="2.6"/>
    <line x1="361" y1="102" x2="361" y2="314" stroke="#334155" stroke-width="4"/>
    <text x="294" y="148" text-anchor="middle" font-size="13" font-weight="700" fill="#1e3a8a">Right Atrium</text>
    <text x="294" y="165" text-anchor="middle" font-size="10.5" fill="#1d4ed8">(Deoxygenated)</text>
    <text x="294" y="252" text-anchor="middle" font-size="13" font-weight="700" fill="#1e3a8a">Right Ventricle</text>
    <text x="428" y="148" text-anchor="middle" font-size="13" font-weight="700" fill="#881337">Left Atrium</text>
    <text x="428" y="165" text-anchor="middle" font-size="10.5" fill="#be123c">(Oxygenated)</text>
    <text x="428" y="252" text-anchor="middle" font-size="13" font-weight="700" fill="#881337">Left Ventricle</text>
    <text x="428" y="270" text-anchor="middle" font-size="10" fill="#9f1239">(Thickest wall)</text>
    <rect x="272" y="190" width="44" height="16" rx="4" fill="#ffffff" stroke="#1d4ed8" stroke-width="1.3"/>
    <text x="294" y="201" text-anchor="middle" font-size="9.2" font-weight="700" fill="#1e3a8a">Tricuspid</text>
    <rect x="406" y="190" width="44" height="16" rx="4" fill="#ffffff" stroke="#be123c" stroke-width="1.3"/>
    <text x="428" y="201" text-anchor="middle" font-size="9.2" font-weight="700" fill="#881337">Bicuspid</text>
    <line x1="95" y1="145" x2="226" y2="145" stroke="#2563eb" stroke-width="3" marker-end="url(#bBlue)"/>
    <text x="92" y="138" font-size="11.5" font-weight="700" fill="#1d4ed8">Vena Cava</text>
    <text x="92" y="158" font-size="10.5" fill="#475569">(From Body)</text>
    <path d="M 275 202 L 275 68 L 195 68" fill="none" stroke="#2563eb" stroke-width="3" marker-end="url(#bBlue)"/>
    <text x="188" y="64" text-anchor="end" font-size="11.5" font-weight="700" fill="#1d4ed8">Pulmonary Artery</text>
    <text x="188" y="79" text-anchor="end" font-size="10.5" fill="#475569">(To Lungs)</text>
    <line x1="620" y1="145" x2="496" y2="145" stroke="#e11d48" stroke-width="3" marker-end="url(#bRed)"/>
    <text x="506" y="136" font-size="11.5" font-weight="700" fill="#be123c">Pulmonary Vein</text>
    <text x="506" y="160" font-size="10.5" fill="#475569">(From Lungs)</text>
    <path d="M 445 202 L 445 68 L 535 68" fill="none" stroke="#e11d48" stroke-width="3.2" marker-end="url(#bRed)"/>
    <text x="542" y="64" font-size="11.5" font-weight="700" fill="#be123c">Aorta</text>
    <text x="542" y="79" font-size="10.5" fill="#475569">(To Body)</text>
    <text x="361" y="330" text-anchor="middle" font-size="11" font-weight="700" fill="#334155">Septum (prevents mixing of blood)</text>
    """
    return _wrap(720, 390, "Human Heart - 4 Chambers & Double Circulation", body, "Deoxygenated: Body -> RA -> RV -> Lungs | Oxygenated: Lungs -> LA -> LV -> Body"), "Human Heart - 4 Chambers & Double Circulation", "Double circulation ensures complete separation of oxygenated & deoxygenated blood."


def _nephron():
    body = """
    <path d="M 122 108 A 40 40 0 1 0 122 188" fill="#fef3c7" stroke="#b45309" stroke-width="3"/>
    <circle cx="122" cy="148" r="22" fill="#fecdd3" stroke="#e11d48" stroke-width="2.2" stroke-dasharray="4,2"/>
    <line x1="42" y1="132" x2="100" y2="142" stroke="#e11d48" stroke-width="3" marker-end="url(#bRed)"/>
    <line x1="100" y1="158" x2="46" y2="176" stroke="#be123c" stroke-width="2" marker-end="url(#bRed)"/>
    <text x="40" y="122" font-size="10.5" font-weight="700" fill="#be123c">Afferent arteriole</text>
    <text x="40" y="192" font-size="10.5" font-weight="700" fill="#9f1239">Efferent arteriole</text>
    <text x="122" y="88" text-anchor="middle" font-size="11.5" font-weight="700" fill="#92400e">Bowman's Capsule</text>
    <text x="122" y="210" text-anchor="middle" font-size="11" font-weight="700" fill="#be123c">Glomerulus</text>
    <path d="M 142 148 C 175 112, 205 182, 240 140 C 265 112, 285 152, 298 165 L 298 292 C 298 318, 362 318, 362 292 L 362 155 C 385 120, 422 178, 460 135 C 482 114, 510 135, 540 135" fill="none" stroke="#d97706" stroke-width="10" stroke-linecap="round"/>
    <path d="M 142 148 C 175 112, 205 182, 240 140 C 265 112, 285 152, 298 165 L 298 292 C 298 318, 362 318, 362 292 L 362 155 C 385 120, 422 178, 460 135 C 482 114, 510 135, 540 135" fill="none" stroke="#fef3c7" stroke-width="5" stroke-linecap="round"/>
    <rect x="540" y="84" width="26" height="240" rx="10" fill="#fef3c7" stroke="#b45309" stroke-width="2.6"/>
    <line x1="553" y1="275" x2="553" y2="315" stroke="#b45309" stroke-width="2.2" marker-end="url(#bDark)"/>
    <text x="218" y="102" text-anchor="middle" font-size="12" font-weight="700" fill="#0f172a">PCT</text>
    <text x="218" y="116" text-anchor="middle" font-size="10" fill="#475569">(Max reabsorption)</text>
    <text x="330" y="333" text-anchor="middle" font-size="12" font-weight="700" fill="#0f172a">Loop of Henle (Counter-current)</text>
    <text x="242" y="254" text-anchor="end" font-size="10.5" font-weight="600" fill="#2563eb">Descending (H2O out)</text>
    <text x="378" y="254" font-size="10.5" font-weight="600" fill="#059669">Ascending (NaCl out)</text>
    <text x="448" y="102" text-anchor="middle" font-size="12" font-weight="700" fill="#0f172a">DCT</text>
    <text x="448" y="116" text-anchor="middle" font-size="10" fill="#475569">(Selective secretion)</text>
    <text x="635" y="168" text-anchor="middle" font-size="12" font-weight="700" fill="#92400e">Collecting</text>
    <text x="635" y="184" text-anchor="middle" font-size="12" font-weight="700" fill="#92400e">Duct</text>
    <text x="635" y="204" text-anchor="middle" font-size="10" fill="#475569">(ADH water control)</text>
    """
    return _wrap(720, 390, "Structure of a Nephron (Functional Unit of Kidney)", body, "3 Steps: 1. Glomerular Filtration -> 2. Tubular Reabsorption -> 3. Tubular Secretion"), "Structure of a Nephron", "Functional unit of human kidney (~1 million nephrons per kidney)."


def _neuron():
    body = """
    <line x1="138" y1="192" x2="72" y2="128" stroke="#6366f1" stroke-width="3"/>
    <line x1="72" y1="128" x2="54" y2="108" stroke="#6366f1" stroke-width="2"/>
    <line x1="138" y1="192" x2="55" y2="176" stroke="#6366f1" stroke-width="3"/>
    <line x1="138" y1="192" x2="62" y2="232" stroke="#6366f1" stroke-width="3"/>
    <line x1="138" y1="192" x2="96" y2="274" stroke="#6366f1" stroke-width="3"/>
    <line x1="138" y1="192" x2="128" y2="106" stroke="#6366f1" stroke-width="3"/>
    <circle cx="155" cy="192" r="44" fill="#e0e7ff" stroke="#4f46e5" stroke-width="2.8"/>
    <circle cx="155" cy="192" r="16" fill="#4f46e5"/>
    <line x1="199" y1="192" x2="560" y2="192" stroke="#4f46e5" stroke-width="5"/>
    <rect x="225" y="172" width="66" height="40" rx="14" fill="#fef08a" stroke="#ca8a04" stroke-width="2"/>
    <rect x="308" y="172" width="66" height="40" rx="14" fill="#fef08a" stroke="#ca8a04" stroke-width="2"/>
    <rect x="391" y="172" width="66" height="40" rx="14" fill="#fef08a" stroke="#ca8a04" stroke-width="2"/>
    <rect x="474" y="172" width="66" height="40" rx="14" fill="#fef08a" stroke="#ca8a04" stroke-width="2"/>
    <line x1="560" y1="192" x2="632" y2="138" stroke="#4f46e5" stroke-width="2.6"/>
    <line x1="560" y1="192" x2="646" y2="176" stroke="#4f46e5" stroke-width="2.6"/>
    <line x1="560" y1="192" x2="646" y2="212" stroke="#4f46e5" stroke-width="2.6"/>
    <line x1="560" y1="192" x2="630" y2="250" stroke="#4f46e5" stroke-width="2.6"/>
    <circle cx="635" cy="136" r="6" fill="#e11d48"/><circle cx="650" cy="176" r="6" fill="#e11d48"/>
    <circle cx="650" cy="212" r="6" fill="#e11d48"/><circle cx="634" cy="252" r="6" fill="#e11d48"/>
    <line x1="230" y1="115" x2="520" y2="115" stroke="#e11d48" stroke-width="2.4" marker-end="url(#bRed)"/>
    <text x="375" y="106" text-anchor="middle" font-size="12" font-weight="700" fill="#be123c">Direction of Nerve Impulse (Saltatory Conduction)</text>
    <text x="72" y="96" text-anchor="middle" font-size="11.5" font-weight="700" fill="#3730a3">Dendrites</text>
    <text x="155" y="258" text-anchor="middle" font-size="11.5" font-weight="700" fill="#3730a3">Cell Body (Soma)</text>
    <text x="155" y="273" text-anchor="middle" font-size="10" fill="#475569">+ Nucleus &amp; Nissl's granules</text>
    <text x="341" y="236" text-anchor="middle" font-size="11.5" font-weight="700" fill="#854d0e">Myelin Sheath (Schwann Cell)</text>
    <line x1="382" y1="205" x2="382" y2="280" stroke="#0f172a" stroke-width="1.4"/>
    <text x="382" y="295" text-anchor="middle" font-size="11.5" font-weight="700" fill="#0f172a">Node of Ranvier</text>
    <text x="635" y="280" text-anchor="middle" font-size="11.5" font-weight="700" fill="#be123c">Axon Terminals</text>
    <text x="635" y="295" text-anchor="middle" font-size="10" fill="#475569">(Synaptic knobs)</text>
    """
    return _wrap(720, 390, "Structure of a Multipolar Neuron", body, "Impulse path: Dendrites -> Cell Body (Soma) -> Axon -> Synaptic Knobs -> Next Neuron"), "Structure of a Multipolar Neuron", "Myelinated axons conduct impulses faster via saltatory conduction across Nodes of Ranvier."


def _plant_cell():
    body = """
    <rect x="170" y="64" width="380" height="264" rx="28" fill="#bbf7d0" stroke="#15803d" stroke-width="5"/>
    <rect x="184" y="78" width="352" height="236" rx="20" fill="#ecfdf5" stroke="#16a34a" stroke-width="2"/>
    <rect x="280" y="112" width="215" height="145" rx="34" fill="#dbeafe" stroke="#2563eb" stroke-width="2.2"/>
    <text x="387" y="182" text-anchor="middle" font-size="13" font-weight="700" fill="#1e40af">Large Central</text>
    <text x="387" y="199" text-anchor="middle" font-size="13" font-weight="700" fill="#1e40af">Vacuole (Tonoplast)</text>
    <circle cx="236" cy="148" r="34" fill="#ddd6fe" stroke="#6d28d9" stroke-width="2.4"/>
    <circle cx="236" cy="148" r="12" fill="#5b21b6"/>
    <text x="236" y="196" text-anchor="middle" font-size="11" font-weight="700" fill="#5b21b6">Nucleus</text>
    <ellipse cx="238" cy="256" rx="34" ry="18" fill="#4ade80" stroke="#166534" stroke-width="2"/>
    <line x1="218" y1="256" x2="258" y2="256" stroke="#166534" stroke-width="1.5"/>
    <ellipse cx="482" cy="282" rx="30" ry="15" fill="#4ade80" stroke="#166534" stroke-width="2"/>
    <ellipse cx="348" cy="285" rx="28" ry="14" fill="#fed7aa" stroke="#c2410c" stroke-width="2"/>
    <path d="M 326 285 Q 338 276 348 285 T 370 285" fill="none" stroke="#c2410c" stroke-width="1.5"/>
    <path d="M 480 96 Q 505 88 520 100 M 482 104 Q 505 97 518 108" fill="none" stroke="#db2777" stroke-width="2.4"/>
    <line x1="170" y1="95" x2="105" y2="95" stroke="#15803d" stroke-width="1.5"/><text x="98" y="99" text-anchor="end" font-size="11.5" font-weight="700" fill="#166534">Cell Wall (Cellulose)</text>
    <line x1="184" y1="122" x2="105" y2="122" stroke="#16a34a" stroke-width="1.5"/><text x="98" y="126" text-anchor="end" font-size="11" font-weight="700" fill="#15803d">Plasma Membrane</text>
    <line x1="204" y1="256" x2="105" y2="256" stroke="#166534" stroke-width="1.5"/><text x="98" y="260" text-anchor="end" font-size="11.5" font-weight="700" fill="#166534">Chloroplast</text>
    <line x1="518" y1="104" x2="600" y2="104" stroke="#db2777" stroke-width="1.5"/><text x="606" y="108" font-size="11.5" font-weight="700" fill="#be185d">Golgi Apparatus</text>
    <line x1="376" y1="285" x2="600" y2="245" stroke="#c2410c" stroke-width="1.5"/><text x="606" y="249" font-size="11.5" font-weight="700" fill="#c2410c">Mitochondrion</text>
    """
    return _wrap(720, 390, "Structure of a Typical Plant Cell", body, "Unique to Plant Cells: Cellulose Cell Wall + Chloroplasts (Photosynthesis) + Large Central Vacuole"), "Structure of a Plant Cell", "Eukaryotic plant cell with fixed rectangular shape and plastids."


def _animal_cell():
    body = """
    <ellipse cx="360" cy="195" rx="195" ry="125" fill="#fff7ed" stroke="#ea580c" stroke-width="3.2"/>
    <circle cx="348" cy="186" r="46" fill="#ddd6fe" stroke="#6d28d9" stroke-width="2.6"/>
    <circle cx="348" cy="186" r="16" fill="#5b21b6"/>
    <text x="348" y="245" text-anchor="middle" font-size="11.5" font-weight="700" fill="#5b21b6">Nucleus &amp; Nucleolus</text>
    <path d="M 398 158 Q 422 152 414 176 Q 436 184 416 206" fill="none" stroke="#0284c7" stroke-width="3"/>
    <ellipse cx="242" cy="160" rx="30" ry="15" fill="#fed7aa" stroke="#c2410c" stroke-width="2"/>
    <path d="M 218 160 Q 230 151 242 160 T 266 160" fill="none" stroke="#c2410c" stroke-width="1.5"/>
    <ellipse cx="456" cy="245" rx="30" ry="15" fill="#fed7aa" stroke="#c2410c" stroke-width="2"/>
    <path d="M 248 242 Q 272 232 292 246 M 246 254 Q 272 244 294 258" fill="none" stroke="#db2777" stroke-width="2.8"/>
    <circle cx="465" cy="148" r="14" fill="#fecdd3" stroke="#e11d48" stroke-width="2"/>
    <rect x="282" y="106" width="18" height="8" fill="#059669"/><rect x="292" y="100" width="8" height="18" fill="#059669"/>
    <circle cx="295" cy="215" r="3" fill="#0f172a"/><circle cx="305" cy="222" r="3" fill="#0f172a"/><circle cx="430" cy="195" r="3" fill="#0f172a"/>
    <line x1="212" y1="160" x2="115" y2="135" stroke="#c2410c" stroke-width="1.4"/><text x="108" y="138" text-anchor="end" font-size="11.5" font-weight="700" fill="#c2410c">Mitochondrion (ATP)</text>
    <line x1="246" y1="250" x2="115" y2="262" stroke="#db2777" stroke-width="1.4"/><text x="108" y="266" text-anchor="end" font-size="11.5" font-weight="700" fill="#be185d">Golgi Apparatus</text>
    <line x1="285" y1="108" x2="115" y2="95" stroke="#059669" stroke-width="1.4"/><text x="108" y="99" text-anchor="end" font-size="11.5" font-weight="700" fill="#047857">Centrosome</text>
    <line x1="479" y1="148" x2="585" y2="128" stroke="#e11d48" stroke-width="1.4"/><text x="592" y="132" font-size="11.5" font-weight="700" fill="#be123c">Lysosome</text>
    <line x1="422" y1="184" x2="585" y2="184" stroke="#0284c7" stroke-width="1.4"/><text x="592" y="188" font-size="11.5" font-weight="700" fill="#0369a1">Endoplasmic Reticulum</text>
    <line x1="548" y1="226" x2="585" y2="246" stroke="#ea580c" stroke-width="1.4"/><text x="592" y="250" font-size="11.5" font-weight="700" fill="#c2410c">Plasma Membrane</text>
    """
    return _wrap(720, 390, "Structure of a Typical Animal Cell", body, "Animal Cells lack cell wall & chloroplasts; contain Centrosome (centrioles) & Lysosomes"), "Structure of an Animal Cell", "Eukaryotic animal cell bounded by a flexible phospholipid plasma membrane."


def _dna_replication():
    body = """
    <line x1="70" y1="176" x2="290" y2="176" stroke="#1d4ed8" stroke-width="4"/>
    <line x1="70" y1="208" x2="290" y2="208" stroke="#1d4ed8" stroke-width="4"/>
    <line x1="105" y1="176" x2="105" y2="208" stroke="#94a3b8" stroke-width="2"/><line x1="145" y1="176" x2="145" y2="208" stroke="#94a3b8" stroke-width="2"/>
    <line x1="185" y1="176" x2="185" y2="208" stroke="#94a3b8" stroke-width="2"/><line x1="225" y1="176" x2="225" y2="208" stroke="#94a3b8" stroke-width="2"/>
    <polygon points="290,192 332,168 332,216" fill="#fef08a" stroke="#ca8a04" stroke-width="2.2"/>
    <text x="315" y="196" text-anchor="middle" font-size="10" font-weight="700" fill="#854d0e">Helicase</text>
    <line x1="290" y1="176" x2="625" y2="96" stroke="#1d4ed8" stroke-width="4"/>
    <line x1="290" y1="208" x2="625" y2="292" stroke="#1d4ed8" stroke-width="4"/>
    <text x="54" y="180" text-anchor="end" font-size="12" font-weight="700" fill="#1d4ed8">5'</text>
    <text x="54" y="212" text-anchor="end" font-size="12" font-weight="700" fill="#1d4ed8">3'</text>
    <text x="635" y="100" font-size="12" font-weight="700" fill="#1d4ed8">3' (Template)</text>
    <text x="635" y="296" font-size="12" font-weight="700" fill="#1d4ed8">5' (Template)</text>
    <line x1="600" y1="122" x2="360" y2="178" stroke="#e11d48" stroke-width="3.6" marker-end="url(#bRed)"/>
    <text x="480" y="112" text-anchor="middle" font-size="12" font-weight="700" fill="#be123c">Leading Strand (Continuous, 5' -&gt; 3')</text>
    <line x1="368" y1="210" x2="430" y2="226" stroke="#059669" stroke-width="3.4" marker-end="url(#bGreen)"/>
    <line x1="452" y1="232" x2="514" y2="248" stroke="#059669" stroke-width="3.4" marker-end="url(#bGreen)"/>
    <line x1="536" y1="254" x2="598" y2="270" stroke="#059669" stroke-width="3.4" marker-end="url(#bGreen)"/>
    <text x="475" y="316" text-anchor="middle" font-size="12" font-weight="700" fill="#047857">Lagging Strand (Discontinuous - Okazaki Fragments, 5' -&gt; 3')</text>
    <text x="175" y="152" text-anchor="middle" font-size="11.5" font-weight="700" fill="#334155">Parental DNA Duplex</text>
    """
    return _wrap(720, 390, "DNA Replication Fork (Semiconservative Replication)", body, "DNA Polymerase always synthesizes 5' -> 3' | DNA Ligase joins Okazaki fragments"), "DNA Replication Fork", "Leading strand is continuous; lagging strand forms Okazaki fragments joined by DNA ligase."


def _antibody():
    body = """
    <line x1="342" y1="305" x2="342" y2="195" stroke="#1d4ed8" stroke-width="11" stroke-linecap="round"/>
    <line x1="378" y1="305" x2="378" y2="195" stroke="#1d4ed8" stroke-width="11" stroke-linecap="round"/>
    <line x1="342" y1="195" x2="256" y2="108" stroke="#1d4ed8" stroke-width="11" stroke-linecap="round"/>
    <line x1="378" y1="195" x2="464" y2="108" stroke="#1d4ed8" stroke-width="11" stroke-linecap="round"/>
    <line x1="278" y1="184" x2="218" y2="124" stroke="#e11d48" stroke-width="9" stroke-linecap="round"/>
    <line x1="442" y1="184" x2="502" y2="124" stroke="#e11d48" stroke-width="9" stroke-linecap="round"/>
    <line x1="348" y1="212" x2="372" y2="212" stroke="#f59e0b" stroke-width="3"/>
    <line x1="348" y1="226" x2="372" y2="226" stroke="#f59e0b" stroke-width="3"/>
    <line x1="282" y1="160" x2="298" y2="146" stroke="#f59e0b" stroke-width="3"/>
    <line x1="438" y1="160" x2="422" y2="146" stroke="#f59e0b" stroke-width="3"/>
    <polygon points="218,86 244,104 206,112" fill="#10b981" stroke="#047857" stroke-width="1.8"/>
    <polygon points="502,86 476,104 514,112" fill="#10b981" stroke="#047857" stroke-width="1.8"/>
    <text x="200" y="76" text-anchor="middle" font-size="12" font-weight="700" fill="#047857">Antigen Binding Site</text>
    <text x="520" y="76" text-anchor="middle" font-size="12" font-weight="700" fill="#047857">Antigen Binding Site</text>
    <text x="160" y="168" text-anchor="end" font-size="12" font-weight="700" fill="#be123c">Light Chain (L)</text>
    <line x1="166" y1="164" x2="232" y2="152" stroke="#be123c" stroke-width="1.4"/>
    <text x="556" y="168" font-size="12" font-weight="700" fill="#1d4ed8">Heavy Chain (H)</text>
    <line x1="550" y1="164" x2="438" y2="148" stroke="#1d4ed8" stroke-width="1.4"/>
    <text x="556" y="224" font-size="11.5" font-weight="700" fill="#b45309">Disulfide Bonds (-S-S-)</text>
    <line x1="550" y1="220" x2="378" y2="220" stroke="#b45309" stroke-width="1.4"/>
    <text x="360" y="330" text-anchor="middle" font-size="12" font-weight="700" fill="#334155">Constant Region (C-terminal) | Variable Region at tips (N-terminal)</text>
    """
    return _wrap(720, 390, "Structure of an Antibody Molecule (H2L2)", body, "4 Polypeptide Chains: 2 Heavy (H) + 2 Light (L) linked by Disulfide (-S-S-) Bonds"), "Structure of an Antibody Molecule (H2L2)", "Y-shaped immunoglobulin (IgG, IgA, IgM, IgE, IgD) produced by B-lymphocytes."


def _lac_operon():
    body = """
    <text x="36" y="76" font-size="12.5" font-weight="700" fill="#be123c">1. In Absence of Lactose (SWITCHED OFF)</text>
    <rect x="65" y="92" width="60" height="34" rx="5" fill="#e0e7ff" stroke="#4f46e5" stroke-width="2"/><text x="95" y="114" text-anchor="middle" font-size="12" font-weight="700">p</text>
    <rect x="130" y="92" width="70" height="34" rx="5" fill="#fde68a" stroke="#b45309" stroke-width="2"/><text x="165" y="114" text-anchor="middle" font-size="12" font-weight="700">i (Reg)</text>
    <rect x="218" y="92" width="60" height="34" rx="5" fill="#e0e7ff" stroke="#4f46e5" stroke-width="2"/><text x="248" y="114" text-anchor="middle" font-size="12" font-weight="700">p</text>
    <rect x="284" y="92" width="76" height="34" rx="5" fill="#fecdd3" stroke="#e11d48" stroke-width="2"/><text x="322" y="114" text-anchor="middle" font-size="12" font-weight="700">o (Op)</text>
    <rect x="366" y="92" width="90" height="34" rx="5" fill="#cbd5e1" stroke="#475569" stroke-width="2"/><text x="411" y="114" text-anchor="middle" font-size="12" font-weight="700">z</text>
    <rect x="462" y="92" width="90" height="34" rx="5" fill="#cbd5e1" stroke="#475569" stroke-width="2"/><text x="507" y="114" text-anchor="middle" font-size="12" font-weight="700">y</text>
    <rect x="558" y="92" width="90" height="34" rx="5" fill="#cbd5e1" stroke="#475569" stroke-width="2"/><text x="603" y="114" text-anchor="middle" font-size="12" font-weight="700">a</text>
    <path d="M 165 128 L 165 154 L 322 154 L 322 130" fill="none" stroke="#e11d48" stroke-width="2.2" marker-end="url(#bRed)"/>
    <rect x="206" y="142" width="102" height="22" rx="6" fill="#ffe4e6" stroke="#e11d48" stroke-width="1.5"/>
    <text x="257" y="157" text-anchor="middle" font-size="10.5" font-weight="700" fill="#9f1239">Repressor binds o</text>
    <text x="505" y="155" text-anchor="middle" font-size="11.5" font-weight="700" fill="#64748b">RNA Polymerase BLOCKED (No mRNA)</text>

    <line x1="36" y1="184" x2="684" y2="184" stroke="#cbd5e1" stroke-width="1.2" stroke-dasharray="6,4"/>

    <text x="36" y="210" font-size="12.5" font-weight="700" fill="#047857">2. In Presence of Lactose / Inducer (SWITCHED ON)</text>
    <rect x="65" y="226" width="60" height="34" rx="5" fill="#e0e7ff" stroke="#4f46e5" stroke-width="2"/><text x="95" y="248" text-anchor="middle" font-size="12" font-weight="700">p</text>
    <rect x="130" y="226" width="70" height="34" rx="5" fill="#fde68a" stroke="#b45309" stroke-width="2"/><text x="165" y="248" text-anchor="middle" font-size="12" font-weight="700">i (Reg)</text>
    <rect x="218" y="226" width="60" height="34" rx="5" fill="#e0e7ff" stroke="#4f46e5" stroke-width="2"/><text x="248" y="248" text-anchor="middle" font-size="12" font-weight="700">p</text>
    <rect x="284" y="226" width="76" height="34" rx="5" fill="#bbf7d0" stroke="#059669" stroke-width="2"/><text x="322" y="248" text-anchor="middle" font-size="12" font-weight="700">o (Free)</text>
    <rect x="366" y="226" width="90" height="34" rx="5" fill="#bbf7d0" stroke="#059669" stroke-width="2"/><text x="411" y="248" text-anchor="middle" font-size="11.5" font-weight="700">z (beta-gal)</text>
    <rect x="462" y="226" width="90" height="34" rx="5" fill="#bbf7d0" stroke="#059669" stroke-width="2"/><text x="507" y="248" text-anchor="middle" font-size="11.5" font-weight="700">y (Permease)</text>
    <rect x="558" y="226" width="90" height="34" rx="5" fill="#bbf7d0" stroke="#059669" stroke-width="2"/><text x="603" y="248" text-anchor="middle" font-size="11" font-weight="700">a (Transacet.)</text>
    <rect x="115" y="276" width="165" height="26" rx="6" fill="#d1fae5" stroke="#059669" stroke-width="1.6"/>
    <text x="197" y="293" text-anchor="middle" font-size="10.5" font-weight="700" fill="#065f46">Inducer inactivates Repressor</text>
    <line x1="366" y1="289" x2="640" y2="289" stroke="#059669" stroke-width="3" marker-end="url(#bGreen)"/>
    <text x="505" y="312" text-anchor="middle" font-size="11.5" font-weight="700" fill="#047857">Transcription ON -> lac mRNA -> 3 Enzymes</text>
    """
    return _wrap(720, 390, "The Lac Operon (Jacob & Monod Model)", body, "Lactose acts as Inducer | Structural genes: z = beta-galactosidase, y = permease, a = transacetylase"), "The Lac Operon", "Negative inducible gene regulation in E. coli."


_DRAWERS = {
    "bio|human_heart": _human_heart,
    "bio|nephron": _nephron,
    "bio|neuron": _neuron,
    "bio|plant_cell": _plant_cell,
    "bio|animal_cell": _animal_cell,
    "bio|dna_replication": _dna_replication,
    "bio|antibody": _antibody,
    "bio|lac_operon": _lac_operon,
}


def render(spec: str) -> tuple[str, str, str] | None:
    fn = _DRAWERS.get(spec)
    return fn() if fn else None