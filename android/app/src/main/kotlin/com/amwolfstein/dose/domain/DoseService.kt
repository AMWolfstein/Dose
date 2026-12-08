package com.amwolfstein.dose.domain

import java.time.ZoneId

/** Error codes returned across the bridge. The Flutter side maps them to localized text. */
enum class ErrorCode {
    NOT_FOUND,
    INVALID_NAME,
    INVALID_PROFILE,
    INVALID_DOSAGE,
    INVALID_INTERVAL,
    INVALID_DURATION,
    FUTURE_DOSE_TIME,
    PLAN_IN_PAST,
    INVALID_STATE,
    INVALID_SETTING,
    INVALID_TIMESTAMP,
    /** The action refers to a due instance that is no longer current. */
    STALE,
}

class DoseException(val code: ErrorCode) : RuntimeException(code.name)

/** Source of "now". Injected so the rules are deterministic under test. */
fun interface Clock {
    fun nowMs(): Long

    companion object {
        val SYSTEM = Clock { System.currentTimeMillis() }
    }
}

sealed class FirstDose {
    /** Already taken at [at]. Creates a real dose record. */
    data class Taken(val at: Long) : FirstDose()

    /** Planned for [at]. No dose record is created. */
    data class Planned(val at: Long) : FirstDose()
}

/** Fields shared by creating and editing a medication. */
data class MedicationFields(
    val name: String,
    val dosage: String?,
    val intervalMinutes: Int,
    val durationDays: Int?,
    val reminderOn: Boolean,
    val profileId: Long = DEFAULT_PROFILE_ID,
) {
    /** Trimmed name, and a blank dosage stored as null. */
    fun normalized(): MedicationFields = copy(
        name = name.trim(),
        dosage = dosage?.trim()?.takeIf { it.isNotEmpty() },
    )
}

data class SchedulePreview(val nextDueAt: Long?, val endAt: Long?)

sealed class LogResult {
    data class Recorded(val dose: DoseRecord) : LogResult()

    /** The same action was already applied (idempotent retry or a rapid double tap). */
    data class Duplicate(val dose: DoseRecord) : LogResult()

    /** The schedule changed since the action was offered. Nothing was recorded. */
    data class Stale(val currentDueAt: Long?) : LogResult()

    /** Unusually early manual dose. The caller must confirm and retry with confirmEarly. */
    data class NeedsConfirmation(val dueAt: Long) : LogResult()
}

/** Resume choice for a paused or archived medication. */
sealed class ResumePlan {
    /** Keep the existing due time (it may already be overdue). */
    object RetainDueTime : ResumePlan()

    /** Establish a new first-dose plan at [at]. */
    data class NewPlan(val at: Long) : ResumePlan()
}

/**
 * The single transactional domain entry point. Every app action, notification action,
 * widget action, alarm and backup restore goes through this class. Each method runs
 * inside one store transaction, so partial writes are rolled back on failure.
 *
 * The caller is responsible for reconciling alarms and widgets after a successful call.
 */
class DoseService(
    private val store: DoseStore,
    private val clock: Clock = Clock.SYSTEM,
    private val zone: () -> ZoneId = { ZoneId.systemDefault() },
) {

    fun snapshot(): Snapshot {
        val now = clock.nowMs()
        val doses = store.listDoses()
        val latest = HashMap<Long, Long>()
        for (d in doses) {
            val cur = latest[d.medicationId]
            if (cur == null || d.takenAt > cur) latest[d.medicationId] = d.takenAt
        }
        val views = store.listMedications().map { med ->
            val last = latest[med.id]
            MedicationView(
                medication = med,
                latestTakenAt = last,
                nextDueAt = Schedule.nextDueAt(med, last),
                reminderAt = Schedule.reminderTarget(med, last, now),
                completed = Schedule.isCompleted(med, now),
            )
        }
        return Snapshot(now, views, doses, settings(), store.listProfiles())
    }

    fun previewSchedule(fields: MedicationFields, firstDose: FirstDose?): SchedulePreview {
        val start = firstDose?.let { if (it is FirstDose.Taken) it.at else (it as FirstDose.Planned).at }
        val due = when (firstDose) {
            null -> null
            is FirstDose.Taken -> firstDose.at + fields.intervalMinutes * Schedule.MINUTE_MS
            is FirstDose.Planned -> firstDose.at
        }
        val end = if (start != null && fields.durationDays != null) {
            Schedule.treatmentEnd(start, fields.durationDays, zone())
        } else {
            null
        }
        return SchedulePreview(due, end)
    }

    fun createMedication(input: MedicationFields, firstDose: FirstDose): Long {
        val now = clock.nowMs()
        val fields = input.normalized()
        validateFields(fields)
        val at = when (firstDose) {
            is FirstDose.Taken -> {
                requireTimestamp(firstDose.at)
                if (firstDose.at > now) throw DoseException(ErrorCode.FUTURE_DOSE_TIME)
                firstDose.at
            }
            is FirstDose.Planned -> {
                requireTimestamp(firstDose.at)
                if (firstDose.at < now - Limits.PLAN_GRACE_MS) throw DoseException(ErrorCode.PLAN_IN_PAST)
                firstDose.at
            }
        }
        val plan = (firstDose as? FirstDose.Planned)?.at
        return store.inTransaction {
            if (store.getProfile(fields.profileId) == null) throw DoseException(ErrorCode.NOT_FOUND)
            val id = store.insertMedication(
                Medication(
                    id = 0,
                    name = fields.name,
                    dosage = fields.dosage,
                    intervalMinutes = fields.intervalMinutes,
                    planDueAt = plan,
                    planSetAt = now,
                    treatmentStartAt = at,
                    durationDays = fields.durationDays,
                    endAt = fields.durationDays?.let { Schedule.treatmentEnd(at, it, zone()) },
                    mode = if (fields.reminderOn) ReminderMode.ALARM else ReminderMode.SCHEDULE_ONLY,
                    status = MedStatus.ACTIVE,
                    pausedAt = null,
                    notifiedDueAt = null,
                    snoozeUntil = null,
                    createdAt = now,
                    updatedAt = now,
                    profileId = fields.profileId,
                ),
            )
            if (firstDose is FirstDose.Taken) {
                store.insertDose(DoseRecord(0, id, firstDose.at, DoseSource.APP, null, now))
            }
            id
        }
    }

    /**
     * Edits the descriptive fields and schedule settings. [newPlanAt] optionally
     * replaces the planned next dose (only applies while no newer actual dose exists).
     */
    fun updateMedication(id: Long, input: MedicationFields, newPlanAt: Long?) {
        val now = clock.nowMs()
        val fields = input.normalized()
        validateFields(fields)
        if (newPlanAt != null) {
            requireTimestamp(newPlanAt)
            if (newPlanAt < now - Limits.PLAN_GRACE_MS) throw DoseException(ErrorCode.PLAN_IN_PAST)
        }
        store.inTransaction {
            val med = store.getMedication(id) ?: throw DoseException(ErrorCode.NOT_FOUND)
            if (store.getProfile(fields.profileId) == null) throw DoseException(ErrorCode.NOT_FOUND)
            val endAt = fields.durationDays?.let { Schedule.treatmentEnd(med.treatmentStartAt, it, zone()) }
            store.updateMedication(
                med.copy(
                    name = fields.name,
                    dosage = fields.dosage,
                    intervalMinutes = fields.intervalMinutes,
                    durationDays = fields.durationDays,
                    endAt = endAt,
                    mode = if (fields.reminderOn) ReminderMode.ALARM else ReminderMode.SCHEDULE_ONLY,
                    planDueAt = newPlanAt ?: med.planDueAt,
                    planSetAt = if (newPlanAt != null) now else med.planSetAt,
                    updatedAt = now,
                    profileId = fields.profileId,
                ),
            )
        }
    }

    // --- profiles ----------------------------------------------------------------

    fun listProfiles(): List<Profile> = store.listProfiles()

    fun createProfile(name: String, color: Int, tone: String? = null): Long {
        val clean = validProfile(name, color, tone)
        return store.inTransaction {
            if (store.listProfiles().size >= Limits.MAX_PROFILES) throw DoseException(ErrorCode.INVALID_STATE)
            store.insertProfile(Profile(0, clean, color, clock.nowMs(), tone))
        }
    }

    fun updateProfile(id: Long, name: String, color: Int, tone: String? = null) {
        val clean = validProfile(name, color, tone)
        store.inTransaction {
            val profile = store.getProfile(id) ?: throw DoseException(ErrorCode.NOT_FOUND)
            store.updateProfile(profile.copy(name = clean, color = color, tone = tone))
        }
    }

    /**
     * Deletes a profile with all its medications and dose history. The last profile cannot be
     * deleted. Returns the ids of the removed medications so the caller can cancel their alerts.
     */
    fun deleteProfile(id: Long): List<Long> = store.inTransaction {
        store.getProfile(id) ?: throw DoseException(ErrorCode.NOT_FOUND)
        if (store.listProfiles().size <= 1) throw DoseException(ErrorCode.INVALID_STATE)
        val removed = store.listMedications().filter { it.profileId == id }.map { it.id }
        store.deleteProfile(id)
        removed
    }

    private fun validProfile(name: String, color: Int, tone: String?): String {
        if (tone != null && !Tone.isValid(tone)) throw DoseException(ErrorCode.INVALID_PROFILE)
        val clean = name.trim()
        if (clean.isEmpty() || clean.length > Limits.PROFILE_NAME_MAX) throw DoseException(ErrorCode.INVALID_PROFILE)
        if (color !in 0 until Limits.PROFILE_COLORS) throw DoseException(ErrorCode.INVALID_PROFILE)
        return clean
    }

    fun pause(id: Long) {
        val now = clock.nowMs()
        store.inTransaction {
            val med = requireMed(id)
            if (med.status != MedStatus.ACTIVE) throw DoseException(ErrorCode.INVALID_STATE)
            store.updateMedication(med.copy(status = MedStatus.PAUSED, pausedAt = now, snoozeUntil = null, updatedAt = now))
        }
    }

    fun archive(id: Long) {
        val now = clock.nowMs()
        store.inTransaction {
            val med = requireMed(id)
            if (med.status == MedStatus.ARCHIVED) throw DoseException(ErrorCode.INVALID_STATE)
            store.updateMedication(med.copy(status = MedStatus.ARCHIVED, snoozeUntil = null, updatedAt = now))
        }
    }

    /** Resumes a paused or archived medication. Completed treatments must be restarted. */
    fun resume(id: Long, plan: ResumePlan) {
        val now = clock.nowMs()
        store.inTransaction {
            val med = requireMed(id)
            if (med.status == MedStatus.ACTIVE) throw DoseException(ErrorCode.INVALID_STATE)
            if (Schedule.isCompleted(med, now)) throw DoseException(ErrorCode.INVALID_STATE)
            val updated = when (plan) {
                ResumePlan.RetainDueTime -> med
                is ResumePlan.NewPlan -> {
                    requireTimestamp(plan.at)
                    if (plan.at < now - Limits.PLAN_GRACE_MS) throw DoseException(ErrorCode.PLAN_IN_PAST)
                    med.copy(planDueAt = plan.at, planSetAt = now)
                }
            }
            store.updateMedication(updated.copy(status = MedStatus.ACTIVE, pausedAt = null, snoozeUntil = null, updatedAt = now))
        }
    }

    /**
     * Starts a new treatment period for a completed (or any) medication. Dose history is
     * kept. The first dose is planned at [planAt], and the end is recalculated from it.
     */
    fun restart(id: Long, planAt: Long) {
        val now = clock.nowMs()
        requireTimestamp(planAt)
        if (planAt < now - Limits.PLAN_GRACE_MS) throw DoseException(ErrorCode.PLAN_IN_PAST)
        store.inTransaction {
            val med = requireMed(id)
            store.updateMedication(
                med.copy(
                    status = MedStatus.ACTIVE,
                    pausedAt = null,
                    snoozeUntil = null,
                    planDueAt = planAt,
                    planSetAt = now,
                    treatmentStartAt = planAt,
                    endAt = med.durationDays?.let { Schedule.treatmentEnd(planAt, it, zone()) },
                    updatedAt = now,
                ),
            )
        }
    }

    /**
     * Delays the next reminder by [minutes]. This changes delivery only. The due time and
     * the dose record are untouched. Returns the time the reminder will fire.
     */
    fun snooze(id: Long, minutes: Int, expectedDueAt: Long? = null): Long {
        val now = clock.nowMs()
        if (minutes !in Settings.SNOOZE_MIN..Settings.SNOOZE_MAX) throw DoseException(ErrorCode.INVALID_SETTING)
        return store.inTransaction {
            val med = requireMed(id)
            if (med.status != MedStatus.ACTIVE || med.mode != ReminderMode.ALARM) throw DoseException(ErrorCode.INVALID_STATE)
            val due = Schedule.nextDueAt(med, store.latestTakenAt(id))
            if (expectedDueAt != null && due != expectedDueAt) throw DoseException(ErrorCode.STALE)
            val until = now + minutes * Schedule.MINUTE_MS
            store.updateMedication(med.copy(snoozeUntil = until, updatedAt = now))
            until
        }
    }

    /**
     * Records that the reminder for the current due instance was delivered, so it isn't
     * repeated. Returns that due instance, or null if there is none.
     */
    fun markDelivered(id: Long): Long? = store.inTransaction {
        val med = store.getMedication(id) ?: return@inTransaction null
        val due = Schedule.nextDueAt(med, store.latestTakenAt(id)) ?: return@inTransaction null
        store.updateMedication(med.copy(notifiedDueAt = due, snoozeUntil = null, updatedAt = clock.nowMs()))
        due
    }

    /** Permanently deletes the medication and its history. Returns the id for alarm cleanup. */
    fun delete(id: Long): Long {
        store.inTransaction {
            requireMed(id)
            store.deleteMedication(id)
        }
        return id
    }

    /**
     * Records an actual dose.
     *
     * [takenAt] null means now. Future times are rejected. An action carrying
     * [expectedDueAt] that no longer matches the schedule is Stale. A request id or a
     * near-identical dose is a Duplicate. Early manual doses need [confirmEarly].
     */
    fun logDose(
        medicationId: Long,
        takenAt: Long?,
        source: DoseSource,
        requestId: String?,
        confirmEarly: Boolean = false,
        expectedDueAt: Long? = null,
    ): LogResult {
        val now = clock.nowMs()
        val at = takenAt ?: now
        requireTimestamp(at)
        if (at > now) throw DoseException(ErrorCode.FUTURE_DOSE_TIME)
        return store.inTransaction {
            val med = requireMed(medicationId)
            if (med.status != MedStatus.ACTIVE) throw DoseException(ErrorCode.INVALID_STATE)

            val existing = requestId?.let { store.findDoseByRequestId(it) }
            if (existing != null) return@inTransaction LogResult.Duplicate(existing)

            val latest = store.latestTakenAt(medicationId)
            val due = Schedule.nextDueAt(med, latest)
            if (expectedDueAt != null && due != expectedDueAt) return@inTransaction LogResult.Stale(due)

            val near = store.doseWithin(medicationId, at, Limits.DUPLICATE_WINDOW_MS)
            if (near != null) return@inTransaction LogResult.Duplicate(near)

            if (!confirmEarly && Schedule.isUnusuallyEarly(med, latest, at)) {
                return@inTransaction LogResult.NeedsConfirmation(due ?: at)
            }

            val id = store.insertDose(DoseRecord(0, medicationId, at, source, requestId, now))
            val dose = DoseRecord(id, medicationId, at, source, requestId, now)
            resyncAlertState(med.id, now)
            LogResult.Recorded(dose)
        }
    }

    /**
     * Corrects the time of an existing dose. Historical edits can't move the due time
     * backward beyond what the remaining records imply, because the due time is always
     * derived from the latest remaining dose.
     */
    fun updateDoseTime(doseId: Long, takenAt: Long) {
        val now = clock.nowMs()
        requireTimestamp(takenAt)
        if (takenAt > now) throw DoseException(ErrorCode.FUTURE_DOSE_TIME)
        store.inTransaction {
            val dose = store.getDose(doseId) ?: throw DoseException(ErrorCode.NOT_FOUND)
            val near = store.doseWithin(dose.medicationId, takenAt, Limits.DUPLICATE_WINDOW_MS)
            if (near != null && near.id != doseId) throw DoseException(ErrorCode.INVALID_STATE)
            store.updateDose(dose.copy(takenAt = takenAt))
            resyncAlertState(dose.medicationId, now)
        }
    }

    /** Removes a dose. Returns its medication id. Schedule recomputes from the remaining records. */
    fun deleteDose(doseId: Long): Long {
        val now = clock.nowMs()
        return store.inTransaction {
            val dose = store.getDose(doseId) ?: throw DoseException(ErrorCode.NOT_FOUND)
            store.deleteDose(doseId)
            resyncAlertState(dose.medicationId, now)
            dose.medicationId
        }
    }

    /** Serializes all medications, dose history and settings to the backup format. */
    fun exportBackup(): String = BackupCodec.encode(
        profiles = store.listProfiles(),
        medications = store.listMedications(),
        doses = store.listDoses(),
        settings = store.allSettings(),
        exportedAt = clock.nowMs(),
    )

    /**
     * Replaces all local data with a validated backup, atomically. Alert state is
     * rebuilt, so restored overdue doses are not announced again as new alarms.
     */
    fun restore(backup: BackupCodec.ParsedBackup) {
        val now = clock.nowMs()
        store.inTransaction {
            store.replaceAll(backup.profiles, backup.medications, backup.doses, backup.settings)
            for (med in store.listMedications()) resyncAlertState(med.id, now)
        }
    }

    fun settings(): Settings = Settings.fromMap(store.allSettings())

    /** Validates and stores one setting. Returns the resulting typed settings. */
    fun updateSetting(key: String, value: String): Settings {
        val allowed = when (key) {
            Settings.KEY_LANGUAGE -> value in Settings.LANGUAGES
            Settings.KEY_THEME -> value in Settings.THEMES
            Settings.KEY_SOUND, Settings.KEY_VIBRATION -> value == "true" || value == "false"
            Settings.KEY_SNOOZE -> value.toIntOrNull()?.let { it in Settings.SNOOZE_MIN..Settings.SNOOZE_MAX } == true
            Settings.KEY_TONE -> Tone.isValid(value)
            else -> false
        }
        if (!allowed) throw DoseException(ErrorCode.INVALID_SETTING)
        store.putSetting(key, value)
        return settings()
    }

    // --- internals -----------------------------------------------------------------

    /**
     * After a dose change, keeps the alert state consistent. If the recomputed due time is
     * already past, it is marked alerted, so correcting history never triggers a surprise
     * alarm. Future due times remain unalerted. Snooze is cleared.
     */
    private fun resyncAlertState(medId: Long, now: Long) {
        val med = store.getMedication(medId) ?: return
        val due = Schedule.nextDueAt(med, store.latestTakenAt(medId))
        store.updateMedication(
            med.copy(
                notifiedDueAt = if (due != null && due <= now) due else null,
                snoozeUntil = null,
                updatedAt = now,
            ),
        )
    }

    private fun requireMed(id: Long): Medication =
        store.getMedication(id) ?: throw DoseException(ErrorCode.NOT_FOUND)

    private fun requireTimestamp(ms: Long) {
        if (ms < Limits.TIMESTAMP_MIN_MS || ms > Limits.TIMESTAMP_MAX_MS) {
            throw DoseException(ErrorCode.INVALID_TIMESTAMP)
        }
    }

    private fun validateFields(f: MedicationFields) {
        val name = f.name.trim()
        if (name.isEmpty() || name.length > Limits.NAME_MAX) throw DoseException(ErrorCode.INVALID_NAME)
        f.dosage?.let { if (it.trim().length > Limits.DOSAGE_MAX) throw DoseException(ErrorCode.INVALID_DOSAGE) }
        if (f.intervalMinutes !in Limits.INTERVAL_MIN_MINUTES..Limits.INTERVAL_MAX_MINUTES) {
            throw DoseException(ErrorCode.INVALID_INTERVAL)
        }
        f.durationDays?.let {
            if (it !in Limits.DURATION_MIN_DAYS..Limits.DURATION_MAX_DAYS) throw DoseException(ErrorCode.INVALID_DURATION)
        }
    }
}
