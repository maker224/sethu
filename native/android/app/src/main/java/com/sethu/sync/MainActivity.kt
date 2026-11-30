package com.sethu.sync

import android.content.ComponentName
import android.content.Intent
import android.os.Bundle
import android.provider.Settings
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView

class MainActivity : android.app.Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val label = TextView(this).apply { text = "Sethu notification sync" }
        val status = TextView(this).apply { text = if (isListenerEnabled()) "Listener enabled" else "Listener not enabled" }
        val button = Button(this).apply { text = "Grant notification access" }
        button.setOnClickListener {
            startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
        }

        setContentView(
            LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                addView(label)
                addView(status)
                addView(button)
            }
        )
    }

    private fun isListenerEnabled(): Boolean {
        val flat = Settings.Secure.getString(contentResolver, "enabled_notification_listeners").orEmpty()
        val expected = ComponentName(this, SethuNotificationListener::class.java).flattenToString()
        return flat.split(":").contains(expected)
    }
}
