package com.unizoy.splitify.sms

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.unizoy.splitify.MainActivity
import com.unizoy.splitify.R

/**
 * The Android notification for a new suggestion: "Paid ₹250.50 to Test Shop" / "Add this expense?". Tapping it
 * opens the prefilled expense (`splitify://expense/new?suggestion=<id>`). Without notification permission nothing
 * is shown here, and the suggestion still waits in Splitify → Notifications.
 */
object PaymentSmsNotifier {
    const val CHANNEL = "payment_suggestions"
    private const val TAG = "payment_suggestion"

    fun show(context: Context, suggestion: PaymentSuggestion) {
        val manager = NotificationManagerCompat.from(context)
        if (!manager.areNotificationsEnabled()) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        ensureChannel(context)
        val open = Intent(Intent.ACTION_VIEW, Uri.parse("splitify://expense/new?suggestion=${suggestion.id}"))
            .setClass(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val tap = PendingIntent.getActivity(
            context,
            suggestion.id.hashCode(),
            open,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val amount = RupeeFormat.format(suggestion.amountMinor)
        val title = suggestion.payee?.let { context.getString(R.string.payment_sms_title_to, amount, it) }
            ?: context.getString(R.string.payment_sms_title, amount)
        val notification = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_splitify)
            .setContentTitle(title)
            .setContentText(context.getString(R.string.payment_sms_text))
            .setCategory(NotificationCompat.CATEGORY_RECOMMENDATION)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setContentIntent(tap)
            .setAutoCancel(true)
            .setWhen(suggestion.receivedAt)
            .setShowWhen(true)
            .build()
        try {
            manager.notify(TAG, suggestion.id.hashCode(), notification)
        } catch (_: SecurityException) {
            // Permission withdrawn in between: the suggestion is still in Splitify → Notifications.
        }
    }

    fun cancel(context: Context, id: String) {
        NotificationManagerCompat.from(context).cancel(TAG, id.hashCode())
    }

    private fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(CHANNEL) != null) return
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL,
                context.getString(R.string.payment_sms_channel),
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply { description = context.getString(R.string.payment_sms_channel_description) },
        )
    }
}

/** ₹ with Indian digit grouping, paise only when there are any: 2505050 → "₹25,050.50", 100000 → "₹1,000". */
object RupeeFormat {
    fun format(minor: Long): String {
        val rupees = (minor / 100).toString()
        val paise = minor % 100
        val grouped = if (rupees.length <= 3) {
            rupees
        } else {
            val head = rupees.dropLast(3)
            head.reversed().chunked(2).joinToString(",").reversed() + "," + rupees.takeLast(3)
        }
        return "₹" + grouped + if (paise != 0L) "." + paise.toString().padStart(2, '0') else ""
    }
}
