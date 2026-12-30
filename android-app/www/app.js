(function () {
  "use strict";

  var APP_VERSION = "1.5.4";
  var DIAGRAMS = []; /*__DIAGRAM_MANIFEST__*/
  var PRINT_HEAD_ASSETS = "<style>@font-face { font-family: \"LBHandwritten\"; src: url(\"vendor/PatrickHand-Regular.ttf\") format(\"truetype\"); font-weight: 400 700; font-display: swap; }</style>"; /*__PRINT_HEAD_ASSETS__*/
  var LS_CFG = "lb_android_cfg_v2";
  var LS_USERS = "lb_android_users_v1";
  var LS_SESSION = "lb_android_session_v1";
  var LS_PROFILE = "lb_android_profile_v1";
  var LS_CLOUD_AUTH = "lb_android_cloud_auth_v1";
  var LS_WIZ_DONE = "lb_android_wiz_done_v1";
  var LS_NOTES = "lb_android_notes_v1";
  var LS_MISTAKES = "lb_android_mistakes_v1";
  var DB_NAME = "lecturebrain_android_db";
  var DB_STORE = "chapters";

  var state = {
    preset: "brief",
    notes: [],
    currentId: "",
    libFilter: "All",
    attachType: "", attachName: "", attachMime: "", attachBase64: "", attachBlob: null, attachImages: [],
    mediaRecorder: null, recChunks: [], recording: false,
    capPoll: null, capRunning: false, capCount: 0,
    emailMode: "signin",
    wizStep: 1, wizProvider: "gemini",
    zoom: 1, awake: false, editing: false,
    timerMode: "countdown", timerCustomMin: 25, timerSec: 1500, timerRun: false, timerActive: false, timerId: null,
    quizScore: 0, flashItems: [], flashIdx: 0, flashShowAns: false,
    updInfo: null, updPoll: null,
    liveModelsCache: [], liveModelsKey: "", askImgBase64: "", askImgName: "", walkSpeed: 1, syncing: false
  };

  var AD_DEDUPE_RULE = " STRICT AUTOMATIC FILTER: Completely ignore YouTube/app ads, sponsor reads, coaching batch promotions, coupon codes, channel plugs, greetings, mic checks, and off-topic banter. If the teacher repeats the same concept slowly multiple times, synthesize it ONCE cleanly — NEVER repeat headings, titles, or definitions. If a segment has zero real academic content, return exactly NONE.";
  var PRESET_RULES = {
    brief: "Write ultra-concise High-Yield Brief exam notes: crisp bullets (**Term:** concise definition), compact comparison table when useful, key formulas in LaTeX ($...$), and one > [!KEY] callout. Skip filler." + AD_DEDUPE_RULE,
    balanced: "Write clear Balanced Notes organized by ## sections, crisp bullet definitions, formulas in LaTeX ($...$), comparison table if concepts contrast, and > [!KEY] takeaways." + AD_DEDUPE_RULE,
    deep: "Write Comprehensive study notes with intuition, derivations, one worked example, exam traps in > blockquotes, formulas in LaTeX ($...$), and comparison tables." + AD_DEDUPE_RULE,
    review: "Write a 2-minute Quick Review sheet: key formulas list, must-know definitions, and 5 exam traps." + AD_DEDUPE_RULE,
    cards: "Write 8 to 12 Q/A active recall Flashcards in clean Markdown: **Q:** question then **A:** concise answer, plus a quick formula table." + AD_DEDUPE_RULE
  };

  /* Native Safe Area Insets (Fixes Status Bar & Cutout Overlap Across Every Android) */
  window.__lbApplyInsets = function (top, bot, left, right) {
    var root = document.documentElement.style;
    root.setProperty("--safe-top", Math.max(0, Number(top) || 0) + "px");
    root.setProperty("--safe-bot", Math.max(8, Number(bot) || 0) + "px");
    root.setProperty("--safe-left", Math.max(0, Number(left) || 0) + "px");
    root.setProperty("--safe-right", Math.max(0, Number(right) || 0) + "px");
    syncTopbarHeight();
  };
  function syncTopbarHeight() {
    var tb = document.querySelector(".topbar");
    if (!tb) return;
    var h = Math.round(tb.getBoundingClientRect().height);
    if (h > 30) document.documentElement.style.setProperty("--topbar-h", (h - 1) + "px");
  }
  window.addEventListener("resize", syncTopbarHeight);
  window.addEventListener("orientationchange", function () { setTimeout(syncTopbarHeight, 150); });
  if (window.LBAndroid && typeof window.LBAndroid.getSafeInsets === "function") {
    try {
      var ins = JSON.parse(window.LBAndroid.getSafeInsets() || "{}");
      window.__lbApplyInsets(ins.top, ins.bottom, ins.left, ins.right);
    } catch (e) {}
  }

  function toast(msg, kind) {
    var el = document.getElementById("toast"); if (!el) return;
    el.textContent = msg; el.className = "show " + (kind || "");
    clearTimeout(window.__lbToastT);
    window.__lbToastT = setTimeout(function () { el.className = ""; }, 2900);
  }
  function haptic() {
    if (window.LBAndroid && typeof window.LBAndroid.hapticTick === "function") {
      try { window.LBAndroid.hapticTick(); } catch (e) {}
    }
  }
  function escHtml(s) {
    return String(s || "").replace(/[&<>"']/g, function (c) {
      return ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", "\"": "&quot;", "'": "&#39;" })[c];
    });
  }
  window.openExternal = function (url) {
    if (!url || !/^https?:\/\//i.test(url)) return;
    if (window.LBAndroid && typeof window.LBAndroid.openExternalUrl === "function") window.LBAndroid.openExternalUrl(url);
    else window.open(url, "_blank", "noopener");
  };
  window.togglePwVis = function (id, btn) {
    var inp = document.getElementById(id); if (!inp) return;
    inp.type = inp.type === "password" ? "text" : "password";
    btn.textContent = inp.type === "password" ? "Show" : "Hide";
  };

  /* Unified LectureBrain Cloud Auth (Shared With PC Version) */
  var SUPABASE_URL = "https://pzerxafeklxsrbugjued.supabase.co";
  var SUPABASE_KEY = "sb_publishable_pYp2v-VRpQcMF7erOzP59A_o8ONxA7Y";
  var AUTH_REDIRECT = "lecturebrain://auth-callback";
  var RESET_REDIRECT = "https://lecturebrain.pages.dev/reset-password.html";
  var _lastHandledAuthCb = "";

  function sbHeaders(token) {
    var h = { "Content-Type": "application/json", "apikey": SUPABASE_KEY };
    if (token) h["Authorization"] = "Bearer " + token;
    return h;
  }

  function getSessionUser() {
    try { return JSON.parse(localStorage.getItem(LS_SESSION) || sessionStorage.getItem(LS_SESSION) || "null"); } catch (e) { return null; }
  }

  function setSessionUser(u, remember) {
    var keep = typeof remember === "boolean" ? remember : !!localStorage.getItem(LS_SESSION);
    localStorage.removeItem(LS_SESSION); sessionStorage.removeItem(LS_SESSION);
    if (u) {
      if (keep) localStorage.setItem(LS_SESSION, JSON.stringify(u));
      else sessionStorage.setItem(LS_SESSION, JSON.stringify(u));
      var prof = loadProfile();
      if (u.name && !prof.name) prof.name = u.name;
      if (u.email) prof.email = u.email;
      if (u.phone && !prof.phone) prof.phone = u.phone;
      if (u.goal && !prof.goal) prof.goal = u.goal;
      if (u.avatar_url && !prof.avatar) prof.avatar = u.avatar_url;
      saveProfile(prof);
    }
    renderProfileUi();
  }

  function normalizeSbUser(sbUser, accessToken, refreshToken) {
    var meta = (sbUser && sbUser.user_metadata) || {};
    var email = (sbUser && sbUser.email) || "";
    return {
      id: (sbUser && sbUser.id) || "",
      name: meta.full_name || meta.name || meta.user_name || (email ? email.split("@")[0] : "Student"),
      email: email,
      phone: meta.phone || (sbUser && sbUser.phone) || "",
      goal: meta.goal || "",
      avatar_url: meta.avatar_url || meta.picture || "",
      access_token: accessToken || "",
      refresh_token: refreshToken || ""
    };
  }

  async function refreshSessionIfNeeded() {
    var sess = getSessionUser();
    if (!sess || !sess.refresh_token) return;
    try {
      var r = await fetch(SUPABASE_URL + "/auth/v1/token?grant_type=refresh_token", {
        method: "POST", headers: sbHeaders(),
        body: JSON.stringify({ refresh_token: sess.refresh_token })
      });
      if (r.ok) {
        var j = await r.json();
        if (j && j.access_token && j.user) {
          setSessionUser(normalizeSbUser(j.user, j.access_token, j.refresh_token || sess.refresh_token));
        }
      }
    } catch (e) {}
  }

  async function syncProfileToCloud(p) {
    var sess = getSessionUser();
    if (!sess || !sess.access_token) return;
    try {
      var r = await fetch(SUPABASE_URL + "/auth/v1/user", {
        method: "PUT", headers: sbHeaders(sess.access_token),
        body: JSON.stringify({ data: { name: p.name, full_name: p.name, goal: p.goal, phone: p.phone } })
      });
      if (r.status === 401 && sess.refresh_token) {
        await refreshSessionIfNeeded();
        var s2 = getSessionUser();
        if (s2 && s2.access_token) {
          await fetch(SUPABASE_URL + "/auth/v1/user", {
            method: "PUT", headers: sbHeaders(s2.access_token),
            body: JSON.stringify({ data: { name: p.name, full_name: p.name, goal: p.goal, phone: p.phone } })
          });
        }
      }
    } catch (e) {}
  }

  function completeCloudSignIn(sbUser, accessToken, refreshToken, remember) {
    var u = normalizeSbUser(sbUser, accessToken, refreshToken);
    setSessionUser(u, remember);
    document.getElementById("authOverlay").classList.remove("open");
    haptic();
    var _prevUid = localStorage.getItem(LS_LAST_UID) || "";
    var _curUid = String(u.id || u.email || "");
    if (_prevUid && _curUid && _prevUid !== _curUid) {
      saveAccountPrefs(_prevUid);
    }
    var _hadSavedPrefs = restoreAccountPrefs(_curUid);
    if (_curUid) try { localStorage.setItem(LS_LAST_UID, _curUid); } catch (_e) {}
    var _needsWizard = (!localStorage.getItem(LS_WIZ_DONE) || !hasAnyKey(loadCfg()));
    toast("Welcome, " + u.name + "!", "ok");
    if (_needsWizard) {
      openWizard();
    }
    setTimeout(async function () {
      if (!_hadSavedPrefs || (_prevUid && _curUid && _prevUid !== _curUid)) {
        await clearLocalNotesStore();
        var np1 = document.getElementById("notesPaper"); if (np1) np1.innerHTML = "";
        renderLibrary(); renderProfileUi();
      }
      await syncCloudNotes(false);
      if (window.__lbRefreshResumePickers) window.__lbRefreshResumePickers();
      var realNotes = (state.notes || []).filter(function (x) { return x.id !== "welcome_lecturebrain_guide"; });
      var wizNowOpen = document.getElementById("wizOverlay") && document.getElementById("wizOverlay").classList.contains("open");
      if (!wizNowOpen && realNotes.length === 0 && localStorage.getItem("lb_android_tour_done_v2") !== "1") {
        if (window.lbmSeedWelcomeNote && window.lbmStartTour) {
          await window.lbmSeedWelcomeNote(true);
          window.lbmStartTour(true);
        }
      }
    }, 650);
  }

  window.toggleEmailMode = function () {
    state.emailMode = state.emailMode === "signin" ? "signup" : "signin";
    var up = state.emailMode === "signup";
    document.getElementById("emailModeLabel").textContent = up ? "Create your account" : "Sign in with Email";
    document.getElementById("emailSwitchBtn").textContent = up ? "Already have an account? Sign in" : "New here? Create account";
    document.getElementById("authNameWrap").style.display = up ? "block" : "none";
    document.getElementById("authSubmitBtn").textContent = up ? "Create Account" : "Sign In";
    document.getElementById("resendWrap").style.display = "none";
    var err = document.getElementById("authErr"); err.className = "err-txt"; err.textContent = "";
  };

  window.startSocialAuth = function (provider) {
    var url = SUPABASE_URL + "/auth/v1/authorize?provider=" + encodeURIComponent(provider) + "&redirect_to=" + encodeURIComponent(AUTH_REDIRECT) + "&prompt=select_account";
    toast("Opening " + (provider === "google" ? "Google" : "GitHub") + " sign-in...", "");
    openExternal(url);
  };

  window.__lbOnAuthCallback = async function (cbUrl) {
    if (!cbUrl || cbUrl === _lastHandledAuthCb) return;
    _lastHandledAuthCb = cbUrl;
    if (window.LBAndroid && typeof window.LBAndroid.clearPendingAuthCallback === "function") {
      try { window.LBAndroid.clearPendingAuthCallback(); } catch (e) {}
    }
    try {
      var part = cbUrl.indexOf("#") !== -1 ? cbUrl.split("#")[1] : (cbUrl.split("?")[1] || "");
      var params = new URLSearchParams(part);
      var errDesc = params.get("error_description") || params.get("error");
      if (errDesc) { toast(errDesc.replace(/\+/g, " "), "warn"); return; }
      var tok = params.get("access_token");
      var ref = params.get("refresh_token") || "";
      if (!tok) return;
      var r = await fetch(SUPABASE_URL + "/auth/v1/user", { headers: sbHeaders(tok) });
      if (!r.ok) throw new Error("Could not load account");
      var u = await r.json();
      completeCloudSignIn(u, tok, ref, true);
    } catch (e) {
      toast("Sign-in could not finish. Please try again.", "warn");
    }
  };

  window.submitEmailAuth = async function (ev) {
    ev.preventDefault();
    var email = document.getElementById("authEmail").value.trim().toLowerCase();
    var pw = document.getElementById("authPass").value;
    var name = document.getElementById("authName").value.trim();
    var remember = !!document.getElementById("authRemember").checked;
    var err = document.getElementById("authErr");
    var btn = document.getElementById("authSubmitBtn");
    err.className = "err-txt"; err.textContent = "";
    if (!email || email.indexOf("@") === -1) { err.textContent = "Enter a valid email address."; return; }
    if (!pw || pw.length < 6) { err.textContent = "Password must be at least 6 characters."; return; }
    btn.disabled = true;
    btn.textContent = state.emailMode === "signup" ? "Creating account..." : "Signing in...";
    try {
      var isUp = state.emailMode === "signup";
      var ep = isUp
        ? ("/auth/v1/signup?redirect_to=" + encodeURIComponent(AUTH_REDIRECT))
        : "/auth/v1/token?grant_type=password";
      var body = isUp
        ? { email: email, password: pw, data: { name: name || email.split("@")[0], full_name: name || email.split("@")[0] } }
        : { email: email, password: pw };
      var res = await fetch(SUPABASE_URL + ep, { method: "POST", headers: sbHeaders(), body: JSON.stringify(body) });
      var j = await res.json();
      if (!res.ok) {
        var msg = j.error_description || j.msg || j.message || "Sign in failed.";
        if (/not confirmed/i.test(msg)) document.getElementById("resendWrap").style.display = "block";
        throw new Error(msg);
      }
      if (isUp && !j.access_token) {
        err.className = "ok-txt";
        err.textContent = "Verification link sent to " + email + ". Open your inbox to confirm, then sign in!";
        document.getElementById("resendWrap").style.display = "block";
        return;
      }
      completeCloudSignIn(j.user || { email: email, user_metadata: { name: name } }, j.access_token || "", j.refresh_token || "", remember);
    } catch (e) {
      err.className = "err-txt";
      err.textContent = e.message || "Couldn't sign in. Check your connection.";
    } finally {
      btn.disabled = false;
      btn.textContent = state.emailMode === "signup" ? "Create Account" : "Sign In";
    }
  };

  window.resendVerificationEmail = async function () {
    var email = document.getElementById("authEmail").value.trim().toLowerCase();
    var err = document.getElementById("authErr");
    if (!email || email.indexOf("@") === -1) { err.textContent = "Enter your email address first."; return; }
    try {
      var r = await fetch(SUPABASE_URL + "/auth/v1/resend", {
        method: "POST", headers: sbHeaders(),
        body: JSON.stringify({ type: "signup", email: email })
      });
      if (!r.ok) throw new Error("Please wait a moment before resending.");
      err.className = "ok-txt"; err.textContent = "Verification email resent to " + email + ".";
    } catch (e) { err.className = "err-txt"; err.textContent = e.message; }
  };

  window.sendPasswordReset = async function () {
    var email = document.getElementById("authEmail").value.trim().toLowerCase();
    var err = document.getElementById("authErr");
    if (!email || email.indexOf("@") === -1) { err.className = "err-txt"; err.textContent = "Enter your email address above first."; return; }
    err.className = "err-txt"; err.textContent = "Sending reset link...";
    try {
      var r = await fetch(SUPABASE_URL + "/auth/v1/recover?redirect_to=" + encodeURIComponent(RESET_REDIRECT), {
        method: "POST", headers: sbHeaders(),
        body: JSON.stringify({ email: email })
      });
      if (!r.ok) throw new Error("Couldn't send reset email right now.");
      err.className = "ok-txt"; err.textContent = "Password reset link sent to " + email + ".";
    } catch (e) { err.className = "err-txt"; err.textContent = e.message; }
  };


  var LS_ACCT_PREFIX = "lb_android_acct_prefs_v1_";
  function _acctKey(uid) {
    return LS_ACCT_PREFIX + String(uid || "").trim().toLowerCase().replace(/[^a-z0-9@._-]/g, "_");
  }
  function saveAccountPrefs(uid) {
    if (!uid) return;
    try {
      var snap = {
        cfg: localStorage.getItem(LS_CFG) || "",
        wiz: localStorage.getItem(LS_WIZ_DONE) || "",
        tour: localStorage.getItem("lb_android_tour_done_v2") || ""
      };
      localStorage.setItem(_acctKey(uid), JSON.stringify(snap));
    } catch (_e) {}
  }
  function clearActiveAccountState() {
    try {
      localStorage.removeItem(LS_CFG);
      localStorage.removeItem(LS_WIZ_DONE);
      localStorage.removeItem(LS_PROFILE);
      localStorage.removeItem(LS_MISTAKES);
      localStorage.removeItem(LS_DELETED);
      localStorage.removeItem("lb_android_tour_done_v2");
    } catch (_e) {}
    ["setGeminiKey", "setGroqKey", "wizApiKey", "wizGroqBackup", "profName", "profGoal", "profEmail", "profPhone"].forEach(function (id) {
      var el = document.getElementById(id); if (el) el.value = "";
    });
  }
  function restoreAccountPrefs(uid) {
    clearActiveAccountState();
    if (!uid) return false;
    try {
      var raw = localStorage.getItem(_acctKey(uid));
      if (!raw) return false;
      var snap = JSON.parse(raw);
      if (snap && snap.cfg) localStorage.setItem(LS_CFG, snap.cfg);
      if (snap && snap.wiz) localStorage.setItem(LS_WIZ_DONE, snap.wiz);
      if (snap && snap.tour) localStorage.setItem("lb_android_tour_done_v2", snap.tour);
      return true;
    } catch (_e) { return false; }
  }
  window.deleteAccountAndData = function () {
    var existing = document.getElementById("lbDelAcctModal");
    if (existing) existing.remove();
    var bg = document.createElement("div");
    bg.id = "lbDelAcctModal";
    bg.className = "modal-bg open";
    bg.style.zIndex = "99998";
    bg.innerHTML = [
      '<div class="modal-box" style="max-width:360px;">',
      '  <div class="modal-head"><h4 style="color:#fda4af;">Delete Account &amp; Data</h4><button type="button" class="btn sm ghost" id="lbDelCancelX">&times;</button></div>',
      '  <div class="hint" style="margin-bottom:10px;">This permanently erases all your chapters, mistakes, profile, and cloud notes on this account. Type <b>DELETE</b> below to confirm.</div>',
      '  <input id="lbDelConfirmInp" class="inp" placeholder="Type DELETE" autocomplete="off" style="margin-bottom:10px;" />',
      '  <div class="row-actions">',
      '    <button type="button" class="btn ghost" style="flex:1;" id="lbDelCancelBtn">Cancel</button>',
      '    <button type="button" class="btn danger" style="flex:1;" id="lbDelGoBtn">Delete Forever</button>',
      '  </div>',
      '</div>'
    ].join("");
    document.body.appendChild(bg);
    function closeM() { if (bg && bg.parentNode) bg.parentNode.removeChild(bg); }
    bg.onclick = function (ev) { if (ev.target === bg) closeM(); };
    document.getElementById("lbDelCancelX").onclick = closeM;
    document.getElementById("lbDelCancelBtn").onclick = closeM;
    setTimeout(function () { var inp = document.getElementById("lbDelConfirmInp"); if (inp) inp.focus(); }, 80);

    document.getElementById("lbDelGoBtn").onclick = async function () {
      var val = (document.getElementById("lbDelConfirmInp").value || "").trim().toUpperCase();
      if (val !== "DELETE") { toast("Type DELETE to confirm.", "warn"); return; }
      var btn = document.getElementById("lbDelGoBtn");
      btn.disabled = true; btn.textContent = "Deleting...";
      var sess = getSessionUser();
      var uid = sess ? String(sess.id || sess.email || "") : "";
      try {
        var cs = await getValidCloudSess();
        if (cs && cs.access_token && cs.user_id) {
          await fetch(SUPABASE_URL + "/rest/v1/lb_cloud_notes?user_id=eq." + encodeURIComponent(cs.user_id), {
            method: "DELETE", headers: sbHeaders(cs.access_token)
          }).catch(function () {});
          await fetch(SUPABASE_URL + "/auth/v1/logout", {
            method: "POST", headers: sbHeaders(cs.access_token)
          }).catch(function () {});
        }
      } catch (_e) {}
      if (uid) { try { localStorage.removeItem(_acctKey(uid)); } catch (_e) {} }
      setSessionUser(null, false);
      await clearLocalNotesStore();
      clearActiveAccountState();
      try { localStorage.removeItem(LS_LAST_UID); localStorage.removeItem(LS_CLOUD_AUTH); } catch (_e) {}
      var np = document.getElementById("notesPaper"); if (np) np.innerHTML = "";
      renderLibrary(); renderProfileUi();
      if (window.__lbRefreshResumePickers) window.__lbRefreshResumePickers();
      closeM();
      document.getElementById("authPass").value = "";
      state.emailMode = "signup"; toggleEmailMode();
      document.getElementById("authOverlay").classList.add("open");
      toast("All account data permanently deleted.", "ok");
    };
  };

  window.signOutUser = async function () {
    var sess = getSessionUser();
    var outUid = sess ? String(sess.id || sess.email || "") : "";
    if (outUid) saveAccountPrefs(outUid);
    if (sess && sess.access_token) {
      try { await fetch(SUPABASE_URL + "/auth/v1/logout", { method: "POST", headers: sbHeaders(sess.access_token) }); } catch (e) {}
    }
    setSessionUser(null, false);
    await clearLocalNotesStore();
    clearActiveAccountState();
    try { localStorage.removeItem(LS_LAST_UID); localStorage.removeItem(LS_CLOUD_AUTH); } catch (_e) {}
    var np0 = document.getElementById("notesPaper"); if (np0) np0.innerHTML = "";
    renderLibrary(); renderProfileUi();
    if (window.__lbRefreshResumePickers) window.__lbRefreshResumePickers();
    document.getElementById("authPass").value = "";
    state.emailMode = "signup"; toggleEmailMode();
    document.getElementById("authOverlay").classList.add("open");
    toast("Signed out cleanly.", "ok");
  };

  /* Profile & PFP Management */
  function loadProfile() {
    var def = { name: "", goal: "", email: "", phone: "", avatar: "" };
    try { return Object.assign(def, JSON.parse(localStorage.getItem(LS_PROFILE) || "{}")); } catch (e) { return def; }
  }
  function saveProfile(p) {
    try { localStorage.setItem(LS_PROFILE, JSON.stringify(p)); } catch (e) {}
    renderProfileUi();
  }
  function renderProfileUi() {
    var p = loadProfile();
    var sess = getSessionUser() || {};
    var dispName = p.name || sess.name || "Student";
    var init = (dispName.trim()[0] || "S").toUpperCase();

    var topAv = document.getElementById("topAvatarBtn");
    var profAv = document.getElementById("profAvatar");
    if (p.avatar) {
      topAv.innerHTML = '<img src="' + p.avatar + '" alt="Profile" />';
      profAv.innerHTML = '<img src="' + p.avatar + '" alt="Profile" />';
      document.getElementById("removePfpBtn").style.display = "inline-flex";
    } else {
      topAv.textContent = init; profAv.textContent = init;
      document.getElementById("removePfpBtn").style.display = "none";
    }
    document.getElementById("profNameTitle").textContent = dispName;
    document.getElementById("profSubTitle").textContent = p.goal || p.email || sess.email || "Personal study workspace";
    document.getElementById("profName").value = p.name || sess.name || "";
    document.getElementById("profGoal").value = p.goal || "";
    document.getElementById("profEmail").value = p.email || sess.email || "";
    document.getElementById("profPhone").value = p.phone || sess.phone || "";
    document.getElementById("statNotes").textContent = state.notes.length;
    document.getElementById("statPinned").textContent = state.notes.filter(function (x) { return !!x.pinned; }).length;
    document.getElementById("statCaps").textContent = state.capCount || 0;
  }
  window.saveProfileInfo = function () {
    var p = loadProfile();
    p.name = document.getElementById("profName").value.trim() || "Student";
    p.goal = document.getElementById("profGoal").value.trim();
    p.email = document.getElementById("profEmail").value.trim();
    p.phone = document.getElementById("profPhone").value.trim();
    saveProfile(p);
    syncProfileToCloud(p);
    haptic(); toast("Profile updated!", "ok");
  };
  function handlePfpFile(file) {
    if (!file) return;
    var r = new FileReader();
    r.onload = function (ev) {
      var img = new Image();
      img.onload = function () {
        var s = Math.min(img.width, img.height);
        var sx = Math.floor((img.width - s) / 2), sy = Math.floor((img.height - s) / 2);
        var c = document.createElement("canvas"); c.width = 256; c.height = 256;
        c.getContext("2d").drawImage(img, sx, sy, s, s, 0, 0, 256, 256);
        var p = loadProfile(); p.avatar = c.toDataURL("image/jpeg", 0.84);
        saveProfile(p); toast("Profile photo updated!", "ok");
      };
      img.src = ev.target.result;
    };
    r.readAsDataURL(file);
  }
  window.removeProfilePhoto = function () {
    var p = loadProfile(); p.avatar = ""; saveProfile(p); toast("Profile photo removed.", "ok");
  };

  /* 3-Step Setup Wizard */
  window.openWizard = function () {
    state.wizStep = 1;
    var cfg = loadCfg();
  if (cfg.geminiModel && /2\.(0|5)/i.test(cfg.geminiModel)) { cfg.geminiModel = "gemini-flash-lite-latest"; saveCfg(cfg); }
    document.getElementById("wizGroqBackup").value = cfg.groqKey || "";
    setWizProvider("gemini");
    renderWizStep();
    document.getElementById("wizOverlay").classList.add("open");
  };
  window.setWizProvider = function (p) {
    state.wizProvider = p;
    document.querySelectorAll("[data-wizprov]").forEach(function (b) { b.classList.toggle("active", b.dataset.wizprov === p); });
    var cfg = loadCfg(), box = document.getElementById("wizKeyBox"), msg = document.getElementById("wizKeyMsg");
    msg.textContent = "";
    if (p === "later") { box.style.display = "none"; return; }
    box.style.display = "block";
    var title = document.getElementById("wizKeyTitle"), help = document.getElementById("wizKeyHelp");
    var inp = document.getElementById("wizApiKey"), btn = document.getElementById("wizGetKeyBtn");
    if (p === "groq") {
      title.textContent = "Groq Free Key"; help.innerHTML = "1. Tap <b>Get Free Key</b> &rarr; sign in &rarr; create key.<br/>2. Paste below and tap <b>Verify</b>.";
      inp.value = cfg.groqKey || ""; btn.onclick = function () { openExternal("https://console.groq.com/keys"); };
    } else {
      title.textContent = "Google Gemini Free Key"; help.innerHTML = "1. Tap <b>Get Free Key</b> &rarr; sign in with Gmail &rarr; <b>Create API key</b>.<br/>2. Paste below and tap <b>Verify</b>.";
      inp.value = cfg.geminiKey || ""; btn.onclick = function () { openExternal("https://aistudio.google.com/api-keys"); };
    }
  };
  window.wizTestKey = async function () {
    var k = document.getElementById("wizApiKey").value.trim(), msg = document.getElementById("wizKeyMsg");
    if (!k) { msg.textContent = "Paste a key first."; msg.style.color = "#fda4af"; return; }
    msg.textContent = "Verifying..."; msg.style.color = "#94a3b8";
    try {
      var cfg = loadCfg();
      if (state.wizProvider === "groq") {
        var r = await fetch("https://api.groq.com/openai/v1/models", { headers: { "Authorization": "Bearer " + k } });
        if (!r.ok) throw new Error("Invalid key");
        cfg.groqKey = k; saveCfg(cfg); document.getElementById("setGroqKey").value = k;
        msg.textContent = "Connected!"; msg.style.color = "#34d399";
      } else {
        var models = await discoverGeminiModels(k, true);
        if (!models.length) throw new Error("No models available");
        cfg.geminiKey = k; cfg.geminiModel = models[0]; saveCfg(cfg);
        document.getElementById("setGeminiKey").value = k;
        msg.textContent = "Connected!"; msg.style.color = "#34d399";
      }
      haptic();
    } catch (e) { msg.textContent = "Could not verify key. Double-check and try again."; msg.style.color = "#fda4af"; }
  };
  window.setWizPreset = function (p) { if (typeof applyNotePreset === "function") applyNotePreset(p, true); else state.preset = p; };
  window.setWizMode = function (m) {
    document.querySelectorAll("[data-wizmode]").forEach(function (b) { b.classList.toggle("active", b.dataset.wizmode === m); });
    applyReadMode(m);
  };
  function renderWizStep() {
    document.getElementById("wizCounter").textContent = "Step " + state.wizStep + " of 3";
    [1, 2, 3].forEach(function (n) {
      document.getElementById("wizPane" + n).classList.toggle("active", n === state.wizStep);
      document.getElementById("wizPill" + n).classList.toggle("active", n === state.wizStep);
      document.getElementById("wizPill" + n).classList.toggle("done", n < state.wizStep);
    });
    document.getElementById("wizBackBtn").style.display = state.wizStep > 1 ? "inline-flex" : "none";
    document.getElementById("wizSkipBtn").style.display = state.wizStep === 1 ? "inline-flex" : "none";
    document.getElementById("wizNextBtn").textContent = state.wizStep === 3 ? "Start Studying" : "Continue ->";
    if (state.wizStep === 3) {
      var cfg = loadCfg();
      var rows = [
        ["Primary AI", cfg.geminiKey ? "Connected" : "Not set yet", !!cfg.geminiKey],
        ["Backup AI", cfg.groqKey ? "Connected" : "Optional", !!cfg.groqKey],
        ["Note Format", "Ink (" + (cfg.readMode === "light" ? "Light Paper" : "Dark Reading") + ")", true],
        ["Offline Storage", "Ready", true]
      ];
      document.getElementById("wizChecks").innerHTML = rows.map(function (rw) {
        return '<div class="check-row"><span>' + rw[0] + '</span><span class="' + (rw[2] ? "chk-ok" : "chk-soft") + '">' + rw[1] + '</span></div>';
      }).join("");
    }
  }
  window.wizNav = function (delta) {
    if (state.wizStep === 1 && delta > 0 && state.wizProvider !== "later") {
      var typed = document.getElementById("wizApiKey").value.trim(), cfg = loadCfg();
      if (typed && state.wizProvider === "groq") { cfg.groqKey = typed; document.getElementById("setGroqKey").value = typed; saveCfg(cfg); }
      if (typed && state.wizProvider === "gemini") { cfg.geminiKey = typed; document.getElementById("setGeminiKey").value = typed; saveCfg(cfg); }
    }
    if (state.wizStep === 2 && delta > 0) {
      var gb = document.getElementById("wizGroqBackup").value.trim();
      if (gb) { var c2 = loadCfg(); c2.groqKey = gb; document.getElementById("setGroqKey").value = gb; saveCfg(c2); }
    }
    if (delta > 0 && state.wizStep >= 3) { finishWizard(); return; }
    state.wizStep = Math.max(1, Math.min(3, state.wizStep + delta));
    renderWizStep();
  };
  window.finishWizard = function () {
    localStorage.setItem(LS_WIZ_DONE, "1");
    document.getElementById("wizOverlay").classList.remove("open");
    updateNoKeyBanner(); haptic(); toast("You're all set!", "ok");
  };

  /* 60s Visual Guide */
  var GUIDES = {
    gemini: {
      url: "https://aistudio.google.com/api-keys", label: "Open AI Studio",
      steps: [
        { u: "aistudio.google.com", t: "Step 1: Open Google AI Studio", d: "Tap Open AI Studio below and sign in with your Gmail.", h: '<div class="gd-mockbtn">Sign in with Google<span class="gd-cursor"></span></div>' },
        { u: "aistudio.google.com/api-keys", t: "Step 2: Create API Key", d: "Open API Keys from the menu and tap Create API key.", h: '<div class="gd-mockbtn">+ Create API key<span class="gd-cursor"></span></div>' },
        { u: "LectureBrain -> Profile", t: "Step 3: Paste & Verify", d: "Copy your free key, paste it in LectureBrain, and tap Verify.", h: '<div class="gd-mockinp">Key verified &amp; ready</div><div class="gd-mockbtn green">Connected</div>' }
      ]
    },
    groq: {
      url: "https://console.groq.com/keys", label: "Open Groq",
      steps: [
        { u: "console.groq.com/keys", t: "Step 1: Sign in to Groq", d: "Fast free backup AI plus speech transcription.", h: '<div class="gd-mockbtn">Continue with Google<span class="gd-cursor"></span></div>' },
        { u: "LectureBrain -> Profile", t: "Step 2: Save as Backup", d: "Create a key and paste it under Backup AI in Profile.", h: '<div class="gd-mockinp">Backup AI ready</div><div class="gd-mockbtn green">Saved</div>' }
      ]
    },
    login: {
      url: "https://lecturebrain.pages.dev", label: "Visit Website",
      steps: [
        { u: "LectureBrain", t: "Step 1: Sign In", d: "Sign in with Google, GitHub, or Email & Password — one account for both Android and PC.", h: '<div class="gd-mockbtn crimson">Create Account<span class="gd-cursor"></span></div>' },
        { u: "LectureBrain -> Home", t: "Step 2: Capture Live Lectures", d: "Tap Start Live Capture, watch YouTube or your class, and let Ink notes write automatically.", h: '<div class="gd-mockbtn crimson">Start Live Capture<span class="gd-cursor"></span></div>' },
        { u: "LectureBrain -> Notes", t: "Step 3: Study & Export PDF", d: "Quiz yourself, ask doubts about any chapter, or save a crisp A4 Ink PDF.", h: '<div class="gd-mockbtn green">Save A4 PDF</div>' }
      ]
    }
  };
  var gTab = "gemini", gIdx = 0, gTimer = null;
  function renderGuide() {
    var g = GUIDES[gTab] || GUIDES.gemini, st = g.steps[gIdx] || g.steps[0];
    document.querySelectorAll(".gd-tab").forEach(function (b) { b.classList.toggle("active", b.dataset.gdtab === gTab); });
    document.getElementById("gdUrl").textContent = st.u;
    document.getElementById("gdCanvas").innerHTML = st.h;
    document.getElementById("gdTitle").textContent = st.t;
    document.getElementById("gdDesc").textContent = st.d;
    var eb = document.getElementById("gdExtBtn"); eb.textContent = g.label; eb.onclick = function () { openExternal(g.url); };
    var dots = document.getElementById("gdDots"); dots.innerHTML = "";
    g.steps.forEach(function (_s, i) {
      var d = document.createElement("span"); d.className = "gd-pdot" + (i === gIdx ? " active" : "");
      d.onclick = function () { gIdx = i; restartGuideTimer(); renderGuide(); }; dots.appendChild(d);
    });
    document.getElementById("gdPrevBtn").style.visibility = gIdx > 0 ? "visible" : "hidden";
    document.getElementById("gdNextBtn").textContent = gIdx < g.steps.length - 1 ? "Next ->" : "Done";
  }
  function restartGuideTimer() {
    clearInterval(gTimer);
    gTimer = setInterval(function () {
      if (!document.getElementById("guideModal").classList.contains("open")) { clearInterval(gTimer); return; }
      gIdx = (gIdx + 1) % (GUIDES[gTab] || GUIDES.gemini).steps.length; renderGuide();
    }, 5200);
  }
  window.openSetupGuide = function (tab) {
    gTab = tab === "auto" ? (state.wizProvider === "groq" ? "groq" : "gemini") : (GUIDES[tab] ? tab : "gemini");
    gIdx = 0; document.getElementById("guideModal").classList.add("open"); renderGuide(); restartGuideTimer();
  };
  window.setGuideTab = function (t) { gTab = GUIDES[t] ? t : "gemini"; gIdx = 0; renderGuide(); restartGuideTimer(); };
  window.stepGuide = function (d) {
    var g = GUIDES[gTab] || GUIDES.gemini;
    if (d > 0 && gIdx >= g.steps.length - 1) { closeSetupGuide(); return; }
    gIdx = Math.max(0, Math.min(g.steps.length - 1, gIdx + d)); renderGuide(); restartGuideTimer();
  };
  window.closeSetupGuide = function () { clearInterval(gTimer); document.getElementById("guideModal").classList.remove("open"); };

  /* Config & Storage */
  function loadCfg() {
    var def = { geminiKey: "", geminiModel: "", groqKey: "", altUrl: "https://openrouter.ai/api/v1", altKey: "", altModel: "meta-llama/llama-3.3-70b-instruct:free", readMode: "dark" };
    try { return Object.assign(def, JSON.parse(localStorage.getItem(LS_CFG) || "{}")); } catch (e) { return def; }
  }
  function saveCfg(cfg) { try { localStorage.setItem(LS_CFG, JSON.stringify(cfg)); } catch (e) {} updateNoKeyBanner(); }
  function hasAnyKey(cfg) { return !!((cfg.geminiKey || "").trim() || (cfg.groqKey || "").trim() || (cfg.altKey || "").trim()); }
  function updateNoKeyBanner() { var b = document.getElementById("noKeyBanner"); if (b) b.style.display = hasAnyKey(loadCfg()) ? "none" : "block"; }

  function openDb() {
    return new Promise(function (resolve, reject) {
      if (!window.indexedDB) { reject(new Error("no idb")); return; }
      var req = indexedDB.open(DB_NAME, 1);
      req.onupgradeneeded = function (e) { if (!e.target.result.objectStoreNames.contains(DB_STORE)) e.target.result.createObjectStore(DB_STORE, { keyPath: "id" }); };
      req.onsuccess = function (e) { resolve(e.target.result); };
      req.onerror = function (e) { reject(e.target.error); };
    });
  }
  function loadAllNotes() {
    return openDb().then(function (db) {
      return new Promise(function (resolve) {
        var req = db.transaction(DB_STORE, "readonly").objectStore(DB_STORE).getAll();
        req.onsuccess = function () {
          resolve((req.result || []).sort(function (a, b) {
            if (!!b.pinned !== !!a.pinned) return b.pinned ? 1 : -1;
            return (b.updatedAt || 0) - (a.updatedAt || 0);
          }));
        };
        req.onerror = function () { resolve([]); };
      });
    }).catch(function () { try { return JSON.parse(localStorage.getItem(LS_NOTES) || "[]"); } catch (e) { return []; } });
  }
  function ensureNoteMeta(note) {
    if (!note) return note;
    if (typeof note.reviewStage !== "number") note.reviewStage = 0;
    if (!note.nextReviewAt) note.nextReviewAt = Date.now() + 86400000;
    return note;
  }
  function persistNote(note, skipCloud) {
    ensureNoteMeta(note);
    return openDb().then(function (db) {
      return new Promise(function (resolve) {
        var tx = db.transaction(DB_STORE, "readwrite"); tx.objectStore(DB_STORE).put(note);
        tx.oncomplete = function () { if (!skipCloud) pushNoteToCloud(note); resolve(true); };
        tx.onerror = function () { resolve(false); };
      });
    }).catch(function () {
      try { var l = state.notes.filter(function (x) { return x.id !== note.id; }); l.unshift(note); /* safe-ls-strip */ (function(arr){ try { var slim = (arr || []).map(function(x){ return Object.assign({}, x, { markdown: String(x.markdown || "").replace(/data:image\/[a-z0-9+.-]+;base64,[A-Za-z0-9+/=]{300,}/gi, ""), editedHtml: "" }); }); localStorage.setItem(LS_NOTES, JSON.stringify(slim)); } catch(_e){} })(l); } catch (e) {}
      if (!skipCloud) pushNoteToCloud(note);
      return true;
    });
  }

  var LS_DELETED = "lb_android_deleted_ids_v1";
  var LS_LAST_UID = "lb_android_last_uid_v1";
  function getDeletedIds() {
    try { var a = JSON.parse(localStorage.getItem(LS_DELETED) || "[]"); return Array.isArray(a) ? a : []; } catch (e) { return []; }
  }
  function addDeletedId(id) {
    if (!id) return;
    try {
      var a = getDeletedIds();
      if (a.indexOf(id) === -1) { a.push(id); localStorage.setItem(LS_DELETED, JSON.stringify(a.slice(-400))); }
    } catch (e) {}
  }
  function clearLocalNotesStore() {
    state.notes = []; state.currentId = "";
    try { localStorage.removeItem(LS_NOTES); } catch (e) {}
    return openDb().then(function (db) {
      return new Promise(function (resolve) {
        var tx = db.transaction(DB_STORE, "readwrite"); tx.objectStore(DB_STORE).clear();
        tx.oncomplete = function () { resolve(true); };
        tx.onerror = function () { resolve(false); };
      });
    }).catch(function () { return false; });
  }

  function removeNote(id, skipCloud) {
    if (!skipCloud) addDeletedId(id);
    return openDb().then(function (db) {
      return new Promise(function (resolve) {
        var tx = db.transaction(DB_STORE, "readwrite"); tx.objectStore(DB_STORE).delete(id);
        tx.oncomplete = function () { if (!skipCloud) deleteNoteFromCloud(id); resolve(true); };
      });
    }).catch(function () { if (!skipCloud) deleteNoteFromCloud(id); return true; });
  }

  /* Navigation & Reading Mode */
  window.toggleChaptersSidebar = function () {
    haptic();
    document.body.classList.toggle("chapters-open");
  };
  window.closeChaptersSidebar = function () {
    document.body.classList.remove("chapters-open");
  };
  window.switchTab = function (name) {
    haptic();
    ["Home", "Read", "Library", "Profile"].forEach(function (t) {
      var pane = document.getElementById("pane" + t); if (pane) pane.classList.toggle("active", t === name);
      var b = document.querySelector('.nav-btn[data-tab="' + t + '"]'); if (b) b.classList.toggle("active", t === name);
    });
    if (name === "Library" || name === "Read") renderLibrary();
    if (name === "Home") { pollCaptureStatus(); refreshCaptureSessions(); if (window.__lbRefreshResumePickers) window.__lbRefreshResumePickers(); }
    if (name === "Profile") renderProfileUi();
    if (name !== "Read") document.body.classList.remove("chapters-open");
    if (window.__lbShowCortexOnNotes) window.__lbShowCortexOnNotes(name === "Read");
    if (name === "Home" && window.__lbRefreshResumePickers) window.__lbRefreshResumePickers();
    window.scrollTo(0, 0);
  };
  window.fillSubject = function (s) {
    var q = document.getElementById("qcSubject"); if (q) q.value = s;
    var c = document.getElementById("capSubject"); if (c) c.value = s;
    haptic();
  };
  window.openQuickCap = function (mode) {
    var isVoice = mode === "voice";
    var isPdf = mode === "pdf";
    document.getElementById("qcTitle").textContent = isPdf ? "Import Class PDF" : (isVoice ? "Voice Note" : "Scan Photo");
    document.getElementById("qcHint").textContent = isPdf
      ? "Pick your coaching board notes PDF (up to 15 MB) to convert into clean Ink notes."
      : (isVoice
        ? "Record a live class (Hinglish supported) or pick an audio file to convert into clean Ink notes."
        : "Snap a whiteboard, slide, or textbook page to convert into clean Ink notes.");
    document.getElementById("qcPhotoBtns").style.display = (!isVoice && !isPdf && mode !== "share_text") ? "flex" : "none";
    document.getElementById("qcVoiceBtns").style.display = isVoice ? "flex" : "none";
    var pdfBtns = document.getElementById("qcPdfBtns"); if (pdfBtns) pdfBtns.style.display = isPdf ? "flex" : "none";
    document.getElementById("qcShareTextWrap").style.display = mode === "share_text" ? "block" : "none";
    if (mode === "share_text") {
      document.getElementById("qcTitle").textContent = "Shared Content";
      document.getElementById("qcHint").textContent = "Turn this shared content into structured Ink notes.";
      document.getElementById("qcPhotoBtns").style.display = "none";
      document.getElementById("qcVoiceBtns").style.display = "none";
    }
    var qcSubEl = document.getElementById("qcSubject");
    if (qcSubEl && /^lecturebrain$/i.test(qcSubEl.value.trim())) qcSubEl.value = "";
    var capSub = document.getElementById("capSubject").value.trim();
    if (capSub && !/^lecturebrain$/i.test(capSub) && qcSubEl && !qcSubEl.value.trim()) qcSubEl.value = capSub;
    document.getElementById("quickCapModal").classList.add("open");
  };
  window.closeQuickCap = function () {
    document.getElementById("quickCapModal").classList.remove("open");
  };
  function applyReadMode(mode) {
    var isLight = mode === "light";
    document.body.classList.toggle("paper-mode", isLight);
    var btn = document.getElementById("readModeBtn"); if (btn) btn.textContent = isLight ? "Dark" : "Light";
    if (window.LBAndroid && typeof window.LBAndroid.setSystemBarTheme === "function") {
      try { window.LBAndroid.setSystemBarTheme(isLight); } catch (e) {}
    }
    var cfg = loadCfg(); cfg.readMode = isLight ? "light" : "dark"; saveCfg(cfg);
  }
  window.toggleReadMode = function () {
    haptic();
    var next = document.body.classList.contains("paper-mode") ? "dark" : "light";
    applyReadMode(next);
    toast(next === "light" ? "Light paper reading" : "Dark reading mode", "ok");
  };

  /* Tools Sheet & Study Controls */
  window.openToolsSheet = function () {
    var cur = getCurrentNote();
    document.getElementById("awakeTileTitle").textContent = state.awake ? "Screen Awake: ON" : "Keep Screen On";
    document.getElementById("pinTileTitle").textContent = (cur && cur.pinned) ? "Unpin Chapter" : "Pin Chapter";
    document.getElementById("toolsSheet").classList.add("open");
  };
  window.closeToolsSheet = function () { document.getElementById("toolsSheet").classList.remove("open"); };
  window.adjustZoom = function (d) {
    state.zoom = Math.max(0.8, Math.min(3.0, Math.round((state.zoom + d) * 10) / 10));
    document.documentElement.style.setProperty("--note-scale", String(state.zoom));
    toast("Text size: " + Math.round(state.zoom * 100) + "%", "ok");
  };
  window.toggleAwake = function () {
    state.awake = !state.awake;
    if (window.LBAndroid && typeof window.LBAndroid.setKeepScreenOn === "function") window.LBAndroid.setKeepScreenOn(state.awake);
    toast(state.awake ? "Screen will stay awake" : "Normal sleep restored", "ok");
  };
  window.togglePinCurrent = async function () {
    var cur = getCurrentNote(); if (!cur) { toast("Open a chapter first.", "warn"); return; }
    cur.pinned = !cur.pinned; await persistNote(cur);
    state.notes = await loadAllNotes(); renderLibrary(); renderProfileUi();
    toast(cur.pinned ? "Pinned to top of Library" : "Unpinned", "ok");
  };
  function formatTimerClock(totalSec) {
    var s = Math.max(0, Math.floor(totalSec || 0));
    var h = Math.floor(s / 3600);
    var m = Math.floor((s % 3600) / 60);
    var r = s % 60;
    if (h > 0) return h + ":" + String(m).padStart(2, "0") + ":" + String(r).padStart(2, "0");
    return String(m).padStart(2, "0") + ":" + String(r).padStart(2, "0");
  }
  function updateTimerUi() {
    var clock = formatTimerClock(state.timerSec);
    var ro = document.getElementById("timerModalReadout");
    if (ro) ro.textContent = clock;
    var badge = document.getElementById("timerBadge");
    if (badge) {
      badge.style.display = state.timerActive ? "inline-flex" : "none";
      badge.textContent = (state.timerMode === "uptime" ? "UP " : "") + clock;
    }
    var sb = document.getElementById("timerStartBtn");
    if (sb) sb.textContent = state.timerRun ? "Pause" : (state.timerActive ? "Resume" : "Start");
    var rb = document.getElementById("timerRemoveBtn");
    if (rb) rb.style.display = state.timerActive ? "inline-flex" : "none";
    document.getElementById("tmTabDown").classList.toggle("active", state.timerMode === "countdown");
    document.getElementById("tmTabUp").classList.toggle("active", state.timerMode === "uptime");
    document.getElementById("timerDownPanel").style.display = state.timerMode === "countdown" ? "block" : "none";
    document.getElementById("timerUpPanel").style.display = state.timerMode === "uptime" ? "block" : "none";
    document.querySelectorAll("[data-tmmin]").forEach(function (c) {
      c.classList.toggle("active", parseInt(c.dataset.tmmin, 10) === state.timerCustomMin);
    });
  }
  window.openTimerModal = function () {
    updateTimerUi();
    document.getElementById("timerModal").classList.add("open");
  };
  window.closeTimerModal = function () {
    document.getElementById("timerModal").classList.remove("open");
  };
  window.setTimerMode = function (mode) {
    clearInterval(state.timerId); state.timerRun = false;
    state.timerMode = mode === "uptime" ? "uptime" : "countdown";
    state.timerSec = state.timerMode === "uptime" ? 0 : (state.timerCustomMin * 60);
    updateTimerUi();
  };
  window.setTimerPreset = function (mins) {
    clearInterval(state.timerId); state.timerRun = false;
    state.timerMode = "countdown";
    state.timerCustomMin = Math.max(1, Math.min(300, parseInt(mins, 10) || 25));
    state.timerSec = state.timerCustomMin * 60;
    document.getElementById("timerCustomMin").value = "";
    updateTimerUi();
  };
  window.applyCustomTimer = function () {
    var val = parseInt(document.getElementById("timerCustomMin").value.trim(), 10);
    if (!val || val < 1 || val > 300) { toast("Enter between 1 and 300 minutes.", "warn"); return; }
    setTimerPreset(val);
    toast("Timer set to " + val + " min", "ok");
  };
  window.toggleTimerRun = function () {
    haptic();
    if (state.timerRun) {
      clearInterval(state.timerId); state.timerRun = false;
      updateTimerUi(); toast("Timer paused", "warn"); return;
    }
    if (state.timerMode === "countdown" && state.timerSec <= 0) state.timerSec = state.timerCustomMin * 60;
    state.timerRun = true; state.timerActive = true;
    updateTimerUi();
    state.timerId = setInterval(function () {
      if (state.timerMode === "uptime") {
        state.timerSec++;
      } else {
        state.timerSec--;
        if (state.timerSec <= 0) {
          clearInterval(state.timerId); state.timerRun = false; state.timerSec = 0;
          haptic(); toast("Study timer finished! Take a short break.", "ok");
        }
      }
      updateTimerUi();
    }, 1000);
    closeTimerModal();
    toast(state.timerMode === "uptime" ? "Reading uptime started" : ("Timer started (" + formatTimerClock(state.timerSec) + ")"), "ok");
  };
  window.resetStudyTimer = function () {
    clearInterval(state.timerId); state.timerRun = false;
    state.timerSec = state.timerMode === "uptime" ? 0 : (state.timerCustomMin * 60);
    updateTimerUi(); toast("Timer reset", "ok");
  };
  window.removeStudyTimer = function () {
    clearInterval(state.timerId); state.timerRun = false; state.timerActive = false;
    state.timerSec = state.timerMode === "uptime" ? 0 : (state.timerCustomMin * 60);
    updateTimerUi(); closeTimerModal(); toast("Timer removed", "ok");
  };
  window.toggleFocusTimer = window.openTimerModal;
  window.toggleToc = function () {
    var box = document.getElementById("tocBox");
    var open = !box.classList.contains("show"); box.classList.toggle("show", open);
    if (!open) return;
    var hs = document.querySelectorAll("#notesPaper h1, #notesPaper h2, #notesPaper h3");
    if (!hs.length) { box.innerHTML = '<div class="hint">No headings in this note yet.</div>'; return; }
    box.innerHTML = "";
    hs.forEach(function (h) {
      var a = document.createElement("div"); a.className = "toc-link"; a.textContent = h.textContent;
      a.onclick = function () { h.scrollIntoView({ behavior: "smooth", block: "start" }); box.classList.remove("show"); };
      box.appendChild(a);
    });
  };
  window.toggleFind = function () {
    var fb = document.getElementById("findBar"); fb.classList.toggle("show");
    if (fb.classList.contains("show")) document.getElementById("findInput").focus(); else clearInNoteFind();
  };
  window.clearInNoteFind = function () {
    document.getElementById("findBar").classList.remove("show"); document.getElementById("findInput").value = "";
    var cur = getCurrentNote(); if (cur) renderNote(cur);
  };
  window.runInNoteFind = function () {
    var q = document.getElementById("findInput").value.trim(), cur = getCurrentNote(); if (!cur) return;
    renderNote(cur); if (!q || q.length < 2) return;
    var re = new RegExp("(" + q.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + ")", "ig");
    var walker = document.createTreeWalker(document.getElementById("notesPaper"), NodeFilter.SHOW_TEXT, null, false), nodes = [];
    while (walker.nextNode()) {
      var nd = walker.currentNode;
      if (nd.parentNode && !/katex|script|style/i.test(nd.parentNode.className + " " + nd.parentNode.tagName) && re.test(nd.nodeValue)) nodes.push(nd);
      re.lastIndex = 0;
    }
    nodes.forEach(function (nd) {
      var sp = document.createElement("span");
      sp.innerHTML = escHtml(nd.nodeValue).replace(re, '<mark class="lb-hit">$1</mark>');
      nd.parentNode.replaceChild(sp, nd);
    });
    var first = document.querySelector("#notesPaper mark.lb-hit");
    if (first) first.scrollIntoView({ behavior: "smooth", block: "center" });
  };
  /* Select-and-Highlight Engine (tracks selection across touch taps + toggles cleanly) */
  var _savedNoteRange = null;
  function rangeInsidePaper(range) {
    var paper = document.getElementById("notesPaper");
    if (!paper || !range || range.collapsed) return false;
    if (!paper.contains(range.commonAncestorContainer)) return false;
    var hdr = paper.querySelector(".doc-header");
    if (hdr && (hdr.contains(range.startContainer) || hdr.contains(range.endContainer))) return false;
    return String(range.toString() || "").trim().length > 0;
  }
  document.addEventListener("selectionchange", function () {
    try {
      var sel = window.getSelection();
      if (sel && sel.rangeCount > 0) {
        var r = sel.getRangeAt(0);
        if (rangeInsidePaper(r)) _savedNoteRange = r.cloneRange();
      }
    } catch (e) {}
  });
  function unwrapMarkEl(mark) {
    var p = mark.parentNode;
    if (!p) return;
    while (mark.firstChild) p.insertBefore(mark.firstChild, mark);
    p.removeChild(mark);
    p.normalize();
  }
  async function persistCurrentPaperHtml() {
    var note = getCurrentNote();
    var paper = document.getElementById("notesPaper");
    if (!note || !paper) return;
    var clone = paper.cloneNode(true);
    var hdr = clone.querySelector(".doc-header");
    if (hdr) hdr.remove();
    clone.querySelectorAll("[contenteditable]").forEach(function (el) { el.removeAttribute("contenteditable"); });
    clone.querySelectorAll("script, iframe, object, embed").forEach(function (el) { el.remove(); });
    note.editedHtml = clone.innerHTML.trim();
    var plainTxt = (clone.innerText || clone.textContent || "").trim();
    if (plainTxt) note.plainText = plainTxt;
    note.updatedAt = Date.now();
    await persistNote(note);
  }
  window.highlightSelectedText = async function () {
    var note = getCurrentNote();
    if (!note) { toast("Open a chapter first.", "warn"); return; }
    var paper = document.getElementById("notesPaper");
    var sel = window.getSelection();
    var range = null;
    if (sel && sel.rangeCount > 0 && rangeInsidePaper(sel.getRangeAt(0))) {
      range = sel.getRangeAt(0).cloneRange();
    } else if (_savedNoteRange && rangeInsidePaper(_savedNoteRange)) {
      range = _savedNoteRange.cloneRange();
    }
    if (!range) {
      toast("Select any text in your notes first, then tap Highlight.", "warn");
      return;
    }

    // If selection is already inside a highlight, toggle it off
    var anc = range.commonAncestorContainer;
    var ancEl = anc.nodeType === 1 ? anc : anc.parentNode;
    var existingMark = ancEl && ancEl.closest ? ancEl.closest("mark.lb-hl") : null;
    if (existingMark && paper.contains(existingMark)) {
      unwrapMarkEl(existingMark);
      _savedNoteRange = null;
      if (sel) try { sel.removeAllRanges(); } catch (e) {}
      await persistCurrentPaperHtml();
      haptic();
      toast("Highlight removed", "ok");
      return;
    }

    // Collect intersecting text nodes inside #notesPaper (handles cross-element & multi-line selection safely)
    var walker = document.createTreeWalker(paper, NodeFilter.SHOW_TEXT, null, false);
    var hits = [];
    while (walker.nextNode()) {
      var nd = walker.currentNode;
      if (!nd.nodeValue || !nd.nodeValue.trim()) continue;
      var par = nd.parentNode;
      if (!par || (par.closest && par.closest(".doc-header, .katex, svg, mark.lb-hl"))) continue;
      try {
        if (range.intersectsNode(nd)) hits.push(nd);
      } catch (e) {}
    }
    if (!hits.length) {
      toast("Select text inside the notes to highlight.", "warn");
      return;
    }

    var changed = false;
    hits.forEach(function (nd) {
      var startOff = (nd === range.startContainer) ? range.startOffset : 0;
      var endOff = (nd === range.endContainer) ? range.endOffset : nd.nodeValue.length;
      if (endOff <= startOff) return;
      var target = nd;
      if (startOff > 0) target = target.splitText(startOff);
      if (endOff - startOff < target.nodeValue.length) target.splitText(endOff - startOff);
      if (!target.nodeValue.trim()) return;
      var mk = document.createElement("mark");
      mk.className = "lb-hl";
      target.parentNode.insertBefore(mk, target);
      mk.appendChild(target);
      changed = true;
    });

    _savedNoteRange = null;
    if (sel) try { sel.removeAllRanges(); } catch (e) {}
    if (changed) {
      await persistCurrentPaperHtml();
      haptic();
      toast("Highlighted!", "ok");
    }
  };
  window.toggleEditNote = function () {
    var note = getCurrentNote(); if (!note) { toast("Open a chapter first.", "warn"); return; }
    if (state.editing) { saveVisualEditNote(); return; }
    clearInNoteFind();
    state.editing = true;
    var paper = document.getElementById("notesPaper");
    paper.contentEditable = "true";
    paper.classList.add("editing-live");
    var hdr = paper.querySelector(".doc-header");
    if (hdr) hdr.contentEditable = "false";
    paper.querySelectorAll(".katex, svg").forEach(function (el) { el.contentEditable = "false"; });
    document.getElementById("editToolbar").classList.add("show");
    document.getElementById("editSaveBtn").style.display = "inline-flex";
    paper.focus();
    toast("Tap anywhere on your notes to edit", "ok");
  };
  window.cancelEditNote = function () {
    state.editing = false;
    var paper = document.getElementById("notesPaper");
    paper.contentEditable = "false";
    paper.classList.remove("editing-live");
    document.getElementById("editToolbar").classList.remove("show");
    document.getElementById("editSaveBtn").style.display = "none";
    var note = getCurrentNote();
    if (note) renderNote(note);
    toast("Edit cancelled", "");
  };
  window.saveVisualEditNote = async function () {
    var note = getCurrentNote(); if (!note) return;
    state.editing = false;
    var paper = document.getElementById("notesPaper");
    paper.contentEditable = "false";
    paper.classList.remove("editing-live");
    document.getElementById("editToolbar").classList.remove("show");
    document.getElementById("editSaveBtn").style.display = "none";

    var clone = paper.cloneNode(true);
    var hdr = clone.querySelector(".doc-header");
    if (hdr) hdr.remove();
    clone.querySelectorAll("[contenteditable]").forEach(function (el) { el.removeAttribute("contenteditable"); });
    clone.querySelectorAll("script, iframe, object, embed").forEach(function (el) { el.remove(); });
    note.editedHtml = clone.innerHTML.trim();
    var plainTxt = (clone.innerText || clone.textContent || "").trim();
    if (plainTxt) note.plainText = plainTxt;
    note.updatedAt = Date.now();
    await persistNote(note);
    renderNote(note);
    haptic();
    toast("Changes saved!", "ok");
  };

  /* Ask AI Tutor (Higher-Reasoning Model + Full Knowledge + Formatted Markdown & KaTeX) */
  function renderAiChatHtml(mdText, el) {
    var html = "";
    if (window.marked) {
      try { html = typeof window.marked.parse === "function" ? window.marked.parse(mdText) : window.marked(mdText); }
      catch (e) { html = fallbackMarkdown(mdText); }
    } else { html = fallbackMarkdown(mdText); }
    el.innerHTML = html;
    el.querySelectorAll("script, iframe, object, embed").forEach(function (n) { n.remove(); });
    if (typeof window.renderMathInElement === "function") {
      try {
        window.renderMathInElement(el, {
          delimiters: [{ left: "$$", right: "$$", display: true }, { left: "$", right: "$", display: false }],
          throwOnError: false
        });
      } catch (e) {}
    }
  }
  async function callSmartTutorAi(promptText, extraParts) {
    var cfg = loadCfg();
    if (!hasAnyKey(cfg)) { openWizard(); throw new Error("Connect a free AI key first."); }
    if (cfg.geminiKey) {
      var k = cfg.geminiKey.trim();
      var discovered = [];
      try { discovered = await discoverGeminiModels(k, false); } catch (e) {}
      var pref = ["gemini-3-flash-preview", "gemini-3.1-pro-preview", "gemini-pro-latest", "gemma-4-31b-it", "gemini-flash-latest", "gemini-flash-lite-latest"];
      var cands = [];
      pref.forEach(function (m) {
        if (!discovered.length || discovered.indexOf(m) !== -1) cands.push(m);
      });
      discovered.forEach(function (m) {
        if (!/2\.(0|5)|customtools/i.test(m) && cands.indexOf(m) === -1 && cands.length < 8) cands.push(m);
      });
      for (var i = 0; i < cands.length; i++) {
        var m = cands[i];
        var ctrl = typeof AbortController !== "undefined" ? new AbortController() : null;
        var toId = ctrl ? setTimeout(function () { try { ctrl.abort(); } catch (e) {} }, 25000) : null;
        try {
          var resp = await fetch("https://generativelanguage.googleapis.com/v1beta/models/" + encodeURIComponent(m) + ":generateContent?key=" + encodeURIComponent(k), {
            method: "POST", headers: { "Content-Type": "application/json" },
            signal: ctrl ? ctrl.signal : undefined,
            body: JSON.stringify({ contents: [{ role: "user", parts: [{ text: promptText }].concat(extraParts || []) }], generationConfig: { temperature: 0.4 } })
          });
          if (toId) clearTimeout(toId);
          if (resp.ok) {
            var d = await resp.json();
            var cp = (d.candidates && d.candidates[0] && d.candidates[0].content && d.candidates[0].content.parts) || [];
            var t = cp.map(function (p) { return p.text || ""; }).join("").trim();
            if (t) return { text: t };
          } else if (resp.status === 401 || resp.status === 403) {
            throw new Error("Invalid Gemini key — check Profile");
          }
        } catch (fe) {
          if (toId) clearTimeout(toId);
          if (fe && /Invalid Gemini key/i.test(fe.message || "")) throw fe;
        }
      }
    }
    if (cfg.groqKey) {
      try { return await callOpenAiCompat("https://api.groq.com/openai/v1", cfg.groqKey, "llama-3.3-70b-versatile", promptText); } catch (e) {}
    }
    if (cfg.altKey && cfg.altUrl) {
      try { return await callOpenAiCompat(cfg.altUrl, cfg.altKey, cfg.altModel || "meta-llama/llama-3.3-70b-instruct:free", promptText); } catch (e) {}
    }
    throw new Error("Couldn't reach AI right now. Try again in a moment.");
  }
  window.openAskModal = function () {
    document.getElementById("askModal").classList.add("open");
    setTimeout(function () { document.getElementById("askInput").focus(); }, 100);
  };
  window.closeAskModal = function () { document.getElementById("askModal").classList.remove("open"); };
  var _askAnsMap = {};
  function handleAskImageFile(file) {
    if (!file) return;
    var r = new FileReader();
    r.onload = function (ev) {
      var img = new Image();
      img.onload = function () {
        var maxSide = 1280, w = img.width, h = img.height;
        if (w > maxSide || h > maxSide) { if (w >= h) { h = Math.round(h * maxSide / w); w = maxSide; } else { w = Math.round(w * maxSide / h); h = maxSide; } }
        var c = document.createElement("canvas"); c.width = w; c.height = h; c.getContext("2d").drawImage(img, 0, 0, w, h);
        state.askImgBase64 = c.toDataURL("image/jpeg", 0.84).split(",")[1] || "";
        state.askImgName = file.name || "doubt.jpg";
        document.getElementById("askAttachLabel").textContent = "Photo attached: " + state.askImgName;
        document.getElementById("askAttachChip").classList.add("show");
      };
      img.src = ev.target.result;
    };
    r.readAsDataURL(file);
  }
  window.clearAskImage = function () {
    state.askImgBase64 = ""; state.askImgName = "";
    var a1 = document.getElementById("askCamInput"); if (a1) a1.value = "";
    var a2 = document.getElementById("askImgInput"); if (a2) a2.value = "";
    var ch = document.getElementById("askAttachChip"); if (ch) ch.classList.remove("show");
  };
  var _askSeq = 0;
  window.saveAskAnswerToChapter = async function (ansId, btnEl) {
    var note = getCurrentNote();
    if (!note) { toast("Open a chapter first to save this solution.", "warn"); return; }
    var item = _askAnsMap[ansId]; if (!item) return;
    if (btnEl) { btnEl.disabled = true; btnEl.textContent = "Saving..."; }
    var blockMd = "\n\n### Solved Doubt: " + item.q + "\n" + item.a + "\n";
    note.markdown = (note.markdown || "") + blockMd;
    if (note.editedHtml && note.editedHtml.trim()) {
      var tmp = document.createElement("div");
      renderAiChatHtml(blockMd, tmp);
      note.editedHtml = note.editedHtml + tmp.innerHTML;
    }
    note.updatedAt = Date.now();
    await persistNote(note);
    renderNote(note);
    if (btnEl) { btnEl.textContent = "Saved ✓"; btnEl.disabled = false; }
    haptic();
    toast("Saved to " + note.chapter + "!", "ok");
  };
  window.sendAskQuestion = async function () {
    var note = getCurrentNote();
    var inp = document.getElementById("askInput"), q = inp.value.trim();
    var hasImg = !!state.askImgBase64;
    if (!q && !hasImg) return;
    var dispQ = q || "Solve this photo step-by-step";
    inp.value = "";
    var log = document.getElementById("askLog");
    var uDiv = document.createElement("div");
    uDiv.className = "chat-msg user";
    uDiv.textContent = (hasImg ? "[Photo] " : "") + dispQ;
    log.appendChild(uDiv);
    var waitId = "aw_" + Date.now() + "_" + (++_askSeq);
    var aDiv = document.createElement("div");
    aDiv.className = "chat-msg ai";
    aDiv.id = waitId;
    aDiv.textContent = "Thinking...";
    log.appendChild(aDiv);
    log.scrollTop = log.scrollHeight;
    var btn = document.getElementById("askSendBtn"); btn.disabled = true;
    var extras = hasImg ? [{ inlineData: { mimeType: "image/jpeg", data: state.askImgBase64 } }] : [];
    clearAskImage();
    try {
      var ctx = note ? ("Current study context: " + (note.subject || "Science") + " - " + (note.chapter || "") + ".\n") : "";
      var prompt = "You are Cortex, the AI Study Tutor & Mobile App Guide built into LectureBrain for Android.\nALLOWED SCOPE (STRICT — ONLY THESE TWO AREAS):\n1. ACADEMICS & STUDY: Answer ANY academic doubt across all subjects (Physics, Chemistry, Maths, Biology, CS/AI/ML, Engineering, Medicine, Economics, Commerce, History, Literature, Languages, competitive & board exams) — inside OR outside the current chapter notes. Explain concepts, derive formulas in LaTeX ($...$ or $$...$$), solve attached numerical/diagram photos step-by-step, and clarify diagrams clearly.\n2. HOW TO USE LECTUREBRAIN (ANDROID MOBILE ONLY — give concise mobile steps only; NEVER list Windows PC steps unless the user explicitly asks about PC):\n   - Live Lecture Capture: On Home, enter Subject & Chapter and tap Start Live Capture; automatically skips ads, sponsor plugs, and repeated teacher explanations.\n   - Resume Chapter & Coaching App Lecture Fusion: On Home, pick an existing chapter in 'Chapter Save Mode' to continue Part 2/3 into the same note, or tap 'Fuse Teacher PDF into Selected Chapter' to merge a coaching board PDF with recorded Hinglish audio.\n   - Quick Capture (Scan Photo / Voice / PDF): On Home -> Quick Capture, snap a photo or pick multiple photos from Gallery at once, record voice, or import a PDF to generate deduplicated Ink notes.\n   - Smart Diagram Studio & Own Image: In the Notes tab, tap 'Diagram' on the top bar to generate Biology/Anatomy figures, Cycles, Neural Networks, ML Pipelines, or upload your own photo from Gallery/Camera.\n   - Floating Ask Cortex: Tap the draggable Cortex avatar on the Notes screen (move it anywhere) to ask doubts or attach a camera/gallery photo, and tap '+ Save to Chapter' on any reply to save it into your notes.\n   - Reader & Study Suite: Two-finger Pinch-to-Zoom up to 300% on notes and diagrams (double-tap to reset), Highlight, Save A4 PDF, Tools -> Formula Vault, Mistake Notebook & 1-3-7-21 Revision Radar, Walk Mode, Study Timer, Quiz/Flashcards, Library permanent delete, Account Isolation, Cloud Sync, and Profile -> Check for Updates.\nOFF-TOPIC GUARDRAIL (MANDATORY):\n- If the user asks anything unrelated to academics/studying or using LectureBrain (casual chitchat, gossip, movies/games, dating/personal advice, jokes, random stories, news, politics, or non-study tasks), DO NOT answer it. Reply in ONE polite sentence only:\n  'I am Cortex, LectureBrain's academic tutor and app guide — I can only help with study doubts, diagrams, numericals, or how to use LectureBrain.'\n"
        + "Answer directly from your complete subject knowledge (do NOT restrict yourself only to chapter notes).\n"
        + ctx
        + "For academic questions, show clear step-by-step reasoning, short bullets, exact formulas in LaTeX ($...$), and a clean final answer.\n\nQuestion: " + dispQ;
      var res = await callSmartTutorAi(prompt, extras);
      renderAiChatHtml(res.text, aDiv);
      _askAnsMap[waitId] = { q: dispQ, a: res.text };
      var sb = document.createElement("button");
      sb.type = "button"; sb.className = "btn sm ghost save-chap-btn";
      sb.textContent = "+ Save to Chapter";
      sb.onclick = function () { saveAskAnswerToChapter(waitId, sb); };
      aDiv.appendChild(sb);
    } catch (e) {
      aDiv.textContent = (e && e.message) || "Couldn't answer right now.";
    } finally {
      btn.disabled = false; log.scrollTop = log.scrollHeight;
    }
  };

  /* Diagrams */
  window.openDiagramModal = function () {
    var grid = document.getElementById("diagGrid");
    if (!DIAGRAMS.length) grid.innerHTML = '<div class="hint" style="grid-column:1/-1;">No diagrams found.</div>';
    else {
      grid.innerHTML = DIAGRAMS.map(function (p) {
        var name = p.split("/").pop().replace(/\.svg$/i, "").replace(/[_-]+/g, " ");
        return '<div class="diag-card" data-svg="' + escHtml(p) + '"><img src="' + escHtml(p) + '" alt="' + escHtml(name) + '" /><div>' + escHtml(name) + '</div></div>';
      }).join("");
      grid.querySelectorAll(".diag-card").forEach(function (card) { card.onclick = function () { insertDiagramIntoNote(card.dataset.svg); }; });
    }
    document.getElementById("diagModal").classList.add("open");
  };
  window.closeDiagramModal = function () { document.getElementById("diagModal").classList.remove("open"); };
  function insertDiagramIntoNote(svgPath) {
    closeDiagramModal();
    var mdAdd = "\n\n![" + svgPath.split("/").pop().replace(/\.svg$/i, "") + "](" + svgPath + ")\n";
    var cur = getCurrentNote();
    if (cur) { cur.markdown = (cur.markdown || "") + mdAdd; if (cur.editedHtml) cur.editedHtml += '<p><img src="' + escHtml(svgPath) + '" /></p>'; cur.updatedAt = Date.now(); persistNote(cur); renderNote(cur); switchTab("Read"); toast("Diagram added", "ok"); }
    else { toast("Open a chapter first to insert a diagram.", "warn"); }
  }

  /* Markdown & KaTeX Renderer */
  function fallbackMarkdown(md) {
    var lines = String(md || "").replace(/\r\n/g, "\n").split("\n"), html = [], inUl = false, i = 0;
    function inline(t) { return escHtml(t).replace(/\*\*([^*]+)\*\*/g, "<strong>$1</strong>").replace(/(?<!\*)\*([^*]+)\*(?!\*)/g, "<em>$1</em>").replace(/`([^`]+)`/g, "<code>$1</code>"); }
    function closeUl() { if (inUl) { html.push("</ul>"); inUl = false; } }
    while (i < lines.length) {
      var s = lines[i].trim();
      if (!s) { closeUl(); i++; continue; }
      if (/^!\[[^\]]*\]\(([^)]+)\)$/.test(s)) { closeUl(); var mm = s.match(/^!\[([^\]]*)\]\(([^)]+)\)$/); html.push('<p><img src="' + escHtml(mm[2]) + '" alt="' + escHtml(mm[1]) + '" /></p>'); i++; continue; }
      if (s.indexOf("|") === 0 && s.indexOf("|", 1) > 0) {
        closeUl(); var rows = [];
        while (i < lines.length && lines[i].trim().indexOf("|") === 0) { rows.push(lines[i].trim()); i++; }
        var tbl = "<table>";
        rows.forEach(function (rl, idx) {
          var cs = rl.replace(/^\||\|$/g, "").split("|").map(function (c) { return c.trim(); });
          if (cs.every(function (c) { return /^:?-{2,}:?$/.test(c); })) return;
          var tg = idx === 0 ? "th" : "td";
          tbl += "<tr>" + cs.map(function (c) { return "<" + tg + ">" + inline(c) + "</" + tg + ">"; }).join("") + "</tr>";
        });
        html.push(tbl + "</table>"); continue;
      }
      if (s.indexOf("# ") === 0) { closeUl(); html.push("<h1>" + inline(s.slice(2)) + "</h1>"); i++; continue; }
      if (s.indexOf("## ") === 0) { closeUl(); html.push("<h2>" + inline(s.slice(3)) + "</h2>"); i++; continue; }
      if (s.indexOf("### ") === 0) { closeUl(); html.push("<h3>" + inline(s.slice(4)) + "</h3>"); i++; continue; }
      if (s.indexOf("> ") === 0) { closeUl(); html.push("<blockquote>" + inline(s.slice(2).replace(/^\[!(KEY|TRAP|NOTE|BRAIN)\]\s*/i, "")) + "</blockquote>"); i++; continue; }
      if (/^[-*]\s+/.test(s)) { if (!inUl) { html.push("<ul>"); inUl = true; } html.push("<li>" + inline(s.replace(/^[-*]\s+/, "")) + "</li>"); i++; continue; }
      closeUl(); html.push("<p>" + inline(s) + "</p>"); i++;
    }
    closeUl(); return html.join("\n");
  }
  function renderNote(note) {
    var box = document.getElementById("notesPaper");
    if (!note) {
      box.innerHTML = '<div class="empty-state">No chapter open yet. Start a live capture or create notes on Home.</div>';
      document.getElementById("restoreBtn").style.display = "none"; return;
    }
    state.currentId = note.id;
    if (state.editing) {
      state.editing = false;
      box.contentEditable = "false";
      box.classList.remove("editing-live");
      var etb = document.getElementById("editToolbar"); if (etb) etb.classList.remove("show");
      var esb = document.getElementById("editSaveBtn"); if (esb) esb.style.display = "none";
    }
    var rawHtml = "";
    if (note.editedHtml && note.editedHtml.trim()) {
      rawHtml = note.editedHtml;
    } else {
      var md = String(note.markdown || "");
      if (window.marked) { try { rawHtml = typeof window.marked.parse === "function" ? window.marked.parse(md) : window.marked(md); } catch (e) { rawHtml = fallbackMarkdown(md); } }
      else rawHtml = fallbackMarkdown(md);
    }
    box.innerHTML = '<div class="doc-header"><div class="doc-subject">' + escHtml(note.subject || "Study Notes") + '</div><div class="doc-chapter">' + escHtml(note.chapter || "Chapter Notes") + '</div></div>' + rawHtml;
    box.querySelectorAll("script, iframe, object, embed").forEach(function (el) { el.remove(); });
    box.querySelectorAll("blockquote").forEach(function (bq) {
      bq.innerHTML = bq.innerHTML.replace(/\[!(KEY|TRAP|NOTE|BRAIN)\]\s*/ig, function (_m, tag) {
        var lbl = { KEY: "Key Point:", TRAP: "Exam Trap:", NOTE: "Note:", BRAIN: "Insight:" }[String(tag).toUpperCase()] || "Key Point:";
        return '<span class="callout-tag">' + lbl + '</span>';
      });
    });
    box.querySelectorAll("img").forEach(function (img) {
      var src = img.getAttribute("src") || "";
      if (/\.svg$/i.test(src) && src.indexOf("diagram_packs/") === 0) {
        fetch(src).then(function (r) { return r.ok ? r.text() : ""; }).then(function (svgTxt) {
          if (svgTxt && svgTxt.indexOf("<svg") !== -1) {
            var wrap = document.createElement("div"); wrap.innerHTML = svgTxt;
            var svgEl = wrap.querySelector("svg"); if (svgEl) img.replaceWith(svgEl);
          }
        }).catch(function () {});
      }
    });
    if (typeof window.renderMathInElement === "function") {
      try { window.renderMathInElement(box, { delimiters: [{ left: "$$", right: "$$", display: true }, { left: "$", right: "$", display: false }], throwOnError: false }); } catch (e) {}
    }
    document.getElementById("restoreBtn").style.display = note.backupMarkdown ? "inline-flex" : "none";
  }
  function getCurrentNote() { return state.notes.find(function (x) { return x.id === state.currentId; }) || null; }

  /* Dedicated True Fixed-A4 Ink PDF Export (Identical Crisp Layout on Every Phone & Tablet) */
  window.exportA4Pdf = async function () {
    var note = getCurrentNote(); if (!note) { toast("Open a chapter first.", "warn"); return; }
    if (state.editing) await saveVisualEditNote(); var paperHtml = document.getElementById("notesPaper").innerHTML;
    var title = (note.subject + " - " + note.chapter).replace(/[^A-Za-z0-9 _-]+/g, "").trim() || "LectureBrain_Notes";
    var fullHtml = '<!DOCTYPE html><html><head><meta charset="utf-8" />' + PRINT_HEAD_ASSETS + '<style>'
      + '@page { size: A4 portrait; margin: 13mm 14mm; }'
      + '* { box-sizing: border-box; -webkit-print-color-adjust: exact !important; print-color-adjust: exact !important; }'
      + 'html, body { margin: 0; padding: 0; background: #ffffff; color: #111827; width: 100%; }'
      + '.sheet { width: 100%; max-width: 182mm; margin: 0 auto; font-family: "LBHandwritten", "Noto Sans", system-ui, Roboto, sans-serif; font-size: 11.4pt; line-height: 1.46; color: #111827; }'
      + '.katex { font-family: KaTeX_Main, "Times New Roman", serif !important; font-size: 0.94em !important; } .katex-mathml{position:absolute;clip:rect(1px,1px,1px,1px);width:1px;height:1px;overflow:hidden;}'
      + '.doc-header { border-bottom: 2px solid #dc2626; padding-bottom: 6px; margin-bottom: 12px; }'
      + '.doc-subject { display: inline-block; padding: 2px 9px; border-radius: 99px; font-family: system-ui, sans-serif; font-size: 8.5pt; font-weight: 800; text-transform: uppercase; color: #dc2626; background: #fef2f2; border: 1px solid #fca5a5; }'
      + '.doc-chapter { font-size: 18pt; font-weight: 700; margin-top: 4px; color: #111827; }'
      + 'h1, h2, h3 { color: #5b21b6; border-bottom: 1.4px solid #7c3aed; padding-bottom: 2px; margin: 12px 0 6px; font-size: 13pt; break-after: avoid; page-break-after: avoid; }'
      + 'p { margin: 4px 0 7px; }'
      + 'ul { list-style: none; padding-left: 4px; margin: 5px 0 8px; }'
      + 'ul > li { position: relative; padding-left: 13px; margin: 3px 0; break-inside: avoid; }'
      + 'ul > li::before { content: "* "; position: absolute; left: 0; color: #dc2626; font-weight: 700; }'
      + 'ul > li > strong:first-child { color: #dc2626; }'
      + 'ul > li > strong:first-child::after { content: " -> "; }'
      + 'em { font-style: normal; text-decoration: underline; font-weight: 700; } mark.lb-hl { background: #fef08a; color: #111827; padding: 0 2px; border-radius: 3px; }'
      + 'blockquote { margin: 8px 0; padding: 7px 10px; border-radius: 6px; background: #fefce8; border: 1.2px solid #1f2937; border-left: 4px solid #dc2626; break-inside: avoid; } .callout-tag { font-family: system-ui, sans-serif; font-size: 9pt; font-weight: 800; color: #dc2626; margin-right: 5px; text-transform: uppercase; }'
      + 'table { width: 100%; border-collapse: collapse; margin: 9px 0; font-size: 10.2pt; break-inside: avoid; }'
      + 'th, td { border: 1.2px solid #1f2937; padding: 5px 7px; text-align: left; vertical-align: top; color: #111827; }'
      + 'th { text-align: center; font-weight: 700; }'
      + 'table:nth-of-type(odd) th:nth-child(1) { background: #fef9c3; color: #6b21a8; }'
      + 'table:nth-of-type(odd) th:nth-child(2) { background: #e0f2fe; color: #6b21a8; }'
      + 'table:nth-of-type(even) th:nth-child(1) { background: #ffedd5; }'
      + 'table:nth-of-type(even) th:nth-child(2) { background: #ecfccb; }'
      + 'svg, img { max-width: 100%; max-height: 85mm; height: auto; display: block; margin: 8px auto; break-inside: avoid; }'
      + '.pdf-foot { margin-top: 16mm; padding-top: 4mm; border-top: 0.6px solid #cbd5e1; text-align: center; font-family: system-ui, sans-serif; font-size: 8pt; color: #64748b; }'
      + '</style></head><body><div class="sheet">' + paperHtml + '<div class="pdf-foot">Crafted with LectureBrain &bull; lecturebrain.pages.dev</div></div></body></html>';

    if (window.LBAndroid && typeof window.LBAndroid.printA4Html === "function") {
      window.LBAndroid.printA4Html(title, fullHtml);
      toast("Select 'Save as PDF' (A4 ready)", "ok");
    } else { window.print(); }
  };

  /* Attachments & Share Target */
  function showAttach(label) { document.getElementById("attachLabel").textContent = label; document.getElementById("attachPreview").classList.add("show"); }
  window.clearAttachment = function () {
    state.attachImages = [];
    state.attachType = ""; state.attachName = ""; state.attachMime = ""; state.attachBase64 = ""; state.attachBlob = null;
    document.getElementById("imgInput").value = ""; document.getElementById("camInput").value = ""; document.getElementById("audInput").value = ""; var pi = document.getElementById("pdfInput"); if (pi) pi.value = "";
    document.getElementById("attachPreview").classList.remove("show");
  };
  function compressScanPhoto(file, isBatch) {
    return new Promise(function (resolve) {
      var r = new FileReader();
      r.onerror = function () { resolve(null); };
      r.onload = function (ev) {
        var img = new Image();
        img.onerror = function () { resolve(null); };
        img.onload = function () {
          var maxSide = isBatch ? 1040 : 1280, w = img.width, h = img.height;
          if (w > maxSide || h > maxSide) {
            if (w >= h) { h = Math.round(h * maxSide / w); w = maxSide; }
            else { w = Math.round(w * maxSide / h); h = maxSide; }
          }
          var c = document.createElement("canvas"); c.width = w; c.height = h;
          var ctx = c.getContext("2d"); ctx.fillStyle = "#ffffff"; ctx.fillRect(0, 0, w, h);
          ctx.drawImage(img, 0, 0, w, h);
          var b64 = c.toDataURL("image/jpeg", isBatch ? 0.74 : 0.82).split(",")[1] || "";
          c.width = 1; c.height = 1;
          resolve(b64 ? { name: file.name || "slide.jpg", data: b64 } : null);
        };
        img.src = ev.target.result;
      };
      r.readAsDataURL(file);
    });
  }
  async function handleImageFiles(fileList) {
    var arr = Array.prototype.slice.call(fileList || []).filter(Boolean);
    if (!arr.length) return;
    if (state.attachType !== "image") state.attachImages = [];
    var remaining = 100 - state.attachImages.length;
    if (remaining <= 0 || arr.length > remaining) {
      try { alert("You can add up to 100 images."); } catch (_ae) { toast("You can add up to 100 images.", "warn"); }
      if (remaining <= 0) return;
      arr = arr.slice(0, remaining);
    }
    var isBatch = (state.attachImages.length + arr.length) > 1;
    showAttach("Preparing " + arr.length + " photo(s)...");
    for (var i = 0; i < arr.length; i++) {
      var item = await compressScanPhoto(arr[i], isBatch);
      if (item) state.attachImages.push(item);
      if (arr.length > 5 && ((i + 1) % 5 === 0 || i === arr.length - 1)) {
        showAttach("Prepared " + (i + 1) + " of " + arr.length + " photos...");
      }
    }
    if (!state.attachImages.length) { toast("Could not read selected photo(s).", "warn"); return; }
    state.attachType = "image";
    state.attachMime = "image/jpeg";
    state.attachBlob = null;
    state.attachName = state.attachImages.length === 1 ? state.attachImages[0].name : (state.attachImages.length + " photos");
    state.attachBase64 = state.attachImages[0].data;
    showAttach(state.attachImages.length === 1
      ? ("Photo ready: " + state.attachName)
      : (state.attachImages.length + " photos ready"));
  }
  function handleImageFile(file) {
    if (file) handleImageFiles([file]);
  }
  function handlePdfFile(file) {
    if (!file) return;
    if (file.size > 15 * 1024 * 1024) { toast("Keep PDF under 15 MB.", "warn"); return; }
    var r = new FileReader();
    r.onload = function (ev) {
      state.attachType = "pdf";
      state.attachName = file.name || "class_notes.pdf";
      state.attachMime = "application/pdf";
      state.attachBase64 = String(ev.target.result || "").split(",")[1] || "";
      state.attachBlob = null;
      if (!document.getElementById("qcChapter").value.trim()) {
        document.getElementById("qcChapter").value = state.attachName.replace(/\.pdf$/i, "").replace(/[_-]+/g, " ").trim();
      }
      showAttach("PDF ready: " + state.attachName);
    };
    r.readAsDataURL(file);
  }
  function handleAudioFile(file) {
    if (!file) return;
    if (file.size > 16 * 1024 * 1024) { toast("Keep audio under 16 MB.", "warn"); return; }
    var r = new FileReader();
    r.onload = function (ev) {
      state.attachType = "audio"; state.attachName = file.name || "audio"; state.attachMime = file.type || "audio/mp4";
      state.attachBase64 = String(ev.target.result || "").split(",")[1] || ""; state.attachBlob = file;
      showAttach("Audio ready: " + state.attachName);
    };
    r.readAsDataURL(file);
  }
  window.toggleMicRecord = async function () {
    var btn = document.getElementById("recBtn");
    if (state.recording && state.mediaRecorder) { state.mediaRecorder.stop(); return; }
    if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) { toast("Pick an audio file or use Live Capture.", "warn"); return; }
    try {
      var stream = await navigator.mediaDevices.getUserMedia({ audio: true });
      var rec = new MediaRecorder(stream); state.recChunks = []; state.mediaRecorder = rec; state.recording = true;
      btn.innerHTML = '<span class="rec-dot"></span> Stop';
      rec.ondataavailable = function (ev) { if (ev.data && ev.data.size > 0) state.recChunks.push(ev.data); };
      rec.onstop = function () {
        stream.getTracks().forEach(function (t) { t.stop(); }); state.recording = false; btn.textContent = "Mic";
        var blob = new Blob(state.recChunks, { type: rec.mimeType || "audio/webm" });
        handleAudioFile(new File([blob], "voice_note.webm", { type: blob.type }));
      };
      rec.start(); toast("Recording... tap Stop when finished.", "ok");
    } catch (e) { state.recording = false; btn.textContent = "Mic"; toast("Allow Microphone permission.", "warn"); }
  };
  window.__lbOnShareIntent = function (payload) {
    if (!payload) return;
    switchTab("Home");
    if (payload.text) {
      document.getElementById("qcShareText").value = payload.text;
      openQuickCap("share_text");
      toast("Shared text ready!", "ok");
    } else if (payload.imageBase64) {
      state.attachType = "image"; state.attachName = "shared_photo.jpg"; state.attachMime = "image/jpeg";
      state.attachBase64 = payload.imageBase64; showAttach("Shared photo attached");
      openQuickCap("photo");
      toast("Shared photo ready!", "ok");
    }
  };

  /* Dynamic Model Discovery (Permanently Fixes 404 Errors!) + Auto-Failover */
  async function discoverGeminiModels(key, force) {
    if (!force && state.liveModelsKey === key && state.liveModelsCache.length) return state.liveModelsCache;
    var r = await fetch("https://generativelanguage.googleapis.com/v1beta/models?key=" + encodeURIComponent(key));
    if (!r.ok) throw new Error("Couldn't verify Gemini key");
    var j = await r.json();
    var list = (j.models || []).filter(function (m) {
      var nm = String(m.name || "").replace(/^models\//, "");
      var meth = m.supportedGenerationMethods || [];
      return meth.indexOf("generateContent") !== -1 && !/embedding|imagen|tts|aqa|veo|lyria|robotics|computer-use|image-generation|customtools/i.test(nm);
    }).map(function (m) { return String(m.name || "").replace(/^models\//, ""); });
    list.sort(function (a, b) {
      var rk = function (x) {
        var l = x.toLowerCase();
        if (l === "gemini-flash-lite-latest" || l.indexOf("3.5-flash-lite") !== -1) return 0;
        if (l.indexOf("3.5-flash") !== -1 || l.indexOf("3-flash") !== -1) return 1;
        if (l === "gemini-flash-latest") return 2;
        if (l.indexOf("gemma-4") === 0 || l === "gemini-pro-latest" || l.indexOf("3.1-pro") !== -1) return 3;
        if (l.indexOf("2.5") !== -1 || l.indexOf("2.0") !== -1) return 9;
        return 4;
      };
      var d = rk(a) - rk(b);
      return d !== 0 ? d : b.localeCompare(a);
    });
    state.liveModelsKey = key; state.liveModelsCache = list;
    return list;
  }

  window.saveAndTestGemini = async function () {
    var k = document.getElementById("setGeminiKey").value.trim();
    if (!k) { toast("Paste your Gemini key first.", "warn"); return; }
    var cfg = loadCfg(); cfg.geminiKey = k; saveCfg(cfg);
    document.getElementById("geminiStatus").textContent = "Checking connection...";
    try {
      var models = await discoverGeminiModels(k, true);
      if (!models.length) throw new Error("No available models");
      cfg.geminiModel = models[0]; saveCfg(cfg);
      document.getElementById("geminiStatus").textContent = "Connected and ready!";
      haptic(); toast("Gemini connected!", "ok");
    } catch (e) {
      document.getElementById("geminiStatus").textContent = "Could not verify key. Check your key and internet.";
      toast("Key check failed", "warn");
    }
  };
  window.fillAltProvider = function (url, model) {
    document.getElementById("setAltUrl").value = url; document.getElementById("setAltModel").value = model;
    toast("Backup provider selected — paste your key and save.", "ok");
  };
  window.saveBackups = function () {
    var cfg = loadCfg();
    cfg.groqKey = document.getElementById("setGroqKey").value.trim();
    cfg.altUrl = document.getElementById("setAltUrl").value.trim().replace(/\/+$/, "");
    cfg.altKey = document.getElementById("setAltKey").value.trim();
    cfg.altModel = document.getElementById("setAltModel").value.trim();
    saveCfg(cfg); haptic(); toast("Backup AI saved!", "ok");
  };

  async function callGemini(cfg, promptText, extraParts) {
    var k = (cfg.geminiKey || "").trim(); if (!k) throw new Error("Connect Gemini in Profile");
    var discovered = [];
    try { discovered = await discoverGeminiModels(k, false); } catch (e) {}
    var cands = ["gemini-flash-lite-latest", "gemini-flash-latest"];
    if (cfg.geminiModel && !/2\.(0|5)|3\.5/i.test(cfg.geminiModel) && cands.indexOf(cfg.geminiModel) === -1) cands.splice(1, 0, cfg.geminiModel);
    discovered.forEach(function (m) {
      if (/2\.(0|5)|3\.5|customtools/i.test(m)) return;
      if (cands.indexOf(m) === -1 && cands.length < 8) cands.push(m);
    });

    var parts = [{ text: promptText }]; (extraParts || []).forEach(function (p) { parts.push(p); });
    var lastErr = "Could not reach Gemini — check internet";
    for (var i = 0; i < cands.length; i++) {
      var m = cands[i];
      for (var att = 0; att < 2; att++) {
        var ctrl = typeof AbortController !== "undefined" ? new AbortController() : null;
        var toId = ctrl ? setTimeout(function () { try { ctrl.abort(); } catch (e) {} }, 55000) : null;
        try {
          var resp = await fetch("https://generativelanguage.googleapis.com/v1beta/models/" + encodeURIComponent(m) + ":generateContent?key=" + encodeURIComponent(k), {
            method: "POST", headers: { "Content-Type": "application/json" },
            signal: ctrl ? ctrl.signal : undefined,
            body: JSON.stringify({ contents: [{ role: "user", parts: parts }], generationConfig: { temperature: 0.3 } })
          });
          if (toId) clearTimeout(toId);
          if (resp.ok) {
            var d = await resp.json();
            var cp = (d.candidates && d.candidates[0] && d.candidates[0].content && d.candidates[0].content.parts) || [];
            var t = cp.map(function (p) { return p.text || ""; }).join("").trim();
            if (t) {
              if (cfg.geminiModel !== m) { cfg.geminiModel = m; saveCfg(cfg); }
              return { text: t };
            }
            lastErr = "AI returned an empty response — trying backup model";
            break;
          } else {
            if (resp.status === 401 || resp.status === 403) throw new Error("Invalid Gemini key — check Profile");
            if (resp.status === 429 || resp.status >= 500) {
              lastErr = resp.status === 429 ? "High AI traffic — retrying..." : ("AI busy (HTTP " + resp.status + ")");
              if (att === 0) {
                var waitMs = 1400 + Math.floor(Math.random() * 650);
                await new Promise(function (r) { setTimeout(r, waitMs); });
                continue;
              }
              break;
            }
            if (resp.status !== 404) lastErr = "AI busy (HTTP " + resp.status + ")";
            break;
          }
        } catch (fe) {
          if (toId) clearTimeout(toId);
          if (fe && /Invalid Gemini key/i.test(fe.message || "")) throw fe;
          lastErr = (fe && fe.name === "AbortError") ? "AI timed out — retrying backup model" : "Network hiccup — retrying";
          if (att === 0) {
            await new Promise(function (r) { setTimeout(r, 1200 + Math.floor(Math.random() * 450)); });
            continue;
          }
        }
      }
    }
    throw new Error(lastErr);
  }

  async function callOpenAiCompat(baseUrl, apiKey, model, promptText) {
    var resp = await fetch(baseUrl.replace(/\/+$/, "") + "/chat/completions", {
      method: "POST", headers: { "Authorization": "Bearer " + apiKey, "Content-Type": "application/json" },
      body: JSON.stringify({ model: model, messages: [{ role: "user", content: promptText }], temperature: 0.3 })
    });
    if (!resp.ok) throw new Error("Backup AI busy");
    var j = await resp.json();
    var txt = (j.choices && j.choices[0] && j.choices[0].message && j.choices[0].message.content) || "";
    if (!txt.trim()) throw new Error("Empty reply");
    return { text: txt.trim() };
  }

  async function callAiWithFallback(promptText, extraParts, audioBlob, audioName) {
    var cfg = loadCfg();
    if (!hasAnyKey(cfg)) { openWizard(); throw new Error("Connect a free AI key first."); }
    var lastErr = "Couldn't reach AI. Check your internet.";
    if (cfg.geminiKey) {
      try { return await callGemini(cfg, promptText, extraParts); }
      catch (e) { lastErr = e.message || lastErr; }
    }
    var hasImages = (extraParts || []).some(function (p) { return p.inlineData && /^image\//.test(p.inlineData.mimeType || ""); });
    var textPrompt = promptText;
    if (cfg.groqKey && audioBlob) {
      try {
        var fd = new FormData(); fd.append("file", audioBlob, audioName || "audio.webm"); fd.append("model", "whisper-large-v3-turbo");
        var tr = await fetch("https://api.groq.com/openai/v1/audio/transcriptions", { method: "POST", headers: { "Authorization": "Bearer " + cfg.groqKey }, body: fd });
        if (tr.ok) { var trj = await tr.json(); textPrompt += "\n\nAUDIO TRANSCRIPT:\n" + (trj.text || ""); }
      } catch (e) {}
    }
    if (!hasImages || textPrompt !== promptText) {
      if (cfg.groqKey) { try { return await callOpenAiCompat("https://api.groq.com/openai/v1", cfg.groqKey, "llama-3.3-70b-versatile", textPrompt); } catch (e) {} }
      if (cfg.altKey && cfg.altUrl) { try { return await callOpenAiCompat(cfg.altUrl, cfg.altKey, cfg.altModel || "meta-llama/llama-3.3-70b-instruct:free", textPrompt); } catch (e) {} }
    }
    throw new Error(lastErr);
  }

  /* Create, Preview, Compress */
  window.generateQuickNotes = async function () {
    var rawSub = document.getElementById("qcSubject").value.trim();
    var subject = (rawSub && !/^lecturebrain$/i.test(rawSub)) ? rawSub : "Study";
    var chapter = document.getElementById("qcChapter").value.trim() || "Quick Notes";
    var sharedTxt = document.getElementById("qcShareTextWrap").style.display === "block"
      ? document.getElementById("qcShareText").value.trim() : "";
    var imgs = (state.attachType === "image" && Array.isArray(state.attachImages)) ? state.attachImages : [];
    if (!state.attachBase64 && !imgs.length && !sharedTxt) { toast("Capture/select photo(s), PDF, or audio first.", "warn"); return; }
    var cfg = loadCfg();
    var btn = document.getElementById("qcGenBtn"); btn.disabled = true; btn.textContent = "Creating Ink Notes...";
    try {
      var finalMd = "";
      var _qcResId = window.__lbQcResumeTargetId || "";
      var _qcEx = _qcResId ? state.notes.find(function (x) { return x.id === _qcResId; }) : null;

      if (imgs.length > 1) {
        if (!cfg.geminiKey) { openWizard(); throw new Error("Connect Gemini in Profile/Wizard for multi-photo scan."); }
        var batches = [];
        for (var bi = 0; bi < imgs.length; bi += 4) batches.push(imgs.slice(bi, bi + 4));
        var bResults = new Array(batches.length), bDone = 0, bCur = 0;
        btn.textContent = "Analyzing " + imgs.length + " photos (0/" + batches.length + " batches)...";
        async function photoWorker() {
          while (true) {
            var idx = bCur++;
            if (idx >= batches.length) break;
            var bParts = batches[idx].map(function (it) { return { inlineData: { mimeType: "image/jpeg", data: it.data } }; });
            var bp = "You are LectureBrain. Analyze these " + bParts.length + " textbook/board/slide photos (batch " + (idx + 1) + " of " + batches.length + ").\n"
              + "Subject: " + subject + " | Chapter: " + chapter + "\n"
              + "RULES: Write clean, non-repetitive exam-ready Ink Markdown notes with ALL formulas in LaTeX ($...$), definitions, derivations, and key tables. "
              + "Do NOT write a # chapter title. Skip blank pages, ads, watermarks, or duplicate slides. If no academic content is visible, reply NONE.\n"
              + (PRESET_RULES[state.preset] || PRESET_RULES.brief) + "\nReturn ONLY clean Markdown (start from ## sections).";
            var br = await callGemini(cfg, bp, bParts);
            bResults[idx] = (br && br.text) ? br.text : "";
            bDone++;
            btn.textContent = "Analyzed batch " + bDone + "/" + batches.length + " (" + imgs.length + " photos)...";
          }
        }
        var pw = [];
        for (var w = 0; w < Math.min(2, batches.length); w++) pw.push(photoWorker());
        await Promise.all(pw);

        btn.textContent = "Merging & deduplicating " + imgs.length + " photos...";
        // Hierarchical consolidation if > 26k chars so 50-100 photos never truncate!
        var validSecs = bResults.map(function (t) { return String(t || "").trim(); }).filter(function (t) { return t && t.toUpperCase() !== "NONE"; });
        if (!validSecs.length) throw new Error("No readable academic content found in selected photos.");
        var joinedLen = validSecs.join("\n\n").length;
        if (joinedLen > 24000 && validSecs.length > 6) {
          var midSecs = [];
          for (var mi = 0; mi < validSecs.length; mi += 5) {
            btn.textContent = "Consolidating part " + (Math.floor(mi / 5) + 1) + "...";
            var partMd = await consolidateAndDedupeNotes(cfg, subject, chapter, validSecs.slice(mi, mi + 5), "", null);
            if (partMd) midSecs.push(partMd);
          }
          finalMd = await consolidateAndDedupeNotes(cfg, _qcEx ? (_qcEx.subject || subject) : subject, _qcEx ? (_qcEx.chapter || chapter) : chapter, midSecs, _qcEx ? (_qcEx.markdown || "") : "", null);
        } else {
          finalMd = await consolidateAndDedupeNotes(cfg, _qcEx ? (_qcEx.subject || subject) : subject, _qcEx ? (_qcEx.chapter || chapter) : chapter, validSecs, _qcEx ? (_qcEx.markdown || "") : "", null);
        }
        if (!finalMd) finalMd = validSecs.join("\n\n");
      } else {
        var prompt = "You are LectureBrain.\nSubject: " + subject + "\nChapter: " + chapter + "\n" + (PRESET_RULES[state.preset] || PRESET_RULES.brief)
          + "\nReturn ONLY clean Markdown (start from ## sections, no # title). Use $...$ for math.\n\n"
          + (sharedTxt ? ("SHARED SOURCE:\n" + sharedTxt) : (
              state.attachType === "pdf"
                ? "Read every page of the attached teacher/coaching PDF (including handwritten board slides) and distill it into crisp, exam-ready Ink Markdown notes with ALL formulas in LaTeX ($...$), key derivations, tables, and exam traps."
                : (state.attachType === "audio"
                  ? "Listen carefully to this lecture audio (may be in Hinglish — Hindi + English technical terms). Translate and structure it into crisp English Ink Markdown notes. Reconstruct ALL exact standard physics/chemistry/maths formulas ($...$), equations, IUPAC names, and sign conventions referenced verbally by the teacher so there are zero missing formulas."
                  : "Analyze the attached whiteboard/slide photo carefully and produce clean exam-ready notes with all formulas in LaTeX ($...$).")
            ));
        var extras = []; if (state.attachBase64) extras.push({ inlineData: { mimeType: state.attachMime, data: state.attachBase64 } });
        var res = await callAiWithFallback(prompt, extras, state.attachBlob, state.attachName);
        if (_qcEx) {
          var fused = await consolidateAndDedupeNotes(cfg, _qcEx.subject || subject, _qcEx.chapter || chapter, [res.text], _qcEx.markdown || "", null);
          finalMd = fused || ((_qcEx.markdown || "") + "\n\n" + res.text);
        } else {
          finalMd = res.text;
        }
      }

      var note;
      if (_qcEx) {
        _qcEx.backupMarkdown = _qcEx.markdown || "";
        _qcEx.markdown = finalMd;
        _qcEx.editedHtml = ""; _qcEx.updatedAt = Date.now();
        note = _qcEx;
      } else {
        note = { id: "note_" + Date.now(), subject: subject, chapter: chapter, markdown: finalMd, backupMarkdown: "", pinned: false, updatedAt: Date.now() };
        state.notes.unshift(note);
      }
      await persistNote(note); renderNote(note); renderProfileUi();
      if (window.__lbRefreshResumePickers) window.__lbRefreshResumePickers();
      closeQuickCap(); clearAttachment(); document.getElementById("qcShareText").value = "";
      switchTab("Read"); toast(_qcEx ? "Merged into chapter!" : "Ink notes ready!", "ok");
    } catch (e) { toast(e.message || "Couldn't create notes.", "warn"); }
    finally { btn.disabled = false; btn.textContent = "Generate Ink Notes"; }
  };
  window.compressCurrentChapter = async function () {
    var note = getCurrentNote(); if (!note) { toast("Open a chapter first.", "warn"); return; }
    toast("Compressing chapter...", "");
    try {
      var res = await callAiWithFallback("Compress these Markdown notes by ~40-50% while keeping EVERY formula ($...$), definition, table, and exam trap. Output ONLY Markdown.\n\n" + note.markdown, [], null, "");
      note.backupMarkdown = note.markdown; note.markdown = res.text; note.editedHtml = ""; note.plainText = ""; note.updatedAt = Date.now();
      await persistNote(note); renderNote(note); toast("Compressed! Tap Restore anytime.", "ok");
    } catch (e) { toast(e.message || "Couldn't compress.", "warn"); }
  };
  window.restoreOriginalChapter = async function () {
    var note = getCurrentNote(); if (!note || !note.backupMarkdown) return;
    note.markdown = note.backupMarkdown; note.backupMarkdown = ""; note.editedHtml = ""; note.plainText = ""; note.updatedAt = Date.now();
    await persistNote(note); renderNote(note); toast("Original notes restored.", "ok");
  };

  /* Quiz & Flashcards (Fault-Tolerant JSON Parser for Math/LaTeX Backslashes) */
  function safeParseAiJsonArray(rawText) {
    var txt = String(rawText || "").replace(/```(?:json)?/ig, "").replace(/```/g, "").trim();
    var s = txt.indexOf("["), e = txt.lastIndexOf("]");
    if (s === -1 || e <= s) throw new Error("Could not build questions — tap again.");
    var slice = txt.slice(s, e + 1);
    try { return JSON.parse(slice); } catch (_e1) {}
    var fixed = slice
      .replace(/\\(?!(?:["\\/bfnrt]|u[0-9a-fA-F]{4}))/g, "\\\\")
      .replace(/,\s*([\]}])/g, "$1")
      .replace(/[\u0000-\u0019]/g, function (ch) { return ch === "\n" || ch === "\r" || ch === "\t" ? " " : ""; });
    try { return JSON.parse(fixed); } catch (_e2) {}
    var fixed2 = slice
      .replace(/\\/g, "\\\\")
      .replace(/\\\\"/g, '\\"')
      .replace(/,\s*([\]}])/g, "$1");
    return JSON.parse(fixed2);
  }
  function renderMathSoft(el) {
    if (el && typeof window.renderMathInElement === "function") {
      try {
        window.renderMathInElement(el, {
          delimiters: [{ left: "$$", right: "$$", display: true }, { left: "$", right: "$", display: false }],
          throwOnError: false
        });
      } catch (e) {}
    }
  }
  window.openQuizModal = async function () {
    var note = getCurrentNote(); if (!note) { toast("Open a chapter first.", "warn"); return; }
    document.getElementById("quizModal").classList.add("open");
    document.getElementById("quizScore").textContent = "Preparing 5 questions...";
    document.getElementById("quizBody").innerHTML = "";
    try {
      var srcTxt = (note.plainText || note.markdown || "").slice(0, 5000);
      var prompt = "Create 5 exam multiple-choice questions from these study notes.\n"
        + "IMPORTANT: Reply ONLY with a valid JSON array. Use plain Unicode symbols for math (like ΔH, ρ, °C, ², →) and do NOT use backslash (\\) characters inside JSON strings.\n"
        + 'Format: [{"q":"Question text","opts":["Option 1","Option 2","Option 3","Option 4"],"ans":0,"exp":"Short explanation"}]\n\n' + srcTxt;
      var res = await callAiWithFallback(prompt, [], null, "");
      var qs = safeParseAiJsonArray(res.text);
      if (!Array.isArray(qs) || !qs.length) throw new Error("No questions returned — try again.");
      state.quizScore = 0;
      document.getElementById("quizScore").textContent = "Score: 0 / " + qs.length;
      var qBody = document.getElementById("quizBody");
      qBody.innerHTML = qs.map(function (it, qi) {
        var ansIdx = typeof it.ans === "number" ? it.ans : parseInt(it.ans || "0", 10);
        return '<div class="quiz-q"><b>' + (qi + 1) + '. ' + escHtml(it.q) + '</b>'
          + (it.opts || []).map(function (o, oi) { return '<button type="button" class="quiz-opt" data-qi="' + qi + '" data-oi="' + oi + '" data-ans="' + ansIdx + '">' + escHtml(o) + '</button>'; }).join("")
          + '<div class="hint" id="qexp_' + qi + '" style="display:none;color:#93c5fd;margin-top:6px;">' + escHtml(it.exp || "") + '</div></div>';
      }).join("");
      renderMathSoft(qBody);
      qBody.querySelectorAll(".quiz-opt").forEach(function (b) {
        b.onclick = function () {
          var box = b.parentNode; if (box.dataset.done) return; box.dataset.done = "1";
          var ans = parseInt(b.dataset.ans, 10), oi = parseInt(b.dataset.oi, 10);
          box.querySelectorAll(".quiz-opt").forEach(function (opt, idx) {
            if (idx === ans) opt.classList.add("right"); else if (idx === oi) opt.classList.add("wrong");
          });
          if (oi === ans) { state.quizScore++; } else {
            var qItem = qs[parseInt(b.dataset.qi, 10)];
            if (qItem) recordQuizMistake(note.subject || "Study", note.chapter || "Chapter", qItem);
          }
          haptic(); document.getElementById("quizScore").textContent = "Score: " + state.quizScore + " / " + qs.length;
          var ex = document.getElementById("qexp_" + b.dataset.qi); if (ex) ex.style.display = "block";
        };
      });
    } catch (e) { document.getElementById("quizScore").textContent = "Couldn't generate quiz right now — tap Quiz to retry."; }
  };
  window.closeQuizModal = function () { document.getElementById("quizModal").classList.remove("open"); };

  function renderFlash() {
    var c = document.getElementById("flashCard"), cnt = document.getElementById("flashCounter");
    if (!state.flashItems.length) { c.textContent = "No flashcards yet."; cnt.textContent = ""; return; }
    var it = state.flashItems[state.flashIdx];
    cnt.textContent = "Card " + (state.flashIdx + 1) + " of " + state.flashItems.length + " • " + (state.flashShowAns ? "Answer" : "Tap to reveal");
    c.innerHTML = '<div style="font-size:16px;font-weight:700;color:' + (state.flashShowAns ? "#6ee7b7" : "#f8fafc") + ';">' + escHtml(state.flashShowAns ? it.a : it.q) + '</div>';
    renderMathSoft(c);
  }
  window.openFlashModal = async function () {
    var note = getCurrentNote(); if (!note) { toast("Open a chapter first.", "warn"); return; }
    document.getElementById("flashModal").classList.add("open");
    document.getElementById("flashCard").textContent = "Building flashcards...";
    try {
      var srcTxt = (note.plainText || note.markdown || "").slice(0, 5000);
      var prompt = "Create 8 concise active-recall flashcards from these study notes.\n"
        + "IMPORTANT: Reply ONLY with a valid JSON array. Use plain Unicode symbols for math (like ΔH, ρ, °C, ², →) and do NOT use backslash (\\) characters inside JSON strings.\n"
        + 'Format: [{"q":"Question","a":"Short crisp answer"}]\n\n' + srcTxt;
      var res = await callAiWithFallback(prompt, [], null, "");
      var cards = safeParseAiJsonArray(res.text);
      if (!Array.isArray(cards) || !cards.length) throw new Error("Try again");
      state.flashItems = cards; state.flashIdx = 0; state.flashShowAns = false; renderFlash();
    } catch (e) { document.getElementById("flashCard").textContent = "Couldn't build flashcards — tap Cards to retry."; }
  };
  window.flipFlashCard = function () { if (state.flashItems.length) { state.flashShowAns = !state.flashShowAns; haptic(); renderFlash(); } };
  window.stepFlash = function (d) { if (state.flashItems.length) { state.flashIdx = (state.flashIdx + d + state.flashItems.length) % state.flashItems.length; state.flashShowAns = false; renderFlash(); } };
  window.closeFlashModal = function () { document.getElementById("flashModal").classList.remove("open"); };
  window.exportAnkiCsv = function () {
    if (!state.flashItems.length) return;
    var csv = state.flashItems.map(function (c) { return '"' + String(c.q).replace(/"/g, '""') + '","' + String(c.a).replace(/"/g, '""') + '"'; }).join("\n");
    var a = document.createElement("a"); a.href = URL.createObjectURL(new Blob([csv], { type: "text/csv" })); a.download = "LectureBrain_Anki.csv"; a.click();
    toast("Anki flashcards exported!", "ok");
  };

  /* Live Background Capture & Parallel Queue Processing */
  window.startLiveCapture = function () {
    if (!window.LBAndroid || typeof window.LBAndroid.startScreenCapture !== "function") { toast("Live capture works inside the installed app.", "warn"); return; }
    var cfg = loadCfg();
    var payload = JSON.stringify({
      subject: document.getElementById("capSubject").value.trim()  || "Study",
      chapter: document.getElementById("capChapter").value.trim()  || ("Lecture " + new Date().toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" })),
      intervalSec: parseInt(document.getElementById("capInterval").value || "12", 10),
      audioMode: document.getElementById("capAudio").value || "playback",
      autoAi: !!document.getElementById("capAutoAi").checked && !!cfg.geminiKey,
      geminiKey: cfg.geminiKey || "", geminiModel: cfg.geminiModel || "",
      presetRule: PRESET_RULES[state.preset] || PRESET_RULES.brief
    });
    window.LBAndroid.startScreenCapture(payload);
  };
  window.togglePauseCapture = function () { if (window.LBAndroid) { window.LBAndroid.togglePauseCapture(); setTimeout(pollCaptureStatus, 250); } };
  window.stopLiveCapture = function () { if (window.LBAndroid) { window.LBAndroid.stopScreenCapture(); toast("Saving lecture...", "ok"); setTimeout(function () { pollCaptureStatus(); refreshCaptureSessions(); }, 700); } };
  function pollCaptureStatus() {
    if (!window.LBAndroid || typeof window.LBAndroid.getCaptureStatus !== "function") return;
    try {
      var st = JSON.parse(window.LBAndroid.getCaptureStatus() || "{}");
      state.capRunning = !!st.running;
      document.getElementById("capSlidesVal").textContent = st.slides || 0;
      document.getElementById("capAudioVal").textContent = st.audioChunks || 0;
      document.getElementById("capNotesVal").textContent = st.batches || 0;
      document.getElementById("capStatsRow").style.display = st.running ? "grid" : "none";
      var msgEl = document.getElementById("capStatusMsg");
      msgEl.style.display = st.running ? "block" : "none";
      msgEl.textContent = st.message || "Capturing slides...";
      document.getElementById("capDrmWarn").classList.toggle("show", !!st.blackFrame);
      document.getElementById("capCard").classList.toggle("capture-live", !!st.running);
      document.getElementById("capStartRow").style.display = st.running ? "none" : "flex";
      document.getElementById("capCtrlRow").style.display = st.running ? "flex" : "none";
      document.getElementById("capPauseBtn").textContent = st.paused ? "Resume" : "Pause";
      document.getElementById("liveTopChip").classList.toggle("show", !!st.running);
      document.getElementById("liveTopText").textContent = (st.paused ? "PAUSED " : "LIVE ") + (st.slides || 0);
    } catch (e) {}
  }
  window.refreshCaptureSessions = function () {
    var wrap = document.getElementById("capSessionsWrap"), box = document.getElementById("capSessionsList");
    if (!window.LBAndroid || typeof window.LBAndroid.listCaptureSessions !== "function") return;
    try {
      var arr = JSON.parse(window.LBAndroid.listCaptureSessions() || "[]");
      state.capCount = arr.length;
      wrap.style.display = arr.length ? "block" : "none";
      if (!arr.length) return;
      box.innerHTML = arr.map(function (s) {
        return '<div class="lib-item"><div class="lib-item-main"><div class="lib-item-title">' + escHtml(s.chapter || "Lecture") + '</div><div class="lib-item-meta">' + escHtml(s.subject || "Study") + ' &bull; ' + (s.slides || 0) + ' slides &bull; ' + (s.hasNotes ? "Notes ready" : "Tap to build notes") + '</div></div>'
          + '<div style="display:flex;gap:6px;flex-shrink:0;"><button type="button" class="btn sm primary" data-capsid="' + escHtml(s.id) + '" data-hasnotes="' + (s.hasNotes ? "1" : "0") + '">' + (s.hasNotes ? "Open" : "Build") + '</button>'
          + '<button type="button" class="btn sm danger" data-capdel="' + escHtml(s.id) + '">Del</button></div></div>';
      }).join("");
      box.querySelectorAll("[data-capsid]").forEach(function (b) { b.onclick = function () { openOrProcessCapture(b.dataset.capsid, b.dataset.hasnotes === "1"); }; });
      box.querySelectorAll("[data-capdel]").forEach(function (b) { b.onclick = function () { window.LBAndroid.deleteCaptureSession(b.dataset.capdel); refreshCaptureSessions(); toast("Deleted", "ok"); }; });
    } catch (e) {}
  };

  async function consolidateAndDedupeNotes(cfg, subject, chapter, rawSections, existingMd, progLbl) {
    var cleanParts = (rawSections || [])
      .map(function (t) { return String(t || "").trim(); })
      .filter(function (t) { return t && t.toUpperCase() !== "NONE"; });
    if (!cleanParts.length && !existingMd) return "";
    var combined = cleanParts.join("\n\n---\n\n");
    if (!existingMd && cleanParts.length <= 1) return combined;

    if (progLbl) progLbl.textContent = existingMd
      ? "Fusing & deduplicating into existing chapter..."
      : "Merging & removing repeated topics/explanations...";

    var mergePrompt = existingMd
      ? ("You are LectureBrain's Lecture Fusion & Deduplication Engine.\n"
        + "Subject: " + subject + " | Chapter: " + chapter + "\n"
        + "TASK: Merge the NEW LECTURE SEGMENTS into the EXISTING CHAPTER NOTES below to produce ONE seamless, exam-ready Ink Markdown chapter.\n"
        + "STRICT RULES:\n"
        + "1. NEVER repeat the chapter title, duplicate ## headings, or repeat concepts/definitions the teacher explained slowly multiple times.\n"
        + "2. Preserve all valuable existing points, equations, and image/diagram tags `![...](...)` from the existing chapter, enriching them with new derivations, shortcuts, and examples.\n"
        + "3. Strip ALL ads, sponsor plugs, coaching promos, coupon codes, greetings, and off-topic banter.\n"
        + "4. " + (PRESET_RULES[state.preset] || PRESET_RULES.brief) + "\n"
        + "Return ONLY clean Markdown (start from ## sections, no # title, use $...$ math).\n\n"
        + "EXISTING CHAPTER NOTES:\n" + String(existingMd).slice(0, 14000) + "\n\n"
        + "NEW LECTURE SEGMENTS:\n" + combined.slice(0, 18000))
      : ("You are LectureBrain's Smart Anti-Repetition Consolidator.\n"
        + "Subject: " + subject + " | Chapter: " + chapter + "\n"
        + "TASK: Merge these sequential lecture sections into ONE clean, non-repetitive, exam-ready Ink Markdown chapter.\n"
        + "STRICT RULES:\n"
        + "1. Teachers often teach slowly and repeat the same concept 3-4 times across segments. Consolidate every repeated heading, definition, and formula into ONE crisp, complete explanation — ZERO duplicate headings or repeated titles!\n"
        + "2. Remove ALL ads, sponsor reads, batch promotions, greetings, and filler.\n"
        + "3. Keep logical study flow, every unique formula in LaTeX ($...$), comparison tables, and exam traps.\n"
        + "4. " + (PRESET_RULES[state.preset] || PRESET_RULES.brief) + "\n"
        + "Return ONLY clean Markdown (start from ## sections, no # title).\n\n"
        + "RAW LECTURE SEGMENTS:\n" + combined.slice(0, 26000));
    try {
      var mr = await callGemini(cfg, mergePrompt, []);
      var txt = String((mr && mr.text) || "").trim();
      if (txt && txt.length > 60 && txt.toUpperCase() !== "NONE") return txt;
    } catch (_me) {}
    return existingMd ? (existingMd.trim() + "\n\n" + combined) : combined;
  }

  async function saveOrResumeCaptureNote(sid, subject, chapter, finalMd, targetNoteId) {
    var existing = targetNoteId ? state.notes.find(function (x) { return x.id === targetNoteId; }) : null;
    var note;
    if (existing) {
      existing.markdown = finalMd;
      existing.editedHtml = "";
      existing.updatedAt = Date.now();
      note = existing;
    } else {
      note = { id: "cap_" + sid, subject: subject || "Study", chapter: chapter || "Lecture Notes", markdown: finalMd, backupMarkdown: "", pinned: false, updatedAt: Date.now() };
      var idx = state.notes.findIndex(function (x) { return x.id === note.id; });
      if (idx >= 0) state.notes[idx] = note; else state.notes.unshift(note);
    }
    await persistNote(note);
    renderNote(note);
    renderProfileUi();
    if (window.__lbRefreshResumePickers) window.__lbRefreshResumePickers();
    switchTab("Read");
    toast(existing ? "Merged cleanly into existing chapter!" : "Clean Ink notes ready!", "ok");
  }

  async function openOrProcessCapture(sid, hasNotes) {
    var progWrap = document.getElementById("capProcProg"), progFill = document.getElementById("capProcFill"), progLbl = document.getElementById("capProcLabel");
    var resumeId = window.__lbCapResumeTargetId || "";
    var existingNote = resumeId ? state.notes.find(function (x) { return x.id === resumeId; }) : null;
    var existingMd = existingNote ? String(existingNote.markdown || "") : "";
    try {
      var detail = JSON.parse(window.LBAndroid.getCaptureSessionDetail(sid) || "{}");
      var subj = (existingNote && existingNote.subject) || detail.subject || "Study";
      var chap = (existingNote && existingNote.chapter) || detail.chapter || "Lecture Notes";

      if (hasNotes && detail.notes && detail.notes.trim() && !existingNote) {
        await saveOrResumeCaptureNote(sid, subj, chap, detail.notes.trim(), "");
        return;
      }
      var frames = detail.frames || [];
      var audios = detail.audioFiles || [];

      if (!frames.length && audios.length) {
        var cfgA = loadCfg();
        if (!cfgA.geminiKey) { openWizard(); toast("Connect Gemini to turn audio into Ink notes.", "warn"); return; }
        progWrap.classList.add("show"); progFill.style.width = "10%";
        progLbl.textContent = "Listening to " + audios.length + " audio clip(s) (ad-free)...";
        var aOut = [], coveredHeadings = [];
        for (var ai = 0; ai < audios.length; ai++) {
          var ab64 = window.LBAndroid.getCaptureFrameBase64(sid, audios[ai]);
          if (!ab64) continue;
          var ap = "You are LectureBrain's Hinglish Lecture Engine. Listen carefully to lecture audio segment " + (ai + 1) + " of " + audios.length + " (Hinglish / Hindi + English).\n"
            + "Subject: " + subj + " | Chapter: " + chap + "\n"
            + "STRICT RULES:\n"
            + "1. Write ONLY NEW academic content from this clip in crisp English Ink Markdown. NEVER repeat the chapter title (# heading) or re-explain concepts already covered below.\n"
            + "2. Reconstruct any spoken equations, laws, derivations, or sign conventions accurately in LaTeX ($...$).\n"
            + "3. IGNORE all ads, sponsor reads, batch promos, app plugs, greetings, attendance checks, and banter. If this clip has zero new academic content, output exactly: NONE\n"
            + (coveredHeadings.length ? ("ALREADY COVERED TOPICS (DO NOT REPEAT): " + coveredHeadings.slice(-14).join(" | ") + "\n") : "")
            + (PRESET_RULES[state.preset] || PRESET_RULES.brief) + "\nReturn ONLY clean Markdown (start from ## sections, no # title).";
          var ar = await callGemini(cfgA, ap, [{ inlineData: { mimeType: "audio/wav", data: ab64 } }]);
          var aTxt = String((ar && ar.text) || "").trim();
          if (aTxt && aTxt.toUpperCase() !== "NONE") {
            aOut.push(aTxt);
            (aTxt.match(/^##\s+.+$/gm) || []).forEach(function (h) {
              var hc = h.replace(/^##\s+/, "").trim();
              if (hc && coveredHeadings.indexOf(hc) === -1) coveredHeadings.push(hc);
            });
          }
          progFill.style.width = Math.round(((ai + 1) / (audios.length + 1)) * 100) + "%";
        }
        progFill.style.width = "92%";
        var amerged = await consolidateAndDedupeNotes(cfgA, subj, chap, aOut, existingMd, progLbl);
        if (!amerged) throw new Error("No academic notes found in audio (only ads/filler).");
        progFill.style.width = "100%";
        await saveOrResumeCaptureNote(sid, subj, chap, amerged, existingNote ? existingNote.id : "");
        return;
      }

      if (!frames.length) { toast("No slides or audio were saved in this recording.", "warn"); return; }
      var cfg = loadCfg();
      if (!cfg.geminiKey) { openWizard(); toast("Connect Gemini to turn slides into Ink notes.", "warn"); return; }

      var chunks = [];
      for (var i = 0; i < frames.length; i += 3) chunks.push(frames.slice(i, i + 3));
      var results = new Array(chunks.length);
      var completed = 0, cursor = 0;
      progWrap.classList.add("show"); progFill.style.width = "10%";
      progLbl.textContent = "Reading " + frames.length + " slides (skipping ads & repeats)...";

      async function worker() {
        while (true) {
          var myIdx = cursor++;
          if (myIdx >= chunks.length) break;
          var parts = [];
          chunks[myIdx].forEach(function (fn) {
            var b64 = window.LBAndroid.getCaptureFrameBase64(sid, fn);
            if (b64) parts.push({ inlineData: { mimeType: "image/jpeg", data: b64 } });
          });
          if (!parts.length) { results[myIdx] = ""; completed++; continue; }
          var p = "Turn these lecture slide screenshots (section " + (myIdx + 1) + " of " + chunks.length + ") into clean, non-repetitive exam-ready Ink Markdown notes.\n"
            + "Subject: " + subj + " | Chapter: " + chap + "\n"
            + "RULES: Do NOT write a # chapter title. Deduplicate identical/slow-changing slides inside this batch. Ignore video player UI, ads, sponsor popups, and batch promos. If no academic slide is visible, output exactly NONE.\n"
            + (PRESET_RULES[state.preset] || PRESET_RULES.brief) + "\nReturn ONLY clean Markdown (start from ## sections, use $...$ for math).";
          var res = await callGemini(cfg, p, parts);
          results[myIdx] = (res && res.text) ? res.text : "";
          completed++;
          progFill.style.width = Math.round((completed / (chunks.length + 1)) * 90) + "%";
          progLbl.textContent = "Processed " + completed + " of " + chunks.length + " sections...";
        }
      }
      var workers = [];
      for (var w = 0; w < Math.min(2, chunks.length); w++) workers.push(worker());
      await Promise.all(workers);

      progFill.style.width = "94%";
      var merged = await consolidateAndDedupeNotes(cfg, subj, chap, results, existingMd, progLbl);
      if (!merged) throw new Error("No academic notes found in slides.");
      progFill.style.width = "100%";
      await saveOrResumeCaptureNote(sid, subj, chap, merged, existingNote ? existingNote.id : "");
    } catch (e) {
      toast(e.message || "Couldn't process capture right now.", "warn");
    } finally {
      progWrap.classList.remove("show");
    }
  }

  window.__lbOnNativeResume = function () {
    pollCaptureStatus();
    refreshCaptureSessions();
    try {
      var modalOpen = document.getElementById("updModal").classList.contains("open");
      if (modalOpen && window.LBAndroid && typeof window.LBAndroid.getApkUpdateStatus === "function") {
        var us = JSON.parse(window.LBAndroid.getApkUpdateStatus() || "{}");
        if (us.phase === "needs_permission" && window.LBAndroid.canInstallPackages && window.LBAndroid.canInstallPackages()) {
          window.LBAndroid.installDownloadedApk();
        }
      }
    } catch (e) {}
  };

  /* In-App Updates (Clean Consumer Copy) */
  function parseVer(v) { return String(v || "0").replace(/[^0-9.]/g, "").split(".").map(function (x) { return parseInt(x || "0", 10); }); }
  function isNewer(a, b) {
    var va = parseVer(a), vb = parseVer(b);
    for (var i = 0; i < Math.max(va.length, vb.length); i++) {
      if ((va[i] || 0) > (vb[i] || 0)) return true;
      if ((va[i] || 0) < (vb[i] || 0)) return false;
    }
    return false;
  }
  function getCurVer() {
    if (window.LBAndroid && typeof window.LBAndroid.getAppVersionName === "function") {
      try { return window.LBAndroid.getAppVersionName() || APP_VERSION; } catch (e) {}
    }
    return APP_VERSION;
  }
  window.closeUpdModal = function () { clearInterval(state.updPoll); window._lbUpdBusy = false; document.getElementById("updModal").classList.remove("open"); };
  async function fetchUpdateManifest() {
    async function getJson(url) {
      var ctrl = typeof AbortController !== "undefined" ? new AbortController() : null;
      var tid = ctrl ? setTimeout(function () { try { ctrl.abort(); } catch (e) {} }, 9000) : null;
      try {
        var r = await fetch(url, { signal: ctrl ? ctrl.signal : undefined, headers: { "Accept": "application/json" } });
        if (tid) clearTimeout(tid);
        if (!r.ok) return null;
        return await r.json();
      } catch (e) {
        if (tid) clearTimeout(tid);
        return null;
      }
    }
    var m = await getJson("https://lecturebrain.pages.dev/android_version.json?t=" + Date.now());
    if (m && m.version && m.download_url) return m;
    var gh = await getJson("https://api.github.com/repos/bishop48484/lecturebrain/releases/latest");
    if (gh && gh.tag_name && Array.isArray(gh.assets)) {
      var apk = gh.assets.find(function (x) { return /^lecturebrain\.apk$/i.test(x.name || ""); })
        || gh.assets.find(function (x) { return /\.apk$/i.test(x.name || ""); });
      if (apk && apk.browser_download_url) {
        return {
          version: String(gh.tag_name).replace(/^v/i, ""),
          download_url: apk.browser_download_url,
          size_mb: apk.size ? (apk.size / (1024 * 1024)).toFixed(1) : "",
          sha256: "",
          notes: gh.body || "Improvements and bug fixes."
        };
      }
    }
    return null;
  }
  window.checkAppUpdate = async function (manual) {
    if (manual) toast("Checking for updates...", "");
    var cur = getCurVer();
    try {
      var d = await fetchUpdateManifest();
      if (d && d.version && isNewer(d.version, cur) && d.download_url) {
        state.updInfo = d;
        document.getElementById("updBadge").textContent = "v" + d.version;
        document.getElementById("updMeta").textContent = "A newer version of LectureBrain is ready to install" + (d.size_mb ? (" (" + d.size_mb + " MB)") : "") + ".";
        document.getElementById("updNotes").textContent = d.notes || d.release_notes || "Improvements and bug fixes.";
        document.getElementById("updErr").textContent = "";
        document.getElementById("updProgWrap").style.display = "none";
        document.getElementById("updNowBtn").textContent = "Update Now";
        document.getElementById("updBtns").style.display = "flex";
        document.getElementById("updCloseX").style.visibility = "visible";
        document.getElementById("updModal").classList.add("open");
        return;
      }
      if (manual) toast("LectureBrain is up to date!", "ok");
    } catch (e) { if (manual) toast("LectureBrain is up to date!", "ok"); }
  };
  window.startAppAutoUpdate = function () {
    if (!state.updInfo || !window.LBAndroid || typeof window.LBAndroid.startApkUpdate !== "function") return;
    var st = window.LBAndroid.getApkUpdateStatus ? JSON.parse(window.LBAndroid.getApkUpdateStatus() || "{}") : {};
    if (st.phase === "needs_permission" || st.phase === "ready_install") { window.LBAndroid.installDownloadedApk(); return; }
    window._lbUpdBusy = true;
    document.getElementById("updErr").textContent = "";
    document.getElementById("updProgWrap").style.display = "block";
    document.getElementById("updFill").style.width = "0%"; document.getElementById("updPct").textContent = "0%";
    document.getElementById("updMsg").textContent = "Downloading update...";
    document.getElementById("updBtns").style.display = "none";
    document.getElementById("updCloseX").style.visibility = "hidden";
    window.LBAndroid.startApkUpdate(state.updInfo.download_url, state.updInfo.sha256 || "", state.updInfo.version || "");
    clearInterval(state.updPoll);
    state.updPoll = setInterval(function () {
      try {
        var s = JSON.parse(window.LBAndroid.getApkUpdateStatus() || "{}");
        document.getElementById("updFill").style.width = (s.progress || 0) + "%";
        document.getElementById("updPct").textContent = (s.progress || 0) + "%";
        if (s.phase === "downloading") document.getElementById("updMsg").textContent = s.message || "Downloading...";
        else if (s.phase === "verifying") document.getElementById("updMsg").textContent = "Verifying update...";
        else if (s.phase === "needs_permission" || s.phase === "ready_install") {
          clearInterval(state.updPoll); window._lbUpdBusy = false;
          document.getElementById("updMsg").textContent = s.phase === "needs_permission" ? "Allow install permission once, then tap Install." : "Ready to install.";
          document.getElementById("updBtns").style.display = "flex"; document.getElementById("updNowBtn").textContent = "Install";
          document.getElementById("updCloseX").style.visibility = "visible";
        } else if (s.phase === "error") {
          clearInterval(state.updPoll); window._lbUpdBusy = false;
          document.getElementById("updErr").textContent = s.error || "Update failed.";
          document.getElementById("updBtns").style.display = "flex"; document.getElementById("updNowBtn").textContent = "Retry";
          document.getElementById("updCloseX").style.visibility = "visible";
        }
      } catch (e) {}
    }, 350);
  };

  /* Library, Subject Chips & Backup */
  window.exportMarkdown = function () {
    var note = getCurrentNote(); if (!note) { toast("Open a chapter first.", "warn"); return; }
    var fn = ((note.subject + "_" + note.chapter).replace(/[^A-Za-z0-9_-]+/g, "_") || "notes") + ".md";
    var blob = new Blob(["# " + note.subject + " | " + note.chapter + "\n\n" + note.markdown], { type: "text/markdown" });
    if (navigator.share && navigator.canShare) {
      var file = new File([blob], fn, { type: "text/markdown" });
      if (navigator.canShare({ files: [file] })) { navigator.share({ files: [file], title: fn }).catch(function () {}); return; }
    }
    var a = document.createElement("a"); a.href = URL.createObjectURL(blob); a.download = fn; a.click(); toast("Shared " + fn, "ok");
  };
  window.backupLibraryJson = function () {
    var a = document.createElement("a");
    a.href = URL.createObjectURL(new Blob([JSON.stringify({ app: "LectureBrain", exportedAt: Date.now(), notes: state.notes }, null, 2)], { type: "application/json" }));
    a.download = "LectureBrain_Backup.json"; a.click(); toast("Backup exported!", "ok");
  };
  function restoreLibraryFile(file) {
    if (!file) return;
    var r = new FileReader();
    r.onload = async function (ev) {
      try {
        var obj = JSON.parse(String(ev.target.result || "{}"));
        var arr = Array.isArray(obj) ? obj : (obj.notes || []);
        for (var i = 0; i < arr.length; i++) if (arr[i] && arr[i].id && arr[i].markdown) await persistNote(arr[i]);
        state.notes = await loadAllNotes(); if (state.notes.length) renderNote(state.notes[0]);
        renderLibrary(); renderProfileUi(); toast("Imported " + arr.length + " chapters!", "ok");
      } catch (e) { toast("Invalid backup file.", "warn"); }
    };
    r.readAsText(file);
  }
  function isNoteDue(n) {
    return !!(n && n.nextReviewAt && Date.now() >= n.nextReviewAt);
  }
  function renderFilterChips() {
    var box = document.getElementById("libFilters"); if (!box) return;
    var dueCnt = state.notes.filter(isNoteDue).length;
    var subjs = ["All"];
    if (dueCnt > 0) subjs.push("__DUE__");
    state.notes.forEach(function (n) { var s = (n.subject || "Study").trim(); if (s && subjs.indexOf(s) === -1) subjs.push(s); });
    if (subjs.indexOf(state.libFilter) === -1) state.libFilter = "All";
    box.innerHTML = subjs.map(function (s) {
      var lbl = s === "__DUE__" ? ("Due for Recap (" + dueCnt + ")") : s;
      return '<button type="button" class="chip' + (s === state.libFilter ? " active" : "") + '" data-lf="' + escHtml(s) + '">' + escHtml(lbl) + '</button>';
    }).join("");
    box.querySelectorAll("[data-lf]").forEach(function (b) { b.onclick = function () { state.libFilter = b.dataset.lf; renderLibrary(); }; });
    updateMistakesBadge();
  }
  function fillLibraryBox(boxId, query, useSubjFilter) {
    var box = document.getElementById(boxId); if (!box) return;
    var items = state.notes.filter(function (n) {
      var okQ = !query || (n.subject + " " + n.chapter).toLowerCase().indexOf(query) !== -1;
      var okS = !useSubjFilter || state.libFilter === "All" || (state.libFilter === "__DUE__" ? isNoteDue(n) : (n.subject || "Study").trim() === state.libFilter);
      return okQ && okS;
    });
    if (!items.length) { box.innerHTML = '<div class="hint">No chapters here yet.</div>'; return; }
    box.innerHTML = items.map(function (n) {
      var dt = new Date(n.updatedAt || Date.now()).toLocaleDateString();
      var cls = "lib-item" + (n.id === state.currentId ? " active-item" : "");
      return '<div class="' + cls + '" data-id="' + escHtml(n.id) + '"><div class="lib-item-main"><div class="lib-item-title">' + (n.pinned ? "&#9733; " : "") + escHtml(n.chapter) + (isNoteDue(n) ? '<span class="due-badge">Revise</span>' : "") + '</div><div class="lib-item-meta">' + escHtml(n.subject) + ' &bull; ' + dt + '</div></div>'
        + '<button type="button" class="btn sm danger" data-del="' + escHtml(n.id) + '">Del</button></div>';
    }).join("");
    box.querySelectorAll(".lib-item").forEach(function (el) {
      el.onclick = function (ev) {
        if (ev.target && ev.target.dataset && ev.target.dataset.del) return;
        var found = state.notes.find(function (x) { return x.id === el.dataset.id; });
        if (found) { renderNote(found); renderLibrary(); closeChaptersSidebar(); switchTab("Read"); }
      };
    });
    box.querySelectorAll("[data-del]").forEach(function (b) {
      b.onclick = async function (ev) {
        ev.stopPropagation(); var id = b.dataset.del; await removeNote(id);
        state.notes = state.notes.filter(function (x) { return x.id !== id; });
        if (state.currentId === id) { state.currentId = ""; renderNote(null); }
        renderLibrary(); renderProfileUi(); toast("Chapter deleted", "ok");
      };
    });
  }
  window.renderLibrary = function () {
    renderFilterChips();
    var q1 = (document.getElementById("libSearch").value || "").toLowerCase().trim();
    var q2 = document.getElementById("sideLibSearch") ? (document.getElementById("sideLibSearch").value || "").toLowerCase().trim() : "";
    fillLibraryBox("libList", q1, true); fillLibraryBox("sideLibList", q2 || q1, false);
  };


  /* =====================================================================
     ADDON 1: PC <-> PHONE CLOUD SYNC (SUPABASE lb_cloud_notes)
     ===================================================================== */
  function setSyncPill(text, isWarn) {
    var el = document.getElementById("cloudSyncBadge");
    if (!el) return;
    el.textContent = text;
    el.className = "sync-pill" + (isWarn ? " warn" : "");
  }
  async function getValidCloudSess() {
    var s = getSessionUser();
    if (!s || !s.access_token || !s.id) return null;
    return s;
  }
  async function pushNoteToCloud(note) {
    if (!navigator.onLine) { setSyncPill("Offline — queued", true); return; }
    var s = await getValidCloudSess(); if (!s) return;
    try {
      var row = {
        user_id: s.id, id: note.id,
        subject: note.subject || "Study", chapter: note.chapter || "Untitled",
        markdown: note.markdown || "", edited_html: note.editedHtml || "",
        plain_text: note.plainText || "", pinned: !!note.pinned,
        review_stage: note.reviewStage || 0, next_review_at: note.nextReviewAt || 0,
        updated_at: note.updatedAt || Date.now()
      };
      var r = await fetch(SUPABASE_URL + "/rest/v1/lb_cloud_notes?on_conflict=user_id,id", {
        method: "POST",
        headers: Object.assign(sbHeaders(s.access_token), { "Prefer": "resolution=merge-duplicates,return=minimal" }),
        body: JSON.stringify(row)
      });
      if (r.status === 401 && s.refresh_token) {
        await refreshSessionIfNeeded();
        s = await getValidCloudSess(); if (!s) return;
        r = await fetch(SUPABASE_URL + "/rest/v1/lb_cloud_notes?on_conflict=user_id,id", {
          method: "POST",
          headers: Object.assign(sbHeaders(s.access_token), { "Prefer": "resolution=merge-duplicates,return=minimal" }),
          body: JSON.stringify(row)
        });
      }
      if (r.ok) setSyncPill("Synced with Cloud", false);
      else if (r.status === 404) setSyncPill("Run Cloud Sync SQL", true);
    } catch (e) {}
  }
  async function deleteNoteFromCloud(id) {
    if (!navigator.onLine || !id) return;
    var s = await getValidCloudSess(); if (!s) return;
    try {
      await fetch(SUPABASE_URL + "/rest/v1/lb_cloud_notes?id=eq." + encodeURIComponent(id) + "&user_id=eq." + encodeURIComponent(s.id), {
        method: "DELETE", headers: sbHeaders(s.access_token)
      });
    } catch (e) {}
  }
  window.syncCloudNotes = async function (manual) {
    if (state.syncing) return;
    if (!navigator.onLine) { setSyncPill("Offline", true); if (manual) toast("You are offline.", "warn"); return; }
    var s = await getValidCloudSess();
    if (!s) { if (manual) toast("Sign in to sync across devices.", "warn"); return; }
    state.syncing = true;
    setSyncPill("Syncing...", false);
    if (manual) toast("Syncing notes with cloud...", "");
    try {
      var r = await fetch(SUPABASE_URL + "/rest/v1/lb_cloud_notes?select=*&order=updated_at.desc", { headers: sbHeaders(s.access_token) });
      if (r.status === 401 && s.refresh_token) {
        await refreshSessionIfNeeded();
        s = await getValidCloudSess();
        if (s) r = await fetch(SUPABASE_URL + "/rest/v1/lb_cloud_notes?select=*&order=updated_at.desc", { headers: sbHeaders(s.access_token) });
      }
      if (r.status === 404) {
        setSyncPill("Run Cloud Sync SQL", true);
        if (manual) toast("Run the 1-time Cloud Sync SQL in Supabase first.", "warn");
        return;
      }
      if (!r.ok) throw new Error("Sync failed");
      var remote = await r.json();
      var localMap = {};
      state.notes.forEach(function (n) { localMap[n.id] = n; });
      var remoteMap = {};
      var pulled = 0;
      (remote || []).forEach(function (rm) {
        if (rm && rm.id && getDeletedIds().indexOf(rm.id) !== -1) { deleteNoteFromCloud(rm.id); return; }
        remoteMap[rm.id] = rm;
        var loc = localMap[rm.id];
        if (!loc || (rm.updated_at || 0) > (loc.updatedAt || 0)) {
          var merged = {
            id: rm.id, subject: rm.subject || "Study", chapter: rm.chapter || "Untitled",
            markdown: rm.markdown || "", editedHtml: rm.edited_html || "", plainText: rm.plain_text || "",
            backupMarkdown: (loc && loc.backupMarkdown) || "", pinned: !!rm.pinned,
            reviewStage: rm.review_stage || 0, nextReviewAt: rm.next_review_at || (Date.now() + 86400000),
            updatedAt: rm.updated_at || Date.now()
          };
          localMap[rm.id] = merged;
          persistNote(merged, true);
          pulled++;
        }
      });
      var toPush = [];
      Object.keys(localMap).forEach(function (id) {
        var loc = localMap[id], rm = remoteMap[id];
        if (!rm || (loc.updatedAt || 0) > (rm.updated_at || 0)) toPush.push(loc);
      });
      for (var i = 0; i < toPush.length; i++) await pushNoteToCloud(toPush[i]);
      state.notes = await loadAllNotes();
      if (state.currentId) {
        var cur = getCurrentNote(); if (cur && !state.editing) renderNote(cur);
      } else if (state.notes.length) { renderNote(state.notes[0]); }
      renderLibrary(); renderProfileUi();
      setSyncPill("Synced • " + new Date().toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }), false);
      if (manual) toast("Cloud sync complete (" + pulled + " pulled, " + toPush.length + " uploaded)", "ok");
    } catch (e) {
      setSyncPill("Sync paused", true);
      if (manual) toast("Couldn't sync right now.", "warn");
    } finally { state.syncing = false; }
  };

  /* =====================================================================
     ADDON 2: FORMULA VAULT (1-TAP SUBJECT CHEAT SHEET)
     ===================================================================== */
  window.openFormulaVaultModal = function () {
    var box = document.getElementById("vaultSubjList");
    var groups = {};
    state.notes.forEach(function (n) {
      if ((n.chapter || "").indexOf("Formula Vault") !== -1) return;
      var s = (n.subject || "Study").trim();
      if (!groups[s]) groups[s] = [];
      groups[s].push(n);
    });
    var keys = Object.keys(groups);
    if (!keys.length) {
      box.innerHTML = '<div class="hint">Create or capture at least one chapter first.</div>';
    } else {
      box.innerHTML = keys.map(function (s) {
        return '<div class="lib-item"><div class="lib-item-main"><div class="lib-item-title">' + escHtml(s) + '</div><div class="lib-item-meta">' + groups[s].length + ' chapter(s)</div></div>'
          + '<button type="button" class="btn sm primary" data-vsubj="' + escHtml(s) + '">Build Sheet</button></div>';
      }).join("");
      box.querySelectorAll("[data-vsubj]").forEach(function (b) {
        b.onclick = function () { generateFormulaVault(b.dataset.vsubj, b); };
      });
    }
    document.getElementById("vaultModal").classList.add("open");
  };
  window.closeFormulaVaultModal = function () { document.getElementById("vaultModal").classList.remove("open"); };
  async function generateFormulaVault(subject, btn) {
    var chaps = state.notes.filter(function (n) { return (n.subject || "Study").trim() === subject && (n.chapter || "").indexOf("Formula Vault") === -1; });
    if (!chaps.length) return;
    btn.disabled = true; btn.textContent = "Building...";
    try {
      var combined = chaps.map(function (c) {
        return "### " + c.chapter + "\n" + (c.plainText || c.markdown || "").slice(0, 2200);
      }).join("\n\n").slice(0, 14000);
      var prompt = "You are LectureBrain's Formula Vault engine.\n"
        + "Compile EVERY important formula, equation, physical constant, law, reaction condition, and sign convention from the " + subject + " chapters below into a ultra-clean, printable 1-2 page Ink Formula Cheat Sheet.\n"
        + "Group by chapter (## Chapter Name), put EVERY formula in LaTeX ($...$), use compact tables for constants/comparisons, and add > [!TRAP] for common exam mistakes. Return ONLY clean Markdown.\n\n" + combined;
      var res = await callAiWithFallback(prompt, [], null, "");
      var vaultNote = {
        id: "vault_" + subject.toLowerCase().replace(/[^a-z0-9]+/g, "_"),
        subject: subject, chapter: subject + " — Formula Vault",
        markdown: res.text, editedHtml: "", plainText: "", backupMarkdown: "",
        pinned: true, reviewStage: 0, nextReviewAt: Date.now() + 86400000, updatedAt: Date.now()
      };
      var idx = state.notes.findIndex(function (x) { return x.id === vaultNote.id; });
      if (idx >= 0) state.notes[idx] = vaultNote; else state.notes.unshift(vaultNote);
      await persistNote(vaultNote);
      renderNote(vaultNote); renderLibrary(); renderProfileUi();
      closeFormulaVaultModal(); switchTab("Read");
      haptic(); toast("Formula Vault ready! Tap Save PDF to print.", "ok");
    } catch (e) {
      toast(e.message || "Couldn't build Formula Vault.", "warn");
    } finally { btn.disabled = false; btn.textContent = "Build Sheet"; }
  }

  /* =====================================================================
     ADDON 3: AUTO MISTAKE NOTEBOOK & 1-3-7-21 SPACED REVISION RADAR
     ===================================================================== */
  var REV_DAYS = [1, 3, 7, 21];
  window.markCurrentRevised = async function () {
    var note = getCurrentNote(); if (!note) { toast("Open a chapter first.", "warn"); return; }
    var stg = typeof note.reviewStage === "number" ? note.reviewStage : 0;
    var days = REV_DAYS[Math.min(stg, REV_DAYS.length - 1)];
    note.reviewStage = Math.min(REV_DAYS.length - 1, stg + 1);
    note.nextReviewAt = Date.now() + days * 86400000;
    note.updatedAt = Date.now();
    await persistNote(note);
    renderLibrary(); haptic();
    toast("Marked revised! Next recap in " + days + " day" + (days > 1 ? "s" : "") + ".", "ok");
  };
  function loadMistakes() { try { return JSON.parse(localStorage.getItem(LS_MISTAKES) || "[]"); } catch (e) { return []; } }
  function saveMistakes(arr) { try { localStorage.setItem(LS_MISTAKES, JSON.stringify(arr.slice(0, 120))); } catch (e) {} updateMistakesBadge(); }
  function updateMistakesBadge() {
    var b = document.getElementById("mistakesLibBtn");
    if (b) b.textContent = "Mistakes (" + loadMistakes().length + ")";
  }
  function recordQuizMistake(subject, chapter, qObj) {
    var arr = loadMistakes();
    var qTxt = String(qObj.q || "").trim(); if (!qTxt) return;
    if (arr.some(function (x) { return x.q === qTxt; })) return;
    arr.unshift({
      id: "m_" + Date.now() + "_" + Math.floor(Math.random() * 999),
      subject: subject, chapter: chapter, q: qTxt,
      opts: qObj.opts || [], ans: typeof qObj.ans === "number" ? qObj.ans : parseInt(qObj.ans || "0", 10),
      exp: qObj.exp || "", addedAt: Date.now()
    });
    saveMistakes(arr);
  }
  window.openMistakesModal = function () {
    renderMistakesList();
    document.getElementById("mistakesModal").classList.add("open");
  };
  window.closeMistakesModal = function () { document.getElementById("mistakesModal").classList.remove("open"); };
  function renderMistakesList() {
    var arr = loadMistakes(), body = document.getElementById("mistakesBody");
    document.getElementById("mistakesActions").style.display = arr.length ? "flex" : "none";
    if (!arr.length) {
      body.innerHTML = '<div class="hint" style="text-align:center;padding:20px 6px;">Zero mistakes right now! Any question you miss in Chapter Quizzes will appear here automatically.</div>';
      return;
    }
    body.innerHTML = arr.map(function (m) {
      var ansTxt = (m.opts && m.opts[m.ans]) ? m.opts[m.ans] : "";
      return '<div class="mistake-card"><div class="lib-item-meta" style="margin-bottom:4px;">' + escHtml(m.subject) + ' &bull; ' + escHtml(m.chapter) + '</div>'
        + '<div style="font-size:13.2px;font-weight:700;color:#fff;margin-bottom:5px;">' + escHtml(m.q) + '</div>'
        + '<div style="font-size:12.2px;color:#6ee7b7;margin-bottom:4px;">Correct: ' + escHtml(ansTxt) + '</div>'
        + (m.exp ? '<div class="hint" style="margin:2px 0 6px;">' + escHtml(m.exp) + '</div>' : '')
        + '<button type="button" class="btn sm ghost" data-mdel="' + escHtml(m.id) + '">Mark Mastered</button></div>';
    }).join("");
    renderMathSoft(body);
    body.querySelectorAll("[data-mdel]").forEach(function (b) {
      b.onclick = function () {
        saveMistakes(loadMistakes().filter(function (x) { return x.id !== b.dataset.mdel; }));
        renderMistakesList(); toast("Cleared from Mistake Notebook!", "ok");
      };
    });
  }
  window.startMistakesRetest = function () {
    var arr = loadMistakes().slice(0, 8); if (!arr.length) return;
    var body = document.getElementById("mistakesBody");
    document.getElementById("mistakesSub").textContent = "Get a question right to clear it from your Mistake Notebook:";
    body.innerHTML = arr.map(function (it, qi) {
      return '<div class="quiz-q" data-mid="' + escHtml(it.id) + '"><b>' + (qi + 1) + '. ' + escHtml(it.q) + '</b>'
        + (it.opts || []).map(function (o, oi) { return '<button type="button" class="quiz-opt" data-oi="' + oi + '" data-ans="' + it.ans + '">' + escHtml(o) + '</button>'; }).join("")
        + '<div class="hint" style="display:none;color:#93c5fd;margin-top:6px;">' + escHtml(it.exp || "") + '</div></div>';
    }).join("");
    renderMathSoft(body);
    body.querySelectorAll(".quiz-opt").forEach(function (b) {
      b.onclick = function () {
        var box = b.parentNode; if (box.dataset.done) return; box.dataset.done = "1";
        var ans = parseInt(b.dataset.ans, 10), oi = parseInt(b.dataset.oi, 10);
        box.querySelectorAll(".quiz-opt").forEach(function (opt, idx) {
          if (idx === ans) opt.classList.add("right"); else if (idx === oi) opt.classList.add("wrong");
        });
        var expEl = box.querySelector(".hint"); if (expEl) expEl.style.display = "block";
        haptic();
        if (oi === ans) {
          saveMistakes(loadMistakes().filter(function (x) { return x.id !== box.dataset.mid; }));
          toast("Mastered & cleared!", "ok");
        }
      };
    });
  };
  window.clearAllMistakes = function () { saveMistakes([]); renderMistakesList(); toast("Mistake Notebook cleared.", "ok"); };

  /* =====================================================================
     ADDON 4: WALK MODE (HANDS-FREE OFFLINE + 2-MIN AI AUDIO RECAP)
     ===================================================================== */
  function cleanTextForSpeech(raw) {
    return String(raw || "")
      .replace(/```[\s\S]*?```/g, " ")
      .replace(/!\[[^\]]*\]\([^)]+\)/g, " ")
      .replace(/\\Delta/g, " delta ").replace(/\\rho/g, " rho ").replace(/\\theta/g, " theta ")
      .replace(/\\pi/g, " pi ").replace(/\\mu/g, " mu ").replace(/\\lambda/g, " lambda ")
      .replace(/\\frac\{([^}]+)\}\{([^}]+)\}/g, " $1 divided by $2 ")
      .replace(/\$+/g, " ").replace(/[#*_>`|~]/g, " ")
      .replace(/\[!(KEY|TRAP|NOTE|BRAIN)\]/ig, "Important point: ")
      .replace(/\s+/g, " ").trim();
  }
  window.openWalkModal = function () {
    if (!getCurrentNote()) { toast("Open a chapter first.", "warn"); return; }
    document.getElementById("walkStatus").textContent = "Ready to read: " + getCurrentNote().chapter;
    document.getElementById("walkModal").classList.add("open");
  };
  window.closeWalkModal = function () { document.getElementById("walkModal").classList.remove("open"); };
  window.setWalkSpeed = function (spd) {
    state.walkSpeed = spd;
    document.querySelectorAll("[data-wspeed]").forEach(function (b) { b.classList.toggle("active", parseFloat(b.dataset.wspeed) === spd); });
  };
  window.stopWalkRead = function () {
    if (window.LBAndroid && typeof window.LBAndroid.stopSpeaking === "function") window.LBAndroid.stopSpeaking();
    if (window.speechSynthesis) try { window.speechSynthesis.cancel(); } catch (e) {}
    document.getElementById("walkStatus").textContent = "Audio stopped.";
    toast("Stopped", "");
  };
  window.startWalkRead = async function (useAiRecap) {
    var note = getCurrentNote(); if (!note) return;
    var stEl = document.getElementById("walkStatus");
    var textToSpeak = "";
    if (useAiRecap) {
      stEl.textContent = "Creating 2-minute spoken recap...";
      try {
        var src = (note.plainText || note.markdown || "").slice(0, 6000);
        var res = await callAiWithFallback(
          "Write a natural, clear 2-minute spoken revision script (around 220-280 words) summarizing this chapter for a student listening with earphones. Spell out formulas in plain spoken words (no LaTeX symbols, no bullet symbols, no markdown).\n\nChapter: "
          + note.subject + " - " + note.chapter + "\n" + src, [], null, ""
        );
        textToSpeak = cleanTextForSpeech(res.text);
      } catch (e) {
        stEl.textContent = "AI busy — reading offline chapter instead.";
        textToSpeak = cleanTextForSpeech(note.chapter + ". " + (note.plainText || note.markdown || ""));
      }
    } else {
      textToSpeak = cleanTextForSpeech(note.chapter + ". " + (note.plainText || note.markdown || ""));
    }
    if (!textToSpeak) { stEl.textContent = "Nothing to read in this chapter."; return; }
    if (window.LBAndroid && typeof window.LBAndroid.speakText === "function" && window.LBAndroid.speakText(textToSpeak, state.walkSpeed)) {
      stEl.textContent = "Playing at " + state.walkSpeed + "x — you can lock your screen or switch apps.";
      haptic(); toast("Walk Mode playing!", "ok");
    } else if (window.speechSynthesis) {
      window.speechSynthesis.cancel();
      var u = new SpeechSynthesisUtterance(textToSpeak); u.rate = state.walkSpeed;
      window.speechSynthesis.speak(u);
      stEl.textContent = "Playing at " + state.walkSpeed + "x...";
    } else {
      stEl.textContent = "Text-to-speech engine not ready on this device.";
    }
  };

  /* Boot */
  var PRESET_DESCS = {
    brief: "Crisp exam bullets, key formulas & high-yield takeaways.",
    balanced: "Structured sections with clear explanations, tables & formulas.",
    deep: "In-depth derivations, intuition, worked examples & exam traps.",
    review: "2-minute rapid cheat sheet: formulas, definitions & trap points.",
    cards: "Active-recall Q&A flashcard notes with quick formula recap."
  };
  function applyNotePreset(p, persist) {
    var key = PRESET_DESCS[p] ? p : "brief";
    state.preset = key;
    document.querySelectorAll(".chip[data-preset]").forEach(function (b) { b.classList.toggle("active", b.dataset.preset === key); });
    document.querySelectorAll("[data-wizpreset]").forEach(function (b) { b.classList.toggle("active", b.dataset.wizpreset === key); });
    var ph = document.getElementById("presetHint");
    if (ph) ph.textContent = PRESET_DESCS[key];
    if (persist) { var c = loadCfg(); c.defaultPreset = key; saveCfg(c); }
  }
  document.querySelectorAll(".chip[data-preset]").forEach(function (btn) {
    btn.onclick = function () { haptic(); applyNotePreset(btn.dataset.preset, true); };
  });
  document.getElementById("imgInput").addEventListener("change", function (e) { handleImageFiles(e.target.files); });
  document.getElementById("camInput").addEventListener("change", function (e) { handleImageFile(e.target.files[0]); });
  document.getElementById("audInput").addEventListener("change", function (e) { handleAudioFile(e.target.files[0]); });
  var pdfInp = document.getElementById("pdfInput"); if (pdfInp) pdfInp.addEventListener("change", function (e) { handlePdfFile(e.target.files[0]); });
  var acInp = document.getElementById("askCamInput"); if (acInp) acInp.addEventListener("change", function (e) { handleAskImageFile(e.target.files[0]); });
  var aiInp = document.getElementById("askImgInput"); if (aiInp) aiInp.addEventListener("change", function (e) { handleAskImageFile(e.target.files[0]); });
  document.getElementById("pfpInput").addEventListener("change", function (e) { handlePfpFile(e.target.files[0]); });
  document.getElementById("restoreLibInput").addEventListener("change", function (e) { restoreLibraryFile(e.target.files[0]); });

  var cfg = loadCfg();
  document.getElementById("setGeminiKey").value = cfg.geminiKey || "";
  document.getElementById("setGroqKey").value = cfg.groqKey || "";
  document.getElementById("setAltUrl").value = cfg.altUrl || "https://openrouter.ai/api/v1";
  document.getElementById("setAltKey").value = cfg.altKey || "";
  document.getElementById("setAltModel").value = cfg.altModel || "meta-llama/llama-3.3-70b-instruct:free";


  applyReadMode(cfg.readMode || "dark");
  applyNotePreset(cfg.defaultPreset || "brief", false);
  setTimeout(syncTopbarHeight, 120);
  updateNoKeyBanner();
  renderProfileUi();

  var sess = getSessionUser();
  if (!sess) {
    state.emailMode = "signup";
    toggleEmailMode();
    document.getElementById("authOverlay").classList.add("open");
  } else {
    refreshSessionIfNeeded();
    if (!localStorage.getItem(LS_WIZ_DONE) && !hasAnyKey(cfg)) openWizard();
  }
  if (window.LBAndroid && typeof window.LBAndroid.consumePendingAuthCallback === "function") {
    try {
      var pendingCb = window.LBAndroid.consumePendingAuthCallback();
      if (pendingCb) window.__lbOnAuthCallback(pendingCb);
    } catch (e) {}
  }

  loadAllNotes().then(function (arr) { state.notes = arr || []; if (state.notes.length) renderNote(state.notes[0]); renderLibrary(); renderProfileUi(); updateMistakesBadge(); if (getSessionUser()) setTimeout(function () { syncCloudNotes(false); }, 1500); });
  pollCaptureStatus(); refreshCaptureSessions();
  state.capPoll = setInterval(pollCaptureStatus, 1800);
  setTimeout(function () { checkAppUpdate(false); }, 3500);

  /* Clean Internal Bridge for android_addons.js */
  window.__lbBridge = {
    getNotes: function () { return state.notes; },
    loadCfg: function () { return loadCfg(); },
    callGemini: function (cfg, prompt, parts) { return callGemini(cfg, prompt, parts); },
    getCurrentNote: function () { return getCurrentNote(); },
    persistNote: function (n) { return persistNote(n); },
    renderNote: function (n) { return renderNote(n); },
    renderLibrary: function () { return renderLibrary(); },
    renderProfileUi: function () { return renderProfileUi(); },
    switchTab: function (t) { return switchTab(t); },
    toast: function (m, t) { return toast(m, t); },
    openWizard: function () { return openWizard(); },
    setNoteZoom: function (z) { state.zoom = Math.max(0.8, Math.min(3.0, Number(z) || 1)); document.documentElement.style.setProperty("--note-scale", String(state.zoom)); },
    insertDataImage: function (title, dataUrl) {
      closeDiagramModal();
      var cur = getCurrentNote();
      if (!cur) { toast("Open a chapter first to insert a diagram.", "warn"); return; }
      var cap = String(title || "Diagram").replace(/[\r\n\[\]()]+/g, " ").trim().slice(0, 70) || "Diagram";
      var mdAdd = "\n\n![" + cap + "](" + dataUrl + ")\n";
      cur.markdown = (cur.markdown || "").trimEnd() + mdAdd;
      if (cur.editedHtml) cur.editedHtml += '<p><img src="' + escHtml(dataUrl) + '" alt="' + escHtml(cap) + '" /></p>';
      cur.updatedAt = Date.now();
      persistNote(cur);
      renderNote(cur);
      switchTab("Read");
      toast("Diagram inserted into chapter!", "ok");
    }
  };


  window.lbOpenLegal = function (url) {
    try {
      if (window.LBAndroid && typeof window.LBAndroid.openExternal === "function") { window.LBAndroid.openExternal(url); return; }
      if (window.LBAndroid && typeof window.LBAndroid.openUrl === "function") { window.LBAndroid.openUrl(url); return; }
    } catch (_e) {}
    window.open(url, "_blank", "noopener");
  };
})();
