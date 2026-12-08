package com.amwolfstein.dose.domain

/**
 * Versioned local backup: medications, actual dose history and settings.
 *
 * Format (schemaVersion 2; version 1 files, which have no profiles, are still read and all their
 * medications go to the default profile), UTF-8 JSON:
 * {
 *   "format": "dose-backup", "schemaVersion": 1, "exportedAt": <epoch ms>,
 *   "settings": { "language": "en", "theme": "system", ... },
 *   "profiles": [ { "id", "name", "color", "createdAt", "tone" (optional) } ],
 *   "medications": [ { "id", "name", "dosage", "intervalMinutes", "planDueAt", "planSetAt",
 *                      "treatmentStartAt", "durationDays", "endAt", "mode", "status",
 *                      "pausedAt", "notifiedDueAt", "snoozeUntil", "createdAt", "updatedAt", "profileId" } ],
 *   "doses": [ { "id", "medicationId", "takenAt", "source", "requestId", "createdAt" } ]
 * }
 *
 * Restore validates the whole document before writing anything. Unknown top-level and
 * settings keys are ignored for forward compatibility. Unknown schema versions are refused.
 */
object BackupCodec {

    const val FORMAT = "dose-backup"
    const val SCHEMA_VERSION = 2
    const val MAX_MEDICATIONS = 2_000
    const val MAX_DOSES = 500_000
    private const val FUTURE_SLACK_MS = 60_000L

    class BackupException(val reason: Reason, val field: String? = null) : RuntimeException(reason.name) {
        enum class Reason { NOT_JSON, WRONG_FORMAT, UNSUPPORTED_VERSION, INVALID_FIELD, MISSING_FIELD, UNKNOWN_REFERENCE, DUPLICATE_ID, TOO_LARGE }
    }

    data class ParsedBackup(
        val exportedAt: Long,
        val medications: List<Medication>,
        val doses: List<DoseRecord>,
        val settings: Map<String, String>,
        val profiles: List<Profile> = listOf(Profile(DEFAULT_PROFILE_ID, "", 0, 0L)),
    ) {
        val medicationCount get() = medications.size
        val doseCount get() = doses.size
    }

    fun encode(
        profiles: List<Profile>,
        medications: List<Medication>,
        doses: List<DoseRecord>,
        settings: Map<String, String>,
        exportedAt: Long,
    ): String {
        val doc = linkedMapOf<String, Any?>(
            "format" to FORMAT,
            "schemaVersion" to SCHEMA_VERSION.toLong(),
            "exportedAt" to exportedAt,
            "settings" to LinkedHashMap(settings),
            "profiles" to profiles.map { p ->
                linkedMapOf<String, Any?>("id" to p.id, "name" to p.name, "color" to p.color.toLong(), "createdAt" to p.createdAt, "tone" to p.tone)
            },
            "medications" to medications.map { m ->
                linkedMapOf<String, Any?>(
                    "id" to m.id,
                    "name" to m.name,
                    "dosage" to m.dosage,
                    "intervalMinutes" to m.intervalMinutes.toLong(),
                    "planDueAt" to m.planDueAt,
                    "planSetAt" to m.planSetAt,
                    "treatmentStartAt" to m.treatmentStartAt,
                    "durationDays" to m.durationDays?.toLong(),
                    "endAt" to m.endAt,
                    "mode" to m.mode.name,
                    "status" to m.status.name,
                    "pausedAt" to m.pausedAt,
                    "notifiedDueAt" to m.notifiedDueAt,
                    "snoozeUntil" to m.snoozeUntil,
                    "createdAt" to m.createdAt,
                    "updatedAt" to m.updatedAt,
                    "profileId" to m.profileId,
                )
            },
            "doses" to doses.map { d ->
                linkedMapOf<String, Any?>(
                    "id" to d.id,
                    "medicationId" to d.medicationId,
                    "takenAt" to d.takenAt,
                    "source" to d.source.name,
                    "requestId" to d.requestId,
                    "createdAt" to d.createdAt,
                )
            },
        )
        return com.amwolfstein.dose.domain.Json.stringify(doc)
    }

    /** Parses and validates a backup document. Throws [BackupException] on any problem. */
    fun parse(text: String): ParsedBackup {
        val root = try {
            Json.parse(text)
        } catch (e: Json.ParseException) {
            throw BackupException(BackupException.Reason.NOT_JSON)
        }
        val obj = root as? Map<*, *> ?: throw BackupException(BackupException.Reason.NOT_JSON)

        if (obj["format"] != FORMAT) throw BackupException(BackupException.Reason.WRONG_FORMAT, "format")
        val version = obj["schemaVersion"] as? Long ?: throw BackupException(BackupException.Reason.MISSING_FIELD, "schemaVersion")
        if (version != 1L && version != SCHEMA_VERSION.toLong()) throw BackupException(BackupException.Reason.UNSUPPORTED_VERSION, "schemaVersion")
        val exportedAt = ts(obj["exportedAt"], "exportedAt", required = true)!!

        val settings = parseSettings(obj["settings"])

        val profiles = if (version == 1L) {
            listOf(Profile(DEFAULT_PROFILE_ID, "", 0, 0L))
        } else {
            val array = list(obj["profiles"], "profiles")
            if (array.isEmpty() || array.size > Limits.MAX_PROFILES) throw BackupException(BackupException.Reason.TOO_LARGE, "profiles")
            array.mapIndexed { i, raw -> parseProfile(raw, "profiles[$i]") }
        }
        requireUnique(profiles.map { it.id }, "profiles.id")
        val profileIds = profiles.map { it.id }.toSet()

        val medArray = list(obj["medications"], "medications")
        if (medArray.size > MAX_MEDICATIONS) throw BackupException(BackupException.Reason.TOO_LARGE, "medications")
        val medications = medArray.mapIndexed { i, raw -> parseMedication(raw, "medications[$i]", exportedAt, version) }
        for ((i, m) in medications.withIndex()) {
            if (m.profileId !in profileIds) throw BackupException(BackupException.Reason.UNKNOWN_REFERENCE, "medications[$i].profileId")
        }
        requireUnique(medications.map { it.id }, "medications.id")
        val medIds = medications.map { it.id }.toSet()

        val doseArray = list(obj["doses"], "doses")
        if (doseArray.size > MAX_DOSES) throw BackupException(BackupException.Reason.TOO_LARGE, "doses")
        val doses = doseArray.mapIndexed { i, raw -> parseDose(raw, "doses[$i]", exportedAt) }
        requireUnique(doses.map { it.id }, "doses.id")
        requireUnique(doses.mapNotNull { it.requestId }, "doses.requestId")
        for ((i, d) in doses.withIndex()) {
            if (d.medicationId !in medIds) throw BackupException(BackupException.Reason.UNKNOWN_REFERENCE, "doses[$i].medicationId")
        }

        return ParsedBackup(exportedAt, medications, doses, settings, profiles)
    }

    private fun parseSettings(raw: Any?): Map<String, String> {
        if (raw == null) return emptyMap()
        val map = raw as? Map<*, *> ?: throw BackupException(BackupException.Reason.INVALID_FIELD, "settings")
        val out = LinkedHashMap<String, String>()
        for ((k, v) in map) {
            val key = k as? String ?: continue
            if (key !in KNOWN_SETTINGS) continue
            val value = v as? String ?: throw BackupException(BackupException.Reason.INVALID_FIELD, "settings.$key")
            if (!validSetting(key, value)) throw BackupException(BackupException.Reason.INVALID_FIELD, "settings.$key")
            out[key] = value
        }
        return out
    }

    private fun validSetting(key: String, value: String): Boolean = when (key) {
        Settings.KEY_LANGUAGE -> value in Settings.LANGUAGES
        Settings.KEY_THEME -> value in Settings.THEMES
        Settings.KEY_SOUND, Settings.KEY_VIBRATION -> value == "true" || value == "false"
        Settings.KEY_SNOOZE -> value.toIntOrNull()?.let { it in Settings.SNOOZE_MIN..Settings.SNOOZE_MAX } == true
        Settings.KEY_TONE -> Tone.isValid(value)
        else -> false
    }

    private val KNOWN_SETTINGS = Settings().toMap().keys

    private fun parseProfile(raw: Any?, path: String): Profile {
        val o = obj(raw, path)
        val name = str(o["name"], "$path.name", required = true)!!.trim()
        if (name.length > Limits.PROFILE_NAME_MAX) throw BackupException(BackupException.Reason.INVALID_FIELD, "$path.name")
        val color = int(o["color"], "$path.color", 0, Limits.PROFILE_COLORS - 1)
            ?: throw BackupException(BackupException.Reason.MISSING_FIELD, "$path.color")
        val tone = str(o["tone"], "$path.tone", required = false)
        if (tone != null && !Tone.isValid(tone)) throw BackupException(BackupException.Reason.INVALID_FIELD, "$path.tone")
        return Profile(id(o["id"], "$path.id"), name, color, (o["createdAt"] as? Long)?.coerceAtLeast(0L) ?: 0L, tone)
    }

    private fun parseMedication(raw: Any?, path: String, exportedAt: Long, version: Long): Medication {
        val o = obj(raw, path)
        val name = str(o["name"], "$path.name", required = true)!!.trim()
        if (name.isEmpty() || name.length > Limits.NAME_MAX) throw BackupException(BackupException.Reason.INVALID_FIELD, "$path.name")
        val dosage = str(o["dosage"], "$path.dosage", required = false)?.trim()?.takeIf { it.isNotEmpty() }
        if (dosage != null && dosage.length > Limits.DOSAGE_MAX) throw BackupException(BackupException.Reason.INVALID_FIELD, "$path.dosage")
        val interval = int(o["intervalMinutes"], "$path.intervalMinutes", Limits.INTERVAL_MIN_MINUTES, Limits.INTERVAL_MAX_MINUTES)!!
        val durationDays = int(o["durationDays"], "$path.durationDays", Limits.DURATION_MIN_DAYS, Limits.DURATION_MAX_DAYS)
        val treatmentStart = ts(o["treatmentStartAt"], "$path.treatmentStartAt", required = true)!!
        val endAt = ts(o["endAt"], "$path.endAt", required = false)
        if (durationDays != null && endAt == null) throw BackupException(BackupException.Reason.INVALID_FIELD, "$path.endAt")
        if (endAt != null && endAt < treatmentStart) throw BackupException(BackupException.Reason.INVALID_FIELD, "$path.endAt")
        val mode = enum(o["mode"], "$path.mode", ReminderMode.entries)
        val status = enum(o["status"], "$path.status", MedStatus.entries)
        return Medication(
            id = id(o["id"], "$path.id"),
            name = name,
            dosage = dosage,
            intervalMinutes = interval,
            planDueAt = ts(o["planDueAt"], "$path.planDueAt", required = false),
            planSetAt = ts(o["planSetAt"], "$path.planSetAt", required = true)!!,
            treatmentStartAt = treatmentStart,
            durationDays = durationDays,
            endAt = endAt,
            mode = mode,
            status = status,
            pausedAt = ts(o["pausedAt"], "$path.pausedAt", required = false),
            notifiedDueAt = null,
            snoozeUntil = null,
            createdAt = ts(o["createdAt"], "$path.createdAt", required = true)!!,
            updatedAt = ts(o["updatedAt"], "$path.updatedAt", required = true)!!,
            profileId = if (version == 1L) DEFAULT_PROFILE_ID else id(o["profileId"], "$path.profileId"),
        ).also { if (it.createdAt > exportedAt + FUTURE_SLACK_MS) throw BackupException(BackupException.Reason.INVALID_FIELD, "$path.createdAt") }
    }

    private fun parseDose(raw: Any?, path: String, exportedAt: Long): DoseRecord {
        val o = obj(raw, path)
        val takenAt = ts(o["takenAt"], "$path.takenAt", required = true)!!
        if (takenAt > exportedAt + FUTURE_SLACK_MS) throw BackupException(BackupException.Reason.INVALID_FIELD, "$path.takenAt")
        val requestId = str(o["requestId"], "$path.requestId", required = false)
        if (requestId != null && requestId.length > 100) throw BackupException(BackupException.Reason.INVALID_FIELD, "$path.requestId")
        val source = enum(o["source"], "$path.source", DoseSource.entries)
        return DoseRecord(
            id = id(o["id"], "$path.id"),
            medicationId = id(o["medicationId"], "$path.medicationId"),
            takenAt = takenAt,
            source = source,
            requestId = requestId,
            createdAt = ts(o["createdAt"], "$path.createdAt", required = true)!!,
        )
    }

    private fun requireUnique(values: List<Any>, field: String) {
        if (values.toSet().size != values.size) throw BackupException(BackupException.Reason.DUPLICATE_ID, field)
    }

    private fun obj(raw: Any?, path: String): Map<*, *> =
        raw as? Map<*, *> ?: throw BackupException(BackupException.Reason.INVALID_FIELD, path)

    private fun list(raw: Any?, field: String): List<Any?> {
        if (raw == null) throw BackupException(BackupException.Reason.MISSING_FIELD, field)
        return raw as? List<Any?> ?: throw BackupException(BackupException.Reason.INVALID_FIELD, field)
    }

    private fun str(raw: Any?, field: String, required: Boolean): String? {
        if (raw == null) {
            if (required) throw BackupException(BackupException.Reason.MISSING_FIELD, field)
            return null
        }
        return raw as? String ?: throw BackupException(BackupException.Reason.INVALID_FIELD, field)
    }

    private fun int(raw: Any?, field: String, min: Int, max: Int): Int? {
        if (raw == null) return null
        val v = raw as? Long ?: throw BackupException(BackupException.Reason.INVALID_FIELD, field)
        if (v < min || v > max) throw BackupException(BackupException.Reason.INVALID_FIELD, field)
        return v.toInt()
    }

    private fun ts(raw: Any?, field: String, required: Boolean): Long? {
        if (raw == null) {
            if (required) throw BackupException(BackupException.Reason.MISSING_FIELD, field)
            return null
        }
        val v = raw as? Long ?: throw BackupException(BackupException.Reason.INVALID_FIELD, field)
        if (v < Limits.TIMESTAMP_MIN_MS || v > Limits.TIMESTAMP_MAX_MS) {
            throw BackupException(BackupException.Reason.INVALID_FIELD, field)
        }
        return v
    }

    private fun id(raw: Any?, field: String): Long {
        val v = raw as? Long ?: throw BackupException(BackupException.Reason.MISSING_FIELD, field)
        if (v <= 0) throw BackupException(BackupException.Reason.INVALID_FIELD, field)
        return v
    }

    private fun <E : Enum<E>> enum(raw: Any?, field: String, values: List<E>): E {
        val s = raw as? String ?: throw BackupException(BackupException.Reason.INVALID_FIELD, field)
        return values.firstOrNull { it.name == s } ?: throw BackupException(BackupException.Reason.INVALID_FIELD, field)
    }
}
