package com.unizoy.splitify.paymentsms

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.provider.Telephony

/**
 * Incoming SMS (`SMS_RECEIVED`, delivered only by the system: the manifest entry requires BROADCAST_SMS).
 * Declared only in builds made with SPLITIFY_PAYMENT_SMS (`src/paymentSms/AndroidManifest.xml`); the default
 * build has no SMS permission and never runs this.
 *
 * Does nothing until the person switches payment suggestions on in Splitify. Each message is read here, in
 * memory, and dropped: a debit becomes a [PaymentSuggestion] (amount, payee, time, sender label, hashes); every
 * other message (credits, OTPs, refunds, failed payments, chats, …) leaves no trace. SMS text is never stored,
 * logged or sent anywhere.
 */
class PaymentSmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        val store = PaymentSuggestionStore(context)
        if (!store.enabled) return
        val messages = try {
            Telephony.Sms.Intents.getMessagesFromIntent(intent)
        } catch (_: Exception) {
            null
        } ?: return
        if (messages.isEmpty()) return
        val allowNumbers = allowsPhoneNumberSenders(context)
        // A long SMS arrives in parts: join the parts of each sender in order.
        val bySender = messages.filterNotNull().groupBy { it.displayOriginatingAddress ?: it.originatingAddress }
        for ((sender, parts) in bySender) {
            if (!PaymentSmsParser.isTrustedSender(sender, allowNumbers)) continue
            val text = PaymentSmsParser.normalize(parts.joinToString("") { it.displayMessageBody ?: it.messageBody ?: "" })
            val debit = PaymentSmsParser.parse(text) ?: continue
            val sentAt = parts.first().timestampMillis.takeIf { it > 0 } ?: System.currentTimeMillis()
            val suggestion = store.add(
                debit = debit,
                bodyHash = PaymentSuggestionRules.sha256("sms:$text"),
                source = PaymentSmsParser.senderLabel(sender),
                occurredAt = sentAt,
            ) ?: continue
            PaymentSmsNotifier.show(context, suggestion)
            PaymentSmsBridge.notifyChanged()
        }
    }

    companion object {
        /** `<meta-data android:name="com.unizoy.splitify.PAYMENT_SMS_TEST_SENDERS">` from the build switch. */
        fun allowsPhoneNumberSenders(context: Context): Boolean = try {
            val info = context.packageManager.getApplicationInfo(context.packageName, PackageManager.GET_META_DATA)
            info.metaData?.getBoolean(TEST_SENDERS_KEY, false) ?: false
        } catch (_: Exception) {
            false
        }

        const val TEST_SENDERS_KEY = "com.unizoy.splitify.PAYMENT_SMS_TEST_SENDERS"
    }
}
