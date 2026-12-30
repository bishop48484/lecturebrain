(function () {
  "use strict";

  var TOUR_KEY = "lb_android_tour_done_v2";
  var LS_DEL = "lb_android_deleted_ids_v1";
  var LS_FAB_POS = "lb_android_cortex_fab_pos_v1";

  function B() { return window.__lbBridge || {}; }
  function esc(s) {
    return String(s == null ? "" : s).replace(/[&<>"']/g, function (c) {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c];
    });
  }
  function trunc(s, n) {
    var t = String(s || "").trim();
    return t.length > n ? t.slice(0, n - 1).trim() + "…" : t;
  }
  function toast(m, t) { if (B().toast) B().toast(m, t || ""); }

  /* =====================================================================
     1. ZERO-JITTER HOME CHAPTER SAVE MODE + DIRECT "FUSE TEACHER PDF"
     ===================================================================== */
  window.__lbCapResumeTargetId = "";
  window.__lbQcResumeTargetId = "";
  var _lastSig = "";

  function getNotesSig() {
    var notes = (B().getNotes ? B().getNotes() : []) || [];
    return notes.map(function (n) { return n.id + ":" + (n.chapter || ""); }).join("|");
  }

  function buildTargetOptionsHtml(selectedId, forFuseOnly) {
    var notes = (B().getNotes ? B().getNotes() : []) || [];
    var html = forFuseOnly
      ? '<option value="">-- Pick an existing chapter to fuse --</option>'
      : '<option value="">Create New Chapter</option>';
    notes.forEach(function (n) {
      var lbl = (n.subject || "Study") + " — " + (n.chapter || "Chapter");
      var sel = selectedId && selectedId === n.id ? " selected" : "";
      html += '<option value="' + esc(n.id) + '"' + sel + '>' + (forFuseOnly ? "" : "Resume: ") + esc(trunc(lbl, 44)) + '</option>';
    });
    return html;
  }

  function refreshResumePickers(force) {
    var sig = getNotesSig();
    if (!force && sig === _lastSig) return;
    var active = document.activeElement;
    var cSel = document.getElementById("lbmCapResumeSel");
    var qSel = document.getElementById("lbmQcResumeSel");
    // NEVER rebuild a select while user is actively interacting with its Android popup!
    if ((cSel && active === cSel) || (qSel && active === qSel)) return;
    _lastSig = sig;
    if (cSel) {
      var curC = cSel.value || window.__lbCapResumeTargetId || "";
      cSel.innerHTML = buildTargetOptionsHtml(curC, false);
      window.__lbCapResumeTargetId = cSel.value;
      updateFuseBtnState();
    }
    if (qSel) {
      var curQ = qSel.value || window.__lbQcResumeTargetId || "";
      qSel.innerHTML = buildTargetOptionsHtml(curQ, false);
      window.__lbQcResumeTargetId = qSel.value;
    }
  }
  window.__lbRefreshResumePickers = function () { refreshResumePickers(true); };

  function updateFuseBtnState() {
    var btn = document.getElementById("lbmFusePdfBtn");
    if (!btn) return;
    var hasTarget = !!(window.__lbCapResumeTargetId);
    btn.textContent = hasTarget ? "Fuse Teacher PDF into Selected Chapter" : "Pick a Chapter Above to Fuse Teacher PDF";
    btn.style.opacity = hasTarget ? "1" : "0.72";
  }

  async function fuseTeacherPdfIntoChapter(file) {
    if (!file) return;
    if (file.size > 15 * 1024 * 1024) { toast("Keep PDF under 15 MB.", "warn"); return; }
    var targetId = window.__lbCapResumeTargetId || "";
    var notes = (B().getNotes ? B().getNotes() : []) || [];
    var target = notes.find(function (x) { return x.id === targetId; });
    if (!target) { toast("Select an existing chapter in Chapter Save Mode first.", "warn"); return; }
    var cfg = B().loadCfg ? B().loadCfg() : {};
    if (!cfg.geminiKey) { if (B().openWizard) B().openWizard(); toast("Connect Gemini to fuse teacher PDFs.", "warn"); return; }

    var progWrap = document.getElementById("capProcProg"), progFill = document.getElementById("capProcFill"), progLbl = document.getElementById("capProcLabel");
    if (progWrap) { progWrap.classList.add("show"); progFill.style.width = "18%"; progLbl.textContent = "Reading " + (file.name || "Teacher PDF") + "..."; }
    try {
      var b64 = await new Promise(function (res, rej) {
        var fr = new FileReader();
        fr.onerror = function () { rej(new Error("Could not read PDF file.")); };
        fr.onload = function (ev) { res(String(ev.target.result || "").split(",")[1] || ""); };
        fr.readAsDataURL(file);
      });
      if (!b64) throw new Error("Empty PDF file.");
      if (progFill) progFill.style.width = "48%";
      if (progLbl) progLbl.textContent = "Fusing Teacher PDF with \"" + trunc(target.chapter, 26) + "\"...";

      var prompt = "You are LectureBrain's Coaching App Lecture Fusion Engine.\n"
        + "Subject: " + (target.subject || "Study") + " | Chapter: " + (target.chapter || "Lecture") + "\n"
        + "TASK: Merge the attached teacher's board/slide PDF with the student's EXISTING CHAPTER NOTES below into ONE unified, non-repetitive, exam-ready Ink Markdown chapter.\n"
        + "STRICT RULES:\n"
        + "1. Combine exact formulas, derivations, and board problems from the PDF with spoken explanations, exam traps, and shortcuts from the existing notes.\n"
        + "2. Preserve existing `![...](...)` diagram/image tags cleanly.\n"
        + "3. DEDUPLICATE thoroughly — never repeat the chapter title, duplicate ## headings, or repeated theory.\n"
        + "4. IGNORE all ads, coaching batch promos, watermarks, coupon codes, and filler.\n"
        + "Return ONLY clean Markdown (start from ## sections, no # title, use $...$ math).\n\n"
        + "EXISTING CHAPTER NOTES:\n" + String(target.markdown || "").slice(0, 14000);

      var res = await B().callGemini(cfg, prompt, [{ inlineData: { mimeType: "application/pdf", data: b64 } }]);
      var merged = String((res && res.text) || "").trim();
      if (!merged || merged.length < 40) throw new Error("Could not fuse PDF — try again.");
      if (progFill) progFill.style.width = "95%";

      target.backupMarkdown = target.markdown || "";
      target.markdown = merged;
      target.editedHtml = "";
      target.updatedAt = Date.now();
      await B().persistNote(target);
      B().renderNote(target);
      if (B().renderLibrary) B().renderLibrary();
      if (B().renderProfileUi) B().renderProfileUi();
      B().switchTab("Read");
      toast("Teacher PDF fused cleanly into \"" + target.chapter + "\"!", "ok");
    } catch (e) {
      toast(e.message || "PDF fusion failed.", "warn");
    } finally {
      if (progWrap) progWrap.classList.remove("show");
    }
  }

  function mountResumePickers() {
    var capRow = document.getElementById("capStartRow");
    if (capRow && !document.getElementById("lbmCapResumeWrap")) {
      var d = document.createElement("div");
      d.id = "lbmCapResumeWrap"; d.className = "lbm-resume-box";
      d.innerHTML = '<label for="lbmCapResumeSel">Chapter Save Mode (New, Resume, or Fuse Teacher PDF)</label>'
        + '<select id="lbmCapResumeSel"></select>'
        + '<input id="lbmHomeFusePdfInput" type="file" accept="application/pdf,.pdf" style="display:none" />'
        + '<div class="lbm-fuse-row"><button type="button" id="lbmFusePdfBtn" class="btn sm soft full">Pick a Chapter Above to Fuse Teacher PDF</button></div>'
        + '<div class="lbm-fuse-hint">For protected coaching apps: record live Hinglish audio first, select that chapter above, then tap Fuse Teacher PDF to combine board slides with spoken shortcuts.</div>';
      capRow.parentElement.insertBefore(d, capRow);
      var sel = d.querySelector("#lbmCapResumeSel");
      sel.onchange = function () {
        window.__lbCapResumeTargetId = sel.value;
        updateFuseBtnState();
        if (sel.value && B().getNotes) {
          var found = B().getNotes().find(function (x) { return x.id === sel.value; });
          if (found) {
            var sIn = document.getElementById("capSubject"), cIn = document.getElementById("capChapter");
            if (sIn) sIn.value = (found.subject && !/^lecturebrain$/i.test(found.subject)) ? found.subject : "";
            if (cIn) cIn.value = found.chapter || "";
          }
        }
      };
      var fBtn = d.querySelector("#lbmFusePdfBtn");
      var fInp = d.querySelector("#lbmHomeFusePdfInput");
      fBtn.onclick = function () {
        if (!window.__lbCapResumeTargetId) {
          toast("Select an existing chapter in the dropdown above first.", "warn");
          sel.focus();
          return;
        }
        fInp.click();
      };
      fInp.addEventListener("change", function (ev) {
        var f = ev.target && ev.target.files && ev.target.files[0];
        ev.target.value = "";
        if (f) fuseTeacherPdfIntoChapter(f);
      });
    }
    var qcBtns = document.getElementById("qcPdfBtns");
    if (qcBtns && !document.getElementById("lbmQcResumeWrap")) {
      var qd = document.createElement("div");
      qd.id = "lbmQcResumeWrap"; qd.className = "lbm-resume-box";
      qd.innerHTML = '<label for="lbmQcResumeSel">Save Into (New or Resume Existing Chapter)</label>'
        + '<select id="lbmQcResumeSel"></select>';
      qcBtns.parentElement.insertBefore(qd, qcBtns.nextSibling);
      var qsel = qd.querySelector("select");
      qsel.onchange = function () {
        window.__lbQcResumeTargetId = qsel.value;
        if (qsel.value && B().getNotes) {
          var found = B().getNotes().find(function (x) { return x.id === qsel.value; });
          if (found) {
            var sIn = document.getElementById("qcSubject"), cIn = document.getElementById("qcChapter");
            if (sIn) sIn.value = (found.subject && !/^lecturebrain$/i.test(found.subject)) ? found.subject : "";
            if (cIn) cIn.value = found.chapter || "";
          }
        }
      };
    }
    refreshResumePickers(true);
  }

  /* =====================================================================
     2. FLOATING DRAGGABLE ASK CORTEX AI-HUMAN AVATAR + NOTES GREETING
     ===================================================================== */
  var _bubbleTimer = null;
  function mountCortexFab() {
    if (document.getElementById("lbmCortexFab")) return;
    var fab = document.createElement("div");
    fab.id = "lbmCortexFab"; fab.className = "lbm-cortex-fab";
    fab.setAttribute("role", "button"); fab.setAttribute("aria-label", "Ask Cortex AI");
    // Sleek friendly AI human tutor avatar SVG
    fab.innerHTML = '<div class="lbm-cortex-pulse"></div>'
      + '<svg viewBox="0 0 64 64" fill="none" xmlns="http://www.w3.org/2000/svg">'
      + '<circle cx="32" cy="23" r="11.5" fill="#fff1f2" stroke="#ffffff" stroke-width="2"/>'
      + '<circle cx="28" cy="22" r="2" fill="#0f172a"/><circle cx="36" cy="22" r="2" fill="#0f172a"/>'
      + '<path d="M27.5 27.5c1.3 1.8 3 2.5 4.5 2.5s3.2-.7 4.5-2.5" stroke="#e11d48" stroke-width="2.2" stroke-linecap="round"/>'
      + '<path d="M21 20c1.5-6.5 6-10 11-10s9.5 3.5 11 10" stroke="#ffe4e6" stroke-width="2.4" stroke-linecap="round"/>'
      + '<path d="M16 51c1.8-9.2 8.2-14.5 16-14.5S46.2 41.8 48 51" fill="#fff1f2" stroke="#ffffff" stroke-width="2" stroke-linecap="round"/>'
      + '<circle cx="48" cy="16" r="4.5" fill="#38bdf8" stroke="#ffffff" stroke-width="1.8"/>'
      + '</svg>';

    var bubble = document.createElement("div");
    bubble.id = "lbmCortexBubble"; bubble.className = "lbm-cortex-bubble";
    bubble.textContent = "Hi, I'm Cortex — ask me anything!";
    bubble.onclick = function () {
      bubble.classList.remove("show");
      if (typeof window.openAskModal === "function") window.openAskModal();
    };

    document.body.appendChild(fab);
    document.body.appendChild(bubble);

    // Restore saved corner position
    try {
      var saved = JSON.parse(localStorage.getItem(LS_FAB_POS) || "null");
      if (saved && typeof saved.x === "number" && typeof saved.y === "number") {
        var cx = Math.max(10, Math.min(window.innerWidth - 66, saved.x));
        var cy = Math.max(66, Math.min(window.innerHeight - 120, saved.y));
        fab.style.left = cx + "px"; fab.style.top = cy + "px";
        fab.style.right = "auto"; fab.style.bottom = "auto";
      }
    } catch (e) {}

    function positionBubble() {
      var r = fab.getBoundingClientRect();
      var bw = 215;
      var left = (r.left > window.innerWidth / 2)
        ? Math.max(10, r.left - bw - 8)
        : Math.min(window.innerWidth - bw - 10, r.right + 8);
      var top = Math.max(68, Math.min(window.innerHeight - 120, r.top - 6));
      bubble.style.left = left + "px";
      bubble.style.top = top + "px";
    }

    // Smooth pointer drag with tap threshold (<= 8px = tap to open Ask Cortex)
    var dragging = false, moved = false, startX = 0, startY = 0, origL = 0, origT = 0;
    fab.addEventListener("pointerdown", function (ev) {
      dragging = true; moved = false;
      startX = ev.clientX; startY = ev.clientY;
      var r = fab.getBoundingClientRect();
      origL = r.left; origT = r.top;
      fab.setPointerCapture && fab.setPointerCapture(ev.pointerId);
    });
    fab.addEventListener("pointermove", function (ev) {
      if (!dragging) return;
      var dx = ev.clientX - startX, dy = ev.clientY - startY;
      if (Math.hypot(dx, dy) > 8) moved = true;
      if (!moved) return;
      bubble.classList.remove("show");
      var nx = Math.max(8, Math.min(window.innerWidth - 64, origL + dx));
      var ny = Math.max(60, Math.min(window.innerHeight - 116, origT + dy));
      fab.style.left = nx + "px"; fab.style.top = ny + "px";
      fab.style.right = "auto"; fab.style.bottom = "auto";
    });
    function endDrag(ev) {
      if (!dragging) return;
      dragging = false;
      if (moved) {
        var r = fab.getBoundingClientRect();
        try { localStorage.setItem(LS_FAB_POS, JSON.stringify({ x: Math.round(r.left), y: Math.round(r.top) })); } catch (e) {}
      } else {
        bubble.classList.remove("show");
        if (typeof window.openAskModal === "function") window.openAskModal();
      }
    }
    fab.addEventListener("pointerup", endDrag);
    fab.addEventListener("pointercancel", function () { dragging = false; });

    window.__lbShowCortexOnNotes = function (isNotesTab) {
      fab.classList.toggle("show", !!isNotesTab);
      if (!isNotesTab) {
        bubble.classList.remove("show");
        clearTimeout(_bubbleTimer);
        return;
      }
      setTimeout(function () {
        if (!fab.classList.contains("show")) return;
        positionBubble();
        bubble.classList.add("show");
        clearTimeout(_bubbleTimer);
        _bubbleTimer = setTimeout(function () { bubble.classList.remove("show"); }, 3800);
      }, 220);
    };
  }

  /* =====================================================================
     3. TWO-FINGER PINCH-TO-ZOOM (UP TO 300%) FOR NOTES & DIAGRAMS
     ===================================================================== */
  var _pinchPillTimer = null;
  function showPinchPill(pct) {
    var pill = document.getElementById("lbmPinchPill");
    if (!pill) {
      pill = document.createElement("div");
      pill.id = "lbmPinchPill"; pill.className = "lbm-pinch-pill";
      document.body.appendChild(pill);
    }
    pill.textContent = "Zoom " + Math.round(pct) + "%";
    pill.classList.add("show");
    clearTimeout(_pinchPillTimer);
    _pinchPillTimer = setTimeout(function () { pill.classList.remove("show"); }, 1100);
  }

  function attachNotesPinchZoom() {
    var paper = document.getElementById("notesPaper");
    if (!paper || paper.dataset.lbmFreeZoom) return;
    paper.dataset.lbmFreeZoom = "1";

    // Wrap #notesPaper inside a clean free-panning 2D viewport + sizer
    var vp = document.createElement("div");
    vp.id = "lbmNoteViewport";
    vp.style.cssText = "width:100%;overflow-x:auto;overflow-y:visible;-webkit-overflow-scrolling:touch;position:relative;touch-action:pan-x pan-y;";
    var sizer = document.createElement("div");
    sizer.id = "lbmNoteSizer";
    sizer.style.cssText = "position:relative;width:100%;";
    paper.parentNode.insertBefore(vp, paper);
    sizer.appendChild(paper);
    vp.appendChild(sizer);

    var curScale = 1.0, baseW = 0, baseH = 0;
    var pinching = false, startDist = 1, startScale = 1;
    var anchorX = 0, anchorY = 0, vpDocTop = 0, lastTap = 0;

    function resetNoteZoom() {
      curScale = 1.0;
      paper.style.transform = "";
      paper.style.transformOrigin = "";
      paper.style.width = "";
      sizer.style.width = "100%";
      sizer.style.height = "";
      vp.scrollLeft = 0;
      showPinchPill(100);
    }

    function applyFreeScale(sc, midX, midY, vpRectLeft) {
      curScale = Math.max(1.0, Math.min(3.0, Math.round(sc * 100) / 100));
      if (curScale <= 1.01) {
        resetNoteZoom();
        return;
      }
      paper.style.transformOrigin = "0 0";
      paper.style.width = baseW + "px";
      paper.style.transform = "scale(" + curScale + ")";
      sizer.style.width = Math.round(baseW * curScale) + "px";
      sizer.style.height = Math.round(baseH * curScale) + "px";
      // Pin the exact content point directly under the midpoint of the user's two fingers!
      vp.scrollLeft = Math.max(0, anchorX * curScale - (midX - vpRectLeft));
      window.scrollTo(0, Math.max(0, vpDocTop + anchorY * curScale - midY));
      showPinchPill(curScale * 100);
    }

    vp.addEventListener("touchstart", function (ev) {
      if (ev.touches.length === 2) {
        pinching = true;
        var t0 = ev.touches[0], t1 = ev.touches[1];
        startDist = Math.hypot(t0.clientX - t1.clientX, t0.clientY - t1.clientY) || 1;
        startScale = curScale;
        if (curScale <= 1.01) {
          baseW = vp.clientWidth || paper.offsetWidth || window.innerWidth;
          baseH = paper.offsetHeight || 600;
        }
        var r = vp.getBoundingClientRect();
        vpDocTop = r.top + window.scrollY;
        var mx = (t0.clientX + t1.clientX) / 2, my = (t0.clientY + t1.clientY) / 2;
        anchorX = (vp.scrollLeft + (mx - r.left)) / curScale;
        anchorY = (window.scrollY + my - vpDocTop) / curScale;
      } else if (ev.touches.length === 1 && !(ev.target && ev.target.closest("img, button, a, input"))) {
        var now = Date.now();
        if (now - lastTap < 280 && curScale > 1.05) {
          resetNoteZoom();
          lastTap = 0;
        } else {
          lastTap = now;
        }
      }
    }, { passive: true });

    vp.addEventListener("touchmove", function (ev) {
      if (!pinching || ev.touches.length !== 2) return;
      ev.preventDefault();
      var t0 = ev.touches[0], t1 = ev.touches[1];
      var d = Math.hypot(t0.clientX - t1.clientX, t0.clientY - t1.clientY);
      if (d > 10) {
        var r = vp.getBoundingClientRect();
        var mx = (t0.clientX + t1.clientX) / 2, my = (t0.clientY + t1.clientY) / 2;
        applyFreeScale(startScale * (d / startDist), mx, my, r.left);
      }
    }, { passive: false });

    vp.addEventListener("touchend", function (ev) { if (ev.touches.length < 2) pinching = false; }, { passive: true });
    vp.addEventListener("touchcancel", function () { pinching = false; }, { passive: true });
    window.__lbResetNotePinch = resetNoteZoom;
  }

  /* =====================================================================
     4. PRECISION DIAGRAM STUDIO (NEURAL NET, PIPELINE, CYCLE, ATLAS, VECTOR)
        + LaTeX-to-Unicode SVG Sanitizer (Zero raw $...$ inside diagrams!)
     ===================================================================== */
  function safeParseJson(raw) {
    var txt = String(raw || "").trim().replace(/^```(?:json)?\s*|\s*```$/gi, "").trim();
    var m = txt.match(/\{[\s\S]*\}/);
    if (!m) return {};
    var s = m[0].replace(/,\s*([}\]])/g, "$1").replace(/\\(?!["\\/bfnrtu])/g, "\\\\");
    try { return JSON.parse(s) || {}; }
    catch (e) { try { return JSON.parse(s.replace(/[\x00-\x1f]+/g, " ")) || {}; } catch (e2) { return {}; } }
  }
  function wrapTwo(text, maxChars) {
    var t = String(text || "").trim();
    if (t.length <= maxChars) return [t];
    var words = t.split(/\s+/);
    if (words.length <= 1) return [trunc(t, maxChars + 4)];
    var l1 = "", l2 = "";
    words.forEach(function (w) {
      if (!l1) l1 = w;
      else if (l1.length + 1 + w.length <= maxChars) l1 += " " + w;
      else l2 = (l2 + " " + w).trim();
    });
    return l2 ? [l1, trunc(l2, maxChars + 4)] : [l1];
  }
  function cleanSvgLatex(svg) {
    return svg.replace(/>([^<]*\$[^<]*)</g, function (_, inner) {
      var c = inner
        .replace(/\\text\{([^}]*)\}/g, "$1")
        .replace(/\\mathrm\{([^}]*)\}/g, "$1")
        .replace(/\\Delta/g, "Δ").replace(/\\approx/g, "≈").replace(/\\theta/g, "θ")
        .replace(/\\sigma/g, "σ").replace(/\\mu/g, "μ").replace(/\\lambda/g, "λ")
        .replace(/\\alpha/g, "α").replace(/\\beta/g, "β").replace(/\\eta/g, "η")
        .replace(/\\partial/g, "∂").replace(/\\nabla/g, "∇").replace(/\\times/g, "×")
        .replace(/\\rightarrow|\\to/g, "→").replace(/\\leq/g, "≤").replace(/\\geq/g, "≥")
        .replace(/_\{([^}]*)\}/g, "_$1").replace(/\^\{([^}]*)\}/g, "^$1")
        .replace(/\$/g, "");
      return ">" + c + "<";
    });
  }
  function svgHeader(w, h, title, subtitle) {
    return [
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ' + w + ' ' + h + '" width="' + w + '" height="' + h + '" text-rendering="optimizeLegibility">',
      '  <defs>',
      '    <style>text { font-family: Arial, "Helvetica Neue", Helvetica, sans-serif; } .t-title { font-size: 26px; font-weight: 700; fill: #0f172a; } .t-sub { font-size: 14.5px; font-weight: 400; fill: #475569; } .t-node { font-size: 15px; font-weight: 700; fill: #0f172a; } .t-pill { font-size: 13px; font-weight: 700; }</style>',
      '    <linearGradient id="bgGrad" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="#ffffff"/><stop offset="100%" stop-color="#f8fafc"/></linearGradient>',
      '    <marker id="arr-blue" viewBox="0 0 10 10" refX="8.5" refY="5" markerWidth="7.5" markerHeight="7.5" orient="auto-start-reverse"><path d="M 0 1.2 L 9 5 L 0 8.8 z" fill="#1d4ed8"/></marker>',
      '    <marker id="arr-red" viewBox="0 0 10 10" refX="8.5" refY="5" markerWidth="7.5" markerHeight="7.5" orient="auto-start-reverse"><path d="M 0 1.2 L 9 5 L 0 8.8 z" fill="#e11d48"/></marker>',
      '    <marker id="arr-green" viewBox="0 0 10 10" refX="8.5" refY="5" markerWidth="7.5" markerHeight="7.5" orient="auto-start-reverse"><path d="M 0 1.2 L 9 5 L 0 8.8 z" fill="#059669"/></marker>',
      '    <marker id="arr-amber" viewBox="0 0 10 10" refX="8.5" refY="5" markerWidth="7.5" markerHeight="7.5" orient="auto-start-reverse"><path d="M 0 1.2 L 9 5 L 0 8.8 z" fill="#d97706"/></marker>',
      '    <marker id="arr-purple" viewBox="0 0 10 10" refX="8.5" refY="5" markerWidth="7.5" markerHeight="7.5" orient="auto-start-reverse"><path d="M 0 1.2 L 9 5 L 0 8.8 z" fill="#7c3aed"/></marker>',
      '    <marker id="arr-slate" viewBox="0 0 10 10" refX="8.5" refY="5" markerWidth="7.5" markerHeight="7.5" orient="auto-start-reverse"><path d="M 0 1.2 L 9 5 L 0 8.8 z" fill="#334155"/></marker>',
      '  </defs>',
      '  <rect x="0" y="0" width="' + w + '" height="' + h + '" rx="20" fill="url(#bgGrad)" stroke="#cbd5e1" stroke-width="2"/>',
      '  <text x="' + (w / 2).toFixed(1) + '" y="42" text-anchor="middle" class="t-title">' + esc(trunc(title, 60)) + '</text>',
      subtitle ? '  <text x="' + (w / 2).toFixed(1) + '" y="66" text-anchor="middle" class="t-sub">' + esc(trunc(subtitle, 90)) + '</text>' : ''
    ];
  }
  function renderLegend(parts, W, y, items) {
    var widths = items.map(function (it) { return 22 + it[1].length * 8.6 + 24; });
    var tot = widths.reduce(function (a, b) { return a + b; }, 0) - 24;
    var cx = Math.max(54, (W - tot) / 2);
    items.forEach(function (it, idx) {
      parts.push('  <circle cx="' + (cx + 6).toFixed(1) + '" cy="' + (y - 4.5).toFixed(1) + '" r="6" fill="' + it[0] + '"/>'
        + '  <text x="' + (cx + 19).toFixed(1) + '" y="' + y.toFixed(1) + '" font-size="14" font-weight="700" fill="#0f172a">' + esc(it[1]) + '</text>');
      cx += widths[idx];
    });
  }
  function svgToDataUrl(svg) { return "data:image/svg+xml;base64," + btoa(unescape(encodeURIComponent(svg))); }

  function renderNeuralNetSvg(spec) {
    var W = 1200, H = 730;
    var title = String(spec.title || "Deep Neural Network Architecture").trim();
    var sub = String(spec.subtitle || "Forward Propagation, Activations & Backpropagation").trim();
    var layers = Array.isArray(spec.layers) ? spec.layers.filter(function (x) { return x && typeof x === "object"; }) : [];
    if (layers.length < 2) {
      layers = [
        { name: "Input Layer", nodes: ["x1", "x2", "x3", "x4"], role: "input", activation: "Features" },
        { name: "Hidden 1", nodes: ["h1", "h2", "h3", "h4", "h5"], role: "hidden", activation: "ReLU" },
        { name: "Hidden 2", nodes: ["z1", "z2", "z3", "z4"], role: "hidden", activation: "ReLU" },
        { name: "Output", nodes: ["y1", "y2", "y3"], role: "output", activation: "Softmax" }
      ];
    }
    layers = layers.slice(0, 6);
    var showBp = spec.backprop !== false;
    var formula = String(spec.formula || "z = W·x + b   |   a = σ(z)   |   W_new = W_old − η · (∂L / ∂W)").trim();
    var rc = { input: ["#dbeafe", "#1d4ed8", "#1e3a8a"], hidden: ["#ede9fe", "#7c3aed", "#4c1d95"], latent: ["#fef3c7", "#d97706", "#78350f"], output: ["#d1fae5", "#059669", "#064e3b"] };
    var parts = svgHeader(W, H, title, sub);
    parts.push('  <line x1="140" y1="98" x2="1060" y2="98" stroke="#1d4ed8" stroke-width="2.5" marker-end="url(#arr-blue)"/>'
      + '  <rect x="380" y="82" width="440" height="32" rx="16" fill="#eff6ff" stroke="#93c5fd" stroke-width="1.5"/>'
      + '  <text x="600" y="103" text-anchor="middle" font-size="14" font-weight="700" fill="#1e3a8a">Forward Propagation (Input x → Prediction ŷ)</text>');
    var nl = layers.length, xs = [];
    for (var i = 0; i < nl; i++) xs.push(140 + i * ((W - 280) / Math.max(1, nl - 1)));
    var yTop = 180, yBot = 474;
    var lCoords = layers.map(function (lay, li) {
      var raw = Array.isArray(lay.nodes) ? lay.nodes.map(function (n) { return typeof n === "object" ? (n.label || n.name || "") : String(n); }).filter(Boolean) : [];
      if (!raw.length) {
        var cnt = Math.min(6, Math.max(2, parseInt(lay.count, 10) || 4));
        var pfx = li === 0 ? "x" : (li === nl - 1 ? "ŷ" : ("h" + li + ","));
        for (var k = 0; k < cnt; k++) raw.push(pfx + (k + 1));
      }
      var disp = raw.length > 6 ? raw.slice(0, 3).concat(["⋮"], raw.slice(-2)) : raw.slice(0, 6);
      var m = disp.length;
      return disp.map(function (lbl, ni) {
        var cy = m === 1 ? (yTop + yBot) / 2 : yTop + ni * ((yBot - yTop) / (m - 1));
        return [xs[li], cy, trunc(lbl, 7), lbl === "⋮"];
      });
    });
    parts.push('  <g stroke-linecap="round">');
    for (var li = 0; li < nl - 1; li++) {
      var c1 = lCoords[li].filter(function (c) { return !c[3]; });
      var c2 = lCoords[li + 1].filter(function (c) { return !c[3]; });
      var op = (c1.length * c2.length) <= 20 ? "0.52" : "0.35";
      c1.forEach(function (a) { c2.forEach(function (b) {
        parts.push('    <line x1="' + (a[0] + 25).toFixed(1) + '" y1="' + a[1].toFixed(1) + '" x2="' + (b[0] - 25).toFixed(1) + '" y2="' + b[1].toFixed(1) + '" stroke="#64748b" stroke-width="1.4" opacity="' + op + '"/>');
      }); });
      var mx = (xs[li] + xs[li + 1]) / 2;
      parts.push('    <rect x="' + (mx - 34).toFixed(1) + '" y="128" width="68" height="25" rx="9" fill="#ffffff" stroke="#cbd5e1" stroke-width="1.3"/>'
        + '    <text x="' + mx.toFixed(1) + '" y="145" text-anchor="middle" font-size="13" font-weight="700" fill="#0f172a">W' + (li + 1) + ', b' + (li + 1) + '</text>');
    }
    parts.push('  </g>');
    layers.forEach(function (lay, li) {
      var role = String(lay.role || (li === 0 ? "input" : (li === nl - 1 ? "output" : "hidden"))).toLowerCase();
      var cols = rc[role] || rc.hidden, lx = xs[li], lname = trunc(lay.name || ("Layer " + (li + 1)), 18), act = trunc(lay.activation || "", 18);
      parts.push('  <rect x="' + (lx - 68).toFixed(1) + '" y="148" width="136" height="408" rx="18" fill="' + cols[0] + '" fill-opacity="0.32" stroke="' + cols[1] + '" stroke-opacity="0.28" stroke-width="1.3"/>'
        + '  <text x="' + lx.toFixed(1) + '" y="136" text-anchor="middle" font-size="15.5" font-weight="700" fill="' + cols[2] + '">' + esc(lname) + '</text>');
      lCoords[li].forEach(function (c) {
        if (c[3]) parts.push('  <text x="' + c[0].toFixed(1) + '" y="' + (c[1] + 7).toFixed(1) + '" text-anchor="middle" font-size="24" font-weight="700" fill="' + cols[1] + '">⋮</text>');
        else parts.push('  <circle cx="' + c[0].toFixed(1) + '" cy="' + c[1].toFixed(1) + '" r="24" fill="' + cols[0] + '" stroke="' + cols[1] + '" stroke-width="2.5"/>'
          + '  <text x="' + c[0].toFixed(1) + '" y="' + (c[1] + 5.5).toFixed(1) + '" text-anchor="middle" font-size="14" font-weight="700" fill="' + cols[2] + '">' + esc(c[2]) + '</text>');
      });
      if (act) {
        var pw = Math.max(96, act.length * 9 + 26);
        parts.push('  <rect x="' + (lx - pw / 2).toFixed(1) + '" y="516" width="' + pw.toFixed(1) + '" height="28" rx="14" fill="#ffffff" stroke="' + cols[1] + '" stroke-width="1.5"/>'
          + '  <text x="' + lx.toFixed(1) + '" y="535" text-anchor="middle" font-size="13.5" font-weight="700" fill="' + cols[1] + '">' + esc(act) + '</text>');
      }
    });
    if (showBp) {
      parts.push('  <line x1="1060" y1="592" x2="140" y2="592" stroke="#e11d48" stroke-width="2.5" stroke-dasharray="8 5" marker-end="url(#arr-red)"/>'
        + '  <rect x="340" y="576" width="520" height="32" rx="16" fill="#fff1f2" stroke="#fda4af" stroke-width="1.5"/>'
        + '  <text x="600" y="597" text-anchor="middle" font-size="14" font-weight="700" fill="#9f1239">Backpropagation &amp; Gradient Descent (Chain Rule ∂L/∂W)</text>');
    }
    parts.push('  <rect x="44" y="622" width="' + (W - 88) + '" height="82" rx="14" fill="#ffffff" stroke="#cbd5e1" stroke-width="1.4"/>');
    parts.push('  <text x="' + (W / 2).toFixed(1) + '" y="652" text-anchor="middle" font-size="15.5" font-weight="700" fill="#0f172a">' + esc(trunc(formula, 96)) + '</text>');
    renderLegend(parts, W, 686, [["#1d4ed8", "Input Features"], ["#7c3aed", "Hidden Layers"], ["#d97706", "Bottleneck / Latent"], ["#059669", "Output Predictions"]]);
    parts.push("</svg>");
    return parts.filter(Boolean).join("\n");
  }

  function renderPipelineSvg(spec) {
    var W = 1220, H = 740, title = String(spec.title || "Architecture Pipeline").trim(), sub = String(spec.subtitle || "Processing Pipeline").trim();
    var blocks = Array.isArray(spec.blocks) ? spec.blocks.filter(function (x) { return x && typeof x === "object"; }) : [];
    if (blocks.length < 2) {
      blocks = [
        { id: "b1", title: "Input Embedding", sub: "Token + Positional", detail: "d_model = 512", color: "blue" },
        { id: "b2", title: "Multi-Head Attention", sub: "Scaled Dot-Product", detail: "h = 8, d_k = 64", color: "purple" },
        { id: "b3", title: "Add & LayerNorm", sub: "Residual Stream", detail: "Norm(x + MHA(x))", color: "slate" },
        { id: "b4", title: "Feed-Forward (FFN)", sub: "Position-wise MLP", detail: "Linear → GELU → Linear", color: "green" },
        { id: "b5", title: "Linear + Softmax", sub: "Output Probabilities", detail: "P(y | x)", color: "amber" }
      ];
    }
    blocks = blocks.slice(0, 8);
    var skips = Array.isArray(spec.skips) ? spec.skips : [], footer = String(spec.footer || "Structured Architecture Pipeline").trim();
    var pal = { blue: ["#eff6ff", "#2563eb", "#1e3a8a"], purple: ["#f5f3ff", "#7c3aed", "#4c1d95"], green: ["#ecfdf5", "#059669", "#064e3b"], amber: ["#fffbeb", "#d97706", "#78350f"], red: ["#fff1f2", "#e11d48", "#881337"], slate: ["#f1f5f9", "#475569", "#0f172a"] };
    var parts = svgHeader(W, H, title, sub), n = blocks.length, coords = {}, ordered = [];
    if (n <= 4) {
      var gap = 46, bw = Math.min(245, (W - 180 - (n - 1) * gap) / n), bh = 122, x0 = (W - (n * bw + (n - 1) * gap)) / 2, by = 340 - bh / 2;
      blocks.forEach(function (b, i) { var bx = x0 + i * (bw + gap), bid = String(b.id || ("b" + (i + 1))); coords[bid] = [bx, by, bw, bh, 0]; ordered.push([bid, bx, by, bw, bh, 0, b]); });
    } else {
      var topN = Math.ceil(n / 2), botN = n - topN, g2 = 48, bw2 = Math.min(255, (W - 220 - (topN - 1) * g2) / topN), bh2 = 116;
      var x01 = (W - (topN * bw2 + (topN - 1) * g2)) / 2;
      for (var i = 0; i < topN; i++) { var bx1 = x01 + i * (bw2 + g2), id1 = String(blocks[i].id || ("b" + (i + 1))); coords[id1] = [bx1, 172, bw2, bh2, 0]; ordered.push([id1, bx1, 172, bw2, bh2, 0, blocks[i]]); }
      var x02 = (W - (botN * bw2 + (botN - 1) * g2)) / 2;
      for (var j = 0; j < botN; j++) { var bx2 = x02 + (botN - 1 - j) * (bw2 + g2), id2 = String(blocks[topN + j].id || ("b" + (topN + j + 1))); coords[id2] = [bx2, 420, bw2, bh2, 1]; ordered.push([id2, bx2, 420, bw2, bh2, 1, blocks[topN + j]]); }
    }
    for (var i = 0; i < ordered.length - 1; i++) {
      var a = ordered[i], b = ordered[i + 1];
      if (a[5] === b[5]) {
        if (b[1] > a[1]) parts.push('  <line x1="' + (a[1] + a[3] + 3).toFixed(1) + '" y1="' + (a[2] + a[4] / 2).toFixed(1) + '" x2="' + (b[1] - 5).toFixed(1) + '" y2="' + (b[2] + b[4] / 2).toFixed(1) + '" stroke="#334155" stroke-width="2.8" marker-end="url(#arr-slate)"/>');
        else parts.push('  <line x1="' + (a[1] - 3).toFixed(1) + '" y1="' + (a[2] + a[4] / 2).toFixed(1) + '" x2="' + (b[1] + b[3] + 5).toFixed(1) + '" y2="' + (b[2] + b[4] / 2).toFixed(1) + '" stroke="#334155" stroke-width="2.8" marker-end="url(#arr-slate)"/>');
      } else {
        var sx = a[1] + a[3] / 2, sy = a[2] + a[4] + 3, ex = b[1] + b[3] / 2, ey = b[2] - 5, my = (sy + ey) / 2;
        parts.push('  <path d="M ' + sx.toFixed(1) + ' ' + sy.toFixed(1) + ' L ' + sx.toFixed(1) + ' ' + my.toFixed(1) + ' L ' + ex.toFixed(1) + ' ' + my.toFixed(1) + ' L ' + ex.toFixed(1) + ' ' + ey.toFixed(1) + '" fill="none" stroke="#334155" stroke-width="2.8" marker-end="url(#arr-slate)"/>');
      }
    }
    var rightEdge = Math.max.apply(null, Object.keys(coords).map(function (k) { return coords[k][0] + coords[k][2]; })), topSk = 0, botSk = 0, sideSk = 0;
    skips.slice(0, 3).forEach(function (sk) {
      if (!sk || !coords[sk.from] || !coords[sk.to] || sk.from === sk.to) return;
      var c1 = coords[sk.from], c2 = coords[sk.to], lbl = trunc(sk.label || "Residual Skip", 22), lw = Math.max(122, lbl.length * 8.6 + 26);
      if (c1[4] === 0 && c2[4] === 0) {
        var sx = c1[0] + c1[2] / 2, ex = c2[0] + c2[2] / 2, ay = c1[1] - 46 - (topSk++) * 28;
        parts.push('  <path d="M ' + sx.toFixed(1) + ' ' + (c1[1] - 2) + ' C ' + sx.toFixed(1) + ' ' + ay + ', ' + ex.toFixed(1) + ' ' + ay + ', ' + ex.toFixed(1) + ' ' + (c2[1] - 5) + '" fill="none" stroke="#e11d48" stroke-width="2.3" stroke-dasharray="7 4" marker-end="url(#arr-red)"/>'
          + '  <rect x="' + ((sx + ex) / 2 - lw / 2).toFixed(1) + '" y="' + (ay - 12) + '" width="' + lw.toFixed(1) + '" height="25" rx="12.5" fill="#fff1f2" stroke="#fda4af" stroke-width="1.3"/>'
          + '  <text x="' + ((sx + ex) / 2).toFixed(1) + '" y="' + (ay + 4.5) + '" text-anchor="middle" font-size="13" font-weight="700" fill="#9f1239">' + esc(lbl) + '</text>');
      } else if (c1[4] === 1 && c2[4] === 1) {
        var sx2 = c1[0] + c1[2] / 2, ex2 = c2[0] + c2[2] / 2, ay2 = c1[1] + c1[3] + 48 + (botSk++) * 28;
        parts.push('  <path d="M ' + sx2.toFixed(1) + ' ' + (c1[1] + c1[3] + 2) + ' C ' + sx2.toFixed(1) + ' ' + ay2 + ', ' + ex2.toFixed(1) + ' ' + ay2 + ', ' + ex2.toFixed(1) + ' ' + (c2[1] + c2[3] + 5) + '" fill="none" stroke="#e11d48" stroke-width="2.3" stroke-dasharray="7 4" marker-end="url(#arr-red)"/>'
          + '  <rect x="' + ((sx2 + ex2) / 2 - lw / 2).toFixed(1) + '" y="' + (ay2 - 12) + '" width="' + lw.toFixed(1) + '" height="25" rx="12.5" fill="#fff1f2" stroke="#fda4af" stroke-width="1.3"/>'
          + '  <text x="' + ((sx2 + ex2) / 2).toFixed(1) + '" y="' + (ay2 + 4.5) + '" text-anchor="middle" font-size="13" font-weight="700" fill="#9f1239">' + esc(lbl) + '</text>');
      } else {
        var midY = (c1[4] === 0 ? (c1[1] + c1[3] + c2[1]) : (c2[1] + c2[3] + c1[1])) / 2;
        if (Math.abs((c1[0] + c1[2] / 2) - (c2[0] + c2[2] / 2)) < 25) {
          var rxL = Math.min(W - 42, rightEdge + 44 + (sideSk++) * 26), sy3 = c1[1] + c1[3] / 2, ey3 = c2[1] + c2[3] / 2, px3 = Math.min(W - lw / 2 - 14, rxL);
          parts.push('  <path d="M ' + (c1[0] + c1[2] + 2) + ' ' + sy3 + ' L ' + rxL + ' ' + sy3 + ' L ' + rxL + ' ' + ey3 + ' L ' + (c2[0] + c2[2] + 5) + ' ' + ey3 + '" fill="none" stroke="#e11d48" stroke-width="2.3" stroke-dasharray="7 4" marker-end="url(#arr-red)"/>'
            + '  <rect x="' + (px3 - lw / 2).toFixed(1) + '" y="' + (midY - 12.5) + '" width="' + lw.toFixed(1) + '" height="25" rx="12.5" fill="#fff1f2" stroke="#fda4af" stroke-width="1.3"/>'
            + '  <text x="' + px3.toFixed(1) + '" y="' + (midY + 4) + '" text-anchor="middle" font-size="13" font-weight="700" fill="#9f1239">' + esc(lbl) + '</text>');
        } else {
          var sx4 = c1[0] + c1[2] * 0.25, sy4 = c1[1] + c1[3] + 2, ex4 = c2[0] + c2[2] * 0.75, ey4 = c2[1] - 5;
          parts.push('  <path d="M ' + sx4.toFixed(1) + ' ' + sy4 + ' L ' + sx4.toFixed(1) + ' ' + midY + ' L ' + ex4.toFixed(1) + ' ' + midY + ' L ' + ex4.toFixed(1) + ' ' + ey4 + '" fill="none" stroke="#e11d48" stroke-width="2.3" stroke-dasharray="7 4" marker-end="url(#arr-red)"/>'
            + '  <rect x="' + ((sx4 + ex4) / 2 - lw / 2).toFixed(1) + '" y="' + (midY - 12.5) + '" width="' + lw.toFixed(1) + '" height="25" rx="12.5" fill="#fff1f2" stroke="#fda4af" stroke-width="1.3"/>'
            + '  <text x="' + ((sx4 + ex4) / 2).toFixed(1) + '" y="' + (midY + 4) + '" text-anchor="middle" font-size="13" font-weight="700" fill="#9f1239">' + esc(lbl) + '</text>');
        }
      }
    });
    ordered.forEach(function (it, idx) {
      var bx = it[1], by = it[2], bw = it[3], bh = it[4], b = it[6], col = pal[String(b.color || "blue").toLowerCase()] || pal.blue;
      parts.push('  <rect x="' + bx.toFixed(1) + '" y="' + by.toFixed(1) + '" width="' + bw.toFixed(1) + '" height="' + bh.toFixed(1) + '" rx="15" fill="' + col[0] + '" stroke="' + col[1] + '" stroke-width="2.4"/>'
        + '  <circle cx="' + (bx + 20).toFixed(1) + '" cy="' + (by + 20).toFixed(1) + '" r="12" fill="' + col[1] + '"/>'
        + '  <text x="' + (bx + 20).toFixed(1) + '" y="' + (by + 24.5).toFixed(1) + '" text-anchor="middle" font-size="12.5" font-weight="700" fill="#ffffff">' + (idx + 1) + '</text>'
        + '  <text x="' + (bx + bw / 2).toFixed(1) + '" y="' + (by + (b.sub ? 50 : 64)).toFixed(1) + '" text-anchor="middle" font-size="16" font-weight="700" fill="' + col[2] + '">' + esc(trunc(b.title || ("Stage " + (idx + 1)), 22)) + '</text>');
      if (b.sub) parts.push('  <text x="' + (bx + bw / 2).toFixed(1) + '" y="' + (by + 76).toFixed(1) + '" text-anchor="middle" font-size="14" font-weight="700" fill="#0f172a">' + esc(trunc(b.sub, 28)) + '</text>');
      if (b.detail) parts.push('  <text x="' + (bx + bw / 2).toFixed(1) + '" y="' + (by + 98).toFixed(1) + '" text-anchor="middle" font-size="13" font-weight="600" fill="#334155">' + esc(trunc(b.detail, 28)) + '</text>');
    });
    parts.push('  <rect x="46" y="646" width="' + (W - 92) + '" height="62" rx="14" fill="#ffffff" stroke="#cbd5e1" stroke-width="1.4"/>'
      + '  <text x="' + (W / 2).toFixed(1) + '" y="683" text-anchor="middle" font-size="15" font-weight="700" fill="#0f172a">' + esc(trunc(footer, 100)) + '</text></svg>');
    return parts.filter(Boolean).join("\n");
  }

  function renderCycleSvg(spec) {
    var W = 1240, H = 790, title = String(spec.title || "Scientific Cycle").trim(), sub = String(spec.subtitle || "Stepwise Cyclic Pathway").trim();
    var steps = Array.isArray(spec.steps) ? spec.steps.filter(function (x) { return x && typeof x === "object"; }) : [];
    if (steps.length < 3) {
      steps = [
        { node: "Citrate (6C)", enzyme: "Aconitase", out: "" },
        { node: "Isocitrate (6C)", enzyme: "Isocitrate DH", out: "NADH + CO₂", out_color: "green" },
        { node: "α-Ketoglutarate (5C)", enzyme: "α-KG DH", out: "NADH + CO₂", out_color: "green" },
        { node: "Succinyl-CoA (4C)", enzyme: "Synthetase", out: "GTP / ATP", out_color: "amber" },
        { node: "Succinate (4C)", enzyme: "Succinate DH", out: "FADH₂", out_color: "green" },
        { node: "Fumarate (4C)", enzyme: "Fumarase", out: "" },
        { node: "Malate (4C)", enzyme: "Malate DH", out: "NADH + H⁺", out_color: "green" },
        { node: "Oxaloacetate (4C)", enzyme: "Citrate Synthase", out: "CoA-SH", out_color: "blue" }
      ];
    }
    steps = steps.slice(0, 10);
    var entry = String(spec.entry || "").trim(), clbl = String(spec.center_label || title.split(":")[0]).trim();
    var csub = String(spec.center_sub || "Clockwise Cycle").trim(), netEq = String(spec.net_equation || "").trim();
    var parts = svgHeader(W, H, title, sub), cx = W / 2, cy = entry ? 418 : 388, rx = 350, ry = 212, n = steps.length;
    parts.push('  <ellipse cx="' + cx + '" cy="' + cy + '" rx="' + (rx * 0.35).toFixed(1) + '" ry="' + (ry * 0.37).toFixed(1) + '" fill="#eff6ff" fill-opacity="0.65" stroke="#93c5fd" stroke-width="2" stroke-dasharray="7 5"/>'
      + '  <text x="' + cx + '" y="' + (cy - 4) + '" text-anchor="middle" font-size="16" font-weight="700" fill="#1e3a8a">' + esc(trunc(clbl, 22)) + '</text>'
      + '  <text x="' + cx + '" y="' + (cy + 19) + '" text-anchor="middle" font-size="13.5" font-weight="700" fill="#334155">' + esc(trunc(csub, 26)) + '</text>');
    var pts = [], occ = [];
    steps.forEach(function (st, i) {
      var ang = -Math.PI / 2 + (2 * Math.PI * i) / n, nx = cx + rx * Math.cos(ang), ny = cy + ry * Math.sin(ang);
      var lbl = trunc(st.node || ("Step " + (i + 1)), 22), bw = Math.max(156, Math.min(228, lbl.length * 9.5 + 32)), bh = 42;
      pts.push([ang, nx, ny, bw, bh, st]); occ.push([nx - bw / 2 - 8, ny - bh / 2 - 8, nx + bw / 2 + 8, ny + bh / 2 + 8]);
    });
    if (entry) {
      var ebw = Math.max(150, entry.length * 9.2 + 32), ex = cx - ebw / 2, ey = 96, topNy = pts[0][2] - pts[0][4] / 2;
      parts.push('  <rect x="' + ex.toFixed(1) + '" y="' + ey + '" width="' + ebw.toFixed(1) + '" height="36" rx="12" fill="#f5f3ff" stroke="#7c3aed" stroke-width="2.4"/>'
        + '  <text x="' + cx + '" y="' + (ey + 23) + '" text-anchor="middle" font-size="14" font-weight="700" fill="#5b21b6">' + esc(trunc(entry, 26)) + '</text>'
        + '  <line x1="' + cx + '" y1="' + (ey + 38) + '" x2="' + cx + '" y2="' + (topNy - 5).toFixed(1) + '" stroke="#7c3aed" stroke-width="2.6" marker-end="url(#arr-purple)"/>');
      occ.push([ex - 14, ey - 10, ex + ebw + 14, topNy]);
    }
    var op = { green: ["#ecfdf5", "#059669", "#065f46", "arr-green"], red: ["#fff1f2", "#e11d48", "#9f1239", "arr-red"], amber: ["#fffbeb", "#d97706", "#92400e", "arr-amber"], blue: ["#eff6ff", "#1d4ed8", "#1e40af", "arr-blue"] };
    function hitOcc(x1, y1, x2, y2) { return occ.some(function (o) { return Math.min(x2, o[2]) - Math.max(x1, o[0]) > 0 && Math.min(y2, o[3]) - Math.max(y1, o[1]) > 0; }); }
    for (var i = 0; i < n; i++) {
      var a1 = pts[i][0], a2 = pts[(i + 1) % n][0], st = pts[i][5]; if (a2 <= a1) a2 += 2 * Math.PI;
      var amid = (a1 + a2) / 2, aS = a1 + (a2 - a1) * 0.25, aE = a1 + (a2 - a1) * 0.75;
      parts.push('  <path d="M ' + (cx + rx * Math.cos(aS)).toFixed(1) + ' ' + (cy + ry * Math.sin(aS)).toFixed(1) + ' Q ' + (cx + rx * 1.03 * Math.cos(amid)).toFixed(1) + ' ' + (cy + ry * 1.03 * Math.sin(amid)).toFixed(1) + ' ' + (cx + rx * Math.cos(aE)).toFixed(1) + ' ' + (cy + ry * Math.sin(aE)).toFixed(1) + '" fill="none" stroke="#2563eb" stroke-width="2.6" marker-end="url(#arr-blue)"/>');
      var enz = String(st.enzyme || "").trim();
      if (enz) {
        var exI = cx + rx * 0.67 * Math.cos(amid), eyI = cy + ry * 0.67 * Math.sin(amid), el = wrapTwo(enz, 17);
        if (el.length === 1) parts.push('  <text x="' + exI.toFixed(1) + '" y="' + (eyI + 4).toFixed(1) + '" text-anchor="middle" font-size="13.5" font-weight="700" fill="#5b21b6">' + esc(el[0]) + '</text>');
        else parts.push('  <text x="' + exI.toFixed(1) + '" y="' + (eyI - 3).toFixed(1) + '" text-anchor="middle" font-size="13" font-weight="700" fill="#5b21b6">' + esc(el[0]) + '</text><text x="' + exI.toFixed(1) + '" y="' + (eyI + 13).toFixed(1) + '" text-anchor="middle" font-size="13" font-weight="700" fill="#5b21b6">' + esc(el[1]) + '</text>');
      }
      var ot = trunc(st.out || "", 18);
      if (ot) {
        var ocol = op[String(st.out_color || (/atp|gtp/i.test(ot) ? "amber" : (/co2|co₂/i.test(ot) ? "red" : "green"))).toLowerCase()] || op.green;
        var ux = Math.cos(amid), uy = Math.sin(amid), ax1 = cx + rx * 1.04 * ux, ay1 = cy + ry * 1.04 * uy, pw = Math.max(100, ot.length * 9.2 + 24), ph = 29;
        var px = 0, py = 0, ax2 = 0, ay2 = 0, mults = [1.23, 1.32, 1.41];
        for (var mi = 0; mi < mults.length; mi++) {
          ax2 = cx + rx * mults[mi] * ux; ay2 = cy + ry * mults[mi] * uy;
          px = Math.max(pw / 2 + 20, Math.min(W - pw / 2 - 20, ax2 + (pw / 2 + 8) * ux));
          py = Math.max(98, Math.min(648, ay2 + (ph / 2 + 6) * uy));
          if (!hitOcc(px - pw / 2 - 4, py - ph / 2 - 4, px + pw / 2 + 4, py + ph / 2 + 4)) break;
        }
        occ.push([px - pw / 2 - 4, py - ph / 2 - 4, px + pw / 2 + 4, py + ph / 2 + 4]);
        parts.push('  <line x1="' + ax1.toFixed(1) + '" y1="' + ay1.toFixed(1) + '" x2="' + ax2.toFixed(1) + '" y2="' + ay2.toFixed(1) + '" stroke="' + ocol[1] + '" stroke-width="2.2" marker-end="url(#' + ocol[3] + ')"/>'
          + '  <rect x="' + (px - pw / 2).toFixed(1) + '" y="' + (py - ph / 2).toFixed(1) + '" width="' + pw.toFixed(1) + '" height="' + ph + '" rx="14.5" fill="' + ocol[0] + '" stroke="' + ocol[1] + '" stroke-width="1.5"/>'
          + '  <text x="' + px.toFixed(1) + '" y="' + (py + 4.5).toFixed(1) + '" text-anchor="middle" class="t-pill" fill="' + ocol[2] + '">' + esc(ot) + '</text>');
      }
    }
    pts.forEach(function (p) {
      parts.push('  <rect x="' + (p[1] - p[3] / 2).toFixed(1) + '" y="' + (p[2] - p[4] / 2).toFixed(1) + '" width="' + p[3].toFixed(1) + '" height="' + p[4] + '" rx="11" fill="#ffffff" stroke="#1d4ed8" stroke-width="2.4"/>'
        + '  <text x="' + p[1].toFixed(1) + '" y="' + (p[2] + 5.5).toFixed(1) + '" text-anchor="middle" class="t-node">' + esc(trunc(p[5].node || "", 22)) + '</text>');
    });
    parts.push('  <rect x="42" y="676" width="' + (W - 84) + '" height="88" rx="14" fill="#ffffff" stroke="#cbd5e1" stroke-width="1.4"/>');
    if (netEq) parts.push('  <text x="' + (W / 2).toFixed(1) + '" y="708" text-anchor="middle" font-size="14.5" font-weight="700" fill="#0f172a">' + esc(trunc(netEq, 104)) + '</text>');
    renderLegend(parts, W, netEq ? 742 : 725, [["#1d4ed8", "Intermediates"], ["#6d28d9", "Enzymes"], ["#059669", "NADH / FADH₂"], ["#d97706", "ATP / GTP"], ["#e11d48", "CO₂ Released"]]);
    parts.push("</svg>");
    return parts.filter(Boolean).join("\n");
  }

  function sanitizeSvg(raw) {
    var m = String(raw || "").match(/<svg\b[\s\S]*?<\/svg>/i);
    if (!m) return "";
    var svg = m[0]
      .replace(/<script\b[\s\S]*?<\/script>/gi, "")
      .replace(/<foreignObject\b[\s\S]*?<\/foreignObject>/gi, "")
      .replace(/\son[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/gi, "")
      .replace(/(?:xlink:)?href\s*=\s*["']\s*(?:javascript:|https?:|data:)[^"']*["']/gi, "");
    if (!/xmlns=/i.test(svg.split(">")[0])) svg = svg.replace(/<svg\b/i, '<svg xmlns="http://www.w3.org/2000/svg"');
    if (!/viewBox=/i.test(svg.split(">")[0])) svg = svg.replace(/<svg\b/i, '<svg viewBox="0 0 1140 700"');
    svg = svg.replace(/font-weight=["'](?:800|900)["']/gi, 'font-weight="700"');
    return cleanSvgLatex(svg).trim();
  }

  async function searchWikimediaAtlas(query) {
    var clean = String(query || "").replace(/[^A-Za-z0-9\s\-+()]/g, " ").trim();
    if (!clean) return null;
    var stop = { the: 1, a: 1, an: 1, of: 1, in: 1, on: 1, at: 1, to: 1, for: 1, with: 1, and: 1, or: 1, its: 1, their: 1, by: 1, from: 1, cross: 1, section: 1, diagram: 1, showing: 1, labeled: 1, labelled: 1, detailed: 1, simple: 1, human: 1, structure: 1, surrounding: 1, draw: 1, make: 1 };
    var core = (clean.toLowerCase().match(/[a-z0-9]+/g) || []).filter(function (w) { return w.length > 2 && !stop[w]; });
    var tries = [];
    if (clean.split(/\s+/).length <= 5) { tries.push(clean + " diagram"); tries.push(clean); }
    if (core.length >= 2) { tries.push(core.slice(0, 3).join(" ") + " diagram"); tries.push(core.slice(0, 2).join(" ")); }
    if (core.length) tries.push(core[0] + " diagram");
    var seen = {}; tries = tries.filter(function (q) { var k = q.trim(); if (!k || seen[k]) return false; seen[k] = 1; return true; });

    for (var qi = 0; qi < tries.length; qi++) {
      try {
        var u = "https://commons.wikimedia.org/w/api.php?action=query&origin=*&generator=search&gsrnamespace=6&gsrlimit=12&gsrsearch="
          + encodeURIComponent(tries[qi]) + "&prop=imageinfo&iiprop=url|mime|size&iiurlwidth=1000&format=json";
        var resp = await fetch(u);
        if (!resp.ok) continue;
        var data = await resp.json();
        var pages = data && data.query && data.query.pages ? Object.values(data.query.pages) : [];
        var best = null, bestSc = -999;
        pages.forEach(function (pg) {
          var t = String(pg.title || ""), tl = t.toLowerCase(), ii = (pg.imageinfo || [])[0];
          if (!ii) return;
          var mime = String(ii.mime || "").toLowerCase();
          if (mime.indexOf("image/svg") !== 0 && mime !== "image/png" && mime !== "image/jpeg") return;
          if (/[-_\s](fr|de|es|ru|ar|zh|ja|ko|pt|it|pl|nl|tr|uk|he|fa|hi|ta|te|bn|ca|cs|sv|hu|ro|vi)\.(svg|png|jpg)$/.test(tl)) return;
          if (/logo|icon|flag|coat_of_arms|portrait|photo|statue|stamp|coin/.test(tl)) return;
          var sc = (mime.indexOf("svg") >= 0 ? 35 : 20);
          if (/diagram|scheme|schematic|anatomy|structure|labeled|labelled|cycle/.test(tl)) sc += 25;
          if (/[-_\s]en\.(svg|png)$/.test(tl)) sc += 20;
          if (/unlabeled|blank|no_labels|mute|numbered/.test(tl)) sc -= 22;
          if (/openstax|baus|cnxx|gray/.test(tl)) sc += 18;
          core.forEach(function (tok) { if (tl.indexOf(tok) >= 0) sc += 8; });
          if (sc > bestSc) { bestSc = sc; best = { title: t, ii: ii, mime: mime }; }
        });
        if (best && bestSc >= 18) {
          var dl = best.ii.thumburl || best.ii.url;
          if (!dl) continue;
          var imgR = await fetch(dl);
          if (!imgR.ok) continue;
          var cleanT = best.title.replace(/^File:/i, "").replace(/\.[^.]+$/, "").replace(/_/g, " ").trim();
          var ct = (imgR.headers.get("content-type") || best.mime || "").toLowerCase();
          if (ct.indexOf("svg") >= 0 || /\.svg$/i.test(dl)) {
            var svgTxt = sanitizeSvg(await imgR.text());
            if (svgTxt) return { title: trunc(cleanT, 65), dataUrl: svgToDataUrl(svgTxt), engineUsed: "atlas", sourceLabel: "Verified Textbook Atlas (Wikimedia)" };
          } else {
            var blob = await imgR.blob();
            var dUrl = await new Promise(function (res) { var fr = new FileReader(); fr.onload = function () { res(String(fr.result || "")); }; fr.readAsDataURL(blob); });
            if (dUrl) return { title: trunc(cleanT, 65), dataUrl: dUrl, engineUsed: "atlas", sourceLabel: "Verified Textbook Atlas (Wikimedia)" };
          }
        }
      } catch (e) {}
    }
    return null;
  }

  async function generateSmartDiagramMobile(topic, autoChap, enginePref, detailPref) {
    var cfg = B().loadCfg ? B().loadCfg() : {};
    var cur = B().getCurrentNote ? B().getCurrentNote() : null;
    var chapCtx = cur ? String(cur.markdown || "").slice(0, 4200) : "";
    topic = String(topic || "").trim();
    enginePref = String(enginePref || "auto").toLowerCase();
    detailPref = String(detailPref || "detailed").toLowerCase();
    if (/\b(simple|minimal|less detail|brief|basic only)\b/i.test(topic)) detailPref = "minimal";
    var reason = "", searchQ = topic;

    if (autoChap && chapCtx && !topic) {
      if (!cfg.geminiKey && !cfg.groqKey) throw new Error("Connect Gemini in Profile/Wizard first.");
      var pp = 'Read these study notes and pick the SINGLE most helpful diagram.\nReturn ONLY JSON (use Unicode symbols, no backslashes): {"title":"short diagram name","search_query":"3-5 word English textbook query","kind":"neural_net|pipeline|cycle|atlas|vector","reason":"1 short sentence"}\nNOTES:\n' + chapCtx.slice(0, 3200);
      var pr = await B().callGemini(cfg, pp, []);
      var pl = safeParseJson(pr.text);
      topic = String(pl.title || "Core Concept Diagram").trim();
      searchQ = String(pl.search_query || topic).trim();
      reason = String(pl.reason || "").trim();
      if (enginePref === "auto" && /^(neural_net|pipeline|cycle|atlas|vector)$/.test(pl.kind || "")) enginePref = pl.kind;
    }
    if (!topic) throw new Error("Type a short diagram name or tap Auto-Detect.");

    var route = enginePref;
    if (route === "auto") {
      if (/\b(transformer|attention\s*mechanism|cnn|convolutional|resnet|gan\b|diffusion|rag\s*pipeline|ml\s*pipeline|encoder.?decoder|lstm|rnn\b|cpu\s*architecture|osi\s*model|flowchart)\b/i.test(topic)) route = "pipeline";
      else if (/\b(neural\s*net|mlp|perceptron|deep\s*learning|backprop|autoencoder|ann\b|dnn\b|artificial\s*neuron)\b/i.test(topic)) route = "neural_net";
      else if (/\b(krebs|citric\s*acid|tca\s*cycle|calvin\s*cycle|urea\s*cycle|nitrogen\s*cycle|carbon\s*cycle|cell\s*cycle|water\s*cycle)\b/i.test(topic)) route = "cycle";
      else if (/\b(heart|nephron|kidney|brain|neuron|axon|dendrite|myelin|synapse|eye|ear|lung|alveol|stomach|liver|pancreas|digestive|respiratory|circulatory|excretory|reproductive|dna|rna|chromosome|mitosis|meiosis|cell|mitochondri|chloroplast|nucleus|bacteria|virus|flower|leaf|stomata|xylem|phloem|skeleton|sarcomere|skin|tooth|spinal\s*cord|reflex\s*arc|volcano)\b/i.test(topic)) route = "atlas";
      else route = "vector";
    }

    if (route === "atlas") {
      var at = await searchWikimediaAtlas(searchQ);
      if (at) { at.detectedTopic = topic; at.reason = reason || "Matched verified labelled textbook figure."; return at; }
      if (enginePref === "atlas") throw new Error("No verified textbook figure found — try Auto or AI Vector.");
      route = "vector";
    }
    if (!cfg.geminiKey && !cfg.groqKey) throw new Error("Connect Gemini in Profile/Wizard to compile AI diagrams.");

    if (route === "neural_net") {
      var rNn = await B().callGemini(cfg, 'Create JSON for a neural network diagram of: ' + topic + '\nUse plain Unicode symbols (σ, η, ∂, ∇, ŷ, θ), NO backslashes or $.\nReturn ONLY JSON: {"title":"...","subtitle":"...","backprop":true,"formula":"z = W·x + b | a = σ(z)","layers":[{"name":"Input","role":"input","nodes":["x1","x2","x3","x4"],"activation":"Features"},{"name":"Hidden 1","role":"hidden","nodes":["h1","h2","h3","h4","h5"],"activation":"ReLU"},{"name":"Output","role":"output","nodes":["y1","y2","y3"],"activation":"Softmax"}]}', []);
      var spNn = safeParseJson(rNn.text); if (!spNn.title) spNn.title = topic;
      return { title: trunc(spNn.title, 65), dataUrl: svgToDataUrl(renderNeuralNetSvg(spNn)), engineUsed: "vector", detectedTopic: topic, sourceLabel: "Neural Network Architect", reason: reason || "Compiled with zero-overlap Neural Network Engine." };
    }
    if (route === "pipeline") {
      var rPl = await B().callGemini(cfg, 'Create JSON for an architecture/pipeline diagram of: ' + topic + '\nUse plain Unicode symbols, NO backslashes or $.\nReturn ONLY JSON: {"title":"...","subtitle":"...","footer":"concise equation","blocks":[{"id":"b1","title":"Short Title","sub":"Operation","detail":"Dims","color":"blue"}],"skips":[{"from":"b1","to":"b3","label":"Residual x + F(x)"}]} (4 to 8 blocks)', []);
      var spPl = safeParseJson(rPl.text); if (!spPl.title) spPl.title = topic;
      return { title: trunc(spPl.title, 65), dataUrl: svgToDataUrl(renderPipelineSvg(spPl)), engineUsed: "vector", detectedTopic: topic, sourceLabel: "Architecture Pipeline Engine", reason: reason || "Compiled with collision-free Pipeline Engine." };
    }
    if (route === "cycle") {
      var rCy = await B().callGemini(cfg, 'Create JSON for a circular cycle diagram of: ' + topic + '\nUse plain Unicode symbols (α, CO₂, FADH₂, →), NO backslashes or $.\nReturn ONLY JSON: {"title":"...","subtitle":"...","entry":"e.g. Acetyl-CoA (2C) or empty","center_label":"Short Name","center_sub":"Location","net_equation":"Net equation","steps":[{"node":"Citrate (6C)","enzyme":"Aconitase","out":"","out_color":"green"}]} (4 to 9 clockwise steps)', []);
      var spCy = safeParseJson(rCy.text); if (!spCy.title) spCy.title = topic;
      return { title: trunc(spCy.title, 65), dataUrl: svgToDataUrl(renderCycleSvg(spCy)), engineUsed: "vector", detectedTopic: topic, sourceLabel: "Precision Cycle Engine", reason: reason || "Compiled with collision-checked Cycle Engine." };
    }

    var detRule = detailPref === "minimal"
      ? "MINIMAL & CLEAN: essential shapes, primary arrows, crisp labels."
      : "HIGH DETAIL (DEFAULT): complete neat labels, leader lines, rich colours, equations/units, and a bottom Legend strip inside y=580..675.";
    var pVec = 'Generate ONE textbook-sharp SVG diagram for: ' + topic + '\n' + detRule + '\nRULES:\n1. Output ONLY `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1140 700" width="1140" height="700" text-rendering="optimizeLegibility">...</svg>`.\n2. Background `<rect x="0" y="0" width="1140" height="700" rx="20" fill="#f8fafc" stroke="#cbd5e1" stroke-width="2"/>`.\n3. Title centered at y=42 (font-size=26, font-weight=700, fill=#0f172a). Keep artwork inside x=80..1060, y=90..555, legends in y=580..675.\n4. Use `font-family="Arial,Helvetica,sans-serif"`, crisp font-size 14-16px, native `font-weight="700"`. NEVER write raw LaTeX dollar signs ($...$) or backslashes inside SVG text — always use plain Unicode (Δ, ≈, θ, σ, μ, →).\n5. Physics accuracy: mg straight down, N perpendicular to surface, friction parallel opposing motion.\n' + (chapCtx ? ("\nCHAPTER CONTEXT:\n" + chapCtx.slice(0, 1800)) : "");
    var rV = await B().callGemini(cfg, pVec, []);
    var cleanSvg = sanitizeSvg(rV.text);
    if (!cleanSvg) throw new Error("Could not build vector diagram — try Textbook Atlas or rephrase.");
    return { title: trunc(topic, 65), dataUrl: svgToDataUrl(cleanSvg), engineUsed: "vector", detectedTopic: topic, sourceLabel: detailPref === "minimal" ? "AI Vector (Minimal)" : "AI Vector (Detailed)", reason: reason || "Compiled high-clarity vector schematic." };
  }

  function compressImageFile(file) {
    return new Promise(function (resolve, reject) {
      var fr = new FileReader();
      fr.onerror = function () { reject(new Error("Could not read image.")); };
      fr.onload = function (ev) {
        var img = new Image();
        img.onerror = function () { resolve(String(ev.target.result || "")); };
        img.onload = function () {
          var maxW = 1400, w = img.naturalWidth || img.width, h = img.naturalHeight || img.height;
          if (w > maxW) { h = Math.round(h * (maxW / w)); w = maxW; }
          var c = document.createElement("canvas"); c.width = w; c.height = h;
          var ctx = c.getContext("2d"); ctx.fillStyle = "#ffffff"; ctx.fillRect(0, 0, w, h);
          ctx.drawImage(img, 0, 0, w, h);
          resolve(c.toDataURL("image/jpeg", 0.86));
        };
        img.src = String(ev.target.result || "");
      };
      fr.readAsDataURL(file);
    });
  }

  /* =====================================================================
     5. UNIFIED #diagModal (SMART DIAGRAM STUDIO + OWN IMAGE UPLOAD)
     ===================================================================== */
  var _dgDataUrl = "", _dgTitle = "", _dgEng = "vector", _dgTopic = "", _custDataUrl = "", _custName = "";

  function upgradeDiagramModal() {
    var modal = document.getElementById("diagModal");
    if (!modal || modal.dataset.lbmUpgraded) return;
    modal.dataset.lbmUpgraded = "1";
    var box = modal.querySelector(".modal-box");
    if (!box) return;
    box.innerHTML = [
      '<div class="modal-head"><h4>Diagram / Image Studio</h4><button type="button" class="btn sm ghost" onclick="closeDiagramModal()">&times;</button></div>',
      '<div class="lbm-seg">',
      '  <button type="button" id="lbmDgTabAi" class="active" onclick="lbmSetDgTab(\'ai\')">Smart AI &amp; Atlas</button>',
      '  <button type="button" id="lbmDgTabImg" onclick="lbmSetDgTab(\'img\')">Upload Own Image</button>',
      '</div>',
      '<input id="lbmCustImgFile" type="file" accept="image/*" style="display:none" />',
      '<input id="lbmCustCamFile" type="file" accept="image/*" capture="environment" style="display:none" />',
      '<div id="lbmDgPaneAi">',
      '  <div class="hint" style="margin-bottom:6px;">Type a short name (e.g. <b>Neuron</b>, <b>Human Heart</b>, <b>Krebs Cycle</b>, <b>Neural Network</b>, <b>Transformer</b>).</div>',
      '  <div class="lbm-inp-wrap">',
      '    <input id="lbmDgPrompt" class="inp" placeholder="e.g. Neuron, Krebs Cycle, Neural Network..." oninput="lbmToggleDgClr()" />',
      '    <button type="button" id="lbmDgClr" class="lbm-clear" onclick="lbmClearDgPrompt()">&times;</button>',
      '  </div>',
      '  <div class="lbm-row2">',
      '    <select id="lbmDgEngine" class="inp" style="font-size:12px;padding:8px;"><option value="auto">Auto (Smart Router)</option><option value="neural_net">Neural Network Architect</option><option value="pipeline">ML / Transformer Pipeline</option><option value="cycle">Circular Cycle</option><option value="atlas">Textbook Atlas (Bio)</option><option value="vector">AI Precision Vector</option></select>',
      '    <select id="lbmDgDetail" class="inp" style="font-size:12px;padding:8px;"><option value="detailed">Detailed (Default)</option><option value="minimal">Minimal / Simple</option></select>',
      '  </div>',
      '  <div class="row-actions" style="margin-top:8px;">',
      '    <button type="button" class="btn primary" style="flex:1;" id="lbmDgGenBtn" onclick="lbmGenDiag(false)">Generate</button>',
      '    <button type="button" class="btn soft" id="lbmDgAutoBtn" onclick="lbmGenDiag(true)">Auto-Detect</button>',
      '    <button type="button" class="btn ghost" onclick="lbmQuickUploadImg()">+ Image</button>',
      '  </div>',
      '  <div class="lbm-dg-meta" id="lbmDgMeta">',
      '    <div><span class="lbm-badge" id="lbmDgBadge">Atlas</span> <span id="lbmDgReason"></span></div>',
      '    <button type="button" class="btn sm ghost" id="lbmDgSwBtn" onclick="lbmSwitchDgEng()">Try Other</button>',
      '  </div>',
      '  <div class="lbm-preview" id="lbmDgPrev"><span class="hint">Preview appears here (tap to open &amp; pinch-zoom up to 300%).</span></div>',
      '  <div class="row-actions">',
      '    <button type="button" class="btn ghost" id="lbmDgZoomBtn" disabled onclick="lbmZoomCurDiag()">Preview</button>',
      '    <button type="button" class="btn primary" style="flex:1;" id="lbmDgInsBtn" disabled onclick="lbmInsertGenDiag()">+ Insert into Chapter</button>',
      '  </div>',
      '</div>',
      '<div id="lbmDgPaneImg" style="display:none;">',
      '  <div class="hint" style="margin-bottom:8px;">Drop any diagram, textbook figure, or photo from Gallery or Camera straight into your open chapter &amp; A4 PDF.</div>',
      '  <input id="lbmCustTitle" class="inp" placeholder="Diagram caption (optional)" style="margin-bottom:8px;" />',
      '  <div class="row-actions">',
      '    <button type="button" class="btn primary" style="flex:1;" onclick="document.getElementById(\'lbmCustImgFile\').click()">Gallery</button>',
      '    <button type="button" class="btn soft" style="flex:1;" onclick="document.getElementById(\'lbmCustCamFile\').click()">Camera</button>',
      '  </div>',
      '  <div class="lbm-preview" id="lbmCustPrev"><span class="hint">No image selected yet.</span></div>',
      '  <button type="button" class="btn primary full" id="lbmCustInsBtn" disabled onclick="lbmInsertCustImg()">+ Insert Image into Chapter</button>',
      '</div>'
    ].join("");

    function onPickCust(ev) {
      var f = ev.target && ev.target.files && ev.target.files[0];
      if (!f) return;
      ev.target.value = "";
      _custName = (f.name || "Custom Diagram").replace(/\.[^.]+$/, "").replace(/[_-]+/g, " ");
      document.getElementById("lbmCustPrev").innerHTML = '<span class="hint">Optimizing image...</span>';
      compressImageFile(f).then(function (dUrl) {
        _custDataUrl = dUrl;
        document.getElementById("lbmCustPrev").innerHTML = '<img src="' + dUrl + '" alt="Custom" />';
        document.getElementById("lbmCustInsBtn").disabled = false;
        var ti = document.getElementById("lbmCustTitle");
        if (ti && !ti.value.trim()) ti.value = _custName;
      }).catch(function (e) { toast(e.message || "Image error", "warn"); });
    }
    document.getElementById("lbmCustImgFile").addEventListener("change", onPickCust);
    document.getElementById("lbmCustCamFile").addEventListener("change", onPickCust);
  }

  window.openDiagramModal = function () { upgradeDiagramModal(); document.getElementById("diagModal").classList.add("open"); };
  window.lbmSetDgTab = function (t) {
    document.getElementById("lbmDgTabAi").classList.toggle("active", t === "ai");
    document.getElementById("lbmDgTabImg").classList.toggle("active", t === "img");
    document.getElementById("lbmDgPaneAi").style.display = t === "ai" ? "block" : "none";
    document.getElementById("lbmDgPaneImg").style.display = t === "img" ? "block" : "none";
  };
  window.lbmQuickUploadImg = function () { lbmSetDgTab("img"); var f = document.getElementById("lbmCustImgFile"); if (f) f.click(); };
  window.lbmToggleDgClr = function () { var i = document.getElementById("lbmDgPrompt"), b = document.getElementById("lbmDgClr"); if (i && b) b.classList.toggle("show", i.value.length > 0); };
  window.lbmClearDgPrompt = function () { var i = document.getElementById("lbmDgPrompt"); if (i) { i.value = ""; i.focus(); } lbmToggleDgClr(); };
  window.lbmSwitchDgEng = function () {
    var other = _dgEng === "atlas" ? "vector" : "atlas";
    var s = document.getElementById("lbmDgEngine"); if (s) s.value = other;
    var i = document.getElementById("lbmDgPrompt"); if (i && !i.value.trim() && _dgTopic) { i.value = _dgTopic; lbmToggleDgClr(); }
    lbmGenDiag(false, other);
  };
  window.lbmGenDiag = async function (autoChap, overrideEng) {
    var pIn = document.getElementById("lbmDgPrompt"), q = pIn ? pIn.value.trim() : "";
    var eng = overrideEng || (document.getElementById("lbmDgEngine") ? document.getElementById("lbmDgEngine").value : "auto");
    var det = document.getElementById("lbmDgDetail") ? document.getElementById("lbmDgDetail").value : "detailed";
    var gb = document.getElementById("lbmDgGenBtn"), ab = document.getElementById("lbmDgAutoBtn"), ib = document.getElementById("lbmDgInsBtn"), zb = document.getElementById("lbmDgZoomBtn"), prev = document.getElementById("lbmDgPrev"), meta = document.getElementById("lbmDgMeta");
    gb.disabled = true; ab.disabled = true; ib.disabled = true; zb.disabled = true;
    if (meta) meta.classList.remove("show");
    prev.innerHTML = '<span class="hint">Building precision diagram...</span>';
    try {
      var r = await generateSmartDiagramMobile(q, !!autoChap, eng, det);
      _dgDataUrl = r.dataUrl; _dgTitle = r.title || q || "Diagram"; _dgEng = r.engineUsed || "vector"; _dgTopic = r.detectedTopic || q || _dgTitle;
      if (autoChap && pIn && !pIn.value.trim() && _dgTopic) { pIn.value = _dgTopic; lbmToggleDgClr(); }
      prev.innerHTML = '<img src="' + _dgDataUrl + '" alt="' + esc(_dgTitle) + '" />';
      var bd = document.getElementById("lbmDgBadge"), rs = document.getElementById("lbmDgReason"), sw = document.getElementById("lbmDgSwBtn");
      if (bd) { bd.textContent = r.sourceLabel; bd.className = "lbm-badge" + (_dgEng === "atlas" ? "" : " vec"); }
      if (rs) rs.textContent = r.reason || "";
      if (sw) sw.textContent = _dgEng === "atlas" ? "Try AI Vector" : "Try Atlas";
      if (meta) meta.classList.add("show");
      ib.disabled = false; zb.disabled = false;
      toast("Diagram ready!", "ok");
    } catch (e) {
      prev.innerHTML = '<span class="hint" style="color:#fda4af;">' + esc(e.message || "Could not generate diagram.") + '</span>';
    } finally { gb.disabled = false; ab.disabled = false; }
  };
  window.lbmInsertGenDiag = function () { if (_dgDataUrl && B().insertDataImage) B().insertDataImage(_dgTitle || "Diagram", _dgDataUrl); };
  window.lbmInsertCustImg = function () {
    if (!_custDataUrl) return;
    var cap = (document.getElementById("lbmCustTitle").value || _custName || "Custom Diagram").trim();
    if (B().insertDataImage) B().insertDataImage(cap, _custDataUrl);
    _custDataUrl = ""; document.getElementById("lbmCustInsBtn").disabled = true;
  };

  /* =====================================================================
     6. FULLSCREEN DIAGRAM VIEWER — PINCH-TO-ZOOM (100%-300%, NO +/- BUTTONS)
     ===================================================================== */
  var _zPct = 100;
  var zBg = document.createElement("div");
  zBg.id = "lbmZoomBg"; zBg.className = "lbm-zoom-bg";
  zBg.innerHTML = '<div class="lbm-zoom-bar" onclick="event.stopPropagation()">'
    + '<span id="lbmZoomLbl" style="color:#f8fafc;font-size:12.5px;font-weight:800;min-width:46px;text-align:center;">100%</span>'
    + '<button type="button" class="cls" onclick="lbmCloseZoom()">Close &times;</button></div>'
    + '<div id="lbmZoomStage" class="lbm-zoom-stage" onclick="event.stopPropagation()"><img id="lbmZoomImg" src="" alt="Diagram" /></div>'
    + '<div class="lbm-zoom-hint">Pinch with 2 fingers to zoom (up to 300%) &bull; Double-tap to reset</div>';
  zBg.onclick = function () { lbmCloseZoom(); };
  document.body.appendChild(zBg);

  function applyDiagZoom() {
    var im = document.getElementById("lbmZoomImg"), lb = document.getElementById("lbmZoomLbl");
    if (!im) return;
    var baseW = Math.min(window.innerWidth * 0.92, 920);
    im.style.width = Math.round(baseW * (_zPct / 100)) + "px";
    if (lb) lb.textContent = Math.round(_zPct) + "%";
  }
  window.lbmCloseZoom = function () { zBg.classList.remove("open"); };
  window.lbmOpenZoom = function (src) {
    if (!src) return;
    var im = document.getElementById("lbmZoomImg");
    if (im) { im.src = src; _zPct = 100; zBg.classList.add("open"); applyDiagZoom(); }
  };
  window.lbmZoomCurDiag = function () { if (_dgDataUrl) lbmOpenZoom(_dgDataUrl); };

  // True focal-point 2D pinch-to-zoom + free pan + double-tap reset inside #lbmZoomStage
  (function () {
    var stage = document.getElementById("lbmZoomStage");
    var pActive = false, pDist = 1, pStartPct = 100, ancX = 0, ancY = 0, lastTap = 0;
    stage.addEventListener("touchstart", function (ev) {
      if (ev.touches.length === 2) {
        pActive = true;
        var t0 = ev.touches[0], t1 = ev.touches[1], r = stage.getBoundingClientRect();
        pDist = Math.hypot(t0.clientX - t1.clientX, t0.clientY - t1.clientY) || 1;
        pStartPct = _zPct;
        var mx = (t0.clientX + t1.clientX) / 2 - r.left;
        var my = (t0.clientY + t1.clientY) / 2 - r.top;
        var s0 = _zPct / 100;
        ancX = (stage.scrollLeft + mx) / s0;
        ancY = (stage.scrollTop + my) / s0;
      } else if (ev.touches.length === 1) {
        var now = Date.now();
        if (now - lastTap < 280) {
          var r2 = stage.getBoundingClientRect();
          var tx = ev.touches[0].clientX - r2.left, ty = ev.touches[0].clientY - r2.top;
          var oldS = _zPct / 100;
          var cx = (stage.scrollLeft + tx) / oldS, cy = (stage.scrollTop + ty) / oldS;
          _zPct = _zPct > 115 ? 100 : 200;
          applyDiagZoom();
          var newS = _zPct / 100;
          stage.scrollLeft = Math.max(0, cx * newS - tx);
          stage.scrollTop = Math.max(0, cy * newS - ty);
          lastTap = 0;
        } else lastTap = now;
      }
    }, { passive: true });
    stage.addEventListener("touchmove", function (ev) {
      if (!pActive || ev.touches.length !== 2) return;
      ev.preventDefault();
      var t0 = ev.touches[0], t1 = ev.touches[1], r = stage.getBoundingClientRect();
      var d = Math.hypot(t0.clientX - t1.clientX, t0.clientY - t1.clientY);
      if (d > 10) {
        _zPct = Math.max(100, Math.min(300, Math.round(pStartPct * (d / pDist))));
        applyDiagZoom();
        var mx = (t0.clientX + t1.clientX) / 2 - r.left;
        var my = (t0.clientY + t1.clientY) / 2 - r.top;
        var ns = _zPct / 100;
        stage.scrollLeft = Math.max(0, ancX * ns - mx);
        stage.scrollTop = Math.max(0, ancY * ns - my);
      }
    }, { passive: false });
    stage.addEventListener("touchend", function (ev) { if (ev.touches.length < 2) pActive = false; }, { passive: true });
  })();

  document.addEventListener("click", function (ev) {
    var img = ev.target && ev.target.closest ? ev.target.closest("#lbmDgPrev img, #lbmCustPrev img, #notesPaper img") : null;
    if (img && img.src) { ev.stopPropagation(); lbmOpenZoom(img.src); }
  });

  /* =====================================================================
     7. ALIGNED 8-STEP ANIMATED POINTING TUTORIAL + WELCOME SAMPLE NOTE
     ===================================================================== */
  var FINGER_SVG = '<svg width="36" height="36" viewBox="0 0 64 64" fill="none"><path d="M26 8c-3.3 0-6 2.7-6 6v21l-4.2-3.4c-2.6-2.1-6.4-1.7-8.5.9-1.9 2.3-1.7 5.7.4 7.8l14.6 14.9C25.1 58.1 29 59.7 33 59.7h7.5c9.7 0 17.5-7.8 17.5-17.5V29c0-3.3-2.7-6-6-6-1.3 0-2.6.4-3.6 1.2C47.7 21.8 45.5 20 42.8 20c-1.5 0-2.9.6-4 1.6C38 19.5 36 18 33.6 18c-.6 0-1.1.1-1.6.2V14c0-3.3-2.7-6-6-6z" fill="#f43f5e" stroke="#ffffff" stroke-width="3.2" stroke-linejoin="round"/></svg>';
  var STEPS = [
    { tab: "Home", sel: "#capStartRow", title: "1. Ad-Free Live Lecture Capture", desc: "Enter Subject & Chapter and tap Start. LectureBrain captures slides & Hinglish voice while automatically skipping ads, sponsor plugs, and repeated explanations.", welcome: true },
    { tab: "Home", sel: "#lbmCapResumeWrap", title: "2. Resume Chapter & Fuse Teacher PDF", desc: "Pick an existing chapter to continue Part 2/3 into the SAME note — or for protected coaching apps, capture live Hinglish voice then tap 'Fuse Teacher PDF' right here to merge board slides cleanly!" },
    { tab: "Read", sel: "#readDiagBtn", title: "3. Smart Diagram Studio & Own Image Upload", desc: "Tap Diagram right here to generate crisp Biology figures, Neural Networks, Cycles, or Physics schematics — or drop your own diagram from Gallery or Camera." },
    { tab: "Read", sel: "#lbmCortexFab", title: "4. Floating Ask Cortex AI Assistant", desc: "Tap your draggable Cortex avatar anytime (move it anywhere on screen!) to ask doubts or snap a tough numerical photo and save the solution into your chapter." },
    { tab: "Read", sel: "#notesPaper", title: "5. Ink Reader, Highlights & 300% Pinch-to-Zoom", desc: "Use two fingers to pinch-zoom notes or diagrams smoothly up to 300% (double-tap to reset), highlight key lines in yellow, and export crisp A4 PDFs." },
    { tab: "Read", sel: "[onclick*='openToolsSheet']", title: "6. Study Suite: Formula Vault, Radar & Walk Mode", desc: "Open Tools for 1-click subject Formula Vault cheat sheets, Mistake Notebook + 1-3-7-21 Revision Radar, hands-free Walk Mode audio recap, and a Study Timer." },
    { tab: "Library", sel: "#libSearch", title: "7. Clean Library & Permanent Delete", desc: "Search and filter chapters by subject. Deleting a chapter removes it permanently across your phone and cloud sync so it never comes back." },
    { tab: "Profile", sel: "#profAvatar", title: "8. Isolated Accounts & PC ↔ Phone Sync", desc: "Switch accounts cleanly with zero note overlap, and sign in with the same account on Windows & Android to keep chapters synced everywhere." }
  ];

  var _tIdx = 0, _tNodes = null;
  function clearTour() {
    if (_tNodes) { _tNodes.forEach(function (n) { if (n && n.parentNode) n.parentNode.removeChild(n); }); _tNodes = null; }
  }
  window.lbmSeedWelcomeNote = async function (openIt) {
    if (!B().persistNote || !B().getNotes) return;
    var notes = B().getNotes();
    var existing = notes.find(function (x) { return x.id === "welcome_lecturebrain_guide"; });
    if (!existing) {
      var wn = {
        id: "welcome_lecturebrain_guide",
        subject: "LectureBrain",
        chapter: "Welcome & Quick Study Guide",
        markdown: "## What LectureBrain Does on Your Phone\n"
          + "- **Ad-Free & Zero-Repetition Notes:** Watch lectures while LectureBrain skips ads, sponsor reads, and repeated teacher banter automatically.\n"
          + "- **Coaching App Lecture Fusion:** Capture live Hinglish voice during class, pick that chapter on Home, and tap **Fuse Teacher PDF** to merge board slides with spoken shortcuts.\n"
          + "- **Pinch-to-Zoom (up to 300%):** Pinch with two fingers anywhere on your notes or inside any diagram preview to zoom smoothly.\n\n"
          + "## Try These Tools Right Now\n"
          + "- **Diagram Studio:** Tap **Diagram** on the top bar to generate Biology figures, Cycles, Neural Networks, or upload your own Gallery/Camera photo.\n"
          + "- **Ask Cortex:** Tap the floating Cortex avatar at the bottom-right (drag it anywhere you like!).\n\n"
          + "## Sample Formula\n$$\\Delta U = Q - W \\qquad | \\qquad \\eta = 1 - \\frac{T_C}{T_H}$$\n\n"
          + "> [!KEY] Delete this welcome sample anytime from Library — it deletes permanently across phone & cloud.",
        backupMarkdown: "", pinned: false, updatedAt: Date.now()
      };
      try {
        var del = JSON.parse(localStorage.getItem(LS_DEL) || "[]").filter(function (id) { return id !== wn.id; });
        localStorage.setItem(LS_DEL, JSON.stringify(del));
      } catch (e) {}
      notes.unshift(wn);
      await B().persistNote(wn);
      existing = wn;
    }
    if (openIt && B().renderNote) {
      B().renderNote(existing);
      if (B().renderLibrary) B().renderLibrary();
      refreshResumePickers(true);
      toast("Welcome Guide loaded!", "ok");
    }
  };

  function renderTourStep() {
    if (!_tNodes) return;
    var st = STEPS[_tIdx];
    if (st.tab && B().switchTab) B().switchTab(st.tab);
    setTimeout(function () {
      if (!_tNodes) return;
      var el = document.querySelector(st.sel);
      if (el && el.scrollIntoView && st.sel !== "#lbmCortexFab") try { el.scrollIntoView({ block: "center", behavior: "instant" }); } catch (e) {}
      var r = el ? el.getBoundingClientRect() : null;
      if (!r || (r.width === 0 && r.height === 0)) r = { left: window.innerWidth / 2 - 60, top: 140, width: 120, height: 40, bottom: 180 };
      if (st.sel === "#notesPaper") r = { left: 16, top: Math.max(120, r.top), width: window.innerWidth - 32, height: 140, bottom: Math.max(120, r.top) + 140 };
      var spot = _tNodes[0], finger = _tNodes[1], card = _tNodes[2], pad = 5;
      spot.style.left = Math.max(4, r.left - pad) + "px";
      spot.style.top = Math.max(4, r.top - pad) + "px";
      spot.style.width = Math.min(window.innerWidth - 8, Math.max(36, r.width + pad * 2)) + "px";
      spot.style.height = Math.max(28, r.height + pad * 2) + "px";

      var nearBot = r.bottom > window.innerHeight - 255;
      finger.style.left = Math.min(window.innerWidth - 48, Math.max(8, r.left + r.width / 2 - 21)) + "px";
      finger.style.top = (nearBot ? Math.max(24, r.top - 48) : Math.min(window.innerHeight - 52, r.bottom + 6)) + "px";
      finger.style.transform = nearBot ? "rotate(180deg)" : "none";

      var cW = Math.min(350, window.innerWidth - 20);
      var cLeft = Math.max(10, Math.min(window.innerWidth - cW - 10, (window.innerWidth - cW) / 2));
      var cTop = nearBot ? Math.max(28, r.top - 245) : Math.min(window.innerHeight - 245, r.bottom + 52);
      card.style.left = cLeft + "px"; card.style.top = cTop + "px";

      card.innerHTML = '<div class="lbm-tour-step">Step ' + (_tIdx + 1) + ' of ' + STEPS.length + ' &bull; Guided Tour</div>'
        + '<div class="lbm-tour-title">' + esc(st.title) + '</div>'
        + '<div class="lbm-tour-desc">' + esc(st.desc) + '</div>'
        + (st.welcome ? '<div style="margin-bottom:9px;"><button type="button" class="btn sm ghost full" onclick="lbmSeedWelcomeNote(true)">Open Sample Welcome Note</button></div>' : '')
        + '<div class="lbm-tour-foot">'
        + '  <button type="button" class="btn sm ghost" onclick="lbmEndTour()">Skip Tour</button>'
        + '  <div style="display:flex;gap:6px;">'
        + (_tIdx > 0 ? '<button type="button" class="btn sm ghost" onclick="lbmStepTour(-1)">Back</button>' : '')
        + '    <button type="button" class="btn sm primary" onclick="lbmStepTour(1)">' + (_tIdx === STEPS.length - 1 ? 'Done' : 'Next &rarr;') + '</button>'
        + '  </div></div>';
    }, 150);
  }
  window.lbmStartTour = function (force) {
    if (!force && localStorage.getItem(TOUR_KEY) === "1") return;
    clearTour(); _tIdx = 0;
    var spot = document.createElement("div"); spot.className = "lbm-tour-spot";
    var finger = document.createElement("div"); finger.className = "lbm-tour-finger"; finger.innerHTML = FINGER_SVG;
    var card = document.createElement("div"); card.className = "lbm-tour-card";
    document.body.appendChild(spot); document.body.appendChild(finger); document.body.appendChild(card);
    _tNodes = [spot, finger, card];
    renderTourStep();
  };
  window.lbmStepTour = function (d) {
    _tIdx += d;
    if (_tIdx >= STEPS.length) { lbmEndTour(); return; }
    if (_tIdx < 0) _tIdx = 0;
    renderTourStep();
  };
  window.lbmEndTour = function () {
    try { localStorage.setItem(TOUR_KEY, "1"); } catch (e) {}
    clearTour();
  };

  function injectProfileTourBtn() {
    var prof = document.getElementById("paneProfile");
    if (!prof || document.getElementById("lbmReplayTourBtn")) return;
    var btn = document.createElement("button");
    btn.type = "button"; btn.id = "lbmReplayTourBtn"; btn.className = "btn soft full";
    btn.style.marginTop = "10px";
    btn.textContent = "Interactive Tutorial & Welcome Guide";
    btn.onclick = async function () { await lbmSeedWelcomeNote(false); lbmStartTour(true); };
    var anchor = document.getElementById("cloudSyncBadge");
    if (anchor && anchor.parentElement) anchor.parentElement.appendChild(btn);
    else prof.appendChild(btn);
  }

  var _sawWiz = false, _postWizDone = false;
  function isShown(id) {
    var el = document.getElementById(id);
    if (!el) return false;
    var cs = getComputedStyle(el);
    return cs.display !== "none" && cs.visibility !== "hidden" && (el.classList.contains("open") || el.classList.contains("show") || id === "authOverlay");
  }
  setInterval(function () {
    var wOpen = isShown("wizOverlay"), aOpen = isShown("authOverlay");
    if (wOpen) { _sawWiz = true; return; }
    if (!aOpen && _sawWiz && !_postWizDone && localStorage.getItem(TOUR_KEY) !== "1") {
      _sawWiz = false; _postWizDone = true;
      lbmSeedWelcomeNote(true).then(function () { setTimeout(function () { lbmStartTour(true); }, 450); });
    }
  }, 550);

  function bootAddons() {
    mountResumePickers();
    mountCortexFab();
    attachNotesPinchZoom();
    upgradeDiagramModal();
    injectProfileTourBtn();
    // Initial Cortex visibility based on active tab
    var readPane = document.getElementById("paneRead");
    if (readPane && readPane.classList.contains("active") && window.__lbShowCortexOnNotes) {
      window.__lbShowCortexOnNotes(true);
    }
  }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", bootAddons);
  else bootAddons();
})();


/* LectureBrain Help & Support Module (Android Mobile) */
(function () {
  "use strict";
  var LB_VER = "v1.5.3";
  var REPO = "https://github.com/bishop48484/lecturebrain";
  var SITE = "https://lecturebrain.pages.dev";
  var EMAIL = "lecturebrain.support@gmail.com";

  function liveVer() {
    try {
      if (window.LBAndroid && typeof window.LBAndroid.getAppVersionName === "function") {
        var v = window.LBAndroid.getAppVersionName();
        if (v) return "v" + String(v).replace(/^v/i, "");
      }
    } catch (e) {}
    return LB_VER;
  }

  function openExt(url) {
    try {
      if (window.LBAndroid && typeof window.LBAndroid.openExternal === "function") {
        window.LBAndroid.openExternal(url);
        return;
      }
      if (window.LBAndroid && typeof window.LBAndroid.openUrl === "function") {
        window.LBAndroid.openUrl(url);
        return;
      }
    } catch (e) {}
    if (url.indexOf("mailto:") === 0) {
      try { window.location.href = url; } catch (e) { window.open(url, "_blank"); }
    } else {
      window.open(url, "_blank", "noopener");
    }
  }

  function toastSafe(msg) {
    if (window.__lbBridge && window.__lbBridge.toast) window.__lbBridge.toast(msg, "ok");
  }

  function copyTxt(txt, okMsg) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(txt).then(function () { toastSafe(okMsg); }).catch(function () {});
    } else {
      var ta = document.createElement("textarea");
      ta.value = txt; document.body.appendChild(ta); ta.select();
      try { document.execCommand("copy"); toastSafe(okMsg); } catch (e) {}
      ta.remove();
    }
  }

  function diagText() {
    var v = liveVer();
    var scr = window.innerWidth + "x" + window.innerHeight;
    var mode = document.body.classList.contains("paper-mode") ? "Ink/Light" : "Dark";
    var ua = (navigator.userAgent || "Android").slice(0, 140);
    return ["App: LectureBrain Android " + v, "Theme: " + mode, "Screen: " + scr, "UA: " + ua].join("\n");
  }

  function ensureHelpModal() {
    var bg = document.getElementById("lbmHelpModalBg");
    if (bg) return bg;
    var v = liveVer();
    var bugUrl = REPO + "/issues/new?template=bug_report.yml&platform=Android&version=" + encodeURIComponent(v);
    var featUrl = REPO + "/issues/new?template=feature_request.yml&platform=Android";
    var mailUrl = "mailto:" + EMAIL + "?subject=" + encodeURIComponent("LectureBrain Support (" + v + " - Android)");

    bg = document.createElement("div");
    bg.id = "lbmHelpModalBg";
    bg.innerHTML = [
      '<div class="lbm-help-card" onclick="event.stopPropagation()">',
      '  <div class="lbm-help-head">',
      '    <div><h3>Help &amp; Support</h3><div class="lbm-help-sub">LectureBrain Android &bull; ' + v + '</div></div>',
      '    <button type="button" class="btn sm ghost" onclick="lbmCloseHelpModal()">&times;</button>',
      '  </div>',
      '  <div class="lbm-help-sec">Quick Help &amp; Common Questions</div>',
      '  <div class="lbm-help-faq">',
      '    <details open><summary>&#9656; How do I resume a chapter or fuse a teacher PDF?</summary><p>On <b>Home</b>, pick an existing chapter inside <b>Chapter Save Mode</b> to continue Part 2/3, or tap <b>Fuse Teacher PDF into Selected Chapter</b> to merge board slides with your live Hinglish voice notes.</p></details>',
      '    <details><summary>&#9656; How do I add diagrams or my own photo?</summary><p>In the <b>Notes</b> tab, tap <b>Diagram</b> on the top bar for Neural Networks, Cycles, Pipelines, Biology figures, or switch to <b>Upload Own Image</b> for Gallery/Camera.</p></details>',
      '    <details><summary>&#9656; How do I zoom notes &amp; diagrams or scan multiple photos?</summary><p>Pinch freely with 2 fingers on notes or diagrams (up to 300%, double-tap to reset). In <b>Quick Capture &rarr; Scan Photo &rarr; Gallery</b>, select multiple photos at once to build one clean chapter.</p></details>',
      '    <details><summary>&#9656; Where is Ask Cortex?</summary><p>On the <b>Notes</b> tab, look for the draggable floating Cortex avatar at the bottom-right. Drag it anywhere, tap to ask doubts or snap a photo, and tap <b>+ Save to Chapter</b> on any reply.</p></details>',
      '    <details><summary>&#9656; Cloud sync, switching accounts, or deleting data?</summary><p>Use the same login on Windows &amp; Android to sync. Signing out isolates your API keys and notes cleanly; use <b>Delete Account &amp; Data</b> in Profile to permanently erase an account.</p></details>',
      '  </div>',
      '  <div class="lbm-help-sec">Interactive Guidance</div>',
      '  <div class="lbm-help-grid">',
      '    <button type="button" class="lbm-help-act primary-act" id="lbmHelpCortexBtn"><strong>Ask Cortex</strong><span>Ask how any mobile tool works</span></button>',
      '    <button type="button" class="lbm-help-act" id="lbmHelpTourBtn"><strong>Interactive Tour</strong><span>8-step finger-guided tutorial</span></button>',
      '  </div>',
      '  <div class="lbm-help-sec">Report an Issue or Contact Us</div>',
      '  <div class="lbm-help-grid">',
      '    <button type="button" class="lbm-help-act" id="lbmHelpBugBtn"><strong>Report a Bug</strong><span>Pre-filled GitHub Issue form</span></button>',
      '    <button type="button" class="lbm-help-act" id="lbmHelpFeatBtn"><strong>Request Feature</strong><span>Share ideas on GitHub</span></button>',
      '    <button type="button" class="lbm-help-act" id="lbmHelpMailBtn"><strong>Email Support</strong><span>' + EMAIL + '</span></button>',
      '    <button type="button" class="lbm-help-act" id="lbmHelpCopyDiagBtn"><strong>Copy System Info</strong><span>Version &amp; screen details</span></button>',
      '    <button type="button" class="lbm-help-act" id="lbmHelpCopyMailBtn"><strong>Copy Email</strong><span>Copy support address</span></button>',
      '    <button type="button" class="lbm-help-act" id="lbmHelpSiteBtn"><strong>Website &amp; FAQ</strong><span>lecturebrain.pages.dev</span></button>',
      '  </div>',
      '  <div class="lbm-help-note">Privacy: Diagnostics never include your API keys, email, or notes.</div>',
      '</div>'
    ].join("");
    bg.onclick = function () { window.lbmCloseHelpModal(); };
    document.body.appendChild(bg);

    document.getElementById("lbmHelpCortexBtn").onclick = function () {
      window.lbmCloseHelpModal();
      if (typeof window.openAskModal === "function") window.openAskModal();
    };
    document.getElementById("lbmHelpTourBtn").onclick = async function () {
      window.lbmCloseHelpModal();
      if (window.lbmSeedWelcomeNote) await window.lbmSeedWelcomeNote(false);
      if (window.lbmStartTour) window.lbmStartTour(true);
    };
    document.getElementById("lbmHelpBugBtn").onclick = function () { openExt(bugUrl); };
    document.getElementById("lbmHelpFeatBtn").onclick = function () { openExt(featUrl); };
    document.getElementById("lbmHelpMailBtn").onclick = function () { openExt(mailUrl); };
    document.getElementById("lbmHelpCopyDiagBtn").onclick = function () { copyTxt(diagText(), "System info copied (no private data)."); };
    document.getElementById("lbmHelpCopyMailBtn").onclick = function () { copyTxt(EMAIL, "Support email copied."); };
    document.getElementById("lbmHelpSiteBtn").onclick = function () { openExt(SITE); };
    return bg;
  }

  window.lbmOpenHelpModal = function () { ensureHelpModal().classList.add("open"); };
  window.lbmCloseHelpModal = function () { var b = document.getElementById("lbmHelpModalBg"); if (b) b.classList.remove("open"); };

  function mountAndProfileHelpBtn() {
    var prof = document.getElementById("paneProfile");
    if (!prof || document.getElementById("lbmHelpProfBtn")) return;
    var row = document.createElement("div");
    row.className = "lbm-help-foot-row";
    row.innerHTML = '<button type="button" id="lbmHelpProfBtn" class="lbm-help-link-btn" onclick="lbmOpenHelpModal()">&#63; Help &amp; Support &bull; ' + liveVer() + '</button>';
    prof.appendChild(row);
  }

  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", mountAndProfileHelpBtn);
  else mountAndProfileHelpBtn();
  setTimeout(mountAndProfileHelpBtn, 900);
})();

