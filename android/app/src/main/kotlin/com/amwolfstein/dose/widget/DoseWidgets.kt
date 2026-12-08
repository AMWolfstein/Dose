package com.amwolfstein.dose.widget

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.app.PendingIntent
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import com.amwolfstein.dose.MainActivity
import com.amwolfstein.dose.R
import com.amwolfstein.dose.domain.MedStatus
import com.amwolfstein.dose.domain.ownerLabel
import com.amwolfstein.dose.domain.MedicationView
import com.amwolfstein.dose.reminders.DoseActionReceiver
import com.amwolfstein.dose.runtime.DoseRuntime
import com.amwolfstein.dose.runtime.Notifier
import java.text.DateFormat
import java.util.Date

/**
 * Home-screen widgets: 2x2 (nearest dose), 4x2 (nearest dose, today's progress ring and Taken), 4x3 (upcoming list with per-row Taken).
 *
 * Widgets read the same domain snapshot as the app and notifications. They are refreshed on
 * events only (dose logging, schedule changes, alarm delivery, boot, widget interaction), not
 * on a timer. Countdowns use Chronometer, which the system ticks without app wakeups. Where
 * the countdown is not meaningful (overdue or none), a fixed due-time label is shown.
 *
 * Rendering runs on the serialized domain thread, so widgets never touch the database from
 * the main thread.
 */
object DoseWidgets {

    private data class ListRow(
        val container: Int,
        val name: Int,
        val time: Int,
        val clock: Int,
        val sub: Int,
        val check: Int,
    )

    /** Doses already taken today, and the total expected today (taken plus still due today). */
    private data class Progress(val done: Int, val total: Int) {
        val percent: Int get() = if (total == 0) 0 else done * 100 / total
    }

    private fun progress(snapshot: com.amwolfstein.dose.domain.Snapshot, upcoming: List<MedicationView>): Progress {
        val zone = java.time.ZoneId.systemDefault()
        val today = java.time.Instant.ofEpochMilli(snapshot.now).atZone(zone).toLocalDate()
        val start = today.atStartOfDay(zone).toInstant().toEpochMilli()
        val end = today.plusDays(1).atStartOfDay(zone).toInstant().toEpochMilli()
        val done = snapshot.doses.count { it.takenAt in start until end }
        val pending = upcoming.count { it.nextDueAt!! < end }
        return Progress(done, done + pending)
    }

    fun updateAll(context: Context) {
        val app = context.applicationContext
        DoseRuntime.enqueue(app) { rt ->
            val snapshot = rt.service.snapshot()
            val upcoming = snapshot.medications
                .filter { it.medication.status == MedStatus.ACTIVE && !it.completed && it.nextDueAt != null }
                .sortedWith(compareBy({ it.nextDueAt }, { it.medication.name.lowercase() }))
            val manager = AppWidgetManager.getInstance(app)
            val ctx = Notifier.localized(app, snapshot.settings.language)
            val time = Notifier.timeFormat(snapshot.settings.language)
            val me = ctx.getString(R.string.profile_me)
            val progress = progress(snapshot, upcoming)
            val owners = snapshot.medications.associate { v ->
                v.medication.id to ownerLabel(snapshot.profiles, v.medication.profileId, me)
            }
            for (kind in WidgetKind.entries) {
                val ids = manager.getAppWidgetIds(ComponentName(app, kind.providerClass))
                for (id in ids) {
                    val views = render(ctx, app, kind, upcoming, snapshot.now, time, owners, progress)
                    manager.updateAppWidget(id, views)
                }
            }
        }
    }

    private fun labelled(v: MedicationView, owners: Map<Long, String?>): String =
        owners[v.medication.id]?.let { "${v.medication.name} · $it" } ?: v.medication.name

    private fun render(
        ctx: Context,
        app: Context,
        kind: WidgetKind,
        upcoming: List<MedicationView>,
        now: Long,
        time: DateFormat,
        owners: Map<Long, String?>,
        progress: Progress,
    ): RemoteViews {
        val views = RemoteViews(app.packageName, kind.layout)
        views.setOnClickPendingIntent(R.id.w_root, openAppIntent(app))
        val first = upcoming.firstOrNull()

        when (kind) {
            WidgetKind.SMALL, WidgetKind.MEDIUM -> {
                if (first == null) {
                    views.setTextViewText(R.id.w_title, ctx.getString(R.string.widget_empty_title))
                    views.setTextViewText(R.id.w_status, ctx.getString(R.string.widget_empty_text))
                    views.setTextColor(R.id.w_status, ctx.getColor(R.color.widget_secondary))
                    views.setTextViewTextSize(R.id.w_status, android.util.TypedValue.COMPLEX_UNIT_SP, 14f)
                    hideCountdown(views, R.id.w_countdown)
                    views.setViewVisibility(R.id.w_status, View.VISIBLE)
                    views.setViewVisibility(R.id.w_owner, View.GONE)
                    views.setViewVisibility(R.id.w_due, View.GONE)
                    views.setViewVisibility(R.id.w_taken, View.GONE)
                    if (kind == WidgetKind.MEDIUM) views.setViewVisibility(R.id.w_ring_box, View.GONE)
                } else {
                    val due = first.nextDueAt!!
                    val owner = owners[first.medication.id]
                    val detail = listOfNotNull(owner, first.medication.dosage).joinToString(" · ")
                    views.setTextViewText(R.id.w_title, first.medication.name)
                    views.setTextViewText(R.id.w_owner, detail)
                    views.setViewVisibility(R.id.w_owner, if (detail.isEmpty()) View.GONE else View.VISIBLE)
                    val overdue = due <= now
                    views.setTextViewText(
                        R.id.w_due,
                        ctx.getString(if (overdue) R.string.widget_overdue_since else R.string.widget_due_at, time.format(Date(due))),
                    )
                    views.setViewVisibility(R.id.w_due, View.VISIBLE)
                    if (overdue) {
                        hideCountdown(views, R.id.w_countdown)
                        views.setTextViewText(R.id.w_status, ctx.getString(R.string.widget_overdue_label))
                        views.setTextColor(R.id.w_status, ctx.getColor(R.color.widget_overdue))
                        views.setViewVisibility(R.id.w_status, View.VISIBLE)
                    } else {
                        setCountdown(views, R.id.w_countdown, due, now)
                        views.setViewVisibility(R.id.w_status, View.GONE)
                    }
                    // The medium widget always offers Taken; the small one only when overdue.
                    val offerTaken = kind == WidgetKind.MEDIUM || overdue
                    if (offerTaken) {
                        views.setTextViewText(
                            R.id.w_taken,
                            ctx.getString(if (kind == WidgetKind.MEDIUM) R.string.widget_taken else R.string.widget_done_short),
                        )
                        views.setOnClickPendingIntent(R.id.w_taken, takenIntent(app, first.medication.id, due))
                    }
                    views.setViewVisibility(R.id.w_taken, if (offerTaken) View.VISIBLE else View.GONE)
                    if (kind == WidgetKind.MEDIUM) {
                        views.setViewVisibility(R.id.w_ring_box, View.VISIBLE)
                        views.setProgressBar(R.id.w_ring, 100, progress.percent, false)
                        views.setTextViewText(
                            R.id.w_ring_text,
                            String.format(ctx.resources.configuration.locales[0], "%d/%d", progress.done, progress.total),
                        )
                    }
                }
            }
            WidgetKind.LIST -> {
                val rows = listOf(
                    ListRow(R.id.w_row1, R.id.w_row1_name, R.id.w_row1_time, R.id.w_row1_clock, R.id.w_row1_sub, R.id.w_row1_check),
                    ListRow(R.id.w_row2, R.id.w_row2_name, R.id.w_row2_time, R.id.w_row2_clock, R.id.w_row2_sub, R.id.w_row2_check),
                    ListRow(R.id.w_row3, R.id.w_row3_name, R.id.w_row3_time, R.id.w_row3_clock, R.id.w_row3_sub, R.id.w_row3_check),
                    ListRow(R.id.w_row4, R.id.w_row4_name, R.id.w_row4_time, R.id.w_row4_clock, R.id.w_row4_sub, R.id.w_row4_check),
                )
                val empty = upcoming.isEmpty()
                views.setViewVisibility(R.id.w_list_empty, if (empty) View.VISIBLE else View.GONE)
                views.setTextViewText(R.id.w_list_empty, ctx.getString(R.string.widget_empty_text))
                views.setViewVisibility(R.id.w_count, if (progress.total == 0) View.GONE else View.VISIBLE)
                views.setTextViewText(R.id.w_count, ctx.getString(R.string.widget_today_count, progress.done, progress.total))
                rows.forEachIndexed { index, row ->
                    val item = upcoming.getOrNull(index)
                    if (item == null) {
                        views.setViewVisibility(row.container, View.GONE)
                    } else {
                        val due = item.nextDueAt!!
                        views.setViewVisibility(row.container, View.VISIBLE)
                        views.setTextViewText(row.name, labelled(item, owners))
                        views.setTextViewText(row.time, time.format(Date(due)))
                        views.setOnClickPendingIntent(row.check, takenIntent(app, item.medication.id, due))
                        if (due <= now) {
                            hideCountdown(views, row.clock)
                            views.setTextViewText(row.sub, ctx.getString(R.string.widget_overdue_label))
                            views.setViewVisibility(row.sub, View.VISIBLE)
                        } else {
                            views.setViewVisibility(row.sub, View.GONE)
                            setCountdown(views, row.clock, due, now)
                        }
                    }
                }
            }
        }
        return views
    }

    /** A countdown the system ticks by itself. Falls back to hiding it when nothing is due. */
    private fun setCountdown(views: RemoteViews, viewId: Int, due: Long, now: Long) {
        val remaining = due - now
        if (remaining <= 0) {
            hideCountdown(views, viewId)
            return
        }
        views.setViewVisibility(viewId, View.VISIBLE)
        views.setChronometerCountDown(viewId, true)
        views.setChronometer(viewId, SystemClock.elapsedRealtime() + remaining, null, true)
    }

    private fun hideCountdown(views: RemoteViews, viewId: Int) {
        views.setViewVisibility(viewId, View.GONE)
    }

    private fun openAppIntent(app: Context): PendingIntent =
        PendingIntent.getActivity(
            app,
            0,
            Intent(app, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

    private fun takenIntent(app: Context, medId: Long, dueAt: Long): PendingIntent {
        val intent = Intent(DoseActionReceiver.ACTION_WIDGET_TAKEN)
            .setClass(app, DoseActionReceiver::class.java)
            .putExtra(DoseActionReceiver.EXTRA_MEDICATION_ID, medId)
            .putExtra(DoseActionReceiver.EXTRA_DUE_AT, dueAt)
        return PendingIntent.getBroadcast(
            app,
            (medId and 0x3FFFFFFF).toInt() * 4 + 3,
            intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }
}

enum class WidgetKind(val providerClass: Class<out AppWidgetProvider>, val layout: Int) {
    SMALL(SmallDoseWidget::class.java, R.layout.widget_small),
    MEDIUM(MediumDoseWidget::class.java, R.layout.widget_medium),
    LIST(ListDoseWidget::class.java, R.layout.widget_list),
}

/** Base provider. The system calls onUpdate on add, reboot and periodic requests. */
abstract class BaseDoseWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        DoseWidgets.updateAll(context)
    }
}

class SmallDoseWidget : BaseDoseWidget()
class MediumDoseWidget : BaseDoseWidget()
class ListDoseWidget : BaseDoseWidget()
