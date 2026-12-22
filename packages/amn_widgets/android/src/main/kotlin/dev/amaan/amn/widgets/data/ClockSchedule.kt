package dev.amaan.amn.widgets.data

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import androidx.work.workDataOf
import dev.amaan.amn.widgets.core.ClockTimeline
import dev.amaan.amn.widgets.core.SunDay
import dev.amaan.amn.widgets.core.SunTimes
import dev.amaan.amn.widgets.glance.ClockWidget
import dev.amaan.amn.widgets.glance.ClockWidgetReceiver
import dev.amaan.amn.widgets.glance.glanceIdOf
import dev.amaan.amn.widgets.glance.WeatherWidget
import dev.amaan.amn.widgets.glance.redraw
import dev.amaan.amn.widgets.glance.redrawAll
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.concurrent.TimeUnit

/** Sunrise/sunset for a clock's city, from its coordinates when known. */
fun ClockSettings.sun(): (LocalDate) -> SunDay? {
    val zone = zoneOrPhone()
    val la = lat
    val lo = lon
    return { d -> if (la != null && lo != null) SunTimes.compute(d, la, lo, zone) else null }
}

fun ClockSettings.zoneOrPhone(): ZoneId = timeZone?.let { runCatching { ZoneId.of(it) }.getOrNull() } ?: ZoneId.systemDefault()

/** Redraws a clock widget at its next phase change or midnight. The time itself ticks in a TextClock. */
object ClockSchedule {
    private const val KEY_ID = "id"

    fun scheduleNext(context: Context, appWidgetId: Int, s: ClockSettings) {
        val next = ClockTimeline.nextUpdate(Instant.now(), s.zoneOrPhone(), ZoneId.systemDefault(), s.sun())
        val delay = Duration.between(Instant.now(), next).toMillis().coerceAtLeast(0) + 5_000
        WorkManager.getInstance(context).enqueueUniqueWork(
            "amn-clock-$appWidgetId",
            ExistingWorkPolicy.REPLACE,
            OneTimeWorkRequestBuilder<ClockUpdateWorker>()
                .setInitialDelay(delay, TimeUnit.MILLISECONDS)
                .setInputData(workDataOf(KEY_ID to appWidgetId))
                .build(),
        )
    }

    fun cancel(context: Context, appWidgetId: Int) =
        WorkManager.getInstance(context).cancelUniqueWork("amn-clock-$appWidgetId")

    class ClockUpdateWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
        override suspend fun doWork(): Result {
            val id = inputData.getInt(KEY_ID, -1)
            // Not a clock (removed, or the number now belongs to another widget): stop, don't reschedule.
            val glanceId = glanceIdOf(applicationContext, id, ClockWidgetReceiver::class.java) ?: return Result.success()
            ClockWidget().redraw(applicationContext, glanceId)
            scheduleNext(applicationContext, id, WidgetStore(applicationContext).clock(id))
            return Result.success()
        }
    }
}

class TimeChangeReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val pending = goAsync()
        CoroutineScope(Dispatchers.Default).launch {
            try {
                ClockWidget().redrawAll(context)
                WeatherWidget().redrawAll(context)
                PrayerSchedule.redraw(context)
                PrayerAlarms.schedule(context)
            } finally {
                pending.finish()
            }
        }
    }
}
