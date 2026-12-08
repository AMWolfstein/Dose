package com.amwolfstein.dose.runtime

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import com.amwolfstein.dose.reminders.ReminderReceiver

/**
 * Wraps AlarmManager for one-shot reminders. There is at most one alarm per medication,
 * keyed by a stable PendingIntent, so rescheduling replaces the previous alarm and
 * cancelling is idempotent.
 *
 * Exact delivery uses setExactAndAllowWhileIdle when the user has granted exact-alarm
 * access (SCHEDULE_EXACT_ALARM). Otherwise it falls back to an inexact alarm, and
 * [exactAlarmsAvailable] reports the degraded state so the UI can say so.
 */
class ReminderScheduler(private val context: Context) {

    private val alarmManager: AlarmManager =
        context.getSystemService(AlarmManager::class.java)

    // Before Android 12 exact alarms need no special access, and the method does not exist.
    fun exactAlarmsAvailable(): Boolean =
        android.os.Build.VERSION.SDK_INT < android.os.Build.VERSION_CODES.S ||
            alarmManager.canScheduleExactAlarms()

    fun set(medicationId: Long, atMillis: Long) {
        val pending = pendingIntent(medicationId, create = true) ?: return
        if (exactAlarmsAvailable()) {
            alarmManager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMillis, pending)
        } else {
            alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMillis, pending)
        }
    }

    fun cancel(medicationId: Long) {
        val pending = pendingIntent(medicationId, create = false) ?: return
        alarmManager.cancel(pending)
        pending.cancel()
    }

    private fun pendingIntent(medicationId: Long, create: Boolean): PendingIntent? {
        val intent = Intent(ReminderReceiver.ACTION_REMINDER)
            .setClass(context, ReminderReceiver::class.java)
            .putExtra(ReminderReceiver.EXTRA_MEDICATION_ID, medicationId)
        val flags = PendingIntent.FLAG_IMMUTABLE or
            (if (create) PendingIntent.FLAG_UPDATE_CURRENT else PendingIntent.FLAG_NO_CREATE)
        return PendingIntent.getBroadcast(context, requestCode(medicationId), intent, flags)
    }

    companion object {
        /** Stable, unique per medication. Ids are small positive integers in practice. */
        fun requestCode(medicationId: Long): Int = (medicationId and 0x3FFFFFFF).toInt() * 4 + 1
    }
}
