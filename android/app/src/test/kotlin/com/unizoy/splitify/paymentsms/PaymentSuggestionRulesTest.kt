package com.unizoy.splitify.paymentsms

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PaymentSuggestionRulesTest {
    private val t0 = 1_765_500_000_000L

    private fun s(
        id: String,
        amount: Long = 25050,
        payee: String? = "Test Shop",
        at: Long = t0,
        body: String = "body-$id",
        ref: String? = null,
        status: String = PaymentSuggestion.STATUS_PENDING,
    ) = PaymentSuggestion(
        id = id,
        amountMinor = amount,
        currency = "INR",
        payee = payee,
        occurredAt = at,
        receivedAt = at,
        source = "HDFCBK",
        status = status,
        expenseId = null,
        bodyHash = body,
        refHash = ref,
    )

    @Test
    fun sameMessageTwiceIsADuplicate() {
        assertTrue(PaymentSuggestionRules.isDuplicate(s("b", body = "same"), listOf(s("a", body = "same"))))
    }

    @Test
    fun sameReferenceIsADuplicateEvenWhenDismissedOrAdded() {
        val handled = s("a", ref = "r1", status = PaymentSuggestion.STATUS_DISMISSED)
        assertTrue(PaymentSuggestionRules.isDuplicate(s("b", ref = "r1", payee = "TESTSHOP@okaxis"), listOf(handled)))
    }

    @Test
    fun differentReferencesAreTwoPayments() {
        assertFalse(PaymentSuggestionRules.isDuplicate(s("b", ref = "r2"), listOf(s("a", ref = "r1"))))
    }

    @Test
    fun bankAndAppMessageWithoutReferenceMerge() {
        val bank = s("a", ref = "r1", payee = "TEST SHOP")
        val app = s("b", ref = null, payee = "Test Shop", at = t0 + 60_000)
        assertTrue(PaymentSuggestionRules.isDuplicate(app, listOf(bank)))
    }

    @Test
    fun sameAmountLaterOrOtherPayeeIsNew() {
        val first = s("a", ref = null)
        assertFalse(PaymentSuggestionRules.isDuplicate(s("b", at = t0 + 11 * 60_000), listOf(first)))
        assertFalse(PaymentSuggestionRules.isDuplicate(s("c", payee = "Chai Point"), listOf(first)))
        assertFalse(PaymentSuggestionRules.isDuplicate(s("d", amount = 25000), listOf(first)))
    }

    @Test
    fun pruneDropsOldEntriesAndKeepsNewestFirst() {
        val old = s("old", at = t0 - PaymentSuggestionRules.KEEP_MS - 1)
        val a = s("a", at = t0 - 1000)
        val b = s("b", at = t0)
        assertEquals(listOf("b", "a"), PaymentSuggestionRules.prune(listOf(old, a, b), t0).map { it.id })
    }
}
