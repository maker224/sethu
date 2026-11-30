package com.sethu.sync

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.core.app.NotificationCompat
import org.json.JSONObject
import java.io.File

class MainActivity : android.app.Activity() {

    private enum class Page { FEED, MACHINES, TRANSFERS, SETTINGS }
    private var page = Page.FEED

    private lateinit var root: LinearLayout
    private lateinit var pages: LinearLayout
    private lateinit var navBar: LinearLayout
    private lateinit var statusText: TextView
    private lateinit var statusPill: TextView
    private val navButtons = mutableMapOf<Page, TextView>()

    private val bg = Color.parseColor("#FBFaf6")
    private val surface = Color.parseColor("#FFFFFF")
    private val sidebar = Color.parseColor("#F4F1EA")
    private val border = Color.parseColor("#E4E0D6")
    private val textColor = Color.parseColor("#1B1D22")
    private val secondary = Color.parseColor("#5B5F68")
    private val muted = Color.parseColor("#9A9EA6")
    private val accent = Color.parseColor("#2F5BFF")
    private val accentTint = Color.parseColor("#E8EDFF")
    private val success = Color.parseColor("#17A26B")
    private val successTint = Color.parseColor("#E3F5EC")
    private val warning = Color.parseColor("#D98A14")
    private val warningTint = Color.parseColor("#FBF0DC")
    private val error = Color.parseColor("#D8453A")
    private val errorTint = Color.parseColor("#FBE6E3")

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.decorView.setBackgroundColor(bg)

        root = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setBackgroundColor(bg) }
        root.addView(brandHeader())
        root.addView(connectionCard())
        root.addView(pairCard())
        root.addView(navigation())
        pages = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; layoutParams = matchWrap() }
        root.addView(pages, matchFill())
        setContentView(root)
        renderPage()
    }

    override fun onResume() {
        super.onResume()
        updateConnection()
        renderPage()
    }

    // -----------------------------------------------------------------------
    // Shared design components
    // -----------------------------------------------------------------------
    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()

    private fun matchWrap() = LinearLayout.LayoutParams(
        LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT
    )

    private fun matchFill() = LinearLayout.LayoutParams(0, 0, 1f).apply {
        weight = 1f
    }

    private fun rounded(fill: Int, stroke: Int = border, radius: Int = 12): GradientDrawable =
        GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dp(radius).toFloat()
            setColor(fill)
            setStroke(dp(1), stroke)
        }

    private fun card(): LinearLayout = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        background = rounded(surface)
        layoutParams = matchWrap().apply { setMargins(dp(16), dp(6), dp(16), dp(6)) }
        setPadding(dp(16), dp(14), dp(16), dp(14))
    }

    private fun title(text: String, size: Float, color: Int = textColor, serif: Boolean = false): TextView =
        TextView(this).apply {
            this.text = text
            textSize = size
            setTextColor(color)
            if (serif) typeface = Typeface.SERIF
        }

    private fun mono(text: String, size: Float = 12f, color: Int = secondary): TextView =
        TextView(this).apply {
            this.text = text
            textSize = size
            setTextColor(color)
            typeface = Typeface.MONOSPACE
        }

    private fun pill(label: String, color: Int, tint: Int): TextView = TextView(this).apply {
        text = label
        textSize = 11f
        setTextColor(color)
        typeface = Typeface.DEFAULT_BOLD
        background = rounded(tint, tint, 6)
        setPadding(dp(8), dp(3), dp(8), dp(3))
        layoutParams = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply { setMargins(0, 0, dp(6), 0) }
    }

    private fun button(label: String, filled: Boolean = false, onClick: () -> Unit): Button =
        Button(this).apply {
            text = label
            textSize = 13f
            setTextColor(if (filled) Color.WHITE else accent)
            background = rounded(if (filled) accent else surface, if (filled) accent else border, 8)
            setPadding(dp(12), dp(8), dp(12), dp(8))
            setOnClickListener { onClick() }
        }

    // -----------------------------------------------------------------------
    // Header, status, pairing, navigation
    // -----------------------------------------------------------------------
    private fun brandHeader(): LinearLayout {
        val logo = TextView(this).apply {
            text = "S"
            textSize = 22f
            setTextColor(Color.WHITE)
            typeface = Typeface.SERIF
            gravity = Gravity.CENTER
            background = GradientDrawable().apply {
                shape = GradientDrawable.RECTANGLE
                cornerRadius = dp(10).toFloat()
                setColor(accent)
            }
            layoutParams = LinearLayout.LayoutParams(dp(38), dp(38))
        }
        return LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setBackgroundColor(sidebar)
            setPadding(dp(16), dp(18), dp(16), dp(12))
            addView(logo)
            addView(LinearLayout(this@MainActivity).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(dp(10), 0, 0, 0)
                addView(title("Sethu", 20f, textColor, true))
                addView(title("Local control surface", 11f, secondary))
            })
        }
    }

    private fun connectionCard(): LinearLayout {
        val card = card()
        statusPill = pill("CHECKING", warning, warningTint)
        statusText = title("Checking notification access…", 13f, secondary)
        card.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            addView(statusPill)
            addView(statusText)
        })
        return card
    }

    private fun updateConnection() {
        val prefs = getSharedPreferences("sethu", Context.MODE_PRIVATE)
        val connected = prefs.getBoolean("listener_connected", false) && isListenerEnabled()
        statusPill.text = if (connected) "CONNECTED" else "NOT CONNECTED"
        statusPill.background = rounded(if (connected) successTint else errorTint, if (connected) successTint else errorTint, 6)
        statusPill.setTextColor(if (connected) success else error)
        statusText.text = if (connected) {
            "Forwarding all notifications to ${getString(R.string.sethu_desktop_host)}"
        } else {
            "Grant notification access to start syncing"
        }
    }

    private fun pairCard(): LinearLayout {
        val card = card()
        card.addView(title("PAIR A DEVICE", 11f, muted))
        card.addView(title("Computer: ${getString(R.string.sethu_desktop_host)}", 14f, textColor, true))
        card.addView(mono("Desktop listens on port 9702", 11f, muted))
        card.addView(button("Grant notification access", true) {
            startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
        })
        return card
    }

    private fun navigation(): android.widget.HorizontalScrollView {
        navBar = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        val scroll = HorizontalScrollView(this).apply { addView(navBar) }
        for ((tab, label) in listOf(
            Page.FEED to "Live Feed",
            Page.MACHINES to "Machines",
            Page.TRANSFERS to "Transfers",
            Page.SETTINGS to "Settings"
        )) {
            val button = TextView(this).apply {
                text = label
                textSize = 12f
                setPadding(dp(12), dp(8), dp(12), dp(8))
                setOnClickListener { page = tab; renderPage() }
            }
            navButtons[tab] = button
            navBar.addView(button)
        }
        return scroll
    }

    private fun renderPage() {
        for ((tab, button) in navButtons) {
            button.setBackgroundColor(if (tab == page) accentTint else Color.TRANSPARENT)
            button.setTextColor(if (tab == page) accent else secondary)
        }
        pages.removeAllViews()
        when (page) {
            Page.FEED -> pages.addView(feedPage())
            Page.MACHINES -> pages.addView(machinesPage())
            Page.TRANSFERS -> pages.addView(transfersPage())
            Page.SETTINGS -> pages.addView(settingsPage())
        }
    }

    private fun pageShell(content: LinearLayout): ScrollView = ScrollView(this).apply {
        setBackgroundColor(bg)
        addView(content)
    }

    // -----------------------------------------------------------------------
    // Pages
    // -----------------------------------------------------------------------
    private fun feedPage(): ScrollView {
        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(8), dp(10), dp(8), dp(20))
        }
        content.addView(title("Live Feed", 22f, textColor, true))
        content.addView(title("Notifications mirrored from your phone", 12f, muted))

        val file = File(filesDir, "notifications.jsonl")
        val lines = if (file.exists()) file.readLines().takeLast(60) else emptyList()
        if (lines.isEmpty()) {
            content.addView(card().apply {
                addView(title("Waiting for notifications", 15f, secondary, true))
                addView(title("Grant access, then send a test notification below.", 12f, muted))
            })
        }
        for (line in lines.reversed()) {
            try {
                val item = JSONObject(line)
                val category = item.optString("category", "app")
                val (pillColor, pillTint) = when (category) {
                    "call" -> error to errorTint
                    "message" -> success to successTint
                    "system" -> warning to warningTint
                    else -> accent to accentTint
                }
                val entry = card().apply {
                    addView(LinearLayout(this@MainActivity).apply {
                        orientation = LinearLayout.HORIZONTAL
                        addView(pill(category.uppercase(), pillColor, pillTint))
                        addView(mono(item.optString("app", "app"), 11f, muted))
                    })
                    addView(title(item.optString("title", ""), 14f, textColor, true))
                    val body = item.optString("body", "")
                    if (body.isNotEmpty()) addView(title(body, 12f, secondary))
                }
                content.addView(entry)
            } catch (_: Exception) { }
        }
        content.addView(card().apply {
            addView(button("Send test notification", true) { postTestNotification(); renderPage() })
        })
        return pageShell(content)
    }

    private fun machinesPage(): ScrollView {
        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(8), dp(10), dp(8), dp(20))
        }
        content.addView(title("Machines", 22f, textColor, true))
        content.addView(title("Devices in your Sethu network", 12f, muted))
        content.addView(card().apply {
            addView(title("Your computer", 14f, textColor, true))
            addView(pill("DIRECT", success, successTint))
            addView(mono(getString(R.string.sethu_desktop_host), 12f, secondary))
            addView(mono("TCP 9702 · notification bridge", 11f, muted))
        })
        return pageShell(content)
    }

    private fun transfersPage(): ScrollView {
        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(8), dp(10), dp(8), dp(20))
        }
        content.addView(title("File Transfers", 22f, textColor, true))
        content.addView(card().apply {
            addView(title("Transfers are managed on your computer", 14f, textColor, true))
            addView(title("This mobile app is dedicated to notification sync.", 12f, muted))
        })
        return pageShell(content)
    }

    private fun settingsPage(): ScrollView {
        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(8), dp(10), dp(8), dp(20))
        }
        content.addView(title("Settings", 22f, textColor, true))
        content.addView(card().apply {
            addView(title("Session", 13f, textColor, true))
            addView(pill("ISOLATED", success, successTint))
            addView(mono("Desktop: ${getString(R.string.sethu_desktop_host)}", 11f, secondary))
            addView(mono("Device: ${Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID)}", 11f, secondary))
        })
        content.addView(card().apply {
            addView(button("Refresh status") { updateConnection(); renderPage() })
            addView(button("Send test notification", true) { postTestNotification() })
        })
        return pageShell(content)
    }

    // -----------------------------------------------------------------------
    // Helpers
    // -----------------------------------------------------------------------
    private fun isListenerEnabled(): Boolean {
        val flat = Settings.Secure.getString(contentResolver, "enabled_notification_listeners").orEmpty()
        val expected = ComponentName(this, SethuNotificationListener::class.java).flattenToString()
        return flat.split(":").contains(expected)
    }

    private fun postTestNotification() {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel("sethu_test", "Sethu test", NotificationManager.IMPORTANCE_DEFAULT)
            )
        }
        val intent = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        manager.notify(1001, NotificationCompat.Builder(this, "sethu_test")
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle("Sethu test")
            .setContentText("Hello from your phone")
            .setContentIntent(intent)
            .setAutoCancel(true)
            .build())
    }
}
