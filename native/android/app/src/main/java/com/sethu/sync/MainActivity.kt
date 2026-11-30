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
import android.widget.EditText
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.core.app.NotificationCompat
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

class MainActivity : android.app.Activity() {

    private enum class Page { FEED, MACHINES, TRANSFERS, SETTINGS }
    private var page = Page.FEED

    private lateinit var root: LinearLayout
    private lateinit var pages: LinearLayout
    private lateinit var navBar: LinearLayout
    private lateinit var statusText: TextView
    private lateinit var statusPill: TextView
    private lateinit var grantButton: Button
    private lateinit var hostInput: EditText
    private lateinit var pairStatus: TextView
    private lateinit var connectButton: Button
    private lateinit var testButton: Button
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

    private fun prefs() = getSharedPreferences("sethu", Context.MODE_PRIVATE)
    private fun desktopHost(): String =
        prefs().getString("desktop_host", getString(R.string.sethu_desktop_host)).orEmpty()
    private fun isPaired() = prefs().getBoolean("paired", false)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.decorView.setBackgroundColor(bg)

        root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(bg)
        }
        root.addView(brandHeader())
        root.addView(connectionCard())
        root.addView(pairCard())
        root.addView(navigation())

        // FIX: in a vertical LinearLayout the pages container must fill the
        // width and take the remaining height. Width 0 made every page blank.
        pages = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f
            )
        }
        root.addView(pages)

        setContentView(root)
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

    private fun toast(message: String) {
        Toast.makeText(this, message, Toast.LENGTH_SHORT).show()
    }

    // -----------------------------------------------------------------------
    // Header, status, pairing, navigation
    // -----------------------------------------------------------------------
    private fun brandHeader(): LinearLayout {
        val logo = TextView(this).apply {
            text = "S"; textSize = 22f; setTextColor(Color.WHITE)
            typeface = Typeface.SERIF; gravity = Gravity.CENTER
            background = GradientDrawable().apply {
                shape = GradientDrawable.RECTANGLE
                cornerRadius = dp(10).toFloat(); setColor(accent)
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
        val listenerOn = prefs().getBoolean("listener_connected", false) && isListenerEnabled()
        val paired = isPaired()
        when {
            listenerOn && paired -> {
                statusPill.text = "SYNCING"
                statusPill.background = rounded(successTint, successTint, 6)
                statusPill.setTextColor(success)
                statusText.text = "Notifications → ${desktopHost()}"
            }
            listenerOn -> {
                statusPill.text = "NOT PAIRED"
                statusPill.background = rounded(warningTint, warningTint, 6)
                statusPill.setTextColor(warning)
                statusText.text = "Access granted — connect to your computer below"
            }
            else -> {
                statusPill.text = "ACCESS NEEDED"
                statusPill.background = rounded(errorTint, errorTint, 6)
                statusPill.setTextColor(error)
                statusText.text = "Grant notification access to start syncing"
            }
        }

        grantButton.visibility = if (listenerOn) View.GONE else View.VISIBLE
        pairStatus.text = if (paired) "Paired with ${desktopHost()}" else "Not paired yet"
        pairStatus.setTextColor(if (paired) success else secondary)
        connectButton.text = if (paired) "Reconnect" else "Connect to computer"
        testButton.visibility = if (paired) View.VISIBLE else View.GONE
    }

    private fun pairCard(): LinearLayout {
        val card = card()
        card.addView(title("QUICK PAIR", 11f, muted))
        pairStatus = title("Not paired yet", 14f, secondary, true)

        hostInput = EditText(this).apply {
            setText(desktopHost())
            hint = "Computer IP address"
            textSize = 13f
            typeface = Typeface.MONOSPACE
            background = rounded(surface, border, 8)
            setPadding(dp(10), dp(8), dp(10), dp(8))
            layoutParams = matchWrap().apply { setMargins(0, dp(8), 0, dp(6)) }
        }

        connectButton = button("Connect to computer", true) { connectToComputer() }
        testButton = button("Send test notification") { postTestNotification() }
        grantButton = button("Grant notification access") {
            startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
        }

        card.addView(pairStatus)
        card.addView(hostInput)
        card.addView(connectButton)
        card.addView(testButton)
        card.addView(grantButton)
        return card
    }

    private fun connectToComputer() {
        val host = hostInput.text.toString().trim().ifEmpty { getString(R.string.sethu_desktop_host) }
        if (!host.matches(Regex("^[0-9a-zA-Z.:\\-]+$"))) {
            toast("Enter a valid IP address")
            return
        }
        Thread {
            var ok = false
            try {
                val connection = URL("http://$host:9702/notify").openConnection() as HttpURLConnection
                connection.requestMethod = "POST"
                connection.doOutput = true
                connection.connectTimeout = 3000
                connection.readTimeout = 3000
                val body = "{\"category\":\"app\",\"app\":\"sethu.pair\",\"title\":\"Pairing test\",\"body\":\"Connected from Android\"}"
                connection.outputStream.use { it.write(body.toByteArray()) }
                ok = connection.responseCode == 200
                connection.disconnect()
            } catch (_: Exception) { }
            runOnUiThread {
                if (ok) {
                    prefs().edit()
                        .putString("desktop_host", host)
                        .putBoolean("paired", true)
                        .apply()
                    toast("Paired with $host")
                } else {
                    toast("Could not reach $host:9702 — check IP and firewall")
                }
                updateConnection()
                renderPage()
            }
        }.start()
    }

    private fun navigation(): HorizontalScrollView {
        navBar = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        val scroll = HorizontalScrollView(this).apply { addView(navBar) }
        for ((tab, label) in listOf(
            Page.FEED to "Live Feed",
            Page.MACHINES to "Machines",
            Page.TRANSFERS to "Transfers",
            Page.SETTINGS to "Settings"
        )) {
            val item = TextView(this).apply {
                text = label
                textSize = 12f
                setPadding(dp(12), dp(8), dp(12), dp(8))
                setOnClickListener { page = tab; renderPage() }
            }
            navButtons[tab] = item
            navBar.addView(item)
        }
        return scroll
    }

    private fun renderPage() {
        for ((tab, button) in navButtons) {
            button.setBackgroundColor(if (tab == page) accentTint else Color.TRANSPARENT)
            button.setTextColor(if (tab == page) accent else secondary)
        }
        pages.removeAllViews()
        val view = when (page) {
            Page.FEED -> feedPage()
            Page.MACHINES -> machinesPage()
            Page.TRANSFERS -> transfersPage()
            Page.SETTINGS -> settingsPage()
        }
        pages.addView(view, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.MATCH_PARENT
        ))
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

        val lines = try {
            File(filesDir, "notifications.jsonl").readLines().takeLast(60)
        } catch (_: Exception) { emptyList() }

        if (lines.isEmpty()) {
            content.addView(card().apply {
                addView(title("Waiting for notifications", 15f, secondary, true))
                addView(title("Grant access, pair with your computer, then send a test notification.", 12f, muted))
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
                content.addView(card().apply {
                    addView(LinearLayout(this@MainActivity).apply {
                        orientation = LinearLayout.HORIZONTAL
                        addView(pill(category.uppercase(), pillColor, pillTint))
                        addView(mono(item.optString("app", "app"), 11f, muted))
                    })
                    addView(title(item.optString("title", ""), 14f, textColor, true))
                    val body = item.optString("body", "")
                    if (body.isNotEmpty()) addView(title(body, 12f, secondary))
                })
            } catch (_: Exception) { }
        }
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
            addView(pill(if (isPaired()) "PAIRED" else "NOT PAIRED", if (isPaired()) success else warning, if (isPaired()) successTint else warningTint))
            addView(mono(desktopHost(), 12f, secondary))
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
            addView(mono("Desktop: ${desktopHost()}", 11f, secondary))
            addView(mono("Device: ${Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID)}", 11f, secondary))
        })
        content.addView(card().apply {
            addView(button("Refresh status") { updateConnection(); renderPage() })
            addView(button("Grant notification access") {
                startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
            })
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
        toast("Test notification sent")
    }
}
