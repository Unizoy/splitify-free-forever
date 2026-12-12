package com.unizoy.splitify.paymentsms

import java.util.Locale

/**
 * What a bank or UPI debit SMS says about one payment: the amount in paise, the payee when it can be read
 * reliably, and the bank's reference number (only used to spot the same payment twice). The SMS text itself is
 * never part of it.
 */
data class ParsedDebit(val amountMinor: Long, val payee: String?, val ref: String?)

/**
 * Reads Indian bank / UPI debit SMS ("Sent Rs.250.50 From HDFC Bank A/C *1234 To Test Shop On 12/12/26 Ref …").
 *
 * Returns null, so nothing is suggested, for anything that is not clearly one completed rupee debit: credits and
 * money received, refunds and reversals, failed / declined / pending payments, OTP and verification messages,
 * future debits (mandates, "will be debited", bills due), collect requests, ATM cash withdrawals, other
 * currencies, and messages with more than one possible amount (a balance is not counted as one). It errs on the
 * side of suggesting nothing.
 *
 * Pure Kotlin (no Android classes), so it runs in JVM unit tests (`gradlew :app:testDebugUnitTest`).
 */
object PaymentSmsParser {
    /** ₹1 crore: anything bigger is not a payment an SMS suggestion should offer. */
    const val MAX_MINOR = 1_000_000_000L

    private val IC = setOf(RegexOption.IGNORE_CASE)

    /** OTP and verification messages ("123456 is your OTP for txn of Rs 250 at …"). */
    private val OTP = listOf(
        Regex(
            """\b(?:otp|one[\s-]?time[\s-]?(?:password|pin|code)|verification code|security code|""" +
                """auth(?:entication|ori[sz]ation)? code|passcode)\b\s*(?:is\s*|:\s*|-\s*|=\s*)?\d{4,8}\b""",
            IC,
        ),
        Regex(
            """\b\d{4,8}\b\s*(?:is|as)\s+(?:your|the)\s+(?:otp|one[\s-]?time[\s-]?(?:password|pin|code)|""" +
                """verification code|security code|passcode)\b""",
            IC,
        ),
        Regex(
            """\b(?:otp|one[\s-]?time[\s-]?(?:password|pin|code))\s+(?:for|to)\s+""" +
                """(?:txn|transaction|authori[sz]|complete|verify|confirm|pay|purchase|login|register)""",
            IC,
        ),
        Regex("""\buse\s+(?:otp\s+)?\d{4,8}\s+(?:as|to|for)\b""", IC),
    )

    /** Not a completed debit of the person's money. */
    private val REJECT = Regex(
        """\b(?:fail(?:ed|ure)?|unsuccessful|not successful|declined|rejected|insufficient|could not|couldn't|""" +
            """cannot be|reversed|reversal|refund(?:ed|s)?|cash ?back|chargeback|pending|on hold|will be|""" +
            """scheduled|is due|due on|due date|due by|has requested|is requesting|requested (?:rs|inr|money|payment)|""" +
            """(?:collect|payment|money) request|mandate (?:created|registered|set ?up|approved)|""" +
            """registered successfully|withdrawn|cash withdrawal|atm (?:withdrawal|txn|transaction|cash)|""" +
            """at (?:an? |the )?atm)\b""",
        IC,
    )

    /** The person's money went out. */
    private val DEBIT = Regex(
        """\b(?:debited|debit(?:ed)? (?:of|for|by|with)|spent|sent|paid|deducted|transferred|""" +
            """purchase(?:d)? (?:of|for|at)|charged|""" +
            """(?:payment|txn|transaction) of (?:rs\.?|inr|₹)\s*[0-9][^.;]*?(?:successful|done|made|completed))""",
        IC,
    )

    /** The person's money came in (checked against [DEBIT]: whichever comes first wins). */
    private val CREDIT = Regex(
        """\b(?:credited to (?:your|ur)|credited in(?:to)? (?:your|ur)|is credited|has been credited|""" +
            """received|deposited|sent to you|paid you|added to (?:your|ur)|credited with)\b""",
        IC,
    )

    /** ₹ / Rs / INR amounts: "Rs.250.50", "INR 1,23,456.5", "₹ 250", "Rs 250/-". */
    private val AMOUNT = Regex(
        """(?:₹|\brs\.?|\binr)\s*([0-9]{1,3}(?:,[0-9]{2,3})+(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)(?![0-9])""",
        IC,
    )

    /** SBI writes the amount without a unit: "A/C X1234 debited by 250.50 on date …". */
    private val BARE_DEBIT_AMOUNT = Regex(
        """\bdebited\s+(?:by|for|with)\s+([0-9]{1,3}(?:,[0-9]{2,3})+(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)(?![0-9])""",
        IC,
    )

    /** Words just before an amount that make it a balance or limit, not the payment. */
    private val BALANCE_BEFORE = Regex(
        """(?:\bbal(?:ance)?|\bavl|\bavbl|\bavailable|\blimit|\blmt|\boutstanding|\bo/s|\bdue|\btotal)\b[^0-9]{0,12}$""",
        IC,
    )

    /** Where a payee name can start, most specific first. Group 1 is the candidate. */
    private val PAYEE_ANCHORS = listOf(
        // Axis: "UPI/P2M/434512345678/TEST SHOP"
        Regex("""\bupi/(?:p2[am]|mb|dr)/[0-9]{6,}/([^/]{2,60})""", IC),
        // ICICI: "debited for Rs 250.00 on 12-Dec-26; Test Shop credited."
        Regex(""";\s*([^;.]{2,60}?)\s+credited\b""", IC),
        Regex("""\b(?:trf|transfer(?:red)?|paid|sent|payment|spent)\s+to\s+(?:vpa\s+)?(.{2,80})""", IC),
        Regex("""\bto\s+(?:vpa\s+)?(.{2,80})""", IC),
        Regex("""\bat\s+(.{2,80})""", IC),
        Regex("""\b(?:favou?ring|towards|info:?)\s+(.{2,80})""", IC),
    )

    /** Where a payee candidate ends (the date, the reference, the next sentence, …). */
    private val PAYEE_STOP = Regex(
        """\s+on\s+(?=\d|date\b|(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\b|your\b|card\b|a/?c\b)|""" +
            """\s+(?:ref(?:no|erence)?\b\.?|rrn\b|utr\b|upi\b|imps\b|neft\b|rtgs\b|via\b|from\b|using\b|avl\b|""" +
            """avbl\b|bal(?:ance)?\b|dated\b|not you|if not|txn\b|call\b|thru\b|through\b|has\b|is\b|was\b|""" +
            """credited\b|debited\b)|""" +
            """\s+for\s+(?=rs|inr|₹|\d)|\s+at\s+\d|[;,()!?|]|\.(?=\s|$)|\s+-|-\s+|:\s|\s{2,}""",
        IC,
    )

    /** A candidate that is an account, card, phone or the person themself, not a payee. */
    private val NOT_A_PAYEE = Regex(
        """^(?:your\b|ur\b|you\b|self\b|a/?c\b|acct\b|account\b|card\b|mobile\b|ph\b|beneficiary\b|""" +
            """merchant\b|bank\b|upi\b|the\b|xx|\*|https?:|www\.)|x{2,}[0-9]|\*{1,}[0-9]""",
        IC,
    )

    private val REF = listOf(
        Regex("""\bupi/(?:p2[am]|mb|dr)/([0-9]{6,22})/""", IC),
        Regex(
            """\b(?:upi\s*ref(?:erence)?\.?\s*(?:no\.?|number|id)?|ref(?:erence)?\.?\s*(?:no\.?|number|id)?|""" +
                """refno|rrn|utr(?:\s*no\.?)?|txn\s*(?:id|no\.?)|transaction\s*(?:id|no\.?)|upi)""" +
                """\s*[:.#-]?\s*([0-9]{6,22})\b""",
            IC,
        ),
    )

    private val SPACES = Regex("""[\s   ]+""")

    /** One space between words, no line breaks (multi-line bank SMS read like one sentence). */
    fun normalize(text: String): String = text.replace(SPACES, " ").trim()

    /** The debit [raw] describes, or null when it should not become a suggestion. */
    fun parse(raw: String): ParsedDebit? {
        val text = normalize(raw)
        if (text.length < 12 || text.length > 1600) return null
        if (OTP.any { it.containsMatchIn(text) }) return null
        if (REJECT.containsMatchIn(text)) return null
        val debitAt = DEBIT.find(text)?.range?.first ?: return null
        val creditAt = CREDIT.find(text)?.range?.first
        if (creditAt != null && creditAt <= debitAt) return null
        val amount = amountOf(text) ?: return null
        return ParsedDebit(amount, payeeOf(text), refOf(text))
    }

    /** The one payment amount in [text]; null when there is none or more than one (balances not counted). */
    internal fun amountOf(text: String): Long? {
        val found = LinkedHashSet<Long>()
        for (m in AMOUNT.findAll(text)) {
            val before = text.substring(maxOf(0, m.range.first - 24), m.range.first)
            if (BALANCE_BEFORE.containsMatchIn(before)) continue
            found += toMinor(m.groupValues[1]) ?: return null
        }
        if (found.isEmpty()) {
            for (m in BARE_DEBIT_AMOUNT.findAll(text)) found += toMinor(m.groupValues[1]) ?: return null
        }
        return found.singleOrNull()
    }

    /** "1,23,456.5" → 12345650 paise, by string arithmetic; null when out of range. */
    internal fun toMinor(number: String): Long? {
        val plain = number.replace(",", "")
        val parts = plain.split('.')
        if (parts.size > 2) return null
        val rupees = parts[0].trimStart('0').ifEmpty { "0" }
        if (rupees.length > 9) return null
        val paise = (parts.getOrNull(1) ?: "").padEnd(2, '0')
        if (paise.length != 2) return null
        val minor = rupees.toLong() * 100 + paise.toLong()
        return if (minor in 1..MAX_MINOR) minor else null
    }

    /** The payee when one reads cleanly ("Test Shop", "testshop@okaxis"), else null. */
    internal fun payeeOf(text: String): String? {
        for (anchor in PAYEE_ANCHORS) {
            for (m in anchor.findAll(text)) {
                val candidate = clean(m.groupValues[1]) ?: continue
                return candidate
            }
        }
        return null
    }

    private fun clean(raw: String): String? {
        val stop = PAYEE_STOP.find(raw)
        var s = (if (stop != null) raw.substring(0, stop.range.first) else raw).trim()
        s = s.trimEnd('.', '-', ':', '/', '\'', '"').trim()
        if (s.length < 2 || s.length > 50) return null
        val isVpa = s.matches(Regex("""[A-Za-z0-9._-]{2,}@[A-Za-z][A-Za-z0-9.-]{1,}"""))
        if (!isVpa) {
            if (!s.any { it.isLetter() }) return null
            if (s.first().isDigit()) return null
            if (s.contains('@')) return null
        }
        if (NOT_A_PAYEE.containsMatchIn(s)) return null
        val words = s.lowercase(Locale.ROOT)
        if (words in setOf("you", "your", "self", "me", "beneficiary", "merchant")) return null
        return s
    }

    /** The bank's reference number (UPI ref / RRN / UTR), if the SMS has one. */
    internal fun refOf(text: String): String? {
        for (r in REF) {
            val m = r.find(text) ?: continue
            return m.groupValues[1]
        }
        return null
    }

    /**
     * True for a sender that can be a bank: Indian SMS headers such as "VM-HDFCBK" or "JD-SBIUPI-S" have
     * letters, while a person's phone number has only digits. With [allowPhoneNumbers] (test builds) numbers
     * count too, so synthetic messages from `adb emu sms send` or a second phone work.
     */
    fun isTrustedSender(address: String?, allowPhoneNumbers: Boolean): Boolean {
        val a = address?.trim().orEmpty()
        if (a.isEmpty()) return false
        if (a.any { it.isLetter() }) return true
        return allowPhoneNumbers && a.matches(Regex("""\+?[0-9 ()-]{3,20}"""))
    }

    /** Short label for the sender ("HDFCBK" from "VM-HDFCBK-S"); null for phone numbers. */
    fun senderLabel(address: String?): String? {
        val a = address?.trim().orEmpty()
        if (a.isEmpty() || !a.any { it.isLetter() }) return null
        val parts = a.split('-').filter { it.isNotBlank() }
        val core = when {
            parts.size >= 2 && parts[0].length == 2 -> parts[1]
            else -> parts.firstOrNull() ?: a
        }
        return core.take(20)
    }
}
