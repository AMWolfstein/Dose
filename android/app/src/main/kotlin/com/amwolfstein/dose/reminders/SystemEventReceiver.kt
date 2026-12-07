package com.amwolfstein.dose.reminders

import android.app.AlarmManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.amwolfstein.dose.runtime.DoseRuntime.runAsync

/**
 * Restores alarms and widgets after events that clear or invalidate them: reboot, app update,
 * clock or timezone changes, and exact-alarm permission changes.
 *
 * Reconciliation is safe to repeat. Alarms are recomputed from stored data, never from
 * in-memory state. After a reboot, Android delivers BOOT_COMPLETED after the first unlock
 * (credential-encrypted storage), so reminders resume then. See README "Device limitations".
 */
class SystemEventReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED,
            -> runAsync(context) { rt ->
                rt.notifier.ensureChannels(rt.service.settings().language)
                rt.reconcile()
            }
            else -> return
        }
    }
}
