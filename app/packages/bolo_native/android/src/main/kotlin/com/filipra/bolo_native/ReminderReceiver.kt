package com.filipra.bolo_native

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build

/** याद दिलाना: तय समय पर सूचना — "WhatsApp पर भेजें" / "कल याद दिलाएँ" */
class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, i: Intent) {
        val id = i.getIntExtra("id", 0)
        val title = i.getStringExtra("title") ?: "याद दिलाना है"
        val text = i.getStringExtra("text") ?: ""
        val wa = i.getStringExtra("wa") ?: ""
        val rep = i.getLongExtra("rep", 0L)
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (i.action == "snooze") {
            nm.cancel(id)
            schedule(ctx, if (rep != 0L) id + 7 else id, System.currentTimeMillis() + 86400000L, title, text, wa)
            return
        }
        // बार-बार वाली याद: अगली बारी अभी से तय
        if (rep != 0L) {
            val next = nextAt(System.currentTimeMillis(), i.getLongExtra("at", System.currentTimeMillis()), rep)
            schedule(ctx, id, next, title, text, wa, rep)
            try {
                val sp = ctx.getSharedPreferences("bolo_rem", Context.MODE_PRIVATE)
                val arr = org.json.JSONArray(sp.getString("list", "[]") ?: "[]")
                for (k in 0 until arr.length()) { val o = arr.getJSONObject(k); if (o.optInt("id") == id) o.put("t", next) }
                sp.edit().putString("list", arr.toString()).apply()
            } catch (e: Exception) {}
        }
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(NotificationChannel("bolo_remind", "खाते की याद", NotificationManager.IMPORTANCE_HIGH))
        }
        var icon = ctx.resources.getIdentifier("ic_qr_tile", "drawable", ctx.packageName)
        if (icon == 0) icon = ctx.applicationInfo.icon
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(ctx, "bolo_remind") else @Suppress("DEPRECATION") Notification.Builder(ctx)
        b.setSmallIcon(icon).setContentTitle(title).setContentText(text).setAutoCancel(true).setColor(0xFFD6B25E.toInt())
        if (Build.VERSION.SDK_INT >= 16) b.setStyle(Notification.BigTextStyle().bigText(text))
        ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)?.let {
            it.putExtra("ovOpen", "udhar")
            b.setContentIntent(PendingIntent.getActivity(ctx, id, it, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
        }
        if (Build.VERSION.SDK_INT >= 23) {
            if (wa.startsWith("bolo:")) {
                // फ़ाइलों वाली याद: बोलो खुलेगा, ताज़ा PDF/QR बनाकर सीधे उसी ग्राहक की चैट
                ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)?.let { li ->
                    li.putExtra("remSend", wa.substring(5)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    b.addAction(Notification.Action.Builder(null, "WhatsApp पर भेजें", PendingIntent.getActivity(ctx, id + 1, li, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)).build())
                }
            } else if (wa.isNotEmpty()) {
                val w = Intent(Intent.ACTION_VIEW, Uri.parse(wa)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                b.addAction(Notification.Action.Builder(null, "WhatsApp पर भेजें", PendingIntent.getActivity(ctx, id + 1, w, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)).build())
            }
            val s = Intent(ctx, ReminderReceiver::class.java).setAction("snooze").putExtras(i)
            b.addAction(Notification.Action.Builder(null, "कल याद दिलाएँ", PendingIntent.getBroadcast(ctx, id + 2, s, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)).build())
        }
        try { nm.notify(id, b.build()) } catch (e: Exception) {}
    }

    companion object {
        /** rep: ms, या -1 = हर महीने */
        fun nextAt(now: Long, from: Long, rep: Long): Long {
            var t = from
            var n = 0
            while (t <= now && n < 100000) {
                t = if (rep > 0) t + rep else java.util.Calendar.getInstance().apply { timeInMillis = t; add(java.util.Calendar.MONTH, 1) }.timeInMillis
                n++
            }
            // घंटे वाली याद: रात 9 से सुबह 9 तक नहीं
            if (rep in 1 until 86400000L) {
                var k = 0
                while (k < 48) {
                    val h = java.util.Calendar.getInstance().apply { timeInMillis = t }.get(java.util.Calendar.HOUR_OF_DAY)
                    if (h in 9..20) break
                    t += rep; k++
                }
            }
            return t
        }

        private fun pi(ctx: Context, id: Int, title: String, text: String, wa: String, at: Long = 0L, rep: Long = 0L): PendingIntent {
            val i = Intent(ctx, ReminderReceiver::class.java).putExtra("id", id).putExtra("title", title).putExtra("text", text).putExtra("wa", wa).putExtra("at", at).putExtra("rep", rep)
            return PendingIntent.getBroadcast(ctx, id, i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        }

        fun schedule(ctx: Context, id: Int, at: Long, title: String, text: String, wa: String, rep: Long = 0L) {
            val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val p = pi(ctx, id, title, text, wa, at, rep)
            try {
                if (Build.VERSION.SDK_INT >= 31 && !am.canScheduleExactAlarms()) am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, p)
                else if (Build.VERSION.SDK_INT >= 23) am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, p)
                else am.setExact(AlarmManager.RTC_WAKEUP, at, p)
            } catch (e: SecurityException) {
                if (Build.VERSION.SDK_INT >= 23) am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, p) else am.set(AlarmManager.RTC_WAKEUP, at, p)
            }
        }

        fun cancel(ctx: Context, id: Int) {
            val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            am.cancel(pi(ctx, id, "", "", ""))
        }
    }
}
