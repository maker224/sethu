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
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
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
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL

class MainActivity : android.app.Activity() {

    private enum class Page { FEED, MACHINES, TRANSFERS, SETTINGS }
    private var page = Page.FEED
    private var createMode = true
    private var pendingPeer: String? = null

    private lateinit var pages: LinearLayout
    private lateinit var navBar: LinearLayout
    private lateinit var statusText: TextView
    private lateinit var statusPill: TextView
    private lateinit var grantButton: Button
    private lateinit var hostInput: EditText
    private lateinit var codeInput: EditText
    private lateinit var pairStatus: TextView
    private lateinit var connectButton: Button
    private lateinit var testButton: Button
    private lateinit var createTab: TextView
    private lateinit var joinTab: TextView
    private lateinit var transferFiles: LinearLayout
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
    private fun pairToken() = prefs().getString("token", "").orEmpty()
    private fun notificationFile() = File(filesDir, "notifications_${pairToken()}.jsonl")
    private fun listenerEnabled() =
        prefs().getBoolean("listener_connected", false) && isNotificationAccessGranted()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.decorView.setBackgroundColor(bg)
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(bg)
        }
        root.addView(brandHeader())
        root.addView(connectionCard())
        root.addView(pairCard())
        root.addView(navigation())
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

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 42 && resultCode == RESULT_OK && data?.data != null) {
            uploadFile(data.data!!)
        }
    }

    // -----------------------------------------------------------------------
    // Design primitives
    // -----------------------------------------------------------------------
    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()
    private fun matchWrap() = LinearLayout.LayoutParams(
        LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT
    )

    private fun rounded(fill: Int, stroke: Int = border, radius: Int = 12) = GradientDrawable().apply {
        shape = GradientDrawable.RECTANGLE
        cornerRadius = dp(radius).toFloat()
        setColor(fill)
        setStroke(dp(1), stroke)
    }

    private fun card() = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        background = rounded(surface)
        layoutParams = matchWrap().apply { setMargins(dp(16), dp(6), dp(16), dp(6)) }
        setPadding(dp(16), dp(14), dp(16), dp(14))
    }

    private fun title(text: String, size: Float, color: Int = textColor, serif: Boolean = false) =
        TextView(this).apply {
            this.text = text; textSize = size; setTextColor(color)
            if (serif) typeface = Typeface.SERIF
        }

    private fun mono(text: String, size: Float = 12f, color: Int = secondary) =
        TextView(this).apply {
            this.text = text; textSize = size; setTextColor(color); typeface = Typeface.MONOSPACE
        }

    private fun pill(label: String, color: Int, tint: Int) = TextView(this).apply {
        text = label; textSize = 11f; setTextColor(color); typeface = Typeface.DEFAULT_BOLD
        background = rounded(tint, tint, 6)
        setPadding(dp(8), dp(3), dp(8), dp(3))
        layoutParams = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply { setMargins(0, 0, dp(6), 0) }
    }

    private fun button(label: String, filled: Boolean = false, onClick: () -> Unit) = Button(this).apply {
        text = label; textSize = 13f
        setTextColor(if (filled) Color.WHITE else accent)
        background = rounded(if (filled) accent else surface, if (filled) accent else border, 8)
        setPadding(dp(12), dp(8), dp(12), dp(8))
        setOnClickListener { onClick() }
    }

    private fun toast(message: String) = Toast.makeText(this, message, Toast.LENGTH_SHORT).show()

    // -----------------------------------------------------------------------
    // Header / status / pairing
    // -----------------------------------------------------------------------
    private fun brandHeader() = LinearLayout(this).apply {
        orientation = LinearLayout.HORIZONTAL
        setBackgroundColor(sidebar)
        setPadding(dp(16), dp(18), dp(16), dp(12))
        addView(TextView(this@MainActivity).apply {
            text = "S"; textSize = 22f; setTextColor(Color.WHITE); typeface = Typeface.SERIF
            gravity = Gravity.CENTER; background = rounded(accent, accent, 10)
            layoutParams = LinearLayout.LayoutParams(dp(38), dp(38))
        })
        addView(LinearLayout(this@MainActivity).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(10), 0, 0, 0)
            addView(title("Sethu", 20f, textColor, true))
            addView(title("Local control surface", 11f, secondary))
        })
    }

    private fun connectionCard(): LinearLayout {
        val card = card()
        statusPill = pill("CHECKING", warning, warningTint)
        statusText = title("Checking status…", 13f, secondary)
        card.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            addView(statusPill); addView(statusText)
        })
        return card
    }

    private fun updateConnection() {
        val access = listenerEnabled()
        val paired = isPaired()
        when {
            access && paired -> {
                statusPill.text = "SYNCING"
                statusPill.background = rounded(successTint, successTint, 6); statusPill.setTextColor(success)
                statusText.text = "Notifications → ${desktopHost()}"
            }
            access -> {
                statusPill.text = "NOT PAIRED"
                statusPill.background = rounded(warningTint, warningTint, 6); statusPill.setTextColor(warning)
                statusText.text = "Access granted — pair below"
            }
            else -> {
                statusPill.text = "ACCESS NEEDED"
                statusPill.background = rounded(errorTint, errorTint, 6); statusPill.setTextColor(error)
                statusText.text = "Grant notification access to sync"
            }
        }
        grantButton.visibility = if (access) View.GONE else View.VISIBLE
        pairStatus.text = if (paired) "Paired with ${desktopHost()}" else "Not paired yet"
        pairStatus.setTextColor(if (paired) success else secondary)
        testButton.visibility = if (paired) View.VISIBLE else View.GONE
        connectButton.text = if (paired) "Reconnect" else "Connect"
    }

    private fun pairCard(): LinearLayout {
        val card = card()
        card.addView(title("QUICK PAIR", 11f, muted))
        pairStatus = title("Not paired yet", 14f, secondary, true)

        createTab = TextView(this).apply {
            text = "Create code"; textSize = 12f; setPadding(dp(10), dp(6), dp(10), dp(6))
            setOnClickListener { createMode = true; updatePairMode() }
        }
        joinTab = TextView(this).apply {
            text = "Join code"; textSize = 12f; setPadding(dp(10), dp(6), dp(10), dp(6))
            setOnClickListener { createMode = false; updatePairMode() }
        }
        card.addView(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            addView(createTab); addView(joinTab)
        })

        codeInput = EditText(this).apply {
            hint = "6-digit code"; textSize = 16f; typeface = Typeface.MONOSPACE
            background = rounded(surface, border, 8)
            setPadding(dp(10), dp(8), dp(10), dp(8))
            layoutParams = matchWrap()
        }
        hostInput = EditText(this).apply {
            setText(desktopHost()); hint = "Computer IP"; textSize = 13f; typeface = Typeface.MONOSPACE
            background = rounded(surface, border, 8)
            setPadding(dp(10), dp(8), dp(10), dp(8))
            layoutParams = matchWrap().apply { setMargins(0, dp(6), 0, 0) }
        }
        connectButton = button("Connect", true) { connect() }
        testButton = button("Send test notification") { postTestNotification() }
        grantButton = button("Grant notification access") {
            startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
        }

        card.addView(codeInput)
        card.addView(hostInput)
        card.addView(connectButton)
        card.addView(testButton)
        card.addView(grantButton)
        updatePairMode()
        return card
    }

    private fun updatePairMode() {
        createTab.background = rounded(if (createMode) accentTint else surface, if (createMode) accent else border, 8)
        createTab.setTextColor(if (createMode) accent else secondary)
        joinTab.background = rounded(if (!createMode) accentTint else surface, if (!createMode) accent else border, 8)
        joinTab.setTextColor(if (!createMode) accent else secondary)
        codeInput.visibility = if (createMode) View.GONE else View.VISIBLE
        hostInput.visibility = if (createMode) View.GONE else View.VISIBLE
        connectButton.text = if (createMode) "Create code on computer first" else "Connect"
    }

    private fun connect() {
        if (createMode) {
            toast("Create a code on your computer, then switch to Join code")
            return
        }
        val code = codeInput.text.toString().filter { it.isDigit() }
        if (code.length != 6) { toast("Enter the 6-digit code"); return }
        val host = hostInput.text.toString().trim().ifEmpty { getString(R.string.sethu_desktop_host) }
        Thread {
            var token: String? = null
            try {
                val connection = URL("http://$host:9702/pair").openConnection() as HttpURLConnection
                connection.requestMethod = "POST"; connection.doOutput = true
                connection.connectTimeout = 4000; connection.readTimeout = 4000
                connection.outputStream.use { it.write("{\"code\":\"$code\"}".toByteArray()) }
                val response = connection.inputStream.bufferedReader().readText()
                token = JSONObject(response).optString("token").ifEmpty { null }
                connection.disconnect()
            } catch (_: Exception) { }
            runOnUiThread {
                if (token != null) {
                    prefs().edit().putString("desktop_host", host)
                        .putString("token", token).putBoolean("paired", true).apply()
                    toast("Paired with $host")
                } else {
                    toast("Invalid code or unreachable computer")
                }
                updateConnection(); renderPage()
            }
        }.start()
    }

    private fun navigation(): HorizontalScrollView {
        navBar = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        for ((tab, label) in listOf(
            Page.FEED to "Live Feed", Page.MACHINES to "Machines",
            Page.TRANSFERS to "Transfers", Page.SETTINGS to "Settings"
        )) {
            val item = TextView(this).apply {
                text = label; textSize = 12f; setPadding(dp(12), dp(8), dp(12), dp(8))
                setOnClickListener { page = tab; renderPage() }
            }
            navButtons[tab] = item; navBar.addView(item)
        }
        return HorizontalScrollView(this).apply { addView(navBar) }
    }

    private fun renderPage() {
        for ((tab, item) in navButtons) {
            item.setBackgroundColor(if (tab == page) accentTint else Color.TRANSPARENT)
            item.setTextColor(if (tab == page) accent else secondary)
        }
        pages.removeAllViews()
        val view = when (page) {
            Page.FEED -> feedPage(); Page.MACHINES -> machinesPage()
            Page.TRANSFERS -> transfersPage(); Page.SETTINGS -> settingsPage()
        }
        pages.addView(view, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.MATCH_PARENT
        ))
    }

    private fun shell(content: LinearLayout) = ScrollView(this).apply {
        setBackgroundColor(bg); addView(content)
    }

    private fun content(): LinearLayout = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(dp(8), dp(10), dp(8), dp(20))
    }

    // -----------------------------------------------------------------------
    // Pages
    // -----------------------------------------------------------------------
    private fun feedPage(): ScrollView {
        val c = content()
        c.addView(title("Live Feed", 22f, textColor, true))
        c.addView(title("Notifications mirrored from your phone", 12f, muted))
        val lines = try { notificationFile().readLines().takeLast(60) } catch (_: Exception) { emptyList() }
        if (lines.isEmpty()) c.addView(card().apply {
            addView(title("Waiting for notifications", 15f, secondary, true))
            addView(title("Grant access, pair, then send a test notification.", 12f, muted))
        })
        for (line in lines.reversed()) {
            try {
                val item = JSONObject(line)
                val category = item.optString("category", "app")
                val (pillColor, pillTint) = when (category) {
                    "call" -> error to errorTint; "message" -> success to successTint
                    "system" -> warning to warningTint; else -> accent to accentTint
                }
                c.addView(card().apply {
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
        return shell(c)
    }

    private fun machinesPage(): ScrollView {
        val c = content()
        c.addView(title("Machines", 22f, textColor, true))
        c.addView(title("Devices in your Sethu network", 12f, muted))
        c.addView(card().apply {
            addView(title("Your computer", 14f, textColor, true))
            addView(pill(if (isPaired()) "PAIRED" else "NOT PAIRED",
                if (isPaired()) success else warning, if (isPaired()) successTint else warningTint))
            addView(mono(desktopHost(), 12f, secondary))
            addView(mono("TCP 9702 · notification + file bridge", 11f, muted))
        })
        return shell(c)
    }

    private fun transfersPage(): ScrollView {
        val c = content()
        c.addView(title("File Transfers", 22f, textColor, true))
        c.addView(title("Send files to your computer and pull files back", 12f, muted))
        c.addView(card().apply {
            addView(button("Send file to computer", true) {
                val intent = Intent(Intent.ACTION_GET_CONTENT).apply { type = "*/*" }
                startActivityForResult(intent, 42)
            })
        })
        transferFiles = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        c.addView(transferFiles)
        refreshRemoteFiles()
        return shell(c)
    }

    private fun refreshRemoteFiles() {
        Thread {
            val files = try {
                val connection = URL("http://${desktopHost()}:9702/files?token=${pairToken()}").openConnection() as HttpURLConnection
                connection.connectTimeout = 3000; connection.readTimeout = 3000
                val response = connection.inputStream.bufferedReader().readText()
                connection.disconnect()
                JSONObject(response).optJSONArray("files")
            } catch (_: Exception) { null }
            runOnUiThread {
                transferFiles.removeAllViews()
                if (files == null || files.length() == 0) {
                    transferFiles.addView(card().apply {
                        addView(title("No files on computer yet", 13f, secondary))
                    })
                } else {
                    for (i in 0 until files.length()) {
                        val item = files.getJSONObject(i)
                        val name = item.optString("name")
                        transferFiles.addView(card().apply {
                            addView(title(name, 13f, textColor, true))
                            addView(mono("${item.optLong("size") / 1024} KB", 11f, muted))
                            addView(button("Download") { downloadFile(name) })
                        })
                    }
                }
            }
        }.start()
    }

    private fun uploadFile(uri: Uri) {
        val name = uri.lastPathSegment?.substringAfterLast('/') ?: "mobile-file"
        Thread {
            var ok = false
            try {
                val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: return@Thread
                val encoded = java.net.URLEncoder.encode(name, "UTF-8")
                val connection = URL("http://${desktopHost()}:9702/upload?token=${pairToken()}&name=$encoded").openConnection() as HttpURLConnection
                connection.requestMethod = "POST"; connection.doOutput = true
                connection.connectTimeout = 5000; connection.readTimeout = 10000
                connection.outputStream.use { it.write(bytes) }
                ok = connection.responseCode == 200
                connection.disconnect()
            } catch (_: Exception) { }
            runOnUiThread {
                toast(if (ok) "File sent to computer" else "Upload failed")
                refreshRemoteFiles()
            }
        }.start()
    }

    private fun downloadFile(name: String) {
        Thread {
            var ok = false
            try {
                val encoded = java.net.URLEncoder.encode(name, "UTF-8")
                val connection = URL("http://${desktopHost()}:9702/download?token=${pairToken()}&name=$encoded").openConnection() as HttpURLConnection
                connection.connectTimeout = 5000; connection.readTimeout = 10000
                val bytes = connection.inputStream.use { it.readBytes() }
                val dir = File(getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS), "Sethu").apply { mkdirs() }
                FileOutputStream(File(dir, name)).use { it.write(bytes) }
                ok = true
                connection.disconnect()
            } catch (_: Exception) { }
            runOnUiThread { toast(if (ok) "Saved to Sethu downloads" else "Download failed") }
        }.start()
    }

    private fun settingsPage(): ScrollView {
        val c = content()
        c.addView(title("Settings", 22f, textColor, true))
        c.addView(card().apply {
            addView(title("Session", 13f, textColor, true))
            addView(pill("ISOLATED", success, successTint))
            addView(mono("Desktop: ${desktopHost()}", 11f, secondary))
            addView(mono("Device: ${Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID)}", 11f, secondary))
            addView(mono("Pairing scope: ${pairToken().ifEmpty { "none" }}", 11f, secondary))
        })
        c.addView(card().apply {
            addView(button("Refresh status") { updateConnection(); renderPage() })
            if (!listenerEnabled()) {
                addView(button("Grant notification access") {
                    startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                })
            }
            addView(button("Restart application", true) { restartApp() })
            if (isPaired()) {
                addView(button("Forget pairing and data") {
                    // Capture before clearing prefs: the background request
                    // needs the real host and token. (Reading desktopHost()
                    // after prefs.clear() used to fall back to the default
                    // host and the computer never learned about the unpair.)
                    val token = pairToken()
                    val host = desktopHost()
                    if (token.isNotEmpty()) File(filesDir, "notifications_$token.jsonl").delete()
                    DeliveryQueue.clear(this@MainActivity)
                    prefs().edit().clear().apply()
                    updateConnection(); renderPage()
                    Thread {
                        var removedOnComputer = false
                        if (token.isNotEmpty()) {
                            try {
                                val url = URL("http://$host:9702/unpair?token=$token")
                                val connection = url.openConnection() as HttpURLConnection
                                connection.requestMethod = "GET"
                                connection.connectTimeout = 3000; connection.readTimeout = 3000
                                removedOnComputer = connection.responseCode == 200
                                connection.disconnect()
                            } catch (_: Exception) {
                            }
                        }
                        runOnUiThread {
                            toast(
                                if (removedOnComputer) "Pairing and data removed on both devices"
                                else "Pairing removed on this phone — the computer could not be reached; unlink there too"
                            )
                        }
                    }.start()
                })
            }
        })
        return shell(c)
    }

    private fun restartApp() {
        val intent = packageManager.getLaunchIntentForPackage(packageName)
        if (intent != null) {
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
            startActivity(intent)
        }
        finish()
    }

    private fun isNotificationAccessGranted(): Boolean {
        val flat = Settings.Secure.getString(contentResolver, "enabled_notification_listeners").orEmpty()
        val expected = ComponentName(this, SethuNotificationListener::class.java).flattenToString()
        return flat.split(":").contains(expected)
    }

    private fun postTestNotification() {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(NotificationChannel("sethu_test", "Sethu test", NotificationManager.IMPORTANCE_DEFAULT))
        }
        val intent = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        manager.notify(1001, NotificationCompat.Builder(this, "sethu_test")
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle("Sethu test").setContentText("Hello from your phone")
            .setContentIntent(intent).setAutoCancel(true).build())
        toast("Test notification sent")
    }
}
