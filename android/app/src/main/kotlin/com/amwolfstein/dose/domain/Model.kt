package com.amwolfstein.dose.domain

/**
 * Domain model. All timestamps are epoch milliseconds (UTC). Intervals are elapsed
 * durations in minutes. Local time is only applied when rendering in the UI, and
 * when computing treatment end dates in calendar days.
 */

enum class ReminderMode { ALARM, SCHEDULE_ONLY }

/** Stored lifecycle state. "Completed" is derived from [Medication.endAt] and the clock. */
enum class MedStatus { ACTIVE, PAUSED, ARCHIVED }

enum class DoseSource { APP, NOTIFICATION, WIDGET }

data class Medication(
    val id: Long,
    val name: String,
    val dosage: String?,
    val intervalMinutes: Int,
    /** Planned next dose (only meaningful while it is newer than the latest actual dose). */
    val planDueAt: Long?,
    /** When [planDueAt] was set. A dose logged before this does not override the plan. */
    val planSetAt: Long,
    /** Start of treatment = the first dose (actual or planned). */
    val treatmentStartAt: Long,
    val durationDays: Int?,
    /** Explicit end timestamp computed from [treatmentStartAt]. Null means ongoing. */
    val endAt: Long?,
    val mode: ReminderMode,
    val status: MedStatus,
    val pausedAt: Long?,
    /** The due instance for which a reminder has already been delivered. */
    val notifiedDueAt: Long?,
    /** When set, the reminder is delayed until this time. Does not move the due time. */
    val snoozeUntil: Long?,
    val createdAt: Long,
    val updatedAt: Long,
    /** The person this medication is for. Defaults to the first profile. */
    val profileId: Long = DEFAULT_PROFILE_ID,
)

/** Id of the profile that always exists first; existing data belongs to it. */
const val DEFAULT_PROFILE_ID = 1L

/**
 * A person whose medications are tracked on this device (you, a child, a partner...).
 * An empty [name] on the default profile is shown by the UI as the localized "Me".
 */
data class Profile(
    val id: Long,
    val name: String,
    /** Index into the UI's colour palette. */
    val color: Int,
    val createdAt: Long,
    /** Alarm tone for this person's reminders: a content:// URI, "silent", or null to use the app-wide tone. */
    val tone: String? = null,
)

/** Alarm tone values: "default" (the system alarm sound), "silent", or a content:// URI. */
object Tone {
    const val DEFAULT = "default"
    const val SILENT = "silent"
    const val URI_MAX = 500

    fun isValid(value: String): Boolean =
        value == DEFAULT || value == SILENT || (value.startsWith("content://") && value.length <= URI_MAX)
}

/**
 * Whose medication this is, for notifications and widgets. Null when there is only one profile
 * (the name would add nothing). [me] is the localized label for the default, unnamed profile.
 */
fun ownerLabel(profiles: List<Profile>, profileId: Long, me: String): String? {
    if (profiles.size < 2) return null
    val p = profiles.firstOrNull { it.id == profileId } ?: return null
    return p.name.ifEmpty { me }
}

/** Custom (content://) tones currently selected anywhere, so unused tone channels can be removed. */
fun usedTones(snapshot: Snapshot): Set<String> =
    (snapshot.profiles.mapNotNull { it.tone } + snapshot.settings.alarmTone)
        .filter { it != Tone.DEFAULT && it != Tone.SILENT }
        .toSet()

data class DoseRecord(
    val id: Long,
    val medicationId: Long,
    /** Actual time the dose was taken (UTC ms). */
    val takenAt: Long,
    val source: DoseSource,
    /** Idempotency key for notification/widget actions. Unique when present. */
    val requestId: String?,
    val createdAt: Long,
)

data class Settings(
    val language: String = "system",
    val theme: String = "system",
    val reminderSound: Boolean = true,
    val reminderVibration: Boolean = true,
    val snoozeMinutes: Int = 10,
    val alarmTone: String = Tone.DEFAULT,
) {
    fun toMap(): Map<String, String> = mapOf(
        KEY_LANGUAGE to language,
        KEY_THEME to theme,
        KEY_SOUND to reminderSound.toString(),
        KEY_VIBRATION to reminderVibration.toString(),
        KEY_SNOOZE to snoozeMinutes.toString(),
        KEY_TONE to alarmTone,
    )

    companion object {
        const val KEY_LANGUAGE = "language"
        const val KEY_THEME = "theme"
        const val KEY_SOUND = "reminder_sound"
        const val KEY_VIBRATION = "reminder_vibration"
        const val KEY_SNOOZE = "snooze_minutes"
        const val KEY_TONE = "alarm_tone"

        val LANGUAGES = setOf("system", "en", "ar")
        val THEMES = setOf("system", "light", "dark")
        const val SNOOZE_MIN = 1
        const val SNOOZE_MAX = 60

        fun fromMap(map: Map<String, String>): Settings {
            val d = Settings()
            return Settings(
                language = map[KEY_LANGUAGE]?.takeIf { it in LANGUAGES } ?: d.language,
                theme = map[KEY_THEME]?.takeIf { it in THEMES } ?: d.theme,
                reminderSound = map[KEY_SOUND]?.toBooleanStrictOrNull() ?: d.reminderSound,
                reminderVibration = map[KEY_VIBRATION]?.toBooleanStrictOrNull() ?: d.reminderVibration,
                snoozeMinutes = map[KEY_SNOOZE]?.toIntOrNull()?.takeIf { it in SNOOZE_MIN..SNOOZE_MAX }
                    ?: d.snoozeMinutes,
                alarmTone = map[KEY_TONE]?.takeIf { Tone.isValid(it) } ?: d.alarmTone,
            )
        }
    }
}

/** Input limits shared by the domain, UI validation and backup validation. */
object Limits {
    const val NAME_MAX = 80
    const val PROFILE_NAME_MAX = 40
    const val MAX_PROFILES = 20
    const val PROFILE_COLORS = 8
    const val DOSAGE_MAX = 60
    const val INTERVAL_MIN_MINUTES = 1
    const val INTERVAL_MAX_MINUTES = 30 * 24 * 60 // 30 days
    const val DURATION_MIN_DAYS = 1
    const val DURATION_MAX_DAYS = 3650
    /** A planned time up to this far in the past is accepted (a user picking "now" and saving a moment later). */
    const val PLAN_GRACE_MS = 120_000L
    /** Two actual-dose records closer than this are treated as the same tap. */
    const val DUPLICATE_WINDOW_MS = 60_000L
    /** Earliest year accepted for stored timestamps (2000-01-01 UTC) and latest (2100-01-01 UTC). */
    const val TIMESTAMP_MIN_MS = 946_684_800_000L
    const val TIMESTAMP_MAX_MS = 4_102_444_800_000L
}

/** Medication as presented to the UI and widgets, with schedule values resolved. */
data class MedicationView(
    val medication: Medication,
    val latestTakenAt: Long?,
    val nextDueAt: Long?,
    /** When the next reminder will fire, or null if none is scheduled. */
    val reminderAt: Long?,
    val completed: Boolean,
)

data class Snapshot(
    val now: Long,
    val medications: List<MedicationView>,
    val doses: List<DoseRecord>,
    val settings: Settings,
    val profiles: List<Profile> = emptyList(),
)
