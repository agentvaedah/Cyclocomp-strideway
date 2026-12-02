package id.web.agentvaedah.strideway.data.repo

import androidx.room.withTransaction
import id.web.agentvaedah.strideway.data.db.StridewayDatabase

import id.web.agentvaedah.strideway.core.geo.Polyline
import id.web.agentvaedah.strideway.core.model.ActivitySummary
import id.web.agentvaedah.strideway.core.model.Athlete
import id.web.agentvaedah.strideway.core.model.LatLon
import id.web.agentvaedah.strideway.core.model.Sport
import id.web.agentvaedah.strideway.core.model.Track
import id.web.agentvaedah.strideway.core.model.TrackPoint
import id.web.agentvaedah.strideway.core.physio.TrainingLoad
import id.web.agentvaedah.strideway.core.records.BestEfforts
import id.web.agentvaedah.strideway.core.records.EffortPoint
import id.web.agentvaedah.strideway.core.stats.StatActivity
import id.web.agentvaedah.strideway.core.telemetry.LiveMetrics
import id.web.agentvaedah.strideway.core.telemetry.RideCheckpoint
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import id.web.agentvaedah.strideway.core.track.ActivityStatsCalculator
import id.web.agentvaedah.strideway.core.track.TrackStats
import id.web.agentvaedah.strideway.data.db.ActivityDao
import id.web.agentvaedah.strideway.data.db.ActivityEntity
import id.web.agentvaedah.strideway.data.db.ActivitySource
import id.web.agentvaedah.strideway.data.db.BestEffortDao
import id.web.agentvaedah.strideway.data.db.BestEffortEntity
import id.web.agentvaedah.strideway.data.db.RouteSource
import id.web.agentvaedah.strideway.data.db.TrackPointDao
import id.web.agentvaedah.strideway.data.db.TrackPointEntity
import java.time.Instant
import java.time.ZoneId
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map

@Singleton
class ActivityRepository @Inject constructor(
    private val db: StridewayDatabase,
    private val activityDao: ActivityDao,
    private val pointDao: TrackPointDao,
    private val effortDao: BestEffortDao,
    private val routes: RouteRepository,
    private val media: MediaStore,
) {
    fun activities(): Flow<List<ActivityEntity>> = activityDao.observeFinished()

    fun activity(id: Long): Flow<ActivityEntity?> = activityDao.observe(id)

    suspend fun get(id: Long): ActivityEntity? = activityDao.get(id)

    suspend fun points(id: Long): List<TrackPointEntity> = pointDao.forActivity(id)

    fun summaries(): Flow<List<ActivitySummary>> = activities().map { list ->
        list.map { ActivitySummary(it.sport, it.startMs, it.distanceM, it.movingMs, it.trimp) }
    }

    suspend fun createLive(sport: Sport, startMs: Long): Long =
        activityDao.insert(ActivityEntity(sport = sport, name = defaultName(sport, startMs), startMs = startMs))

    suspend fun interruptedSession(): ActivityEntity? = activityDao.interrupted()

    suspend fun checkpoint(id: Long, snapshot: RideCheckpoint, batch: List<TrackPointEntity>) =
        activityDao.checkpoint(id, Json.encodeToString(snapshot), batch)

    suspend fun restoreCheckpoint(row: ActivityEntity, athlete: Athlete, storedPoints: List<TrackPointEntity>? = null): RideCheckpoint {
        row.recordingCheckpoint?.let { value ->
            try { return checkpointJson.decodeFromString<RideCheckpoint>(value) }
            catch (_: kotlinx.serialization.SerializationException) { /* Fall back to committed points. */ }
        }
        val points = storedPoints ?: points(row.id)
        // Pre-checkpoint builds saved only points. Keep even a row created before the first fix.
        val stats = ActivityStatsCalculator.compute(points.map { it.toTrackPoint() }, row.sport, athlete)
        val hr = points.mapNotNull { it.hr }
        val power = points.mapNotNull { it.power }
        return RideCheckpoint(points.lastOrNull()?.timeMs ?: row.startMs, stats.movingMs, stats.distanceM,
            stats.elevationGainM, stats.maxElevationM, stats.maxSpeedKmh / 3.6, stats.calories,
            hr.sumOf { it.toLong() }, hr.size, stats.maxHr, power.sumOf { it.toLong() }, power.size)
    }

    /** Writes final metrics for a recording; uses live metrics so numbers match what the rider saw. */
    suspend fun finish(id: Long, m: LiveMetrics, athlete: Athlete) = db.withTransaction {
        val existing = activityDao.get(id) ?: return@withTransaction
        val pts = pointDao.forActivity(id)
        val minutes = m.movingMs / 60_000.0
        val avgHr = m.avgHeartRate?.toDouble()
        activityDao.update(
            existing.copy(
                elapsedMs = m.elapsedMs.coerceAtLeast(1),
                recordingCheckpoint = null,
                movingMs = m.movingMs,
                distanceM = m.distanceM,
                elevationGainM = m.elevationGainM,
                maxElevationM = m.maxElevationM ?: 0.0,
                calories = m.calories,
                avgHr = m.avgHeartRate,
                maxHr = m.maxHeartRate,
                avgSpeedKmh = m.avgSpeedKmh,
                maxSpeedKmh = m.maxSpeedKmh,
                avgPower = m.avgPowerWatts,
                trimp = TrainingLoad.trimpOrEstimate(minutes, avgHr, athlete),
                trimpEstimated = avgHr == null,
                polyline = encodePath(pts.map { LatLon(it.lat, it.lon) }),
                statsVersion = ActivityStatsCalculator.VERSION,
            ),
        )
        computeEfforts(id, existing.sport, pts)
    }

    /** Recovers a session whose process died mid-ride by recomputing everything from stored points. */
    suspend fun finishFromPoints(id: Long, athlete: Athlete) {
        val existing = activityDao.get(id) ?: return
        val pts = pointDao.forActivity(id)
        if (pts.size < 2) {
            activityDao.delete(id)
            return
        }
        saveStats(existing, pts.map { it.toTrackPoint() }, athlete)
    }

    suspend fun importTrack(track: Track, athlete: Athlete, fallbackSport: Sport): Long {
        val sport = track.sport ?: fallbackSport
        val start = track.points.firstNotNullOfOrNull { it.timeMs } ?: System.currentTimeMillis()
        val id = activityDao.insert(
            ActivityEntity(
                sport = sport,
                name = track.name ?: defaultName(sport, start),
                startMs = start,
                source = ActivitySource.IMPORT,
            ),
        )
        var t = start
        pointDao.insertAll(
            track.points.map { p ->
                // Untimed points get synthetic 1 s spacing so ordering survives the round trip.
                val time = p.timeMs ?: t.also { t += 1000 }
                TrackPointEntity(
                    activityId = id, timeMs = time, lat = p.lat, lon = p.lon, ele = p.ele,
                    hr = p.hr, cadence = p.cadence, power = p.power, leg = p.leg,
                )
            },
        )
        saveStats(activityDao.get(id)!!, track.points, athlete)
        return id
    }

    private suspend fun saveStats(entity: ActivityEntity, points: List<TrackPoint>, athlete: Athlete) {
        val s = ActivityStatsCalculator.compute(points, entity.sport, athlete)
        activityDao.update(
            entity.copy(
                elapsedMs = s.elapsedMs.coerceAtLeast(1),
                movingMs = s.movingMs,
                distanceM = s.distanceM,
                elevationGainM = s.elevationGainM,
                maxElevationM = s.maxElevationM ?: 0.0,
                calories = s.calories,
                avgHr = s.avgHr,
                maxHr = s.maxHr,
                avgSpeedKmh = s.avgSpeedKmh,
                maxSpeedKmh = s.maxSpeedKmh,
                avgPower = s.avgPower,
                trimp = s.trimp,
                trimpEstimated = s.avgHr == null,
                polyline = encodePath(points.map { it.latLon }),
                statsVersion = ActivityStatsCalculator.VERSION,
            ),
        )
        computeEfforts(entity.id, entity.sport, pointDao.forActivity(entity.id))
    }

    private suspend fun computeEfforts(id: Long, sport: Sport, pts: List<TrackPointEntity>) {
        val effortPoints = pts.filter { !it.interpolated }.map { EffortPoint(it.lat, it.lon, it.timeMs, it.leg) }
        val rows = BestEfforts.computeAll(effortPoints, sport).map { (key, e) ->
            BestEffortEntity(id, key.name, e.seconds, e.startIdx, e.endIdx)
        }
        effortDao.replaceFor(id, rows)
        activityDao.setEffortsVersion(id, BestEfforts.VERSION)
    }

    /**
     * Computes best efforts for activities saved before records existed (or before an algorithm change),
     * a few at a time so a long history does not hold the database. Safe to call repeatedly.
     */
    /**
     * Recomputes stored summaries once after a formula change, a few at a time so a long history does not
     * hold the database. Runs after the UI is up; safe to call repeatedly.
     */
    suspend fun backfillStats(athlete: Athlete) {
        while (true) {
            val ids = activityDao.needingStats(ActivityStatsCalculator.VERSION, BACKFILL_BATCH)
            if (ids.isEmpty()) return
            for (id in ids) {
                val a = activityDao.get(id) ?: continue
                val pts = pointDao.forActivity(id)
                if (pts.size < 2) {
                    // Imported routes without track points cannot be recomputed; park them at the version.
                    activityDao.setStatsVersion(id, ActivityStatsCalculator.VERSION)
                    continue
                }
                saveStats(a, pts.map { it.toTrackPoint() }, athlete)
            }
        }
    }

    suspend fun backfillEfforts() {
        while (true) {
            val ids = activityDao.needingEfforts(BestEfforts.VERSION, BACKFILL_BATCH)
            if (ids.isEmpty()) return
            for (id in ids) {
                val a = activityDao.get(id) ?: continue
                computeEfforts(id, a.sport, pointDao.forActivity(id))
            }
        }
    }

    suspend fun rename(id: Long, name: String) = activityDao.rename(id, name.trim())

    suspend fun updateMeta(id: Long, name: String, sport: Sport, description: String) {
        val before = activityDao.get(id) ?: return
        activityDao.updateMeta(id, name.trim().ifBlank { defaultName(sport, before.startMs) }, sport, description.trim())
        // Efforts are per sport (a run has no 40 km target), so a sport change needs them recomputed.
        if (before.sport != sport) computeEfforts(id, sport, pointDao.forActivity(id))
    }

    suspend fun setVisibility(id: Long, hideStartM: Int, hideEndM: Int, hideMap: Boolean) =
        activityDao.updateVisibility(id, hideStartM.coerceAtLeast(0), hideEndM.coerceAtLeast(0), hideMap)

    /** Permanently removes points outside [fromMs]..[toMs] and recomputes every number from what is left. */
    suspend fun crop(id: Long, fromMs: Long, toMs: Long, athlete: Athlete) {
        pointDao.deleteOutside(id, fromMs, toMs)
        finishFromPoints(id, athlete)
    }

    /** Recomputes stats, polyline and efforts from the stored points, e.g. after the athlete profile changed. */
    suspend fun refresh(id: Long, athlete: Athlete) = finishFromPoints(id, athlete)

    suspend fun saveAsRoute(id: Long): Long? {
        val a = activityDao.get(id) ?: return null
        val pts = pointDao.forActivity(id).filter { !it.interpolated }.map { it.toTrackPoint() }
        if (pts.size < 2) return null
        return routes.save(a.name, RouteSource.ACTIVITY, pts, null)
    }

    suspend fun delete(id: Long) {
        activityDao.delete(id)
        media.deleteAll(id)
    }

    private fun encodePath(path: List<LatLon>): String = Polyline.encode(TrackStats.downsample(path, MAX_POLYLINE_POINTS))

    private fun TrackPointEntity.toTrackPoint() = TrackPoint(lat, lon, ele, timeMs, hr, cadence, power, leg)

    companion object {
        private val checkpointJson = Json { ignoreUnknownKeys = true }
        private const val MAX_POLYLINE_POINTS = 400
        private const val BACKFILL_BATCH = 10

        fun defaultName(sport: Sport, startMs: Long): String {
            val hour = Instant.ofEpochMilli(startMs).atZone(ZoneId.systemDefault()).hour
            val part = when (hour) {
                in 4..10 -> "pagi"
                in 11..14 -> "siang"
                in 15..17 -> "sore"
                else -> "malam"
            }
            return if (sport == Sport.RIDE) "Ride $part" else "Run $part"
        }
    }
}

fun ActivityEntity.toStat() = StatActivity(sport, startMs, distanceM, elevationGainM, movingMs, avgHr)
