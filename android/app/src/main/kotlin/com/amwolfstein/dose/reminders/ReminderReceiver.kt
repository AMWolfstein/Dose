package com.amwolfstein.dose.reminders

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.amwolfstein.dose.R
import com.amwolfstein.dose.domain.ownerLabel
import com.amwolfstein.dose.domain.usedTones
import com.amwolfstein.dose.runtime.DoseRuntime.runAsync
import com.amwolfstein.dose.runtime.Notifier

/**
 * Fired by AlarmManager at a reminder time. Idempotent and state-checked: it recomputes
 * the reminder from stored data and only notifies when the reminder is actually due. If the
 * alarm is early (for example after a clock change), it reschedules instead.
 */
class ReminderReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION_REMINDER) return
        val medicationId = intent.getLongExtra(EXTRA_MEDICATION_ID, -1L)
        if (medicationId <= 0) return

        runAsync(context) { rt ->
            val now = System.currentTimeMillis()
            val snapshot = rt.service.snapshot()
            val view = snapshot.medications.firstOrNull { it.medication.id == medicationId } ?: return@runAsync
            val target = view.reminderAt ?: return@runAsync
            if (target > now + EARLY_TOLERANCE_MS) {
                rt.alarms.set(medicationId, target)
                return@runAsync
            }
            // Without notification permission, leave the reminder undelivered so the next
            // reconciliation (for example after the user grants it) can retry.
            if (!rt.notifier.canNotify()) return@runAsync

            val due = rt.service.markDelivered(medicationId) ?: return@runAsync
            rt.notifier.ensureChannels(snapshot.settings.language, usedTones(snapshot))
            val me = Notifier.localized(context, snapshot.settings.language).getString(R.string.profile_me)
            val owner = ownerLabel(snapshot.profiles, view.medication.profileId, me)
            val tone = snapshot.profiles.firstOrNull { it.id == view.medication.profileId }?.tone ?: snapshot.settings.alarmTone
            rt.notifier.postReminder(view.medication, due, now, snapshot.settings, owner, tone)
            com.amwolfstein.dose.widget.DoseWidgets.updateAll(context)
        }
    }

    companion object {
        const val ACTION_REMINDER = "com.amwolfstein.dose.action.REMINDER"
        const val EXTRA_MEDICATION_ID = "medication_id"
        private const val EARLY_TOLERANCE_MS = 2_000L
    }
}
