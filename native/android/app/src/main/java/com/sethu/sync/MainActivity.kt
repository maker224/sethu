package com.sethu.sync

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.app.NotificationCompat

class MainActivity : android.app.Activity() {
    private lateinit var status: TextView
    private lateinit var detail: TextView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        status = TextView(this).apply { textSize = 18f }
        detail = TextView(this).apply { textSize = 14f }

        val grant = Button(this).apply { text = "Grant notification access" }
        grant.setOnClickListener {
            startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
        }

        val test = Button(this).apply { text = "Send test notification" }
        test.setOnClickListener { postTestNotification() }

        val refresh = Button(this).apply { text = "Refresh status" }
        refresh.setOnClickListener { updateStatus() }

        setContentView(
            LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(32, 64, 32, 32)
                addView(TextView(this@MainActivity).apply {
                    text = "Sethu notification sync"
                    textSize = 22f
                })
                addView(status)
                addView(detail)
                addView(grant)
                addView(test)
                addView(refresh)
            }
        )
    }

    override fun onResume() {
        super.onResume()
        updateStatus()
    }

    private fun updateStatus() {
        val prefs = getSharedPreferences("sethu", Context.MODE_PRIVATE)
        val connected = prefs.getBoolean("listener_connected", false) && isListenerEnabled()
        if (connected) {
            status.text = "Connected ✓"
            detail.text = "All notifications are being forwarded to ${getString(R.string.sethu_desktop_host)}:9702\n\nCalls, messages and app alerts will appear in the Live Feed on your computer."
        } else {
            status.text = "Listener not enabled"
            detail.text = "Grant notification access, then come back here. The status updates automatically."
        }
    }

    private fun isListenerEnabled(): Boolean {
        val flat = Settings.Secure.getString(contentResolver, "enabled_notification_listeners").orEmpty()
        val expected = ComponentName(this, SethuNotificationListener::class.java).flattenToString()
        return flat.split(":").contains(expected)
    }

    private fun postTestNotification() {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                "sethu_test", "Sethu test", NotificationManager.IMPORTANCE_DEFAULT
            )
            manager.createNotificationChannel(channel)
        }
        val intent = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val notification = NotificationCompat.Builder(this, "sethu_test")
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle("Sethu test")
            .setContentText("Hello from your phone")
            .setContentIntent(intent)
            .setAutoCancel(true)
            .build()
        manager.notify(1001, notification)
    }
}
