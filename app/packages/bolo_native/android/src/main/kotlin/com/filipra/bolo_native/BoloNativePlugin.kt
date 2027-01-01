package com.filipra.bolo_native

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.StatusBarManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.PluginRegistry
import android.app.Activity
import android.provider.ContactsContract
import android.provider.Settings
import android.net.Uri
import android.os.Bundle
import android.os.PowerManager
import android.app.AlarmManager
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

/** बोलो के छोटे native काम — हर इंजन (ऐप + तैरती पट्टी) में चलता है */
class BoloNativePlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityAware, PluginRegistry.ActivityResultListener, PluginRegistry.NewIntentListener {
    private var tts: android.speech.tts.TextToSpeech? = null
    private var ttsReady = false
    private val ttsWait = mutableListOf<() -> Unit>()

    private fun withTts(f: () -> Unit) {
        if (ttsReady && tts != null) { f(); return }
        ttsWait.add(f)
        if (tts != null) return
        tts = android.speech.tts.TextToSpeech(ctx) { st ->
            if (st == android.speech.tts.TextToSpeech.SUCCESS) {
                try { tts?.language = java.util.Locale("hi", "IN") } catch (e: Exception) {}
                tts?.setSpeechRate(0.95f)
                ttsReady = true
            }
            val l = ttsWait.toList(); ttsWait.clear(); l.forEach { main.post(it) }
        }
    }

    override fun onNewIntent(i: Intent): Boolean {
        val k = i.getStringExtra("remSend") ?: return false
        i.removeExtra("remSend")
        try { ch.invokeMethod("launch", k) } catch (e: Exception) {}
        return true
    }
    private var act: Activity? = null
    private var actB: ActivityPluginBinding? = null
    private var pickRes: MethodChannel.Result? = null

    override fun onAttachedToActivity(b: ActivityPluginBinding) { act = b.activity; actB = b; b.addActivityResultListener(this); b.addOnNewIntentListener(this) }
    override fun onDetachedFromActivityForConfigChanges() { actB?.removeActivityResultListener(this); actB?.removeOnNewIntentListener(this); act = null }
    override fun onReattachedToActivityForConfigChanges(b: ActivityPluginBinding) = onAttachedToActivity(b)
    override fun onDetachedFromActivity() { actB?.removeActivityResultListener(this); actB?.removeOnNewIntentListener(this); act = null; actB = null }

    override fun onActivityResult(req: Int, code: Int, data: Intent?): Boolean {
        if (req != 7301) return false
        val r = pickRes ?: return true
        pickRes = null
        if (code != Activity.RESULT_OK || data?.data == null) { r.success(null); return true }
        try {
            ctx.contentResolver.query(data.data!!, arrayOf(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME, ContactsContract.CommonDataKinds.Phone.NUMBER), null, null, null)?.use { c ->
                if (c.moveToFirst()) { r.success(mapOf("name" to (c.getString(0) ?: ""), "phone" to (c.getString(1) ?: ""))); return true }
            }
        } catch (e: Exception) {}
        r.success(null)
        return true
    }

    private var sr: SpeechRecognizer? = null

    private fun startListen(result: MethodChannel.Result) {
        main.post {
            try {
                if (!SpeechRecognizer.isRecognitionAvailable(ctx)) { result.success(mapOf("err" to "na")); return@post }
                sr?.destroy()
                val r = SpeechRecognizer.createSpeechRecognizer(ctx)
                sr = r
                var done = false
                fun fin(v: Any?) {
                    if (done) return
                    done = true
                    try { r.destroy() } catch (e: Exception) {}
                    if (sr === r) sr = null
                    result.success(v)
                }
                r.setRecognitionListener(object : RecognitionListener {
                    override fun onReadyForSpeech(p: Bundle?) { try { ch.invokeMethod("listenState", "ready") } catch (e: Exception) {} }
                    override fun onBeginningOfSpeech() {}
                    override fun onRmsChanged(v: Float) {}
                    override fun onBufferReceived(b: ByteArray?) {}
                    override fun onEndOfSpeech() { try { ch.invokeMethod("listenState", "end") } catch (e: Exception) {} }
                    override fun onError(e: Int) { fin(mapOf("err" to e.toString())) }
                    override fun onResults(b: Bundle?) {
                        val l = b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        fin(mapOf("text" to (l?.firstOrNull() ?: "")))
                    }
                    override fun onPartialResults(b: Bundle?) {
                        val l = b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        val t = l?.firstOrNull() ?: return
                        try { ch.invokeMethod("partial", t) } catch (e: Exception) {}
                    }
                    override fun onEvent(t: Int, b: Bundle?) {}
                })
                val i = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                    .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                    .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "hi-IN")
                    .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                    .putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, ctx.packageName)
                r.startListening(i)
            } catch (e: Exception) { result.success(mapOf("err" to (e.message ?: "x"))) }
        }
    }

    private fun startAct(i: Intent): Boolean = try {
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK); ctx.startActivity(i); true
    } catch (e: Exception) { false }

    private lateinit var ch: MethodChannel
    private lateinit var ctx: Context
    private val main = Handler(Looper.getMainLooper())

    override fun onAttachedToEngine(b: FlutterPlugin.FlutterPluginBinding) {
        ctx = b.applicationContext
        ch = MethodChannel(b.binaryMessenger, "bolo/native")
        ch.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(b: FlutterPlugin.FlutterPluginBinding) {
        ch.setMethodCallHandler(null)
    }

    private fun bg(result: MethodChannel.Result, work: () -> Any?) {
        Thread {
            val r = try { work() } catch (e: Exception) { null }
            main.post { result.success(r) }
        }.start()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val pm = ctx.packageManager
        when (call.method) {
            // ऐप सीधा खोलें (कोई "Complete action using" नहीं)
            "openApp" -> {
                val p = call.argument<String>("p") ?: return result.success(false)
                val i = pm.getLaunchIntentForPackage(p) ?: return result.success(false)
                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
                try { ctx.startActivity(i); result.success(true) } catch (e: Exception) { result.success(false) }
            }
            // इनमें से कौन से ऐप फ़ोन में हैं
            "installed" -> {
                val l = call.argument<List<String>>("l") ?: emptyList()
                result.success(l.filter { pm.getLaunchIntentForPackage(it) != null })
            }
            // फ़ोन के सारे ऐप (नाम के साथ) — "+" से जोड़ने के लिए
            "apps" -> bg(result) {
                val q = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
                pm.queryIntentActivities(q, 0)
                    .map { mapOf("p" to it.activityInfo.packageName, "n" to it.loadLabel(pm).toString()) }
                    .filter { it["p"] != ctx.packageName }
                    .distinctBy { it["p"] }
                    .sortedBy { (it["n"] as String).lowercase() }
            }
            // असली ऐप आइकन (PNG)
            "icon" -> {
                val p = call.argument<String>("p") ?: return result.success(null)
                bg(result) {
                    val d = pm.getApplicationIcon(p)
                    val s = 96
                    val bmp = Bitmap.createBitmap(s, s, Bitmap.Config.ARGB_8888)
                    val c = Canvas(bmp)
                    d.setBounds(0, 0, s, s)
                    d.draw(c)
                    val out = ByteArrayOutputStream()
                    bmp.compress(Bitmap.CompressFormat.PNG, 100, out)
                    out.toByteArray()
                }
            }
            // लॉक स्क्रीन पर हमेशा रहने वाली सूचना
            "lockNotify" -> {
                val on = call.argument<Boolean>("on") ?: false
                val title = call.argument<String>("title") ?: "QR तैयार"
                val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                if (!on) { nm.cancel(4242); return result.success(true) }
                if (Build.VERSION.SDK_INT >= 33 && !nm.areNotificationsEnabled()) return result.success(false)
                if (Build.VERSION.SDK_INT >= 26) {
                    val chn = NotificationChannel("bolo_lock", "लॉक स्क्रीन QR", NotificationManager.IMPORTANCE_LOW)
                    chn.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                    chn.setShowBadge(false)
                    nm.createNotificationChannel(chn)
                }
                fun pi(code: Int, route: String): PendingIntent {
                    val i = Intent().setClassName(ctx.packageName, "${ctx.packageName}.LockQrActivity")
                        .putExtra("route", route)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
                    return PendingIntent.getActivity(ctx, code, i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                }
                var icon = ctx.resources.getIdentifier("ic_qr_tile", "drawable", ctx.packageName)
                if (icon == 0) icon = ctx.applicationInfo.icon
                val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(ctx, "bolo_lock") else @Suppress("DEPRECATION") Notification.Builder(ctx)
                b.setSmallIcon(icon)
                    .setContentTitle("$title — QR तैयार")
                    .setContentText("फ़ोन खोले बिना ग्राहक को QR दिखाएँ")
                    .setOngoing(true)
                    .setShowWhen(false)
                    .setVisibility(Notification.VISIBILITY_PUBLIC)
                    .setContentIntent(pi(41, "/"))
                    .setColor(0xFFD6B25E.toInt())
                if (Build.VERSION.SDK_INT >= 23) {
                    b.addAction(Notification.Action.Builder(null, "QR दिखाएँ", pi(42, "/")).build())
                    b.addAction(Notification.Action.Builder(null, "₹ रकम डालें", pi(43, "/pad")).build())
                }
                nm.notify(4242, b.build())
                result.success(true)
            }
            "notifOk" -> {
                val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                result.success(if (Build.VERSION.SDK_INT >= 24) nm.areNotificationsEnabled() else true)
            }
            // Android 13+: एक टैप में "बोलो QR" बटन ऊपर वाले बटनों में जोड़ें
            "addTile" -> {
                if (Build.VERSION.SDK_INT < 33) return result.success(false)
                try {
                    val sbm = ctx.getSystemService(StatusBarManager::class.java)
                    var ic = ctx.resources.getIdentifier("ic_qr_tile", "drawable", ctx.packageName)
                    if (ic == 0) ic = ctx.applicationInfo.icon
                    sbm.requestAddTileService(
                        ComponentName(ctx.packageName, "${ctx.packageName}.BoloTile"),
                        "बोलो QR",
                        Icon.createWithResource(ctx, ic),
                        ctx.mainExecutor,
                    ) { code -> main.post { result.success(code) } }
                } catch (e: Exception) {
                    result.success(false)
                }
            }
            // सारी याद एक साथ: पुरानी रद्द, नई तय
            // फ़ोन के संपर्क से एक नाम+नंबर (बिना अनुमति — Android का अपना चुनाव पेज)
            "pickContact" -> {
                val a = act ?: return result.success(null)
                pickRes?.success(null)
                pickRes = result
                try {
                    a.startActivityForResult(Intent(Intent.ACTION_PICK, ContactsContract.CommonDataKinds.Phone.CONTENT_URI), 7301)
                } catch (e: Exception) { pickRes = null; result.success(null) }
            }
            // आवाज़ सुनना — पॉपअप में भी चलता है (ऐप खोले बिना)
            "listen" -> startListen(result)
            "stopListen" -> { main.post { try { sr?.stopListening() } catch (e: Exception) {} }; result.success(true) }
            // किसी लिंक/WhatsApp/डायल को खोलना (पॉपअप से भी)
            "view" -> {
                val u = call.argument<String>("u") ?: return result.success(false)
                val a = call.argument<String>("a") ?: Intent.ACTION_VIEW
                result.success(startAct(Intent(a, Uri.parse(u))))
            }
            // बैटरी / अलार्म की हालत
            "keepAlive" -> {
                val pw = ctx.getSystemService(Context.POWER_SERVICE) as PowerManager
                val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
                result.success(mapOf(
                    "battery" to (Build.VERSION.SDK_INT < 23 || pw.isIgnoringBatteryOptimizations(ctx.packageName)),
                    "exact" to (Build.VERSION.SDK_INT < 31 || am.canScheduleExactAlarms()),
                    "brand" to Build.MANUFACTURER.lowercase(),
                ))
            }
            "openSetting" -> {
                val w = call.argument<String>("w") ?: ""
                val pkg = Uri.parse("package:${ctx.packageName}")
                val ok = when (w) {
                    "battery" -> (Build.VERSION.SDK_INT >= 23 && startAct(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, pkg))) ||
                        startAct(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                    "exact" -> Build.VERSION.SDK_INT >= 31 && startAct(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, pkg))
                    "autostart" -> {
                        val cands = listOf(
                            ComponentName("com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity"),
                            ComponentName("com.coloros.safecenter", "com.coloros.safecenter.permission.startup.StartupAppListActivity"),
                            ComponentName("com.oppo.safe", "com.oppo.safe.permission.startup.StartupAppListActivity"),
                            ComponentName("com.vivo.permissionmanager", "com.vivo.permissionmanager.activity.BgStartUpManagerActivity"),
                            ComponentName("com.iqoo.secure", "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity"),
                            ComponentName("com.huawei.systemmanager", "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"),
                            ComponentName("com.samsung.android.lool", "com.samsung.android.sm.ui.battery.BatteryActivity"),
                            ComponentName("com.oneplus.security", "com.oneplus.security.chainlaunch.view.ChainLaunchAppListActivity"),
                        )
                        cands.any { startAct(Intent().setComponent(it)) } || startAct(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkg))
                    }
                    else -> startAct(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkg))
                }
                result.success(ok)
            }
            // फ़ोटो गैलरी में सेव (Pictures/Bolo)
            "saveImage" -> {
                val bytes = call.argument<ByteArray>("b") ?: return result.success(false)
                val name = call.argument<String>("n") ?: "bolo_${System.currentTimeMillis()}.png"
                bg(result) {
                    if (Build.VERSION.SDK_INT >= 29) {
                        val v = android.content.ContentValues().apply {
                            put(android.provider.MediaStore.Images.Media.DISPLAY_NAME, name)
                            put(android.provider.MediaStore.Images.Media.MIME_TYPE, "image/png")
                            put(android.provider.MediaStore.Images.Media.RELATIVE_PATH, "Pictures/Bolo")
                        }
                        val uri = ctx.contentResolver.insert(android.provider.MediaStore.Images.Media.EXTERNAL_CONTENT_URI, v) ?: return@bg false
                        ctx.contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
                        true
                    } else {
                        val dir = java.io.File(android.os.Environment.getExternalStoragePublicDirectory(android.os.Environment.DIRECTORY_PICTURES), "Bolo")
                        dir.mkdirs()
                        java.io.File(dir, name).writeBytes(bytes)
                        true
                    }
                }
            }
            // सूचना से खुला? (फ़ाइलों वाली याद)
            // पॉपअप से: बोलो खोलकर याद भेजें (वहीं से एक-एक करके WhatsApp)
            "openRem" -> {
                val k = call.argument<String>("k") ?: ""
                ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)?.let {
                    it.putExtra("remSend", k).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
                    ctx.startActivity(it)
                }
                result.success(true)
            }
            "takeLaunch" -> {
                val i = act?.intent
                val k = i?.getStringExtra("remSend")
                i?.removeExtra("remSend")
                result.success(k)
            }
            "waApps" -> {
                val l = listOf("com.whatsapp", "com.whatsapp.w4b").filter {
                    try { ctx.packageManager.getPackageInfo(it, 0); true } catch (e: Exception) { false }
                }
                result.success(l)
            }
            // सीधे उसी ग्राहक की WhatsApp चैट, फ़ाइलें + संदेश लगाकर
            "shareWa" -> {
                val phone = call.argument<String>("phone") ?: ""
                val text = call.argument<String>("text") ?: ""
                val paths = call.argument<List<String>>("paths") ?: emptyList()
                val pkg = call.argument<String>("pkg") ?: "com.whatsapp"
                try {
                    val auth = ctx.packageName + ".bolofiles"
                    val uris = ArrayList<Uri>()
                    for (p in paths) {
                        val f = java.io.File(p)
                        if (f.exists() && f.length() > 0) uris.add(androidx.core.content.FileProvider.getUriForFile(ctx, auth, f))
                    }
                    fun mime(p: String): String {
                        val x = p.lowercase()
                        return when {
                            x.endsWith(".png") -> "image/png"
                            x.endsWith(".jpg") || x.endsWith(".jpeg") -> "image/jpeg"
                            x.endsWith(".webp") -> "image/webp"
                            x.endsWith(".pdf") -> "application/pdf"
                            x.endsWith(".mp4") -> "video/mp4"
                            x.endsWith(".m4a") || x.endsWith(".aac") -> "audio/mp4"
                            x.endsWith(".wav") -> "audio/wav"
                            x.endsWith(".mp3") -> "audio/mpeg"
                            else -> "*/*"
                        }
                    }
                    val i = if (uris.size <= 1) Intent(Intent.ACTION_SEND) else Intent(Intent.ACTION_SEND_MULTIPLE)
                    val types = paths.map { mime(it) }.distinct()
                    i.type = when {
                        uris.isEmpty() -> "text/plain"
                        types.size == 1 -> types[0]
                        types.all { it.startsWith("image/") } -> "image/*"
                        else -> "*/*"
                    }
                    if (text.isNotEmpty()) i.putExtra(Intent.EXTRA_TEXT, text)
                    if (uris.size == 1) i.putExtra(Intent.EXTRA_STREAM, uris[0])
                    if (uris.size > 1) i.putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                    if (uris.isNotEmpty()) {
                        val clip = android.content.ClipData.newUri(ctx.contentResolver, "bolo", uris[0])
                        for (u in uris.drop(1)) clip.addItem(android.content.ClipData.Item(u))
                        i.clipData = clip
                    }
                    if (phone.isNotEmpty()) i.putExtra("jid", "$phone@s.whatsapp.net")
                    i.setPackage(pkg)
                    i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                    for (u in uris) { try { ctx.grantUriPermission(pkg, u, Intent.FLAG_GRANT_READ_URI_PERMISSION) } catch (e: Exception) {} }
                    ctx.startActivity(i)
                    result.success("ok:${uris.size}")
                } catch (e: Exception) { result.success("err:${e.javaClass.simpleName}: ${e.message}") }
            }
            // लिखा हुआ पढ़कर सुनाएँ (फ़ोन की हिंदी आवाज़)
            "tts" -> {
                val t = call.argument<String>("t") ?: ""
                withTts { tts?.speak(t, android.speech.tts.TextToSpeech.QUEUE_FLUSH, null, "bolo") }
                result.success(true)
            }
            "ttsStop" -> { try { tts?.stop() } catch (e: Exception) {}; result.success(true) }
            // लिखे से आवाज़ की फ़ाइल
            "ttsFile" -> {
                val t = call.argument<String>("t") ?: ""
                val path = call.argument<String>("p") ?: ""
                var done = false
                withTts {
                    val e = tts
                    if (e == null || !ttsReady) { if (!done) { done = true; result.success(null) }; return@withTts }
                    e.setOnUtteranceProgressListener(object : android.speech.tts.UtteranceProgressListener() {
                        override fun onStart(id: String?) {}
                        override fun onDone(id: String?) { if (id == "boloFile") main.post { if (!done) { done = true; result.success(path) } } }
                        @Deprecated("old") override fun onError(id: String?) { main.post { if (!done) { done = true; result.success(null) } } }
                    })
                    val r = if (Build.VERSION.SDK_INT >= 21) e.synthesizeToFile(t, Bundle(), java.io.File(path), "boloFile") else -1
                    if (r != android.speech.tts.TextToSpeech.SUCCESS && !done) { done = true; result.success(null) }
                }
            }
            "remSync" -> {
                val sp = ctx.getSharedPreferences("bolo_rem", Context.MODE_PRIVATE)
                for (old in (sp.getString("ids", "") ?: "").split(",").filter { it.isNotEmpty() }) {
                    old.toIntOrNull()?.let { ReminderReceiver.cancel(ctx, it) }
                }
                val l = call.argument<List<Map<String, Any>>>("l") ?: emptyList()
                val ids = mutableListOf<String>()
                val now = System.currentTimeMillis()
                val arr = org.json.JSONArray()
                for (m in l) arr.put(org.json.JSONObject(m))
                for (m in l) {
                    val id = (m["id"] as Number).toInt()
                    val at = (m["t"] as Number).toLong()
                    if (at <= now) continue
                    ReminderReceiver.schedule(ctx, id, at, "${m["title"]}", "${m["text"]}", "${m["wa"]}", (m["rep"] as? Number)?.toLong() ?: 0L)
                    ids.add(id.toString())
                }
                sp.edit().putString("ids", ids.joinToString(",")).putString("list", arr.toString()).apply()
                result.success(ids.size)
            }
            else -> result.notImplemented()
        }
    }
}
