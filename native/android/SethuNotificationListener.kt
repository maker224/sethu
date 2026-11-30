package com.sethu.sync

import android.app.Notification
import android.content.Context
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONObject
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.io.File

class SethuNotificationListener : NotificationListenerService() {

    override fun onListenerConnected() {
        super.onListenerConnected()
        getSharedPreferences("sethu", Context.MODE_PRIVATE)
            .edit().putBoolean("listener_connected", true).apply()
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
        if (title.isEmpty() && body.isEmpty()) return

        val app = sbn.packageName
        val text = "$app $title".lowercase()
        val category = when {
            text.contains("call") || text.contains("ringing") -> "call"
            text.contains("message") || text.contains("whatsapp") || text.contains("telegram") -> "message"
            text.contains("system") || text.contains("update") -> "system"
            else -> "app"
        }

        val token = getSharedPreferences("sethu", Context.MODE_PRIVATE)
            .getString("token", "").orEmpty()
        if (token.isEmpty()) return // never sync before pairing succeeds

        val payload = JSONObject()
            .put("token", token)
            .put("category", category)
            .put("app", app)
            .put("title", title)
            .put("body", body)
            .put("ts_ms", System.currentTimeMillis())

        // Keep a local record so the app's Live Feed shows what was forwarded.
        try {
            File(filesDir, "notifications_$token.jsonl").appendText(payload.toString() + "\n")
        } catch (_: Exception) { }

        Thread {
            try {
                val host = getSharedPreferences("sethu", Context.MODE_PRIVATE)
                    .getString("desktop_host", getString(R.string.sethu_desktop_host))
                val connection = URL("http://$host:9702/notify").openConnection() as HttpURLConnection
                connection.requestMethod = "POST"
                connection.doOutput = true
                connection.connectTimeout = 3000
                connection.readTimeout = 3000
                OutputStreamWriter(connection.outputStream, Charsets.UTF_8).use { writer ->
                    writer.write(payload.toString())
                    writer.flush()
                }
                connection.responseCode
                connection.disconnect()
            } catch (_: Exception) {
                // Desktop may be offline; the next notification will retry.
            }
        }.start()
    }
}
