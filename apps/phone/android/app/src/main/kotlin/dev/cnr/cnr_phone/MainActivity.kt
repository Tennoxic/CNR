package dev.cnr.cnr_phone

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone

class MainActivity : FlutterActivity() {
    private var pendingPermissionResult: MethodChannel.Result? = null
    private var notificationTapSink: EventChannel.EventSink? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            notificationChannelName,
        ).setMethodCallHandler { call, result ->
            handleNotificationCall(call, result)
        }

        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            notificationTapChannelName,
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                notificationTapSink = events
            }

            override fun onCancel(arguments: Any?) {
                notificationTapSink = null
            }
        })
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val interaction = interactionFromIntent(intent)
        if (interaction != null && notificationTapSink != null) {
            notificationTapSink?.success(interaction)
            clearInteractionExtras(intent)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != notificationPermissionRequestCode) return
        val result = pendingPermissionResult ?: return
        pendingPermissionResult = null
        result.success(hasNotificationPermission())
    }

    private fun handleNotificationCall(
        call: MethodCall,
        result: MethodChannel.Result,
    ) {
        when (call.method) {
            "checkPermission" -> result.success(hasNotificationPermission())
            "requestPermission" -> requestNotificationPermission(result)
            "deviceTimezone" -> result.success(TimeZone.getDefault().id)
            "getInitialInteraction" -> {
                val interaction = interactionFromIntent(intent)
                if (interaction != null) clearInteractionExtras(intent)
                result.success(interaction)
            }
            "schedule" -> {
                val arguments = call.arguments as? Map<*, *>
                val record = arguments?.let(CnrNotificationScheduler::recordFromMap)
                if (record == null) {
                    result.error(
                        "invalid_arguments",
                        "A complete notification schedule is required.",
                        null,
                    )
                } else {
                    CnrNotificationScheduler.schedule(this, record)
                    result.success(null)
                }
            }
            "cancel" -> {
                val arguments = call.arguments as? Map<*, *>
                val scheduleId = arguments?.get("schedule_id") as? String
                if (scheduleId.isNullOrBlank()) {
                    result.error("invalid_arguments", "schedule_id is required.", null)
                } else {
                    CnrNotificationScheduler.cancel(this, scheduleId)
                    result.success(null)
                }
            }
            "rescheduleAll" -> {
                val arguments = call.arguments as? Map<*, *>
                val schedules = arguments?.get("schedules") as? List<*> ?: emptyList<Any>()
                CnrNotificationScheduler.rescheduleAll(this, schedules)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun hasNotificationPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
        return checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            hasNotificationPermission()
        ) {
            result.success(true)
            return
        }
        if (pendingPermissionResult != null) {
            result.error("request_in_progress", "A permission request is already running.", null)
            return
        }
        pendingPermissionResult = result
        requestPermissions(
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            notificationPermissionRequestCode,
        )
    }

    private fun interactionFromIntent(sourceIntent: Intent?): Map<String, String>? {
        val source = sourceIntent ?: return null
        val taskId = source.getStringExtra(taskIdExtra) ?: return null
        if (taskId.isBlank()) return null
        return mapOf(
            "task_id" to taskId,
            "action" to (source.getStringExtra(actionExtra) ?: "open"),
        )
    }

    private fun clearInteractionExtras(sourceIntent: Intent?) {
        sourceIntent?.removeExtra(taskIdExtra)
        sourceIntent?.removeExtra(actionExtra)
    }

    companion object {
        const val taskIdExtra = "cnr_task_id"
        const val actionExtra = "cnr_notification_action"
        private const val notificationChannelName = "dev.cnr.cnr_phone/notifications"
        private const val notificationTapChannelName = "dev.cnr.cnr_phone/notification_taps"
        private const val notificationPermissionRequestCode = 7401
    }
}
