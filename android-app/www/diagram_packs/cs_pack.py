"""
LectureBrain Offline Computer Science Vector Diagram Pack (100% Offline, Crisp SVGs)
"""
from __future__ import annotations
import html

PRESETS: list[dict] = [
    {"id": "cs|binary_search_tree", "subject": "CS", "group": "Data Structures", "label": "Binary Search Tree (BST) & Traversal Orders", "keywords": "bst binary search tree data structure inorder preorder postorder dsa"},
    {"id": "cs|stack_queue", "subject": "CS", "group": "Data Structures", "label": "Stack (LIFO) vs Queue (FIFO) Operations", "keywords": "stack queue lifo fifo push pop enqueue dequeue data structure dsa"},
    {"id": "cs|tcp_handshake", "subject": "CS", "group": "Networking", "label": "TCP 3-Way Handshake (SYN, SYN-ACK, ACK)", "keywords": "tcp 3-way handshake syn ack networking client server connection"},
    {"id": "cs|osi_model", "subject": "CS", "group": "Networking", "label": "OSI 7-Layer Network Architecture", "keywords": "osi model 7 layers networking physical transport application tcp ip"},
    {"id": "cs|cpu_cycle", "subject": "CS", "group": "Computer Architecture", "label": "Von Neumann CPU Architecture & Fetch-Decode-Execute", "keywords": "von neumann cpu alu control unit registers ram fetch decode execute architecture"},
    {"id": "cs|logic_gates", "subject": "CS", "group": "Digital Logic", "label": "Digital Logic Gates (AND, OR, NOT, NAND, NOR, XOR)", "keywords": "logic gates and or not nand nor xor boolean digital electronics"},
]


def _wrap(w: int, h: int, title: str, body: str, note: str) -> str:
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}" width="{w}" height="{h}" '
        'font-family="Segoe UI, Arial, Helvetica, sans-serif">\n'
        '  <defs>\n'
        '    <marker id="csBlue" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M0 1 L9 5 L0 9 z" fill="#2563eb"/></marker>\n'
        '    <marker id="csRed" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M0 1 L9 5 L0 9 z" fill="#e11d48"/></marker>\n'
        '    <marker id="csGreen" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M0 1 L9 5 L0 9 z" fill="#059669"/></marker>\n'
        '  </defs>\n'
        f'  <rect x="0" y="0" width="{w}" height="{h}" rx="12" fill="#ffffff" stroke="#cbd5e1" stroke-width="1.2"/>\n'
        f'  <rect x="0" y="0" width="{w}" height="38" rx="12" fill="#0f172a"/>\n'
        f'  <rect x="0" y="20" width="{w}" height="18" fill="#0f172a"/>\n'
        f'  <line x1="0" y1="38" x2="{w}" y2="38" stroke="#06b6d4" stroke-width="2.5"/>\n'
        f'  <text x="18" y="24" font-size="13.5" font-weight="700" fill="#f8fafc">{html.escape(title)}</text>\n'
        f'  <text x="{w-18}" y="24" text-anchor="end" font-size="10.5" fill="#67e8f9" font-weight="600">CS OFFLINE VECTOR</text>\n'
        f'  {body}\n'
        f'  <rect x="18" y="{h-40}" width="{w-36}" height="28" rx="6" fill="#f8fafc" stroke="#e2e8f0" stroke-width="1"/>\n'
        f'  <text x="{w/2:.1f}" y="{h-22}" text-anchor="middle" font-size="11.5" fill="#334155" font-weight="600">{html.escape(note)}</text>\n'
        '</svg>'
    )


def _bst():
    body = """
    <line x1="360" y1="92" x2="230" y2="164" stroke="#334155" stroke-width="2.4"/>
    <line x1="360" y1="92" x2="490" y2="164" stroke="#334155" stroke-width="2.4"/>
    <line x1="230" y1="164" x2="155" y2="246" stroke="#334155" stroke-width="2.4"/>
    <line x1="230" y1="164" x2="305" y2="246" stroke="#334155" stroke-width="2.4"/>
    <line x1="490" y1="164" x2="415" y2="246" stroke="#334155" stroke-width="2.4"/>
    <line x1="490" y1="164" x2="565" y2="246" stroke="#334155" stroke-width="2.4"/>
    <circle cx="360" cy="92" r="24" fill="#fee2e2" stroke="#e11d48" stroke-width="2.8"/><text x="360" y="97" text-anchor="middle" font-size="14" font-weight="800" fill="#9f1239">50</text>
    <circle cx="230" cy="164" r="22" fill="#dbeafe" stroke="#2563eb" stroke-width="2.5"/><text x="230" y="169" text-anchor="middle" font-size="13.5" font-weight="700" fill="#1e3a8a">30</text>
    <circle cx="490" cy="164" r="22" fill="#dcfce7" stroke="#059669" stroke-width="2.5"/><text x="490" y="169" text-anchor="middle" font-size="13.5" font-weight="700" fill="#065f46">70</text>
    <circle cx="155" cy="246" r="20" fill="#dbeafe" stroke="#2563eb" stroke-width="2.2"/><text x="155" y="251" text-anchor="middle" font-size="13" font-weight="700" fill="#1e3a8a">20</text>
    <circle cx="305" cy="246" r="20" fill="#dbeafe" stroke="#2563eb" stroke-width="2.2"/><text x="305" y="251" text-anchor="middle" font-size="13" font-weight="700" fill="#1e3a8a">40</text>
    <circle cx="415" cy="246" r="20" fill="#dcfce7" stroke="#059669" stroke-width="2.2"/><text x="415" y="251" text-anchor="middle" font-size="13" font-weight="700" fill="#065f46">60</text>
    <circle cx="565" cy="246" r="20" fill="#dcfce7" stroke="#059669" stroke-width="2.2"/><text x="565" y="251" text-anchor="middle" font-size="13" font-weight="700" fill="#065f46">80</text>
    <text x="150" y="114" font-size="12" font-weight="700" fill="#1d4ed8">Left Subtree &lt; Root</text>
    <text x="570" y="114" text-anchor="end" font-size="12" font-weight="700" fill="#047857">Right Subtree &gt; Root</text>
    <text x="360" y="302" text-anchor="middle" font-size="11.5" font-weight="700" fill="#0f172a">Inorder (Sorted): 20, 30, 40, 50, 60, 70, 80  |  Preorder: 50, 30, 20, 40, 70, 60, 80</text>
    <text x="360" y="324" text-anchor="middle" font-size="11" fill="#475569">Average Search / Insert / Delete: O(log n) | Worst (Skewed): O(n)</text>
    """
    return _wrap(720, 390, "Binary Search Tree (BST) - Structure & Traversals", body, "BST Property: Left Child < Node < Right Child | Inorder traversal always gives sorted order"), "Binary Search Tree (BST)", "Core hierarchical data structure for fast ordered lookup."


def _stack_queue():
    body = """
    <rect x="28" y="56" width="320" height="278" rx="10" fill="#fff1f2" stroke="#e11d48" stroke-width="2"/>
    <text x="188" y="82" text-anchor="middle" font-size="14" font-weight="800" fill="#881337">STACK (LIFO - Last In, First Out)</text>
    <rect x="128" y="150" width="120" height="36" rx="5" fill="#fecdd3" stroke="#be123c" stroke-width="2"/><text x="188" y="173" text-anchor="middle" font-size="12" font-weight="700">30 (TOP)</text>
    <rect x="128" y="192" width="120" height="36" rx="5" fill="#ffffff" stroke="#be123c" stroke-width="1.8"/><text x="188" y="215" text-anchor="middle" font-size="12" font-weight="700">20</text>
    <rect x="128" y="234" width="120" height="36" rx="5" fill="#ffffff" stroke="#be123c" stroke-width="1.8"/><text x="188" y="257" text-anchor="middle" font-size="12" font-weight="700">10</text>
    <line x1="158" y1="102" x2="158" y2="144" stroke="#2563eb" stroke-width="2.4" marker-end="url(#csBlue)"/>
    <text x="118" y="124" font-size="11.5" font-weight="700" fill="#1d4ed8">PUSH</text>
    <line x1="218" y1="144" x2="218" y2="102" stroke="#e11d48" stroke-width="2.4" marker-end="url(#csRed)"/>
    <text x="230" y="124" font-size="11.5" font-weight="700" fill="#be123c">POP</text>
    <text x="188" y="302" text-anchor="middle" font-size="11" fill="#475569">Uses: Function Call Stack, Undo, DFS</text>

    <rect x="372" y="56" width="320" height="278" rx="10" fill="#eff6ff" stroke="#2563eb" stroke-width="2"/>
    <text x="532" y="82" text-anchor="middle" font-size="14" font-weight="800" fill="#1e3a8a">QUEUE (FIFO - First In, First Out)</text>
    <rect x="434" y="172" width="60" height="52" rx="5" fill="#bfdbfe" stroke="#1d4ed8" stroke-width="2"/><text x="464" y="203" text-anchor="middle" font-size="13" font-weight="700">10</text>
    <rect x="502" y="172" width="60" height="52" rx="5" fill="#ffffff" stroke="#1d4ed8" stroke-width="1.8"/><text x="532" y="203" text-anchor="middle" font-size="13" font-weight="700">20</text>
    <rect x="570" y="172" width="60" height="52" rx="5" fill="#dbeafe" stroke="#1d4ed8" stroke-width="2"/><text x="600" y="203" text-anchor="middle" font-size="13" font-weight="700">30</text>
    <text x="464" y="160" text-anchor="middle" font-size="11" font-weight="700" fill="#be123c">FRONT</text>
    <text x="600" y="160" text-anchor="middle" font-size="11" font-weight="700" fill="#047857">REAR</text>
    <line x1="430" y1="198" x2="386" y2="198" stroke="#e11d48" stroke-width="2.4" marker-end="url(#csRed)"/>
    <text x="408" y="236" text-anchor="middle" font-size="11" font-weight="700" fill="#be123c">DEQUEUE</text>
    <line x1="678" y1="198" x2="634" y2="198" stroke="#059669" stroke-width="2.4" marker-end="url(#csGreen)"/>
    <text x="652" y="236" text-anchor="middle" font-size="11" font-weight="700" fill="#047857">ENQUEUE</text>
    <text x="532" y="302" text-anchor="middle" font-size="11" fill="#475569">Uses: CPU Scheduling, BFS, Print Buffer</text>
    """
    return _wrap(720, 390, "Linear Data Structures: Stack (LIFO) vs Queue (FIFO)", body, "All core operations (Push, Pop, Enqueue, Dequeue, Peek) run in O(1) constant time"), "Stack vs Queue", "Fundamental linear abstract data types."


def _tcp_handshake():
    body = """
    <rect x="115" y="64" width="120" height="40" rx="8" fill="#dbeafe" stroke="#2563eb" stroke-width="2.4"/>
    <text x="175" y="89" text-anchor="middle" font-size="13.5" font-weight="800" fill="#1e3a8a">CLIENT</text>
    <rect x="485" y="64" width="120" height="40" rx="8" fill="#dcfce7" stroke="#059669" stroke-width="2.4"/>
    <text x="545" y="89" text-anchor="middle" font-size="13.5" font-weight="800" fill="#065f46">SERVER</text>
    <line x1="175" y1="104" x2="175" y2="330" stroke="#2563eb" stroke-width="3"/>
    <line x1="545" y1="104" x2="545" y2="330" stroke="#059669" stroke-width="3"/>
    <line x1="179" y1="138" x2="538" y2="174" stroke="#e11d48" stroke-width="2.8" marker-end="url(#csRed)"/>
    <text x="360" y="146" text-anchor="middle" font-size="12" font-weight="700" fill="#be123c">1. SYN (seq = x)</text>
    <text x="165" y="142" text-anchor="end" font-size="10.5" font-weight="700" fill="#475569">SYN_SENT</text>
    <line x1="541" y1="198" x2="182" y2="234" stroke="#2563eb" stroke-width="2.8" marker-end="url(#csBlue)"/>
    <text x="360" y="206" text-anchor="middle" font-size="12" font-weight="700" fill="#1d4ed8">2. SYN-ACK (seq = y, ack = x + 1)</text>
    <text x="556" y="202" font-size="10.5" font-weight="700" fill="#475569">SYN_RCVD</text>
    <line x1="179" y1="258" x2="538" y2="294" stroke="#059669" stroke-width="2.8" marker-end="url(#csGreen)"/>
    <text x="360" y="266" text-anchor="middle" font-size="12" font-weight="700" fill="#047857">3. ACK (seq = x + 1, ack = y + 1)</text>
    <rect x="260" y="302" width="200" height="26" rx="6" fill="#d1fae5" stroke="#059669" stroke-width="1.6"/>
    <text x="360" y="319" text-anchor="middle" font-size="11.5" font-weight="800" fill="#065f46">ESTABLISHED (Data Flow)</text>
    """
    return _wrap(720, 390, "TCP 3-Way Handshake (Connection Establishment)", body, "Reliable, full-duplex connection setup before HTTP/HTTPS data transfer begins"), "TCP 3-Way Handshake", "Synchronizes initial sequence numbers (ISN) between client and server."


def _osi_model():
    layers = [
        ("7. Application", "HTTP, HTTPS, DNS, SMTP, FTP", "#ffe4e6", "#be123c"),
        ("6. Presentation", "SSL/TLS Encryption, Compression, JSON", "#fef3c7", "#b45309"),
        ("5. Session", "Session Setup, Auth & Checkpoints", "#fef9c3", "#854d0e"),
        ("4. Transport", "TCP (Reliable) / UDP (Fast) | Ports", "#dcfce7", "#047857"),
        ("3. Network", "IP Addressing & Routing (Routers)", "#dbeafe", "#1d4ed8"),
        ("2. Data Link", "MAC Address, Frames, Ethernet (Switches)", "#e0e7ff", "#4338ca"),
        ("1. Physical", "Bits (0/1), Cables, Fiber, Wi-Fi Radio", "#f1f5f9", "#334155"),
    ]
    rows = []
    for idx, (name, desc, bg, fg) in enumerate(layers):
        y = 54 + idx * 41
        rows.append(
            f'<rect x="65" y="{y}" width="590" height="34" rx="7" fill="{bg}" stroke="{fg}" stroke-width="1.8"/>'
            f'<text x="86" y="{y+22}" font-size="12.5" font-weight="800" fill="{fg}">{html.escape(name)}</text>'
            f'<text x="245" y="{y+22}" font-size="12" font-weight="600" fill="#1e293b">{html.escape(desc)}</text>'
        )
    return _wrap(720, 390, "OSI 7-Layer Network Reference Model", "\n".join(rows), "Mnemonic (1 -> 7): Please Do Not Throw Sausage Pizza Away"), "OSI 7-Layer Model", "Standard conceptual framework for computer network protocols."


def _cpu_cycle():
    body = """
    <rect x="42" y="135" width="110" height="120" rx="10" fill="#eff6ff" stroke="#2563eb" stroke-width="2.2"/>
    <text x="97" y="192" text-anchor="middle" font-size="13" font-weight="800" fill="#1e3a8a">INPUT</text>
    <text x="97" y="210" text-anchor="middle" font-size="10.5" fill="#475569">Keyboard / Mic</text>

    <rect x="200" y="64" width="320" height="186" rx="12" fill="#f8fafc" stroke="#0f172a" stroke-width="2.8"/>
    <text x="360" y="88" text-anchor="middle" font-size="14" font-weight="800" fill="#0f172a">CPU (Central Processing Unit)</text>
    <rect x="220" y="102" width="132" height="58" rx="8" fill="#ffe4e6" stroke="#e11d48" stroke-width="2"/>
    <text x="286" y="128" text-anchor="middle" font-size="12" font-weight="800" fill="#9f1239">Control Unit</text>
    <text x="286" y="145" text-anchor="middle" font-size="10.5" fill="#475569">Fetch &amp; Decode</text>
    <rect x="368" y="102" width="132" height="58" rx="8" fill="#dcfce7" stroke="#059669" stroke-width="2"/>
    <text x="434" y="128" text-anchor="middle" font-size="12" font-weight="800" fill="#065f46">ALU</text>
    <text x="434" y="145" text-anchor="middle" font-size="10.5" fill="#475569">Arithmetic / Logic</text>
    <rect x="220" y="176" width="280" height="56" rx="8" fill="#fef3c7" stroke="#d97706" stroke-width="2"/>
    <text x="360" y="202" text-anchor="middle" font-size="12" font-weight="800" fill="#92400e">Registers (PC, IR, MAR, MDR, ACC)</text>
    <text x="360" y="219" text-anchor="middle" font-size="10.5" fill="#475569">Ultra-fast on-chip storage</text>

    <rect x="200" y="276" width="320" height="56" rx="10" fill="#e0e7ff" stroke="#4f46e5" stroke-width="2.2"/>
    <text x="360" y="302" text-anchor="middle" font-size="13" font-weight="800" fill="#312e81">MAIN MEMORY (RAM)</text>
    <text x="360" y="320" text-anchor="middle" font-size="10.5" fill="#4338ca">Stores both Instructions &amp; Data</text>

    <rect x="568" y="135" width="110" height="120" rx="10" fill="#ecfdf5" stroke="#059669" stroke-width="2.2"/>
    <text x="623" y="192" text-anchor="middle" font-size="13" font-weight="800" fill="#065f46">OUTPUT</text>
    <text x="623" y="210" text-anchor="middle" font-size="10.5" fill="#475569">Screen / Audio</text>

    <line x1="154" y1="195" x2="196" y2="195" stroke="#2563eb" stroke-width="2.6" marker-end="url(#csBlue)"/>
    <line x1="522" y1="195" x2="564" y2="195" stroke="#059669" stroke-width="2.6" marker-end="url(#csGreen)"/>
    <line x1="360" y1="252" x2="360" y2="274" stroke="#e11d48" stroke-width="2.4" marker-start="url(#csRed)" marker-end="url(#csRed)"/>
    """
    return _wrap(720, 390, "Von Neumann Architecture & CPU Instruction Cycle", body, "Instruction Cycle: 1. Fetch (RAM -> IR) -> 2. Decode (CU) -> 3. Execute (ALU) -> 4. Store"), "Von Neumann CPU Architecture", "Stored-program architecture used in modern computers."


def _logic_gates():
    body = """
    <line x1="55" y1="95" x2="90" y2="95" stroke="#0f172a" stroke-width="2"/><line x1="55" y1="125" x2="90" y2="125" stroke="#0f172a" stroke-width="2"/>
    <path d="M 90 80 L 128 80 A 30 30 0 0 1 128 140 L 90 140 Z" fill="#dbeafe" stroke="#2563eb" stroke-width="2.4"/>
    <line x1="158" y1="110" x2="190" y2="110" stroke="#0f172a" stroke-width="2"/>
    <text x="122" y="164" text-anchor="middle" font-size="12" font-weight="800" fill="#1e3a8a">AND: Y = A . B</text>

    <line x1="280" y1="95" x2="316" y2="95" stroke="#0f172a" stroke-width="2"/><line x1="280" y1="125" x2="316" y2="125" stroke="#0f172a" stroke-width="2"/>
    <path d="M 310 80 Q 350 80 375 110 Q 350 140 310 140 Q 326 110 310 80 Z" fill="#dcfce7" stroke="#059669" stroke-width="2.4"/>
    <line x1="375" y1="110" x2="408" y2="110" stroke="#0f172a" stroke-width="2"/>
    <text x="345" y="164" text-anchor="middle" font-size="12" font-weight="800" fill="#065f46">OR: Y = A + B</text>

    <line x1="505" y1="110" x2="540" y2="110" stroke="#0f172a" stroke-width="2"/>
    <polygon points="540,82 540,138 592,110" fill="#ffe4e6" stroke="#e11d48" stroke-width="2.4"/>
    <circle cx="598" cy="110" r="6" fill="#ffffff" stroke="#e11d48" stroke-width="2.4"/>
    <line x1="604" y1="110" x2="640" y2="110" stroke="#0f172a" stroke-width="2"/>
    <text x="572" y="164" text-anchor="middle" font-size="12" font-weight="800" fill="#9f1239">NOT: Y = A'</text>

    <line x1="55" y1="230" x2="90" y2="230" stroke="#0f172a" stroke-width="2"/><line x1="55" y1="260" x2="90" y2="260" stroke="#0f172a" stroke-width="2"/>
    <path d="M 90 215 L 126 215 A 30 30 0 0 1 126 275 L 90 275 Z" fill="#e0e7ff" stroke="#4f46e5" stroke-width="2.4"/>
    <circle cx="162" cy="245" r="6" fill="#ffffff" stroke="#4f46e5" stroke-width="2.4"/>
    <line x1="168" y1="245" x2="196" y2="245" stroke="#0f172a" stroke-width="2"/>
    <text x="124" y="302" text-anchor="middle" font-size="12" font-weight="800" fill="#3730a3">NAND: (A.B)'</text>

    <line x1="280" y1="230" x2="316" y2="230" stroke="#0f172a" stroke-width="2"/><line x1="280" y1="260" x2="316" y2="260" stroke="#0f172a" stroke-width="2"/>
    <path d="M 310 215 Q 348 215 372 245 Q 348 275 310 275 Q 326 245 310 215 Z" fill="#fef3c7" stroke="#d97706" stroke-width="2.4"/>
    <circle cx="378" cy="245" r="6" fill="#ffffff" stroke="#d97706" stroke-width="2.4"/>
    <line x1="384" y1="245" x2="412" y2="245" stroke="#0f172a" stroke-width="2"/>
    <text x="345" y="302" text-anchor="middle" font-size="12" font-weight="800" fill="#92400e">NOR: (A+B)'</text>

    <line x1="505" y1="230" x2="540" y2="230" stroke="#0f172a" stroke-width="2"/><line x1="505" y1="260" x2="540" y2="260" stroke="#0f172a" stroke-width="2"/>
    <path d="M 530 215 Q 544 245 530 275" fill="none" stroke="#7c3aed" stroke-width="2.4"/>
    <path d="M 540 215 Q 578 215 604 245 Q 578 275 540 275 Q 556 245 540 215 Z" fill="#f3e8ff" stroke="#7c3aed" stroke-width="2.4"/>
    <line x1="604" y1="245" x2="640" y2="245" stroke="#0f172a" stroke-width="2"/>
    <text x="572" y="302" text-anchor="middle" font-size="12" font-weight="800" fill="#5b21b6">XOR: A (+) B</text>
    """
    return _wrap(720, 390, "Digital Logic Gates & Boolean Expressions", body, "Universal Gates: NAND & NOR can build any Boolean circuit | De Morgan: (A.B)' = A' + B'"), "Digital Logic Gates", "Core building blocks of digital electronics & semiconductor Physics."


_DRAWERS = {
    "cs|binary_search_tree": _bst,
    "cs|stack_queue": _stack_queue,
    "cs|tcp_handshake": _tcp_handshake,
    "cs|osi_model": _osi_model,
    "cs|cpu_cycle": _cpu_cycle,
    "cs|logic_gates": _logic_gates,
}


def render(spec: str) -> tuple[str, str, str] | None:
    fn = _DRAWERS.get(spec)
    return fn() if fn else None