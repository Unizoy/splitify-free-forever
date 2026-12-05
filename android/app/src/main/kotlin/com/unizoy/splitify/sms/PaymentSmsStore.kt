package com.unizoy.splitify.sms

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/** A payment waiting for the person to add it as an expense or dismiss it. No SMS text, only these fields. */
data class PaymentSuggestion(
    val id: String,
    val amountMinor: Long,
    val currency: String,
    val payee: String?,
    val receivedAt: Long,
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "id" to id,
        "amount" to amountMinor,
        "currency" to currency,
        "payee" to payee,
        "receivedAt" to receivedAt,
    )
}

/**
 * The phone-only store for payment SMS suggestions (app-private SharedPreferences, excluded from backups by the
 * app's backup rules). Holds the opt-in flag, the suggestions waiting for the person, and the duplicate hashes.
 * Nothing here is uploaded; the person's saved expense is the only thing that reaches the server.
 */
class PaymentSmsStore(context: Context) {
    private val app = context.applicationContext
    private val prefs = app.getSharedPreferences(FILE, Context.MODE_PRIVATE)

    /** The person turned suggestions on (Notification settings). The SMS receiver is enabled to match. */
    var enabled: Boolean
        get() = prefs.getBoolean(KEY_ENABLED, false)
        set(value) {
            synchronized(LOCK) {
                val edit = prefs.edit().putBoolean(KEY_ENABLED, value)
                if (!value) edit.remove(KEY_PENDING).remove(KEY_SEEN)
                edit.commit()
            }
            setReceiverEnabled(value)
        }

    /** The permission was asked for at least once (to tell "not asked yet" from "blocked"). */
    var permissionAsked: Boolean
        get() = prefs.getBoolean(KEY_ASKED, false)
        set(value) {
            prefs.edit().putBoolean(KEY_ASKED, value).apply()
        }

    /** False in builds made without the SMS receiver (`-PsplitifySmsSuggestions=false`, e.g. a Play build). */
    fun available(): Boolean = try {
        @Suppress("DEPRECATION")
        app.packageManager.getReceiverInfo(receiver(), PackageManager.MATCH_DISABLED_COMPONENTS)
        true
    } catch (_: PackageManager.NameNotFoundException) {
        false
    }

    /** Adds a suggestion unless it is a duplicate; returns it, or null for a duplicate or when turned off. */
    fun add(payment: ParsedPayment, now: Long): PaymentSuggestion? {
        synchronized(LOCK) {
            if (!enabled) return null
            val seen = readSeen()
            val check = DuplicateCheck(seen)
            if (check.isDuplicate(payment, now)) return null
            check.remember(payment, now)
            val suggestion = PaymentSuggestion(
                id = UUID.randomUUID().toString(),
                amountMinor = payment.amountMinor,
                currency = payment.currency,
                payee = payment.payee,
                receivedAt = now,
            )
            val pending = (readPending(now) + suggestion).takeLast(MAX_PENDING)
            prefs.edit()
                .putString(KEY_SEEN, JSONObject(seen as Map<*, *>).toString())
                .putString(KEY_PENDING, toJson(pending))
                .commit()
            return suggestion
        }
    }

    /** Suggestions still waiting, newest first. Ones older than [KEEP_PENDING_MS] are dropped. */
    fun pending(now: Long): List<PaymentSuggestion> = synchronized(LOCK) { readPending(now).asReversed() }

    fun get(id: String, now: Long): PaymentSuggestion? = pending(now).firstOrNull { it.id == id }

    /** Removes a suggestion (added as an expense or dismissed); its hashes stay so it is not suggested again. */
    fun remove(id: String, now: Long): Boolean {
        synchronized(LOCK) {
            val pending = readPending(now)
            val left = pending.filterNot { it.id == id }
            prefs.edit().putString(KEY_PENDING, toJson(left)).commit()
            return left.size != pending.size
        }
    }

    private fun readPending(now: Long): List<PaymentSuggestion> {
        val raw = prefs.getString(KEY_PENDING, null) ?: return emptyList()
        return try {
            val array = JSONArray(raw)
            (0 until array.length()).map { i ->
                val o = array.getJSONObject(i)
                PaymentSuggestion(
                    id = o.getString("id"),
                    amountMinor = o.getLong("amount"),
                    currency = o.getString("currency"),
                    payee = if (o.isNull("payee")) null else o.getString("payee"),
                    receivedAt = o.getLong("receivedAt"),
                )
            }.filter { now - it.receivedAt in 0..KEEP_PENDING_MS }
        } catch (_: org.json.JSONException) {
            emptyList()
        }
    }

    private fun readSeen(): MutableMap<String, Long> {
        val raw = prefs.getString(KEY_SEEN, null) ?: return HashMap()
        return try {
            val o = JSONObject(raw)
            o.keys().asSequence().associateWithTo(HashMap()) { o.getLong(it) }
        } catch (_: org.json.JSONException) {
            HashMap()
        }
    }

    private fun toJson(list: List<PaymentSuggestion>): String = JSONArray().apply {
        list.forEach { s ->
            put(
                JSONObject()
                    .put("id", s.id)
                    .put("amount", s.amountMinor)
                    .put("currency", s.currency)
                    .put("payee", s.payee ?: JSONObject.NULL)
                    .put("receivedAt", s.receivedAt),
            )
        }
    }.toString()

    private fun receiver() = ComponentName(app, PaymentSmsReceiver::class.java)

    private fun setReceiverEnabled(on: Boolean) {
        if (!available()) return
        app.packageManager.setComponentEnabledSetting(
            receiver(),
            if (on) PackageManager.COMPONENT_ENABLED_STATE_ENABLED else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
            PackageManager.DONT_KILL_APP,
        )
    }

    companion object {
        private const val FILE = "splitify_payment_sms"
        private const val KEY_ENABLED = "enabled"
        private const val KEY_ASKED = "permission_asked"
        private const val KEY_PENDING = "pending"
        private const val KEY_SEEN = "seen"
        private const val MAX_PENDING = 50

        /** A suggestion nobody acted on for 30 days is dropped. */
        const val KEEP_PENDING_MS = 30L * 24 * 60 * 60 * 1000
        private val LOCK = Any()
    }
}
