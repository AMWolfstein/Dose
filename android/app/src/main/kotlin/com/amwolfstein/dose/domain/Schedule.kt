package com.amwolfstein.dose.domain

import java.time.Instant
import java.time.ZoneId
import java.time.ZonedDateTime

/**
 * Pure scheduling rules. No Android dependencies, so every rule here is covered by JVM tests.
 *
 * Rules (from the product specification):
 *  - Elapsed-interval tracker: next due = latest actual dose + interval.
 *  - Before any actual dose, the planned first-dose time is used. No dose is invented.
 *  - A dose never becomes "taken" automatically, and overdue doses never advance the schedule.
 *  - A historical dose older than the latest actual dose does not move the due time backward.
 *  - Snooze only changes when the reminder is delivered.
 *  - Finite treatments end at an explicit timestamp computed from the treatment start.
 */
object Schedule {

    /**
     * The next due time.
     *
     * A planned first dose wins while no actual dose is newer than the plan.
     * Otherwise the next due is the latest actual dose plus the interval.
     */
    fun nextDueAt(med: Medication, latestTakenAt: Long?): Long? {
        val plan = med.planDueAt
        if (plan != null && (latestTakenAt == null || med.planSetAt >= latestTakenAt)) return plan
        return latestTakenAt?.let { it + intervalMs(med) }
    }

    fun intervalMs(med: Medication): Long = med.intervalMinutes * MINUTE_MS

    fun isCompleted(med: Medication, now: Long): Boolean = med.endAt != null && now >= med.endAt

    /**
     * Whether a manual dose at [takenAt] is unusually early and should be confirmed.
     * Only applies to a dose that would become the latest actual dose. It is
     * flagged when it is more than half an interval before the scheduled time.
     * This is a logging check, not medical advice.
     */
    fun isUnusuallyEarly(med: Medication, latestTakenAt: Long?, takenAt: Long): Boolean {
        if (latestTakenAt != null && takenAt <= latestTakenAt) return false
        val due = nextDueAt(med, latestTakenAt) ?: return false
        return takenAt < due - intervalMs(med) / 2
    }

    /**
     * When the reminder for this medication should fire, or null for none.
     *
     * - Only active alarm-mode medications that have not ended get reminders.
     * - A snooze wins while it is in the future.
     * - A future due time schedules at the due time.
     * - An overdue, never-alerted due time fires immediately, once. It is not repeated.
     */
    fun reminderTarget(med: Medication, latestTakenAt: Long?, now: Long): Long? {
        if (med.status != MedStatus.ACTIVE || med.mode != ReminderMode.ALARM) return null
        val end = med.endAt
        if (end != null && now >= end) return null
        val due = nextDueAt(med, latestTakenAt) ?: return null
        val snooze = med.snoozeUntil?.takeIf { it > now }
        val target = when {
            snooze != null -> snooze
            due > now -> due
            med.notifiedDueAt == due -> return null
            else -> now
        }
        if (end != null && target >= end) return null
        return target
    }

    /** Explicit treatment end: start + [days] calendar days in [zone], stored as a UTC instant. */
    fun treatmentEnd(startMs: Long, days: Int, zone: ZoneId): Long =
        ZonedDateTime.ofInstant(Instant.ofEpochMilli(startMs), zone)
            .plusDays(days.toLong())
            .toInstant()
            .toEpochMilli()

    const val MINUTE_MS = 60_000L
}
