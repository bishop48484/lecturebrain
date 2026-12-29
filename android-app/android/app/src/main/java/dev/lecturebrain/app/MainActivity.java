package dev.lecturebrain.app;

import android.Manifest;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.content.res.Configuration;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.media.projection.MediaProjectionManager;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.print.PrintAttributes;
import android.print.PrintManager;
import android.provider.Settings;
import android.speech.tts.TextToSpeech;
import java.util.Locale;
import android.util.Base64;
import android.view.View;
import android.view.Window;
import android.view.WindowManager;
import android.webkit.JavascriptInterface;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import androidx.core.app.ActivityCompat;
import androidx.core.content.ContextCompat;
import androidx.core.content.FileProvider;
import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;
import com.getcapacitor.BridgeActivity;
import org.json.JSONArray;
import org.json.JSONObject;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Comparator;
import java.util.List;

public class MainActivity extends BridgeActivity {
    private static final int REQ_CAP_PERMS = 4401;
    private static final int REQ_CAP_PROJ = 4402;
    private String mPendingCapCfg = "{}";
    private boolean mAllowMicForSession = false;
    private volatile String mUpdJson = "{\"phase\":\"idle\",\"progress\":0,\"message\":\"\",\"error\":\"\"}";
    private volatile boolean mUpdBusy = false;
    private File mDownloadedApk = null;
    private String mPendingShareJson = null;
    private String mPendingAuthCallback = null;
    private WebView mPrintWebView = null;
    private TextToSpeech mTts = null;
    private volatile boolean mTtsReady = false;
    private volatile int mSafeTop = 28, mSafeBot = 16, mSafeLeft = 0, mSafeRight = 0;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        configureWebView();
        attachSafeInsetsListener();
        handleIncomingIntent(getIntent());
        initWalkModeTts();
    }


    private void initWalkModeTts() {
        try {
            mTts = new TextToSpeech(this, status -> {
                if (status == TextToSpeech.SUCCESS && mTts != null) {
                    int res = mTts.setLanguage(new Locale("en", "IN"));
                    if (res == TextToSpeech.LANG_MISSING_DATA || res == TextToSpeech.LANG_NOT_SUPPORTED) {
                        mTts.setLanguage(Locale.US);
                    }
                    mTtsReady = true;
                }
            });
        } catch (Exception ignored) {}
    }

    @Override
    public void onDestroy() {
        if (mTts != null) {
            try { mTts.stop(); mTts.shutdown(); } catch (Exception ignored) {}
            mTts = null;
        }
        super.onDestroy();
    }

    private void configureWebView() {
        WebView wv = this.getBridge() != null ? this.getBridge().getWebView() : null;
        if (wv == null) return;
        WebSettings ws = wv.getSettings();
        ws.setUseWideViewPort(true);
        ws.setLoadWithOverviewMode(true);
        ws.setSupportZoom(false);
        ws.setBuiltInZoomControls(false);
        ws.setTextZoom(100);
        wv.addJavascriptInterface(new LBAndroidBridge(), "LBAndroid");
    }

    private void attachSafeInsetsListener() {
        View root = getWindow() != null ? getWindow().getDecorView() : null;
        if (root == null) return;
        ViewCompat.setOnApplyWindowInsetsListener(root, (v, insets) -> {
            Insets sys = insets.getInsets(WindowInsetsCompat.Type.systemBars() | WindowInsetsCompat.Type.displayCutout());
            float d = Math.max(1f, getResources().getDisplayMetrics().density);
            mSafeTop = Math.round(sys.top / d);
            mSafeBot = Math.round(sys.bottom / d);
            mSafeLeft = Math.round(sys.left / d);
            mSafeRight = Math.round(sys.right / d);
            pushSafeInsetsToJs();
            return insets;
        });
        ViewCompat.requestApplyInsets(root);
    }

    private void pushSafeInsetsToJs() {
        final WebView wv = this.getBridge() != null ? this.getBridge().getWebView() : null;
        if (wv == null) return;
        final String js = "if(window.__lbApplyInsets) window.__lbApplyInsets(" + mSafeTop + "," + mSafeBot + "," + mSafeLeft + "," + mSafeRight + ");";
        wv.post(new Runnable() { @Override public void run() { wv.evaluateJavascript(js, null); } });
    }

    @Override
    public void onConfigurationChanged(Configuration newConfig) {
        super.onConfigurationChanged(newConfig);
        View root = getWindow() != null ? getWindow().getDecorView() : null;
        if (root != null) ViewCompat.requestApplyInsets(root);
        pushSafeInsetsToJs();
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        handleIncomingIntent(intent);
    }

    @Override
    public void onResume() {
        super.onResume();
        pushSafeInsetsToJs();
        final WebView wv = this.getBridge() != null ? this.getBridge().getWebView() : null;
        if (wv != null) {
            wv.evaluateJavascript("if (window.__lbOnNativeResume) window.__lbOnNativeResume();", null);
            if (mPendingShareJson != null) {
                final String js = "if (window.__lbOnShareIntent) window.__lbOnShareIntent(" + mPendingShareJson + ");";
                mPendingShareJson = null;
                wv.postDelayed(new Runnable() { @Override public void run() { wv.evaluateJavascript(js, null); } }, 500);
            }
            if (mPendingAuthCallback != null) {
                final String js = "if (window.__lbOnAuthCallback) window.__lbOnAuthCallback(" + JSONObject.quote(mPendingAuthCallback) + ");";
                wv.postDelayed(new Runnable() { @Override public void run() { wv.evaluateJavascript(js, null); } }, 450);
            }
        }
    }

    private void handleIncomingIntent(Intent intent) {
        if (intent == null) return;
        if (Intent.ACTION_VIEW.equals(intent.getAction()) && intent.getData() != null) {
            String u = intent.getData().toString();
            if (u.startsWith("lecturebrain://")) { mPendingAuthCallback = u; return; }
        }
        if (!Intent.ACTION_SEND.equals(intent.getAction())) return;
        String type = intent.getType();
        try {
            if ("text/plain".equals(type)) {
                String txt = intent.getStringExtra(Intent.EXTRA_TEXT);
                if (txt != null && !txt.trim().isEmpty()) mPendingShareJson = new JSONObject().put("text", txt.trim()).toString();
            } else if (type != null && type.startsWith("image/")) {
                Uri uri = intent.getParcelableExtra(Intent.EXTRA_STREAM);
                if (uri != null) {
                    try (InputStream is = getContentResolver().openInputStream(uri)) {
                        Bitmap bmp = BitmapFactory.decodeStream(is);
                        if (bmp != null) {
                            int max = 1280, w = bmp.getWidth(), h = bmp.getHeight();
                            if (w > max || h > max) {
                                float sc = Math.min((float) max / w, (float) max / h);
                                Bitmap scaled = Bitmap.createScaledBitmap(bmp, Math.round(w * sc), Math.round(h * sc), true);
                                if (scaled != bmp) bmp.recycle();
                                bmp = scaled;
                            }
                            ByteArrayOutputStream bos = new ByteArrayOutputStream();
                            bmp.compress(Bitmap.CompressFormat.JPEG, 82, bos);
                            bmp.recycle();
                            mPendingShareJson = new JSONObject().put("imageBase64", Base64.encodeToString(bos.toByteArray(), Base64.NO_WRAP)).toString();
                        }
                    }
                }
            }
        } catch (Exception ignored) {}
    }

    private void beginCaptureWithPerms(String cfgJson) {
        mPendingCapCfg = cfgJson == null ? "{}" : cfgJson;
        String audioMode = "playback";
        try { audioMode = new JSONObject(mPendingCapCfg).optString("audioMode", "playback"); } catch (Exception ignored) {}
        List<String> need = new ArrayList<String>();
        if (Build.VERSION.SDK_INT >= 33 && ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            need.add(Manifest.permission.POST_NOTIFICATIONS);
        }
        if (!"none".equals(audioMode) && ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            need.add(Manifest.permission.RECORD_AUDIO);
        }
        if (!need.isEmpty()) ActivityCompat.requestPermissions(this, need.toArray(new String[0]), REQ_CAP_PERMS);
        else launchProjectionConsent();
    }

    private void launchProjectionConsent() {
        mAllowMicForSession = ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED;
        MediaProjectionManager mpm = (MediaProjectionManager) getSystemService(Context.MEDIA_PROJECTION_SERVICE);
        if (mpm != null) startActivityForResult(mpm.createScreenCaptureIntent(), REQ_CAP_PROJ);
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        if (requestCode == REQ_CAP_PERMS) launchProjectionConsent();
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode == REQ_CAP_PROJ && resultCode == RESULT_OK && data != null) {
            Intent svc = new Intent(this, LectureCaptureService.class);
            svc.setAction(LectureCaptureService.ACTION_START);
            svc.putExtra("resultCode", resultCode);
            svc.putExtra("projData", data);
            svc.putExtra("cfgJson", mPendingCapCfg);
            svc.putExtra("allowMic", mAllowMicForSession);
            if (Build.VERSION.SDK_INT >= 26) startForegroundService(svc); else startService(svc);
            WebView wv = this.getBridge() != null ? this.getBridge().getWebView() : null;
            if (wv != null) wv.evaluateJavascript("if (window.__lbOnNativeResume) window.__lbOnNativeResume();", null);
        }
    }

    private void setUpdState(String phase, int pct, String msg, String err) {
        try {
            mUpdJson = new JSONObject().put("phase", phase).put("progress", pct).put("message", msg == null ? "" : msg).put("error", err == null ? "" : err).toString();
        } catch (Exception ignored) {}
    }

    private boolean isAllowedUpdateUrl(String url) {
        try {
            Uri u = Uri.parse(url);
            if (!"https".equalsIgnoreCase(u.getScheme())) return false;
            String h = u.getHost() == null ? "" : u.getHost().toLowerCase();
            return h.equals("github.com") || h.equals("lecturebrain.pages.dev") || h.equals("raw.githubusercontent.com") || h.endsWith(".githubusercontent.com");
        } catch (Exception e) { return false; }
    }

    private void launchApkInstaller(File apkFile) {
        if (apkFile == null || !apkFile.exists()) { setUpdState("error", 0, "", "Update file missing."); return; }
        if (Build.VERSION.SDK_INT >= 26 && !getPackageManager().canRequestPackageInstalls()) {
            setUpdState("needs_permission", 100, "Allow installing updates once.", "");
            try {
                Intent perm = new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + getPackageName()));
                perm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK); startActivity(perm);
            } catch (Exception ignored) {}
            return;
        }
        try {
            Uri uri = FileProvider.getUriForFile(this, getPackageName() + ".fileprovider", apkFile);
            Intent i = new Intent(Intent.ACTION_VIEW);
            i.setDataAndType(uri, "application/vnd.android.package-archive");
            i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_ACTIVITY_NEW_TASK);
            setUpdState("ready_install", 100, "Opening installer...", "");
            startActivity(i);
        } catch (Exception e) { setUpdState("error", 0, "", "Could not open installer."); }
    }

    private static String readFileUtf8(File f) {
        if (!f.exists()) return "";
        try (FileInputStream fis = new FileInputStream(f)) {
            ByteArrayOutputStream bos = new ByteArrayOutputStream(); byte[] buf = new byte[4096]; int n;
            while ((n = fis.read(buf)) != -1) bos.write(buf, 0, n);
            return new String(bos.toByteArray(), StandardCharsets.UTF_8);
        } catch (Exception e) { return ""; }
    }

    private static void deleteRecursive(File f) {
        if (f == null || !f.exists()) return;
        if (f.isDirectory()) { File[] kids = f.listFiles(); if (kids != null) for (File k : kids) deleteRecursive(k); }
        f.delete();
    }

    public class LBAndroidBridge {
        @JavascriptInterface
        public String consumePendingAuthCallback() {
            String u = mPendingAuthCallback;
            mPendingAuthCallback = null;
            return u == null ? "" : u;
        }

        @JavascriptInterface
        public void clearPendingAuthCallback() {
            mPendingAuthCallback = null;
        }

        @JavascriptInterface
        public boolean speakText(final String text, final float rate) {
            if (mTts == null || !mTtsReady || text == null || text.trim().isEmpty()) return false;
            runOnUiThread(new Runnable() {
                @Override public void run() {
                    try {
                        if (mTts == null) return;
                        mTts.stop();
                        mTts.setSpeechRate(Math.max(0.6f, Math.min(2.0f, rate)));
                        String clean = text.trim();
                        int maxLen = 3400;
                        int start = 0;
                        boolean first = true;
                        while (start < clean.length()) {
                            int end = Math.min(clean.length(), start + maxLen);
                            if (end < clean.length()) {
                                int dot = clean.lastIndexOf(". ", end);
                                if (dot > start + 1000) end = dot + 1;
                            }
                            String chunk = clean.substring(start, end).trim();
                            if (!chunk.isEmpty()) {
                                int mode = first ? TextToSpeech.QUEUE_FLUSH : TextToSpeech.QUEUE_ADD;
                                if (Build.VERSION.SDK_INT >= 21) mTts.speak(chunk, mode, null, "lb_tts_" + start);
                                else mTts.speak(chunk, mode, null);
                                first = false;
                            }
                            start = end;
                        }
                    } catch (Exception ignored) {}
                }
            });
            return true;
        }

        @JavascriptInterface
        public void stopSpeaking() {
            runOnUiThread(new Runnable() {
                @Override public void run() {
                    if (mTts != null) { try { mTts.stop(); } catch (Exception ignored) {} }
                }
            });
        }

        @JavascriptInterface
        public boolean isSpeaking() {
            try { return mTts != null && mTts.isSpeaking(); } catch (Exception e) { return false; }
        }

        @JavascriptInterface
        public String getSafeInsets() {
            return "{\"top\":" + mSafeTop + ",\"bottom\":" + mSafeBot + ",\"left\":" + mSafeLeft + ",\"right\":" + mSafeRight + "}";
        }

        @JavascriptInterface
        public String getAppVersionName() {
            try { PackageInfo pi = getPackageManager().getPackageInfo(getPackageName(), 0); return pi.versionName == null ? "1.3.0" : pi.versionName; }
            catch (Exception e) { return "1.3.0"; }
        }

        @JavascriptInterface
        public void hapticTick() {
            try {
                Vibrator v = (Vibrator) getSystemService(Context.VIBRATOR_SERVICE);
                if (v == null) return;
                if (Build.VERSION.SDK_INT >= 26) v.vibrate(VibrationEffect.createOneShot(12, VibrationEffect.DEFAULT_AMPLITUDE));
                else v.vibrate(12);
            } catch (Exception ignored) {}
        }

        @JavascriptInterface
        public void setKeepScreenOn(final boolean on) {
            runOnUiThread(new Runnable() {
                @Override public void run() {
                    if (on) getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                    else getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                }
            });
        }

        @JavascriptInterface
        public void openExternalUrl(final String url) {
            if (url == null || (!url.startsWith("https://") && !url.startsWith("http://"))) return;
            runOnUiThread(new Runnable() {
                @Override public void run() {
                    try { Intent i = new Intent(Intent.ACTION_VIEW, Uri.parse(url)); i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK); startActivity(i); }
                    catch (Exception ignored) {}
                }
            });
        }

        @JavascriptInterface
        public void setSystemBarTheme(final boolean isLight) {
            runOnUiThread(new Runnable() {
                @Override public void run() {
                    Window w = getWindow(); if (w == null) return;
                    WindowInsetsControllerCompat c = new WindowInsetsControllerCompat(w, w.getDecorView());
                    c.setAppearanceLightStatusBars(isLight); c.setAppearanceLightNavigationBars(isLight);
                }
            });
        }

        /* Dedicated Offscreen A4 Vector Print Engine — identical crisp A4 PDF on every phone, foldable & tablet */
        @JavascriptInterface
        public void printA4Html(final String jobTitle, final String fullHtml) {
            runOnUiThread(new Runnable() {
                @Override public void run() {
                    try {
                        WebView pwv = new WebView(MainActivity.this);
                        WebSettings pws = pwv.getSettings();
                        pws.setJavaScriptEnabled(false);
                        pws.setAllowFileAccess(true);
                        pws.setLoadWithOverviewMode(false);
                        pws.setUseWideViewPort(false);
                        pws.setTextZoom(100);
                        mPrintWebView = pwv;
                        final String safe = (jobTitle == null || jobTitle.trim().isEmpty()) ? "LectureBrain_Notes" : jobTitle.trim();
                        pwv.setWebViewClient(new WebViewClient() {
                            @Override public void onPageFinished(WebView view, String url) {
                                PrintManager pm = (PrintManager) getSystemService(Context.PRINT_SERVICE);
                                if (pm != null) {
                                    PrintAttributes attrs = new PrintAttributes.Builder()
                                            .setMediaSize(PrintAttributes.MediaSize.ISO_A4)
                                            .setResolution(new PrintAttributes.Resolution("pdf", "pdf", 300, 300))
                                            .setColorMode(PrintAttributes.COLOR_MODE_COLOR)
                                            .setMinMargins(PrintAttributes.Margins.NO_MARGINS)
                                            .build();
                                    pm.print(safe, view.createPrintDocumentAdapter(safe), attrs);
                                }
                            }
                        });
                        pwv.loadDataWithBaseURL("file:///android_asset/public/", fullHtml, "text/html", "UTF-8", null);
                    } catch (Exception ignored) {}
                }
            });
        }

        @JavascriptInterface
        public void startApkUpdate(final String url, final String expectedSha, final String version) {
            if (mUpdBusy) return;
            if (!isAllowedUpdateUrl(url)) { setUpdState("error", 0, "", "Invalid update source."); return; }
            mUpdBusy = true; setUpdState("downloading", 0, "Connecting...", "");
            new Thread(new Runnable() {
                @Override public void run() {
                    HttpURLConnection conn = null;
                    try {
                        File dir = new File(getCacheDir(), "updates"); dir.mkdirs();
                        File out = new File(dir, "LectureBrain_update.apk");
                        String curUrl = url;
                        int hops = 0;
                        while (true) {
                            if (!isAllowedUpdateUrl(curUrl)) throw new IllegalStateException("Untrusted redirect");
                            conn = (HttpURLConnection) new URL(curUrl).openConnection();
                            conn.setInstanceFollowRedirects(false);
                            conn.setConnectTimeout(15000);
                            conn.setReadTimeout(35000);
                            conn.setRequestProperty("User-Agent", "LectureBrain/" + getAppVersionName());
                            int code = conn.getResponseCode();
                            if ((code == 301 || code == 302 || code == 303 || code == 307 || code == 308) && hops < 5) {
                                String loc = conn.getHeaderField("Location");
                                conn.disconnect(); conn = null;
                                if (loc == null || loc.trim().isEmpty()) throw new IllegalStateException("Empty redirect");
                                curUrl = new URL(new URL(curUrl), loc.trim()).toString();
                                hops++;
                                continue;
                            }
                            if (code < 200 || code >= 300) throw new IllegalStateException("Update file unavailable");
                            break;
                        }
                        int total = conn.getContentLength();
                        MessageDigest md = MessageDigest.getInstance("SHA-256");
                        long done = 0, t0 = System.currentTimeMillis(), lastUi = 0;
                        try (InputStream is = conn.getInputStream(); FileOutputStream fos = new FileOutputStream(out)) {
                            byte[] buf = new byte[32768]; int n;
                            while ((n = is.read(buf)) != -1) {
                                fos.write(buf, 0, n); md.update(buf, 0, n); done += n;
                                long now = System.currentTimeMillis();
                                if (now - lastUi >= 200) {
                                    lastUi = now;
                                    int pct = total > 0 ? (int) Math.min(99, done * 100L / total) : 50;
                                    setUpdState("downloading", pct, String.format("%.1f MB downloaded", done / (1024.0 * 1024.0)), "");
                                }
                            }
                        }
                        setUpdState("verifying", 99, "Verifying package...", "");
                        if (out.length() < 200000) throw new IllegalStateException("Download incomplete");
                        try (FileInputStream pk = new FileInputStream(out)) { if (pk.read() != 'P' || pk.read() != 'K') throw new IllegalStateException("Invalid update package"); }
                        byte[] dig = md.digest(); StringBuilder sb = new StringBuilder();
                        for (byte b : dig) sb.append(String.format("%02x", b));
                        if (expectedSha != null && !expectedSha.trim().isEmpty() && !sb.toString().equalsIgnoreCase(expectedSha.trim())) {
                            out.delete(); throw new IllegalStateException("Verification failed");
                        }
                        mDownloadedApk = out;
                        runOnUiThread(new Runnable() { @Override public void run() { launchApkInstaller(mDownloadedApk); } });
                    } catch (Exception e) { setUpdState("error", 0, "", e.getMessage()); }
                    finally { if (conn != null) conn.disconnect(); mUpdBusy = false; }
                }
            }, "LBUpdaterThread").start();
        }

        @JavascriptInterface public boolean canInstallPackages() {
            return Build.VERSION.SDK_INT < 26 || getPackageManager().canRequestPackageInstalls();
        }
        @JavascriptInterface public String getApkUpdateStatus() { return mUpdJson; }
        @JavascriptInterface public void installDownloadedApk() { runOnUiThread(new Runnable() { @Override public void run() { launchApkInstaller(mDownloadedApk); } }); }
        @JavascriptInterface public void startScreenCapture(final String cfgJson) { runOnUiThread(new Runnable() { @Override public void run() { beginCaptureWithPerms(cfgJson); } }); }
        @JavascriptInterface public void togglePauseCapture() { startService(new Intent(MainActivity.this, LectureCaptureService.class).setAction(LectureCaptureService.ACTION_PAUSE_TOGGLE)); }
        @JavascriptInterface public void stopScreenCapture() { startService(new Intent(MainActivity.this, LectureCaptureService.class).setAction(LectureCaptureService.ACTION_STOP)); }
        @JavascriptInterface public String getCaptureStatus() { return LectureCaptureService.getStatusJson(); }

        @JavascriptInterface
        public String listCaptureSessions() {
            File[] dirs = LectureCaptureService.getCaptureRoot(MainActivity.this).listFiles();
            JSONArray out = new JSONArray(); if (dirs == null) return out.toString();
            Arrays.sort(dirs, new Comparator<File>() { @Override public int compare(File a, File b) { return b.getName().compareTo(a.getName()); } });
            for (File d : dirs) {
                if (!d.isDirectory()) continue;
                try {
                    String raw = readFileUtf8(new File(d, "meta.json"));
                    JSONObject m = raw.isEmpty() ? new JSONObject() : new JSONObject(raw);
                    m.put("id", d.getName()); m.put("hasNotes", new File(d, "notes_live.md").exists()); out.put(m);
                } catch (Exception ignored) {}
            }
            return out.toString();
        }

        @JavascriptInterface
        public String getCaptureSessionDetail(String sid) {
            File d = new File(LectureCaptureService.getCaptureRoot(MainActivity.this), sid == null ? "" : sid.replaceAll("[^0-9A-Za-z_-]", ""));
            JSONObject out = new JSONObject();
            try {
                String raw = readFileUtf8(new File(d, "meta.json")); if (!raw.isEmpty()) out = new JSONObject(raw);
                out.put("notes", readFileUtf8(new File(d, "notes_live.md")));
                JSONArray frames = new JSONArray(); JSONArray audios = new JSONArray(); File[] files = d.listFiles();
                if (files != null) { Arrays.sort(files); for (File f : files) { String fn = f.getName(); if (fn.startsWith("frame_") && fn.endsWith(".jpg")) frames.put(fn); else if (fn.startsWith("audio_") && fn.endsWith(".wav")) audios.put(fn); } }
                out.put("frames", frames); out.put("audioFiles", audios);
            } catch (Exception ignored) {}
            return out.toString();
        }

        @JavascriptInterface
        public String getCaptureFrameBase64(String sid, String name) {
            File f = new File(new File(LectureCaptureService.getCaptureRoot(MainActivity.this), sid == null ? "" : sid.replaceAll("[^0-9A-Za-z_-]", "")), name == null ? "" : name.replaceAll("[^0-9A-Za-z._-]", ""));
            if (!f.exists()) return "";
            try (FileInputStream fis = new FileInputStream(f)) {
                ByteArrayOutputStream bos = new ByteArrayOutputStream(); byte[] buf = new byte[8192]; int n;
                while ((n = fis.read(buf)) != -1) bos.write(buf, 0, n);
                return Base64.encodeToString(bos.toByteArray(), Base64.NO_WRAP);
            } catch (Exception e) { return ""; }
        }

        @JavascriptInterface
        public void deleteCaptureSession(String sid) {
            String safe = sid == null ? "" : sid.replaceAll("[^0-9A-Za-z_-]", "");
            if (!safe.isEmpty()) deleteRecursive(new File(LectureCaptureService.getCaptureRoot(MainActivity.this), safe));
        }
    }
}