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
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

/** बोलो के छोटे native काम — हर इंजन (ऐप + तैरती पट्टी) में चलता है */
class BoloNativePlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityAware, PluginRegistry.ActivityResultListener {
    private var act: Activity? = null
    private var actB: ActivityPluginBinding? = null
    private var pickRes: MethodChannel.Result? = null

    override fun onAttachedToActivity(b: ActivityPluginBinding) { act = b.activity; actB = b; b.addActivityResultListener(this) }
    override fun onDetachedFromActivityForConfigChanges() { actB?.removeActivityResultListener(this); act = null }
    override fun onReattachedToActivityForConfigChanges(b: ActivityPluginBinding) = onAttachedToActivity(b)
    override fun onDetachedFromActivity() { actB?.removeActivityResultListener(this); act = null; actB = null }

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
            "remSync" -> {
                val sp = ctx.getSharedPreferences("bolo_rem", Context.MODE_PRIVATE)
                for (old in (sp.getString("ids", "") ?: "").split(",").filter { it.isNotEmpty() }) {
                    old.toIntOrNull()?.let { ReminderReceiver.cancel(ctx, it) }
                }
                val l = call.argument<List<Map<String, Any>>>("l") ?: emptyList()
                val ids = mutableListOf<String>()
                val now = System.currentTimeMillis()
                for (m in l) {
                    val id = (m["id"] as Number).toInt()
                    val at = (m["t"] as Number).toLong()
                    if (at <= now) continue
                    ReminderReceiver.schedule(ctx, id, at, "${m["title"]}", "${m["text"]}", "${m["wa"]}")
                    ids.add(id.toString())
                }
                sp.edit().putString("ids", ids.joinToString(",")).apply()
                result.success(ids.size)
            }
            else -> result.notImplemented()
        }
    }
}
