package com.amwolfstein.dose.updater

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

/**
 * Self-update from GitHub Releases. This is the only code in the app that uses the network, and it
 * talks to exactly one repository. Android never installs silently, so the system installer always
 * asks the user to confirm.
 */
class Updater(private val context: Context) {

    class UpdateException(val code: String) : Exception(code)

    private val prefs = context.getSharedPreferences("updater", Context.MODE_PRIVATE)
    private val file: File get() = File(File(context.cacheDir, "updates"), "dose-update.apk")

    var autoUpdate: Boolean
        get() = prefs.getBoolean("auto", true)
        set(value) { prefs.edit().putBoolean("auto", value).apply() }

    var lastCheckAt: Long
        get() = prefs.getLong("lastCheck", 0L)
        set(value) { prefs.edit().putLong("lastCheck", value).apply() }

    fun versionName(): String = packageInfo().versionName ?: "0"

    @Suppress("DEPRECATION")
    fun versionCode(): Long =
        if (Build.VERSION.SDK_INT >= 28) packageInfo().longVersionCode else packageInfo().versionCode.toLong()

    @Suppress("DEPRECATION")
    private fun packageInfo() = context.packageManager.getPackageInfo(context.packageName, 0)

    fun canInstall(): Boolean = context.packageManager.canRequestPackageInstalls()

    fun isMetered(): Boolean =
        (context.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager).isActiveNetworkMetered

    /** Opens "Install unknown apps" for this app. */
    fun openInstallPermission() {
        val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${context.packageName}"))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(intent)
    }

    /** Latest published (non-draft, non-prerelease) release, or throws UpdateException("network"/"parse"). */
    fun fetchLatest(): Map<String, Any?> {
        val body = try {
            val conn = open("https://api.github.com/repos/$REPO/releases/latest")
            conn.setRequestProperty("Accept", "application/vnd.github+json")
            try {
                when (conn.responseCode) {
                    200 -> conn.inputStream.bufferedReader().use { it.readText() }
                    404 -> return emptyMap() // No release published yet.
                    else -> throw UpdateException("network")
                }
            } finally {
                conn.disconnect()
            }
        } catch (e: UpdateException) {
            throw e
        } catch (e: Exception) {
            throw UpdateException("network")
        }
        try {
            val json = JSONObject(body)
            val assets = json.getJSONArray("assets")
            val apks = (0 until assets.length()).map { assets.getJSONObject(it) }
                .filter { it.optString("name").endsWith(".apk") }
            val pick = Build.SUPPORTED_ABIS.firstNotNullOfOrNull { abi ->
                apks.firstOrNull { it.optString("name").contains(abi) }
            } ?: apks.firstOrNull { listOf("arm64-v8a", "armeabi-v7a", "x86_64", "x86").none { abi -> it.optString("name").contains(abi) } }
            return mapOf(
                "tag" to json.getString("tag_name"),
                "name" to json.optString("name"),
                "notes" to json.optString("body"),
                "apkUrl" to pick?.optString("browser_download_url"),
                "size" to pick?.optLong("size"),
            )
        } catch (e: Exception) {
            throw UpdateException("parse")
        }
    }

    /** Downloads the APK and checks it is this app, newer, and signed with the same key. */
    fun download(url: String) {
        if (!url.startsWith("https://github.com/$REPO/releases/download/")) throw UpdateException("untrusted")
        file.parentFile?.mkdirs()
        val part = File(file.parentFile, "dose-update.part")
        try {
            val conn = open(url)
            try {
                if (conn.responseCode != 200) throw UpdateException("network")
                var total = 0L
                conn.inputStream.use { input ->
                    part.outputStream().use { out ->
                        val buf = ByteArray(64 * 1024)
                        while (true) {
                            val n = input.read(buf)
                            if (n < 0) break
                            total += n
                            if (total > MAX_BYTES) throw UpdateException("too_large")
                            out.write(buf, 0, n)
                        }
                    }
                }
            } finally {
                conn.disconnect()
            }
        } catch (e: UpdateException) {
            part.delete(); throw e
        } catch (e: Exception) {
            part.delete(); throw UpdateException("network")
        }
        file.delete()
        if (!part.renameTo(file)) throw UpdateException("storage")
        try {
            verify()
        } catch (e: UpdateException) {
            file.delete(); throw e
        }
    }

    @Suppress("DEPRECATION")
    private fun verify() {
        val pm = context.packageManager
        val flags = if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
        val info = pm.getPackageArchiveInfo(file.path, flags) ?: throw UpdateException("invalid")
        if (info.packageName != context.packageName) throw UpdateException("invalid")
        val code = if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()
        if (code <= versionCode()) throw UpdateException("not_newer")
        if (Build.VERSION.SDK_INT >= 28) {
            val mine = pm.getPackageInfo(context.packageName, PackageManager.GET_SIGNING_CERTIFICATES).signingInfo
            val theirs = info.signingInfo
            if (mine == null || theirs == null) throw UpdateException("invalid")
            val a = mine.apkContentsSigners.map { it.toByteArray().contentHashCode() }.toSet()
            val b = theirs.apkContentsSigners.map { it.toByteArray().contentHashCode() }.toSet()
            if (a != b) throw UpdateException("signature")
        }
    }

    fun hasDownloaded(): Boolean = file.exists()

    /** Hands the verified APK to the system installer, which asks the user to confirm. */
    fun install() {
        if (!file.exists()) throw UpdateException("missing")
        if (!canInstall()) throw UpdateException("permission")
        verify()
        val installer = context.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(context.packageName)
        if (Build.VERSION.SDK_INT >= 31) {
            params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }
        val id = installer.createSession(params)
        installer.openSession(id).use { session ->
            file.inputStream().use { input ->
                session.openWrite("dose.apk", 0, file.length()).use { out ->
                    input.copyTo(out)
                    session.fsync(out)
                }
            }
            val intent = Intent(context, UpdateInstallReceiver::class.java).setPackage(context.packageName)
            val pending = PendingIntent.getBroadcast(
                context, id, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE,
            )
            session.commit(pending.intentSender)
        }
    }

    private fun open(url: String): HttpURLConnection {
        val conn = URL(url).openConnection() as HttpURLConnection
        conn.connectTimeout = 15_000
        conn.readTimeout = 30_000
        conn.instanceFollowRedirects = true
        conn.setRequestProperty("User-Agent", "Dose-Updater")
        return conn
    }

    companion object {
        const val REPO = "AMWolfstein/Dose"
        private const val MAX_BYTES = 200L * 1024 * 1024
    }
}
