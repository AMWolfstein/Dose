package com.amwolfstein.dose.runtime

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.media.AudioAttributes
import android.media.RingtoneManager
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.amwolfstein.dose.MainActivity
import com.amwolfstein.dose.R
import com.amwolfstein.dose.domain.Medication
import com.amwolfstein.dose.domain.Settings
import com.amwolfstein.dose.domain.Tone
import com.amwolfstein.dose.reminders.DoseActionReceiver
import java.text.DateFormat
import java.util.Date
import java.util.Locale

/**
 * Notification channels and reminder notifications.
 *
 * Channels are chosen by the user's sound/vibration settings. Android fixes a channel's
 * sound on creation, so there is one channel per combination. Each has a stable,
 * versioned id. Lock-screen visibility is private: the medication name is hidden unless
 * the device is unlocked.
 *
 * Audible reminders use the notification channel's alarm-usage sound, which Android plays
 * for a bounded duration. Acknowledging the notification cancels it. No foreground service
 * is used.
 */
class Notifier(private val context: Context) {

    private val manager: NotificationManager = context.getSystemService(NotificationManager::class.java)

    /**
     * Creates the standard channels. When [usedTones] is given, custom-tone channels for tones no
     * longer in use are deleted (a channel's sound cannot be changed, so each tone has its own).
     */
    fun ensureChannels(language: String, usedTones: Set<String>? = null) {
        if (usedTones != null) {
            val keep = usedTones.map { toneChannelId(it) }.toSet()
            manager.notificationChannels
                .filter { it.id.startsWith(TONE_PREFIX) && it.id !in keep }
                .forEach { manager.deleteNotificationChannel(it.id) }
        }
        val ctx = localized(context, language)
        val alarmSound = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
        val alarmAttrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        val vibration = longArrayOf(0, 500, 300, 500)

        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_SOUND, ctx.getString(R.string.channel_sound_name), NotificationManager.IMPORTANCE_HIGH).apply {
                description = ctx.getString(R.string.channel_reminder_desc)
                setSound(alarmSound, alarmAttrs)
                enableVibration(true)
                vibrationPattern = vibration
                lockscreenVisibility = Notification.VISIBILITY_PRIVATE
            },
        )
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_VIBRATE, ctx.getString(R.string.channel_vibrate_name), NotificationManager.IMPORTANCE_HIGH).apply {
                description = ctx.getString(R.string.channel_reminder_desc)
                setSound(null, null)
                enableVibration(true)
                vibrationPattern = vibration
                lockscreenVisibility = Notification.VISIBILITY_PRIVATE
            },
        )
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_SILENT, ctx.getString(R.string.channel_silent_name), NotificationManager.IMPORTANCE_DEFAULT).apply {
                description = ctx.getString(R.string.channel_reminder_desc)
                setSound(null, null)
                enableVibration(false)
                lockscreenVisibility = Notification.VISIBILITY_PRIVATE
            },
        )
    }

    /** Channel for a custom alarm tone, created on first use. Falls back to the default sound channel. */
    private fun toneChannel(tone: String, language: String): String {
        val id = toneChannelId(tone)
        if (manager.getNotificationChannel(id) != null) return id
        val ctx = localized(context, language)
        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        manager.createNotificationChannel(
            NotificationChannel(id, ctx.getString(R.string.channel_tone_name), NotificationManager.IMPORTANCE_HIGH).apply {
                description = ctx.getString(R.string.channel_reminder_desc)
                setSound(Uri.parse(tone), attrs)
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 500, 300, 500)
                lockscreenVisibility = Notification.VISIBILITY_PRIVATE
            },
        )
        return id
    }

    /** True when the app may post notifications right now (runtime permission and system toggle). */
    fun canNotify(): Boolean {
        if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) return false
        return Build.VERSION.SDK_INT < 33 ||
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
    }

    /**
     * Posts the reminder for [med] whose due instance is [dueAt]. Replaces any previous
     * notification for the same medication, so there is never more than one.
     */
    fun postReminder(
        med: Medication,
        dueAt: Long,
        now: Long,
        settings: Settings,
        owner: String? = null,
        tone: String = Tone.DEFAULT,
    ) {
        if (!canNotify()) return
        val ctx = localized(context, settings.language)
        val channel = when {
            settings.reminderSound && tone == Tone.DEFAULT -> CHANNEL_SOUND
            settings.reminderSound && tone != Tone.SILENT -> toneChannel(tone, settings.language)
            settings.reminderVibration -> CHANNEL_VIBRATE
            else -> CHANNEL_SILENT
        }
        val time = timeFormat(settings.language).format(Date(dueAt))
        val overdue = now - dueAt > OVERDUE_GRACE_MS
        val text = if (overdue) {
            ctx.getString(R.string.notif_text_overdue, time)
        } else {
            ctx.getString(R.string.notif_text_due, time)
        }
        val publicVersion = Notification.Builder(context, channel)
            .setSmallIcon(R.drawable.ic_stat_dose)
            .setContentTitle(ctx.getString(R.string.notif_public_title))
            .setContentText(ctx.getString(R.string.notif_public_text))
            .build()

        val taken = PendingIntent.getBroadcast(
            context,
            requestCode(med.id, 2),
            actionIntent(DoseActionReceiver.ACTION_TAKEN, med.id, dueAt),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val snooze = PendingIntent.getBroadcast(
            context,
            requestCode(med.id, 3),
            actionIntent(DoseActionReceiver.ACTION_SNOOZE, med.id, dueAt),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val open = PendingIntent.getActivity(
            context,
            requestCode(med.id, 0),
            Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

        val builder = Notification.Builder(context, channel)
            .setSmallIcon(R.drawable.ic_stat_dose)
            .setContentTitle(if (owner == null) med.name else "${med.name} · $owner")
            .setContentText(
                listOfNotNull(med.dosage, text).joinToString(" · "),
            )
            .setCategory(Notification.CATEGORY_REMINDER)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(publicVersion)
            .setContentIntent(open)
            .setAutoCancel(true)
            .setTimeoutAfter(NOTIFICATION_TIMEOUT_MS)
            .addAction(
                Notification.Action.Builder(
                    Icon.createWithResource(context, R.drawable.ic_stat_dose),
                    ctx.getString(R.string.notif_action_taken),
                    taken,
                ).build(),
            )
            .addAction(
                Notification.Action.Builder(
                    Icon.createWithResource(context, R.drawable.ic_stat_dose),
                    ctx.getString(R.string.notif_action_snooze, settings.snoozeMinutes),
                    snooze,
                ).build(),
            )
        val notification = builder.build()
        if (channel == CHANNEL_SOUND || channel.startsWith(TONE_PREFIX)) {
            // Alarm mode: keep repeating the sound until the notification is acted on, dismissed
            // or times out, so a single missed chime does not lose the reminder.
            notification.flags = notification.flags or Notification.FLAG_INSISTENT
        }
        manager.notify(notificationId(med.id), notification)
    }

    fun cancel(medicationId: Long) {
        manager.cancel(notificationId(medicationId))
    }

    private fun actionIntent(action: String, medId: Long, dueAt: Long): Intent =
        Intent(action)
            .setClass(context, DoseActionReceiver::class.java)
            .putExtra(DoseActionReceiver.EXTRA_MEDICATION_ID, medId)
            .putExtra(DoseActionReceiver.EXTRA_DUE_AT, dueAt)

    companion object {
        const val CHANNEL_SOUND = "dose_reminder_sound_v1"
        const val CHANNEL_VIBRATE = "dose_reminder_vibrate_v1"
        const val CHANNEL_SILENT = "dose_reminder_silent_v1"
        const val TONE_PREFIX = "dose_tone_v1_"

        /** Stable id per tone value (String.hashCode is specified, so it is the same on every run). */
        fun toneChannelId(tone: String): String = TONE_PREFIX + Integer.toHexString(tone.hashCode())
        const val OVERDUE_GRACE_MS = 2 * 60_000L
        const val NOTIFICATION_TIMEOUT_MS = 15 * 60_000L

        private fun notificationId(medicationId: Long): Int = 10_000 + (medicationId and 0x3FFFFFFF).toInt() * 4

        private fun requestCode(medicationId: Long, slot: Int): Int =
            (medicationId and 0x3FFFFFFF).toInt() * 4 + slot

        fun localeFor(language: String): Locale? =
            if (language == "system") null else Locale.forLanguageTag(language)

        /** Context whose resources follow the app's language setting (not the device's). */
        fun localized(base: Context, language: String): Context {
            val locale = localeFor(language) ?: return base
            val config = android.content.res.Configuration(base.resources.configuration)
            config.setLocale(locale)
            return base.createConfigurationContext(config)
        }

        fun timeFormat(language: String): DateFormat =
            DateFormat.getTimeInstance(DateFormat.SHORT, localeFor(language) ?: Locale.getDefault())
    }
}
