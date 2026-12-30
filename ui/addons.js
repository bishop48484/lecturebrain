(function () {
  "use strict";

  function toast(msg, kind) {
    if (typeof window.showToast === "function") window.showToast(msg, kind || "ok", 2600);
    else console.log("[LectureBrain]", msg);
  }
  function esc(s) {
    return String(s || "").replace(/[&<>"']/g, function (c) {
      return ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", "\"": "&quot;", "'": "&#39;" })[c];
    });
  }
  async function postApi(url, body) {
    if (typeof window.api === "function") return await window.api(url, body || {});
    var r = await fetch(url, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body || {}) });
    return await r.json();
  }
  function activeSid() {
    return typeof window.currentTargetSession === "function" ? (window.currentTargetSession() || "") : "";
  }
  async function pickNativeFile(kind) {
    try {
      return await postApi("/api/addons/pick-file", { kind: kind });
    } catch (e) {
      return { ok: false, fallback: true };
    }
  }

  /* =====================================================================
     1. INJECT MODALS INTO DOCUMENT
     ===================================================================== */
  var oldRoot = document.getElementById("lbPcAddonsRoot");
  if (oldRoot) oldRoot.remove();
  var host = document.createElement("div");
  host.id = "lbPcAddonsRoot";
  host.innerHTML = [
    '<div class="lba-bg" id="lbaProfModal" onclick="if(event.target===this) lbaClose(\'lbaProfModal\')">',
    '  <div class="lba-box">',
    '    <div class="lba-head"><h3>My Profile</h3><button class="lba-btn ghost" onclick="lbaClose(\'lbaProfModal\')">&times;</button></div>',
    '    <div class="lba-pfp-row">',
    '      <div class="lba-pfp" id="lbaPfpPreview">U</div>',
    '      <div style="flex:1;min-width:160px;">',
    '        <div id="lbaProfHeadName" style="font-size:17px;font-weight:800;color:#fff;">Student</div>',
    '        <div id="lbaProfHeadSub" class="lba-hint" style="margin:2px 0 8px;">LectureBrain Workspace</div>',
    '        <input id="lbaPfpFile" type="file" accept="image/*" style="display:none;" />',
    '        <div style="display:flex;gap:6px;flex-wrap:wrap;">',
    '          <button type="button" class="lba-btn" onclick="lbaPickProfilePhoto()">Change Photo</button>',
    '          <button type="button" class="lba-btn ghost" id="lbaRemovePfpBtn" style="display:none;" onclick="lbaRemovePfp()">Remove</button>',
    '        </div>',
    '      </div>',
    '    </div>',
    '    <div class="lba-stats">',
    '      <div class="lba-stat"><b id="lbaStChaps">0</b><span>Chapters</span></div>',
    '      <div class="lba-stat"><b id="lbaStPin">0</b><span>Pinned</span></div>',
    '      <div class="lba-stat"><b id="lbaStDue">0</b><span>Due Recap</span></div>',
    '      <div class="lba-stat"><b id="lbaStMis">0</b><span>Mistakes</span></div>',
    '    </div>',
    '    <div class="lba-row2">',
    '      <div><label class="lba-lbl">Display Name</label><input class="lba-inp" id="lbaProfName" placeholder="Your name" /></div>',
    '      <div><label class="lba-lbl">Study Goal / Exam</label><input class="lba-inp" id="lbaProfGoal" placeholder="e.g. Class 12 / JEE" /></div>',
    '    </div>',
    '    <div class="lba-row2">',
    '      <div><label class="lba-lbl">Email</label><input class="lba-inp" id="lbaProfEmail" placeholder="you@gmail.com" /></div>',
    '      <div><label class="lba-lbl">Mobile Number</label><input class="lba-inp" id="lbaProfPhone" placeholder="+91 ..." /></div>',
    '    </div>',
    '    <div class="lba-actions">',
    '      <button type="button" class="lba-btn primary" style="flex:1;" onclick="lbaSaveProfile()">Save Profile</button>',
    '      <button type="button" class="lba-btn ok" onclick="lbaRunCloudSync(true)">Sync PC &harr; Phone</button>',
    '      <button type="button" class="lba-btn danger" onclick="lbaClose(\'lbaProfModal\'); if(window.signOut) signOut();">Sign Out</button>',
    '    </div>',
    '  </div>',
    '</div>',

    '<div class="lba-bg" id="lbaTimerModal" onclick="if(event.target===this) lbaClose(\'lbaTimerModal\')">',
    '  <div class="lba-box">',
    '    <div class="lba-head"><h3>Study Timer</h3><button class="lba-btn ghost" onclick="lbaClose(\'lbaTimerModal\')">&times;</button></div>',
    '    <div class="lba-seg">',
    '      <button type="button" id="lbaTmDown" class="active" onclick="lbaSetTimerMode(\'countdown\')">Countdown</button>',
    '      <button type="button" id="lbaTmUp" onclick="lbaSetTimerMode(\'uptime\')">Reading Uptime</button>',
    '    </div>',
    '    <div class="lba-clock" id="lbaTmReadout">25:00</div>',
    '    <div id="lbaTmDownBox">',
    '      <div class="lba-pills">',
    '        <button type="button" class="lba-chip" data-lbtm="15" onclick="lbaSetTimerPreset(15)">15 min</button>',
    '        <button type="button" class="lba-chip active" data-lbtm="25" onclick="lbaSetTimerPreset(25)">25 min</button>',
    '        <button type="button" class="lba-chip" data-lbtm="45" onclick="lbaSetTimerPreset(45)">45 min</button>',
    '        <button type="button" class="lba-chip" data-lbtm="60" onclick="lbaSetTimerPreset(60)">60 min</button>',
    '      </div>',
    '      <div style="display:flex;gap:8px;margin-top:8px;">',
    '        <input class="lba-inp" id="lbaTmCustom" type="number" min="1" max="300" placeholder="Custom minutes (e.g. 35)" />',
    '        <button type="button" class="lba-btn" onclick="lbaApplyCustomTimer()">Set</button>',
    '      </div>',
    '    </div>',
    '    <div id="lbaTmUpBox" style="display:none;"><div class="lba-hint" style="text-align:center;">Counts up from 00:00 so you can track how long you have been studying.</div></div>',
    '    <div class="lba-actions">',
    '      <button type="button" class="lba-btn primary" style="flex:1;" id="lbaTmStartBtn" onclick="lbaToggleTimer()">Start</button>',
    '      <button type="button" class="lba-btn ghost" onclick="lbaResetTimer()">Reset</button>',
    '      <button type="button" class="lba-btn danger" id="lbaTmRemoveBtn" onclick="lbaRemoveTimer()">Remove from Bar</button>',
    '    </div>',
    '  </div>',
    '</div>',

    '<div class="lba-bg" id="lbaVaultModal" onclick="if(event.target===this) lbaClose(\'lbaVaultModal\')">',
    '  <div class="lba-box">',
    '    <div class="lba-head"><h3>Formula Vault</h3><button class="lba-btn ghost" onclick="lbaClose(\'lbaVaultModal\')">&times;</button></div>',
    '    <div class="lba-hint">Compile every formula, constant, law, and sign convention across all chapters of a subject into one printable Ink Cheat Sheet.</div>',
    '    <div id="lbaVaultList"></div>',
    '  </div>',
    '</div>',

    '<div class="lba-bg" id="lbaPdfModal" onclick="if(event.target===this) lbaClose(\'lbaPdfModal\')">',
    '  <div class="lba-box">',
    '    <div class="lba-head"><h3>Import Class Notes PDF</h3><button class="lba-btn ghost" onclick="lbaClose(\'lbaPdfModal\')">&times;</button></div>',
    '    <div class="lba-hint">Convert coaching board PDFs (up to 15 MB) straight into structured Ink notes.</div>',
    '    <input id="lbaPdfFile" type="file" accept="application/pdf,.pdf" style="display:none;" />',
    '    <button type="button" class="lba-btn" style="width:100%;margin-bottom:8px;" onclick="lbaPickPdfFile()">Choose PDF File</button>',
    '    <div id="lbaPdfPicked" class="lba-hint" style="color:#93c5fd;"></div>',
    '    <div class="lba-row2">',
    '      <div><label class="lba-lbl">Subject</label><input class="lba-inp" id="lbaPdfSubj" placeholder="e.g. Physics" /></div>',
    '      <div><label class="lba-lbl">Chapter</label><input class="lba-inp" id="lbaPdfChap" placeholder="e.g. Electrostatics" /></div>',
    '    </div>',
    '    <label class="lba-lbl">Import Mode</label>',
    '    <select class="lba-sel" id="lbaPdfMode"><option value="new">Create New Chapter</option><option value="fuse">Fuse into Open Chapter (Coaching Apps Lecture Fusion)</option></select>',
    '    <label class="lba-lbl">Note Style</label>',
    '    <select class="lba-sel" id="lbaPdfPreset"><option value="brief">High-Yield Brief</option><option value="balanced">Balanced Notes</option><option value="deep">Comprehensive</option></select>',
    '    <div class="lba-actions"><button type="button" class="lba-btn primary" style="flex:1;" id="lbaPdfGoBtn" onclick="lbaImportPdfGo()">Generate Ink Notes</button></div>',
    '  </div>',
    '</div>',

    '<div class="lba-bg" id="lbaWalkModal" onclick="if(event.target===this) lbaClose(\'lbaWalkModal\')">',
    '  <div class="lba-box">',
    '    <div class="lba-head"><h3>Walk Mode &bull; Audio Recap</h3><button class="lba-btn ghost" onclick="lbaClose(\'lbaWalkModal\')">&times;</button></div>',
    '    <div id="lbaWalkStat" class="lba-hint" style="text-align:center;padding:10px;background:#080c16;border-radius:10px;color:#cbd5e1;">Ready to read the open chapter.</div>',
    '    <div class="lba-pills">',
    '      <button type="button" class="lba-chip" data-lbws="0.85" onclick="lbaSetWalkSpd(0.85)">0.85x</button>',
    '      <button type="button" class="lba-chip active" data-lbws="1" onclick="lbaSetWalkSpd(1)">1.0x</button>',
    '      <button type="button" class="lba-chip" data-lbws="1.25" onclick="lbaSetWalkSpd(1.25)">1.25x</button>',
    '      <button type="button" class="lba-chip" data-lbws="1.5" onclick="lbaSetWalkSpd(1.5)">1.5x</button>',
    '    </div>',
    '    <div class="lba-actions">',
    '      <button type="button" class="lba-btn primary" style="flex:1;" onclick="lbaStartWalk(false)">Read Offline</button>',
    '      <button type="button" class="lba-btn" style="flex:1;" onclick="lbaStartWalk(true)">2-Min AI Recap</button>',
    '      <button type="button" class="lba-btn danger" onclick="lbaStopWalk()">Stop</button>',
    '    </div>',
    '  </div>',
    '</div>',

    '<div class="lba-bg" id="lbaRadarModal" onclick="if(event.target===this) lbaClose(\'lbaRadarModal\')">',
    '  <div class="lba-box">',
    '    <div class="lba-head"><h3>Mistake Notebook &amp; Revision Radar</h3><button class="lba-btn ghost" onclick="lbaClose(\'lbaRadarModal\')">&times;</button></div>',
    '    <div class="lba-seg">',
    '      <button type="button" id="lbaRadTabM" class="active" onclick="lbaSetRadarTab(\'mistakes\')">Mistakes</button>',
    '      <button type="button" id="lbaRadTabR" onclick="lbaSetRadarTab(\'radar\')">1-3-7-21 Radar</button>',
    '    </div>',
    '    <div id="lbaRadarBody"></div>',
    '  </div>',
    '</div>'
  ].join("\n");
  document.body.appendChild(host);

  window.lbaClose = function (id) { var e = document.getElementById(id); if (e) e.classList.remove("open"); };

  /* =====================================================================
     2. PERSISTENT PROFILE MENU & TOOLS MENU INJECTORS
     (Survives dynamic innerHTML rebuilds from ui/index.html)
     ===================================================================== */
  var _profObs = null;
  function ensureProfileMenu() {
    var pm = document.getElementById("profileMenu");
    if (!pm || pm.querySelector("#lbaOpenProfBtn")) return;
    if (_profObs) _profObs.disconnect();
    var pb = document.createElement("button");
    pb.id = "lbaOpenProfBtn"; pb.type = "button"; pb.textContent = "My Profile & Photo";
    pb.onclick = function () { pm.classList.remove("open", "show"); lbaOpenProfile(); };
    var firstBtn = pm.querySelector("button");
    if (firstBtn) pm.insertBefore(pb, firstBtn);
    else pm.appendChild(pb);
    if (_profObs) _profObs.observe(pm, { childList: true });
  }
  ensureProfileMenu();
  var _pmEl = document.getElementById("profileMenu");
  if (_pmEl && typeof MutationObserver !== "undefined") {
    _profObs = new MutationObserver(function () { ensureProfileMenu(); });
    _profObs.observe(_pmEl, { childList: true });
  }

  var _toolsBodyObs = null;
  var _toolsInjQueued = false;
  var _TOOLS_ITEMS = [
    ["AI Diagram Engine", "Beta • Any Topic", function () { lbaOpenAiDiagram(); }],
    ["Interactive Tutorial", "Guided Tour", function () { lbaStartTour(true); }],
    ["Study Timer", "Custom / Uptime", function () { lbaOpenTimerModal(); }],
    ["Import Class PDF", "Coaching Apps", function () { lbaOpenPdfModal(); }],
    ["Formula Vault", "Subject Sheet", function () { lbaOpenVaultModal(); }],
    ["Mistakes & Radar", "1-3-7-21 Review", function () { lbaOpenRadarModal(); }],
    ["Mark Revised", "Next Recap", function () { lbaMarkCurrentRevised(); }],
    ["Walk Mode", "Audio Recap", function () { lbaOpenWalkModal(); }],
    ["Sync Cloud Notes", "PC ↔ Phone", function () { lbaRunCloudSync(true); }]
  ];
  function findToolsMenus() {
    var list = [];
    function add(el) {
      if (el && list.indexOf(el) === -1) list.push(el);
    }
    document.querySelectorAll(".lb-tools-menu, #lbToolsMenu").forEach(add);
    document.querySelectorAll("button").forEach(function (btn) {
      var t = (btn.textContent || "").trim();
      if (/^Compress Chapter/i.test(t) || /^Check for Updates/i.test(t)) {
        var p = btn.parentElement;
        if (p && p.tagName === "DIV" && p.querySelectorAll("button").length >= 3) add(p);
      }
    });
    return list;
  }
  function closeToolsDropdown() {
    if (typeof window.lbToolsClose === "function") { try { window.lbToolsClose(); } catch (e) {} }
    if (typeof window.closeToolsMenu === "function") { try { window.closeToolsMenu(); } catch (e) {} }
    findToolsMenus().forEach(function (m) { m.classList.remove("open", "show"); });
  }
  function populateOneToolsMenu(tm) {
    if (!tm || tm.querySelector('[data-lba-tool="1"]')) return;
    var sep = document.createElement("div");
    sep.className = "lba-tools-sep";
    sep.setAttribute("data-lba-tool", "1");
    tm.appendChild(sep);

    var hdr = document.createElement("div");
    hdr.className = "lba-tool-hdr";
    hdr.setAttribute("data-lba-tool", "1");
    hdr.textContent = "Study Suite";
    tm.appendChild(hdr);

    _TOOLS_ITEMS.forEach(function (item) {
      var b = document.createElement("button");
      b.type = "button";
      b.className = "lb-tools-item lba-tool-item";
      b.setAttribute("data-lba-tool", "1");
      b.innerHTML = '<span>' + esc(item[0]) + '</span><small class="lba-tool-sub">' + esc(item[1]) + '</small>';
      b.onclick = function (ev) {
        ev.stopPropagation();
        closeToolsDropdown();
        item[2]();
      };
      tm.appendChild(b);
    });
  }
  function ensureToolsMenu() {
    findToolsMenus().forEach(populateOneToolsMenu);
  }
  function queueEnsureTools() {
    if (_toolsInjQueued) return;
    _toolsInjQueued = true;
    setTimeout(function () {
      _toolsInjQueued = false;
      ensureToolsMenu();
    }, 0);
  }
  function wrapToggleFn(name) {
    var fn = window[name];
    if (typeof fn !== "function" || fn.__lbaWrapped) return;
    var wrapped = function () {
      ensureToolsMenu();
      var r = fn.apply(this, arguments);
      setTimeout(ensureToolsMenu, 0);
      setTimeout(ensureToolsMenu, 40);
      return r;
    };
    wrapped.__lbaWrapped = true;
    window[name] = wrapped;
  }
  ensureToolsMenu();
  wrapToggleFn("toggleToolsMenu");
  wrapToggleFn("lbToggleMenu");
  if (typeof MutationObserver !== "undefined" && document.body) {
    _toolsBodyObs = new MutationObserver(function () { queueEnsureTools(); });
    _toolsBodyObs.observe(document.body, { childList: true, subtree: true });
  }
  document.addEventListener("click", function (ev) {
    var trg = ev.target && ev.target.closest ? ev.target.closest("#lbToolsBtn, [onclick*='toggleToolsMenu'], [onclick*='lbToggleMenu']") : null;
    if (trg) {
      setTimeout(ensureToolsMenu, 0);
      setTimeout(ensureToolsMenu, 50);
    }
  }, true);
  setTimeout(function () { ensureToolsMenu(); wrapToggleFn("toggleToolsMenu"); wrapToggleFn("lbToggleMenu"); }, 400);
  setTimeout(function () { ensureToolsMenu(); wrapToggleFn("toggleToolsMenu"); wrapToggleFn("lbToggleMenu"); }, 1400);

  /* =====================================================================
     3. UPGRADE FOOTER -> ASK CORTEX + NATIVE PHOTO PICKER + CTRL+V PASTE
     ===================================================================== */
  var askInp = document.getElementById("askInput");
  var askRow = askInp ? askInp.parentElement : null;
  if (askInp && askRow && !document.getElementById("lbaCortexImgInp")) {
    askInp.placeholder = "Ask Cortex anything (or press Ctrl+V to paste a doubt screenshot)...";
    var askBtn = askRow.querySelector("button.primary");
    if (askBtn) askBtn.textContent = "Ask Cortex";

    var chip = document.createElement("div");
    chip.id = "lbaCortexChip"; chip.className = "lba-cortex-chip";
    chip.innerHTML = '<span id="lbaCortexChipLbl">Doubt screenshot attached</span><button type="button" class="lba-btn danger" style="padding:3px 8px;font-size:11px;" onclick="lbaClearCortexImg()">Remove</button>';
    askRow.parentElement.insertBefore(chip, askRow);

    var fileInp = document.createElement("input");
    fileInp.type = "file"; fileInp.accept = "image/*"; fileInp.id = "lbaCortexImgInp"; fileInp.style.display = "none";
    askRow.appendChild(fileInp);

    var imgBtn = document.createElement("button");
    imgBtn.type = "button"; imgBtn.textContent = "Photo"; imgBtn.title = "Attach problem image (or Ctrl+V screenshot)";
    imgBtn.onclick = function () { lbaPickCortexPhoto(); };
    askRow.insertBefore(imgBtn, askInp);

    fileInp.addEventListener("change", function (e) { lbaLoadCortexImg(e.target.files[0]); });
    askInp.addEventListener("paste", function (ev) {
      var items = (ev.clipboardData && ev.clipboardData.items) || [];
      for (var i = 0; i < items.length; i++) {
        if (items[i].type && items[i].type.indexOf("image/") === 0) {
          ev.preventDefault();
          lbaLoadCortexImg(items[i].getAsFile());
          break;
        }
      }
    });
  }

  /* =====================================================================
     4. PROFILE & PFP LOGIC (NATIVE WINDOWS PICKER PRIMARY)
     ===================================================================== */
  var _curProfile = { name: "Student", goal: "", email: "", phone: "", avatar: "" };
  function applyProfileBadge(p) {
    _curProfile = Object.assign(_curProfile, p || {});
    var init = ((_curProfile.name || "S").trim()[0] || "S").toUpperCase();
    var topAv = document.getElementById("profAvatar");
    var profAv = document.getElementById("lbaPfpPreview");
    if (_curProfile.avatar) {
      if (topAv) topAv.innerHTML = '<img src="' + _curProfile.avatar + '" alt="Profile" />';
      if (profAv) profAv.innerHTML = '<img src="' + _curProfile.avatar + '" alt="Profile" />';
      var rb = document.getElementById("lbaRemovePfpBtn"); if (rb) rb.style.display = "inline-flex";
    } else {
      if (topAv) topAv.textContent = init;
      if (profAv) profAv.textContent = init;
      var rb2 = document.getElementById("lbaRemovePfpBtn"); if (rb2) rb2.style.display = "none";
    }
    var pn = document.getElementById("profName"); if (pn && _curProfile.name) pn.textContent = _curProfile.name;
    var pmn = document.getElementById("pmName"); if (pmn && _curProfile.name) pmn.textContent = _curProfile.name;
    var pme = document.getElementById("pmEmail"); if (pme && _curProfile.email) pme.textContent = _curProfile.email;
  }

  function saveProfileAvatarFromDataUrl(dataUrl) {
    var img = new Image();
    img.onload = async function () {
      var s = Math.min(img.width, img.height);
      var sx = Math.floor((img.width - s) / 2), sy = Math.floor((img.height - s) / 2);
      var c = document.createElement("canvas"); c.width = 256; c.height = 256;
      c.getContext("2d").drawImage(img, sx, sy, s, s, 0, 0, 256, 256);
      var cropped = c.toDataURL("image/jpeg", 0.84);
      var res = await postApi("/api/addons/profile/save", { avatar: cropped });
      if (res && res.ok) { applyProfileBadge(res.profile); toast("Profile photo updated!", "ok"); }
      else toast("Could not save profile photo.", "warn");
    };
    img.onerror = function () { toast("Invalid image file.", "warn"); };
    img.src = dataUrl;
  }

  window.lbaPickProfilePhoto = async function () {
    var res = await pickNativeFile("image");
    if (res && res.ok && res.data_url) { saveProfileAvatarFromDataUrl(res.data_url); return; }
    if (res && res.cancelled) return;
    if (res && res.busy) { toast(res.message, "warn"); return; }
    if (res && res.message && !res.fallback) { toast(res.message, "warn"); return; }
    var fi = document.getElementById("lbaPfpFile"); if (fi) fi.click();
  };

  window.lbaOpenProfile = async function () {
    document.getElementById("lbaProfModal").classList.add("open");
    try {
      var res = await postApi("/api/addons/profile/get", {});
      if (res && res.profile) {
        applyProfileBadge(res.profile);
        document.getElementById("lbaProfHeadName").textContent = res.profile.name || "Student";
        document.getElementById("lbaProfHeadSub").textContent = res.profile.goal || res.profile.email || "LectureBrain Workspace";
        document.getElementById("lbaProfName").value = res.profile.name || "";
        document.getElementById("lbaProfGoal").value = res.profile.goal || "";
        document.getElementById("lbaProfEmail").value = res.profile.email || "";
        document.getElementById("lbaProfPhone").value = res.profile.phone || "";
      }
      if (res && res.stats) {
        document.getElementById("lbaStChaps").textContent = res.stats.chapters || 0;
        document.getElementById("lbaStPin").textContent = res.stats.pinned || 0;
        document.getElementById("lbaStDue").textContent = res.stats.due || 0;
        document.getElementById("lbaStMis").textContent = res.stats.mistakes || 0;
      }
    } catch (e) {}
  };

  window.lbaSaveProfile = async function () {
    var payload = {
      name: document.getElementById("lbaProfName").value.trim() || "Student",
      goal: document.getElementById("lbaProfGoal").value.trim(),
      email: document.getElementById("lbaProfEmail").value.trim(),
      phone: document.getElementById("lbaProfPhone").value.trim()
    };
    var res = await postApi("/api/addons/profile/save", payload);
    if (res && res.ok) {
      applyProfileBadge(res.profile);
      document.getElementById("lbaProfHeadName").textContent = payload.name;
      document.getElementById("lbaProfHeadSub").textContent = payload.goal || payload.email || "LectureBrain Workspace";
      lbaClose("lbaProfModal");
      var pm = document.getElementById("profileMenu");
      if (pm) pm.classList.remove("open", "show");
      toast("Profile saved!", "ok");
    }
  };

  document.getElementById("lbaPfpFile").addEventListener("change", function (e) {
    var f = e.target.files[0]; if (!f) return;
    var r = new FileReader();
    r.onload = function (ev) { saveProfileAvatarFromDataUrl(ev.target.result); };
    r.readAsDataURL(f);
  });

  window.lbaRemovePfp = async function () {
    var res = await postApi("/api/addons/profile/save", { avatar: "" });
    if (res && res.ok) { applyProfileBadge(res.profile); toast("Profile photo removed.", "ok"); }
  };

  /* =====================================================================
     5. ASK CORTEX (STANDALONE ENGINE + NATIVE PHOTO PICKER + CTRL+V PASTE)
     ===================================================================== */
  var _cxImgB64 = "", _cxImgName = "", _lastCxQ = "", _lastCxA = "";
  function processCortexDataUrl(dataUrl, name) {
    var img = new Image();
    img.onload = function () {
      var max = 1280, w = img.width, h = img.height;
      if (w > max || h > max) {
        if (w >= h) { h = Math.round(h * max / w); w = max; }
        else { w = Math.round(w * max / h); h = max; }
      }
      var c = document.createElement("canvas"); c.width = w; c.height = h; c.getContext("2d").drawImage(img, 0, 0, w, h);
      _cxImgB64 = c.toDataURL("image/jpeg", 0.84).split(",")[1] || "";
      _cxImgName = name || "doubt_photo.jpg";
      document.getElementById("lbaCortexChipLbl").textContent = "Attached: " + _cxImgName;
      document.getElementById("lbaCortexChip").classList.add("show");
      toast("Image attached — press Enter to ask Cortex!", "ok");
    };
    img.onerror = function () { toast("Invalid image file.", "warn"); };
    img.src = dataUrl;
  }
  function lbaLoadCortexImg(file) {
    if (!file) return;
    var r = new FileReader();
    r.onload = function (ev) { processCortexDataUrl(ev.target.result, file.name || "pasted_screenshot.jpg"); };
    r.readAsDataURL(file);
  }
  window.lbaPickCortexPhoto = async function () {
    var res = await pickNativeFile("image");
    if (res && res.ok && res.data_url) { processCortexDataUrl(res.data_url, res.name || "doubt.jpg"); return; }
    if (res && res.cancelled) return;
    if (res && res.busy) { toast(res.message, "warn"); return; }
    if (res && res.message && !res.fallback) { toast(res.message, "warn"); return; }
    var fi = document.getElementById("lbaCortexImgInp"); if (fi) fi.click();
  };
  window.lbaClearCortexImg = function () {
    _cxImgB64 = ""; _cxImgName = "";
    var fi = document.getElementById("lbaCortexImgInp"); if (fi) fi.value = "";
    var ch = document.getElementById("lbaCortexChip"); if (ch) ch.classList.remove("show");
  };
  window.lbaSaveLastCortex = async function () {
    if (!_lastCxA) return;
    var res = await postApi("/api/addons/save-to-chapter", { session_id: activeSid(), question: _lastCxQ, answer: _lastCxA });
    if (res && res.ok) {
      toast("Saved solved doubt to chapter!", "ok");
      if (typeof window.openPastSession === "function" && res.session_id) window.openPastSession(res.session_id);
    } else {
      toast((res && res.message) || "Open a chapter first.", "warn");
    }
  };
  window.askBrain = async function () {
    var inp = document.getElementById("askInput");
    var q = inp ? inp.value.trim() : "";
    if (!q && !_cxImgB64) return;
    var box = document.getElementById("askAnswer");
    box.style.display = "block";
    box.innerHTML = "<em>Cortex is thinking...</em>";
    var sendImg = _cxImgB64;
    var dispQ = q || "Solve this problem step-by-step";
    if (inp) inp.value = "";
    lbaClearCortexImg();
    try {
      var res = await postApi("/api/addons/cortex", { question: dispQ, image_base64: sendImg, image_mime: "image/jpeg", session_id: activeSid() });
      var ans = (res && res.answer) || "No answer.";
      _lastCxQ = dispQ; _lastCxA = ans;
      if (typeof window.renderMd === "function") await window.renderMd(box, ans, false);
      else box.textContent = ans;
      var bar = document.createElement("div");
      bar.className = "lba-save-bar";
      bar.innerHTML = '<button type="button" class="lba-btn ghost" style="padding:4px 9px;font-size:11.5px;" onclick="document.getElementById(\'askAnswer\').style.display=\'none\'">Hide</button>'
        + '<button type="button" class="lba-btn primary" style="padding:4px 10px;font-size:11.5px;" onclick="lbaSaveLastCortex()">+ Save to Chapter</button>';
      box.appendChild(bar);
    } catch (e) {
      box.textContent = "Cortex couldn't answer right now.";
    }
  };

  /* =====================================================================
     6. CUSTOM + READING UPTIME STUDY TIMER (WITH REMOVE FROM BAR)
     ===================================================================== */
  var _tm = { mode: "countdown", customMin: 25, sec: 1500, running: false, hidden: false, tid: null };
  function fmtClock(s) {
    var t = Math.max(0, Math.floor(s || 0));
    var h = Math.floor(t / 3600), m = Math.floor((t % 3600) / 60), r = t % 60;
    return h > 0 ? (h + ":" + String(m).padStart(2, "0") + ":" + String(r).padStart(2, "0")) : (String(m).padStart(2, "0") + ":" + String(r).padStart(2, "0"));
  }
  function paintTimer() {
    var clk = fmtClock(_tm.sec);
    var ro = document.getElementById("lbaTmReadout"); if (ro) ro.textContent = clk;
    var sb = document.getElementById("lbaTmStartBtn"); if (sb) sb.textContent = _tm.running ? "Pause" : "Start";
    var pill = document.getElementById("lbTimerPill");
    if (pill) pill.style.display = _tm.hidden ? "none" : "inline-flex";
    var mb = document.getElementById("lbTimerModeBtn"); if (mb) mb.textContent = _tm.mode === "uptime" ? "UP" : (_tm.customMin + "m");
    var vb = document.getElementById("lbTimerValBtn"); if (vb) vb.textContent = clk;
    document.getElementById("lbaTmDown").classList.toggle("active", _tm.mode === "countdown");
    document.getElementById("lbaTmUp").classList.toggle("active", _tm.mode === "uptime");
    document.getElementById("lbaTmDownBox").style.display = _tm.mode === "countdown" ? "block" : "none";
    document.getElementById("lbaTmUpBox").style.display = _tm.mode === "uptime" ? "block" : "none";
    document.querySelectorAll("[data-lbtm]").forEach(function (c) { c.classList.toggle("active", parseInt(c.dataset.lbtm, 10) === _tm.customMin); });
  }
  window.lbaOpenTimerModal = function () { _tm.hidden = false; paintTimer(); document.getElementById("lbaTimerModal").classList.add("open"); };
  window.lbaSetTimerMode = function (m) {
    clearInterval(_tm.tid); _tm.running = false; _tm.mode = m === "uptime" ? "uptime" : "countdown";
    _tm.sec = _tm.mode === "uptime" ? 0 : (_tm.customMin * 60); paintTimer();
  };
  window.lbaSetTimerPreset = function (mins) {
    clearInterval(_tm.tid); _tm.running = false; _tm.mode = "countdown";
    _tm.customMin = Math.max(1, Math.min(300, parseInt(mins, 10) || 25)); _tm.sec = _tm.customMin * 60; paintTimer();
  };
  window.lbaApplyCustomTimer = function () {
    var v = parseInt(document.getElementById("lbaTmCustom").value, 10);
    if (!v || v < 1 || v > 300) { toast("Enter 1 to 300 minutes.", "warn"); return; }
    lbaSetTimerPreset(v); toast("Timer set to " + v + " min", "ok");
  };
  window.lbaToggleTimer = function () {
    if (_tm.running) { clearInterval(_tm.tid); _tm.running = false; paintTimer(); return; }
    if (_tm.mode === "countdown" && _tm.sec <= 0) _tm.sec = _tm.customMin * 60;
    _tm.running = true; _tm.hidden = false; paintTimer();
    _tm.tid = setInterval(function () {
      if (_tm.mode === "uptime") _tm.sec++;
      else { _tm.sec--; if (_tm.sec <= 0) { clearInterval(_tm.tid); _tm.running = false; _tm.sec = 0; toast("Study timer finished!", "ok"); } }
      paintTimer();
    }, 1000);
    lbaClose("lbaTimerModal");
  };
  window.lbaResetTimer = function () { clearInterval(_tm.tid); _tm.running = false; _tm.sec = _tm.mode === "uptime" ? 0 : (_tm.customMin * 60); paintTimer(); };
  window.lbaRemoveTimer = function () { clearInterval(_tm.tid); _tm.running = false; _tm.hidden = true; paintTimer(); lbaClose("lbaTimerModal"); toast("Timer hidden (re-enable via Tools -> Study Timer)", "ok"); };
  window.cycleFocusTimerMode = window.lbaOpenTimerModal;
  window.toggleFocusTimer = window.lbaToggleTimer;
  window.resetFocusTimer = window.lbaResetTimer;

  /* =====================================================================
     7. PC <-> PHONE CLOUD SYNC (lb_cloud_notes)
     ===================================================================== */
  window.lbaRunCloudSync = async function (manual) {
    if (manual) toast("Syncing PC & Phone notes...", "ok");
    try {
      var res = await postApi("/api/addons/cloud-sync", {});
      var pmSync = document.getElementById("pmSync");
      if (res && res.ok) {
        if (pmSync) pmSync.textContent = res.status || "Synced";
        if (manual) toast(res.status || "Cloud sync complete!", "ok");
        if (res.pulled > 0 && typeof window.loadLibrary === "function") window.loadLibrary();
      } else if (manual && res && res.status) {
        toast(res.status, "warn");
      }
    } catch (e) {}
  };
  var origSyncNow = window.syncNow;
  window.syncNow = async function () {
    if (typeof origSyncNow === "function") try { await origSyncNow(); } catch (e) {}
    await lbaRunCloudSync(true);
  };

  /* =====================================================================
     8. FORMULA VAULT, IMPORT CLASS PDF (NATIVE PICKER), WALK MODE & RADAR
     ===================================================================== */
  window.lbaOpenVaultModal = async function () {
    document.getElementById("lbaVaultModal").classList.add("open");
    var box = document.getElementById("lbaVaultList");
    box.innerHTML = '<div class="lba-hint">Loading subjects...</div>';
    var res = await postApi("/api/addons/formula-vault/list", {});
    var arr = (res && res.subjects) || [];
    if (!arr.length) { box.innerHTML = '<div class="lba-hint">Record or import at least one chapter first.</div>'; return; }
    box.innerHTML = arr.map(function (it) {
      return '<div class="lba-item"><div><b>' + esc(it.subject) + '</b><div class="lba-hint" style="margin:2px 0 0;">' + it.count + ' chapter(s)</div></div>'
        + '<button type="button" class="lba-btn primary" data-vs="' + esc(it.subject) + '">Build Sheet</button></div>';
    }).join("");
    box.querySelectorAll("[data-vs]").forEach(function (b) {
      b.onclick = async function () {
        b.disabled = true; b.textContent = "Building...";
        var r2 = await postApi("/api/addons/formula-vault/build", { subject: b.dataset.vs });
        b.disabled = false; b.textContent = "Build Sheet";
        if (r2 && r2.ok) {
          lbaClose("lbaVaultModal");
          if (typeof window.loadLibrary === "function") window.loadLibrary();
          if (typeof window.openPastSession === "function") window.openPastSession(r2.session_id);
          toast("Formula Vault ready!", "ok");
          lbaRunCloudSync(false);
        } else toast((r2 && r2.message) || "Could not build Formula Vault.", "warn");
      };
    });
  };

  var _pdfB64 = "", _pdfToken = "";
  window.lbaOpenPdfModal = function () {
    _pdfB64 = ""; _pdfToken = "";
    document.getElementById("lbaPdfPicked").textContent = "";
    document.getElementById("lbaPdfModal").classList.add("open");
  };
  window.lbaPickPdfFile = async function () {
    var res = await pickNativeFile("pdf");
    if (res && res.ok && res.pdf_token) {
      _pdfToken = res.pdf_token; _pdfB64 = "";
      document.getElementById("lbaPdfPicked").textContent = "Selected: " + res.name + " (" + res.size_mb + " MB)";
      if (!document.getElementById("lbaPdfChap").value.trim()) {
        document.getElementById("lbaPdfChap").value = String(res.name || "").replace(/\.pdf$/i, "").replace(/[_-]+/g, " ").trim();
      }
      return;
    }
    if (res && res.cancelled) return;
    if (res && res.busy) { toast(res.message, "warn"); return; }
    if (res && res.message && !res.fallback) { toast(res.message, "warn"); return; }
    var fi = document.getElementById("lbaPdfFile"); if (fi) fi.click();
  };
  document.getElementById("lbaPdfFile").addEventListener("change", function (e) {
    var f = e.target.files[0]; if (!f) return;
    if (f.size > 15 * 1024 * 1024) { toast("Keep PDF under 15 MB.", "warn"); return; }
    var r = new FileReader();
    r.onload = function (ev) {
      _pdfB64 = String(ev.target.result || "").split(",")[1] || ""; _pdfToken = "";
      document.getElementById("lbaPdfPicked").textContent = "Selected: " + f.name + " (" + (f.size / (1024 * 1024)).toFixed(1) + " MB)";
      if (!document.getElementById("lbaPdfChap").value.trim()) {
        document.getElementById("lbaPdfChap").value = f.name.replace(/\.pdf$/i, "").replace(/[_-]+/g, " ").trim();
      }
    };
    r.readAsDataURL(f);
  });
  window.lbaImportPdfGo = async function () {
    if (!_pdfToken && !_pdfB64) { toast("Choose a PDF file first.", "warn"); return; }
    var btn = document.getElementById("lbaPdfGoBtn");
    btn.disabled = true; btn.textContent = "Converting PDF to Ink Notes...";
    try {
      var payload = {
        subject: document.getElementById("lbaPdfSubj").value.trim() || "Study",
        chapter: document.getElementById("lbaPdfChap").value.trim() || "Class Notes",
        preset: document.getElementById("lbaPdfPreset").value
      };
      if (_pdfToken) payload.pdf_token = _pdfToken;
      else payload.pdf_base64 = _pdfB64;
      var pModeEl = document.getElementById("lbaPdfMode");
      if (pModeEl && pModeEl.value === "fuse") payload.fuse_session_id = activeSid();
      var res = await postApi("/api/addons/import-pdf", payload);
      if (res && res.ok) {
        _pdfToken = ""; _pdfB64 = "";
        lbaClose("lbaPdfModal");
        if (typeof window.loadLibrary === "function") window.loadLibrary();
        if (typeof window.openPastSession === "function") window.openPastSession(res.session_id);
        toast("PDF converted to Ink notes!", "ok");
        lbaRunCloudSync(false);
      } else toast((res && res.message) || "PDF import failed.", "warn");
    } finally { btn.disabled = false; btn.textContent = "Generate Ink Notes"; }
  };

  var _walkSpd = 1;
  window.lbaOpenWalkModal = function () { document.getElementById("lbaWalkModal").classList.add("open"); };
  window.lbaSetWalkSpd = function (s) {
    _walkSpd = s;
    document.querySelectorAll("[data-lbws]").forEach(function (b) { b.classList.toggle("active", parseFloat(b.dataset.lbws) === s); });
  };
  window.lbaStopWalk = function () {
    if (window.speechSynthesis) try { window.speechSynthesis.cancel(); } catch (e) {}
    document.getElementById("lbaWalkStat").textContent = "Audio stopped.";
  };
  window.lbaStartWalk = async function (useAi) {
    var st = document.getElementById("lbaWalkStat");
    var txt = "";
    if (useAi) {
      st.textContent = "Creating 2-minute spoken recap...";
      var res = await postApi("/api/addons/recap", { session_id: activeSid() });
      if (res && res.ok && res.script) txt = res.script;
      else st.textContent = (res && res.message) || "Falling back to offline text...";
    }
    if (!txt) {
      var nc = document.getElementById("notesContainer");
      txt = nc ? (nc.innerText || nc.textContent || "").trim() : "";
    }
    if (!txt) { st.textContent = "Open a chapter first."; return; }
    if (!window.speechSynthesis) { st.textContent = "Speech engine unavailable."; return; }
    window.speechSynthesis.cancel();
    var u = new SpeechSynthesisUtterance(txt.slice(0, 12000));
    u.rate = _walkSpd;
    var voices = window.speechSynthesis.getVoices() || [];
    var vIn = voices.find(function (v) { return /en-IN/i.test(v.lang); }) || voices.find(function (v) { return /en/i.test(v.lang); });
    if (vIn) u.voice = vIn;
    window.speechSynthesis.speak(u);
    st.textContent = "Playing audio recap at " + _walkSpd + "x...";
  };

  var _radTab = "mistakes", _radCache = { chapters: [], mistakes: [] };
  window.lbaOpenRadarModal = async function () {
    document.getElementById("lbaRadarModal").classList.add("open");
    await lbaRefreshRadar();
  };
  window.lbaSetRadarTab = function (t) {
    _radTab = t;
    document.getElementById("lbaRadTabM").classList.toggle("active", t === "mistakes");
    document.getElementById("lbaRadTabR").classList.toggle("active", t === "radar");
    renderRadarBody();
  };
  async function lbaRefreshRadar() {
    var res = await postApi("/api/addons/radar/list", {});
    if (res && res.ok) _radCache = res;
    renderRadarBody();
  }
  function renderRadarBody() {
    var box = document.getElementById("lbaRadarBody");
    if (_radTab === "radar") {
      var chs = _radCache.chapters || [];
      if (!chs.length) { box.innerHTML = '<div class="lba-hint">No saved chapters yet.</div>'; return; }
      box.innerHTML = chs.map(function (c) {
        return '<div class="lba-item"><div><b>' + esc(c.chapter) + (c.due ? '<span class="lba-due">Revise</span>' : '') + '</b><div class="lba-hint" style="margin:2px 0 0;">' + esc(c.subject) + ' &bull; Stage ' + (c.review_stage || 0) + '/4</div></div>'
          + '<div style="display:flex;gap:6px;"><button type="button" class="lba-btn ghost" data-ropen="' + esc(c.id) + '">Open</button><button type="button" class="lba-btn ok" data-rrev="' + esc(c.id) + '">Revised</button></div></div>';
      }).join("");
      box.querySelectorAll("[data-ropen]").forEach(function (b) { b.onclick = function () { lbaClose("lbaRadarModal"); if (window.openPastSession) window.openPastSession(b.dataset.ropen); }; });
      box.querySelectorAll("[data-rrev]").forEach(function (b) { b.onclick = async function () { var r = await postApi("/api/addons/radar/mark-revised", { session_id: b.dataset.rrev }); if (r && r.ok) { toast("Next recap in " + r.days + " day(s)!", "ok"); lbaRefreshRadar(); lbaRunCloudSync(false); } }; });
      return;
    }
    var ms = _radCache.mistakes || [];
    if (!ms.length) { box.innerHTML = '<div class="lba-hint" style="text-align:center;padding:18px;">Zero mistakes saved right now! Missed quiz questions appear here automatically.</div>'; return; }
    box.innerHTML = '<div class="lba-actions" style="margin:0 0 10px;"><button type="button" class="lba-btn primary" style="flex:1;" onclick="lbaRetestMistakes()">Retest Weak Spots</button><button type="button" class="lba-btn ghost" onclick="lbaClearMistakes()">Clear All</button></div>'
      + ms.map(function (m) {
        var ansTxt = (m.opts && m.opts[m.ans]) ? m.opts[m.ans] : "";
        return '<div class="lba-item" style="flex-direction:column;align-items:stretch;"><div style="font-size:11px;color:#94a3b8;">' + esc(m.subject) + ' &bull; ' + esc(m.chapter) + '</div>'
          + '<div style="font-weight:700;color:#fff;margin:3px 0;">' + esc(m.q) + '</div>'
          + (ansTxt ? '<div style="font-size:12px;color:#6ee7b7;">Correct: ' + esc(ansTxt) + '</div>' : '')
          + '<div style="margin-top:6px;"><button type="button" class="lba-btn ghost" style="padding:4px 9px;font-size:11px;" data-mdel="' + esc(m.id) + '">Mark Mastered</button></div></div>';
      }).join("");
    box.querySelectorAll("[data-mdel]").forEach(function (b) {
      b.onclick = async function () { await postApi("/api/addons/mistakes/save", { action: "remove", id: b.dataset.mdel }); lbaRefreshRadar(); toast("Mastered!", "ok"); };
    });
  }
  window.lbaRetestMistakes = function () {
    var ms = (_radCache.mistakes || []).slice(0, 8), box = document.getElementById("lbaRadarBody");
    box.innerHTML = ms.map(function (it, qi) {
      return '<div class="lba-item" style="flex-direction:column;align-items:stretch;" data-mid="' + esc(it.id) + '"><b>' + (qi + 1) + '. ' + esc(it.q) + '</b>'
        + (it.opts || []).map(function (o, oi) { return '<button type="button" class="lba-qopt" data-oi="' + oi + '" data-ans="' + it.ans + '">' + esc(o) + '</button>'; }).join("") + '</div>';
    }).join("");
    box.querySelectorAll(".lba-qopt").forEach(function (b) {
      b.onclick = async function () {
        var p = b.parentNode; if (p.dataset.done) return; p.dataset.done = "1";
        var ans = parseInt(b.dataset.ans, 10), oi = parseInt(b.dataset.oi, 10);
        p.querySelectorAll(".lba-qopt").forEach(function (opt, idx) { if (idx === ans) opt.classList.add("right"); else if (idx === oi) opt.classList.add("wrong"); });
        if (oi === ans) { await postApi("/api/addons/mistakes/save", { action: "remove", id: p.dataset.mid }); toast("Mastered & cleared!", "ok"); }
      };
    });
  };
  window.lbaClearMistakes = async function () { await postApi("/api/addons/mistakes/save", { action: "clear" }); lbaRefreshRadar(); toast("Mistakes cleared.", "ok"); };
  window.lbaMarkCurrentRevised = async function () {
    var r = await postApi("/api/addons/radar/mark-revised", { session_id: activeSid() });
    if (r && r.ok) { toast("Marked revised! Next recap in " + r.days + " day(s).", "ok"); lbaRunCloudSync(false); }
    else toast((r && r.message) || "Open a chapter first.", "warn");
  };

  var quizBody = document.getElementById("quizBody");
  if (quizBody) {
    quizBody.addEventListener("click", function () {
      setTimeout(function () {
        var wrongEl = quizBody.querySelector(".wrong, .quiz-opt.wrong");
        var rightEl = quizBody.querySelector(".right, .correct, .quiz-opt.right");
        var qEl = quizBody.querySelector("h4, h3, .quiz-q, .q-text, p");
        if (wrongEl && qEl) {
          var opts = Array.prototype.map.call(quizBody.querySelectorAll("button"), function (b) { return (b.innerText || "").trim(); }).filter(function (t) { return t && !/next|close|finish|retry/i.test(t); });
          var ansIdx = rightEl ? Math.max(0, opts.indexOf((rightEl.innerText || "").trim())) : 0;
          postApi("/api/addons/mistakes/save", {
            action: "add",
            subject: (document.getElementById("subject") && document.getElementById("subject").value) || "Study",
            chapter: (document.getElementById("chapter") && document.getElementById("chapter").value) || activeSid() || "Chapter",
            q: (qEl.innerText || "").trim(), opts: opts.slice(0, 4), ans: ansIdx, exp: ""
          });
        }
      }, 220);
    });
  }

  setTimeout(async function () {
    try {
      var pr = await postApi("/api/addons/profile/get", {});
      if (pr && pr.profile) applyProfileBadge(pr.profile);
      if (pr && pr.logged_in) lbaRunCloudSync(false);
    } catch (e) {}
  }, 1200);

  /* =====================================================================
     9. UNIVERSAL SMART HYBRID DIAGRAM ENGINE + CUSTOM IMAGE DROP
     ===================================================================== */
  var oldDiagModal = document.getElementById("lbaAiDiagModal");
  if (oldDiagModal && oldDiagModal.parentNode) oldDiagModal.parentNode.removeChild(oldDiagModal);
  var diagWrap = document.createElement("div");
  diagWrap.innerHTML = [
    '<div class="lba-bg" id="lbaAiDiagModal" onclick="if(event.target===this) lbaClose(\'lbaAiDiagModal\')">',
    '  <div class="lba-box" style="width:min(820px,96vw);">',
    '    <div class="lba-head"><h3>Diagram Studio (Atlas + AI Vector)</h3><button type="button" class="lba-btn ghost" onclick="lbaClose(\'lbaAiDiagModal\')">&times;</button></div>',
    '    <div class="lba-seg">',
    '      <button type="button" id="lbaDgTabAi" class="active" onclick="lbaSetDiagTab(\'ai\')">Smart Diagram Engine</button>',
    '      <button type="button" id="lbaDgTabImg" onclick="lbaSetDiagTab(\'img\')">Upload My Image</button>',
    '    </div>',
    '    <div id="lbaDgPaneAi">',
    '      <div class="lba-hint">Type just a short topic name (e.g. <b>Human Heart</b>, <b>Nephron</b>, <b>Carnot Cycle</b>, <b>Block on incline</b>, <b>Supply Demand</b>). Bio/Anatomy automatically pulls verified labelled textbook figures; Physics/Maths/Econ/CS compiles detailed colour-coded vectors.</div>',
    '      <div class="lba-inp-wrap">',
    '        <input class="lba-inp" id="lbaDgPrompt" placeholder="e.g. Deep Neural Network, Transformer Architecture, Krebs Cycle, Human Heart, Block on incline..." oninput="lbaToggleDgClear()" onkeydown="if(event.key===\'Enter\') lbaGenerateAiDiag(false, \'auto\')" />',
    '        <button type="button" class="lba-inp-clear" id="lbaDgClearBtn" title="Clear prompt" onclick="lbaClearDgPrompt()">&times;</button>',
    '      </div>',
    '      <div class="lba-row2" style="margin-top:8px;">',
    '        <div><label class="lba-lbl" style="margin-top:0;">Mode</label><select class="lba-sel" id="lbaDgEngine"><option value="auto">Auto (Smart Router — Recommended)</option><option value="neural_net">Neural Network / Deep Learning Architect</option><option value="pipeline">ML / Transformer / CNN / System Pipeline</option><option value="cycle">Circular Cycle (Krebs, Calvin, Nitrogen)</option><option value="atlas">Verified Textbook Atlas (Bio / Anatomy)</option><option value="vector">Precision Scientific Vector (Physics / Graphs)</option></select></div>',
    '        <div><label class="lba-lbl" style="margin-top:0;">Detail Priority</label><select class="lba-sel" id="lbaDgDetail"><option value="detailed">Detailed (Neatly Labelled &amp; Coloured)</option><option value="minimal">Minimal / Simple</option></select></div>',
    '      </div>',
    '      <div class="lba-actions" style="margin-top:9px;">',
    '        <button type="button" class="lba-btn primary" style="flex:1;" id="lbaDgGenBtn" onclick="lbaGenerateAiDiag(false)">Generate Diagram</button>',
    '        <button type="button" class="lba-btn" id="lbaDgAutoBtn" onclick="lbaGenerateAiDiag(true)">Auto-Detect from Chapter</button>',
    '        <button type="button" class="lba-btn" id="lbaDgQuickImgBtn" onclick="lbaQuickUploadOwnImg()">+ Upload Own Image</button>',
    '      </div>',
    '      <div class="lba-dg-meta" id="lbaDgMeta">',
    '        <div style="display:flex;align-items:center;gap:8px;flex-wrap:wrap;"><span class="lba-dg-badge" id="lbaDgBadge">Atlas</span><span id="lbaDgReason"></span></div>',
    '        <button type="button" class="lba-btn ghost" style="padding:3px 9px;font-size:11px;" id="lbaDgSwitchBtn" onclick="lbaSwitchDiagEngine()">Try Other Engine</button>',
    '      </div>',
    '      <div class="lba-diag-preview" id="lbaDgPreview"><span class="lba-hint">Your diagram preview will appear here.</span></div>',
    '      <div class="lba-actions">',
    '        <button type="button" class="lba-btn" id="lbaDgZoomBtn" disabled onclick="lbaZoomCurrentDiag()">Full-Screen Preview</button><button type="button" class="lba-btn ok" style="flex:1;" id="lbaDgInsertBtn" disabled onclick="lbaInsertGeneratedDiag()">+ Insert into Open Chapter</button>',
    '      </div>',
    '    </div>',
    '    <div id="lbaDgPaneImg" style="display:none;">',
    '      <div class="lba-hint">Pick any diagram, textbook figure, or screenshot from your laptop to insert directly into your open chapter &amp; A4 PDF.</div>',
    '      <input class="lba-inp" id="lbaDgImgTitle" placeholder="Caption / Diagram title (optional)" style="margin-bottom:8px;" />',
    '      <button type="button" class="lba-btn primary" style="width:100%;" onclick="lbaPickCustomDiagramImg()">Choose Image from Laptop</button>',
    '      <div class="lba-diag-preview" id="lbaDgImgPreview"><span class="lba-hint">No image selected yet.</span></div>',
    '      <div class="lba-actions">',
    '        <button type="button" class="lba-btn ok" style="flex:1;" id="lbaDgImgInsertBtn" disabled onclick="lbaInsertCustomImg()">+ Insert Image into Chapter</button>',
    '      </div>',
    '    </div>',
    '  </div>',
    '</div>'
  ].join("\n");
  document.body.appendChild(diagWrap);

  var origDiagBtn = document.getElementById("diagBtn");
  var dupDiagBtn = document.getElementById("lbaAiDiagBtn");
  if (dupDiagBtn && dupDiagBtn.parentNode) dupDiagBtn.parentNode.removeChild(dupDiagBtn);
  if (origDiagBtn) {
    origDiagBtn.removeAttribute("onclick");
    origDiagBtn.textContent = "Diagram / Image";
    origDiagBtn.title = "Smart Diagram Studio (AI Vector + Textbook Atlas) & Upload Custom Image";
    origDiagBtn.onclick = function (ev) {
      if (ev) { ev.preventDefault(); ev.stopPropagation(); }
      lbaOpenAiDiagram();
    };
  }
  window.openDiagramModal = function () { lbaOpenAiDiagram(); };
  window.openDiagrams = function () { lbaOpenAiDiagram(); };

  var _genSvg = "", _genImgUrl = "", _genDataUrl = "", _genTitle = "", _lastEng = "vector", _lastTopic = "", _custImgUrl = "", _custImgName = "";
  window.lbaOpenAiDiagram = function () { document.getElementById("lbaAiDiagModal").classList.add("open"); };
  window.lbaToggleDgClear = function () {
    var inp = document.getElementById("lbaDgPrompt"), btn = document.getElementById("lbaDgClearBtn");
    if (inp && btn) btn.classList.toggle("show", inp.value.length > 0);
  };
  window.lbaClearDgPrompt = function () {
    var inp = document.getElementById("lbaDgPrompt");
    if (inp) { inp.value = ""; inp.focus(); }
    lbaToggleDgClear();
  };
  window.lbaSetDiagTab = function (t) {
    document.getElementById("lbaDgTabAi").classList.toggle("active", t === "ai");
    document.getElementById("lbaDgTabImg").classList.toggle("active", t === "img");
    document.getElementById("lbaDgPaneAi").style.display = t === "ai" ? "block" : "none";
    document.getElementById("lbaDgPaneImg").style.display = t === "img" ? "block" : "none";
  };
  window.lbaSwitchDiagEngine = function () {
    var other = _lastEng === "atlas" ? "vector" : "atlas";
    var sel = document.getElementById("lbaDgEngine");
    if (sel) sel.value = other;
    var inp = document.getElementById("lbaDgPrompt");
    if (inp && !inp.value.trim() && _lastTopic) { inp.value = _lastTopic; lbaToggleDgClear(); }
    lbaGenerateAiDiag(false, other);
  };
  window.lbaGenerateAiDiag = async function (autoChap, overrideEngine) {
    var pInp = document.getElementById("lbaDgPrompt");
    var q = pInp ? pInp.value.trim() : "";
    if (!q && !autoChap) { toast("Type a short diagram name or click Auto-Detect from Chapter.", "warn"); return; }
    var eng = overrideEngine || (document.getElementById("lbaDgEngine") ? document.getElementById("lbaDgEngine").value : "auto");
    var det = document.getElementById("lbaDgDetail") ? document.getElementById("lbaDgDetail").value : "detailed";
    var btn = document.getElementById("lbaDgGenBtn"), ab = document.getElementById("lbaDgAutoBtn"), prev = document.getElementById("lbaDgPreview"), ins = document.getElementById("lbaDgInsertBtn"), meta = document.getElementById("lbaDgMeta");
    btn.disabled = true; ab.disabled = true; ins.disabled = true; var zb0 = document.getElementById("lbaDgZoomBtn"); if (zb0) zb0.disabled = true;
    if (meta) meta.classList.remove("show");
    prev.innerHTML = '<span class="lba-hint">' + (eng === "atlas" ? "Searching verified labelled textbook atlas..." : "Building high-detail labelled diagram...") + '</span>';
    try {
      var res = await postApi("/api/addons/diagram/generate", {
        prompt: q, session_id: activeSid(), auto_from_chapter: !!autoChap, engine: eng, detail: det
      });
      if (res && res.ok && res.data_url) {
        _genSvg = res.svg || ""; _genDataUrl = res.data_url || ""; var zb = document.getElementById("lbaDgZoomBtn"); if (zb) zb.disabled = false;
        _genImgUrl = res.image_data_url || "";
        _genTitle = res.title || q || "Diagram";
        _lastEng = res.engine_used || "vector";
        _lastTopic = res.detected_topic || q || _genTitle;
        if (autoChap && pInp && !pInp.value.trim() && _lastTopic) { pInp.value = _lastTopic; lbaToggleDgClear(); }
        prev.innerHTML = '<img src="' + res.data_url + '" alt="' + esc(_genTitle) + '" title="Click to inspect full size" onclick="lbaOpenZoom(this.src)" style="background:#f8fafc;" />';
        var badge = document.getElementById("lbaDgBadge"), reason = document.getElementById("lbaDgReason"), sw = document.getElementById("lbaDgSwitchBtn");
        if (badge) {
          badge.textContent = res.source_label || (_lastEng === "atlas" ? "Verified Textbook Atlas" : "AI Precision Vector");
          badge.className = "lba-dg-badge" + (_lastEng === "atlas" ? "" : " vec");
        }
        if (reason) reason.textContent = res.reason || "";
        if (sw) sw.textContent = _lastEng === "atlas" ? "Try AI Vector instead" : "Try Textbook Atlas instead";
        if (meta) meta.classList.add("show");
        ins.disabled = false;
        toast("Diagram ready — preview & insert!", "ok");
      } else {
        prev.innerHTML = '<span class="lba-hint" style="color:#fda4af;">' + esc((res && res.message) || "Could not generate diagram.") + '</span>';
      }
    } catch (e) {
      prev.innerHTML = '<span class="lba-hint" style="color:#fda4af;">Diagram request failed.</span>';
    } finally { btn.disabled = false; ab.disabled = false; }
  };
  window.lbaInsertGeneratedDiag = async function () {
    if (!_genSvg && !_genImgUrl) return;
    var payload = { session_id: activeSid(), title: _genTitle };
    if (_genSvg) payload.svg = _genSvg;
    else payload.image_data_url = _genImgUrl;
    var res = await postApi("/api/addons/diagram/insert", payload);
    if (res && res.ok) {
      lbaClose("lbaAiDiagModal");
      if (typeof window.openPastSession === "function" && res.session_id) window.openPastSession(res.session_id);
      toast("Diagram inserted into chapter!", "ok");
    } else toast((res && res.message) || "Open a chapter first.", "warn");
  };
  window.lbaQuickUploadOwnImg = function () {
    lbaSetDiagTab("img");
    lbaPickCustomDiagramImg();
  };
  window.lbaPickCustomDiagramImg = async function () {
    var res = await pickNativeFile("image");
    if (res && res.ok && res.data_url) {
      _custImgUrl = res.data_url; _custImgName = res.name || "Custom Diagram";
      document.getElementById("lbaDgImgPreview").innerHTML = '<img src="' + _custImgUrl + '" alt="Custom" />';
      document.getElementById("lbaDgImgInsertBtn").disabled = false;
      var tInp = document.getElementById("lbaDgImgTitle");
      if (tInp && !tInp.value.trim()) tInp.value = _custImgName.replace(/\.[^.]+$/, "").replace(/[_-]+/g, " ");
    } else if (res && res.message && !res.cancelled) { toast(res.message, "warn"); }
  };
  window.lbaInsertCustomImg = async function () {
    if (!_custImgUrl) return;
    var cap = (document.getElementById("lbaDgImgTitle").value || _custImgName || "Custom Diagram").trim();
    var res = await postApi("/api/addons/diagram/insert", { session_id: activeSid(), title: cap, image_data_url: _custImgUrl });
    if (res && res.ok) {
      _custImgUrl = ""; document.getElementById("lbaDgImgInsertBtn").disabled = true;
      lbaClose("lbaAiDiagModal");
      if (typeof window.openPastSession === "function" && res.session_id) window.openPastSession(res.session_id);
      toast("Image added to chapter!", "ok");
    } else toast((res && res.message) || "Open a chapter first.", "warn");
  };

  /* =====================================================================
     10. POST-WIZARD ANIMATED POINTING TUTORIAL + CLEAN LOGOUT HOOKS
     ===================================================================== */
  var TOUR_KEY = "lb_pc_tour_done_v2";
  var FINGER_SVG = '<svg width="38" height="38" viewBox="0 0 64 64" fill="none"><path d="M26 8c-3.3 0-6 2.7-6 6v21l-4.2-3.4c-2.6-2.1-6.4-1.7-8.5.9-1.9 2.3-1.7 5.7.4 7.8l14.6 14.9C25.1 58.1 29 59.7 33 59.7h7.5c9.7 0 17.5-7.8 17.5-17.5V29c0-3.3-2.7-6-6-6-1.3 0-2.6.4-3.6 1.2C47.7 21.8 45.5 20 42.8 20c-1.5 0-2.9.6-4 1.6C38 19.5 36 18 33.6 18c-.6 0-1.1.1-1.6.2V14c0-3.3-2.7-6-6-6z" fill="#f43f5e" stroke="#ffffff" stroke-width="3.2" stroke-linejoin="round"/></svg>';
  var TOUR_STEPS = [
    { sel: "#startStopBtn", title: "1. Live Lecture Capture (Ad-Free AI)", desc: "Enter Subject & Chapter and click Start. LectureBrain captures slides & voice automatically while skipping YouTube ads, sponsor plugs, and repeated teacher banter.", showWelcomeBtn: true },
    { sel: "#lbToolsBtn", title: "2. Coaching Apps (Coaching Apps) — Lecture Fusion", desc: "Protected coaching app? Record the teacher's Hinglish audio during class, then open Tools -> Import Class PDF -> choose 'Fuse into Open Chapter' to merge board PDFs with spoken shortcuts cleanly." },
    { sel: "#diagBtn", title: "3. Smart Diagram Studio (Neural Nets, Cycles, Bio Atlas & More)", desc: "Type a short name like 'Deep Neural Network', 'Transformer', 'Krebs Cycle', 'Human Heart', or 'Block on incline' for detailed labelled diagrams — or upload your own custom image." },
    { sel: "#askInput", title: "4. Ask Cortex + Ctrl+V Screenshot Solver", desc: "Ask any conceptual doubt from full subject knowledge, or press Win+Shift+S then Ctrl+V right here to paste a numerical screenshot and pin the worked solution into your chapter." },
    { sel: "#hlBtn", title: "5. Highlight, Visual Edit & Quiz / Flashcards", desc: "Select any sentence to highlight in yellow, edit notes visually with zero Markdown code, and generate instant 5-question MCQs or Anki flashcards from your chapter." },
    { sel: "#lbToolsBtn", title: "6. Study Suite: Formula Vault, Radar, Walk Mode & Timer", desc: "Inside Tools you also get 1-click subject Formula Vault cheat sheets, Mistake Notebook + 1-3-7-21 Revision Radar, hands-free Walk Mode audio recap, and a Custom/Uptime Study Timer." },
    { sel: "#libBtn, .lib-btn, [onclick*='toggleLibrary']", title: "7. Clean Library & Permanent Delete", desc: "Browse all saved chapters by subject, resume or export A4 Ink PDFs anytime, and permanently delete unwanted chapters across both your laptop and cloud sync." },
    { sel: "#profAvatar", title: "8. Profile Photo & PC ↔ Phone Cloud Sync", desc: "Upload your profile photo & study goal, switch accounts cleanly with zero note overlap, and sign in with the same account on Android to keep everything synced." }
  ];
  var _tourIdx = 0, _tourNodes = null;
  function clearTourNodes() {
    if (_tourNodes) { _tourNodes.forEach(function (n) { if (n && n.parentNode) n.parentNode.removeChild(n); }); _tourNodes = null; }
    window.removeEventListener("resize", renderTourStep);
  }
  function isVisibleModal(id) {
    var el = document.getElementById(id);
    if (!el) return false;
    var cs = getComputedStyle(el);
    return cs.display !== "none" && cs.visibility !== "hidden" && parseFloat(cs.opacity || "1") > 0.05 && (el.classList.contains("open") || el.classList.contains("show") || id === "authOverlay");
  }
  function renderTourStep() {
    if (!_tourNodes) return;
    var step = TOUR_STEPS[_tourIdx];
    var el = document.querySelector(step.sel);
    var spot = _tourNodes[0], finger = _tourNodes[1], card = _tourNodes[2];
    var r = el ? el.getBoundingClientRect() : { left: window.innerWidth / 2 - 60, top: 80, width: 120, height: 38, right: window.innerWidth / 2 + 60, bottom: 118 };
    var pad = 6;
    spot.style.left = Math.max(4, r.left - pad) + "px";
    spot.style.top = Math.max(4, r.top - pad) + "px";
    spot.style.width = Math.max(36, r.width + pad * 2) + "px";
    spot.style.height = Math.max(28, r.height + pad * 2) + "px";

    var nearBottom = r.bottom > window.innerHeight - 230;
    finger.style.left = Math.min(window.innerWidth - 52, Math.max(8, r.left + r.width / 2 - 22)) + "px";
    finger.style.top = (nearBottom ? Math.max(8, r.top - 50) : Math.min(window.innerHeight - 54, r.bottom + 8)) + "px";
    finger.style.transform = nearBottom ? "rotate(180deg)" : "none";

    var cardW = Math.min(370, window.innerWidth - 24);
    var cLeft = Math.min(window.innerWidth - cardW - 12, Math.max(12, r.left + r.width / 2 - cardW / 2));
    var cTop = nearBottom ? Math.max(12, r.top - 225) : Math.min(window.innerHeight - 225, r.bottom + 56);
    card.style.left = cLeft + "px";
    card.style.top = cTop + "px";

    card.innerHTML = '<div class="lba-tour-step">Step ' + (_tourIdx + 1) + ' of ' + TOUR_STEPS.length + ' &bull; Quick Tour</div>'
      + '<div class="lba-tour-title">' + esc(step.title) + '</div>'
      + '<div class="lba-tour-desc">' + esc(step.desc) + '</div>'
      + (step.showWelcomeBtn ? '<div style="margin-bottom:10px;"><button type="button" class="lba-btn ghost" style="width:100%;font-size:12px;" onclick="lbaOpenWelcomeSample()">Open Sample Welcome Note</button></div>' : '')
      + '<div class="lba-tour-foot">'
      + '  <button type="button" class="lba-btn ghost" style="padding:6px 10px;font-size:12px;" onclick="lbaEndTour()">Skip Tour</button>'
      + '  <div style="display:flex;gap:6px;">'
      + (_tourIdx > 0 ? '<button type="button" class="lba-btn ghost" style="padding:6px 10px;font-size:12px;" onclick="lbaStepTour(-1)">Back</button>' : '')
      + '    <button type="button" class="lba-btn primary" style="padding:6px 13px;font-size:12px;" onclick="lbaStepTour(1)">' + (_tourIdx === TOUR_STEPS.length - 1 ? 'Done' : 'Next &rarr;') + '</button>'
      + '  </div></div>';
  }
  window.lbaOpenWelcomeSample = async function () {
    var r = await postApi("/api/addons/welcome-seed", { force: true });
    if (r && r.ok && r.session_id) {
      if (typeof window.loadLibrary === "function") window.loadLibrary();
      if (typeof window.openPastSession === "function") window.openPastSession(r.session_id);
      toast("Welcome Guide loaded (feel free to delete it later)!", "ok");
    }
  };
  window.lbaStartTour = function (force) {
    if (!force && localStorage.getItem(TOUR_KEY) === "1") return;
    if (!force && (isVisibleModal("authOverlay") || isVisibleModal("wizardModal"))) return;
    clearTourNodes();
    _tourIdx = 0;
    var spot = document.createElement("div"); spot.className = "lba-tour-spot";
    var finger = document.createElement("div"); finger.className = "lba-tour-finger"; finger.innerHTML = FINGER_SVG;
    var card = document.createElement("div"); card.className = "lba-tour-card";
    document.body.appendChild(spot); document.body.appendChild(finger); document.body.appendChild(card);
    _tourNodes = [spot, finger, card];
    window.addEventListener("resize", renderTourStep);
    renderTourStep();
  };
  window.lbaStepTour = function (dir) {
    _tourIdx += dir;
    if (_tourIdx >= TOUR_STEPS.length) { lbaEndTour(); return; }
    if (_tourIdx < 0) _tourIdx = 0;
    renderTourStep();
  };
  window.lbaEndTour = function () {
    try { localStorage.setItem(TOUR_KEY, "1"); } catch (e) {} postApi("/api/addons/mark-toured", {}).catch(function(){});
    clearTourNodes();
  };

  // Watch for 3-Step Login Wizard completion -> automatically seed Welcome Note & start tour!
  var _sawWizardOpen = false;
  var _postWizTriggered = false; _checkedFreshUid = "";
  async function launchPostWizardWelcomeAndTour() {
    if (_postWizTriggered) return;
    _postWizTriggered = true;
    try {
      var r = await postApi("/api/addons/welcome-seed", { force: true });
      if (r && r.ok && r.session_id) {
        if (typeof window.loadLibrary === "function") window.loadLibrary();
        if (typeof window.openPastSession === "function") window.openPastSession(r.session_id);
      }
    } catch (e) {}
    setTimeout(function () { lbaStartTour(true); }, 450);
  }
  setInterval(function () {
    var wizOpen = isVisibleModal("wizardModal");
    var authOpen = isVisibleModal("authOverlay");
    if (wizOpen) {
      _sawWizardOpen = true;
      return;
    }
    if (!authOpen && _sawWizardOpen && localStorage.getItem(TOUR_KEY) !== "1") {
      _sawWizardOpen = false;
      launchPostWizardWelcomeAndTour();
    }
  }, 550);

  // Wrap signOut & deleteMyAccount so switching accounts resets profile UI & re-enables first-time tour cleanly
  ["signOut", "deleteMyAccount"].forEach(function (fnName) {
    var orig = window[fnName];
    if (typeof orig === "function" && !orig.__lbaWrapped) {
      var wrapped = async function () {
        var r = await orig.apply(this, arguments);
        try {
          localStorage.removeItem(TOUR_KEY);
          localStorage.removeItem("lb_pc_tour_done_v1");
        } catch (e) {}
        _sawWizardOpen = false;
        _postWizTriggered = false;
        clearStaleAccountTabs(); try { localStorage.removeItem("lb_last_uid_v1"); } catch (e) {} applyProfileBadge({ name: "Student", goal: "", email: "", phone: "", avatar: "" });
        return r;
      };
      wrapped.__lbaWrapped = true;
      window[fnName] = wrapped;
    }
  });

  /* =====================================================================
     11. INTERACTIVE FULLSCREEN DIAGRAM ZOOM + FRESH 0-NOTE ONBOARDING
     ===================================================================== */
  var oldZoom = document.getElementById("lbaZoomBg");
  if (oldZoom && oldZoom.parentNode) oldZoom.parentNode.removeChild(oldZoom);
  var _zoomPct = 100;
  var zoomDiv = document.createElement("div");
  zoomDiv.id = "lbaZoomBg"; zoomDiv.className = "lba-zoom-bg";
  zoomDiv.innerHTML = [
    '<div class="lba-zoom-bar" onclick="event.stopPropagation()">',
    '  <button type="button" class="lba-btn ghost" style="padding:5px 11px;" onclick="lbaStepZoom(-25)">−</button>',
    '  <span id="lbaZoomLbl" style="font-size:12.5px;font-weight:700;color:#f8fafc;min-width:48px;text-align:center;">100%</span>',
    '  <button type="button" class="lba-btn ghost" style="padding:5px 11px;" onclick="lbaStepZoom(25)">+</button>',
    '  <button type="button" class="lba-btn ghost" style="padding:5px 11px;" onclick="lbaSetZoom(100)">Fit</button>',
    '  <button type="button" class="lba-btn primary" style="padding:5px 12px;" onclick="lbaCloseZoom()">Close &times;</button>',
    '</div>',
    '<div class="lba-zoom-stage" onclick="event.stopPropagation()"><img id="lbaZoomImg" src="" alt="Full Size Diagram" onclick="lbaStepZoom(25)" /></div>'
  ].join("");
  zoomDiv.onclick = function () { lbaCloseZoom(); };
  document.body.appendChild(zoomDiv);

  function applyZoomSize() {
    var zi = document.getElementById("lbaZoomImg"), zl = document.getElementById("lbaZoomLbl");
    if (!zi) return;
    var baseW = Math.min(window.innerWidth * 0.88, 1140);
    zi.style.width = Math.round(baseW * (_zoomPct / 100)) + "px";
    if (zl) zl.textContent = _zoomPct + "%";
  }
  window.lbaSetZoom = function (pct) { _zoomPct = Math.max(50, Math.min(500, pct)); applyZoomSize(); };
  window.lbaStepZoom = function (d) { lbaSetZoom(_zoomPct + d); };
  window.lbaCloseZoom = function () { zoomDiv.classList.remove("open"); };
  window.lbaOpenZoom = function (src) {
    if (!src) return;
    var zi = document.getElementById("lbaZoomImg");
    if (zi) { zi.src = src; _zoomPct = 100; zoomDiv.classList.add("open"); applyZoomSize(); }
  };
  window.lbaZoomCurrentDiag = function () {
    if (_genDataUrl) { lbaOpenZoom(_genDataUrl); return; }
    var img = document.querySelector("#lbaDgPreview img");
    if (img && img.src) lbaOpenZoom(img.src);
  };
  document.addEventListener("keydown", function (e) {
    if (e.key === "Escape" && zoomDiv.classList.contains("open")) lbaCloseZoom();
  });
  document.addEventListener("click", function (ev) {
    var img = ev.target && ev.target.closest ? ev.target.closest("#lbaDgPreview img, #lbaDgImgPreview img, #notesContainer img, .note-body img") : null;
    if (img && img.src) { ev.stopPropagation(); lbaOpenZoom(img.src); }
  });

  function clearStaleAccountTabs() {
    try {
      Object.keys(localStorage).forEach(function (k) {
        if (/tab|session|note|open|recent|view/i.test(k) && !/theme|font|read/i.test(k)) {
          localStorage.removeItem(k);
        }
      });
    } catch (e) {}
    var nc = document.getElementById("notesContainer");
    if (nc) nc.innerHTML = "";
    var tabs = document.getElementById("lbNoteTabs");
    if (tabs) tabs.innerHTML = "";
    if (typeof window.backToLive === "function") try { window.backToLive(); } catch (e) {}
    if (typeof window.loadLibrary === "function") try { window.loadLibrary(); } catch (e) {}
  }

  function triggerThreeStepWizard() {
    var fns = ["openWizardManual", "checkOnboardingWizard", "openWizard", "showWizard", "openOnboarding", "startOnboarding"];
    for (var i = 0; i < fns.length; i++) {
      if (typeof window[fns[i]] === "function") {
        try { window[fns[i]](true); return true; } catch (e) {}
      }
    }
    var ids = ["wizardModal", "onboardModal", "onboardingModal", "onboardOverlay", "setupWizard"];
    for (var j = 0; j < ids.length; j++) {
      var wm = document.getElementById(ids[j]);
      if (wm) { wm.style.display = "flex"; wm.classList.add("open", "show"); return true; }
    }
    return false;
  }

  var _checkedFreshUid = "";
  async function checkFreshAccountFlow() {
    try {
      if (isVisibleModal("authOverlay")) return;
      var st = await postApi("/api/addons/fresh-account-status", {});
      if (!st || !st.logged_in || !st.user_id) return;
      if (_checkedFreshUid === st.user_id) return;
      _checkedFreshUid = st.user_id;

      var prevUid = localStorage.getItem("lb_last_uid_v1") || "";
      if ((prevUid && prevUid !== st.user_id) || st.workspace_switched) {
        clearStaleAccountTabs();
        try { localStorage.removeItem(TOUR_KEY); } catch (e) {}
      }
      localStorage.setItem("lb_last_uid_v1", st.user_id);

      if (st.is_fresh) {
        try { localStorage.removeItem(TOUR_KEY); } catch (e) {}
        _postWizTriggered = false;
        var openedWiz = triggerThreeStepWizard();
        if (openedWiz) {
          _sawWizardOpen = true;
        } else {
          launchPostWizardWelcomeAndTour();
        }
      } else if (st.workspace_switched) {
        await lbaRunCloudSync(false);
        if (typeof window.loadLibrary === "function") window.loadLibrary();
      }
    } catch (e) {}
  }
  setTimeout(checkFreshAccountFlow, 900);
  setInterval(checkFreshAccountFlow, 2200);


  /* Reading Zoom 500% Safety Enhancer (smooth wrapping at 300%-500%) */
  (function lbaBoostReadingZoom() {
    var st = document.createElement("style");
    st.textContent = "#notesContainer, #notesContainer *, .note-body { overflow-wrap: anywhere; word-break: break-word; } #notesContainer img { cursor: zoom-in; max-width: 100%; height: auto; border-radius: 12px; }";
    document.head.appendChild(st);
  })();


  /* Guard against floating image "Remove" button bleeding over top navbar */
  (function lbaGuardRemoveBtn() {
    function hideStrayRemoveButtons() {
      var nc = document.getElementById("notesContainer");
      var topLimit = nc ? nc.getBoundingClientRect().top : 145;
      document.querySelectorAll("button").forEach(function (b) {
        if ((b.textContent || "").trim() !== "Remove") return;
        if (b.closest(".lba-bg, .modal, #libraryDrawer, #settingsModal")) return;
        var cs = getComputedStyle(b);
        if (cs.display === "none" || cs.visibility === "hidden") return;
        var r = b.getBoundingClientRect();
        if (r.top < topLimit - 4) {
          b.style.opacity = "0";
          b.style.pointerEvents = "none";
          b.dataset.lbaClamped = "1";
        } else if (b.dataset.lbaClamped === "1") {
          b.style.opacity = "";
          b.style.pointerEvents = "";
          delete b.dataset.lbaClamped;
        }
      });
    }
    window.addEventListener("scroll", hideStrayRemoveButtons, true);
    document.addEventListener("mousemove", hideStrayRemoveButtons, { passive: true });
    setInterval(hideStrayRemoveButtons, 250);
  })();


  /* Ensure notes reading pane and its wrapper stretch cleanly to fit screen (print-safe) */
  (function lbaWidenReader() {
    if (!document.getElementById("lbaWideScreenStyle")) {
      var st = document.createElement("style");
      st.id = "lbaWideScreenStyle";
      st.textContent = "@media screen { html body main#notesContainer, html body.ink-mode main#notesContainer, html body.light-mode main#notesContainer { width: 100% !important; max-width: min(1680px, 96vw) !important; margin-left: auto !important; margin-right: auto !important; } }";
      document.body.appendChild(st);
    }
    function applyWide() {
      var nc = document.getElementById("notesContainer");
      if (!nc) return;
      nc.style.setProperty("width", "100%", "important");
      nc.style.setProperty("max-width", "min(1680px, 96vw)", "important");
      var cur = nc.parentElement;
      for (var d = 0; d < 3 && cur && cur !== document.body; d++) {
        var mw = parseFloat(getComputedStyle(cur).maxWidth || "0");
        if (mw && mw > 500 && mw < 1500) {
          cur.style.setProperty("max-width", "100%", "important");
          cur.style.setProperty("width", "100%", "important");
        }
        cur = cur.parentElement;
      }
    }
    applyWide();
    setTimeout(applyWide, 400);
    setTimeout(applyWide, 1200);
    window.addEventListener("resize", applyWide);
  })();


  /* PC Keyboard Zoom Shortcuts: Ctrl + / Ctrl - / Ctrl 0 */
  (function lbaCtrlZoomShortcuts() {
    document.addEventListener("keydown", function (e) {
      if (!(e.ctrlKey || e.metaKey) || e.altKey) return;
      if (e.key === "+" || e.key === "=") {
        e.preventDefault();
        if (typeof window.adjustNoteFont === "function") window.adjustNoteFont(0.15);
      } else if (e.key === "-" || e.key === "_") {
        e.preventDefault();
        if (typeof window.adjustNoteFont === "function") window.adjustNoteFont(-0.15);
      } else if (e.key === "0") {
        e.preventDefault();
        if (typeof window.adjustNoteFont === "function") {
          for (var i = 0; i < 20; i++) window.adjustNoteFont(-0.2);
          window.adjustNoteFont(0.16);
        }
      }
    });
  })();


  /* =====================================================================
     12. MULTI-REPLY ASK CORTEX DRAWER (SAVE ANY REPLY IN LONG CHAT) + KATEX SVG FIX
     ===================================================================== */
  (function lbaUpgradeMultiReplyCortex() {
    if (!document.getElementById("lbaKatexSvgFix")) {
      var ks = document.createElement("style");
      ks.id = "lbaKatexSvgFix";
      ks.textContent = "html body .katex svg, html body #notesContainer .katex svg, html body.ink-mode #notesContainer .katex svg, html body.light-mode #notesContainer .katex svg { background: transparent !important; background-color: transparent !important; border: none !important; border-radius: 0 !important; padding: 0 !important; margin: 0 !important; box-shadow: none !important; max-width: none !important; height: inherit !important; }";
      document.body.appendChild(ks);
    }

    var drawer = document.createElement("div");
    drawer.id = "lbaCortexDrawer";
    drawer.innerHTML = [
      '<div class="lba-cx-head">',
      '  <h4>Ask Cortex &bull; Academic Tutor &amp; App Guide</h4>',
      '  <div style="display:flex;gap:6px;">',
      '    <button type="button" class="lba-btn ghost" style="padding:3px 9px;font-size:11.5px;" onclick="lbaClearCortexChat()">Clear</button>',
      '    <button type="button" class="lba-btn ghost" style="padding:3px 9px;font-size:13px;" onclick="lbaCloseCortexDrawer()">&times;</button>',
      '  </div>',
      '</div>',
      '<div class="lba-cx-log" id="lbaCortexLog"></div>'
    ].join("");
    document.body.appendChild(drawer);

    var _cxMsgs = {};
    var _cxSeq = 0;

    function renderCortexMarkdown(md, el) {
      var raw = String(md || "");
      try {
        if (window.marked && typeof window.marked.parse === "function") {
          el.innerHTML = window.marked.parse(raw);
        } else {
          el.innerHTML = esc(raw).replace(/\*\*([^*]+)\*\*/g, "<strong>$1</strong>").replace(/\n/g, "<br>");
        }
        if (typeof window.renderMathInElement === "function") {
          window.renderMathInElement(el, {
            delimiters: [
              { left: "$$", right: "$$", display: true },
              { left: "$", right: "$", display: false },
              { left: "\\(", right: "\\)", display: false },
              { left: "\\[", right: "\\]", display: true }
            ],
            throwOnError: false
          });
        }
      } catch (e) {
        el.textContent = raw;
      }
    }

    window.lbaCloseCortexDrawer = function () { drawer.classList.remove("open"); };
    window.lbaClearCortexChat = function () {
      _cxMsgs = {};
      var log = document.getElementById("lbaCortexLog");
      if (log) log.innerHTML = "";
    };
    window.lbaSaveCortexReplyById = async function (mid, btnEl) {
      var item = _cxMsgs[mid];
      if (!item) return;
      if (btnEl) { btnEl.disabled = true; btnEl.textContent = "Saving..."; }
      try {
        var r = await postApi("/api/addons/save-to-chapter", {
          session_id: activeSid(),
          question: item.q,
          answer: item.a
        });
        if (r && r.ok) {
          if (btnEl) { btnEl.textContent = "Saved ✓"; btnEl.disabled = false; }
          if (typeof window.openPastSession === "function" && r.session_id) window.openPastSession(r.session_id);
          toast("Saved reply to chapter!", "ok");
        } else {
          if (btnEl) { btnEl.textContent = "+ Save to Chapter"; btnEl.disabled = false; }
          toast((r && r.message) || "Open a chapter first to save.", "warn");
        }
      } catch (e) {
        if (btnEl) { btnEl.textContent = "+ Save to Chapter"; btnEl.disabled = false; }
        toast("Could not save reply.", "warn");
      }
    };

    // Hide any legacy single-reply box if present & route window.askBrain to multi-reply drawer
    var _cxBusy = false;
    window.askBrain = async function () {
      if (_cxBusy) return;
      var inp = document.getElementById("askInput");
      var q = inp ? inp.value.trim() : "";
      var imgB64 = (typeof _cortexImgB64 === "string") ? _cortexImgB64 : "";
      var imgMime = (typeof _cortexImgMime === "string" && _cortexImgMime) ? _cortexImgMime : "image/jpeg";
      if (!q && !imgB64) { toast("Type a question or paste a doubt screenshot (Ctrl+V).", "warn"); return; }

      // Close legacy single-answer popup if open
      ["askBox", "askAnswerBox", "lbaCortexModal"].forEach(function (id) {
        var el = document.getElementById(id);
        if (el) { el.classList.remove("open", "show"); if (id !== "lbaCortexModal") el.style.display = "none"; }
      });

      var dispQ = q || "Solve this attached screenshot step-by-step";
      if (inp) inp.value = "";
      if (typeof window.lbaClearCortexImg === "function") window.lbaClearCortexImg();

      drawer.classList.add("open");
      var log = document.getElementById("lbaCortexLog");

      var uDiv = document.createElement("div");
      uDiv.className = "lba-cx-msg user";
      uDiv.textContent = (imgB64 ? "[Screenshot] " : "") + dispQ;
      log.appendChild(uDiv);

      var mid = "cx_" + Date.now() + "_" + (++_cxSeq);
      var aDiv = document.createElement("div");
      aDiv.className = "lba-cx-msg ai";
      aDiv.id = mid;
      aDiv.textContent = "Thinking...";
      log.appendChild(aDiv);
      log.scrollTop = log.scrollHeight;

      _cxBusy = true;
      try {
        var res = await postApi("/api/addons/cortex", {
          question: dispQ,
          image_base64: imgB64,
          image_mime: imgMime,
          session_id: activeSid()
        });
        var ansText = (res && res.answer) ? String(res.answer) : "Cortex couldn't answer right now.";
        aDiv.textContent = "";
        var bodyDiv = document.createElement("div");
        renderCortexMarkdown(ansText, bodyDiv);
        aDiv.appendChild(bodyDiv);

        if (res && res.ok) {
          _cxMsgs[mid] = { q: dispQ, a: ansText };
          var sRow = document.createElement("div");
          sRow.className = "lba-cx-save-row";
          var sBtn = document.createElement("button");
          sBtn.type = "button";
          sBtn.className = "lba-btn ok";
          sBtn.style.cssText = "padding:4px 11px;font-size:11.5px;";
          sBtn.textContent = "+ Save to Chapter";
          sBtn.onclick = function () { window.lbaSaveCortexReplyById(mid, sBtn); };
          sRow.appendChild(sBtn);
          aDiv.appendChild(sRow);
        }
      } catch (e) {
        aDiv.textContent = "Cortex couldn't reach AI right now.";
      } finally {
        _cxBusy = false;
        log.scrollTop = log.scrollHeight;
      }
    };

    // Re-open drawer when clicking into #askInput if history already exists
    var aInp = document.getElementById("askInput");
    if (aInp) {
      aInp.addEventListener("focus", function () {
        var log = document.getElementById("lbaCortexLog");
        if (log && log.children.length > 0) drawer.classList.add("open");
      });
    }
  })();

})();


/* LectureBrain Help & Support Module (Windows PC) */
(function () {
  "use strict";
  var LB_VER = "v1.5.3";
  var REPO = "https://github.com/bishop48484/lecturebrain";
  var SITE = "https://lecturebrain.pages.dev";
  var EMAIL = "lecturebrain.support@gmail.com";

  function openExt(url) {
    fetch("/api/addons/open-external", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ url: url })
    }).then(function (r) { return r.json(); }).then(function (d) {
      if (!d || !d.ok) window.open(url, "_blank", "noopener");
    }).catch(function () { window.open(url, "_blank", "noopener"); });
  }

  function diagText() {
    var ua = (navigator.userAgent || "Windows").slice(0, 140);
    var theme = document.body.classList.contains("ink-mode") ? "Ink/Light" : "Dark";
    var scr = window.innerWidth + "x" + window.innerHeight;
    return [
      "App: LectureBrain Windows " + LB_VER,
      "Theme: " + theme,
      "Window: " + scr,
      "UA: " + ua
    ].join("\n");
  }

  function toastSafe(msg) {
    if (typeof window.showToast === "function") window.showToast(msg, "ok");
    else if (typeof window.toast === "function") window.toast(msg, "ok");
  }

  function copyTxt(txt, okMsg) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(txt).then(function () { toastSafe(okMsg); }).catch(function () { toastSafe(msgFallback(txt)); });
    } else {
      var ta = document.createElement("textarea");
      ta.value = txt; document.body.appendChild(ta); ta.select();
      try { document.execCommand("copy"); toastSafe(okMsg); } catch (e) {}
      ta.remove();
    }
  }
  function msgFallback(t) { return "Copied: " + t.slice(0, 40); }

  function ensureModal() {
    var bg = document.getElementById("lbaHelpModalBg");
    if (bg) return bg;
    bg = document.createElement("div");
    bg.id = "lbaHelpModalBg";
    var bugUrl = REPO + "/issues/new?template=bug_report.yml&platform=Windows&version=" + encodeURIComponent(LB_VER);
    var featUrl = REPO + "/issues/new?template=feature_request.yml&platform=Windows";
    var mailUrl = "mailto:" + EMAIL + "?subject=" + encodeURIComponent("LectureBrain Support (" + LB_VER + " - Windows)");

    bg.innerHTML = [
      '<div class="lba-help-card" onclick="event.stopPropagation()">',
      '  <div class="lba-help-head">',
      '    <div><h3>Help &amp; Support</h3><div class="lba-help-sub">LectureBrain Windows &bull; ' + LB_VER + '</div></div>',
      '    <button type="button" class="lba-help-link-btn" onclick="lbaCloseHelpModal()">Close &times;</button>',
      '  </div>',
      '  <div class="lba-help-sec">Quick Help &amp; Common Questions</div>',
      '  <div class="lba-help-faq">',
      '    <details open><summary>&#9656; How do I capture a lecture cleanly?</summary><p>Enter Subject &amp; Chapter at the top, click <b>Crop Video</b> to box your player, and click <b>Start</b>. LectureBrain skips ads, sponsor reads, and repeated explanations automatically.</p></details>',
      '    <details><summary>&#9656; How do I fuse a coaching PDF with recorded audio?</summary><p>Record live Hinglish audio during class, then open <b>Tools &rarr; Import Class PDF</b> and set Import Mode to <b>Fuse into Open Chapter</b> to merge slides with spoken shortcuts.</p></details>',
      '    <details><summary>&#9656; How do I add diagrams or my own image?</summary><p>Click <b>Diagram / Image</b> on the toolbar to generate Neural Networks, Cycles, Pipelines, Biology figures, or click <b>+ Upload Own Image</b> to embed any local image.</p></details>',
      '    <details><summary>&#9656; How do I zoom, solve doubts, or save replies?</summary><p>Use <b>A+ / A-</b> or <b>Ctrl + / Ctrl - / Ctrl 0</b> (up to 500%). Press <b>Win+Shift+S</b> then <b>Ctrl+V</b> in the bottom Ask Cortex bar, and click <b>+ Save to Chapter</b> on any reply.</p></details>',
      '    <details><summary>&#9656; In-app update or sign-in not working?</summary><p>Check <b>Tools &rarr; Check for Updates</b>. Updates install silently and restart automatically; if stalled, grab the latest installer from Releases below or copy system info and report a bug.</p></details>',
      '  </div>',
      '  <div class="lba-help-sec">Interactive Guidance</div>',
      '  <div class="lba-help-grid">',
      '    <button type="button" class="lba-help-act primary-act" id="lbaHelpCortexBtn"><strong>Ask Cortex (App Guide)</strong><span>Ask how any feature works</span></button>',
      '    <button type="button" class="lba-help-act" id="lbaHelpTourBtn"><strong>Replay Setup Tour</strong><span>Step-by-step feature walkthrough</span></button>',
      '  </div>',
      '  <div class="lba-help-sec">Report an Issue or Contact Us</div>',
      '  <div class="lba-help-grid">',
      '    <button type="button" class="lba-help-act" id="lbaHelpBugBtn"><strong>Report a Bug</strong><span>Opens pre-filled GitHub Issue form</span></button>',
      '    <button type="button" class="lba-help-act" id="lbaHelpFeatBtn"><strong>Request a Feature</strong><span>Suggest ideas on GitHub</span></button>',
      '    <button type="button" class="lba-help-act" id="lbaHelpMailBtn"><strong>Email Support</strong><span>' + EMAIL + '</span></button>',
      '    <button type="button" class="lba-help-act" id="lbaHelpCopyDiagBtn"><strong>Copy System Info</strong><span>Version &amp; window details for reports</span></button>',
      '    <button type="button" class="lba-help-act" id="lbaHelpCopyMailBtn"><strong>Copy Support Email</strong><span>If no default mail app is set</span></button>',
      '    <button type="button" class="lba-help-act" id="lbaHelpSiteBtn"><strong>Website &amp; Changelog</strong><span>lecturebrain.pages.dev &amp; releases</span></button>',
      '  </div>',
      '  <div class="lba-help-note">Privacy: Diagnostics never include your API keys, email, or study notes.</div>',
      '</div>'
    ].join("");
    bg.onclick = function () { window.lbaCloseHelpModal(); };
    document.body.appendChild(bg);

    document.getElementById("lbaHelpCortexBtn").onclick = function () {
      window.lbaCloseHelpModal();
      var inp = document.getElementById("askInput");
      if (inp) { inp.value = "How do I use "; inp.focus(); }
    };
    document.getElementById("lbaHelpTourBtn").onclick = function () {
      window.lbaCloseHelpModal();
      if (typeof window.lbaStartTour === "function") window.lbaStartTour(true);
      else if (typeof window.startTour === "function") window.startTour(true);
      else toastSafe("Open Settings or Profile to view the Welcome Guide.");
    };
    document.getElementById("lbaHelpBugBtn").onclick = function () { openExt(bugUrl); };
    document.getElementById("lbaHelpFeatBtn").onclick = function () { openExt(featUrl); };
    document.getElementById("lbaHelpMailBtn").onclick = function () { openExt(mailUrl); };
    document.getElementById("lbaHelpCopyDiagBtn").onclick = function () { copyTxt(diagText(), "System info copied (no private data)."); };
    document.getElementById("lbaHelpCopyMailBtn").onclick = function () { copyTxt(EMAIL, "Support email copied."); };
    document.getElementById("lbaHelpSiteBtn").onclick = function () { openExt(SITE); };
    return bg;
  }

  window.lbaOpenHelpModal = function () { ensureModal().classList.add("open"); };
  window.lbaCloseHelpModal = function () { var b = document.getElementById("lbaHelpModalBg"); if (b) b.classList.remove("open"); };

  function injectPcProfileHelpBtn() {
    if (document.getElementById("lbaHelpProfBtn")) return;
    var pfp = document.getElementById("lbaPfpPreview") || document.getElementById("lbaRemovePfpBtn");
    if (!pfp) return;
    var box = pfp.closest(".lba-body") || pfp.closest(".lba-box") || pfp.closest(".modal-box");
    if (!box) return;
    var row = document.createElement("div");
    row.className = "lba-help-foot-row";
    row.innerHTML = '<button type="button" id="lbaHelpProfBtn" class="lba-help-link-btn" onclick="lbaOpenHelpModal()">&#63; Help &amp; Support &bull; ' + LB_VER + '</button>';
    box.appendChild(row);
  }

  injectPcProfileHelpBtn();
  var mo = new MutationObserver(function () { injectPcProfileHelpBtn(); });
  mo.observe(document.body, { childList: true, subtree: true });
})();

