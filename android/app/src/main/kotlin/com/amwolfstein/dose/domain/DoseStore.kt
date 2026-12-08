package com.amwolfstein.dose.domain

/**
 * Persistence port for the domain. The production implementation is the native SQLite
 * repository (data/SqliteDoseStore.kt). It is the single authoritative store, read and
 * written by the Flutter bridge, alarm receivers, notification actions, widgets and
 * the backup code. Tests use an in-memory implementation with the same semantics.
 */
interface DoseStore {
    /** Runs [block] atomically. Throws roll back all writes made inside it. */
    fun <T> inTransaction(block: () -> T): T

    fun listProfiles(): List<Profile>
    fun getProfile(id: Long): Profile?
    /** Inserts and returns the id. A non-positive [Profile.id] lets the store assign one. */
    fun insertProfile(profile: Profile): Long
    fun updateProfile(profile: Profile)
    /** Deletes the profile together with its medications and their dose records. */
    fun deleteProfile(id: Long)

    fun listMedications(): List<Medication>
    fun getMedication(id: Long): Medication?
    /** Inserts and returns the id. A non-positive [Medication.id] lets the store assign one. */
    fun insertMedication(med: Medication): Long
    fun updateMedication(med: Medication)
    /** Deletes the medication and cascades to its dose records. */
    fun deleteMedication(id: Long)

    fun listDoses(): List<DoseRecord>
    fun listDoses(medicationId: Long): List<DoseRecord>
    fun getDose(id: Long): DoseRecord?
    fun findDoseByRequestId(requestId: String): DoseRecord?
    /** The most recent actual dose for the medication, or null. */
    fun latestTakenAt(medicationId: Long): Long?
    /** Any dose for the medication taken within [windowMs] of [takenAt]. */
    fun doseWithin(medicationId: Long, takenAt: Long, windowMs: Long): DoseRecord?
    /** Inserts and returns the id. A non-positive [DoseRecord.id] lets the store assign one. */
    fun insertDose(dose: DoseRecord): Long
    fun updateDose(dose: DoseRecord)
    fun deleteDose(id: Long)

    fun getSetting(key: String): String?
    fun putSetting(key: String, value: String)
    fun allSettings(): Map<String, String>

    /** Atomically replaces all profiles, medications, doses and settings, preserving the given ids. */
    fun replaceAll(
        profiles: List<Profile>,
        meds: List<Medication>,
        doses: List<DoseRecord>,
        settings: Map<String, String>,
    )
}
