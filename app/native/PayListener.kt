package com.filipra.bolo

import android.app.Notification
import android.content.Context
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.speech.tts.TextToSpeech
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale

/**
 * पैसा मिला — UPI ऐप / बैंक SMS की सूचना पढ़कर:
 * 1) फ़ोन में हिस्ट्री लिखे (FlutterSharedPreferences → "payLog")
 * 2) हिंदी में बोले: "आपको 500 रुपये प्राप्त हुए, रमेश से"
 * कुछ भी सर्वर पर नहीं जाता।
 */
class PayListener : NotificationListenerService(), TextToSpeech.OnInitListener {
    private var tts: TextToSpeech? = null
    private var ttsOk = false
    private val prefs by lazy { getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE) }

    companion object {
        val APPS = mapOf(
            "com.phonepe.app" to "PhonePe",
            "com.phonepe.app.business" to "PhonePe",
            "com.phonepe.merchant" to "PhonePe",
            "com.google.android.apps.nbu.paisa.user" to "Google Pay",
            "com.google.android.apps.nbu.paisa.merchant" to "Google Pay",
            "net.one97.paytm" to "Paytm",
            "com.paytm.business" to "Paytm",
            "in.org.npci.upiapp" to "BHIM",
            "com.dreamplug.androidapp" to "CRED",
            "money.super.payments" to "super.money",
        )
        val SMS = setOf(
            "com.google.android.apps.messaging", "com.samsung.android.messaging", "com.android.mms",
            "com.oneplus.mms", "com.android.messaging", "com.miui.smsextra", "com.coloros.mms",
        )
        val GOOD = listOf("received", "credited", "paid you", "sent you", "प्राप्त", "मिले", "जमा")
        val BAD = listOf(
            "debited", "sent to", "paid to", "you paid", "you sent", "request", "collect", "cashback", "reward",
            "offer", "failed", "declined", "pending", "due", "bill", "recharge", "otp", "refund", "scratch", "loan",
        )
        val AMT = Regex("(?:₹|rs\\.?|inr)\\s*([0-9][0-9,]*(?:\\.[0-9]{1,2})?)", RegexOption.IGNORE_CASE)
        val FROM = listOf(
            Regex("^(.{2,40}?)\\s+(?:has\\s+)?(?:paid|sent)\\s+you", RegexOption.IGNORE_CASE),
            Regex("from\\s+(?:vpa\\s+)?([^\\n₹,.]{2,40}?)(?:\\s+(?:on|via|to|ref|upi|in|at)\\b|[.,\\n]|$)", RegexOption.IGNORE_CASE),
        )
    }

    override fun onCreate() {
        super.onCreate()
        tts = TextToSpeech(this, this)
    }

    override fun onInit(status: Int) {
        if (status == TextToSpeech.SUCCESS) {
            tts?.setLanguage(Locale("hi", "IN"))
            ttsOk = true
        }
    }

    override fun onDestroy() {
        tts?.shutdown()
        super.onDestroy()
    }

    override fun onListenerConnected() {
        prefs.edit().putBoolean("flutter.nlOn", true).apply()
    }

    override fun onListenerDisconnected() {
        prefs.edit().putBoolean("flutter.nlOn", false).apply()
    }

    private fun nameOf(title: String, text: String): String {
        for (src in listOf(title, text, "$title $text")) {
            for (r in FROM) {
                val m = r.find(src) ?: continue
                var n = m.groupValues[1].trim().trim('-', ':', ' ')
                if (n.isEmpty() || AMT.containsMatchIn(n) || n.any { it.isDigit() } && !n.contains("@")) continue
                if (n.length > 30) n = n.substring(0, 30)
                if (n == n.uppercase()) {
                    n = n.lowercase().split(" ").joinToString(" ") { w -> w.replaceFirstChar { it.uppercase() } }
                }
                return n
            }
        }
        return ""
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        try {
            val pkg = sbn.packageName
            val app = APPS[pkg] ?: if (SMS.contains(pkg)) "SMS" else return
            val ex = sbn.notification.extras
            val title = ex.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""
            val text = (ex.getCharSequence(Notification.EXTRA_BIG_TEXT)
                ?: ex.getCharSequence(Notification.EXTRA_TEXT))?.toString() ?: ""
            val all = "$title  $text"
            val low = all.lowercase()
            if (BAD.any { low.contains(it) }) return
            if (GOOD.none { low.contains(it) }) return
            if (app == "SMS" && !low.contains("upi")) return
            val m = AMT.find(all) ?: return
            val amt = m.groupValues[1].replace(",", "").toDoubleOrNull() ?: return
            if (amt <= 0) return
            val from = nameOf(title, text)
            val now = System.currentTimeMillis()

            val arr = try { JSONArray(prefs.getString("flutter.payLog", "[]") ?: "[]") } catch (e: Exception) { JSONArray() }
            // एक ही भुगतान की दो सूचनाएँ (UPI ऐप + बैंक SMS, या वही सूचना दोबारा) — एक बार गिनें
            for (i in arr.length() - 1 downTo maxOf(0, arr.length() - 15)) {
                val o = arr.getJSONObject(i)
                if (o.optDouble("a") == amt && now - o.optLong("t") < 120000 &&
                    (o.optString("app") != app || o.optString("f") == from)) return
            }
            arr.put(JSONObject().put("t", now).put("a", amt).put("f", from).put("app", app))
            val out = if (arr.length() > 3000) {
                val n = JSONArray()
                for (i in arr.length() - 3000 until arr.length()) n.put(arr.get(i))
                n
            } else arr
            prefs.edit().putString("flutter.payLog", out.toString()).putLong("flutter.payLast", now).apply()

            if (prefs.getBoolean("flutter.paySpeak", true) && ttsOk) {
                val r = if (amt % 1.0 == 0.0) amt.toLong().toString() else String.format(Locale.US, "%.2f", amt)
                val msg = "आपको $r रुपये प्राप्त हुए" + (if (from.isNotEmpty()) ", $from से" else "")
                tts?.speak(msg, TextToSpeech.QUEUE_ADD, null, "pay$now")
            }
        } catch (e: Exception) {
        }
    }
}
