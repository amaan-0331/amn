package dev.amaan.amn

import android.Manifest
import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Installs a new AMN APK (downloaded from GitHub Releases by lib/update/) over this one.
 *
 * The first self-update asks the user to confirm. After it AMN is its own installer of record,
 * so later updates can go through with no prompt (USER_ACTION_NOT_REQUIRED, Android 12+).
 * Android may still ask; then the confirm screen is shown. After the install, UpdatedReceiver
 * opens AMN again.
 *
 * Channel `dev.amaan.amn/updater`. Calls into Dart: `installStatus` {status, message}.
 */
class AppUpdater(private val activity: Activity, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "dev.amaan.amn/updater")
    private val pkg = activity.packageName
    private val pm = activity.packageManager
    private val action = "$pkg.INSTALL_STATUS"
    private val main = Handler(Looper.getMainLooper())

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)
            when (intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
                PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                    val confirm = intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                    if (confirm != null) activity.startActivity(confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    report("confirm", null)
                }
                // Usually not seen: the system stops this process to replace the app.
                PackageInstaller.STATUS_SUCCESS -> report("installed", null)
                PackageInstaller.STATUS_FAILURE_ABORTED -> report("cancelled", message)
                else -> report("failed", message)
            }
        }
    }

    init {
        channel.setMethodCallHandler(this)
        UpdatedReceiver.clearNotice(activity)
        activity.registerReceiver(receiver, IntentFilter(action), Context.RECEIVER_NOT_EXPORTED)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        runCatching { activity.unregisterReceiver(receiver) }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "info" -> result.success(info())
            "openInstallSettings" -> {
                activity.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$pkg")))
                result.success(null)
            }
            "install" -> {
                val path = call.argument<String>("path")!!
                Thread {
                    val error = runCatching { install(File(path)) }.exceptionOrNull()
                    main.post {
                        if (error == null) result.success(null)
                        else result.error("install", error.message ?: error.toString(), null)
                    }
                }.start()
            }
            "askNotifications" -> {
                // Only for the "AMN updated" notice, in case Android won't let AMN reopen itself.
                if (activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                    activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4103)
                }
                result.success(null)
            }
            "restart" -> {
                // A Shorebird patch is loaded when the process starts, so start a fresh one.
                val launch = pm.getLaunchIntentForPackage(pkg)!!
                activity.startActivity(Intent.makeRestartActivityTask(launch.component))
                Runtime.getRuntime().exit(0)
            }
            else -> result.notImplemented()
        }
    }

    private fun info(): Map<String, Any?> {
        val me = pm.getPackageInfo(pkg, PackageManager.PackageInfoFlags.of(0))
        val installer = runCatching { pm.getInstallSourceInfo(pkg).installingPackageName }.getOrNull()
        return mapOf(
            "versionName" to me.versionName,
            "versionCode" to me.longVersionCode,
            "canInstall" to pm.canRequestPackageInstalls(),
            // True once AMN has updated itself: later updates can skip the confirm screen.
            "selfInstalled" to (installer == pkg),
            "downloadDir" to File(activity.cacheDir, "updates").apply { mkdirs() }.path,
        )
    }

    private fun install(apk: File) {
        check(apk.isFile) { "Download is missing" }
        verify(apk)
        val installer = pm.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setAppPackageName(pkg)
            setSize(apk.length())
            setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }
        val id = installer.createSession(params)
        installer.openSession(id).use { session ->
            session.openWrite("base.apk", 0, apk.length()).use { out ->
                apk.inputStream().use { it.copyTo(out) }
                session.fsync(out)
            }
            val status = PendingIntent.getBroadcast(
                activity, id, Intent(action).setPackage(pkg),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE,
            )
            // AMN is stopped to be replaced; UpdatedReceiver opens it again afterwards.
            UpdatedReceiver.expectRelaunch(activity)
            session.commit(status.intentSender)
        }
    }

    /** Same app, newer, same signing key. Android checks the key too; this gives a clear message. */
    private fun verify(apk: File) {
        val flags = PackageManager.PackageInfoFlags.of(PackageManager.GET_SIGNING_CERTIFICATES.toLong())
        val theirs = pm.getPackageArchiveInfo(apk.path, flags) ?: error("Download is not a valid APK")
        val mine = pm.getPackageInfo(pkg, flags)
        check(theirs.packageName == pkg) { "APK is for ${theirs.packageName}, not $pkg" }
        check(theirs.longVersionCode > mine.longVersionCode) {
            "APK build ${theirs.longVersionCode} is not newer than ${mine.longVersionCode}"
        }
        val a = mine.signingInfo?.apkContentsSigners?.toSet()
        val b = theirs.signingInfo?.apkContentsSigners?.toSet()
        if (a != null && b != null) check(a == b) { "APK is signed with a different key" }
    }

    private fun report(status: String, message: String?) {
        main.post { channel.invokeMethod("installStatus", mapOf("status" to status, "message" to message)) }
    }
}
