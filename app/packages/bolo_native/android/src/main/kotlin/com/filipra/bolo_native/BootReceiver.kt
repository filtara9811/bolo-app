package com.filipra.bolo_native

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** फ़ोन रीस्टार्ट के बाद सारी याद फिर से तय */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, i: Intent) {
        try {
            val sp = ctx.getSharedPreferences("bolo_rem", Context.MODE_PRIVATE)
            val arr = org.json.JSONArray(sp.getString("list", "[]") ?: "[]")
            val now = System.currentTimeMillis()
            for (k in 0 until arr.length()) {
                val o = arr.getJSONObject(k)
                val rep = o.optLong("rep", 0L)
                var at = o.getLong("t")
                if (at <= now) { if (rep == 0L) continue; at = ReminderReceiver.nextAt(now, at, rep) }
                ReminderReceiver.schedule(ctx, o.getInt("id"), at, o.optString("title"), o.optString("text"), o.optString("wa"), rep)
            }
        } catch (e: Exception) {}
    }
}
