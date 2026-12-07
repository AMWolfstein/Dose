package com.amwolfstein.dose.updater

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/** MethodChannel for the updater. Network and file work run off the main thread. */
class UpdaterBridge(context: Context) : MethodChannel.MethodCallHandler {

    private val updater = Updater(context.applicationContext)
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "info" -> result.success(
                mapOf(
                    "versionName" to updater.versionName(),
                    "versionCode" to updater.versionCode(),
                    "autoUpdate" to updater.autoUpdate,
                    "canInstall" to updater.canInstall(),
                    "metered" to updater.isMetered(),
                    "lastCheckAt" to updater.lastCheckAt,
                    "downloaded" to updater.hasDownloaded(),
                ),
            )
            "setAutoUpdate" -> {
                updater.autoUpdate = call.argument<Boolean>("value") == true
                result.success(null)
            }
            "openInstallPermission" -> { updater.openInstallPermission(); result.success(null) }
            "fetchLatest" -> background(result) {
                val map = updater.fetchLatest()
                updater.lastCheckAt = System.currentTimeMillis()
                map
            }
            "download" -> background(result) {
                updater.download(call.argument<String>("url") ?: throw Updater.UpdateException("untrusted"))
                null
            }
            "install" -> background(result) { updater.install(); null }
            else -> result.notImplemented()
        }
    }

    private fun background(result: MethodChannel.Result, block: () -> Any?) {
        worker.execute {
            try {
                val value = block()
                main.post { result.success(value) }
            } catch (e: Updater.UpdateException) {
                main.post { result.error(e.code, null, null) }
            } catch (e: Exception) {
                main.post { result.error("failed", e.message, null) }
            }
        }
    }

    companion object {
        const val CHANNEL = "com.amwolfstein.dose/updater"
    }
}
