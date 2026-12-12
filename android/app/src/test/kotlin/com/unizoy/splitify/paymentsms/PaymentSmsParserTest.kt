package com.unizoy.splitify.paymentsms

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Synthetic messages only (shapes of common Indian bank / UPI SMS, made-up names, numbers and references). */
class PaymentSmsParserTest {
    private fun parse(text: String) = PaymentSmsParser.parse(text)

    private fun assertDebit(text: String, minor: Long, payee: String?, ref: String? = null) {
        val d = parse(text)
        requireNotNull(d) { "expected a debit: $text" }
        assertEquals("amount of: $text", minor, d.amountMinor)
        assertEquals("payee of: $text", payee, d.payee)
        if (ref != null) assertEquals("ref of: $text", ref, d.ref)
    }

    private fun assertIgnored(text: String) = assertNull("expected nothing for: $text", parse(text))

    // --- debits that become suggestions ---

    @Test
    fun upiSentMultiLine() = assertDebit(
        "Sent Rs.250.50\nFrom HDFC Bank A/C *1234\nTo Test Shop\nOn 12/12/26\nRef 434512345678\nNot You?\n" +
            "Call 18002586161/SMS BLOCK UPI to 7308080808",
        25050, "Test Shop", "434512345678",
    )

    @Test
    fun sbiStyleWithoutCurrencyUnit() = assertDebit(
        "Dear UPI user A/C X1234 debited by 250.50 on date 12Dec26 trf to Test Shop Refno 434512345678. " +
            "If not u? call 1800111109. -SBI",
        25050, "Test Shop", "434512345678",
    )

    @Test
    fun iciciStyleBeneficiaryCredited() = assertDebit(
        "ICICI Bank Acct XX123 debited for Rs 250.50 on 12-Dec-26; Test Shop credited. UPI:434512345678. " +
            "Call 18002662 for dispute. SMS BLOCK 123 to 9215676766.",
        25050, "Test Shop", "434512345678",
    )

    @Test
    fun axisStyleUpiPath() = assertDebit(
        "INR 250.50 debited\nA/c no. XX1234\n12-12-26, 14:30:00\nUPI/P2M/434512345678/TEST SHOP\n" +
            "Not you? SMS BLOCKUPI Cust ID to 919951860002\nAxis Bank",
        25050, "TEST SHOP", "434512345678",
    )

    @Test
    fun vpaPayee() = assertDebit(
        "Sent Rs.99 from Kotak Bank AC X1234 to testshop@okaxis on 12-12-26.UPI Ref 434512345678. " +
            "Not you, https://example.com/fraud",
        9900, "testshop@okaxis", "434512345678",
    )

    @Test
    fun cardSpendIgnoresBalance() = assertDebit(
        "Rs.1,250.00 spent on HDFC Bank Card x1234 at TEST SHOP on 2026-12-12:14:30:00. " +
            "Avl bal: Rs.10,000.00. Not you? Call 18002586161",
        125000, "TEST SHOP",
    )

    @Test
    fun paidToFromWallet() = assertDebit(
        "Paid Rs.250.50 to Test Shop from Paytm Payments Bank a/c 91XXXX1234. UPI Ref: 434512345678. " +
            "Queries? Call 0120-4456456",
        25050, "Test Shop", "434512345678",
    )

    @Test
    fun rupeeSymbolAndLakhGrouping() = assertDebit(
        "₹1,23,456.5 debited from A/c XX9876 to Asha Traders on 12-12-26. Ref no 123456789012",
        12345650, "Asha Traders",
    )

    @Test
    fun accountToAccountHasNoPayee() = assertDebit(
        "Your a/c no. XXXXXXXX1234 is debited for Rs.250.50 on 12-12-2026 14:30:00 and credited to " +
            "a/c no. XXXXXXXX5678 (UPI Ref no 434512345678)",
        25050, null, "434512345678",
    )

    @Test
    fun sameAmountTwiceIsOneAmount() = assertDebit(
        "Rs 300 debited from your a/c XX1234. Rs 300 paid to Chai Point on 12-12-26.",
        30000, "Chai Point",
    )

    @Test
    fun debitWithOtpWarningIsStillADebit() = assertDebit(
        "Rs.250 debited from a/c XX1234 to Test Shop on 12-12-26. Never share OTP/PIN with anyone. -Bank",
        25000, "Test Shop",
    )

    @Test
    fun rupeesWithSlashDash() = assertDebit(
        "Rs 450/- debited from A/c XX1234 towards Metro Recharge on 12/12/26.",
        45000, "Metro Recharge",
    )

    // --- messages that must not become suggestions ---

    @Test
    fun creditsAreIgnored() {
        assertIgnored("Rs.500.00 credited to your A/c XX1234 on 12-12-26 by UPI from Test Friend (Ref 434512345678). -HDFC")
        assertIgnored("Dear Customer, Acct XX123 is credited with Rs 500.00 on 12-Dec-26 from Test Friend. UPI:434512345678-ICICI Bank.")
        assertIgnored("You have received Rs.500 from Test Friend via UPI. Ref 434512345678")
        assertIgnored("Rs 250 has been sent to you by Test Friend on Splitify Pay")
        assertIgnored("Test Friend paid you Rs 250 via UPI")
    }

    @Test
    fun refundsAndReversalsAreIgnored() {
        assertIgnored("Refund of Rs.250.50 for your txn at Test Shop has been credited to your a/c XX1234")
        assertIgnored("Rs 250.50 debited on 12-12-26 has been reversed to your a/c XX1234. Ref 434512345678")
        assertIgnored("Your payment of Rs 250 to Test Shop is refunded. Ref 434512345678")
        assertIgnored("Paid Rs.250 to Test Shop. You won cashback of Rs 10!")
    }

    @Test
    fun failedPaymentsAreIgnored() {
        assertIgnored("Your UPI txn of Rs.250.50 to Test Shop failed. Amount if debited will be refunded.")
        assertIgnored("Transaction of Rs 250 at Test Shop declined due to insufficient balance.")
        assertIgnored("Payment of Rs.250 to Test Shop is pending. Ref 434512345678")
        assertIgnored("Rs.250 debit to Test Shop was unsuccessful. Ref 434512345678")
    }

    @Test
    fun otpsAreIgnored() {
        assertIgnored("123456 is your OTP for txn of Rs.250.50 at Test Shop. Valid for 10 mins. Do not share. -Bank")
        assertIgnored("OTP for transaction of INR 250.50 at TEST SHOP on card XX1234 is 123456")
        assertIgnored("Your OTP 482913 to pay Rs 250 to Test Shop. Paid only after you enter it.")
        assertIgnored("Use 482913 as one time password to complete your payment of Rs 250 sent to Test Shop")
    }

    @Test
    fun futureAndRequestsAreIgnored() {
        assertIgnored("Your mandate for Rs 499 to Test Stream is successfully created. Rs 499 will be debited on 15-Dec-26")
        assertIgnored("Test Shop has requested Rs 250 from you on UPI. Pay before 13-Dec-26.")
        assertIgnored("Your card bill of Rs 5,000 is due on 20-Dec-26. Pay now.")
        assertIgnored("Rs.2,000 withdrawn at ATM on 12-12-26 from A/c XX1234. Avl bal Rs 8,000")
    }

    @Test
    fun ambiguousAmountsAreIgnored() {
        assertIgnored("Rs 250 debited from a/c XX1234 to Test Shop and Rs 30 paid as fee on 12-12-26")
        assertIgnored("Debit alert: your a/c XX1234 was used on 12-12-26. Avl bal Rs 1,000.")
    }

    @Test
    fun otherCurrenciesAndChatsAreIgnored() {
        assertIgnored("USD 20.00 spent on card XX1234 at TEST STORE on 12-12-26")
        assertIgnored("Hey, I paid for dinner yesterday, send me your share later")
        assertIgnored("Your parcel was sent today and arrives tomorrow")
    }

    @Test
    fun zeroAndHugeAmountsAreIgnored() {
        assertIgnored("Rs 0.00 debited from a/c XX1234 to Test Shop")
        assertIgnored("Rs 10,00,00,000.01 debited from a/c XX1234 to Test Shop")
    }

    // --- pieces ---

    @Test
    fun toMinorUsesStringArithmetic() {
        assertEquals(25050L, PaymentSmsParser.toMinor("250.50"))
        assertEquals(25050L, PaymentSmsParser.toMinor("250.5"))
        assertEquals(12345650L, PaymentSmsParser.toMinor("1,23,456.5"))
        assertEquals(1L, PaymentSmsParser.toMinor("0.01"))
        assertNull(PaymentSmsParser.toMinor("0"))
        assertNull(PaymentSmsParser.toMinor("1234567890123"))
    }

    @Test
    fun trustedSenders() {
        assertTrue(PaymentSmsParser.isTrustedSender("VM-HDFCBK", allowPhoneNumbers = false))
        assertTrue(PaymentSmsParser.isTrustedSender("JD-SBIUPI-S", allowPhoneNumbers = false))
        assertFalse(PaymentSmsParser.isTrustedSender("+919876543210", allowPhoneNumbers = false))
        assertFalse(PaymentSmsParser.isTrustedSender("5551234", allowPhoneNumbers = false))
        assertTrue(PaymentSmsParser.isTrustedSender("5551234", allowPhoneNumbers = true))
        assertFalse(PaymentSmsParser.isTrustedSender("", allowPhoneNumbers = true))
        assertFalse(PaymentSmsParser.isTrustedSender(null, allowPhoneNumbers = true))
    }

    @Test
    fun senderLabels() {
        assertEquals("HDFCBK", PaymentSmsParser.senderLabel("VM-HDFCBK"))
        assertEquals("SBIUPI", PaymentSmsParser.senderLabel("JD-SBIUPI-S"))
        assertEquals("AXISBK", PaymentSmsParser.senderLabel("AXISBK"))
        assertNull(PaymentSmsParser.senderLabel("5551234"))
    }

    @Test
    fun rupeeFormatting() {
        assertEquals("₹250.50", PaymentSmsNotifier.formatRupees(25050))
        assertEquals("₹250", PaymentSmsNotifier.formatRupees(25000))
        assertEquals("₹1,23,456.05", PaymentSmsNotifier.formatRupees(12345605))
        assertEquals("₹0.01", PaymentSmsNotifier.formatRupees(1))
    }
}
