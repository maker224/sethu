package com.sethu.sync

import android.content.Context
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Durable delivery queue for notifications, Apple-Continuity style.
 *
 * Every captured notification is appended to an outbox file before any
 * network attempt. A single worker drains the outbox: each entry is POSTed
 * to the paired desktop and removed only after the desktop answers 200
 * (which means the notification is persisted and mirrored there). If the
 * desktop is unreachable the entries stay queued and the worker retries
 * with backoff — so nothing is lost while the desktop is offline, asleep
 * or restarting, and missed notifications backfill automatically on
 * reconnect.
 */
object DeliveryQueue {
    private const val MAX_PAYLOAD = 64 * 1024
    private val draining = AtomicBoolean(false)
    @Volatile private var backoffMs = 1000L
    /** Bumped by clear(); a running drain loop stops when it changes. */
    private val generation = java.util.concurrent.atomic.AtomicLong(0)

    private fun outboxFile(context: Context): File = File(context.filesDir, "outbox.jsonl")

    /** Drop every queued entry (used by Forget pairing): nothing survives locally. */
    fun clear(context: Context) {
        generation.incrementAndGet()
        backoffMs = 1000L
        try {
            outboxFile(context).delete()
        } catch (_: Exception) {
        }
    }

    /** Persist first — delivery is attempted after the entry is safely on disk. */
    fun enqueue(context: Context, payload: JSONObject) {
        try {
            if (payload.toString().length > MAX_PAYLOAD) {
                payload.put("body", payload.optString("body").take(8000))
            }
            File(context.filesDir, "outbox.jsonl").appendText(payload.toString() + "\n")
        } catch (_: Exception) {
            return
        }
        kick(context)
    }

    /** Starts the drain worker if it is not already running. */
    fun kick(context: Context) {
        if (!draining.compareAndSet(false, true)) return
        Thread {
            try {
                drainLoop(context)
            } finally {
                draining.set(false)
            }
            // If entries remain (desktop came back online later), try again.
            try {
                if (pendingCount(context) > 0) {
                    android.os.Handler(android.os.Looper.getMainLooper())
                        .postDelayed({ kick(context) }, backoffMs)
                }
            } catch (_: Exception) {
            }
        }.start()
    }

    private fun drainLoop(context: Context) {
        val file = outboxFile(context)
        val gen = generation.get()
        while (true) {
            // Pairing was forgotten mid-flight: stop without touching the new state.
            if (generation.get() != gen) return
            val pending = readPending(file)
            if (pending.isEmpty()) {
                backoffMs = 1000L
                return
            }
            val host = context.getSharedPreferences("sethu", Context.MODE_PRIVATE)
                .getString("desktop_host", context.getString(R.string.sethu_desktop_host))
                .orEmpty()
            var allFailed = true
            var unpairedByComputer = false
            for (entry in pending) {
                if (generation.get() != gen) return
                val status = post(host, entry)
                if (status == 200) {
                    allFailed = false
                    if (generation.get() != gen) return
                    removeFrom(file, entry)
                    backoffMs = 1000L
                } else if (status == 401) {
                    // The computer revoked this pairing (Unlink device there).
                    // Retrying can never succeed: stop, clear local state and
                    // tell the user to pair again.
                    unpairedByComputer = true
                    break
                } else {
                    // Stop at the first failure so order is preserved.
                    break
                }
            }
            if (unpairedByComputer) {
                markUnlinked(context)
                return
            }
            if (allFailed) {
                backoffMs = (backoffMs * 2).coerceAtMost(60_000L)
                Thread.sleep(backoffMs)
            }
        }
    }

    /**
     * The computer answered 401: it no longer knows this phone (Unlink device
     * on the Mac). Clear the pairing and queued data so nothing keeps retrying
     * forever, and notify the user + any open activity.
     */
    private fun markUnlinked(context: Context) {
        generation.incrementAndGet()
        try {
            outboxFile(context).delete()
        } catch (_: Exception) {
        }
        val prefs = context.getSharedPreferences("sethu", Context.MODE_PRIVATE)
        val token = prefs.getString("token", "").orEmpty()
        if (token.isNotEmpty()) {
            try {
                File(context.filesDir, "notifications_$token.jsonl").delete()
            } catch (_: Exception) {
            }
        }
        prefs.edit()
            .remove("token")
            .remove("paired")
            .putBoolean("unlinked_notice", true)
            .apply()
        try {
            context.sendBroadcast(
                android.content.Intent("com.sethu.sync.UNLINKED").setPackage(context.packageName)
            )
        } catch (_: Exception) {
        }
        android.os.Handler(android.os.Looper.getMainLooper()).post {
            android.widget.Toast.makeText(
                context,
                "Unlinked from the computer — pair again to sync",
                android.widget.Toast.LENGTH_LONG
            ).show()
        }
    }

    private fun readPending(file: File): List<String> {
        return try {
            file.readLines().filter { it.isNotBlank() }
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun removeFrom(file: File, entry: String) {
        try {
            val remaining = readPending(file).filter { it != entry }
            file.writeText(remaining.joinToString("") { it + "\n" })
        } catch (_: Exception) {
        }
    }

    private fun pendingCount(context: Context): Int = readPending(outboxFile(context)).size

    /** Delivered = desktop persisted and mirrored it. Anything else retries. */
    private fun post(host: String, entry: String): Int {
        return try {
            val connection = URL("http://$host:9702/notify").openConnection() as HttpURLConnection
            connection.requestMethod = "POST"
            connection.doOutput = true
            connection.connectTimeout = 4000
            connection.readTimeout = 6000
            connection.outputStream.use { it.write(entry.toByteArray(Charsets.UTF_8)) }
            val code = connection.responseCode
            connection.disconnect()
            code
        } catch (_: Exception) {
            0
        }
    }
}
