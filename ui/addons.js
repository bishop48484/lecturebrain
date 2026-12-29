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
    '    <div class="lba-hint">Convert PW, Unacademy, or coaching board PDFs (up to 15 MB) straight into structured Ink notes.</div>',
    '    <input id="lbaPdfFile" type="file" accept="application/pdf,.pdf" style="display:none;" />',
    '    <button type="button" class="lba-btn" style="width:100%;margin-bottom:8px;" onclick="lbaPickPdfFile()">Choose PDF File</button>',
    '    <div id="lbaPdfPicked" class="lba-hint" style="color:#93c5fd;"></div>',
    '    <div class="lba-row2">',
    '      <div><label class="lba-lbl">Subject</label><input class="lba-inp" id="lbaPdfSubj" placeholder="e.g. Physics" /></div>',
    '      <div><label class="lba-lbl">Chapter</label><input class="lba-inp" id="lbaPdfChap" placeholder="e.g. Electrostatics" /></div>',
    '    </div>',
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
    ["Study Timer", "Custom / Uptime", function () { lbaOpenTimerModal(); }],
    ["Import Class PDF", "PW / Unacademy", function () { lbaOpenPdfModal(); }],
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
})();
