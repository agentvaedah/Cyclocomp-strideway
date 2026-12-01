package id.web.agentvaedah.strideway.core.telemetry

import id.web.agentvaedah.strideway.core.geo.Geo
import id.web.agentvaedah.strideway.core.geo.HeadingFilter
import id.web.agentvaedah.strideway.core.model.*
import id.web.agentvaedah.strideway.core.route.ElevationSample
import id.web.agentvaedah.strideway.core.track.*
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import org.junit.jupiter.api.Assertions.*
import org.junit.jupiter.api.Test

class RecordingSafeguardsTest {
    private val athlete = Athlete()
    private val start = LatLon(-6.2, 106.8)
    private val far = Geo.destination(start, 90.0, 5_000.0)
    private val filter = GpsTrackFilter()

    @Test fun `rejected fixes never replace the last good anchor`() {
        filter.accept(start, 1000, 5f, 6.0, 0.0)
        assertNull(filter.accept(LatLon(Double.NaN, 0.0), 1500, 3f, 6.0, null))
        assertNull(filter.accept(LatLon(0.0, 181.0), 1500, 3f, 6.0, null))
        assertNull(filter.accept(start, 900, 3f, 6.0, null))
        assertNull(filter.accept(start, 1500, 65f, 6.0, null))
        assertNull(filter.accept(start, 1500, 4f, 80.0, null))
        assertNull(filter.accept(far, 2000, 4f, 6.0, 140.0))
        assertNotNull(filter.accept(Geo.destination(start, 0.0, 6.0), 2000, 3f, 6.0, 0.0))
    }

    @Test fun `after a long outage two consistent fresh fixes are required`() {
        filter.accept(start, 0, 3f, 5.0, 2.0)
        assertNull(filter.accept(start, 40_000, 3f, 5.0, null))
        assertNull(filter.accept(far, 41_000, 3f, 5.0, null))
        val next = Geo.destination(far, 90.0, 6.0)
        assertTrue(filter.accept(next, 42_000, 3f, 6.0, 90.0)!!.newLeg)
        assertFalse(filter.accept(next, 43_000, 3f, 0.0, null)!!.newLeg)
    }

    @Test fun `motion across north stays north and holding still does not rotate`() {
        val heading = HeadingFilter()
        heading.update(filter.accept(start, 0, 3f, 8.0, 359.0)!!.course, null, 29.0)
        val north = Geo.destination(start, 1.0, 16.0)
        val measured = filter.accept(north, 2000, 3f, 8.0, 178.0)!!.course!!
        val smoothed = heading.update(measured, null, 29.0)!!
        assertTrue(smoothed < 3.0 || smoothed > 357.0)
        assertEquals(measured, filter.accept(north, 3000, 3f, 0.0, 190.0)!!.course)
    }

    @Test fun `both recovery choices preserve checkpoint totals and no downtime becomes movement`() {
        val acc = SessionAccumulator(athlete, Sport.RIDE, 0)
        acc.onLocation(0, start, 10.0, 6.0, false)
        acc.onHeartRate(143, 500)
        acc.onPower(120, 500)
        acc.onLocation(2000, Geo.destination(start, 5.0, 12.0), 12.0, 6.0, false)
        val saved = acc.checkpoint(2000).copy(profile = listOf(ElevationSample(0.0, 10.0)))
        val read = Json.decodeFromString<RideCheckpoint>(Json.encodeToString(saved))
        assertEquals(saved, read)
        val finished = read.finish(athlete, Sport.RIDE, 0)
        assertEquals(2000L, finished.elapsedMs)
        assertEquals(saved.movingMs, finished.movingMs)
        assertEquals(143, finished.avgHeartRate)
        assertEquals(120, finished.avgPowerWatts)
        val resumed = read.resume(athlete, Sport.RIDE, 0, 1_000_000)
        assertEquals(saved.movingMs, resumed.checkpoint(1_020_000).movingMs)
        resumed.onLocation(1_030_000, far, 800.0, 6.0, false)
        val snapshot = resumed.checkpoint(1_030_000)
        assertEquals(saved.distanceM, snapshot.distanceM)
        assertEquals(saved.movingMs, snapshot.movingMs)
        assertEquals(saved.gainM, snapshot.gainM)
        assertEquals(saved.calories, snapshot.calories)
        resumed.onLocation(1_031_000, Geo.destination(far, 90.0, 6.0), 800.0, 6.0, false)
        assertEquals(saved.distanceM + 6.0, resumed.tick(1_031_000).distanceM, .01)
        assertEquals(saved.movingMs + 1000, resumed.tick(1_031_000).movingMs)
        assertTrue(read.copy(manualPaused = true).resume(athlete, Sport.RIDE, 0, 6000).tick(7000).manualPaused)
    }

    @Test fun `both exports and playback preserve gaps instead of adding phantom distance`() {
        val points = listOf(TrackPoint(start.lat, start.lon, 15.0, 0, leg = 0),
            TrackPoint(far.lat, far.lon, 500.0, 60_000, leg = 1))
        val track = Track("Interrupted", Sport.RIDE, points)
        for (read in listOf(Gpx.parse(Gpx.write(track)), Tcx.parse(Tcx.write(track, Sport.RIDE)))) {
            assertEquals(listOf(0, 1), read.points.map { it.leg })
            val stats = ActivityStatsCalculator.compute(read.points, Sport.RIDE, athlete)
            assertEquals(0.0, stats.distanceM)
            assertEquals(0.0, stats.elevationGainM)
        }
        val playback = points.map { PlaybackPoint(it.lat, it.lon, it.timeMs!!, leg = it.leg) }
        assertEquals(playback.first(), Playback.sampleAt(playback, 30_000))
    }

    @Test fun `empty GPX segments do not hide route points or waypoints`() {
        for (extra in listOf("<rte><rtept lat=\"1\" lon=\"2\"/></rte>", "<wpt lat=\"1\" lon=\"2\"/>")) {
            val parsed = Gpx.parse("<gpx><trk><trkseg/></trk>$extra</gpx>")
            assertEquals(LatLon(1.0, 2.0), parsed.points.single().latLon)
        }
    }
}
