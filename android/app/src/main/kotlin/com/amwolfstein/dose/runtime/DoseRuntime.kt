package com.amwolfstein.dose.runtime

import android.content.BroadcastReceiver
import android.content.Context
import android.util.Log
import com.amwolfstein.dose.data.SqliteDoseStore
import com.amwolfstein.dose.domain.Clock
import com.amwolfstein.dose.domain.DoseService
import com.amwolfstein.dose.domain.DoseStore
import com.amwolfstein.dose.widget.DoseWidgets
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Process-wide composition root for native code.
 *
 * All domain work runs on one serialized background thread ("dose-domain"). The database is
 * opened lazily on that thread too, so it is never touched from the main thread. Every
 * write path (Flutter bridge, alarm receivers, notification and widget actions, boot
 * reconciliation, backup restore) goes through [enqueue] or [BroadcastReceiver.runAsync], so
 * writes never interleave.
 */
object DoseRuntime {
    private const val TAG = "DoseRuntime"

    class Runtime internal constructor(
        val appContext: Context,
        val store: DoseStore,
        val service: DoseService,
    ) {
        val alarms = ReminderScheduler(appContext)
        val notifier = Notifier(appContext)

        /**
         * Brings alarms and widgets in line with the stored state. Call after any change to
         * medications, doses, settings or permissions. Must run on the domain thread.
         */
        fun reconcile() {
            val snapshot = service.snapshot()
            for (view in snapshot.medications) {
                val id = view.medication.id
                val target = view.reminderAt
                if (target == null) alarms.cancel(id) else alarms.set(id, target)
            }
            DoseWidgets.updateAll(appContext)
        }
    }

    private val lock = Any()
    @Volatile
    private var instance: Runtime? = null

    private val executor: ExecutorService = Executors.newSingleThreadExecutor { r ->
        Thread(r, "dose-domain").apply { isDaemon = true }
    }

    /** Opens the store and domain service on first use. Call only on the domain thread. */
    private fun get(context: Context): Runtime {
        instance?.let { return it }
        synchronized(lock) {
            instance?.let { return it }
            val app = context.applicationContext
            val store = SqliteDoseStore.open(app)
            val service = DoseService(
                store = store,
                clock = Clock.SYSTEM,
                zone = { java.time.ZoneId.systemDefault() },
            )
            return Runtime(app, store, service).also { instance = it }
        }
    }

    /** Runs [work] on the serialized domain thread without blocking the caller. */
    fun enqueue(context: Context, work: (Runtime) -> Unit) {
        val app = context.applicationContext
        executor.execute {
            try {
                work(get(app))
            } catch (t: Throwable) {
                // Log the exception type only: messages may contain medication names.
                Log.e(TAG, "Domain action failed: ${t::class.java.simpleName}")
            }
        }
    }

    /**
     * For broadcast receivers: keeps the process alive while [work] runs on the domain thread,
     * then finishes the broadcast.
     */
    fun BroadcastReceiver.runAsync(context: Context, work: (Runtime) -> Unit) {
        val pending = goAsync()
        val app = context.applicationContext
        executor.execute {
            try {
                work(get(app))
            } catch (t: Throwable) {
                Log.e(TAG, "Background domain action failed: ${t::class.java.simpleName}")
            } finally {
                pending.finish()
            }
        }
    }
}
