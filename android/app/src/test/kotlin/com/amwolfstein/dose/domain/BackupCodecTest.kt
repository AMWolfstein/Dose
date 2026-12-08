package com.amwolfstein.dose.domain

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Test

class BackupCodecTest {

    private val exportedAt = 1_800_000_000_000L

    private fun med(id: Long = 1, name: String = "Med A") = Medication(
        id = id,
        name = name,
        dosage = "10 mg",
        intervalMinutes = 480,
        planDueAt = null,
        planSetAt = exportedAt - 1_000_000,
        treatmentStartAt = exportedAt - 900_000,
        durationDays = 7,
        endAt = exportedAt + 7 * 86_400_000L,
        mode = ReminderMode.ALARM,
        status = MedStatus.ACTIVE,
        pausedAt = null,
        notifiedDueAt = 123,
        snoozeUntil = 456,
        createdAt = exportedAt - 1_000_000,
        updatedAt = exportedAt - 500_000,
    )

    private fun dose(id: Long, medId: Long = 1, requestId: String? = null) = DoseRecord(
        id = id,
        medicationId = medId,
        takenAt = exportedAt - 100_000 * id,
        source = DoseSource.NOTIFICATION,
        requestId = requestId,
        createdAt = exportedAt - 100_000 * id,
    )

    private fun encode(
        meds: List<Medication> = listOf(med()),
        doses: List<DoseRecord> = listOf(dose(1), dose(2)),
        settings: Map<String, String> = Settings().toMap(),
        profiles: List<Profile> = listOf(Profile(DEFAULT_PROFILE_ID, "", 0, 0L)),
    ) = BackupCodec.encode(profiles, meds, doses, settings, exportedAt)

    private fun reasonOf(text: String): BackupCodec.BackupException.Reason =
        assertThrows(BackupCodec.BackupException::class.java) { BackupCodec.parse(text) }.reason

    @Test
    fun roundTripPreservesDataAndDropsTransientAlertState() {
        val parsed = BackupCodec.parse(encode(doses = listOf(dose(1, requestId = "r-1"), dose(2))))
        assertEquals(exportedAt, parsed.exportedAt)
        assertEquals(1, parsed.medicationCount)
        assertEquals(2, parsed.doseCount)
        val m = parsed.medications.single()
        assertEquals(med().copy(notifiedDueAt = null, snoozeUntil = null), m)
        assertEquals("r-1", parsed.doses.first { it.id == 1L }.requestId)
        assertNull(parsed.doses.first { it.id == 2L }.requestId)
        assertEquals(Settings().toMap(), parsed.settings)
    }

    @Test
    fun settingsRoundTrip() {
        val settings = Settings(language = "ar", theme = "dark", snoozeMinutes = 15).toMap()
        assertEquals(settings, BackupCodec.parse(encode(settings = settings)).settings)
    }

    @Test
    fun emptyBackupIsValid() {
        val parsed = BackupCodec.parse(encode(meds = emptyList(), doses = emptyList()))
        assertEquals(0, parsed.medicationCount)
        assertEquals(0, parsed.doseCount)
    }

    @Test
    fun rejectsNonJson() {
        assertEquals(BackupCodec.BackupException.Reason.NOT_JSON, reasonOf("not json at all"))
        assertEquals(BackupCodec.BackupException.Reason.NOT_JSON, reasonOf("[1,2,3]"))
        assertEquals(BackupCodec.BackupException.Reason.NOT_JSON, reasonOf(""))
    }

    @Test
    fun rejectsWrongFormat() {
        assertEquals(BackupCodec.BackupException.Reason.WRONG_FORMAT, reasonOf("""{"format":"other","schemaVersion":1}"""))
    }

    @Test
    fun rejectsNewerSchemaVersion() {
        val text = encode().replace("\"schemaVersion\":2", "\"schemaVersion\":99")
        assertEquals(BackupCodec.BackupException.Reason.UNSUPPORTED_VERSION, reasonOf(text))
    }

    @Test
    fun rejectsDoseForUnknownMedication() {
        val text = encode(doses = listOf(dose(1, medId = 99)))
        assertEquals(BackupCodec.BackupException.Reason.UNKNOWN_REFERENCE, reasonOf(text))
    }

    @Test
    fun rejectsDuplicateIds() {
        assertEquals(
            BackupCodec.BackupException.Reason.DUPLICATE_ID,
            reasonOf(encode(meds = listOf(med(1), med(1, "Other")))),
        )
        assertEquals(
            BackupCodec.BackupException.Reason.DUPLICATE_ID,
            reasonOf(encode(doses = listOf(dose(1), dose(1)))),
        )
    }

    @Test
    fun rejectsInvalidMedicationFields() {
        assertEquals(BackupCodec.BackupException.Reason.INVALID_FIELD, reasonOf(encode(meds = listOf(med(name = "   ")))))
        assertEquals(
            BackupCodec.BackupException.Reason.INVALID_FIELD,
            reasonOf(encode(meds = listOf(med(name = "x".repeat(Limits.NAME_MAX + 1))))),
        )
        assertEquals(
            BackupCodec.BackupException.Reason.INVALID_FIELD,
            reasonOf(encode(meds = listOf(med().copy(intervalMinutes = 0)))),
        )
    }

    @Test
    fun rejectsDosesTakenInTheFutureOfTheExport() {
        val future = dose(1).copy(takenAt = exportedAt + 10 * 60_000)
        assertEquals(BackupCodec.BackupException.Reason.INVALID_FIELD, reasonOf(encode(doses = listOf(future))))
    }

    @Test
    fun rejectsInvalidSettingValues() {
        val text = encode().replace("\"theme\":\"system\"", "\"theme\":\"neon\"")
        assertEquals(BackupCodec.BackupException.Reason.INVALID_FIELD, reasonOf(text))
    }

    @Test
    fun ignoresUnknownTopLevelAndSettingsKeys() {
        val text = encode().replaceFirst("{", "{\"futureField\":{\"a\":1},").replace("\"settings\":{", "\"settings\":{\"newSetting\":\"x\",")
        assertEquals(1, BackupCodec.parse(text).medicationCount)
    }

    @Test
    fun missingRequiredFieldIsReported() {
        val text = encode().replace("\"exportedAt\":$exportedAt,", "")
        assertEquals(BackupCodec.BackupException.Reason.MISSING_FIELD, reasonOf(text))
    }

    @Test
    fun profilesRoundTripAndMedicationsKeepTheirOwner() {
        val profiles = listOf(Profile(1, "", 0, 0L), Profile(2, "Sara", 3, 5L))
        val parsed = BackupCodec.parse(encode(meds = listOf(med(1).copy(profileId = 2)), profiles = profiles))
        assertEquals(profiles, parsed.profiles)
        assertEquals(2L, parsed.medications.single().profileId)
    }

    @Test
    fun versionOneBackupsGoToTheDefaultProfile() {
        val text = encode()
            .replace("\"schemaVersion\":2", "\"schemaVersion\":1")
            .replace(Regex("\"profiles\":\\[.*?\\],"), "")
            .replace(",\"profileId\":1", "")
        val parsed = BackupCodec.parse(text)
        assertEquals(listOf(DEFAULT_PROFILE_ID), parsed.profiles.map { it.id })
        assertEquals(DEFAULT_PROFILE_ID, parsed.medications.single().profileId)
    }

    @Test
    fun medicationOfUnknownProfileIsRefused() {
        assertEquals(
            BackupCodec.BackupException.Reason.UNKNOWN_REFERENCE,
            reasonOf(encode(meds = listOf(med(1).copy(profileId = 7)))),
        )
    }
}
