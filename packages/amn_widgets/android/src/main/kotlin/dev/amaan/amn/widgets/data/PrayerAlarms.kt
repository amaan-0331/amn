package dev.amaan.amn.widgets.data

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.Uri
import android.text.format.DateFormat
import android.util.Log
import dev.amaan.amn.widgets.R
import dev.amaan.amn.widgets.core.AlertKind
import dev.amaan.amn.widgets.core.AlertSettings
import dev.amaan.amn.widgets.core.PrayerAlert
import dev.amaan.amn.widgets.core.PrayerAlerts
import dev.amaan.amn.widgets.core.PrayerTimetable
import dev.amaan.amn.widgets.glance.PrayerWidget
import dev.amaan.amn.widgets.glance.clock
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.time.Instant
import java.time.format.DateTimeFormatter

/** Alert settings, as one JSON string. */
class AlertStore(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences("amn_prayer_alerts", Context.MODE_PRIVATE)

    fun load(): AlertSettings = prefs.getString("settings", null)
        ?.let { json -> runCatching { AlertSettings.fromJson(json) }.onFailure { Log.w("AmnWidgets", "Bad alert settings", it) }.getOrNull() }
        ?: AlertSettings()

    fun save(s: AlertSettings) = prefs.edit().putString("settings", s.toJson()).apply()
}

/**
 * Prayer alerts. Only the next one is ever set as an alarm; when it goes off it posts its
 * notification and sets the one after. An alarm clock rather than a plain exact alarm: it's the
 * one kind Doze never holds back, at the cost of the alarm icon in the status bar.
 */
object PrayerAlarms {
    /** Alerts later than this (the phone was off, or its clock jumped) are dropped, not shown. */
    private const val STALE_MS = 15 * 60_000L
    private const val EXTRA_DUE = "due"

    suspend fun schedule(context: Context, after: Instant = Instant.now()) = withContext(Dispatchers.Default) {
        val alarms = context.getSystemService(AlarmManager::class.java)
        val settings = AlertStore(context).load()
        val next = if (!settings.enabled) null else PrayerStore(context).let {
            PrayerAlerts.next(it.timetable(), it.area().zone, settings, after).firstOrNull()
        }
        if (next == null) return@withContext alarms.cancel(pending(context, 0))
        val due = next.at.toEpochMilli()
        alarms.setAlarmClock(AlarmManager.AlarmClockInfo(due, openPrayerPage(context)), pending(context, due))
    }

    private fun pending(context: Context, due: Long) = PendingIntent.getBroadcast(
        context, 0, Intent(context, Receiver::class.java).putExtra(EXTRA_DUE, due),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    class Receiver : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val due = Instant.ofEpochMilli(intent.getLongExtra(EXTRA_DUE, 0))
            async {
                val now = Instant.now()
                val oldest = now.minusMillis(STALE_MS)
                try {
                    if (due.isAfter(oldest)) {
                        val store = PrayerStore(context)
                        val settings = AlertStore(context).load()
                        // The same minute can hold two (Asr's iqamah and Maghrib's early one, say); the later prayer's wins.
                        PrayerAlerts.at(store.timetable(), store.area().zone, settings, due).maxByOrNull { it.target }
                            ?.let { AlertNotifications.show(context, it, settings, now) }
                    }
                } finally {
                    // From the one just handled, so one that came due meanwhile still goes off.
                    schedule(context, maxOf(due, oldest))
                }
            }
        }
    }

    /** Android drops alarms on a restart and an app update; set the next one again. */
    class RestoreReceiver : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == Intent.ACTION_BOOT_COMPLETED || intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) async { schedule(context) }
        }
    }

    private fun BroadcastReceiver.async(work: suspend () -> Unit) {
        val pending = goAsync()
        CoroutineScope(Dispatchers.Default).launch {
            try {
                work()
            } finally {
                pending.finish()
            }
        }
    }
}

/**
 * The sounds an alert can have: "clip:<name>" (bundled), "uri:<content uri>" (one of the phone's),
 * "vibrate" or "silent".
 */
object AlertSounds {
    /** Bundled clips: nature and wood, no instruments or bells. Sources are in the README. */
    val CLIPS = mapOf(
        "clip:birdsong" to ("Birdsong" to R.raw.amn_birdsong),
        "clip:quail" to ("Quail call" to R.raw.amn_quail),
        "clip:water" to ("Water" to R.raw.amn_water),
        "clip:knock" to ("Knock on wood" to R.raw.amn_knock),
    )

    /** Null for vibrate and silent. By name, not number: numbers change between builds, and channels outlive them. */
    fun uri(context: Context, sound: String): Uri? = when {
        sound.startsWith("uri:") -> Uri.parse(sound.removePrefix("uri:"))
        sound in CLIPS -> Uri.parse("android.resource://${context.packageName}/raw/${context.resources.getResourceEntryName(CLIPS.getValue(sound).second)}")
        else -> null
    }

    fun name(context: Context, sound: String): String = when {
        sound == "vibrate" -> "Vibrate only"
        sound == "silent" -> "Silent"
        sound.startsWith("uri:") -> runCatching { RingtoneManager.getRingtone(context, uri(context, sound))?.getTitle(context) }.getOrNull() ?: "Phone sound"
        else -> CLIPS[sound]?.first ?: "Birdsong"
    }

    fun attributes(loud: Boolean): AudioAttributes = AudioAttributes.Builder()
        .setUsage(if (loud) AudioAttributes.USAGE_ALARM else AudioAttributes.USAGE_NOTIFICATION)
        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
        .build()
}

object AlertNotifications {
    private const val PREFIX = "prayer_alert:"

    /** One notification for all alerts: "Asr in 10 minutes" gives way to "Time for Asr". */
    private const val ID = 7301

    fun allowed(context: Context) =
        context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED &&
            context.getSystemService(NotificationManager::class.java).areNotificationsEnabled()

    // A channel's sound is fixed once it's made, so each sound (and loudness) has its own.
    private fun channelId(sound: String, loud: Boolean) = "$PREFIX${if (loud) "loud" else "normal"}:$sound"

    private fun ensureChannel(context: Context, sound: String, loud: Boolean): String {
        val id = channelId(sound, loud)
        val channel = NotificationChannel(id, "Prayer alerts · ${AlertSounds.name(context, sound)}", NotificationManager.IMPORTANCE_HIGH)
        channel.setSound(AlertSounds.uri(context, sound), AlertSounds.attributes(loud))
        channel.enableVibration(sound != "silent")
        channel.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        context.getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        return id
    }

    /** Removes the channels of sounds no longer in use. */
    fun prune(context: Context, s: AlertSettings) {
        val mgr = context.getSystemService(NotificationManager::class.java)
        val keep = s.sounds().map { channelId(it, s.loud) }.toSet()
        mgr.notificationChannels.filter { it.id.startsWith(PREFIX) && it.id !in keep }.forEach { mgr.deleteNotificationChannel(it.id) }
    }

    fun show(context: Context, alert: PrayerAlert, s: AlertSettings, now: Instant) {
        if (!allowed(context)) return
        val area = PrayerStore(context).area().name
        val at = time(context, alert.target)
        val text = when (alert.kind) {
            AlertKind.TIME -> PrayerTimetable.iqamah(alert.prayer)?.let {
                "$at · ${if (it.jumuah) "Jumu'ah" else "Iqamah"} at ${time(context, it.at)}"
            } ?: at
            else -> at
        }
        val n = Notification.Builder(context, ensureChannel(context, alert.sound, s.loud))
            .setSmallIcon(R.drawable.amn_ic_prayer)
            .setContentTitle(alert.title(now))
            .setContentText("$text · $area")
            .setContentIntent(openPrayerPage(context))
            .setCategory(if (s.loud) Notification.CATEGORY_ALARM else Notification.CATEGORY_REMINDER)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setShowWhen(true)
            .setTimeoutAfter(60 * 60_000L)
            .build()
        val mgr = context.getSystemService(NotificationManager::class.java)
        mgr.cancel(ID)
        mgr.notify(ID, n)
    }

    /** UAE time, in the phone's 12- or 24-hour style. */
    private fun time(context: Context, at: Instant): String {
        val hhmm = at.atOffset(PrayerTimetable.UAE_OFFSET).format(DateTimeFormatter.ofPattern("HH:mm"))
        val (t, half) = clock(hhmm, DateFormat.is24HourFormat(context))
        return "$t $half".trim()
    }
}

/** Opens the app on its prayer page, like a tap on the prayer widget. */
private fun openPrayerPage(context: Context): PendingIntent = PendingIntent.getActivity(
    context, 0,
    (context.packageManager.getLaunchIntentForPackage(context.packageName) ?: Intent())
        .putExtra(PrayerWidget.EXTRA_ROUTE, "/prayer")
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK),
    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
)
