package com.unizoy.splitify.paymentsms

import java.security.MessageDigest
import java.util.Locale

/**
 * One payment found in an SMS, as kept on this phone (never uploaded). Holds no SMS text: only what the
 * suggestion shows (amount, payee, time, sender label) and two SHA-256 hashes used to spot the same payment
 * again ([bodyHash] of the normalised message, [refHash] of the bank reference).
 */
data class PaymentSuggestion(
    val id: String,
    val amountMinor: Long,
    val currency: String,
    val payee: String?,
    /** When the SMS was sent (the SMS centre's time), epoch ms. */
    val occurredAt: Long,
    /** When this phone received it, epoch ms. */
    val receivedAt: Long,
    /** "HDFCBK" for a bank header; null for a phone number (test builds only). */
    val source: String?,
    val status: String,
    val expenseId: String?,
    val bodyHash: String,
    val refHash: String?,
) {
    val isPending: Boolean get() = status == STATUS_PENDING

    companion object {
        const val STATUS_PENDING = "pending"
        const val STATUS_ADDED = "added"
        const val STATUS_DISMISSED = "dismissed"
    }
}

/** Duplicate and retention rules, kept free of Android classes so JVM unit tests cover them. */
object PaymentSuggestionRules {
    /** How close in time two reference-less messages for the same amount must be to count as one payment. */
    const val SAME_PAYMENT_WINDOW_MS = 10 * 60 * 1000L

    /** Suggestions (and the hashes of handled ones) are forgotten after this long. */
    const val KEEP_MS = 30L * 24 * 60 * 60 * 1000

    /** At most this many entries are kept; the oldest go first. */
    const val MAX_ENTRIES = 100

    fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it) }

    /**
     * True when [candidate] is a payment already in [existing] (pending, added or dismissed): the very same
     * message again, the same bank reference, or (when at least one side has no reference) the same amount
     * within [SAME_PAYMENT_WINDOW_MS] with compatible payees. A bank SMS and a UPI app SMS about one payment
     * become one suggestion; two payments with different references never merge.
     */
    fun isDuplicate(candidate: PaymentSuggestion, existing: List<PaymentSuggestion>): Boolean =
        existing.any { e ->
            when {
                e.bodyHash == candidate.bodyHash -> true
                e.refHash != null && candidate.refHash != null -> e.refHash == candidate.refHash
                else -> e.amountMinor == candidate.amountMinor &&
                    e.currency == candidate.currency &&
                    kotlin.math.abs(e.occurredAt - candidate.occurredAt) <= SAME_PAYMENT_WINDOW_MS &&
                    payeesCompatible(e.payee, candidate.payee)
            }
        }

    /** Same payee after normalising, one inside the other, or either unknown. */
    fun payeesCompatible(a: String?, b: String?): Boolean {
        if (a == null || b == null) return true
        val x = a.lowercase(Locale.ROOT).filter { it.isLetterOrDigit() }
        val y = b.lowercase(Locale.ROOT).filter { it.isLetterOrDigit() }
        if (x.isEmpty() || y.isEmpty()) return true
        return x == y || x.contains(y) || y.contains(x)
    }

    /** [entries] without the expired ones, newest first, at most [MAX_ENTRIES]. */
    fun prune(entries: List<PaymentSuggestion>, now: Long): List<PaymentSuggestion> =
        entries.filter { now - it.receivedAt <= KEEP_MS }
            .sortedByDescending { it.receivedAt }
            .take(MAX_ENTRIES)
}
