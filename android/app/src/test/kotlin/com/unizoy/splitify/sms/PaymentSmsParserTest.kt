package com.unizoy.splitify.sms

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Synthetic SMS only: bank templates (planning/research/09-payment-capture.md §3.1) with made-up names, accounts,
 * amounts and reference numbers.
 */
class PaymentSmsParserTest {
    private fun payment(sender: String, body: String, anySender: Boolean = false): ParsedPayment {
        val result = PaymentSmsParser.parse(sender, body, anySender)
        assertTrue("expected a payment, got $result for: $body", result is ParseResult.Payment)
        return (result as ParseResult.Payment).payment
    }

    private fun skipped(sender: String, body: String): SkipReason {
        val result = PaymentSmsParser.parse(sender, body)
        assertTrue("expected a skip, got $result for: $body", result is ParseResult.Skipped)
        return (result as ParseResult.Skipped).reason
    }

    private fun check(sender: String, body: String, amount: Long, payee: String?) {
        val p = payment(sender, body)
        assertEquals(body, amount, p.amountMinor)
        assertEquals(body, payee, p.payee)
        assertEquals("INR", p.currency)
    }

    @Test
    fun readsDebitsFromTheCommonBanks() {
        check(
            "VM-HDFCBK",
            "Sent Rs.250.50 From HDFC Bank A/C *1234 To TEST SHOP On 05/12/26 Ref 612345678922 Not You? " +
                "Call 18002586161/SMS BLOCK UPI to 7308080808",
            25050,
            "Test Shop",
        )
        check(
            "AD-HDFCBK-S",
            "Sent Rs.500.00\nFrom HDFC Bank A/C *1234\nTo RAHUL SHARMA\nOn 01/01/26\nRef 123456789012\nNot You?\n" +
                "Call 18002586161/SMS BLOCK UPI to 7308080808",
            50000,
            "Rahul Sharma",
        )
        check(
            "JD-SBIUPI-S",
            "Dear UPI user A/C X1234 debited by 250.0 on date 12Sep26 trf to Ramesh Kumar Refno 612345678901 " +
                "If not u? call-1800111109 -SBI",
            25000,
            "Ramesh Kumar",
        )
        check(
            "VK-SBIINB",
            "Dear SBI UPI User, Rs.49.50 debited from A/c X4321 and paid to chai@oksbi. UPI Ref No 100200300400.",
            4950,
            "chai@oksbi",
        )
        check(
            "AX-ICICIT",
            "ICICI Bank Acct XX051 debited for Rs 180.00 on 10-Nov-25; DINDUGAL ORIGIN credited. UPI:568069174081. " +
                "Call 18002662 for dispute.",
            18000,
            "Dindugal Origin",
        )
        check(
            "BP-AXISBK",
            "INR 500.00 debited A/c no. XX1234 21-11-26, 10:12:45 UPI/P2A/612345678901/RAHUL SHARMA Not you? " +
                "SMS BLOCKUPI Cust ID to 919951860002 Axis Bank",
            50000,
            "Rahul Sharma",
        )
        check(
            "BP-AXISBK",
            "INR 500.00 debited from A/c no. XX312225 on MERCHANT ABC 02-12-2025 20:38:23 IST. " +
                "Avl bal: INR 10000.00. Not you? Call 18004195577",
            50000,
            null,
        )
        check(
            "VM-KOTAKB",
            "Sent Rs.100.00 from Kotak Bank AC X5678 to phonepeqr123@ybl on 15-10-25.UPI Ref 9876543210. " +
                "Not you, https://kotak.com/KBANKT/Fraud",
            10000,
            "phonepeqr123@ybl",
        )
        check(
            "VM-KOTAKB",
            "Sent Rs.205.00 from XXXXXX1234 to ANNAPOORNESWARI K M on 26/05/2026. UPI ref no. 651229267141. -Kotak",
            20500,
            "Annapoorneswari K M",
        )
        check(
            "VM-PNBSMS",
            "A/c X0000 debited INR 125.00 Dt 01-01-26 12:00:00 to Swiggy thru UPI:000000000001..Bal INR 9000.00-PNB",
            12500,
            "Swiggy",
        )
        check(
            "VM-CANBNK",
            "Dear Customer, Acct XX123 Dr. INR 250.50 on 18/10/2026 to testshop@ybl; UPI: 600000000005; " +
                "Bal INR 3,749.50. -CanaraBank",
            25050,
            "testshop@ybl",
        )
        check(
            "VM-BOBTXN",
            "Rs.500.00 Dr. from A/C XXXXXX1234 and Cr. to rahul@okicici. Ref:612345678901. AvlBal:Rs10000.00 " +
                "-Bank of Baroda",
            50000,
            "rahul@okicici",
        )
        check(
            "VM-HDFCBK",
            "Spent Rs.572.25 On HDFC Bank Card 0000 At ..GAME ON On 2026-11-22:08:26:20.Not You? " +
                "To Block+Reissue Call 18002586161",
            57225,
            "Game On",
        )
        check(
            "VM-TESTBK",
            "Paid ₹1,23,456.78 to Test Shop from A/c XX1234. UPI Ref 612345678999",
            12345678,
            "Test Shop",
        )
        check(
            "VM-TESTBK",
            "Your a/c no. XXXXXXXX1234 is debited for Rs.250.50 on 05-12-2026 and credited to a/c no. XXXXXXXX5678 " +
                "(UPI Ref no 612345678922)",
            25050,
            null,
        )
    }

    @Test
    fun skipsWhatIsNotAPaymentMadeNow() {
        assertEquals(
            SkipReason.OTP,
            skipped("VM-HDFCBK", "123456 is your OTP for a Dr. INR 500.00 transaction at AMAZON. Do not share it."),
        )
        assertEquals(
            SkipReason.CREDIT,
            skipped(
                "VM-HDFCBK",
                "Your A/c XX1234 is credited with INR 1,000.00 on 05-12-26 from RAHUL. UPI Ref 612345678901",
            ),
        )
        assertEquals(
            SkipReason.CREDIT,
            skipped(
                "VM-HDFCBK",
                "Money Received - INR 500.00 in your HDFC Bank A/c xx1234 on 05-12-26 by VPA rahul@okicici " +
                    "(UPI Ref No 612345678901)",
            ),
        )
        assertEquals(SkipReason.CREDIT, skipped("VM-PAYTMB", "Rahul has paid you Rs 100.00 on Paytm. UPI Ref 612345678901"))
        assertEquals(
            SkipReason.REFUND_OR_REVERSAL,
            skipped("VM-HDFCBK", "Refund of Rs 250.50 for your order has been credited to your A/c XX1234"),
        )
        assertEquals(
            SkipReason.REFUND_OR_REVERSAL,
            skipped("VM-HDFCBK", "Rs 250.50 debited from A/c XX1234 on 05-12-26 has been reversed. Ref 612345678901"),
        )
        assertEquals(
            SkipReason.FAILED,
            skipped("VM-HDFCBK", "Transaction of Rs 250.50 to Test Shop is declined due to incorrect UPI PIN."),
        )
        assertEquals(
            SkipReason.FAILED,
            skipped("VM-HDFCBK", "Failed! Rs 250.50 could not be sent to Test Shop. Ref 612345678901"),
        )
        assertEquals(
            SkipReason.NOT_DONE_YET,
            skipped("VM-HDFCBK", "ACME Stores has requested Rs. 250.00 from you through UPI. Pay via your UPI app."),
        )
        assertEquals(
            SkipReason.NOT_DONE_YET,
            skipped("VM-HDFCBK", "Rs 649.00 will be deducted on 10-12-26 from A/c XX1234 for your Netflix mandate."),
        )
        assertEquals(
            SkipReason.NOT_DONE_YET,
            skipped("VM-HDFCBK", "Your credit card bill of Rs 5,000.00 is due by 10-12-26. Paid already? Ignore."),
        )
        assertEquals(
            SkipReason.CASH_WITHDRAWAL,
            skipped("VM-HDFCBK", "Rs 2000.00 withdrawn at ATM from A/c XX1234 on 05-12-26. Avl bal Rs 5000.00"),
        )
        assertEquals(
            SkipReason.AMBIGUOUS_AMOUNT,
            skipped("VM-HDFCBK", "Rs 250.50 debited from A/c XX1234 and Rs 100.00 debited from A/c XX5678 today."),
        )
        assertEquals(SkipReason.NO_AMOUNT, skipped("VM-HDFCBK", "Your A/c XX1234 has been debited. Call us for details."))
        assertEquals(
            SkipReason.NOT_RUPEES,
            skipped("VM-HDFCBK", "USD 25.00 spent on HDFC Bank Card 0000 at NETFLIX.COM on 2026-12-05."),
        )
        assertEquals(
            SkipReason.NOT_A_DEBIT,
            skipped("VM-HDFCBK", "Get a Rs.500 Amazon voucher with your Lifetime FREE credit card. Apply now!"),
        )
    }

    @Test
    fun onlyBankSenderIdsUnlessATestBuild() {
        val body = "Sent Rs.250.50 From HDFC Bank A/C *1234 To TEST SHOP On 05/12/26 Ref 612345678922"
        assertEquals(SkipReason.NOT_BANK_SENDER, skipped("+919876543210", body))
        assertEquals(SkipReason.NOT_BANK_SENDER, skipped("5551234", body))
        assertEquals(25050, payment("+919876543210", body, anySender = true).amountMinor)
        assertEquals(25050, payment("HDFCBK", body).amountMinor)
    }

    @Test
    fun amountsAreExactMinorUnits() {
        assertEquals(12345678L, PaymentSmsParser.toMinor("1,23,456.78"))
        assertEquals(25050L, PaymentSmsParser.toMinor("250.5"))
        assertEquals(9900L, PaymentSmsParser.toMinor("99.0"))
        assertEquals(50L, PaymentSmsParser.toMinor("0.50"))
        assertNull(PaymentSmsParser.toMinor("1.005"))
        assertNull(PaymentSmsParser.toMinor("0"))
        assertNull(PaymentSmsParser.toMinor("1,2345"))
        assertNull(PaymentSmsParser.toMinor("99999999999999999999"))
    }

    @Test
    fun payeeNamesAreCleanedAndAccountsAreNotPayees() {
        assertEquals("Test Shop", PaymentSmsParser.cleanPayee("TEST SHOP"))
        assertEquals("Test Shop", PaymentSmsParser.cleanPayee("Test Shop"))
        assertEquals("shop@ybl", PaymentSmsParser.cleanPayee("SHOP@YBL"))
        assertNull(PaymentSmsParser.cleanPayee("a/c no"))
        assertNull(PaymentSmsParser.cleanPayee("XX1234"))
        assertNull(PaymentSmsParser.cleanPayee("10:15"))
        assertNull(PaymentSmsParser.cleanPayee("your"))
    }

    @Test
    fun duplicatesAreSuggestedOnce() {
        val seen = HashMap<String, Long>()
        val check = DuplicateCheck(seen)
        val now = 1_000_000_000L
        val sms = "Sent Rs.250.50 From HDFC Bank A/C *1234 To TEST SHOP On 05/12/26 Ref 612345678922"
        val first = payment("VM-HDFCBK", sms)
        assertFalse(check.isDuplicate(first, now))
        check.remember(first, now)

        // The same SMS again, and another SMS with the same bank reference.
        assertTrue(check.isDuplicate(payment("VM-HDFCBK", sms), now + 1_000))
        val sameRef = payment("JD-HDFCBK", "Rs 250.50 debited from A/c XX1234 to Test Shop. UPI Ref 612345678922")
        assertTrue(check.isDuplicate(sameRef, now + 60_000))

        // A new payment of the same amount with its own reference is not a duplicate.
        val other = payment("VM-HDFCBK", sms.replace("612345678922", "612345678923"))
        assertFalse(check.isDuplicate(other, now + 60_000))

        // Without a reference: same amount, account and payee within 10 minutes is the same payment.
        val noRef = "Rs 80.00 debited from A/c XX1234 to Juice Corner on 05-12-26."
        val a = payment("VM-HDFCBK", noRef)
        assertFalse(check.isDuplicate(a, now))
        check.remember(a, now)
        val b = payment("VM-HDFCBK", noRef.replace("05-12-26.", "05-12-26. Thank you."))
        assertNotNull(b)
        assertTrue(check.isDuplicate(b, now + DuplicateCheck.SAME_PAYMENT_MS - 1))
        assertFalse(check.isDuplicate(b, now + DuplicateCheck.SAME_PAYMENT_MS + 1))

        // Old hashes are forgotten.
        assertFalse(check.isDuplicate(payment("VM-HDFCBK", sms), now + DuplicateCheck.KEEP_MS + 1))
    }

    @Test
    fun rupeesUseIndianGrouping() {
        assertEquals("₹250.50", RupeeFormat.format(25050))
        assertEquals("₹1,000", RupeeFormat.format(100000))
        assertEquals("₹1,23,456.78", RupeeFormat.format(12345678))
        assertEquals("₹12,34,567", RupeeFormat.format(123456700))
        assertEquals("₹0.05", RupeeFormat.format(5))
    }
}
