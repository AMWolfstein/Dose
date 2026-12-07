package com.amwolfstein.dose.domain

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDateTime
import java.time.ZoneId

class ScheduleTest {

    private val zone: ZoneId = ZoneId.of("Europe/Berlin")
    private fun at(y: Int, mo: Int, d: Int, h: Int, mi: Int = 0): Long =
        LocalDateTime.of(y, mo, d, h, mi).atZone(zone).toInstant().toEpochMilli()

    private val h = 60 * 60_000L

    private fun med(
        interval: Int = 8 * 60,
        planDueAt: Long? = null,
        planSetAt: Long = 0L,
        endAt: Long? = null,
        mode: ReminderMode = ReminderMode.ALARM,
        status: MedStatus = MedStatus.ACTIVE,
        notifiedDueAt: Long? = null,
        snoozeUntil: Long? = null,
    ) = Medication(
        id = 1, name = "Test", dosage = null, intervalMinutes = interval,
        planDueAt = planDueAt, planSetAt = planSetAt, treatmentStartAt = planSetAt,
        durationDays = null, endAt = endAt, mode = mode, status = status, pausedAt = null,
        notifiedDueAt = notifiedDueAt, snoozeUntil = snoozeUntil, createdAt = 0, updatedAt = 0,
    )

    @Test
    fun nextDueIsLatestActualDosePlusInterval() {
        // 08:00 taken, 8-hour interval -> due 16:00.
        val m = med()
        assertEquals(at(2026, 5, 1, 16), Schedule.nextDueAt(m, at(2026, 5, 1, 8)))
    }

    @Test
    fun lateDoseMovesScheduleForward() {
        // Taken at 17:00 instead of 16:00 -> next due 01:00 the following day.
        val m = med()
        assertEquals(at(2026, 5, 2, 1), Schedule.nextDueAt(m, at(2026, 5, 1, 17)))
    }

    @Test
    fun plannedFirstDoseIsUsedBeforeAnyActualDose() {
        val m = med(planDueAt = at(2026, 5, 1, 9), planSetAt = at(2026, 5, 1, 7))
        assertEquals(at(2026, 5, 1, 9), Schedule.nextDueAt(m, null))
    }

    @Test
    fun actualDoseNewerThanPlanOverridesPlan() {
        val m = med(planDueAt = at(2026, 5, 1, 9), planSetAt = at(2026, 5, 1, 7))
        // Dose logged at 9:30 after the plan was set -> interval rule applies.
        assertEquals(at(2026, 5, 1, 9, 30).plus(8 * h), Schedule.nextDueAt(m, at(2026, 5, 1, 9, 30)))
    }

    @Test
    fun historicalDoseOlderThanPlanDoesNotMoveDueBackward() {
        // A plan set after a dose keeps the plan; an older dose never pulls the due time back.
        val m = med(planDueAt = at(2026, 5, 1, 20), planSetAt = at(2026, 5, 1, 12))
        assertEquals(at(2026, 5, 1, 20), Schedule.nextDueAt(m, at(2026, 5, 1, 8)))
    }

    @Test
    fun futureDueSchedulesAtDueTime() {
        val due = at(2026, 5, 1, 16)
        val m = med()
        assertEquals(due, Schedule.reminderTarget(m, at(2026, 5, 1, 8), at(2026, 5, 1, 12)))
    }

    @Test
    fun overdueNeverAlertedFiresOnceNow() {
        val now = at(2026, 5, 1, 18)
        val m = med()
        assertEquals(now, Schedule.reminderTarget(m, at(2026, 5, 1, 8), now))
    }

    @Test
    fun overdueAlreadyAlertedDoesNotRepeat() {
        val due = at(2026, 5, 1, 16)
        val now = at(2026, 5, 1, 18)
        val m = med(notifiedDueAt = due)
        assertNull(Schedule.reminderTarget(m, at(2026, 5, 1, 8), now))
    }

    @Test
    fun snoozeDelaysDeliveryOnly() {
        val now = at(2026, 5, 1, 16, 5)
        val snooze = at(2026, 5, 1, 16, 15)
        val m = med(notifiedDueAt = at(2026, 5, 1, 16), snoozeUntil = snooze)
        assertEquals(snooze, Schedule.reminderTarget(m, at(2026, 5, 1, 8), now))
        // The due time itself is unchanged by the snooze.
        assertEquals(at(2026, 5, 1, 16), Schedule.nextDueAt(m, at(2026, 5, 1, 8)))
    }

    @Test
    fun expiredSnoozeIsIgnored() {
        val now = at(2026, 5, 1, 17)
        val m = med(notifiedDueAt = at(2026, 5, 1, 16), snoozeUntil = at(2026, 5, 1, 16, 15))
        assertNull(Schedule.reminderTarget(m, at(2026, 5, 1, 8), now))
    }

    @Test
    fun scheduleOnlyAndPausedNeverRemind() {
        val now = at(2026, 5, 1, 18)
        assertNull(Schedule.reminderTarget(med(mode = ReminderMode.SCHEDULE_ONLY), at(2026, 5, 1, 8), now))
        assertNull(Schedule.reminderTarget(med(status = MedStatus.PAUSED), at(2026, 5, 1, 8), now))
        assertNull(Schedule.reminderTarget(med(status = MedStatus.ARCHIVED), at(2026, 5, 1, 8), now))
    }

    @Test
    fun completedTreatmentStopsReminders() {
        val end = at(2026, 5, 3, 8)
        val m = med(endAt = end)
        assertNull(Schedule.reminderTarget(m, at(2026, 5, 3, 0), at(2026, 5, 3, 9)))
        assertTrue(Schedule.isCompleted(m, at(2026, 5, 3, 9)))
        assertFalse(Schedule.isCompleted(m, at(2026, 5, 3, 7)))
    }

    @Test
    fun dueAfterTreatmentEndIsNotScheduled() {
        // Due at 16:00 on the last day, but the treatment ends at 12:00. No reminder.
        val m = med(endAt = at(2026, 5, 1, 12))
        assertNull(Schedule.reminderTarget(m, at(2026, 5, 1, 8), at(2026, 5, 1, 9)))
    }

    @Test
    fun unusuallyEarlyDetectsDoseBeforeHalfIntervalMargin() {
        val m = med() // 8h interval
        val latest = at(2026, 5, 1, 8)
        // Due 16:00. Half-interval margin is 4h, so before 12:00 is early.
        assertTrue(Schedule.isUnusuallyEarly(m, latest, at(2026, 5, 1, 11)))
        assertFalse(Schedule.isUnusuallyEarly(m, latest, at(2026, 5, 1, 13)))
        // Backfilling an older dose is never flagged, because it doesn't become the latest.
        assertFalse(Schedule.isUnusuallyEarly(m, latest, at(2026, 5, 1, 7)))
    }

    @Test
    fun treatmentEndUsesCalendarDaysAcrossDst() {
        // Berlin switches to DST on 2026-03-29. Start at 10:00 on the 28th, plus 2 days.
        val start = at(2026, 3, 28, 10)
        val end = Schedule.treatmentEnd(start, 2, zone)
        assertEquals(at(2026, 3, 30, 10), end)
        // Elapsed time is 47 hours, but the end stays at local 10:00 on the 30th.
        assertEquals(47 * h, end - start)
    }
}
