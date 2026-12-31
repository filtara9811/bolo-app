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
    private var pending: String? = null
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
        val GOOD = Regex("(receiv|credit|paid you|sent you|got |added to|deposit|प्राप्त|मिले|जमा)", RegexOption.IGNORE_CASE)
        val BAD = Regex(
            "\\b(debited|sent to|paid to|you paid|you sent|requested|requesting|collect request|cashback|reward|failed|declined|otp|refund|recharge|scratch card)\\b",
            RegexOption.IGNORE_CASE,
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
            pending?.let { tts?.speak(it, TextToSpeech.QUEUE_ADD, null, "pend"); pending = null }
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

    /** कौन सा ऐप है — Business ऐप और बैंक ऐप भी */
    private fun appOf(pkg: String): String? {
        APPS[pkg]?.let { return it }
        if (SMS.contains(pkg) || pkg.contains("messag") || pkg.endsWith(".mms") || pkg.contains("sms")) return "SMS"
        val p = pkg.lowercase()
        return when {
            p.contains("phonepe") -> "PhonePe"
            p.contains("paytm") -> "Paytm"
            p.contains("paisa") -> "Google Pay"
            p.contains("bhim") || p.contains("npci") -> "BHIM"
            p.contains("bank") || p.contains("sbi") || p.contains("hdfc") || p.contains("icici") || p.contains("axis") ||
                p.contains("kotak") || p.contains("upi") -> "बैंक"
            else -> null
        }
    }

    /** सर्विस ज़िंदा है या नहीं + हाल में किन ऐप की सूचना आई (सिर्फ़ नाम, अंदर का लिखा नहीं) */
    private fun beat(pkg: String) {
        try {
            val now = System.currentTimeMillis()
            val arr = try { JSONArray(prefs.getString("flutter.payPkgs", "[]") ?: "[]") } catch (e: Exception) { JSONArray() }
            val out = JSONArray()
            for (i in 0 until arr.length()) { val o = arr.getJSONObject(i); if (o.optString("p") != pkg) out.put(o) }
            out.put(JSONObject().put("p", pkg).put("t", now))
            val keep = JSONArray()
            for (i in maxOf(0, out.length() - 15) until out.length()) keep.put(out.get(i))
            prefs.edit().putLong("flutter.nlBeat", now).putString("flutter.payPkgs", keep.toString()).putBoolean("flutter.nlOn", true).apply()
        } catch (e: Exception) {
        }
    }

    /** जाँच के लिए: पैसे वाली आख़िरी 30 सूचनाएँ और उन पर फ़ैसला (OTP कभी नहीं) */
    private fun debug(app: String, title: String, text: String, r: String) {
        try {
            val arr = try { JSONArray(prefs.getString("flutter.payDebug", "[]") ?: "[]") } catch (e: Exception) { JSONArray() }
            arr.put(JSONObject().put("t", System.currentTimeMillis()).put("app", app)
                .put("ti", title.take(80)).put("tx", text.take(180)).put("r", r))
            val out = JSONArray()
            for (i in maxOf(0, arr.length() - 30) until arr.length()) out.put(arr.get(i))
            prefs.edit().putString("flutter.payDebug", out.toString()).apply()
        } catch (e: Exception) {
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        try {
            val pkg = sbn.packageName
            if (pkg == packageName) return
            beat(pkg)
            val app = appOf(pkg) ?: return
            val n = sbn.notification
            val ex = n.extras
            val title = ex.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""
            val parts = mutableListOf<String>()
            ex.getCharSequence(Notification.EXTRA_BIG_TEXT)?.let { parts.add(it.toString()) }
            ex.getCharSequence(Notification.EXTRA_TEXT)?.let { if (parts.none { p -> p.contains(it) }) parts.add(it.toString()) }
            ex.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)?.forEach { parts.add(it.toString()) }
            ex.getCharSequence(Notification.EXTRA_SUB_TEXT)?.let { parts.add(it.toString()) }
            n.tickerText?.let { if (parts.isEmpty()) parts.add(it.toString()) }
            val text = parts.joinToString("  ")
            val all = "$title  $text"
            val low = all.lowercase()
            if (low.contains("otp") || low.contains("one time password")) return
            val m = AMT.find(all) ?: return // रकम ही नहीं — पैसे की सूचना नहीं
            BAD.find(all)?.let { debug(app, title, text, "छोड़ा: ${it.value}"); return }
            if (!GOOD.containsMatchIn(all)) { debug(app, title, text, "छोड़ा: 'मिला' शब्द नहीं"); return }
            if (app == "SMS" && !(low.contains("upi") || low.contains("vpa") || low.contains("imps"))) {
                debug(app, title, text, "छोड़ा: SMS में UPI नहीं"); return
            }
            val amt = m.groupValues[1].replace(",", "").toDoubleOrNull() ?: return
            if (amt <= 0) return
            val from = nameOf(title, text)
            val now = System.currentTimeMillis()

            val arr = try { JSONArray(prefs.getString("flutter.payLog", "[]") ?: "[]") } catch (e: Exception) { JSONArray() }
            // एक ही भुगतान की दो सूचनाएँ (UPI ऐप + बैंक SMS, या वही सूचना दोबारा) — एक बार गिनें
            for (i in arr.length() - 1 downTo maxOf(0, arr.length() - 15)) {
                val o = arr.getJSONObject(i)
                if (o.optDouble("a") == amt && now - o.optLong("t") < 120000 &&
                    (o.optString("app") != app || o.optString("f") == from)) {
                    debug(app, title, text, "दोहराव — पहले ही गिना"); return
                }
            }
            arr.put(JSONObject().put("t", now).put("a", amt).put("f", from).put("app", app))
            val out = if (arr.length() > 3000) {
                val nn = JSONArray()
                for (i in arr.length() - 3000 until arr.length()) nn.put(arr.get(i))
                nn
            } else arr
            prefs.edit().putString("flutter.payLog", out.toString()).putLong("flutter.payLast", now).apply()
            debug(app, title, text, "✓ गिना: ₹$amt")

            if (prefs.getBoolean("flutter.paySpeak", true)) {
                val r = if (amt % 1.0 == 0.0) amt.toLong().toString() else String.format(Locale.US, "%.2f", amt)
                val msg = "आपको $r रुपये प्राप्त हुए" + (if (from.isNotEmpty()) ", $from से" else "")
                if (ttsOk) tts?.speak(msg, TextToSpeech.QUEUE_ADD, null, "pay$now")
                else { pending = msg; if (tts == null) tts = TextToSpeech(this, this) }
            }
        } catch (e: Exception) {
        }
    }
}
