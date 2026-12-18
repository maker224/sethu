package com.sethu.sync

import android.app.Notification
import android.content.Context
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONObject
import java.io.File

class SethuNotificationListener : NotificationListenerService() {

    override fun onListenerConnected() {
        super.onListenerConnected()
        getSharedPreferences("sethu", Context.MODE_PRIVATE)
            .edit().putBoolean("listener_connected", true).apply()
        // Backfill: deliver anything that queued while the service was down
        // or the desktop was offline.
        DeliveryQueue.kick(this)
    }

    override fun onListenerDisconnected() {
        getSharedPreferences("sethu", Context.MODE_PRIVATE)
            .edit().putBoolean("listener_connected", false).apply()
        super.onListenerDisconnected()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        val extras = sbn.notification.extras
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty()
        val body = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString().orEmpty()
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString().orEmpty()
        if (title.isEmpty() && body.isEmpty() && bigText.isEmpty()) return

        val app = sbn.packageName
        // Real categories when the source app provides them (calls, messages),
        // heuristics otherwise — so every kind is mirrored with the right label.
        val category = when (sbn.notification.category) {
            Notification.CATEGORY_CALL -> "call"
            Notification.CATEGORY_EMAIL, Notification.CATEGORY_MESSAGE -> "message"
            Notification.CATEGORY_SYSTEM -> "system"
            else -> {
                val text = "$app $title".lowercase()
                when {
                    text.contains("call") || text.contains("ringing") || text.contains("incoming") -> "call"
                    text.contains("message") || text.contains("whatsapp") ||
                        text.contains("telegram") || text.contains("sms") -> "message"
                    text.contains("system") || text.contains("update") -> "system"
                    else -> "app"
                }
            }
        }

        val token = getSharedPreferences("sethu", Context.MODE_PRIVATE)
            .getString("token", "").orEmpty()
        if (token.isEmpty()) return // never sync before pairing succeeds

        val payload = JSONObject()
            .put("id", sbn.key)
            .put("token", token)
            .put("category", category)
            .put("app", app)
            .put("title", title)
            .put("body", if (bigText.isNotEmpty()) bigText else body)
            .put("ts_ms", sbn.postTime)

        // Keep a local record so the app's Live Feed shows what was forwarded.
        try {
            File(filesDir, "notifications_$token.jsonl").appendText(payload.toString() + "\n")
        } catch (_: Exception) {
        }

        // Persist to the outbox first; DeliveryQueue delivers with retries
        // until the desktop confirms, so nothing is lost while offline.
        DeliveryQueue.enqueue(this, payload)
    }
}
