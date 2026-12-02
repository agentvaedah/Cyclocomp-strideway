package id.web.agentvaedah.strideway.core.telemetry

import kotlinx.serialization.Serializable
import id.web.agentvaedah.strideway.core.model.Athlete
import id.web.agentvaedah.strideway.core.model.Sport
import id.web.agentvaedah.strideway.core.route.ElevationSample

/** Durable totals, not live sensor values or a GPS anchor across the outage. */
@Serializable
data class RideCheckpoint(
    val atMs: Long,
    val movingMs: Long = 0,
    val distanceM: Double = 0.0,
    val gainM: Double = 0.0,
    val maxAltitude: Double? = null,
    val maxSpeedMps: Double = 0.0,
    val calories: Double = 0.0,
    val hrSum: Long = 0,
    val hrCount: Int = 0,
    val hrMax: Int? = null,
    val powerSum: Long = 0,
    val powerCount: Int = 0,
    val manualPaused: Boolean = false,
    val profile: List<ElevationSample> = emptyList(),
    val profileStepM: Double = 25.0,
) {
    fun resume(athlete: Athlete, sport: Sport, startMs: Long, now: Long) =
        SessionAccumulator(athlete, sport, startMs, this, now)

    fun finish(athlete: Athlete, sport: Sport, startMs: Long): LiveMetrics =
        resume(athlete, sport, startMs, atMs).tick(atMs)
}
