package com.unizoy.splitify.sms

import java.math.BigDecimal
import java.security.MessageDigest
import java.util.Locale

/**
 * One payment read from a bank or UPI debit SMS. Only these fields are kept; the SMS text never is.
 *
 * [refKey], [messageKey] and [txnKey] are SHA-256 hashes used only to drop duplicates (the same SMS delivered
 * twice, or two SMS about the same payment).
 */
data class ParsedPayment(
    val amountMinor: Long,
    val currency: String,
    val payee: String?,
    val refKey: String?,
    val messageKey: String,
    val txnKey: String,
)

enum class SkipReason {
    NOT_BANK_SENDER,
    OTP,
    NOT_A_DEBIT,
    CREDIT,
    REFUND_OR_REVERSAL,
    FAILED,
    NOT_DONE_YET,
    CASH_WITHDRAWAL,
    NOT_RUPEES,
    NO_AMOUNT,
    AMBIGUOUS_AMOUNT,
}

sealed interface ParseResult {
    data class Payment(val payment: ParsedPayment) : ParseResult
    data class Skipped(val reason: SkipReason) : ParseResult
}

/**
 * Reads Indian bank and UPI debit SMS. It is deliberately strict: when anything is unclear the SMS is skipped,
 * because a missed suggestion costs nothing (the person can still add the expense) while a wrong one is noise.
 *
 * Skipped: senders that are not business sender IDs (unless [allowAnySender], test builds only), OTPs, credits,
 * refunds, reversals, cashback, failed or declined payments, requests, mandates and reminders (nothing paid yet),
 * cash withdrawals, other currencies, and messages with no amount or more than one possible amount.
 */
object PaymentSmsParser {
    private val IC = setOf(RegexOption.IGNORE_CASE)

    /** TRAI business sender IDs as Android shows them: "VM-HDFCBK", "JD-SBIUPI-S", "HDFCBK". */
    private val BANK_SENDER = Regex("^(?:[A-Z]{2}-)?(?=[A-Z0-9]*[A-Z])[A-Z0-9]{3,9}(?:-[A-Z])?$")

    private val OTP = Regex(
        "\\b(?:otp|one[\\s-]?time[\\s-]?pass(?:word|code)?|verification code|passcode|security code)\\b", IC,
    )
    private val REFUND = Regex("\\b(?:refund(?:ed)?|reversed|reversal|cash\\s?back|chargeback)\\b", IC)
    private val FAILED = Regex(
        "\\b(?:failed|failure|declined|unsuccessful|not successful|could not|couldn't|not processed|rejected|" +
            "insufficient)\\b",
        IC,
    )
    private val NOT_DONE = Regex(
        "\\b(?:will be (?:debited|deducted|charged)|to be debited|request(?:ed|s)?|collect|is due|due (?:on|by|date)|" +
            "payment due|scheduled|mandate|e-?mandate|auto[\\s-]?pay|auto[\\s-]?debit|standing instruction|" +
            "reminder|statement|bill generated|minimum (?:amount|amt)|min\\.? amt|pending|on hold|blocked amount)\\b",
        IC,
    )
    private val CASH = Regex("\\b(?:atm|cash withdrawal|withdrawn|withdrawal|cash wdl)\\b", IC)
    private val FOREIGN = Regex(
        "(?:\\b(?:usd|eur|gbp|aed|sgd|aud|cad|jpy|chf|thb|myr|sar|qar|nzd|hkd|cny|lkr|npr|bdt)\\s?[0-9]|[$€£][0-9])",
        IC,
    )

    /** "Dr." / "Cr." are PNB, Canara and Bank of Baroda's debit and credit marks. */
    private val DEBIT = Regex("\\b(?:debited|spent|sent|paid|purchase|deducted|dr|debit(?!\\s+card))\\b", IC)
    private val CREDIT = Regex(
        "\\b(?:credited (?:to|in|into) (?:your|ur)|credited with|(?:a/?c|acct|account)\\s*\\S*\\s*(?:is |has been )?credited|" +
            "received|deposited|paid you|sent you|added to (?:your|ur)|cr)\\b",
        IC,
    )

    private val MONEY = Regex("(?:₹|\\brs\\.?|\\binr)\\s*([0-9][0-9,]*(?:\\.[0-9]+)?)", IC)
    private val DEBITED_BY = Regex(
        "\\bdebited\\s+(?:by|for|with)\\s+(?:₹|rs\\.?|inr)?\\s*([0-9][0-9,]*(?:\\.[0-9]+)?)", IC,
    )
    /** Labels of amounts that are not the payment ("Avl Bal", "AvlBal:", "Avl Lmt", "Bal INR …"). */
    private val BALANCE_LABEL = Regex("\\b(?:avl|avbl|avail|bal|limit|lmt|outstanding|o/s|total due)", IC)
    private val GROUPED = Regex("^[0-9]{1,3}(?:,[0-9]{2,3})*$")

    private val REF = Regex(
        "(?:\\bref(?:erence)?\\s*(?:no|num|number)?|\\brefno|\\butr|\\brrn|\\bupi(?:\\s*ref)?(?:\\s*no)?|" +
            "\\btxn\\s*(?:id|no)|\\btransaction\\s*id)[\\s.:#-]*([0-9]{6,})",
        IC,
    )
    private val AXIS_UPI = Regex("\\bUPI/P2[AMP]/([0-9]{6,})/([^/]{2,60}?)(?=/|\\s+not you|\\s+if not|\\s*$)", IC)
    private val ACCOUNT = Regex(
        "(?:\\ba/?c|\\bacct|\\baccount|\\bcard)(?:\\s*(?:no|number))?\\.?\\s*(?:ending\\s*(?:with|in)?\\s*)?[x*]*\\s*([0-9]{3,6})\\b",
        IC,
    )

    private const val PAYEE_CHARS = "[A-Za-z0-9@&'._\\- ]"
    /**
     * Where a payee name ends. "on" only before a date ("At GAME ON On 2026-11-22" keeps "GAME ON"); a dot only
     * before a space or the end, so "test.shop@ybl" stays whole.
     */
    private const val PAYEE_END =
        "(?=\\s+on\\s+(?:[0-9]|date|jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)|\\s+at\\s+[0-9]|" +
            "\\s+(?:ref|refno|upi|via|thru|through|from|with|using|for|avl|not|if|is|has|txn|info|dt)\\b|" +
            "\\s*\\.(?:\\s|$)|\\s*[;,(]|\\s*$)"
    private val PAYEE_ICICI = Regex(";\\s*($PAYEE_CHARS{2,60}?)\\s+credited\\b", IC)
    private val PAYEE_TO = Regex("\\bto\\s+(?:vpa\\s+|m/s\\.?\\s+)?($PAYEE_CHARS{2,60}?)$PAYEE_END", IC)
    private val PAYEE_AT = Regex("\\bat\\s+(?:m/s\\.?\\s+)?($PAYEE_CHARS{2,60}?)$PAYEE_END", IC)
    private val NOT_A_PAYEE = Regex(
        "^(?:no|your|ur|you|self|me|the|a/?c.*|acct.*|account.*|card.*|beneficiary|bank|upi|vpa|x+[0-9]*|[0-9].*)$", IC,
    )
    private val ACCOUNT_LIKE = Regex("\\b(?:a/c|acct|account|card)\\b|[x*]{2,}[0-9]", IC)

    private const val MAX_MINOR = 999_999_999_999L

    fun parse(sender: String, body: String, allowAnySender: Boolean = false): ParseResult {
        val from = sender.trim().uppercase(Locale.ROOT)
        if (!allowAnySender && !BANK_SENDER.matches(from)) return skip(SkipReason.NOT_BANK_SENDER)
        val text = body.replace(Regex("\\s+"), " ").trim()

        if (OTP.containsMatchIn(text)) return skip(SkipReason.OTP)
        if (REFUND.containsMatchIn(text)) return skip(SkipReason.REFUND_OR_REVERSAL)
        if (FAILED.containsMatchIn(text)) return skip(SkipReason.FAILED)
        if (NOT_DONE.containsMatchIn(text)) return skip(SkipReason.NOT_DONE_YET)
        if (CASH.containsMatchIn(text)) return skip(SkipReason.CASH_WITHDRAWAL)

        val debitAt = DEBIT.find(text)?.range?.first
        val creditAt = CREDIT.find(text)?.range?.first
        if (creditAt != null && (debitAt == null || creditAt <= debitAt)) return skip(SkipReason.CREDIT)
        if (debitAt == null) return skip(SkipReason.NOT_A_DEBIT)
        if (FOREIGN.containsMatchIn(text)) return skip(SkipReason.NOT_RUPEES)

        val amounts = amounts(text) ?: return skip(SkipReason.AMBIGUOUS_AMOUNT)
        if (amounts.isEmpty()) return skip(SkipReason.NO_AMOUNT)
        if (amounts.size > 1) return skip(SkipReason.AMBIGUOUS_AMOUNT)
        val amount = amounts.first()

        val axis = AXIS_UPI.find(text)
        val ref = axis?.groupValues?.get(1) ?: REF.find(text)?.groupValues?.get(1)
        val payee = payee(text, axis?.groupValues?.get(2))
        val account = ACCOUNT.find(text)?.groupValues?.get(1)?.takeLast(4).orEmpty()

        return ParseResult.Payment(
            ParsedPayment(
                amountMinor = amount,
                currency = "INR",
                payee = payee,
                refKey = ref?.let { hash("ref:$it") },
                messageKey = hash("msg:" + text.lowercase(Locale.ROOT)),
                txnKey = hash("txn:$amount|$account|${payee?.lowercase(Locale.ROOT).orEmpty()}"),
            ),
        )
    }

    /** Distinct non-balance amounts in minor units; null when an amount is malformed (treated as ambiguous). */
    private fun amounts(text: String): Set<Long>? {
        val found = linkedSetOf<Long>()
        var previousEnd = 0
        for (m in MONEY.findAll(text)) {
            val windowStart = maxOf(previousEnd, m.range.first - 30)
            val label = text.substring(windowStart, m.range.first)
            previousEnd = m.range.last + 1
            if (BALANCE_LABEL.containsMatchIn(label)) continue
            found += toMinor(m.groupValues[1]) ?: return null
        }
        for (m in DEBITED_BY.findAll(text)) {
            found += toMinor(m.groupValues[1]) ?: return null
        }
        return found
    }

    /** "1,250.5" → 125050. Null for more than two decimals, odd digit grouping, zero or too large. */
    internal fun toMinor(raw: String): Long? {
        val number = raw.trimEnd('.')
        val whole = number.substringBefore('.')
        val fraction = if (number.contains('.')) number.substringAfter('.') else ""
        if (fraction.length > 2) return null
        if (whole.contains(',') && !GROUPED.matches(whole)) return null
        val minor = try {
            BigDecimal(whole.replace(",", "") + if (fraction.isEmpty()) "" else ".$fraction")
                .movePointRight(2).longValueExact()
        } catch (e: NumberFormatException) {
            return null
        } catch (e: ArithmeticException) {
            return null
        }
        return if (minor in 1..MAX_MINOR) minor else null
    }

    private fun payee(text: String, axisPayee: String?): String? {
        val candidates = sequence {
            if (axisPayee != null) yield(axisPayee)
            PAYEE_ICICI.find(text)?.let { yield(it.groupValues[1]) }
            for (m in PAYEE_TO.findAll(text)) {
                if (!text.substring(maxOf(0, m.range.first - 9), m.range.first).contains("credited", true)) {
                    yield(m.groupValues[1])
                }
            }
            for (m in PAYEE_AT.findAll(text)) yield(m.groupValues[1])
        }
        return candidates.mapNotNull(::cleanPayee).firstOrNull()
    }

    internal fun cleanPayee(raw: String): String? {
        val name = raw.replace(Regex("\\s+"), " ").trim().trim('.', ',', '-', '\'', ' ')
        if (name.length !in 2..50) return null
        if (!name.any { it.isLetter() }) return null
        if (NOT_A_PAYEE.matches(name) || ACCOUNT_LIKE.containsMatchIn(name)) return null
        if (name.contains('@')) return name.lowercase(Locale.ROOT)
        val letters = name.filter { it.isLetter() }
        if (letters.any { it.isLowerCase() }) return name
        return name.split(' ').joinToString(" ") { word ->
            word.lowercase(Locale.ROOT).replaceFirstChar { it.titlecase(Locale.ROOT) }
        }
    }

    internal fun hash(value: String): String =
        MessageDigest.getInstance("SHA-256").digest(value.toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it) }

    private fun skip(reason: SkipReason) = ParseResult.Skipped(reason)
}
