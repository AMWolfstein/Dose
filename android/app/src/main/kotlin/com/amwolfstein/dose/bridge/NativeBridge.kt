package com.amwolfstein.dose.bridge

import android.Manifest
import android.app.Activity
import android.app.AlarmManager
import android.content.Intent
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.amwolfstein.dose.domain.BackupCodec
import com.amwolfstein.dose.domain.DoseException
import com.amwolfstein.dose.domain.DEFAULT_PROFILE_ID
import com.amwolfstein.dose.domain.DoseRecord
import com.amwolfstein.dose.domain.DoseSource
import com.amwolfstein.dose.domain.ErrorCode
import com.amwolfstein.dose.domain.FirstDose
import com.amwolfstein.dose.domain.LogResult
import com.amwolfstein.dose.domain.MedicationFields
import com.amwolfstein.dose.domain.MedicationView
import com.amwolfstein.dose.domain.ResumePlan
import com.amwolfstein.dose.domain.Settings as AppSettings
import com.amwolfstein.dose.domain.Snapshot
import com.amwolfstein.dose.domain.Tone
import com.amwolfstein.dose.domain.usedTones
import com.amwolfstein.dose.runtime.DoseRuntime
import com.amwolfstein.dose.runtime.Notifier
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

/**
 * Narrow MethodChannel bridge. Every call runs on the serialized domain thread, and its reply is
 * delivered on the main thread. Values cross as primitives and maps only.
 *
 * Errors are returned with a stable code (an ErrorCode name, or BACKUP_<REASON>). The Flutter
 * side maps codes to localized messages, so no native strings leak into the UI.
 */
class NativeBridge(private val activity: Activity) : MethodChannel.MethodCallHandler {

    private val appContext = activity.applicationContext
    private val main = Handler(Looper.getMainLooper())

    // Pending state for Storage Access Framework and permission round-trips.
    private var pendingExport: String? = null
    private var pendingExportResult: MethodChannel.Result? = null
    private var pendingImport: BackupCodec.ParsedBackup? = null
    private var pendingImportPick: MethodChannel.Result? = null
    private var pendingPermission: MethodChannel.Result? = null
    private var pendingTone: MethodChannel.Result? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "snapshot" -> run(result) { rt ->
                val snapshot = rt.service.snapshot()
                // Channels are created on first use (and recreated only if missing).
                rt.notifier.ensureChannels(snapshot.settings.language, usedTones(snapshot))
                snapshotMap(snapshot)
            }
            "reconcile" -> run(result) { rt -> rt.reconcile(); null }
            "previewSchedule" -> run(result) { rt ->
                val preview = rt.service.previewSchedule(fields(call), firstDose(call))
                mapOf("nextDueAt" to preview.nextDueAt, "endAt" to preview.endAt)
            }
            "createMedication" -> run(result) { rt ->
                val id = rt.service.createMedication(fields(call), firstDose(call) ?: throw DoseException(ErrorCode.INVALID_STATE))
                rt.reconcile()
                id
            }
            "updateMedication" -> run(result) { rt ->
                rt.service.updateMedication(long(call, "id"), fields(call), optLong(call, "planAt"))
                rt.reconcile()
                null
            }
            "pause" -> run(result) { rt ->
                val id = long(call, "id")
                rt.service.pause(id)
                rt.notifier.cancel(id)
                rt.reconcile()
                null
            }
            "archive" -> run(result) { rt ->
                val id = long(call, "id")
                rt.service.archive(id)
                rt.notifier.cancel(id)
                rt.reconcile()
                null
            }
            "resume" -> run(result) { rt ->
                val plan = if (str(call, "plan") == "newPlan") ResumePlan.NewPlan(long(call, "planAt")) else ResumePlan.RetainDueTime
                rt.service.resume(long(call, "id"), plan)
                rt.reconcile()
                null
            }
            "restart" -> run(result) { rt ->
                rt.service.restart(long(call, "id"), long(call, "planAt"))
                rt.reconcile()
                null
            }
            "delete" -> run(result) { rt ->
                val id = long(call, "id")
                rt.service.delete(id)
                rt.alarms.cancel(id)
                rt.notifier.cancel(id)
                rt.reconcile()
                null
            }
            "logDose" -> run(result) { rt ->
                val medId = long(call, "medicationId")
                val outcome = rt.service.logDose(
                    medicationId = medId,
                    takenAt = optLong(call, "takenAt"),
                    source = DoseSource.APP,
                    requestId = null,
                    confirmEarly = bool(call, "confirmEarly"),
                )
                if (outcome is LogResult.Recorded) rt.notifier.cancel(medId)
                rt.reconcile()
                logResultMap(outcome)
            }
            "updateDoseTime" -> run(result) { rt ->
                rt.service.updateDoseTime(long(call, "doseId"), long(call, "takenAt"))
                rt.reconcile()
                null
            }
            "deleteDose" -> run(result) { rt ->
                rt.service.deleteDose(long(call, "doseId"))
                rt.reconcile()
                null
            }
            "updateSetting" -> run(result) { rt ->
                val settings = rt.service.updateSetting(str(call, "key"), str(call, "value"))
                if (str(call, "key") == AppSettings.KEY_LANGUAGE) {
                    rt.notifier.ensureChannels(settings.language)
                }
                rt.reconcile()
                settingsMap(settings)
            }
            "exportBackup" -> startExport(result)
            "importPick" -> startImportPick(result)
            "importConfirm" -> run(result) { rt ->
                val parsed = pendingImport ?: throw DoseException(ErrorCode.INVALID_STATE)
                rt.service.restore(parsed)
                pendingImport = null
                rt.notifier.ensureChannels(rt.service.settings().language)
                rt.reconcile()
                null
            }
            "importCancel" -> run(result) { _ ->
                pendingImport = null
                null
            }
            "createProfile" -> run(result) { rt ->
                rt.service.createProfile(str(call, "name"), long(call, "color").toInt(), optStr(call, "tone"))
            }
            "updateProfile" -> run(result) { rt ->
                rt.service.updateProfile(long(call, "id"), str(call, "name"), long(call, "color").toInt(), optStr(call, "tone"))
                rt.reconcile()
                null
            }
            "deleteProfile" -> run(result) { rt ->
                rt.service.deleteProfile(long(call, "id")).forEach { rt.notifier.cancel(it) }
                rt.reconcile()
                null
            }
            "pickTone" -> startTonePicker(call.argument<String>("current"), result)
            "requestNotificationPermission" -> requestNotificationPermission(result)
            "openExactAlarmSettings" -> {
                openSettings(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM)
                result.success(null)
            }
            "openNotificationSettings" -> {
                openSettings(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** Runs [work] on the domain thread and replies on the main thread. */
    private fun run(result: MethodChannel.Result, work: (DoseRuntime.Runtime) -> Any?) {
        DoseRuntime.enqueue(appContext) { rt ->
            val outcome = try {
                Outcome.Ok(work(rt))
            } catch (e: DoseException) {
                Outcome.Failed(e.code.name, null)
            } catch (e: BackupCodec.BackupException) {
                Outcome.Failed("BACKUP_${e.reason.name}", e.field)
            } catch (t: Throwable) {
                Outcome.Failed("INTERNAL", t::class.java.simpleName)
            }
            deliver(result, outcome)
        }
    }

    /** Replies to Flutter. Must be called on the main thread. */
    private fun deliver(result: MethodChannel.Result, outcome: Outcome) {
        main.post {
            when (outcome) {
                is Outcome.Ok -> result.success(outcome.value)
                is Outcome.Failed -> result.error(outcome.code, outcome.message, null)
            }
        }
    }

    /** Result of one bridge call, produced on the domain thread and delivered on the main thread. */
    private sealed class Outcome {
        class Ok(val value: Any?) : Outcome()
        class Failed(val code: String, val message: String?) : Outcome()
    }

    // --- backup via Storage Access Framework ----------------------------------------

    private fun startExport(result: MethodChannel.Result) {
        if (pendingExportResult != null) {
            result.error("BUSY", null, null)
            return
        }
        DoseRuntime.enqueue(appContext) { rt ->
            val json = rt.service.exportBackup()
            main.post {
                pendingExport = json
                pendingExportResult = result
                val stamp = java.text.SimpleDateFormat("yyyyMMdd-HHmm", java.util.Locale.US).format(java.util.Date())
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType("application/json")
                    .putExtra(Intent.EXTRA_TITLE, "dose-backup-$stamp.json")
                activity.startActivityForResult(intent, REQUEST_EXPORT)
            }
        }
    }

    private fun startImportPick(result: MethodChannel.Result) {
        if (pendingImportPick != null) {
            result.error("BUSY", null, null)
            return
        }
        pendingImportPick = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*")
            .putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/json", "text/plain", "application/octet-stream"))
        activity.startActivityForResult(intent, REQUEST_IMPORT)
    }

    /** Called from MainActivity.onActivityResult. Returns true when the request was ours. */
    /** Display name of a custom tone (null for "default"/"silent" or if it can no longer be read). */
    private fun toneTitle(tone: String?): String? {
        if (tone == null || tone == Tone.DEFAULT || tone == Tone.SILENT) return null
        return try {
            RingtoneManager.getRingtone(appContext, Uri.parse(tone))?.getTitle(appContext)
        } catch (_: Exception) {
            null
        }
    }

    /** Opens the system alarm-tone picker (with preview). Replies {value, title}, or null if cancelled. */
    private fun startTonePicker(current: String?, result: MethodChannel.Result) {
        if (pendingTone != null) {
            result.error("BUSY", null, null)
            return
        }
        val default = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
        val existing: Uri? = when (current) {
            null, Tone.DEFAULT -> default
            Tone.SILENT -> null
            else -> Uri.parse(current)
        }
        val intent = Intent(RingtoneManager.ACTION_RINGTONE_PICKER)
            .putExtra(RingtoneManager.EXTRA_RINGTONE_TYPE, RingtoneManager.TYPE_ALARM)
            .putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_DEFAULT, true)
            .putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_SILENT, true)
            .putExtra(RingtoneManager.EXTRA_RINGTONE_DEFAULT_URI, default)
            .putExtra(RingtoneManager.EXTRA_RINGTONE_EXISTING_URI, existing)
        pendingTone = result
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, REQUEST_TONE)
        } catch (e: Exception) {
            pendingTone = null
            result.error("FAILED", e.message, null)
        }
    }

    @Suppress("DEPRECATION")
    private fun onToneResult(resultCode: Int, data: Intent?) {
        val reply = pendingTone ?: return
        pendingTone = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            reply.success(null)
            return
        }
        val uri = data.getParcelableExtra<Uri>(RingtoneManager.EXTRA_RINGTONE_PICKED_URI)
        val value = when {
            uri == null -> Tone.SILENT
            uri == RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM) -> Tone.DEFAULT
            uri.toString().startsWith("content://") && uri.toString().length <= Tone.URI_MAX -> uri.toString()
            else -> Tone.DEFAULT
        }
        reply.success(mapOf("value" to value, "title" to toneTitle(value)))
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        when (requestCode) {
            REQUEST_TONE -> {
                onToneResult(resultCode, data)
                return true
            }
            REQUEST_EXPORT -> {
                val reply = pendingExportResult ?: return true
                val json = pendingExport
                pendingExportResult = null
                pendingExport = null
                val uri = data?.data
                if (resultCode != Activity.RESULT_OK || uri == null || json == null) {
                    reply.success(mapOf("saved" to false))
                    return true
                }
                DoseRuntime.enqueue(appContext) {
                    val outcome = try {
                        val out = activity.contentResolver.openOutputStream(uri, "wt")
                            ?: throw IllegalStateException("No output stream")
                        out.use { it.write(json.toByteArray(Charsets.UTF_8)) }
                        Outcome.Ok(mapOf("saved" to true))
                    } catch (t: Throwable) {
                        Outcome.Failed("EXPORT_FAILED", t::class.java.simpleName)
                    }
                    deliver(reply, outcome)
                }
                return true
            }
            REQUEST_IMPORT -> {
                val reply = pendingImportPick ?: return true
                pendingImportPick = null
                val uri = data?.data
                if (resultCode != Activity.RESULT_OK || uri == null) {
                    reply.success(null)
                    return true
                }
                DoseRuntime.enqueue(appContext) {
                    val outcome = try {
                        val parsed = BackupCodec.parse(readLimited(uri))
                        // Held on the domain thread until the user confirms the restore.
                        pendingImport = parsed
                        Outcome.Ok(
                            mapOf(
                                "exportedAt" to parsed.exportedAt,
                                "medicationCount" to parsed.medicationCount,
                                "doseCount" to parsed.doseCount,
                            ),
                        )
                    } catch (e: BackupCodec.BackupException) {
                        Outcome.Failed("BACKUP_${e.reason.name}", e.field)
                    } catch (t: Throwable) {
                        Outcome.Failed("BACKUP_UNREADABLE", t::class.java.simpleName)
                    }
                    deliver(reply, outcome)
                }
                return true
            }
        }
        return false
    }

    private fun readLimited(uri: Uri): String {
        val stream = activity.contentResolver.openInputStream(uri) ?: throw IllegalStateException("No input")
        stream.use { input ->
            val out = ByteArrayOutputStream()
            val buffer = ByteArray(16 * 1024)
            var total = 0
            while (true) {
                val n = input.read(buffer)
                if (n < 0) break
                total += n
                if (total > MAX_BACKUP_BYTES) throw IllegalStateException("Backup too large")
                out.write(buffer, 0, n)
            }
            return out.toString(Charsets.UTF_8.name())
        }
    }

    // --- permissions and status -----------------------------------------------------

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 33) {
            result.success(true)
            return
        }
        if (ContextCompat.checkSelfPermission(activity, Manifest.permission.POST_NOTIFICATIONS) ==
            android.content.pm.PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        if (pendingPermission != null) {
            result.error("BUSY", null, null)
            return
        }
        pendingPermission = result
        ActivityCompat.requestPermissions(activity, arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST_NOTIFICATIONS)
    }

    /** Called from MainActivity.onRequestPermissionsResult. */
    fun onPermissionResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != REQUEST_NOTIFICATIONS) return false
        val granted = grantResults.isNotEmpty() && grantResults[0] == android.content.pm.PackageManager.PERMISSION_GRANTED
        val reply = pendingPermission
        pendingPermission = null
        reply?.success(granted)
        // Granting the permission lets reminders that were held back deliver on the next pass.
        if (granted) DoseRuntime.enqueue(appContext) { rt -> rt.reconcile() }
        return true
    }

    private fun openSettings(action: String) {
        val intent = Intent(action)
        if (action == Settings.ACTION_APP_NOTIFICATION_SETTINGS) {
            intent.putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
        } else {
            intent.data = Uri.parse("package:${activity.packageName}")
        }
        runCatching { activity.startActivity(intent) }
    }

    private fun permissionsMap(): Map<String, Any?> {
        val alarm = activity.getSystemService(AlarmManager::class.java)
        val power = activity.getSystemService(PowerManager::class.java)
        val notificationsGranted = Build.VERSION.SDK_INT < 33 ||
            ContextCompat.checkSelfPermission(activity, Manifest.permission.POST_NOTIFICATIONS) ==
            android.content.pm.PackageManager.PERMISSION_GRANTED
        return mapOf(
            "notificationsEnabled" to NotificationManagerCompat.from(activity).areNotificationsEnabled(),
            "notificationPermission" to notificationsGranted,
            "exactAlarms" to (Build.VERSION.SDK_INT < 31 || alarm.canScheduleExactAlarms()),
            "batteryUnrestricted" to power.isIgnoringBatteryOptimizations(activity.packageName),
            "apiLevel" to Build.VERSION.SDK_INT,
        )
    }

    // --- mapping --------------------------------------------------------------------

    private fun snapshotMap(snapshot: Snapshot): Map<String, Any?> = mapOf(
        "now" to snapshot.now,
        "medications" to snapshot.medications.map { medicationMap(it) },
        "doses" to snapshot.doses.map { doseMap(it) },
        "settings" to settingsMap(snapshot.settings),
        "profiles" to snapshot.profiles.map {
            mapOf("id" to it.id, "name" to it.name, "color" to it.color, "tone" to it.tone, "toneTitle" to toneTitle(it.tone))
        },
        "permissions" to permissionsMap(),
    )

    private fun medicationMap(v: MedicationView): Map<String, Any?> {
        val m = v.medication
        return mapOf(
            "id" to m.id,
            "name" to m.name,
            "dosage" to m.dosage,
            "intervalMinutes" to m.intervalMinutes,
            "mode" to m.mode.name,
            "status" to m.status.name,
            "completed" to v.completed,
            "planDueAt" to m.planDueAt,
            "treatmentStartAt" to m.treatmentStartAt,
            "durationDays" to m.durationDays,
            "endAt" to m.endAt,
            "pausedAt" to m.pausedAt,
            "snoozeUntil" to m.snoozeUntil,
            "latestTakenAt" to v.latestTakenAt,
            "nextDueAt" to v.nextDueAt,
            "reminderAt" to v.reminderAt,
            "createdAt" to m.createdAt,
            "profileId" to m.profileId,
        )
    }

    private fun doseMap(d: DoseRecord): Map<String, Any?> = mapOf(
        "id" to d.id,
        "medicationId" to d.medicationId,
        "takenAt" to d.takenAt,
        "source" to d.source.name,
    )

    private fun settingsMap(s: AppSettings): Map<String, Any?> = mapOf(
        "language" to s.language,
        "theme" to s.theme,
        "reminderSound" to s.reminderSound,
        "reminderVibration" to s.reminderVibration,
        "snoozeMinutes" to s.snoozeMinutes,
        "alarmTone" to s.alarmTone,
        "alarmToneTitle" to toneTitle(s.alarmTone),
    )

    private fun logResultMap(r: LogResult): Map<String, Any?> = when (r) {
        is LogResult.Recorded -> mapOf("status" to "recorded", "doseId" to r.dose.id)
        is LogResult.Duplicate -> mapOf("status" to "duplicate", "doseId" to r.dose.id)
        is LogResult.Stale -> mapOf("status" to "stale", "dueAt" to r.currentDueAt)
        is LogResult.NeedsConfirmation -> mapOf("status" to "needsConfirmation", "dueAt" to r.dueAt)
    }

    private fun fields(call: MethodCall): MedicationFields = MedicationFields(
        name = str(call, "name"),
        dosage = optStr(call, "dosage"),
        intervalMinutes = long(call, "intervalMinutes").toInt(),
        durationDays = optLong(call, "durationDays")?.toInt(),
        reminderOn = bool(call, "reminderOn"),
        profileId = optLong(call, "profileId") ?: DEFAULT_PROFILE_ID,
    )

    private fun firstDose(call: MethodCall): FirstDose? {
        val at = optLong(call, "firstDoseAt") ?: return null
        return when (str(call, "firstDoseKind")) {
            "taken" -> FirstDose.Taken(at)
            "planned" -> FirstDose.Planned(at)
            else -> null
        }
    }

    private fun str(call: MethodCall, key: String): String =
        call.argument<String>(key) ?: throw DoseException(ErrorCode.INVALID_NAME)

    private fun optStr(call: MethodCall, key: String): String? = call.argument<String>(key)

    private fun long(call: MethodCall, key: String): Long =
        (call.argument<Any>(key) as? Number)?.toLong() ?: throw DoseException(ErrorCode.NOT_FOUND)

    private fun optLong(call: MethodCall, key: String): Long? = (call.argument<Any>(key) as? Number)?.toLong()

    private fun bool(call: MethodCall, key: String): Boolean = call.argument<Boolean>(key) ?: false

    companion object {
        const val CHANNEL = "com.amwolfstein.dose/native"
        const val REQUEST_EXPORT = 7101
        const val REQUEST_IMPORT = 7102
        const val REQUEST_NOTIFICATIONS = 7103
        const val REQUEST_TONE = 7104
        const val MAX_BACKUP_BYTES = 25 * 1024 * 1024
    }
}
