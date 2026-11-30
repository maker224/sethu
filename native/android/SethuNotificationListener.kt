/*
 * Android notification bridge.
 *
 * With user consent, NotificationListenerService observes every posted
 * notification (including calls and messages) and forwards it to the Sethu
 * daemon's HTTP endpoint on the paired desktop:
 *
 *   http://<desktop-ip>:9702/notify
 *
 * Put the desktop IP in res/values/strings.xml as `sethu_desktop_host`.
 */
package com.sethu.sync

import android.app.Notification
import android.os.Build
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONObject
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL

class SethuNotificationListener : NotificationListenerService() {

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

        val payload = JSONObject()
            .put("category", category)
            .put("app", app)
            .put("title", title)
            .put("body", body)
            .put("ts_ms", System.currentTimeMillis())

        Thread {
            try {
                val host = getString(R.string.sethu_desktop_host)
                val connection = URL("http://$host:9702/notify").openConnection() as HttpURLConnection
                connection.requestMethod = "POST"
                connection.doOutput = true
                connection.connectTimeout = 3000
                connection.readTimeout = 3000
                OutputWriter(connection).use { it.write(payload.toString()) }
                connection.responseCode
                connection.disconnect()
            } catch (_: Exception) {
                // Desktop may be offline; the next notification will retry.
            }
        }.start()
    }

    private class OutputWriter(connection: HttpURLConnection) : AutoCloseable {
        private val writer = OutputStreamWriter(connection.outputStream, Charsets.UTF_8)
        fun write(text: String) {
            writer.write(text)
            writer.flush()
        }
        override fun close() = writer.close()
    }
}
