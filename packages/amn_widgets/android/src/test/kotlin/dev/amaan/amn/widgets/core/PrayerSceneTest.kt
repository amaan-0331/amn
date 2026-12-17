package dev.amaan.amn.widgets.core

import dev.amaan.amn.widgets.data.PrayerBundle
import java.io.File
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class PrayerSceneTest {
    private val table = PrayerTimetable(PrayerBundle.parse(File("src/main/assets/prayer/uae.json").readText()).zones)

    /** Dubai on 24 Oct 2026 at [hhmm] UAE time: 05:04 06:18 12:06 15:19 17:48 19:02. */
    private fun at(hhmm: String) = Instant.parse("2026-10-24T${hhmm}:00+04:00")
    private fun moment(hhmm: String) = PrayerMoment.of(table, 69, at(hhmm))

    @Test
    fun `sky follows the day's times`() {
        assertEquals(
            listOf(PrayerSky.ISHA, PrayerSky.FAJR, PrayerSky.MORNING, PrayerSky.DHUHR, PrayerSky.ASR, PrayerSky.MAGHRIB, PrayerSky.ISHA),
            listOf("02:00", "05:04", "06:18", "12:06", "15:19", "17:48", "19:02").map { moment(it).sky },
        )
    }

    @Test
    fun `sun crosses from sunrise to maghrib, moon from maghrib to sunrise`() {
        assertEquals(0f, moment("06:18").orb)
        assertEquals(.5f, moment("12:03").orb, .01f)
        assertEquals(0f, moment("17:48").orb)
        // Night is 17:48 to 06:18 (750 min); midnight is 372 min in.
        assertEquals(372f / 750, moment("00:00").orb, .001f)
        assertEquals(Prayer.DHUHR, moment("06:18").next.prayer)
    }

    @Test
    fun `redraws at the next time or quarter hour, whichever is first`() {
        assertEquals(at("10:15"), PrayerMoment.nextRedraw(table, 69, at("10:02")))
        assertEquals(at("06:18"), PrayerMoment.nextRedraw(table, 69, at("06:16")))
        assertEquals(at("06:30"), PrayerMoment.nextRedraw(table, 69, at("06:18")))
        assertEquals(at("19:02"), PrayerMoment.nextRedraw(table, 69, at("19:01")))
    }

    @Test
    fun `from adhan to iqamah, the countdown waits for the iqamah`() {
        // 25 after Fajr, 20 after Dhuhr, Asr and Isha, 6 after Maghrib; none after sunrise.
        val waits = listOf(
            Triple("05:04", "05:28", "05:29"), Triple("12:06", "12:25", "12:26"), Triple("15:19", "15:38", "15:39"),
            Triple("17:48", "17:53", "17:54"), Triple("19:02", "19:21", "19:22"),
        )
        for ((adhan, before, iqamah) in waits) {
            assertEquals(at(iqamah), moment(adhan).iqamah?.at, adhan)
            assertEquals(at(iqamah), moment(before).iqamah?.at, before)
            assertNull(moment(iqamah).iqamah, iqamah)
        }
        assertEquals(Prayer.ASR, moment("15:30").iqamah?.prayer)
        // The big time is still the next prayer.
        assertEquals(Prayer.MAGHRIB, moment("15:30").next.prayer)
        assertNull(moment("06:18").iqamah)
        assertNull(moment("15:18").iqamah)
        assertNull(moment("02:00").iqamah)
    }

    @Test
    fun `redraws at an iqamah, so the countdown goes back to the next prayer`() {
        assertEquals(at("15:39"), PrayerMoment.nextRedraw(table, 69, at("15:31")))
        assertEquals(at("17:54"), PrayerMoment.nextRedraw(table, 69, at("17:48")))
        assertEquals(at("05:29"), PrayerMoment.nextRedraw(table, 69, at("05:16")))
    }

    @Test
    fun `on a Friday Dhuhr waits for Jumu'ah, at a quarter to one`() {
        // Friday 23 Oct 2026 in Dubai: Dhuhr 12:06.
        val friday = { hhmm: String -> Instant.parse("2026-10-23T${hhmm}:00+04:00") }
        val m = PrayerMoment.of(table, 69, friday("12:10"))
        assertEquals(friday("12:45"), m.iqamah?.at)
        assertTrue(m.iqamah!!.jumuah)
        assertNull(PrayerMoment.of(table, 69, friday("12:45")).iqamah)
        assertEquals(friday("12:45"), PrayerMoment.nextRedraw(table, 69, friday("12:40")))
        // Asr keeps its 20 minutes.
        assertEquals(false, PrayerMoment.of(table, 69, friday("15:20")).iqamah?.jumuah)
        // Ghweafat Sila on Friday 23 Jan 2026: Dhuhr 12:47, after Jumu'ah, so there's nothing to wait for.
        val late = Instant.parse("2026-01-23T12:50:00+04:00")
        assertEquals("12:47", table.day(50, PrayerTimetable.uaeDate(late))[Prayer.DHUHR.ordinal].hhmm)
        assertNull(PrayerMoment.of(table, 50, late).iqamah)
    }

    @Test
    fun `the light never leaves text unreadable`() {
        for (sky in PrayerSky.entries) for (dark in listOf(false, true)) {
            val pal = Palettes.prayer(sky, dark)
            assertTrue(Palettes.contrast(pal.accent, pal.base.top) >= Palettes.MIN_CONTRAST, "$sky accent")
            // The 4×1, and One UI's 5×1 (4.43:1).
            for (w in listOf(PrayerDesign.W, 625f)) for (f in listOf(0f, .25f, .5f, .75f, 1f)) {
                val orb = PrayerDesign.orb(f, w)
                val light = SkyLight.of(sky).readable(pal.base, orb, w)
                val worst = PrayerDesign.textPoints(w).minOf { (x, y) -> Palettes.contrast(pal.base.ink, light.skyAt(pal.base, x, y, orb)) }
                assertTrue(worst >= Palettes.MIN_CONTRAST || light.alpha == 0f, "$sky dark=$dark w=$w f=$f: $worst")
            }
        }
    }

    @Test
    fun `the light only dims where it must`() {
        // Morning's warm light behind dark text only helps, so it stays at full strength.
        val pal = Palettes.prayer(PrayerSky.MORNING, false)
        val orb = PrayerDesign.orb(.1f, PrayerDesign.W)
        assertEquals(.62f, SkyLight.of(PrayerSky.MORNING).readable(pal.base, orb).alpha)
    }

    @Test
    fun `a 5×1 puts the next prayer on one line, with the grid where it is on a 4×1 from the right`() {
        assertTrue(!PrayerDesign.wide(PrayerDesign.W))
        assertTrue(!PrayerDesign.wide(3.55f * PrayerDesign.H))
        assertTrue(PrayerDesign.wide(4.43f * PrayerDesign.H))
        assertEquals(PrayerDesign.GRID_X, PrayerDesign.gridX(PrayerDesign.W))
        assertEquals(625f - (PrayerDesign.W - PrayerDesign.GRID_X), PrayerDesign.gridX(625f))
        // Centred above the floor: equal space above the countdown and below the 52-unit line.
        val top = PrayerDesign.countdownTop(625f, 52f)
        assertEquals(top - PrayerDesign.TOP, PrayerDesign.H - PrayerDesign.FLOOR - 5 - (top + 19 + 52), .01f)
    }
}
