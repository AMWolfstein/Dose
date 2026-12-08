package com.amwolfstein.dose.domain

/** Test double with the same semantics as SqliteDoseStore: transactions roll back on failure. */
class InMemoryDoseStore : DoseStore {
    private var profiles = LinkedHashMap<Long, Profile>(mapOf(DEFAULT_PROFILE_ID to Profile(DEFAULT_PROFILE_ID, "", 0, 0L)))
    private var nextProfileId = 2L
    private var meds = LinkedHashMap<Long, Medication>()
    private var doses = LinkedHashMap<Long, DoseRecord>()
    private var settings = LinkedHashMap<String, String>()
    private var nextMedId = 1L
    private var nextDoseId = 1L

    override fun <T> inTransaction(block: () -> T): T {
        val savedProfiles = LinkedHashMap(profiles)
        val savedNextProfile = nextProfileId
        val savedMeds = LinkedHashMap(meds)
        val savedDoses = LinkedHashMap(doses)
        val savedSettings = LinkedHashMap(settings)
        val savedNextMed = nextMedId
        val savedNextDose = nextDoseId
        try {
            return block()
        } catch (t: Throwable) {
            profiles = savedProfiles
            nextProfileId = savedNextProfile
            meds = savedMeds
            doses = savedDoses
            settings = savedSettings
            nextMedId = savedNextMed
            nextDoseId = savedNextDose
            throw t
        }
    }

    override fun listProfiles(): List<Profile> = profiles.values.sortedBy { it.id }
    override fun getProfile(id: Long): Profile? = profiles[id]

    override fun insertProfile(profile: Profile): Long {
        val id = if (profile.id > 0) profile.id else nextProfileId
        if (profile.id <= 0) nextProfileId++ else nextProfileId = maxOf(nextProfileId, profile.id + 1)
        profiles[id] = profile.copy(id = id)
        return id
    }

    override fun updateProfile(profile: Profile) {
        check(profiles.containsKey(profile.id)) { "Profile ${profile.id} not found" }
        profiles[profile.id] = profile
    }

    override fun deleteProfile(id: Long) {
        val removed = meds.values.filter { it.profileId == id }.map { it.id }.toSet()
        meds.keys.removeAll(removed)
        doses.values.removeAll { it.medicationId in removed }
        profiles.remove(id)
    }

    override fun listMedications(): List<Medication> = meds.values.sortedBy { it.id }
    override fun getMedication(id: Long): Medication? = meds[id]

    override fun insertMedication(med: Medication): Long {
        val id = if (med.id > 0) med.id else nextMedId
        if (med.id <= 0) nextMedId++ else nextMedId = maxOf(nextMedId, med.id + 1)
        meds[id] = med.copy(id = id)
        return id
    }

    override fun updateMedication(med: Medication) {
        check(meds.containsKey(med.id)) { "Medication ${med.id} not found" }
        meds[med.id] = med
    }

    override fun deleteMedication(id: Long) {
        meds.remove(id)
        doses.values.removeAll { it.medicationId == id }
    }

    override fun listDoses(): List<DoseRecord> =
        doses.values.sortedWith(compareByDescending<DoseRecord> { it.takenAt }.thenByDescending { it.id })

    override fun listDoses(medicationId: Long): List<DoseRecord> =
        listDoses().filter { it.medicationId == medicationId }

    override fun getDose(id: Long): DoseRecord? = doses[id]
    override fun findDoseByRequestId(requestId: String): DoseRecord? = doses.values.firstOrNull { it.requestId == requestId }

    override fun latestTakenAt(medicationId: Long): Long? =
        doses.values.filter { it.medicationId == medicationId }.maxOfOrNull { it.takenAt }

    override fun doseWithin(medicationId: Long, takenAt: Long, windowMs: Long): DoseRecord? =
        doses.values.sortedBy { it.id }.firstOrNull {
            it.medicationId == medicationId && it.takenAt >= takenAt - windowMs && it.takenAt <= takenAt + windowMs
        }

    override fun insertDose(dose: DoseRecord): Long {
        val id = if (dose.id > 0) dose.id else nextDoseId
        if (dose.id <= 0) nextDoseId++ else nextDoseId = maxOf(nextDoseId, dose.id + 1)
        if (dose.requestId != null && findDoseByRequestId(dose.requestId) != null) {
            throw IllegalStateException("UNIQUE constraint: request_id")
        }
        doses[id] = dose.copy(id = id)
        return id
    }

    override fun updateDose(dose: DoseRecord) {
        check(doses.containsKey(dose.id)) { "Dose ${dose.id} not found" }
        doses[dose.id] = dose
    }

    override fun deleteDose(id: Long) {
        doses.remove(id)
    }

    override fun getSetting(key: String): String? = settings[key]
    override fun putSetting(key: String, value: String) {
        settings[key] = value
    }

    override fun allSettings(): Map<String, String> = LinkedHashMap(settings)

    override fun replaceAll(
        profiles: List<Profile>,
        meds: List<Medication>,
        doses: List<DoseRecord>,
        settings: Map<String, String>,
    ) {
        this.profiles = LinkedHashMap(profiles.associateBy { it.id })
        nextProfileId = (profiles.maxOfOrNull { it.id } ?: 0L) + 1
        this.meds = LinkedHashMap(meds.associateBy { it.id })
        this.doses = LinkedHashMap(doses.associateBy { it.id })
        this.settings = LinkedHashMap(settings)
        nextMedId = (meds.maxOfOrNull { it.id } ?: 0L) + 1
        nextDoseId = (doses.maxOfOrNull { it.id } ?: 0L) + 1
    }
}
