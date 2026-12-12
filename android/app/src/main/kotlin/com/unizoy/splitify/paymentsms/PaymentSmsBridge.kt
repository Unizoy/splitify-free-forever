package com.unizoy.splitify.paymentsms

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/**
 * `splitify/payment_sms` (lib/features/payment_sms/data/payment_sms_platform.dart): whether this build can
 * read SMS at all, the opt-in switch, the SMS and notification permissions, and the suggestions kept on this
 * phone. When an SMS adds a suggestion while the app runs, Dart gets a `changed` call.
 */
class PaymentSmsBridge(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, CHANNEL)
    private val store = PaymentSuggestionStore(activity)
    private var pendingSms: MethodChannel.Result? = null
    private var pendingNotifications: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler(this)
        current = WeakReference(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> result.success(status())
            "setEnabled" -> {
                val on = call.arguments as? Boolean ?: false
                store.enabled = on && available()
                result.success(status())
            }
            "requestPermission" -> requestSms(result)
            "requestNotifications" -> requestNotifications(result)
            "list" -> {
                // Called on every app resume: a summary whose suggestions were tapped or swiped goes too.
                PaymentSmsNotifier.syncSummary(activity)
                result.success(store.all().map { toMap(it) })
            }
            "markAdded" -> {
                val id = call.argument<String>("id").orEmpty()
                val expenseId = call.argument<String>("expenseId").orEmpty()
                val ok = id.isNotEmpty() && expenseId.isNotEmpty() && store.markAdded(id, expenseId)
                PaymentSmsNotifier.cancel(activity, id)
                result.success(ok)
            }
            "dismiss" -> {
                val id = call.arguments as? String ?: ""
                val ok = id.isNotEmpty() && store.dismiss(id)
                PaymentSmsNotifier.cancel(activity, id)
                result.success(ok)
            }
            "clear" -> {
                PaymentSmsNotifier.cancelAll(activity, store.all().map { it.id })
                store.clear()
                result.success(null)
            }
            "openAppSettings" -> result.success(openAppSettings())
            else -> result.notImplemented()
        }
    }

    /** True when this build declares the SMS receiver (made with SPLITIFY_PAYMENT_SMS). */
    private fun available(): Boolean = try {
        @Suppress("DEPRECATION")
        val info: PackageInfo = activity.packageManager.getPackageInfo(
            activity.packageName,
            PackageManager.GET_PERMISSIONS or PackageManager.GET_RECEIVERS,
        )
        val asks = info.requestedPermissions?.contains(Manifest.permission.RECEIVE_SMS) ?: false
        val receiver = info.receivers?.any { it.name == PaymentSmsReceiver::class.java.name } ?: false
        asks && receiver
    } catch (_: Exception) {
        false
    }

    private fun smsGranted(): Boolean =
        activity.checkSelfPermission(Manifest.permission.RECEIVE_SMS) == PackageManager.PERMISSION_GRANTED

    private fun permissionState(): String = when {
        !available() -> "unavailable"
        smsGranted() -> "granted"
        !store.askedPermission -> "notAsked"
        activity.shouldShowRequestPermissionRationale(Manifest.permission.RECEIVE_SMS) -> "denied"
        else -> "blocked"
    }

    private fun notificationsAllowed(): Boolean =
        activity.getSystemService(NotificationManager::class.java)?.areNotificationsEnabled() ?: false

    private fun status(): Map<String, Any?> = mapOf(
        "available" to available(),
        "enabled" to store.enabled,
        "permission" to permissionState(),
        "notifications" to notificationsAllowed(),
        "testSenders" to PaymentSmsReceiver.allowsPhoneNumberSenders(activity),
        "autostartHint" to needsAutostart(),
    )

    /**
     * Phones whose maker blocks apps from starting in the background unless the user allows it (Xiaomi, Redmi and
     * POCO "Autostart"; Oppo, Realme, OnePlus, Vivo and others "Allow background activity" or "Auto launch").
     * There an SMS that arrives while Splitify is closed is skipped ("Security_WakePath Restrict" on a POCO), so
     * the app says to turn it on. The switch is on the app's App info page on these phones.
     */
    private fun needsAutostart(): Boolean {
        val makers = setOf(
            "xiaomi", "redmi", "poco", "oppo", "realme", "oneplus", "vivo", "iqoo",
            "huawei", "honor", "infinix", "tecno", "itel",
        )
        return listOf(Build.MANUFACTURER, Build.BRAND).any { it?.lowercase()?.trim() in makers }
    }

    private fun requestSms(result: MethodChannel.Result) {
        if (!available()) return result.success("unavailable")
        if (smsGranted()) return result.success("granted")
        if (pendingSms != null) return result.error("busy", "A permission request is already showing", null)
        pendingSms = result
        store.askedPermission = true
        activity.requestPermissions(arrayOf(Manifest.permission.RECEIVE_SMS), REQUEST_SMS)
    }

    private fun requestNotifications(result: MethodChannel.Result) {
        if (notificationsAllowed() || Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            return result.success(notificationsAllowed())
        }
        if (pendingNotifications != null) return result.error("busy", "A permission request is already showing", null)
        pendingNotifications = result
        activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST_NOTIFICATIONS)
    }

    /** From MainActivity.onRequestPermissionsResult; true when the request was this bridge's. */
    fun onRequestPermissionsResult(requestCode: Int): Boolean {
        when (requestCode) {
            REQUEST_SMS -> {
                val result = pendingSms ?: return true
                pendingSms = null
                result.success(permissionState())
            }
            REQUEST_NOTIFICATIONS -> {
                val result = pendingNotifications ?: return true
                pendingNotifications = null
                result.success(notificationsAllowed())
            }
            else -> return false
        }
        return true
    }

    /** App info, where a blocked SMS permission (or a restricted setting) can be allowed. */
    private fun openAppSettings(): Boolean = try {
        activity.startActivity(
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${activity.packageName}")),
        )
        true
    } catch (_: RuntimeException) {
        false
    }

    private fun toMap(s: PaymentSuggestion): Map<String, Any?> = mapOf(
        "id" to s.id,
        "amountMinor" to s.amountMinor,
        "currency" to s.currency,
        "payee" to s.payee,
        "occurredAt" to s.occurredAt,
        "receivedAt" to s.receivedAt,
        "source" to s.source,
        "status" to s.status,
        "expenseId" to s.expenseId,
    )

    companion object {
        const val CHANNEL = "splitify/payment_sms"
        private const val REQUEST_SMS = 0x5350
        private const val REQUEST_NOTIFICATIONS = 0x5351
        private var current: WeakReference<PaymentSmsBridge>? = null

        /** A suggestion was added by the receiver: tell the running app (no-op when it is not running). */
        fun notifyChanged() {
            val bridge = current?.get() ?: return
            Handler(Looper.getMainLooper()).post {
                try {
                    bridge.channel.invokeMethod("changed", null)
                } catch (_: Exception) {
                    // The engine went away.
                }
            }
        }
    }
}
