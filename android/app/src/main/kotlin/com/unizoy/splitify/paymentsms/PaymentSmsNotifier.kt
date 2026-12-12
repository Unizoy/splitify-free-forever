package com.unizoy.splitify.paymentsms

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import com.unizoy.splitify.MainActivity
import com.unizoy.splitify.R

/**
 * The Android notification for a new payment suggestion ("Paid ₹250.50 to Test Shop"). Tapping it opens the
 * prefilled expense (`splitify://expense/new?suggestion=<id>`); nothing is saved from here. The suggestion
 * also stays in Splitify → Notifications, so a missed or swiped-away notification loses nothing.
 *
 * Suggestions share one notification group with Splitify's own summary. Without it Android groups two or more
 * by itself, and tapping that collapsed group only opens the app's start screen; ours opens Notifications.
 */
object PaymentSmsNotifier {
    const val CHANNEL_ID = "payment_suggestions"

    fun show(context: Context, s: PaymentSuggestion) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        // Android 13+: without the notification permission the suggestion still shows in the app.
        if (!manager.areNotificationsEnabled()) return
        ensureChannel(context, manager)
        val amount = formatRupees(s.amountMinor)
        val title = s.payee?.let { context.getString(R.string.payment_sms_title_payee, amount, it) }
            ?: context.getString(R.string.payment_sms_title, amount)
        val open = Intent(Intent.ACTION_VIEW, Uri.parse("splitify://expense/new?suggestion=${s.id}"))
            .setClass(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val pending = PendingIntent.getActivity(
            context,
            notificationId(s.id),
            open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val body = context.getString(R.string.payment_sms_body)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        val notification = builder
            .setSmallIcon(R.drawable.ic_stat_splitify)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(pending)
            .setAutoCancel(true)
            .setGroup(GROUP)
            .setCategory(Notification.CATEGORY_RECOMMENDATION)
            .setWhen(s.occurredAt)
            .setShowWhen(true)
            // No amount or payee on the lock screen.
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .build()
        try {
            manager.notify(TAG, notificationId(s.id), notification)
            // The child just posted may not be listed as active yet: count it in.
            showSummary(context, manager, activeChildren(manager, except = s.id) + 1)
        } catch (_: SecurityException) {
            // The notification permission went away between the check and here.
        }
    }

    fun cancel(context: Context, id: String) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        manager.cancel(TAG, notificationId(id))
        syncSummary(context, manager, except = id)
    }

    fun cancelAll(context: Context, ids: List<String>) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        ids.forEach { manager.cancel(TAG, notificationId(it)) }
        manager.cancel(TAG, SUMMARY_ID)
    }

    /** Brings the summary in line with the suggestions still in the shade (some may have been tapped or swiped). */
    fun syncSummary(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        syncSummary(context, manager, except = null)
    }

    private fun syncSummary(context: Context, manager: NotificationManager, except: String?) {
        val left = activeChildren(manager, except)
        if (left == 0) {
            manager.cancel(TAG, SUMMARY_ID)
        } else if (isActive(manager, SUMMARY_ID)) {
            try {
                showSummary(context, manager, left)
            } catch (_: SecurityException) {
                // Notifications were turned off meanwhile.
            }
        }
    }

    private fun showSummary(context: Context, manager: NotificationManager, count: Int) {
        val open = Intent(Intent.ACTION_VIEW, Uri.parse("splitify://notifications"))
            .setClass(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val pending = PendingIntent.getActivity(
            context,
            SUMMARY_ID,
            open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        val summary = builder
            .setSmallIcon(R.drawable.ic_stat_splitify)
            .setContentTitle(context.getString(R.string.payment_sms_channel_name))
            .setContentText(context.resources.getQuantityString(R.plurals.payment_sms_summary, count, count))
            .setContentIntent(pending)
            .setAutoCancel(true)
            .setGroup(GROUP)
            .setGroupSummary(true)
            .setCategory(Notification.CATEGORY_RECOMMENDATION)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            // The child already alerted; the summary stays quiet.
            summary.setGroupAlertBehavior(Notification.GROUP_ALERT_CHILDREN)
        }
        manager.notify(TAG, SUMMARY_ID, summary.build())
    }

    private fun activeChildren(manager: NotificationManager, except: String?): Int {
        val skip = except?.let { notificationId(it) }
        return manager.activeNotifications.count {
            it.tag == TAG && it.id != SUMMARY_ID && it.id != skip
        }
    }

    private fun isActive(manager: NotificationManager, id: Int): Boolean =
        manager.activeNotifications.any { it.tag == TAG && it.id == id }

    private fun ensureChannel(context: Context, manager: NotificationManager) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            context.getString(R.string.payment_sms_channel_name),
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            description = context.getString(R.string.payment_sms_channel_description)
            lockscreenVisibility = Notification.VISIBILITY_PRIVATE
        }
        manager.createNotificationChannel(channel)
    }

    private const val TAG = "payment_sms"
    private const val GROUP = "com.unizoy.splitify.PAYMENT_SUGGESTIONS"

    /** Fixed id of the group summary; a suggestion id hashing to it would only share its slot. */
    private const val SUMMARY_ID = 0x53534D53

    private fun notificationId(id: String): Int = id.hashCode()

    /** ₹ with Indian grouping, whole rupees without ".00" (like the app's lists): ₹1,23,456.50, ₹250. */
    fun formatRupees(minor: Long): String {
        val rupees = (minor / 100).toString()
        val paise = (minor % 100).toInt()
        val grouped = if (rupees.length <= 3) {
            rupees
        } else {
            val head = rupees.dropLast(3)
            val parts = mutableListOf<String>()
            var end = head.length
            while (end > 0) {
                val start = maxOf(0, end - 2)
                parts.add(0, head.substring(start, end))
                end = start
            }
            parts.joinToString(",") + "," + rupees.takeLast(3)
        }
        return if (paise == 0) "₹$grouped" else "₹$grouped." + paise.toString().padStart(2, '0')
    }
}
