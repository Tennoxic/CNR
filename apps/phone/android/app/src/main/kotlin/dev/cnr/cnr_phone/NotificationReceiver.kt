package dev.cnr.cnr_phone

import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONObject

class NotificationReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val record = intent.getStringExtra("schedule_record")?.let {
            runCatching { JSONObject(it) }.getOrNull()
        } ?: JSONObject().apply {
            put("schedule_id", intent.getStringExtra("schedule_id") ?: return)
            put("task_id", intent.getStringExtra("task_id") ?: return)
            put("title", intent.getStringExtra("title") ?: "CNR reminder")
            put("body", intent.getStringExtra("body") ?: "Reminder")
            put("kind", "once")
        }
        val scheduleId = record.optString("schedule_id")
        val taskId = record.optString("task_id")
        val title = record.optString("title", "CNR reminder")
        val body = record.optString("body", "Reminder")
        if (scheduleId.isBlank() || taskId.isBlank()) return

        CnrNotificationScheduler.removeRecord(context, scheduleId)
        if (record.optString("kind", "once") != "once") {
            CnrNotificationScheduler.scheduleNext(context, record)
        }
        ensureNotificationChannel(context)

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CnrNotificationScheduler.channelId)
        } else {
            Notification.Builder(context)
        }
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setPriority(Notification.PRIORITY_HIGH)
            .setContentIntent(
                activityPendingIntent(
                    context,
                    taskId,
                    "open",
                    CnrNotificationScheduler.notificationId(scheduleId) + 1,
                ),
            )
            .addAction(
                android.R.drawable.ic_menu_close_clear_cancel,
                "Complete",
                activityPendingIntent(
                    context,
                    taskId,
                    "complete",
                    CnrNotificationScheduler.notificationId(scheduleId) + 2,
                ),
            )
            .addAction(
                android.R.drawable.ic_popup_sync,
                "Snooze 10m",
                activityPendingIntent(
                    context,
                    taskId,
                    "snooze",
                    CnrNotificationScheduler.notificationId(scheduleId) + 3,
                ),
            )

        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(CnrNotificationScheduler.notificationId(scheduleId), builder.build())
    }

    private fun activityPendingIntent(
        context: Context,
        taskId: String,
        action: String,
        requestCode: Int,
    ): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            putExtra(MainActivity.taskIdExtra, taskId)
            putExtra(MainActivity.actionExtra, action)
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP,
            )
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_IMMUTABLE
            } else {
                0
            }
        return PendingIntent.getActivity(context, requestCode, intent, flags)
    }

    private fun ensureNotificationChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.createNotificationChannel(
            android.app.NotificationChannel(
                CnrNotificationScheduler.channelId,
                "CNR reminders",
                NotificationManager.IMPORTANCE_HIGH,
            ),
        )
    }
}
