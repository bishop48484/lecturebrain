package dev.lecturebrain.app;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.content.res.Configuration;
import android.graphics.Bitmap;
import android.graphics.PixelFormat;
import android.hardware.display.DisplayManager;
import android.hardware.display.VirtualDisplay;
import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioPlaybackCaptureConfiguration;
import android.media.AudioRecord;
import android.media.Image;
import android.media.ImageReader;
import android.media.MediaRecorder;
import android.media.projection.MediaProjection;
import android.media.projection.MediaProjectionManager;
import android.os.Build;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.IBinder;
import android.util.Base64;
import android.util.DisplayMetrics;
import android.view.WindowManager;
import org.json.JSONArray;
import org.json.JSONObject;
import java.io.BufferedReader;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLEncoder;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentSkipListMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicInteger;

public class LectureCaptureService extends Service {
    public static final String ACTION_START = "dev.lecturebrain.app.CAP_START";
    public static final String ACTION_STOP = "dev.lecturebrain.app.CAP_STOP";
    public static final String ACTION_PAUSE_TOGGLE = "dev.lecturebrain.app.CAP_PAUSE";
    private static final String CHANNEL_ID = "lb_capture_channel";
    private static final int NOTIF_ID = 7101;
    private static final int MAX_SLIDES = 240;

    private static volatile boolean sRunning = false;
    private static volatile boolean sPaused = false;
    private static volatile boolean sBlackFrame = false;
    private static volatile int sSlides = 0;
    private static volatile int sAudioChunks = 0;
    private static volatile int sBatches = 0;
    private static volatile String sSessionId = "";
    private static volatile String sSubject = "";
    private static volatile String sChapter = "";
    private static volatile String sMessage = "Ready to capture";

    private MediaProjection mProjection;
    private VirtualDisplay mVirtualDisplay;
    private ImageReader mImageReader;
    private HandlerThread mCapThread;
    private Handler mCapHandler;
    private ExecutorService mAiPool;
    private Thread mAudioThread;
    private volatile boolean mAudioRunning = false;

    private int mCapW = 720, mCapH = 1280, mDpi = 240;
    private int mIntervalSec = 10;
    private String mAudioMode = "none";
    private boolean mAutoAi = false;
    private String mGeminiKey = "";
    private String mGeminiModel = "";
    private String mPresetRule = "";
    private File mSessionDir;
    private int[] mLastHash = null;

    private final List<File> mPendingSlides = Collections.synchronizedList(new ArrayList<File>());
    private final ConcurrentSkipListMap<Integer, String> mOrderedNotes = new ConcurrentSkipListMap<Integer, String>();
    private final AtomicInteger mBatchSeq = new AtomicInteger(0);
    private final Object mWriteLock = new Object();
    private volatile List<String> mLiveModels = null;

    public static File getCaptureRoot(Context ctx) {
        File d = new File(ctx.getFilesDir(), "lb_capture");
        if (!d.exists()) d.mkdirs();
        return d;
    }

    public static String getStatusJson() {
        try {
            JSONObject o = new JSONObject();
            o.put("running", sRunning);
            o.put("paused", sPaused);
            o.put("blackFrame", sBlackFrame);
            o.put("slides", sSlides);
            o.put("audioChunks", sAudioChunks);
            o.put("batches", sBatches);
            o.put("sessionId", sSessionId);
            o.put("subject", sSubject);
            o.put("chapter", sChapter);
            o.put("message", sMessage);
            return o.toString();
        } catch (Exception e) {
            return "{\"running\":false}";
        }
    }

    @Override
    public IBinder onBind(Intent intent) { return null; }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent == null) { stopSelf(); return START_NOT_STICKY; }
        String action = intent.getAction();
        if (ACTION_STOP.equals(action)) { shutdownCapture(true); return START_NOT_STICKY; }
        if (ACTION_PAUSE_TOGGLE.equals(action)) {
            sPaused = !sPaused;
            sMessage = sPaused ? "Paused" : "Listening & capturing slides";
            updateNotification();
            return START_STICKY;
        }
        if (ACTION_START.equals(action)) {
            if (sRunning) { updateNotification(); return START_STICKY; }
            int resultCode = intent.getIntExtra("resultCode", 0);
            Intent projData = intent.getParcelableExtra("projData");
            String cfgRaw = intent.getStringExtra("cfgJson");
            boolean allowMic = intent.getBooleanExtra("allowMic", false);
            if (projData == null) { stopSelf(); return START_NOT_STICKY; }
            parseConfig(cfgRaw);
            createChannel();
            Notification notif = buildNotification();

            if (Build.VERSION.SDK_INT >= 29) {
                int fgsType = ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION;
                if (Build.VERSION.SDK_INT >= 30 && allowMic && !"none".equals(mAudioMode)) {
                    fgsType |= ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE;
                }
                try { startForeground(NOTIF_ID, notif, fgsType); }
                catch (SecurityException se) {
                    startForeground(NOTIF_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION);
                    mAudioMode = "none";
                }
            } else {
                startForeground(NOTIF_ID, notif);
            }

            try {
                MediaProjectionManager mpm = (MediaProjectionManager) getSystemService(Context.MEDIA_PROJECTION_SERVICE);
                mProjection = mpm.getMediaProjection(resultCode, projData);
                if (mProjection == null) throw new IllegalStateException("Screen capture cancelled");

                sRunning = true; sPaused = false; sBlackFrame = false;
                sSlides = 0; sAudioChunks = 0; sBatches = 0;
                mLastHash = null; mLiveModels = null;
                mPendingSlides.clear(); mOrderedNotes.clear(); mBatchSeq.set(0);
                sSessionId = String.valueOf(System.currentTimeMillis());
                mSessionDir = new File(getCaptureRoot(this), sSessionId);
                mSessionDir.mkdirs();
                saveMeta();

                mCapThread = new HandlerThread("LBCaptureThread");
                mCapThread.start();
                mCapHandler = new Handler(mCapThread.getLooper());
                mAiPool = Executors.newFixedThreadPool(2);

                if (mAutoAi && !mGeminiKey.isEmpty()) {
                    mAiPool.execute(new Runnable() {
                        @Override public void run() { mLiveModels = discoverGeminiModels(mGeminiKey); }
                    });
                }

                mProjection.registerCallback(new MediaProjection.Callback() {
                    @Override public void onStop() { shutdownCapture(true); }
                }, mCapHandler);

                computeCaptureSize();
                createVirtualDisplay();
                if (!"none".equals(mAudioMode)) startAudioLoop();

                sMessage = "Switch to your lecture app — capturing in 3s";
                updateNotification();
                mCapHandler.postDelayed(mTickRunnable, 3000);
            } catch (Exception e) {
                sMessage = "Could not start capture";
                shutdownCapture(false);
                return START_NOT_STICKY;
            }
        }
        return START_STICKY;
    }

    private void parseConfig(String raw) {
        try {
            JSONObject o = new JSONObject(raw == null ? "{}" : raw);
            sSubject = o.optString("subject", "Study").trim();
            sChapter = o.optString("chapter", "Live Lecture").trim();
            mIntervalSec = Math.max(5, Math.min(60, o.optInt("intervalSec", 10)));
            mAudioMode = o.optString("audioMode", "playback");
            mAutoAi = o.optBoolean("autoAi", true);
            mGeminiKey = o.optString("geminiKey", "").trim();
            mGeminiModel = o.optString("geminiModel", "").trim();
            mPresetRule = o.optString("presetRule", "");
        } catch (Exception ignored) {
            sSubject = "Study"; sChapter = "Live Lecture"; mIntervalSec = 10; mAudioMode = "none"; mAutoAi = false;
        }
    }

    private void computeCaptureSize() {
        WindowManager wm = (WindowManager) getSystemService(Context.WINDOW_SERVICE);
        DisplayMetrics dm = new DisplayMetrics();
        wm.getDefaultDisplay().getRealMetrics(dm);
        int rw = Math.max(320, dm.widthPixels);
        int rh = Math.max(320, dm.heightPixels);
        mDpi = Math.max(120, dm.densityDpi);
        int maxSide = 1080;
        if (rw >= rh && rw > maxSide) {
            mCapW = maxSide; mCapH = Math.max(240, (int) Math.round((double) rh * maxSide / rw));
        } else if (rh > rw && rh > 1280) {
            mCapH = 1280; mCapW = Math.max(240, (int) Math.round((double) rw * 1280 / rh));
        } else {
            mCapW = rw; mCapH = rh;
        }
        mCapW -= (mCapW % 2); mCapH -= (mCapH % 2);
    }

    private void createVirtualDisplay() {
        if (mVirtualDisplay != null) { try { mVirtualDisplay.release(); } catch (Exception ignored) {} mVirtualDisplay = null; }
        if (mImageReader != null) { try { mImageReader.close(); } catch (Exception ignored) {} mImageReader = null; }
        mImageReader = ImageReader.newInstance(mCapW, mCapH, PixelFormat.RGBA_8888, 2);
        mVirtualDisplay = mProjection.createVirtualDisplay(
                "LectureBrainCap", mCapW, mCapH, mDpi,
                DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
                mImageReader.getSurface(), null, mCapHandler);
    }

    @Override
    public void onConfigurationChanged(Configuration newConfig) {
        super.onConfigurationChanged(newConfig);
        if (sRunning && mVirtualDisplay != null && mCapHandler != null) {
            mCapHandler.post(new Runnable() {
                @Override public void run() {
                    try {
                        computeCaptureSize();
                        ImageReader oldReader = mImageReader;
                        mImageReader = ImageReader.newInstance(mCapW, mCapH, PixelFormat.RGBA_8888, 2);
                        mVirtualDisplay.resize(mCapW, mCapH, mDpi);
                        mVirtualDisplay.setSurface(mImageReader.getSurface());
                        if (oldReader != null) { try { oldReader.close(); } catch (Exception ignored) {} }
                    } catch (Exception ignored) {}
                }
            });
        }
    }

    private final Runnable mTickRunnable = new Runnable() {
        @Override public void run() {
            if (!sRunning) return;
            if (!sPaused && sSlides < MAX_SLIDES) grabSlideIfChanged();
            if (sRunning && mCapHandler != null) mCapHandler.postDelayed(this, mIntervalSec * 1000L);
        }
    };

    private void grabSlideIfChanged() {
        Image img = null;
        try {
            if (mImageReader == null) return;
            img = mImageReader.acquireLatestImage();
            if (img == null) return;
            int w = img.getWidth(), h = img.getHeight();
            Image.Plane plane = img.getPlanes()[0];
            ByteBuffer buf = plane.getBuffer();
            int pixelStride = plane.getPixelStride(), rowStride = plane.getRowStride();
            int rowPadding = rowStride - pixelStride * w;
            Bitmap full = Bitmap.createBitmap(w + rowPadding / pixelStride, h, Bitmap.Config.ARGB_8888);
            full.copyPixelsFromBuffer(buf);
            Bitmap bmp = Bitmap.createBitmap(full, 0, 0, w, h);
            if (full != bmp) full.recycle();

            int[] hash = computeFingerprint(bmp);
            if (isAllBlack(hash)) {
                if ("coaching_mic".equals(mAudioMode)) {
                    sBlackFrame = false;
                    sMessage = "Listening to Hinglish lecture (" + sAudioChunks + " audio clips)";
                    updateNotification();
                } else {
                    sBlackFrame = true;
                    sMessage = "Protected app — switch Audio to Coaching App (Coaching Apps)";
                    updateNotification();
                }
                bmp.recycle();
                return;
            }
            sBlackFrame = false;

            if (mLastHash != null && fingerprintDiff(mLastHash, hash) < 6.5) {
                bmp.recycle();
                return;
            }
            mLastHash = hash;
            sSlides++;
            File out = new File(mSessionDir, String.format("frame_%04d.jpg", sSlides));
            try (FileOutputStream fos = new FileOutputStream(out)) {
                bmp.compress(Bitmap.CompressFormat.JPEG, 80, fos);
            }
            bmp.recycle();
            saveMeta();
            sMessage = mAutoAi ? ("Slide #" + sSlides + " captured — writing notes") : ("Saved slide #" + sSlides + " offline");
            updateNotification();

            if (mAutoAi && !mGeminiKey.isEmpty()) {
                mPendingSlides.add(out);
                if (mPendingSlides.size() >= 2) dispatchParallelBatch(false);
            }
        } catch (Exception ignored) {
        } finally {
            if (img != null) { try { img.close(); } catch (Exception ignored) {} }
        }
    }

    private int[] computeFingerprint(Bitmap bmp) {
        Bitmap small = Bitmap.createScaledBitmap(bmp, 16, 16, true);
        int[] out = new int[256]; int idx = 0;
        for (int y = 0; y < 16; y++) {
            for (int x = 0; x < 16; x++) {
                int p = small.getPixel(x, y);
                out[idx++] = (((p >> 16) & 0xFF) * 299 + ((p >> 8) & 0xFF) * 587 + (p & 0xFF) * 114) / 1000;
            }
        }
        small.recycle();
        return out;
    }

    private boolean isAllBlack(int[] h) {
        int sum = 0; for (int v : h) sum += v; return (sum / (double) h.length) < 3.0;
    }

    private double fingerprintDiff(int[] a, int[] b) {
        long diff = 0; for (int i = 0; i < a.length; i++) diff += Math.abs(a[i] - b[i]); return diff / (double) a.length;
    }

    private void dispatchParallelBatch(boolean force) {
        if (mPendingSlides.isEmpty() || mAiPool == null || mGeminiKey.isEmpty()) return;
        if (!force && mPendingSlides.size() < 2) return;
        final List<File> batch = new ArrayList<File>();
        synchronized (mPendingSlides) {
            batch.addAll(mPendingSlides);
            mPendingSlides.clear();
        }
        final int seq = mBatchSeq.incrementAndGet();
        mAiPool.execute(new Runnable() {
            @Override public void run() {
                try {
                    String md = callGeminiBatch(batch);
                    if (md != null && !md.trim().isEmpty()) {
                        mOrderedNotes.put(seq, md.trim());
                        rewriteOrderedNotesFile();
                        sBatches = mOrderedNotes.size();
                        saveMeta();
                        sMessage = "Live notes synced (" + sSlides + " slides)";
                        updateNotification();
                    }
                } catch (Exception e) {
                    sMessage = "Slides saved safely — tap Open when online";
                    updateNotification();
                }
            }
        });
    }

    private void rewriteOrderedNotesFile() {
        synchronized (mWriteLock) {
            if (mSessionDir == null) return;
            StringBuilder sb = new StringBuilder();
            for (Map.Entry<Integer, String> e : mOrderedNotes.entrySet()) {
                if (sb.length() > 0) sb.append("\n\n");
                sb.append(e.getValue());
            }
            try (FileOutputStream fos = new FileOutputStream(new File(mSessionDir, "notes_live.md"))) {
                fos.write(sb.toString().getBytes(StandardCharsets.UTF_8));
            } catch (Exception ignored) {}
        }
    }

    private static List<String> discoverGeminiModels(String apiKey) {
        List<String> list = new ArrayList<String>();
        HttpURLConnection conn = null;
        try {
            String ep = "https://generativelanguage.googleapis.com/v1beta/models?key=" + URLEncoder.encode(apiKey, "UTF-8");
            conn = (HttpURLConnection) new URL(ep).openConnection();
            conn.setConnectTimeout(10000); conn.setReadTimeout(12000);
            if (conn.getResponseCode() == 200) {
                JSONObject j = new JSONObject(readStream(conn.getInputStream()));
                JSONArray arr = j.optJSONArray("models");
                if (arr != null) {
                    for (int i = 0; i < arr.length(); i++) {
                        JSONObject m = arr.getJSONObject(i);
                        String nm = m.optString("name", "").replaceFirst("^models/", "");
                        JSONArray meth = m.optJSONArray("supportedGenerationMethods");
                        boolean okGen = false;
                        if (meth != null) {
                            for (int k = 0; k < meth.length(); k++) {
                                if ("generateContent".equals(meth.optString(k))) { okGen = true; break; }
                            }
                        }
                        if (okGen && !nm.isEmpty() && !nm.matches("(?i).*(embedding|imagen|tts|aqa|veo|lyria|robotics|computer-use|image-generation|customtools).*")) {
                            list.add(nm);
                        }
                    }
                }
            }
        } catch (Exception ignored) {
        } finally {
            if (conn != null) conn.disconnect();
        }
        Collections.sort(list, new Comparator<String>() {
                        private int rank(String s) {
                String l = s.toLowerCase();
                if (l.equals("gemini-flash-lite-latest") || l.contains("3.5-flash-lite")) return 0;
                if (l.contains("3.5-flash") || l.contains("3-flash")) return 1;
                if (l.equals("gemini-flash-latest")) return 2;
                if (l.startsWith("gemma-4") || l.equals("gemini-pro-latest") || l.contains("3.1-pro")) return 3;
                if (l.contains("2.5") || l.contains("2.0")) return 9;
                return 4;
            }
            @Override public int compare(String a, String b) {
                int d = Integer.compare(rank(a), rank(b));
                return d != 0 ? d : b.compareTo(a);
            }
        });
        return list;
    }

    private String callGeminiBatch(List<File> files) throws Exception {
        JSONArray parts = new JSONArray();
        String prompt = "You are LectureBrain. Extract clean exam-ready Ink Markdown notes from these lecture slides.\n"
                + "Subject: " + sSubject + " | Chapter: " + sChapter + "\n"
                + (mPresetRule.isEmpty() ? "Write concise ## headings, crisp bullets (**Term:** definition), comparison tables, and $...$ math formulas." : mPresetRule)
                + "\nSkip repeated text and UI clutter. Return ONLY Markdown.";
        parts.put(new JSONObject().put("text", prompt));
        for (File f : files) {
            if (!f.exists()) continue;
            parts.put(new JSONObject().put("inlineData", new JSONObject().put("mimeType", "image/jpeg").put("data", Base64.encodeToString(readAllBytes(f), Base64.NO_WRAP))));
        }

        if (mLiveModels == null || mLiveModels.isEmpty()) {
            mLiveModels = discoverGeminiModels(mGeminiKey);
        }
        List<String> cands = new ArrayList<String>();
        cands.add("gemini-flash-lite-latest");
        if (!mGeminiModel.isEmpty() && !mGeminiModel.contains("2.5") && !mGeminiModel.contains("2.0") && !cands.contains(mGeminiModel)) {
            cands.add(mGeminiModel);
        }
        if (mLiveModels != null) {
            for (String m : mLiveModels) {
                if (m.contains("2.5") || m.contains("2.0") || m.contains("customtools")) continue;
                if (!cands.contains(m) && cands.size() < 8) cands.add(m);
            }
        }

        JSONObject payload = new JSONObject()
                .put("contents", new JSONArray().put(new JSONObject().put("role", "user").put("parts", parts)))
                .put("generationConfig", new JSONObject().put("temperature", 0.3));
        byte[] body = payload.toString().getBytes(StandardCharsets.UTF_8);

        for (String model : cands) {
            HttpURLConnection conn = null;
            try {
                String ep = "https://generativelanguage.googleapis.com/v1beta/models/"
                        + URLEncoder.encode(model, "UTF-8") + ":generateContent?key=" + URLEncoder.encode(mGeminiKey, "UTF-8");
                conn = (HttpURLConnection) new URL(ep).openConnection();
                conn.setRequestMethod("POST"); conn.setConnectTimeout(15000); conn.setReadTimeout(60000);
                conn.setDoOutput(true); conn.setRequestProperty("Content-Type", "application/json; charset=UTF-8");
                try (OutputStream os = conn.getOutputStream()) { os.write(body); }
                int code = conn.getResponseCode();
                if (code >= 200 && code < 300) {
                    JSONObject j = new JSONObject(readStream(conn.getInputStream()));
                    JSONArray resCands = j.optJSONArray("candidates");
                    if (resCands != null && resCands.length() > 0) {
                        JSONArray rp = resCands.getJSONObject(0).getJSONObject("content").optJSONArray("parts");
                        StringBuilder sb = new StringBuilder();
                        if (rp != null) for (int i = 0; i < rp.length(); i++) sb.append(rp.getJSONObject(i).optString("text", ""));
                        if (sb.length() > 0) return sb.toString();
                    }
                } else if (code == 401 || code == 403) {
                    break;
                }
            } finally {
                if (conn != null) conn.disconnect();
            }
        }
        throw new IllegalStateException("AI temporarily unavailable");
    }

    private void startAudioLoop() {
        mAudioRunning = true;
        mAudioThread = new Thread(new Runnable() {
            @Override public void run() {
                AudioRecord rec = null;
                try {
                    int sr = 16000;
                    int minBuf = Math.max(4096, AudioRecord.getMinBufferSize(sr, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT));
                    AudioFormat fmt = new AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT).setSampleRate(sr).setChannelMask(AudioFormat.CHANNEL_IN_MONO).build();
                    if ("playback".equals(mAudioMode) && Build.VERSION.SDK_INT >= 29) {
                        AudioPlaybackCaptureConfiguration cfg = new AudioPlaybackCaptureConfiguration.Builder(mProjection).addMatchingUsage(AudioAttributes.USAGE_MEDIA).build();
                        rec = new AudioRecord.Builder().setAudioPlaybackCaptureConfig(cfg).setAudioFormat(fmt).setBufferSizeInBytes(minBuf * 2).build();
                    } else {
                        rec = new AudioRecord(MediaRecorder.AudioSource.MIC, sr, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, minBuf * 2);
                    }
                    rec.startRecording();
                    byte[] readBuf = new byte[minBuf];
                    ByteArrayOutputStream chunk = new ByteArrayOutputStream();
                    long chunkStart = System.currentTimeMillis();
                    while (mAudioRunning && sRunning) {
                        int n = rec.read(readBuf, 0, readBuf.length);
                        if (n > 0 && !sPaused) chunk.write(readBuf, 0, n);
                        if (System.currentTimeMillis() - chunkStart >= 45000L && chunk.size() > 32000) {
                            sAudioChunks++;
                            writeWav(new File(mSessionDir, String.format("audio_%03d.wav", sAudioChunks)), chunk.toByteArray(), sr);
                            chunk.reset(); chunkStart = System.currentTimeMillis(); saveMeta();
                        }
                    }
                    if (chunk.size() > 16000) {
                        sAudioChunks++;
                        writeWav(new File(mSessionDir, String.format("audio_%03d.wav", sAudioChunks)), chunk.toByteArray(), sr);
                        saveMeta();
                    }
                } catch (Exception ignored) {
                } finally { if (rec != null) { try { rec.stop(); rec.release(); } catch (Exception ignored) {} } }
            }
        }, "LBAudioThread");
        mAudioThread.start();
    }

    private void writeWav(File file, byte[] pcm, int sampleRate) {
        try (FileOutputStream fos = new FileOutputStream(file)) {
            int dataLen = pcm.length, byteRate = sampleRate * 2;
            byte[] h = new byte[44];
            h[0]='R'; h[1]='I'; h[2]='F'; h[3]='F'; writeIntLE(h, 4, dataLen + 36);
            h[8]='W'; h[9]='A'; h[10]='V'; h[11]='E'; h[12]='f'; h[13]='m'; h[14]='t'; h[15]=' ';
            writeIntLE(h, 16, 16); h[20]=1; h[22]=1; writeIntLE(h, 24, sampleRate); writeIntLE(h, 28, byteRate);
            h[32]=2; h[34]=16; h[36]='d'; h[37]='a'; h[38]='t'; h[39]='a'; writeIntLE(h, 40, dataLen);
            fos.write(h); fos.write(pcm);
        } catch (Exception ignored) {}
    }

    private void writeIntLE(byte[] b, int off, int val) {
        b[off]=(byte)(val&0xFF); b[off+1]=(byte)((val>>8)&0xFF); b[off+2]=(byte)((val>>16)&0xFF); b[off+3]=(byte)((val>>24)&0xFF);
    }

    private void saveMeta() {
        if (mSessionDir == null) return;
        try {
            JSONObject o = new JSONObject();
            o.put("id", sSessionId); o.put("subject", sSubject); o.put("chapter", sChapter);
            o.put("slides", sSlides); o.put("audioChunks", sAudioChunks); o.put("batches", sBatches);
            o.put("updatedAt", System.currentTimeMillis());
            try (FileOutputStream fos = new FileOutputStream(new File(mSessionDir, "meta.json"))) {
                fos.write(o.toString().getBytes(StandardCharsets.UTF_8));
            }
        } catch (Exception ignored) {}
    }

    private void shutdownCapture(boolean flush) {
        if (!sRunning && mProjection == null) { stopSelf(); return; }
        sRunning = false; mAudioRunning = false;
        if (flush && mAutoAi && !mGeminiKey.isEmpty() && !mPendingSlides.isEmpty()) dispatchParallelBatch(true);
        saveMeta();
        if (mCapHandler != null) mCapHandler.removeCallbacksAndMessages(null);
        if (mVirtualDisplay != null) { try { mVirtualDisplay.release(); } catch (Exception ignored) {} mVirtualDisplay = null; }
        if (mImageReader != null) { try { mImageReader.close(); } catch (Exception ignored) {} mImageReader = null; }
        if (mProjection != null) { MediaProjection mp = mProjection; mProjection = null; try { mp.stop(); } catch (Exception ignored) {} }
        if (mCapThread != null) { try { mCapThread.quitSafely(); } catch (Exception ignored) {} mCapThread = null; }
        sMessage = sSlides > 0 ? ("Saved " + sSlides + " slides") : "Ready to capture";
        stopForeground(true); stopSelf();
    }

    private void createChannel() {
        if (Build.VERSION.SDK_INT >= 26) {
            NotificationChannel ch = new NotificationChannel(CHANNEL_ID, "Live Lecture Capture", NotificationManager.IMPORTANCE_LOW);
            NotificationManager nm = (NotificationManager) getSystemService(Context.NOTIFICATION_SERVICE);
            if (nm != null) nm.createNotificationChannel(ch);
        }
    }

    private Notification buildNotification() {
        PendingIntent piOpen = PendingIntent.getActivity(this, 10, new Intent(this, MainActivity.class), PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        PendingIntent piPause = PendingIntent.getService(this, 11, new Intent(this, LectureCaptureService.class).setAction(ACTION_PAUSE_TOGGLE), PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        PendingIntent piStop = PendingIntent.getService(this, 12, new Intent(this, LectureCaptureService.class).setAction(ACTION_STOP), PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        Notification.Builder nb = Build.VERSION.SDK_INT >= 26 ? new Notification.Builder(this, CHANNEL_ID) : new Notification.Builder(this);
        nb.setContentTitle("LectureBrain: " + (sChapter.isEmpty() ? "Live Lecture" : sChapter))
          .setContentText(sMessage + " • " + sSlides + " slides")
          .setSmallIcon(android.R.drawable.stat_notify_sync)
          .setOngoing(true).setContentIntent(piOpen)
          .addAction(new Notification.Action.Builder(android.R.drawable.ic_media_pause, sPaused ? "Resume" : "Pause", piPause).build())
          .addAction(new Notification.Action.Builder(android.R.drawable.ic_delete, "Stop", piStop).build());
        return nb.build();
    }

    private void updateNotification() {
        if (!sRunning) return;
        NotificationManager nm = (NotificationManager) getSystemService(Context.NOTIFICATION_SERVICE);
        if (nm != null) nm.notify(NOTIF_ID, buildNotification());
    }

    private static byte[] readAllBytes(File f) throws Exception {
        ByteArrayOutputStream bos = new ByteArrayOutputStream();
        try (FileInputStream fis = new FileInputStream(f)) {
            byte[] buf = new byte[8192]; int n; while ((n = fis.read(buf)) != -1) bos.write(buf, 0, n);
        }
        return bos.toByteArray();
    }

    private static String readStream(InputStream is) throws Exception {
        StringBuilder sb = new StringBuilder();
        try (BufferedReader br = new BufferedReader(new InputStreamReader(is, StandardCharsets.UTF_8))) {
            String line; while ((line = br.readLine()) != null) sb.append(line).append('\n');
        }
        return sb.toString();
    }
}