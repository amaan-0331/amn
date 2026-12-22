package dev.amaan.amn.widgets.core

import dev.amaan.amn.widgets.data.PrayerBundle
import java.io.File
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** Dubai (zone 69). 24 Oct 2026 is a Saturday: 05:04, 12:06, 15:19, 17:48, 19:02. */
class PrayerAlertsTest {
    private val table = PrayerTimetable(PrayerBundle.parse(File("src/main/assets/prayer/uae.json").readText()).zones)

    private val off = PrayerAlertSettings(atTime = false, early = null, iqamah = null)
    private fun only(vararg p: Pair<Prayer, PrayerAlertSettings>, jumuah: Int? = null) =
        AlertSettings(enabled = true, jumuah = jumuah, prayers = Prayer.entries.associateWith { off } + p)

    private fun uae(s: String) = Instant.parse("${s}:00+04:00")

    private fun next(s: AlertSettings, after: String) = PrayerAlerts.next(table, 69, s, uae(after))

    @Test
    fun `nothing goes off until alerts are on, or when every one is off`() {
        assertTrue(next(AlertSettings(), "2026-10-24T10:00").isEmpty())
        assertTrue(next(only(), "2026-10-24T10:00").isEmpty())
    }

    @Test
    fun `early, then the time, then the iqamah`() {
        val s = only(Prayer.ASR to PrayerAlertSettings(early = 10, iqamah = 5))
        val seen = generateSequence(next(s, "2026-10-24T10:00").single()) { PrayerAlerts.next(table, 69, s, it.at).single() }.take(4).toList()
        assertEquals(listOf(AlertKind.EARLY, AlertKind.TIME, AlertKind.IQAMAH, AlertKind.EARLY), seen.map { it.kind })
        assertEquals(listOf("2026-10-24T15:09", "2026-10-24T15:19", "2026-10-24T15:34").map(::uae), seen.take(3).map { it.at })
        assertEquals(listOf("Asr in 10 minutes", "Time for Asr", "Asr iqamah in 5 minutes"), seen.take(3).map { it.title(it.at) })
    }

    @Test
    fun `the longest lead stays on its prayer's day, all year`() {
        val earliest = (1L..366L).minOf { table.day(69, java.time.LocalDate.of(2027, 12, 31).plusDays(it)).first().hhmm }
        assertTrue(earliest >= "03:00", earliest)
        val s = only(Prayer.FAJR to off.copy(early = 180))
        assertEquals(uae("2026-10-25T02:04"), next(s, "2026-10-24T23:30").single().at)
    }

    @Test
    fun `an iqamah reminder never comes before the adhan`() {
        // Maghrib 17:48, iqamah 17:54.
        assertEquals(uae("2026-10-24T17:49"), next(only(Prayer.MAGHRIB to off.copy(iqamah = 15)), "2026-10-24T17:00").single().at)
    }

    @Test
    fun `Friday has Jumu'ah in place of Dhuhr's iqamah`() {
        val s = only(Prayer.DHUHR to off.copy(iqamah = 0), jumuah = 30)
        val friday = next(s, "2026-10-29T13:00").single()
        assertEquals(AlertKind.JUMUAH, friday.kind)
        assertEquals(uae("2026-10-30T12:15"), friday.at)
        assertEquals("Jumu'ah in 30 minutes", friday.title(friday.at))
        assertEquals(AlertKind.IQAMAH, PrayerAlerts.next(table, 69, s, friday.at).single().kind)
        // On its own, it's found a week off.
        assertEquals(uae("2026-11-06T12:15"), next(only(jumuah = 30), "2026-10-30T12:15").single().at)
    }

    @Test
    fun `at finds what next set`() {
        val s = AlertSettings(enabled = true)
        val n = next(s, "2026-10-24T10:00")
        assertEquals(n, PrayerAlerts.at(table, 69, s, n.first().at))
        assertTrue(PrayerAlerts.at(table, 69, s, n.first().at.plusSeconds(1)).isEmpty())
    }

    @Test
    fun `a late alert counts from now`() {
        val a = next(only(Prayer.ASR to off.copy(early = 10)), "2026-10-24T10:00").single()
        assertEquals("Asr in 7 minutes", a.title(uae("2026-10-24T15:12")))
        assertEquals("Asr in 1 minute", a.title(uae("2026-10-24T15:18")))
        assertEquals("Time for Asr", a.title(uae("2026-10-24T15:20")))
    }

    @Test
    fun `settings survive saving, off included`() {
        val s = AlertSettings(
            enabled = true, loud = true, jumuah = 45, jumuahSound = "uri:content://x/1",
            prayers = Prayer.entries.filter { it.isPrayer }.associateWith { PrayerAlertSettings(early = null, iqamah = 0, sound = "vibrate") },
        )
        assertEquals(s, AlertSettings.fromJson(s.toJson()))
        assertEquals(null, AlertSettings.fromJson(s.copy(jumuah = null).toJson()).jumuah)
    }
}
