package com.amwolfstein.dose.data

import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import com.amwolfstein.dose.domain.DoseRecord
import com.amwolfstein.dose.domain.DoseSource
import com.amwolfstein.dose.domain.DoseStore
import com.amwolfstein.dose.domain.MedStatus
import com.amwolfstein.dose.domain.DEFAULT_PROFILE_ID
import com.amwolfstein.dose.domain.Profile
import com.amwolfstein.dose.domain.Medication
import com.amwolfstein.dose.domain.ReminderMode

/**
 * Authoritative local store: one SQLite database (WAL mode, foreign keys on) accessed
 * only from native code. Flutter, alarm receivers, notification actions, widgets and
 * the backup code all reach it through DoseService, so there is no second copy of the data.
 *
 * Thread safety: DoseService serializes all calls on one executor (see DoseContainer).
 */
class SqliteDoseStore private constructor(private val db: SQLiteDatabase) : DoseStore {

    companion object {
        private const val DB_NAME = "dose.db"
        private const val DB_VERSION = 3

        fun open(context: Context): SqliteDoseStore {
            val helper = Helper(context.applicationContext)
            return SqliteDoseStore(helper.writableDatabase)
        }

        private class Helper(context: Context) : SQLiteOpenHelper(context, DB_NAME, null, DB_VERSION) {
            override fun onConfigure(db: SQLiteDatabase) {
                db.setForeignKeyConstraintsEnabled(true)
                db.enableWriteAheadLogging()
            }

            override fun onCreate(db: SQLiteDatabase) {
                createProfiles(db)
                db.execSQL(
                    """
                    CREATE TABLE medications (
                        id INTEGER PRIMARY KEY AUTOINCREMENT,
                        name TEXT NOT NULL,
                        dosage TEXT,
                        interval_minutes INTEGER NOT NULL,
                        plan_due_at INTEGER,
                        plan_set_at INTEGER NOT NULL,
                        treatment_start_at INTEGER NOT NULL,
                        duration_days INTEGER,
                        end_at INTEGER,
                        mode TEXT NOT NULL,
                        status TEXT NOT NULL,
                        paused_at INTEGER,
                        notified_due_at INTEGER,
                        snooze_until INTEGER,
                        created_at INTEGER NOT NULL,
                        updated_at INTEGER NOT NULL,
                        profile_id INTEGER NOT NULL DEFAULT 1
                    )
                    """.trimIndent(),
                )
                db.execSQL(
                    """
                    CREATE TABLE doses (
                        id INTEGER PRIMARY KEY AUTOINCREMENT,
                        medication_id INTEGER NOT NULL REFERENCES medications(id) ON DELETE CASCADE,
                        taken_at INTEGER NOT NULL,
                        source TEXT NOT NULL,
                        request_id TEXT,
                        created_at INTEGER NOT NULL
                    )
                    """.trimIndent(),
                )
                db.execSQL("CREATE UNIQUE INDEX idx_doses_request ON doses(request_id) WHERE request_id IS NOT NULL")
                db.execSQL("CREATE INDEX idx_doses_med_time ON doses(medication_id, taken_at)")
                db.execSQL("CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)")
            }

            override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
                if (oldVersion >= 2 && oldVersion < 3) {
                    // Per-profile alarm tone (null = use the app-wide tone).
                    db.execSQL("ALTER TABLE profiles ADD COLUMN tone TEXT")
                }
                if (oldVersion < 2) {
                    // Profiles. Existing medications belong to the default profile. SQLite cannot add a
                    // REFERENCES column with a non-null default, so profile deletion is done in code.
                    createProfiles(db)
                    db.execSQL("ALTER TABLE medications ADD COLUMN profile_id INTEGER NOT NULL DEFAULT 1")
                }
            }

            private fun createProfiles(db: SQLiteDatabase) {
                db.execSQL(
                    """
                    CREATE TABLE profiles (
                        id INTEGER PRIMARY KEY AUTOINCREMENT,
                        name TEXT NOT NULL,
                        color INTEGER NOT NULL,
                        created_at INTEGER NOT NULL,
                        tone TEXT
                    )
                    """.trimIndent(),
                )
                db.execSQL(
                    "INSERT INTO profiles (id, name, color, created_at) VALUES ($DEFAULT_PROFILE_ID, '', 0, ${System.currentTimeMillis()})",
                )
            }
        }
    }

    override fun <T> inTransaction(block: () -> T): T {
        db.beginTransaction()
        try {
            val result = block()
            db.setTransactionSuccessful()
            return result
        } finally {
            db.endTransaction()
        }
    }

    override fun listProfiles(): List<Profile> =
        query("SELECT * FROM profiles ORDER BY id") { readProfile(it) }

    override fun getProfile(id: Long): Profile? =
        query("SELECT * FROM profiles WHERE id = ?", arrayOf(id.toString())) { readProfile(it) }.firstOrNull()

    override fun insertProfile(profile: Profile): Long {
        val values = ContentValues().apply {
            if (profile.id > 0) put("id", profile.id)
            put("name", profile.name)
            put("color", profile.color)
            put("created_at", profile.createdAt)
            put("tone", profile.tone)
        }
        return db.insertOrThrow("profiles", null, values)
    }

    override fun updateProfile(profile: Profile) {
        val values = ContentValues().apply {
            put("name", profile.name)
            put("color", profile.color)
            put("tone", profile.tone)
        }
        val rows = db.update("profiles", values, "id = ?", arrayOf(profile.id.toString()))
        check(rows == 1) { "Profile ${profile.id} not found" }
    }

    override fun deleteProfile(id: Long) {
        // Doses cascade from medications through their foreign key.
        db.delete("medications", "profile_id = ?", arrayOf(id.toString()))
        db.delete("profiles", "id = ?", arrayOf(id.toString()))
    }

    override fun listMedications(): List<Medication> =
        query("SELECT * FROM medications ORDER BY id") { readMedication(it) }

    override fun getMedication(id: Long): Medication? =
        query("SELECT * FROM medications WHERE id = ?", arrayOf(id.toString())) { readMedication(it) }.firstOrNull()

    override fun insertMedication(med: Medication): Long {
        val values = ContentValues().apply {
            if (med.id > 0) put("id", med.id)
            put("name", med.name)
            put("dosage", med.dosage)
            put("interval_minutes", med.intervalMinutes)
            put("plan_due_at", med.planDueAt)
            put("plan_set_at", med.planSetAt)
            put("treatment_start_at", med.treatmentStartAt)
            put("duration_days", med.durationDays)
            put("end_at", med.endAt)
            put("mode", med.mode.name)
            put("status", med.status.name)
            put("paused_at", med.pausedAt)
            put("notified_due_at", med.notifiedDueAt)
            put("snooze_until", med.snoozeUntil)
            put("created_at", med.createdAt)
            put("updated_at", med.updatedAt)
            put("profile_id", med.profileId)
        }
        return db.insertOrThrow("medications", null, values)
    }

    override fun updateMedication(med: Medication) {
        val values = ContentValues().apply {
            put("name", med.name)
            put("dosage", med.dosage)
            put("interval_minutes", med.intervalMinutes)
            put("plan_due_at", med.planDueAt)
            put("plan_set_at", med.planSetAt)
            put("treatment_start_at", med.treatmentStartAt)
            put("duration_days", med.durationDays)
            put("end_at", med.endAt)
            put("mode", med.mode.name)
            put("status", med.status.name)
            put("paused_at", med.pausedAt)
            put("notified_due_at", med.notifiedDueAt)
            put("snooze_until", med.snoozeUntil)
            put("updated_at", med.updatedAt)
            put("profile_id", med.profileId)
        }
        val rows = db.update("medications", values, "id = ?", arrayOf(med.id.toString()))
        check(rows == 1) { "Medication ${med.id} not found" }
    }

    override fun deleteMedication(id: Long) {
        db.delete("medications", "id = ?", arrayOf(id.toString()))
    }

    override fun listDoses(): List<DoseRecord> =
        query("SELECT * FROM doses ORDER BY taken_at DESC, id DESC") { readDose(it) }

    override fun listDoses(medicationId: Long): List<DoseRecord> =
        query(
            "SELECT * FROM doses WHERE medication_id = ? ORDER BY taken_at DESC, id DESC",
            arrayOf(medicationId.toString()),
        ) { readDose(it) }

    override fun getDose(id: Long): DoseRecord? =
        query("SELECT * FROM doses WHERE id = ?", arrayOf(id.toString())) { readDose(it) }.firstOrNull()

    override fun findDoseByRequestId(requestId: String): DoseRecord? =
        query("SELECT * FROM doses WHERE request_id = ?", arrayOf(requestId)) { readDose(it) }.firstOrNull()

    override fun latestTakenAt(medicationId: Long): Long? {
        db.rawQuery("SELECT MAX(taken_at) FROM doses WHERE medication_id = ?", arrayOf(medicationId.toString())).use {
            return if (it.moveToFirst() && !it.isNull(0)) it.getLong(0) else null
        }
    }

    override fun doseWithin(medicationId: Long, takenAt: Long, windowMs: Long): DoseRecord? =
        query(
            "SELECT * FROM doses WHERE medication_id = ? AND taken_at BETWEEN ? AND ? ORDER BY id LIMIT 1",
            arrayOf(medicationId.toString(), (takenAt - windowMs).toString(), (takenAt + windowMs).toString()),
        ) { readDose(it) }.firstOrNull()

    override fun insertDose(dose: DoseRecord): Long {
        val values = ContentValues().apply {
            if (dose.id > 0) put("id", dose.id)
            put("medication_id", dose.medicationId)
            put("taken_at", dose.takenAt)
            put("source", dose.source.name)
            put("request_id", dose.requestId)
            put("created_at", dose.createdAt)
        }
        return db.insertOrThrow("doses", null, values)
    }

    override fun updateDose(dose: DoseRecord) {
        val values = ContentValues().apply {
            put("taken_at", dose.takenAt)
        }
        val rows = db.update("doses", values, "id = ?", arrayOf(dose.id.toString()))
        check(rows == 1) { "Dose ${dose.id} not found" }
    }

    override fun deleteDose(id: Long) {
        db.delete("doses", "id = ?", arrayOf(id.toString()))
    }

    override fun getSetting(key: String): String? =
        query("SELECT value FROM settings WHERE key = ?", arrayOf(key)) { it.getString(0) }.firstOrNull()

    override fun putSetting(key: String, value: String) {
        val values = ContentValues().apply {
            put("key", key)
            put("value", value)
        }
        db.insertWithOnConflict("settings", null, values, SQLiteDatabase.CONFLICT_REPLACE)
    }

    override fun allSettings(): Map<String, String> {
        val out = LinkedHashMap<String, String>()
        db.rawQuery("SELECT key, value FROM settings", null).use {
            while (it.moveToNext()) out[it.getString(0)] = it.getString(1)
        }
        return out
    }

    override fun replaceAll(
        profiles: List<Profile>,
        meds: List<Medication>,
        doses: List<DoseRecord>,
        settings: Map<String, String>,
    ) {
        db.delete("doses", null, null)
        db.delete("medications", null, null)
        db.delete("profiles", null, null)
        db.delete("settings", null, null)
        profiles.forEach { insertProfile(it) }
        meds.forEach { insertMedication(it) }
        doses.forEach { insertDose(it) }
        settings.forEach { (k, v) -> putSetting(k, v) }
    }

    private fun <T> query(sql: String, args: Array<String>? = null, read: (Cursor) -> T): List<T> {
        db.rawQuery(sql, args).use { c ->
            val out = ArrayList<T>(c.count)
            while (c.moveToNext()) out.add(read(c))
            return out
        }
    }

    private fun readMedication(c: Cursor): Medication = Medication(
        id = c.getLong(c.getColumnIndexOrThrow("id")),
        name = c.getString(c.getColumnIndexOrThrow("name")),
        dosage = c.nullableString("dosage"),
        intervalMinutes = c.getInt(c.getColumnIndexOrThrow("interval_minutes")),
        planDueAt = c.nullableLong("plan_due_at"),
        planSetAt = c.getLong(c.getColumnIndexOrThrow("plan_set_at")),
        treatmentStartAt = c.getLong(c.getColumnIndexOrThrow("treatment_start_at")),
        durationDays = c.nullableLong("duration_days")?.toInt(),
        endAt = c.nullableLong("end_at"),
        mode = ReminderMode.valueOf(c.getString(c.getColumnIndexOrThrow("mode"))),
        status = MedStatus.valueOf(c.getString(c.getColumnIndexOrThrow("status"))),
        pausedAt = c.nullableLong("paused_at"),
        notifiedDueAt = c.nullableLong("notified_due_at"),
        snoozeUntil = c.nullableLong("snooze_until"),
        createdAt = c.getLong(c.getColumnIndexOrThrow("created_at")),
        updatedAt = c.getLong(c.getColumnIndexOrThrow("updated_at")),
        profileId = c.getLong(c.getColumnIndexOrThrow("profile_id")),
    )

    private fun readProfile(c: Cursor): Profile = Profile(
        id = c.getLong(c.getColumnIndexOrThrow("id")),
        name = c.getString(c.getColumnIndexOrThrow("name")),
        color = c.getInt(c.getColumnIndexOrThrow("color")),
        createdAt = c.getLong(c.getColumnIndexOrThrow("created_at")),
        tone = c.nullableString("tone"),
    )

    private fun readDose(c: Cursor): DoseRecord = DoseRecord(
        id = c.getLong(c.getColumnIndexOrThrow("id")),
        medicationId = c.getLong(c.getColumnIndexOrThrow("medication_id")),
        takenAt = c.getLong(c.getColumnIndexOrThrow("taken_at")),
        source = DoseSource.valueOf(c.getString(c.getColumnIndexOrThrow("source"))),
        requestId = c.nullableString("request_id"),
        createdAt = c.getLong(c.getColumnIndexOrThrow("created_at")),
    )

    private fun Cursor.nullableString(col: String): String? {
        val i = getColumnIndexOrThrow(col)
        return if (isNull(i)) null else getString(i)
    }

    private fun Cursor.nullableLong(col: String): Long? {
        val i = getColumnIndexOrThrow(col)
        return if (isNull(i)) null else getLong(i)
    }
}
