package dev.cnr.cnr_phone

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import java.util.Calendar
import java.util.TimeZone
import org.json.JSONArray
import org.json.JSONObject

object CnrNotificationScheduler {
    const val channelId = "cnr_reminders"

    private const val preferencesName = "cnr_notifications"
    private const val recordsKey = "scheduled_records"

    fun schedule(context: Context, record: JSONObject) {
        val scheduleId = record.optString("schedule_id")
        val triggerAtMillis = record.optLong("at_millis", 0L)
        if (scheduleId.isBlank() || triggerAtMillis <= System.currentTimeMillis()) {
            removeRecord(context, scheduleId)
            return
        }

        createNotificationChannel(context)
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pendingIntent = alarmPendingIntent(context, record)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                    alarmManager.canScheduleExactAlarms()
                ) {
                    alarmManager.setExactAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        triggerAtMillis,
                        pendingIntent,
                    )
                } else {
                    alarmManager.setAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        triggerAtMillis,
                        pendingIntent,
                    )
                }
            } else {
                alarmManager.setExact(
                    AlarmManager.RTC_WAKEUP,
                    triggerAtMillis,
                    pendingIntent,
                )
            }
        } catch (_: SecurityException) {
            alarmManager.setAndAllowWhileIdle(
                AlarmManager.RTC_WAKEUP,
                triggerAtMillis,
                pendingIntent,
            )
        }

        val records = readRecords(context)
        val nextRecords = JSONArray()
        for (index in 0 until records.length()) {
            val existing = records.optJSONObject(index) ?: continue
            if (existing.optString("schedule_id") != scheduleId) {
                nextRecords.put(existing)
            }
        }
        nextRecords.put(record)
        writeRecords(context, nextRecords)
    }

    fun cancel(context: Context, scheduleId: String) {
        if (scheduleId.isBlank()) return
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        alarmManager.cancel(alarmPendingIntent(context, JSONObject().apply {
            put("schedule_id", scheduleId)
            put("task_id", "")
            put("title", "")
            put("body", "")
            put("at_millis", 0L)
        }))
        removeRecord(context, scheduleId)
    }

    fun rescheduleAll(context: Context, items: List<*>) {
        val existing = readRecords(context)
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        for (index in 0 until existing.length()) {
            val record = existing.optJSONObject(index) ?: continue
            alarmManager.cancel(alarmPendingIntent(context, record))
        }
        writeRecords(context, JSONArray())

        for (item in items) {
            val record = recordFromMap(item as? Map<*, *> ?: continue) ?: continue
            schedule(context, record)
        }
    }

    fun rescheduleStored(context: Context) {
        val records = readRecords(context)
        for (index in 0 until records.length()) {
            val record = records.optJSONObject(index) ?: continue
            if (record.optString("kind", "once") == "once") {
                schedule(context, record)
            } else {
                scheduleNext(context, record)
            }
        }
    }

    fun scheduleNext(context: Context, record: JSONObject) {
        val nextAt = nextOccurrenceMillis(record, System.currentTimeMillis())
        if (nextAt == null) {
            removeRecord(context, record.optString("schedule_id"))
            return
        }
        val nextRecord = JSONObject(record.toString()).apply {
            put("at_millis", nextAt)
        }
        schedule(context, nextRecord)
    }

    fun removeRecord(context: Context, scheduleId: String) {
        if (scheduleId.isBlank()) return
        val records = readRecords(context)
        val nextRecords = JSONArray()
        for (index in 0 until records.length()) {
            val record = records.optJSONObject(index) ?: continue
            if (record.optString("schedule_id") != scheduleId) {
                nextRecords.put(record)
            }
        }
        writeRecords(context, nextRecords)
    }

    fun notificationId(scheduleId: String): Int {
        val value = scheduleId.hashCode() and Int.MAX_VALUE
        return if (value == 0) 1 else value
    }

    fun recordFromMap(arguments: Map<*, *>): JSONObject? {
        val scheduleId = arguments["schedule_id"] as? String ?: return null
        val taskId = arguments["task_id"] as? String ?: return null
        val title = arguments["title"] as? String ?: return null
        val body = arguments["body"] as? String ?: return null
        val atMillis = (arguments["at_millis"] as? Number)?.toLong() ?: return null
        val weekdays = JSONArray()
        (arguments["weekdays"] as? List<*>)?.forEach { value ->
            if (value is Number) weekdays.put(value.toInt())
        }
        return JSONObject().apply {
            put("schedule_id", scheduleId)
            put("task_id", taskId)
            put("title", title)
            put("body", body)
            put("kind", arguments["kind"] as? String ?: "once")
            put("time_of_day", arguments["time_of_day"] as? String ?: JSONObject.NULL)
            put("weekdays", weekdays)
            put("timezone", arguments["timezone"] as? String ?: TimeZone.getDefault().id)
            put("at_millis", atMillis)
        }
    }

    private fun alarmPendingIntent(context: Context, record: JSONObject): PendingIntent {
        val intent = Intent(context, NotificationReceiver::class.java).apply {
            putExtra("schedule_id", record.optString("schedule_id"))
            putExtra("task_id", record.optString("task_id"))
            putExtra("title", record.optString("title"))
            putExtra("body", record.optString("body"))
            putExtra("schedule_record", record.toString())
        }
        return PendingIntent.getBroadcast(
            context,
            notificationId(record.optString("schedule_id")),
            intent,
            pendingIntentFlags(),
        )
    }

    private fun nextOccurrenceMillis(record: JSONObject, nowMillis: Long): Long? {
        val kind = record.optString("kind", "once")
        if (kind == "once") {
            val at = record.optLong("at_millis", 0L)
            return if (at > nowMillis) at else null
        }

        val pieces = record.optString("time_of_day").split(":")
        if (pieces.size != 2) return null
        val hour = pieces[0].toIntOrNull() ?: return null
        val minute = pieces[1].toIntOrNull() ?: return null
        if (hour !in 0..23 || minute !in 0..59) return null

        val zone = TimeZone.getTimeZone(
            record.optString("timezone", TimeZone.getDefault().id),
        )
        val now = Calendar.getInstance(zone).apply { timeInMillis = nowMillis }
        if (kind == "daily") {
            val candidate = (now.clone() as Calendar).apply {
                set(Calendar.HOUR_OF_DAY, hour)
                set(Calendar.MINUTE, minute)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            if (!candidate.after(now)) candidate.add(Calendar.DAY_OF_YEAR, 1)
            return candidate.timeInMillis
        }

        if (kind != "weekly") return null
        val weekdays = record.optJSONArray("weekdays") ?: JSONArray()
        for (offset in 0..7) {
            val candidate = (now.clone() as Calendar).apply {
                add(Calendar.DAY_OF_YEAR, offset)
                set(Calendar.HOUR_OF_DAY, hour)
                set(Calendar.MINUTE, minute)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            val mondayBasedDay = ((candidate.get(Calendar.DAY_OF_WEEK) + 5) % 7) + 1
            var selected = false
            for (index in 0 until weekdays.length()) {
                if (weekdays.optInt(index) == mondayBasedDay) {
                    selected = true
                    break
                }
            }
            if (selected && candidate.after(now)) return candidate.timeInMillis
        }
        return null
    }

    private fun readRecords(context: Context): JSONArray {
        val raw = context.getSharedPreferences(preferencesName, Context.MODE_PRIVATE)
            .getString(recordsKey, "[]") ?: "[]"
        return try {
            JSONArray(raw)
        } catch (_: Exception) {
            JSONArray()
        }
    }

    private fun writeRecords(context: Context, records: JSONArray) {
        context.getSharedPreferences(preferencesName, Context.MODE_PRIVATE)
            .edit()
            .putString(recordsKey, records.toString())
            .apply()
    }

    private fun pendingIntentFlags(): Int {
        return PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_IMMUTABLE
            } else {
                0
            }
    }

    private fun createNotificationChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
        val channel = android.app.NotificationChannel(
            channelId,
            "CNR reminders",
            android.app.NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Local task reminders"
        }
        manager.createNotificationChannel(channel)
    }
}
