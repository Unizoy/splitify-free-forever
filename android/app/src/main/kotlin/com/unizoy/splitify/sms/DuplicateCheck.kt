package com.unizoy.splitify.sms

/**
 * Remembers recently suggested payments by hash only (never the SMS) so the same payment is suggested once:
 * the same SMS delivered twice, a second SMS with the same bank reference, or, when an SMS has no reference,
 * a second SMS with the same amount, account and payee within [SAME_PAYMENT_MS].
 *
 * Pure (a map of key → when seen) so it can be unit tested; [PaymentSmsStore] persists the map.
 */
class DuplicateCheck(private val seen: MutableMap<String, Long>) {
    fun isDuplicate(payment: ParsedPayment, now: Long): Boolean {
        prune(now)
        if (payment.refKey != null && seen.containsKey(payment.refKey)) return true
        if (seen.containsKey(payment.messageKey)) return true
        if (payment.refKey == null) {
            val last = seen[payment.txnKey]
            if (last != null && now - last in 0 until SAME_PAYMENT_MS) return true
        }
        return false
    }

    fun remember(payment: ParsedPayment, now: Long) {
        payment.refKey?.let { seen[it] = now }
        seen[payment.messageKey] = now
        seen[payment.txnKey] = now
    }

    private fun prune(now: Long) {
        seen.entries.removeAll { now - it.value > KEEP_MS || it.value > now + SAME_PAYMENT_MS }
    }

    companion object {
        /** How long a payment's hashes are kept to catch late duplicates. */
        const val KEEP_MS = 45L * 24 * 60 * 60 * 1000

        /** Two reference-less SMS with the same amount, account and payee this close are one payment. */
        const val SAME_PAYMENT_MS = 10L * 60 * 1000
    }
}
