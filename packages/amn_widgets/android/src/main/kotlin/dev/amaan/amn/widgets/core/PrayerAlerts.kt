package dev.amaan.amn.widgets.core

import org.json.JSONObject
import java.time.Duration
import java.time.Instant
import java.time.LocalDate

/** What an alert is about: the time coming up, the time itself, the iqamah, or Friday's sermon. */
enum class AlertKind { EARLY, TIME, IQAMAH, JUMUAH }

/** One alert: goes off at [at], about [target] (the adhan, or the iqamah or Jumu'ah). */
data class PrayerAlert(val kind: AlertKind, val prayer: PrayerTime, val at: Instant, val target: Instant, val sound: String) {
    fun title(now: Instant): String {
        // Counted from now rather than from the setting, so a late alert still tells the truth.
        val min = (Duration.between(now, target).seconds + 59) / 60
        val name = prayer.prayer.label
        val left = "in $min ${if (min == 1L) "minute" else "minutes"}"
        return when (kind) {
            AlertKind.EARLY -> if (min > 0) "$name $left" else "Time for $name"
            AlertKind.TIME -> "Time for $name"
            AlertKind.IQAMAH -> if (min > 0) "$name iqamah $left" else "$name iqamah now"
            AlertKind.JUMUAH -> if (min > 0) "Jumu'ah $left" else "Jumu'ah now"
        }
    }
}

/** One prayer's alerts. Minutes are before the adhan ([early]) or the iqamah ([iqamah], 0 for on the dot); null is off. */
data class PrayerAlertSettings(
    val atTime: Boolean = true,
    val early: Int? = 10,
    val iqamah: Int? = null,
    val sound: String = AlertSettings.DEFAULT_SOUND,
    /** For the early and iqamah reminders. */
    val reminderSound: String = AlertSettings.DEFAULT_REMINDER,
)

/** Every alert setting. Nothing goes off until [enabled]. */
data class AlertSettings(
    val enabled: Boolean = false,
    /** Play as an alarm, so silent mode doesn't mute it. */
    val loud: Boolean = false,
    val prayers: Map<Prayer, PrayerAlertSettings> = emptyMap(),
    /** Minutes before 12:45 on Fridays; null is off. */
    val jumuah: Int? = null,
    val jumuahSound: String = DEFAULT_REMINDER,
) {
    fun of(p: Prayer) = prayers[p] ?: PrayerAlertSettings()

    /** Every sound in use, so channels for the others can go. */
    fun sounds(): Set<String> = Prayer.entries.filter { it.isPrayer }.flatMap { listOf(of(it).sound, of(it).reminderSound) }.toSet() + jumuahSound

    fun toMap(): Map<String, Any?> = mapOf(
        "enabled" to enabled, "loud" to loud, "jumuah" to jumuah, "jumuahSound" to jumuahSound,
        "prayers" to Prayer.entries.filter { it.isPrayer }.associate { p ->
            val s = of(p)
            p.name.lowercase() to mapOf(
                "atTime" to s.atTime, "early" to s.early, "iqamah" to s.iqamah,
                "sound" to s.sound, "reminderSound" to s.reminderSound,
            )
        },
    )

    companion object {
        // Sounds of nature, not instruments or bells.
        const val DEFAULT_SOUND = "clip:birdsong"
        const val DEFAULT_REMINDER = "clip:knock"

        /** The longest lead a reminder can have, in minutes. */
        const val MAX_LEAD = 180

        fun fromMap(m: Map<*, *>): AlertSettings {
            fun lead(v: Any?) = (v as? Number)?.toInt()?.coerceIn(0, MAX_LEAD)
            val prayers = m["prayers"] as? Map<*, *> ?: emptyMap<Any, Any>()
            return AlertSettings(
                enabled = m["enabled"] as? Boolean ?: false,
                loud = m["loud"] as? Boolean ?: false,
                jumuah = lead(m["jumuah"]),
                jumuahSound = m["jumuahSound"] as? String ?: DEFAULT_REMINDER,
                prayers = Prayer.entries.mapNotNull { p ->
                    val s = prayers[p.name.lowercase()] as? Map<*, *> ?: return@mapNotNull null
                    p to PrayerAlertSettings(
                        atTime = s["atTime"] as? Boolean ?: true,
                        early = lead(s["early"])?.takeIf { it > 0 },
                        iqamah = lead(s["iqamah"]),
                        sound = s["sound"] as? String ?: DEFAULT_SOUND,
                        reminderSound = s["reminderSound"] as? String ?: DEFAULT_REMINDER,
                    )
                }.toMap(),
            )
        }

        fun fromJson(json: String): AlertSettings = fromMap(JSONObject(json).toPlainMap())

        private fun JSONObject.toPlainMap(): Map<String, Any?> = keys().asSequence().associateWith { k ->
            when (val v = get(k)) {
                is JSONObject -> v.toPlainMap()
                JSONObject.NULL -> null
                else -> v
            }
        }
    }

    // JSONObject leaves out nulls, which read back as off.
    fun toJson(): String = JSONObject(toMap()).toString()
}

/** Works out which alerts go off when. */
object PrayerAlerts {
    /** The alerts that go off soonest after [after]; usually one, more if they fall on the same minute. Empty when all are off. */
    fun next(table: PrayerTimetable, zone: Int, s: AlertSettings, after: Instant): List<PrayerAlert> {
        if (!s.enabled) return emptyList()
        val today = PrayerTimetable.uaeDate(after)
        // Fridays come once a week, so a Jumu'ah reminder alone can be over a week off.
        // Days don't overlap: Fajr is never before 03:58, so even MAX_LEAD ahead of it is the same day.
        for (d in 0L..8L) {
            val due = day(table, zone, s, today.plusDays(d)).filter { it.at.isAfter(after) }
            val first = due.minOfOrNull { it.at } ?: continue
            return due.filter { it.at == first }
        }
        return emptyList()
    }

    /** The alerts that go off exactly at [at]. */
    fun at(table: PrayerTimetable, zone: Int, s: AlertSettings, at: Instant): List<PrayerAlert> =
        next(table, zone, s, at.minusMillis(1)).filter { it.at == at }

    private fun day(table: PrayerTimetable, zone: Int, s: AlertSettings, date: LocalDate): List<PrayerAlert> =
        table.day(zone, date).filter { it.prayer.isPrayer }.flatMap { pt ->
            val p = s.of(pt.prayer)
            val iqamah = PrayerTimetable.iqamah(pt)!!
            buildList {
                p.early?.let { add(PrayerAlert(AlertKind.EARLY, pt, pt.at.minusSeconds(it * 60L), pt.at, p.reminderSound)) }
                if (p.atTime) add(PrayerAlert(AlertKind.TIME, pt, pt.at, pt.at, p.sound))
                if (iqamah.jumuah) {
                    // Friday: Jumu'ah has its own reminder in place of Dhuhr's iqamah.
                    s.jumuah?.let { add(PrayerAlert(AlertKind.JUMUAH, pt, iqamah.at.minusSeconds(it * 60L), iqamah.at, s.jumuahSound)) }
                } else {
                    p.iqamah?.let {
                        // Never before the adhan, however short the wait (Maghrib's is 6 minutes).
                        val at = maxOf(iqamah.at.minusSeconds(it * 60L), pt.at.plusSeconds(60))
                        add(PrayerAlert(AlertKind.IQAMAH, pt, at, iqamah.at, p.reminderSound))
                    }
                }
            }
        }
}
