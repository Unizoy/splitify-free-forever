package com.unizoy.splitify.paymentsms

import android.content.Context
import android.content.SharedPreferences
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/**
 * Payment suggestions on this phone only (app-private SharedPreferences, excluded from backup like the rest of
 * the app's data). Written by [PaymentSmsReceiver] when an SMS arrives (the app may not be running) and read /
 * updated by the app through [PaymentSmsBridge]. Holds no SMS text.
 */
class PaymentSuggestionStore(context: Context) {
    private val prefs: SharedPreferences =
        context.applicationContext.getSharedPreferences(FILE, Context.MODE_PRIVATE)

    /** The person switched payment SMS suggestions on in Splitify (opt-in; off by default). */
    var enabled: Boolean
        get() = prefs.getBoolean(KEY_ENABLED, false)
        set(value) {
            prefs.edit().putBoolean(KEY_ENABLED, value).commit()
        }

    /** Splitify has asked Android for the SMS permission at least once (tells "never asked" from "blocked"). */
    var askedPermission: Boolean
        get() = prefs.getBoolean(KEY_ASKED, false)
        set(value) {
            prefs.edit().putBoolean(KEY_ASKED, value).commit()
        }

    /** Every kept entry (pending, added, dismissed), newest first. */
    fun all(now: Long = System.currentTimeMillis()): List<PaymentSuggestion> = synchronized(LOCK) {
        PaymentSuggestionRules.prune(read(), now)
    }

    /**
     * Adds the payment [debit] from an SMS whose normalised text hashes to [bodyHash]; returns the new suggestion,
     * or null when it is a duplicate of one already kept.
     */
    fun add(
        debit: ParsedDebit,
        bodyHash: String,
        source: String?,
        occurredAt: Long,
        now: Long = System.currentTimeMillis(),
    ): PaymentSuggestion? = synchronized(LOCK) {
        val kept = PaymentSuggestionRules.prune(read(), now)
        val candidate = PaymentSuggestion(
            id = UUID.randomUUID().toString(),
            amountMinor = debit.amountMinor,
            currency = "INR",
            payee = debit.payee,
            occurredAt = occurredAt,
            receivedAt = now,
            source = source,
            status = PaymentSuggestion.STATUS_PENDING,
            expenseId = null,
            bodyHash = bodyHash,
            refHash = debit.ref?.let { PaymentSuggestionRules.sha256("ref:$it") },
        )
        if (PaymentSuggestionRules.isDuplicate(candidate, kept)) {
            write(kept)
            return null
        }
        write(PaymentSuggestionRules.prune(listOf(candidate) + kept, now))
        candidate
    }

    /** Marks [id] as added to the expense [expenseId]; false when it is not pending any more. */
    fun markAdded(id: String, expenseId: String): Boolean =
        update(id) { it.copy(status = PaymentSuggestion.STATUS_ADDED, expenseId = expenseId) }

    /** Hides [id] for good (its hashes stay, so the same SMS is not suggested again). */
    fun dismiss(id: String): Boolean = update(id) { it.copy(status = PaymentSuggestion.STATUS_DISMISSED) }

    /** Sign-out: forgets every suggestion and the opt-in. */
    fun clear() = synchronized(LOCK) {
        prefs.edit().clear().commit()
    }

    private fun update(id: String, change: (PaymentSuggestion) -> PaymentSuggestion): Boolean =
        synchronized(LOCK) {
            val items = read()
            val target = items.firstOrNull { it.id == id && it.isPending } ?: return false
            write(items.map { if (it.id == target.id) change(it) else it })
            true
        }

    private fun read(): List<PaymentSuggestion> {
        val raw = prefs.getString(KEY_ITEMS, null) ?: return emptyList()
        return try {
            val array = JSONArray(raw)
            (0 until array.length()).mapNotNull { i -> fromJson(array.optJSONObject(i)) }
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun write(items: List<PaymentSuggestion>) {
        val array = JSONArray()
        items.forEach { array.put(toJson(it)) }
        prefs.edit().putString(KEY_ITEMS, array.toString()).commit()
    }

    companion object {
        private const val FILE = "splitify_payment_sms"
        private const val KEY_ENABLED = "enabled"
        private const val KEY_ASKED = "asked_permission"
        private const val KEY_ITEMS = "suggestions"
        private val LOCK = Any()

        fun toJson(s: PaymentSuggestion): JSONObject = JSONObject().apply {
            put("id", s.id)
            put("amountMinor", s.amountMinor)
            put("currency", s.currency)
            put("payee", s.payee ?: JSONObject.NULL)
            put("occurredAt", s.occurredAt)
            put("receivedAt", s.receivedAt)
            put("source", s.source ?: JSONObject.NULL)
            put("status", s.status)
            put("expenseId", s.expenseId ?: JSONObject.NULL)
            put("bodyHash", s.bodyHash)
            put("refHash", s.refHash ?: JSONObject.NULL)
        }

        private fun fromJson(o: JSONObject?): PaymentSuggestion? {
            if (o == null) return null
            val id = o.optString("id").takeIf { it.isNotEmpty() } ?: return null
            fun str(key: String): String? = if (o.isNull(key)) null else o.optString(key).takeIf { it.isNotEmpty() }
            return PaymentSuggestion(
                id = id,
                amountMinor = o.optLong("amountMinor"),
                currency = o.optString("currency", "INR"),
                payee = str("payee"),
                occurredAt = o.optLong("occurredAt"),
                receivedAt = o.optLong("receivedAt"),
                source = str("source"),
                status = o.optString("status", PaymentSuggestion.STATUS_PENDING),
                expenseId = str("expenseId"),
                bodyHash = o.optString("bodyHash"),
                refHash = str("refHash"),
            )
        }
    }
}
