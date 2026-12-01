package id.web.agentvaedah.strideway.service

import id.web.agentvaedah.strideway.core.route.ElevationSample

import android.content.Context
import android.content.Intent
import android.hardware.GeomagneticField
import androidx.core.content.ContextCompat
import dagger.hilt.android.qualifiers.ApplicationContext
import id.web.agentvaedah.strideway.core.coach.VoiceCues
import id.web.agentvaedah.strideway.core.telemetry.GpsTrackFilter
import id.web.agentvaedah.strideway.data.db.ActivityEntity
import id.web.agentvaedah.strideway.core.geo.HeadingFilter
import id.web.agentvaedah.strideway.core.model.Athlete
import id.web.agentvaedah.strideway.core.model.LatLon
import id.web.agentvaedah.strideway.core.model.Sport
import id.web.agentvaedah.strideway.core.telemetry.DeadReckoning
import id.web.agentvaedah.strideway.core.telemetry.LiveMetrics
import id.web.agentvaedah.strideway.core.telemetry.SessionAccumulator
import id.web.agentvaedah.strideway.core.telemetry.SpeedHistory
import id.web.agentvaedah.strideway.core.track.TrackStats
import id.web.agentvaedah.strideway.data.ble.BleHub
import id.web.agentvaedah.strideway.data.ble.SensorReading
import id.web.agentvaedah.strideway.data.ble.SensorStatus
import id.web.agentvaedah.strideway.data.db.TrackPointEntity
import id.web.agentvaedah.strideway.data.location.GpsSample
import id.web.agentvaedah.strideway.data.location.GpsSource
import id.web.agentvaedah.strideway.data.location.MotionSample
import id.web.agentvaedah.strideway.data.location.MotionSensors
import id.web.agentvaedah.strideway.data.prefs.SettingsRepository
import id.web.agentvaedah.strideway.data.repo.ActivityRepository
import id.web.agentvaedah.strideway.data.voice.VoicePlayer
import id.web.agentvaedah.strideway.di.AppScope
import java.util.concurrent.atomic.AtomicBoolean
import javax.inject.Inject
import javax.inject.Singleton
import kotlin.math.cos
import kotlin.math.sin
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

enum class GpsFix { SEARCHING, OK, DEAD_RECKONING, LOST }

sealed interface RecordingState {
    data object Idle : RecordingState
    data object Checking : RecordingState
    data class Interrupted(val row: ActivityEntity) : RecordingState

    data class Active(
        val activityId: Long,
        val sport: Sport,
        val metrics: LiveMetrics,
        val legs: List<List<LatLon>>,
        val position: LatLon?,
        val headingDeg: Float?,
        val elevationProfile: List<ElevationSample>,
        val gpsFix: GpsFix,
        val sensors: List<SensorStatus>,
        /** From a BLE Environmental Sensing device; null without one. */
        val temperatureC: Double? = null,
        /** Phone barometer when present, else a BLE environmental sensor. */
        val pressureHpa: Double? = null,
        val humidityPct: Double? = null,
        /** Current speed in km/h over the last minute, oldest first, for the sparkline. */
        val speedHistory: List<Double> = emptyList(),
        /** Change in km/h against ten seconds ago; null until that much history exists. */
        val speedTrendKmh: Double? = null,
        val resumed: Boolean = false,
    ) : RecordingState

    data class Finished(val activityId: Long) : RecordingState
}

/**
 * Owns one recording session. Lives in the app scope so the UI can come and go;
 * the foreground service only keeps the process alive and shows the notification.
 * All accumulator access is serialised through [lock].
 */
@Singleton
class RecordingController @Inject constructor(
    @ApplicationContext private val context: Context,
    @AppScope private val scope: CoroutineScope,
    private val gps: GpsSource,
    private val motion: MotionSensors,
    private val ble: BleHub,
    private val activities: ActivityRepository,
    private val settings: SettingsRepository,
    private val voice: VoicePlayer,
) {
    private val _state = MutableStateFlow<RecordingState>(RecordingState.Checking)
    val state: StateFlow<RecordingState> = _state.asStateFlow()

    private val _gpsError = MutableStateFlow<String?>(null)
    val gpsError: StateFlow<String?> = _gpsError.asStateFlow()

    private val lock = Mutex()
    private val starting = AtomicBoolean(false)

    /** True between start() and the first published Active state; the service uses it on launch. */
    val isStartingOrActive: Boolean get() = starting.get() || _state.value is RecordingState.Active
    private var session: Session? = null
    private val jobs = mutableListOf<Job>()

    private class Session(
        val activityId: Long,
        val sport: Sport,
        val athlete: Athlete,
        val acc: SessionAccumulator,
        val dr: DeadReckoning,
        val resumed: Boolean,
    ) {
        val path = ArrayList<Pair<Int, LatLon>>()
        var leg = 0
        val profile = ArrayList<ElevationSample>()
        val buffer = ArrayList<TrackPointEntity>()
        var position: LatLon? = null
        var heading: Float? = null
        val headingFilter = HeadingFilter()
        val trackFilter = GpsTrackFilter()
        var gpsCourse: Double? = null
        var declination: Float? = null
        var fix = GpsFix.SEARCHING
        var lastGpsMs = 0L
        var lastSpeed = 0.0
        var lastProfileDistance = 0.0
        var profileStepM = PROFILE_STEP_M
        var temperatureC: Double? = null
        var pressureHpa: Double? = null
        var humidityPct: Double? = null
        val speeds = SpeedHistory()
    }

    init {
        scope.launch { _state.value = pendingOrIdle() }
    }

    private suspend fun pendingOrIdle(): RecordingState =
        activities.interruptedSession()?.let { RecordingState.Interrupted(it) } ?: RecordingState.Idle

    fun start(sport: Sport) {
        if (_state.value == RecordingState.Idle) begin(sport, null)
    }

    fun resumeInterrupted() {
        val pending = _state.value as? RecordingState.Interrupted ?: return
        begin(pending.row.sport, pending.row)
    }

    private fun begin(sport: Sport, row: ActivityEntity?) {
        if (!starting.compareAndSet(false, true)) return
        try {
            check(gps.hasPermission() && gps.isEnabled())
            ContextCompat.startForegroundService(context, Intent(context, RecordingService::class.java))
        } catch (_: RuntimeException) {
            starting.set(false)
            _gpsError.value = "Aktifkan GPS dan izinkan lokasi presisi, lalu coba lagi."
            return
        }
        scope.launch {
            try {
                val athlete = settings.athlete.first()
                ble.wheelCircumferenceM = settings.wheelCircumferenceM.first()
                val points = row?.let { activities.points(it.id) }.orEmpty()
                val snapshot = row?.let { activities.restoreCheckpoint(it, athlete, points) }
                val now = System.currentTimeMillis()
                val start = row?.startMs ?: now
                val id = row?.id ?: activities.createLive(sport, start)
                val acc = snapshot?.resume(athlete, sport, start, now) ?: SessionAccumulator(athlete, sport, start)
                val ses = Session(id, sport, athlete, acc, DeadReckoning(), row != null)
                ses.path.addAll(TrackStats.downsample(points, LIVE_PATH_MAX).map { it.leg to LatLon(it.lat, it.lon) })
                ses.leg = (points.lastOrNull()?.leg ?: -1) + 1
                if (snapshot != null) {
                    ses.profile.addAll(snapshot.profile)
                    ses.profileStepM = snapshot.profileStepM
                    ses.lastProfileDistance = snapshot.profile.lastOrNull()?.distanceM ?: 0.0
                }
                lock.withLock { session = ses }
                _gpsError.value = null
                launchCollectors()
                publish(now)
            } catch (e: Exception) {
                endSession()
                context.stopService(Intent(context, RecordingService::class.java))
                _gpsError.value = "Rekaman belum dapat dimulai. Periksa penyimpanan dan coba lagi."
                _state.value = pendingOrIdle()
                return@launch
            } finally {
                starting.set(false)
            }
            ble.connectSaved()
            if (row == null) speak(VoiceCues.startLine(sport))
        }
    }

    private fun launchCollectors() {
        jobs += scope.launch {
            gps.updates()
                .catch { _gpsError.value = it.message ?: "GPS tidak tersedia" }
                .collect { onGps(it) }
        }
        jobs += scope.launch { motion.samples().collect { onMotion(it) } }
        jobs += scope.launch { ble.readings.collect { onSensor(it) } }
        jobs += scope.launch {
            while (isActive) {
                delay(TICK_MS)
                onTick(System.currentTimeMillis())
            }
        }
        jobs += scope.launch {
            while (isActive) {
                delay(FLUSH_MS)
                flush()
            }
        }
    }

    private suspend fun onGps(s: GpsSample) = lock.withLock {
        val ses = session ?: return@withLock
        val fix = ses.trackFilter.accept(s.pos, s.timeMs, s.accuracyM, s.speedMps, s.bearingDeg?.toDouble()) ?: return@withLock
        if (fix.newLeg || ses.fix == GpsFix.DEAD_RECKONING || ses.fix == GpsFix.LOST) {
            ses.acc.breakTrack()
            ses.leg++
        }
        val speed = fix.speed
        if (!record(ses, s.timeMs, s.pos, s.altitudeM, speed, interpolated = false, verticalAccuracyM = s.verticalAccuracyM)) return@withLock
        if (ses.lastGpsMs == 0L) persist(ses)
        ses.dr.onGpsFix(s.pos, speed, fix.course ?: ses.heading?.toDouble() ?: 0.0, s.timeMs)
        ses.fix = GpsFix.OK
        ses.lastGpsMs = s.timeMs
        ses.lastSpeed = speed
        ses.speeds.add(s.timeMs, speed * 3.6)
        if (ses.declination == null) {
            ses.declination = GeomagneticField(s.pos.lat.toFloat(), s.pos.lon.toFloat(), (s.altitudeM ?: 0.0).toFloat(), s.timeMs).declination
        }
        ses.gpsCourse = fix.course
        if (speed * 3.6 >= 6.0) ses.heading = ses.headingFilter.update(ses.gpsCourse, null, speed * 3.6)?.toFloat()
    }

    private suspend fun onMotion(m: MotionSample) = lock.withLock {
        val ses = session ?: return@withLock
        when (m) {
            is MotionSample.Heading -> {
                // Rotation vector gives magnetic north; GPS course and the map use true north.
                val trueAzimuth = m.degrees.toDouble() + (ses.declination ?: 0f)
                if (trueAzimuth.isFinite() && ses.lastSpeed * 3.6 < 6 && ses.gpsCourse == null) {
                    ses.heading = ses.headingFilter.update(null, trueAzimuth, 0.0)?.toFloat()
                    ses.heading?.let { ses.dr.onHeading(it.toDouble()) }
                }
            }
            is MotionSample.Acceleration -> {
                val h = Math.toRadians((ses.heading ?: 0f).toDouble())
                // Project world-frame acceleration onto the direction of travel.
                val forward = m.east * sin(h) + m.north * cos(h)
                ses.dr.onForwardAcceleration(forward, m.timeMs)
            }
            is MotionSample.Pressure -> {
                ses.pressureHpa = m.hpa
                ses.acc.onBarometricAltitude(m.altitudeM, m.timeMs)
            }
        }
    }

    private suspend fun onSensor(r: SensorReading) = lock.withLock {
        val ses = session ?: return@withLock
        when (r) {
            is SensorReading.HeartRate -> ses.acc.onHeartRate(r.bpm, r.timeMs)
            is SensorReading.Cadence -> ses.acc.onCadence(r.rpm, r.timeMs)
            is SensorReading.Power -> ses.acc.onPower(r.watts, r.timeMs)
            is SensorReading.WheelSpeed -> Unit
            is SensorReading.Temperature -> ses.temperatureC = r.celsius
            is SensorReading.Pressure -> if (!motion.hasBarometer) ses.pressureHpa = r.hpa
            is SensorReading.Humidity -> ses.humidityPct = r.percent
        }
    }

    private suspend fun onTick(now: Long) {
        lock.withLock {
            val ses = session ?: return@withLock
            if (ses.fix != GpsFix.SEARCHING && ses.dr.isStale(now)) {
                val est = ses.dr.estimate(now)
                if (est != null) {
                    ses.fix = GpsFix.DEAD_RECKONING
                    record(ses, now, est, null, null, interpolated = true, verticalAccuracyM = null)
                } else {
                    ses.fix = GpsFix.LOST
                }
            }
        }
        publish(now)
    }

    private fun record(
        ses: Session,
        timeMs: Long,
        pos: LatLon,
        alt: Double?,
        speed: Double?,
        interpolated: Boolean,
        verticalAccuracyM: Double? = null,
    ): Boolean {
        if (!ses.acc.onLocation(timeMs, pos, alt, speed, interpolated, verticalAccuracyM)) return false
        ses.position = pos
        val m = ses.acc.tick(timeMs)
        if (!m.paused) {
            ses.path += ses.leg to pos
            ses.buffer += TrackPointEntity(
                activityId = ses.activityId,
                timeMs = timeMs,
                lat = pos.lat,
                lon = pos.lon,
                ele = m.altitudeM,
                speedMps = m.speedKmh / 3.6,
                hr = m.heartRate,
                cadence = m.cadence,
                power = m.powerWatts,
                interpolated = interpolated,
                leg = ses.leg,
            )
            val altitude = m.altitudeM
            if (ses.profile.isEmpty() || m.distanceM - ses.lastProfileDistance >= ses.profileStepM) {
                // Keep the start of long rides instead of dropping the oldest part of the chart.
                if (ses.profile.size >= PROFILE_MAX) {
                    val retained = ses.profile.filterIndexed { index, _ -> index % 2 == 0 }
                    ses.profile.clear()
                    ses.profile.addAll(retained)
                    ses.profileStepM *= 2
                }
                ses.lastProfileDistance = m.distanceM
                ses.profile += ElevationSample(m.distanceM, altitude?.takeIf { it.isFinite() })
            }
        }
        return true
    }

    private suspend fun publish(now: Long) {
        lock.withLock {
            val ses = session ?: return
            _state.value = RecordingState.Active(
                activityId = ses.activityId,
                sport = ses.sport,
                metrics = ses.acc.tick(now),
                legs = TrackStats.downsample(ses.path, LIVE_PATH_MAX).groupBy({ it.first }, { it.second }).values.toList(),
                position = ses.position,
                headingDeg = ses.heading,
                elevationProfile = ses.profile.toList(),
                gpsFix = ses.fix,
                sensors = ble.status.value.values.toList(),
                temperatureC = ses.temperatureC,
                pressureHpa = ses.pressureHpa,
                humidityPct = ses.humidityPct,
                speedHistory = ses.speeds.samples(),
                speedTrendKmh = ses.speeds.trend(ses.lastGpsMs),
                resumed = ses.resumed,
            )
        }
    }

    private suspend fun persist(ses: Session): Boolean {
        val snapshot = ses.acc.checkpoint(System.currentTimeMillis()).copy(
            profile = ses.profile.toList(), profileStepM = ses.profileStepM)
        try {
            withContext(NonCancellable) {
                activities.checkpoint(ses.activityId, snapshot, ses.buffer)
                ses.buffer.clear()
            }
            if (_gpsError.value == CHECKPOINT_ERROR) _gpsError.value = null
            return true
        } catch (_: android.database.sqlite.SQLiteException) {
            _gpsError.value = CHECKPOINT_ERROR
            return false
        }
    }

    private suspend fun flush() = lock.withLock { session?.let { persist(it) } }

    fun togglePause() {
        scope.launch {
            lock.withLock {
                val ses = session ?: return@withLock
                val now = System.currentTimeMillis()
                val pausing = !ses.acc.tick(now).manualPaused
                ses.acc.setManualPause(pausing, now)
                // Standing still is not climbing, however much the altitude drifts meanwhile.
                if (pausing) ses.acc.resetGainReference()
                persist(ses)
            }
            publish(System.currentTimeMillis())
        }
    }

    fun stop() {
        scope.launch {
            val next = lock.withLock {
                val ses = session ?: return@launch
                if (!persist(ses)) return@launch
                val metrics = ses.acc.tick(System.currentTimeMillis())
                val empty = !ses.resumed && metrics.distanceM < MIN_SAVE_DISTANCE_M && ses.path.size < 2
                try {
                    if (empty) activities.delete(ses.activityId) else activities.finish(ses.activityId, metrics, ses.athlete)
                } catch (_: android.database.sqlite.SQLiteException) {
                    if (activities.get(ses.activityId)?.elapsedMs == 0L) {
                        _gpsError.value = CHECKPOINT_ERROR
                        return@launch
                    }
                }
                session = null
                if (empty) RecordingState.Idle else RecordingState.Finished(ses.activityId)
            }
            stopCollectors()
            _state.value = next
            speak(VoiceCues.STOP_LINE)
        }
    }

    fun discard() {
        scope.launch {
            if (session != null) speak(VoiceCues.STOP_LINE)
            val ses = endSession() ?: return@launch
            withContext(Dispatchers.IO) { activities.delete(ses.activityId) }
            _state.value = RecordingState.Idle
        }
    }

    private suspend fun speak(text: String) {
        if (settings.voice.first().enabled) voice.say(text)
    }

    fun acknowledgeFinished() {
        if (_state.value is RecordingState.Finished) _state.value = RecordingState.Idle
    }

    fun finishInterrupted() {
        val row = (_state.value as? RecordingState.Interrupted)?.row ?: return
        if (!starting.compareAndSet(false, true)) return
        scope.launch {
            try {
                val athlete = settings.athlete.first()
                val saved = activities.restoreCheckpoint(row, athlete)
                val metrics = saved.finish(athlete, row.sport, row.startMs)
                activities.finish(row.id, metrics, athlete)
                _state.value = RecordingState.Finished(row.id)
            } catch (_: Exception) {
                _gpsError.value = "Sesi belum tersimpan. Periksa ruang penyimpanan lalu coba lagi."
            } finally {
                starting.set(false)
            }
        }
    }

    private suspend fun endSession(): Session? {
        val ses = lock.withLock { session.also { session = null } } ?: return null
        stopCollectors()
        return ses
    }

    private fun stopCollectors() {
        jobs.forEach { it.cancel() }
        jobs.clear()
        ble.disconnectAll()
        context.stopService(Intent(context, RecordingService::class.java))
    }

    private companion object {
        const val CHECKPOINT_ERROR = "Rekaman belum tersimpan. Periksa ruang penyimpanan dan coba lagi."
        const val TICK_MS = 1_000L
        const val FLUSH_MS = 2_000L
        const val PROFILE_STEP_M = 25.0
        const val PROFILE_MAX = 240
        const val MIN_SAVE_DISTANCE_M = 10.0
        const val LIVE_PATH_MAX = 2_000
    }
}
