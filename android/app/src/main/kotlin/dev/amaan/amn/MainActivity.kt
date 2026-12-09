package dev.amaan.amn

import android.app.NotificationManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import java.io.File

class MainActivity : FlutterActivity() {
    /** A widget tap can open a page directly; see PrayerWidget.EXTRA_ROUTE in amn_widgets. */
    override fun getInitialRoute(): String? = intent.getStringExtra("dev.amaan.amn.ROUTE") ?: super.getInitialRoute()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Left by the old updater (before 0.11.0): the APKs it downloaded, and its "App updates"
        // notification channel. self_updater keeps its own folder and uses "amn_updated".
        File(cacheDir, "updates").deleteRecursively()
        getSystemService(NotificationManager::class.java).deleteNotificationChannel("updates")
    }
}
