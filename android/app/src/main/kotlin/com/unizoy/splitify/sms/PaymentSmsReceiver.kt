package com.unizoy.splitify.sms

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import com.unizoy.splitify.BuildConfig

/**
 * Incoming SMS (RECEIVE_SMS, only after the person opts in; the component is disabled otherwise). Each message is
 * read here, in memory: a bank/UPI debit becomes a [PaymentSuggestion] (amount, payee, time) and a notification;
 * everything else is ignored. The SMS text is never stored, logged or sent anywhere.
 */
class PaymentSmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        val store = PaymentSmsStore(context)
        if (!store.enabled) return
        val messages = try {
            Telephony.Sms.Intents.getMessagesFromIntent(intent)
        } catch (_: RuntimeException) {
            null
        } ?: return
        var added = false
        // A long SMS arrives in parts; parts from one sender belong together.
        messages.filterNotNull().groupBy { it.displayOriginatingAddress ?: it.originatingAddress ?: "" }
            .forEach { (sender, parts) ->
                val body = parts.joinToString("") { it.displayMessageBody ?: it.messageBody ?: "" }
                val result = PaymentSmsParser.parse(sender, body, allowAnySender = BuildConfig.SMS_ANY_SENDER)
                if (result is ParseResult.Payment) {
                    val suggestion = store.add(result.payment, System.currentTimeMillis()) ?: return@forEach
                    PaymentSmsNotifier.show(context, suggestion)
                    added = true
                }
            }
        if (added) PaymentSmsBridge.notifyChanged()
    }
}
