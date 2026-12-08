package com.amwolfstein.dose.domain

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.time.LocalDateTime
import java.time.ZoneId

class DoseServiceTest {

    private val zone: ZoneId = ZoneId.of("Europe/Berlin")
    private lateinit var store: InMemoryDoseStore
    private var nowMs: Long = 0
    private lateinit var service: DoseService

    private fun at(y: Int, mo: Int, d: Int, h: Int, mi: Int = 0): Long =
        LocalDateTime.of(y, mo, d, h, mi).atZone(zone).toInstant().toEpochMilli()

    private val eightHours = MedicationFields("Med A", "10 mg", 8 * 60, null, true)

    @Before
    fun setUp() {
        store = InMemoryDoseStore()
        nowMs = at(2026, 5, 1, 12)
        service = DoseService(store, clock = { nowMs }, zone = { zone })
    }

    private fun view(id: Long) = service.snapshot().medications.first { it.medication.id == id }

    @Test
    fun takenFirstDoseCreatesRecordAndSchedulesFromIt() {
        val id = service.createMedication(eightHours, FirstDose.Taken(at(2026, 5, 1, 8)))
        assertEquals(1, store.listDoses(id).size)
        assertEquals(at(2026, 5, 1, 16), view(id).nextDueAt)
    }

    @Test
    fun plannedFirstDoseCreatesNoRecord() {
        val id = service.createMedication(eightHours, FirstDose.Planned(at(2026, 5, 1, 14)))
        assertTrue(store.listDoses(id).isEmpty())
        assertEquals(at(2026, 5, 1, 14), view(id).nextDueAt)
    }

    @Test
    fun plannedInPastAndTakenInFutureAreRejected() {
        assertEquals(
            ErrorCode.PLAN_IN_PAST,
            assertThrows(DoseException::class.java) {
                service.createMedication(eightHours, FirstDose.Planned(at(2026, 5, 1, 11)))
            }.code,
        )
        assertEquals(
            ErrorCode.FUTURE_DOSE_TIME,
            assertThrows(DoseException::class.java) {
                service.createMedication(eightHours, FirstDose.Taken(at(2026, 5, 1, 13)))
            }.code,
        )
    }

    @Test
    fun invalidInputIsRejectedWithoutWriting() {
        val bad = eightHours.copy(name = "   ")
        assertEquals(
            ErrorCode.INVALID_NAME,
            assertThrows(DoseException::class.java) {
                service.createMedication(bad, FirstDose.Planned(at(2026, 5, 1, 14)))
            }.code,
        )
        assertEquals(
            ErrorCode.INVALID_INTERVAL,
            assertThrows(DoseException::class.java) {
                service.createMedication(eightHours.copy(intervalMinutes = 0), FirstDose.Planned(at(2026, 5, 1, 14)))
            }.code,
        )
        assertTrue(store.listMedications().isEmpty())
    }

    @Test
    fun actualDoseRecordedAtLateTimeMovesNextDue() {
        val id = service.createMedication(eightHours, FirstDose.Taken(at(2026, 5, 1, 8)))
        nowMs = at(2026, 5, 1, 17)
        val result = service.logDose(id, null, DoseSource.APP, null)
        assertTrue(result is LogResult.Recorded)
        assertEquals(at(2026, 5, 2, 1), view(id).nextDueAt)
    }

    @Test
    fun futureDoseIsRejected() {
        val id = service.createMedication(eightHours, FirstDose.Planned(at(2026, 5, 1, 14)))
        assertEquals(
            ErrorCode.FUTURE_DOSE_TIME,
            assertThrows(DoseException::class.java) {
                service.logDose(id, at(2026, 5, 1, 13), DoseSource.APP, null)
            }.code,
        )
    }

    @Test
    fun historicalDoseDoesNotMoveDueBackward() {
        val id = service.createMedication(eightHours, FirstDose.Taken(at(2026, 5, 1, 8)))
        nowMs = at(2026, 5, 1, 14)
        service.logDose(id, at(2026, 5, 1, 9), DoseSource.APP, null)
        // The latest actual dose is still 08:00, so the due time stays 16:00.
        assertEquals(at(2026, 5, 1, 16), view(id).nextDueAt)
    }

    @Test
    fun requestIdAndRapidDoubleTapAreIdempotent() {
        val id = service.createMedication(eightHours, FirstDose.Taken(at(2026, 5, 1, 4)))
        nowMs = at(2026, 5, 1, 12)
        val first = service.logDose(id, null, DoseSource.NOTIFICATION, "req-1") as LogResult.Recorded
        val retry = service.logDose(id, null, DoseSource.NOTIFICATION, "req-1")
        assertEquals(first.dose.id, (retry as LogResult.Duplicate).dose.id)
        // A second tap seconds later is a duplicate, not a second dose.
        nowMs += 5_000
        val tap = service.logDose(id, null, DoseSource.APP, null)
        assertTrue(tap is LogResult.Duplicate)
        assertEquals(2, store.listDoses(id).size) // creation dose + the one recorded dose
    }

    @Test
    fun staleNotificationActionIsRejectedAfterScheduleChanged() {
        val id = service.createMedication(eightHours, FirstDose.Taken(at(2026, 5, 1, 4)))
        nowMs = at(2026, 5, 1, 12)
        val staleDue = at(2026, 5, 1, 13) // an older schedule instance, no longer current
        val result = service.logDose(id, null, DoseSource.NOTIFICATION, "req-stale", expectedDueAt = staleDue)
        assertTrue(result is LogResult.Stale)
        assertEquals(at(2026, 5, 1, 12), (result as LogResult.Stale).currentDueAt)
        assertEquals(1, store.listDoses(id).size)
    }

    @Test
    fun unusuallyEarlyManualDoseNeedsConfirmation() {
        val id = service.createMedication(eightHours, FirstDose.Taken(at(2026, 5, 1, 8)))
        nowMs = at(2026, 5, 1, 9)
        val first = service.logDose(id, null, DoseSource.APP, null)
        assertTrue(first is LogResult.NeedsConfirmation)
        assertEquals(1, store.listDoses(id).size)
        nowMs += 2 * 60_000
        val confirmed = service.logDose(id, null, DoseSource.APP, null, confirmEarly = true)
        assertTrue(confirmed is LogResult.Recorded)
    }

    @Test
    fun deletingLatestDoseRecomputesFromRemainingRecords() {
        val id = service.createMedication(eightHours, FirstDose.Taken(at(2026, 5, 1, 8)))
        nowMs = at(2026, 5, 1, 17)
        val late = (service.logDose(id, null, DoseSource.APP, null) as LogResult.Recorded).dose
        assertEquals(at(2026, 5, 2, 1), view(id).nextDueAt)
        service.deleteDose(late.id)
        assertEquals(at(2026, 5, 1, 16), view(id).nextDueAt)
    }

    @Test
    fun correctingDoseTimeRecomputesAndRejectsFuture() {
        val id = service.createMedication(eightHours, FirstDose.Taken(at(2026, 5, 1, 8)))
        val dose = store.listDoses(id).single()
        service.updateDoseTime(dose.id, at(2026, 5, 1, 7))
        assertEquals(at(2026, 5, 1, 15), view(id).nextDueAt)
        assertEquals(
            ErrorCode.FUTURE_DOSE_TIME,
            assertThrows(DoseException::class.java) { service.updateDoseTime(dose.id, at(2026, 5, 1, 13)) }.code,
        )
    }

    @Test
    fun correctionThatLeavesDueOverdueDoesNotFireSurpriseAlarm() {
        val id = service.createMedication(eightHours, FirstDose.Taken(at(2026, 5, 1, 4)))
        nowMs = at(2026, 5, 1, 20)
        val dose = store.listDoses(id).single()
        service.updateDoseTime(dose.id, at(2026, 5, 1, 4, 30))
        // Due is 12:30, now is 20:00. It's overdue, but already treated as alerted. No new alarm.
        val v = view(id)
        assertEquals(at(2026, 5, 1, 12, 30), v.nextDueAt)
        assertNull(v.reminderAt)
    }

    @Test
    fun snoozeChangesDeliveryButNotDueTime() {
        val id = service.createMedication(eightHours, FirstDose.Taken(at(2026, 5, 1, 4)))
        nowMs = at(2026, 5, 1, 12)
        val until = service.snooze(id, 10)
        assertEquals(nowMs + 10 * 60_000, until)
        assertEquals(at(2026, 5, 1, 12), view(id).nextDueAt)
        assertEquals(until, view(id).reminderAt)
    }

    @Test
    fun markDeliveredPreventsRepeatAlarmForSameDue() {
        val id = service.createMedication(eightHours, FirstDose.Taken(at(2026, 5, 1, 4)))
        nowMs = at(2026, 5, 1, 12)
        assertEquals(at(2026, 5, 1, 12), service.snapshot().medications.first().reminderAt)
        assertEquals(at(2026, 5, 1, 12), service.markDelivered(id))
        nowMs = at(2026, 5, 1, 13)
        assertNull(view(id).reminderAt)
    }

    @Test
    fun pauseCancelsReminderAndResumeRetainsOrReplansDueTime() {
        val id = service.createMedication(eightHours, FirstDose.Taken(at(2026, 5, 1, 8)))
        nowMs = at(2026, 5, 1, 10)
        service.pause(id)
        assertNull(view(id).reminderAt)
        assertEquals(MedStatus.PAUSED, view(id).medication.status)
        // Retain keeps the original due time.
        nowMs = at(2026, 5, 1, 11)
        service.resume(id, ResumePlan.RetainDueTime)
        assertEquals(at(2026, 5, 1, 16), view(id).nextDueAt)
        // A new plan replaces it.
        service.pause(id)
        service.resume(id, ResumePlan.NewPlan(at(2026, 5, 1, 13)))
        assertEquals(at(2026, 5, 1, 13), view(id).nextDueAt)
        // Pausing a paused medication is invalid.
        service.pause(id)
        assertEquals(
            ErrorCode.INVALID_STATE,
            assertThrows(DoseException::class.java) { service.pause(id) }.code,
        )
    }

    @Test
    fun completedTreatmentStopsRemindersAndRestartKeepsHistory() {
        val id = service.createMedication(
            eightHours.copy(durationDays = 2),
            FirstDose.Taken(at(2026, 5, 1, 8)),
        )
        nowMs = at(2026, 5, 3, 9)
        val v = view(id)
        assertTrue(v.completed)
        assertNull(v.reminderAt)
        assertEquals(
            ErrorCode.INVALID_STATE,
            assertThrows(DoseException::class.java) { service.resume(id, ResumePlan.RetainDueTime) }.code,
        )
        service.restart(id, at(2026, 5, 3, 10))
        val restarted = view(id)
        assertTrue(!restarted.completed)
        assertEquals(at(2026, 5, 3, 10), restarted.nextDueAt)
        assertEquals(1, store.listDoses(id).size)
        assertEquals(at(2026, 5, 5, 10), restarted.medication.endAt)
    }

    @Test
    fun archiveStopsRemindersAndKeepsHistory() {
        val id = service.createMedication(eightHours, FirstDose.Taken(at(2026, 5, 1, 8)))
        service.archive(id)
        assertEquals(MedStatus.ARCHIVED, view(id).medication.status)
        assertNull(view(id).reminderAt)
        assertEquals(1, store.listDoses(id).size)
    }

    @Test
    fun scheduleOnlyModeHasNoReminder() {
        val id = service.createMedication(eightHours.copy(reminderOn = false), FirstDose.Planned(at(2026, 5, 1, 14)))
        assertEquals(ReminderMode.SCHEDULE_ONLY, view(id).medication.mode)
        assertNull(view(id).reminderAt)
        assertEquals(at(2026, 5, 1, 14), view(id).nextDueAt)
    }

    @Test
    fun failedOperationRollsBackAllWrites() {
        val id = service.createMedication(eightHours, FirstDose.Taken(at(2026, 5, 1, 8)))
        val before = store.listDoses(id).size
        assertThrows(DoseException::class.java) {
            // Missing medication: nothing should be inserted.
            service.logDose(999, null, DoseSource.APP, "x")
        }
        assertEquals(before, store.listDoses(id).size)
    }

    @Test
    fun settingsValidateAndPersist() {
        assertEquals("dark", service.updateSetting(Settings.KEY_THEME, "dark").theme)
        assertEquals(
            ErrorCode.INVALID_SETTING,
            assertThrows(DoseException::class.java) { service.updateSetting(Settings.KEY_THEME, "sepia") }.code,
        )
        assertEquals(
            ErrorCode.INVALID_SETTING,
            assertThrows(DoseException::class.java) { service.updateSetting(Settings.KEY_SNOOZE, "0") }.code,
        )
        assertEquals(10, service.settings().snoozeMinutes)
    }

    @Test
    fun medicationsBelongToTheChosenProfileAndMoveBetweenProfiles() {
        val sara = service.createProfile("Sara", 2)
        val id = service.createMedication(eightHours.copy(profileId = sara), FirstDose.Taken(at(2026, 5, 1, 8)))
        assertEquals(sara, view(id).medication.profileId)
        service.updateMedication(id, eightHours, null)
        assertEquals(DEFAULT_PROFILE_ID, view(id).medication.profileId)
    }

    @Test
    fun medicationForMissingProfileIsRejected() {
        assertEquals(
            ErrorCode.NOT_FOUND,
            assertThrows(DoseException::class.java) {
                service.createMedication(eightHours.copy(profileId = 42), FirstDose.Taken(at(2026, 5, 1, 8)))
            }.code,
        )
    }

    @Test
    fun deletingAProfileRemovesItsMedicationsAndDoses() {
        val sara = service.createProfile("Sara", 2)
        val mine = service.createMedication(eightHours, FirstDose.Taken(at(2026, 5, 1, 8)))
        val hers = service.createMedication(eightHours.copy(profileId = sara), FirstDose.Taken(at(2026, 5, 1, 9)))
        assertEquals(listOf(hers), service.deleteProfile(sara))
        val snap = service.snapshot()
        assertEquals(listOf(mine), snap.medications.map { it.medication.id })
        assertEquals(listOf(mine), snap.doses.map { it.medicationId }.distinct())
        assertEquals(1, snap.profiles.size)
    }

    @Test
    fun theLastProfileCannotBeDeleted() {
        assertEquals(
            ErrorCode.INVALID_STATE,
            assertThrows(DoseException::class.java) { service.deleteProfile(DEFAULT_PROFILE_ID) }.code,
        )
    }

    @Test
    fun profileNamesAndColoursAreValidated() {
        for ((name, color) in listOf("  " to 0, "x".repeat(Limits.PROFILE_NAME_MAX + 1) to 0, "Ok" to 99)) {
            assertEquals(
                ErrorCode.INVALID_PROFILE,
                assertThrows(DoseException::class.java) { service.createProfile(name, color) }.code,
            )
        }
        val id = service.createProfile("  Sara ", 1)
        service.updateProfile(id, "Sarah", 4)
        assertEquals(Profile(id, "Sarah", 4, nowMs), service.listProfiles().last())
    }

    @Test
    fun restoreReplacesProfilesToo() {
        val sara = service.createProfile("Sara", 2)
        service.createMedication(eightHours.copy(profileId = sara), FirstDose.Taken(at(2026, 5, 1, 8)))
        val json = service.exportBackup()
        service.deleteProfile(sara)
        service.restore(BackupCodec.parse(json))
        val snap = service.snapshot()
        assertEquals(listOf("", "Sara"), snap.profiles.map { it.name })
        assertEquals(sara, snap.medications.single().medication.profileId)
    }

    @Test
    fun ownerLabelIsShownOnlyWithSeveralProfiles() {
        val one = service.listProfiles()
        assertNull(ownerLabel(one, DEFAULT_PROFILE_ID, "Me"))
        val sara = service.createProfile("Sara", 2)
        val two = service.listProfiles()
        assertEquals("Me", ownerLabel(two, DEFAULT_PROFILE_ID, "Me"))
        assertEquals("Sara", ownerLabel(two, sara, "Me"))
    }

    @Test
    fun profileTonesAreValidatedStoredAndFallBackToTheAppTone() {
        val sara = service.createProfile("Sara", 2, "content://media/internal/audio/media/42")
        assertEquals("content://media/internal/audio/media/42", service.listProfiles().last().tone)
        service.updateProfile(sara, "Sara", 2, null)
        assertNull(service.listProfiles().last().tone)
        for (bad in listOf("file:///x.mp3", "http://x/y", "")) {
            assertEquals(
                ErrorCode.INVALID_PROFILE,
                assertThrows(DoseException::class.java) { service.createProfile("Bad", 0, bad) }.code,
            )
        }
        service.createProfile("Silent", 1, Tone.SILENT)
        assertEquals(Tone.DEFAULT, service.settings().alarmTone)
        assertEquals(Tone.SILENT, service.updateSetting(Settings.KEY_TONE, Tone.SILENT).alarmTone)
        assertEquals(
            ErrorCode.INVALID_SETTING,
            assertThrows(DoseException::class.java) { service.updateSetting(Settings.KEY_TONE, "file:///x") }.code,
        )
    }

    @Test
    fun onlyCustomTonesCountAsInUse() {
        service.createProfile("A", 1, "content://t/1")
        service.createProfile("B", 2, Tone.SILENT)
        service.updateSetting(Settings.KEY_TONE, "content://t/2")
        assertEquals(setOf("content://t/1", "content://t/2"), usedTones(service.snapshot()))
    }

    @Test
    fun tonesSurviveBackupAndRestore() {
        val sara = service.createProfile("Sara", 2, "content://t/9")
        service.updateSetting(Settings.KEY_TONE, "content://t/7")
        val json = service.exportBackup()
        service.updateProfile(sara, "Sara", 2, null)
        service.updateSetting(Settings.KEY_TONE, Tone.DEFAULT)
        service.restore(BackupCodec.parse(json))
        assertEquals("content://t/9", service.listProfiles().first { it.id == sara }.tone)
        assertEquals("content://t/7", service.settings().alarmTone)
    }
}
