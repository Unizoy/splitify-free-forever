package com.unizoy.splitify.sms

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * `splitify/payment_sms` (lib/core/platform/payment_sms.dart): opt-in, the RECEIVE_SMS permission, and the waiting
 * suggestions. Tells Dart "changed" when the receiver adds one while the app is open.
 */
class PaymentSmsBridge(private val activity: ComponentActivity, messenger: BinaryMessenger) {
    private val store = PaymentSmsStore(activity)
    private val channel = MethodChannel(messenger, "splitify/payment_sms")
    private var pendingPermission: MethodChannel.Result? = null
    private val permissionLauncher: ActivityResultLauncher<String> =
        activity.activityResultRegistry.register(
            "splitify-receive-sms",
            ActivityResultContracts.RequestPermission(),
        ) { _ ->
            val result = pendingPermission ?: return@register
            pendingPermission = null
            result.success(permission())
        }
    private var pendingNotifications: MethodChannel.Result? = null
    private val notificationsLauncher: ActivityResultLauncher<String> =
        activity.activityResultRegistry.register(
            "splitify-post-notifications",
            ActivityResultContracts.RequestPermission(),
        ) { granted ->
            val result = pendingNotifications ?: return@register
            pendingNotifications = null
            result.success(granted)
        }

    init {
        channel.setMethodCallHandler { call, result ->
            val now = System.currentTimeMillis()
            when (call.method) {
                "status" -> result.success(status())
                "requestPermission" -> requestPermission(result)
                "requestNotifications" -> requestNotifications(result)
                "setEnabled" -> {
                    val on = call.arguments as? Boolean ?: false
                    if (!on) store.pending(now).forEach { PaymentSmsNotifier.cancel(activity, it.id) }
                    store.enabled = on && store.available()
                    result.success(status())
                }
                "list" -> result.success(store.pending(now).map { it.toMap() })
                "get" -> result.success(store.get(call.arguments as? String ?: "", now)?.toMap())
                "remove" -> {
                    val id = call.arguments as? String ?: ""
                    PaymentSmsNotifier.cancel(activity, id)
                    result.success(store.remove(id, now))
                }
                "openAppSettings" -> result.success(openAppSettings())
                else -> result.notImplemented()
            }
        }
        active = this
    }

    private fun status(): Map<String, Any> = mapOf(
        "available" to store.available(),
        "enabled" to store.enabled,
        "permission" to permission(),
    )

    /** "granted", "denied" (can ask) or "blocked" (Android will not ask again, or a restricted setting). */
    private fun permission(): String = when {
        ContextCompat.checkSelfPermission(activity, Manifest.permission.RECEIVE_SMS) ==
            PackageManager.PERMISSION_GRANTED -> "granted"
        store.permissionAsked &&
            !activity.shouldShowRequestPermissionRationale(Manifest.permission.RECEIVE_SMS) -> "blocked"
        else -> "denied"
    }

    private fun requestPermission(result: MethodChannel.Result) {
        if (permission() == "granted") return result.success("granted")
        pendingPermission?.success(permission())
        pendingPermission = result
        store.permissionAsked = true
        try {
            permissionLauncher.launch(Manifest.permission.RECEIVE_SMS)
        } catch (e: RuntimeException) {
            pendingPermission = null
            result.error("UNAVAILABLE", e.message, null)
        }
    }

    /**
     * Android 13+: the notification permission, so a new suggestion can also show as a notification. Builds with
     * push ask for it already (pre-prompt); test copies without push have no other place that asks. Declining is
     * fine: suggestions still wait in Splitify → Notifications.
     */
    private fun requestNotifications(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            ContextCompat.checkSelfPermission(activity, Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            return result.success(NotificationManagerCompat.from(activity).areNotificationsEnabled())
        }
        pendingNotifications?.success(false)
        pendingNotifications = result
        try {
            notificationsLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
        } catch (e: RuntimeException) {
            pendingNotifications = null
            result.success(false)
        }
    }

    private fun openAppSettings(): Boolean = try {
        activity.startActivity(
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${activity.packageName}")),
        )
        true
    } catch (_: RuntimeException) {
        false
    }

    companion object {
        @Volatile
        private var active: PaymentSmsBridge? = null

        /** Called by the receiver after it adds a suggestion: an open app refreshes its list. */
        fun notifyChanged() {
            val bridge = active ?: return
            Handler(Looper.getMainLooper()).post {
                try {
                    bridge.channel.invokeMethod("changed", null)
                } catch (_: RuntimeException) {
                    // Engine gone; the list is read again on the next start.
                }
            }
        }
    }
}
