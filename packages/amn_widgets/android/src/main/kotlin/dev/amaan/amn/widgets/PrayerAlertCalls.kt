package dev.amaan.amn.widgets

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.media.Ringtone
import android.media.RingtoneManager
import android.net.Uri
import android.os.PowerManager
import android.provider.Settings
import dev.amaan.amn.widgets.core.AlertKind
import dev.amaan.amn.widgets.core.AlertSettings
import dev.amaan.amn.widgets.core.Prayer
import dev.amaan.amn.widgets.core.PrayerAlert
import dev.amaan.amn.widgets.core.PrayerTimetable
import dev.amaan.amn.widgets.data.AlertNotifications
import dev.amaan.amn.widgets.data.AlertSounds
import dev.amaan.amn.widgets.data.AlertStore
import dev.amaan.amn.widgets.data.PrayerAlarms
import dev.amaan.amn.widgets.data.PrayerStore
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import java.time.Instant

/** The "alerts…" calls on the amn/widgets channel, for the app's prayer alerts page. */
class PrayerAlertCalls(private val context: Context, private val scope: CoroutineScope) :
    PluginRegistry.ActivityResultListener, PluginRegistry.RequestPermissionsResultListener {
    private var binding: ActivityPluginBinding? = null
    private var picking: MethodChannel.Result? = null
    private var asking: MethodChannel.Result? = null
    private var playing: Ringtone? = null

    fun attach(b: ActivityPluginBinding) {
        binding = b
        b.addActivityResultListener(this)
        b.addRequestPermissionsResultListener(this)
    }

    fun detach() {
        binding?.removeActivityResultListener(this)
        binding?.removeRequestPermissionsResultListener(this)
        binding = null
        playing?.stop()
    }

    /** False if [call] isn't one of these. */
    fun handle(call: MethodCall, result: MethodChannel.Result): Boolean {
        when (call.method) {
            "alertsLoad" -> result.success(state())

            "alertsSave" -> {
                val s = AlertSettings.fromMap(call.arguments as Map<*, *>)
                AlertStore(context).save(s)
                AlertNotifications.prune(context, s)
                scope.launch {
                    PrayerAlarms.schedule(context)
                    result.success(null)
                }
            }

            // Posts a prayer's alert now, exactly as it will arrive.
            "alertsTest" -> {
                val s = AlertStore(context).load()
                val store = PrayerStore(context)
                val now = Instant.now()
                val prayer = Prayer.valueOf(call.argument<String>("prayer")!!.uppercase())
                val pt = store.timetable().day(store.area().zone, PrayerTimetable.uaeDate(now)).first { it.prayer == prayer }
                AlertNotifications.show(context, PrayerAlert(AlertKind.TIME, pt, now, pt.at, s.of(prayer).sound), s, now)
                result.success(null)
            }

            "alertsPlay" -> {
                playing?.stop()
                playing = AlertSounds.uri(context, call.argument<String>("sound")!!)?.let { RingtoneManager.getRingtone(context, it) }?.apply {
                    audioAttributes = AlertSounds.attributes(call.argument<Boolean>("loud") ?: false)
                    play()
                }
                result.success(null)
            }

            "alertsStop" -> {
                playing?.stop()
                playing = null
                result.success(null)
            }

            "alertsPickSound" -> {
                val host = binding?.activity ?: return true.also { result.success(null) }
                picking?.success(null)
                picking = result
                val current = call.argument<String>("sound")?.takeIf { it.startsWith("uri:") }?.let { AlertSounds.uri(context, it) }
                val pick = Intent(RingtoneManager.ACTION_RINGTONE_PICKER)
                    .putExtra(RingtoneManager.EXTRA_RINGTONE_TYPE, RingtoneManager.TYPE_NOTIFICATION or RingtoneManager.TYPE_ALARM)
                    .putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_SILENT, false)
                    .putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_DEFAULT, false)
                    .putExtra(RingtoneManager.EXTRA_RINGTONE_EXISTING_URI, current)
                runCatching { host.startActivityForResult(pick, PICK) }.onFailure { picking = null; result.success(null) }
            }

            "alertsAskNotifications" -> {
                val host = binding?.activity
                if (host == null || AlertNotifications.allowed(context)) return true.also { result.success(AlertNotifications.allowed(context)) }
                asking?.success(false)
                asking = result
                host.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), ASK)
            }

            "alertsOpenNotificationSettings" -> {
                open(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName))
                result.success(null)
            }

            "alertsAllowBackground" -> {
                // AMN is installed from GitHub, so Play's limits on this dialog don't apply.
                @SuppressLint("BatteryLife")
                val ask = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:${context.packageName}"))
                open(ask)
                result.success(null)
            }

            else -> return false
        }
        return true
    }

    private fun state(): Map<String, Any?> {
        val s = AlertStore(context).load()
        return mapOf(
            "settings" to s.toMap(),
            "clips" to AlertSounds.CLIPS.map { (id, clip) -> mapOf("id" to id, "name" to clip.first) },
            "names" to s.sounds().associateWith { AlertSounds.name(context, it) },
            "allowed" to AlertNotifications.allowed(context),
            "background" to context.getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(context.packageName),
        )
    }

    private fun open(intent: Intent) {
        runCatching { binding?.activity?.startActivity(intent) }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != PICK) return false
        val uri = if (resultCode == Activity.RESULT_OK) data?.getParcelableExtra(RingtoneManager.EXTRA_RINGTONE_PICKED_URI, Uri::class.java) else null
        val id = uri?.let { "uri:$it" }
        picking?.success(id?.let { mapOf("id" to it, "name" to AlertSounds.name(context, it)) })
        picking = null
        return true
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray): Boolean {
        if (requestCode != ASK) return false
        asking?.success(AlertNotifications.allowed(context))
        asking = null
        return true
    }

    private companion object {
        const val PICK = 7302
        const val ASK = 7303
    }
}
