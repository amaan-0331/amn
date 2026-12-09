package dev.amaan.amn

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager

/**
 * Only for the update from 0.10.x: that version's own updater installs the first version that
 * uses package:self_updater, and set this receiver's flag, not the package's. Once every phone
 * runs 0.11.0 or later nothing sets the flag any more, so this can be deleted (with its manifest
 * entry).
 *
 * Opens AMN again after it updated itself (AppUpdater): Android stops the app to replace it.
 *
 * Android may block an activity start from the background. So this also posts an "AMN updated"
 * notification (if notifications are allowed), which AMN removes when it opens. Updates from
 * elsewhere (adb, a manual install) don't set the flag, so they don't reopen AMN.
 */
class UpdatedReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val since = prefs.getLong(KEY, 0)
        prefs.edit().remove(KEY).apply()
        // Only right after an update AMN started (an install that failed leaves a stale flag).
        if (since == 0L || System.currentTimeMillis() - since > 30 * 60_000) return

        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)!!
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        notify(context, launch)
        runCatching { context.startActivity(launch) }
    }

    private fun notify(context: Context, launch: Intent) {
        if (context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
        val nm = context.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel(CHANNEL, "App updates", NotificationManager.IMPORTANCE_HIGH))
        val version = runCatching {
            context.packageManager.getPackageInfo(context.packageName, PackageManager.PackageInfoFlags.of(0)).versionName
        }.getOrNull()
        val open = PendingIntent.getActivity(context, 0, launch, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        nm.notify(
            NOTICE,
            Notification.Builder(context, CHANNEL)
                .setSmallIcon(android.R.drawable.stat_sys_download_done)
                .setContentTitle(if (version != null) "AMN updated to $version" else "AMN updated")
                .setContentText("Tap to open")
                .setContentIntent(open)
                .setAutoCancel(true)
                .build(),
        )
    }

    companion object {
        private const val PREFS = "amn_updater"
        private const val KEY = "relaunch_since"
        private const val CHANNEL = "updates"
        private const val NOTICE = 4104

        fun expectRelaunch(context: Context) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putLong(KEY, System.currentTimeMillis()).commit()
        }

        fun clearNotice(context: Context) {
            context.getSystemService(NotificationManager::class.java).cancel(NOTICE)
        }
    }
}
