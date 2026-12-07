package com.dose.medication.reminders

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.dose.medication.domain.DoseException
import com.dose.medication.domain.DoseSource
import com.dose.medication.domain.ErrorCode
import com.dose.medication.runtime.DoseRuntime.runAsync

/**
 * Handles Taken and Snooze from reminder notifications, and Taken from home-screen widgets.
 *
 * Every action is idempotent and carries the due instance it was offered for. It runs
 * through the same DoseService operations as the app. If the schedule has moved on, the
 * action is ignored and the state is re-reconciled. It never guesses.
 */
class DoseActionReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        val medicationId = intent.getLongExtra(EXTRA_MEDICATION_ID, -1L)
        if (medicationId <= 0) return
        // Every action must name the due instance it was offered for.
        val dueAt = intent.getLongExtra(EXTRA_DUE_AT, -1L).takeIf { it > 0 } ?: return

        when (intent.action) {
            ACTION_TAKEN -> runAsync(context) { rt ->
                rt.notifier.cancel(medicationId)
                logTaken(rt, medicationId, DoseSource.NOTIFICATION, "n:$medicationId:$dueAt", dueAt)
                rt.reconcile()
            }
            ACTION_WIDGET_TAKEN -> runAsync(context) { rt ->
                logTaken(rt, medicationId, DoseSource.WIDGET, "w:$medicationId:$dueAt", dueAt)
                rt.notifier.cancel(medicationId)
                rt.reconcile()
            }
            ACTION_SNOOZE -> runAsync(context) { rt ->
                rt.notifier.cancel(medicationId)
                val minutes = rt.service.settings().snoozeMinutes
                try {
                    rt.service.snooze(medicationId, minutes, expectedDueAt = dueAt)
                } catch (e: DoseException) {
                    // Stale or not applicable. Nothing to snooze.
                }
                rt.reconcile()
            }
            else -> return
        }
    }

    private fun logTaken(
        rt: com.dose.medication.runtime.DoseRuntime.Runtime,
        medicationId: Long,
        source: DoseSource,
        requestId: String,
        dueAt: Long,
    ) {
        try {
            // Actions are offered at the due time, so the early-dose check doesn't apply.
            // A Stale or Duplicate result is a safe no-op. The caller re-reconciles.
            rt.service.logDose(
                medicationId = medicationId,
                takenAt = null,
                source = source,
                requestId = requestId,
                confirmEarly = true,
                expectedDueAt = dueAt,
            )
        } catch (e: DoseException) {
            if (e.code != ErrorCode.NOT_FOUND && e.code != ErrorCode.INVALID_STATE) throw e
        }
    }

    companion object {
        const val ACTION_TAKEN = "com.dose.medication.action.TAKEN"
        const val ACTION_SNOOZE = "com.dose.medication.action.SNOOZE"
        const val ACTION_WIDGET_TAKEN = "com.dose.medication.action.WIDGET_TAKEN"
        const val EXTRA_MEDICATION_ID = "medication_id"
        const val EXTRA_DUE_AT = "due_at"
    }
}
