package dev.amaan.amn.widgets.core

import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneOffset

/** The five prayers, plus sunrise, which ends Fajr's time. Order matches the timetable. */
enum class Prayer(val label: String) {
    FAJR("Fajr"), SUNRISE("Sunrise"), DHUHR("Dhuhr"), ASR("Asr"), MAGHRIB("Maghrib"), ISHA("Isha");

    val isPrayer get() = this != SUNRISE
}

/** One prayer on one day: the exact instant, and the time as Awqaf prints it ("05:04", UAE time). */
data class PrayerTime(val prayer: Prayer, val at: Instant, val hhmm: String)

/** When the congregation stands for [prayer]; [jumuah] on a Friday's Dhuhr. */
data class Iqamah(val prayer: Prayer, val at: Instant, val jumuah: Boolean)

/** A neighbourhood from Awqaf's list, and the timetable zone it follows. */
data class PrayerArea(val emirate: Int, val id: Int, val zone: Int, val name: String, val nameAr: String)

/**
 * The official UAE timetable. Awqaf's table is fixed by day of year, so each zone is one
 * leap year of days: 366 x 6 times x HHMM (see tool/prayer/fetch.py). Mirrors
 * lib/prayer/timetable.dart, which the app's prayer page uses.
 */
class PrayerTimetable(
    /** Zone id to its 366-day string. */
    val zones: Map<Int, String>,
) {
    /** The six times for [zone] on [date], a UAE calendar date. */
    fun day(zone: Int, date: LocalDate): List<PrayerTime> {
        val s = zones.getValue(zone)
        val base = dayIndex(date.monthValue, date.dayOfMonth) * 24
        return Prayer.entries.map { p ->
            val i = base + p.ordinal * 4
            val h = s.substring(i, i + 2).toInt()
            val m = s.substring(i + 2, i + 4).toInt()
            PrayerTime(p, date.atTime(h, m).toInstant(UAE_OFFSET), "${s.substring(i, i + 2)}:${s.substring(i + 2, i + 4)}")
        }
    }

    /** The next prayer (not sunrise) after [now], looking into tomorrow after Isha. */
    fun next(zone: Int, now: Instant): PrayerTime {
        val today = uaeDate(now)
        for (d in listOf(today, today.plusDays(1))) {
            day(zone, d).firstOrNull { it.prayer.isPrayer && it.at.isAfter(now) }?.let { return it }
        }
        error("no prayer within two days")
    }

    /** The prayer whose adhan has been called and whose iqamah hasn't, if it's that time now. */
    fun waiting(zone: Int, now: Instant): Iqamah? = iqamah(current(zone, now))?.takeIf { it.at.isAfter(now) }

    /** The one before [next]: the prayer whose time it is now. */
    fun current(zone: Int, now: Instant): PrayerTime {
        val today = uaeDate(now)
        for (d in listOf(today, today.minusDays(1))) {
            day(zone, d).lastOrNull { it.prayer.isPrayer && !it.at.isAfter(now) }?.let { return it }
        }
        error("no prayer within two days")
    }

    companion object {
        const val DAYS_LENGTH = 366 * 24

        /** UAE time is UTC+4 all year. */
        val UAE_OFFSET: ZoneOffset = ZoneOffset.ofHours(4)

        /** Whether [times] is a well-formed zone string. */
        fun isValid(times: String) = times.length == DAYS_LENGTH && times.all { it in '0'..'9' }

        /** Day of a leap year (0-365): 29 Feb is its own day; other years keep their leap-year index from March. */
        fun dayIndex(month: Int, day: Int) = LocalDate.of(2028, month, day).dayOfYear - 1

        /**
         * Minutes from adhan to iqamah, the same in every UAE mosque. Awqaf's timetable doesn't
         * carry them, so they're kept here.
         */
        val IQAMAH_WAIT = mapOf(Prayer.FAJR to 25L, Prayer.DHUHR to 20L, Prayer.ASR to 20L, Prayer.MAGHRIB to 6L, Prayer.ISHA to 20L)

        /** Friday's sermon and prayer: 12:45 in every UAE mosque since 2 Jan 2026. */
        val JUMUAH: LocalTime = LocalTime.of(12, 45)

        /**
         * [pt]'s iqamah; none for sunrise. On a Friday Dhuhr gives way to Jumu'ah, which can come
         * before the adhan in the far west (Dhuhr up to 12:50); [waiting] then has nothing to show.
         */
        fun iqamah(pt: PrayerTime): Iqamah? {
            val wait = IQAMAH_WAIT[pt.prayer] ?: return null
            val date = uaeDate(pt.at)
            if (pt.prayer == Prayer.DHUHR && date.dayOfWeek == DayOfWeek.FRIDAY) {
                return Iqamah(pt.prayer, date.atTime(JUMUAH).toInstant(UAE_OFFSET), jumuah = true)
            }
            return Iqamah(pt.prayer, pt.at.plusSeconds(wait * 60), jumuah = false)
        }

        /** Today's date in the UAE. */
        fun uaeDate(now: Instant): LocalDate = LocalDateTime.ofInstant(now, UAE_OFFSET).toLocalDate()
    }
}
