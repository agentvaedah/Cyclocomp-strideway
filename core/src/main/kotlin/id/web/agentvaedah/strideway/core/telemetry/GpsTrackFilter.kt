package id.web.agentvaedah.strideway.core.telemetry

import id.web.agentvaedah.strideway.core.geo.Geo
import id.web.agentvaedah.strideway.core.model.LatLon
import kotlin.math.abs

/** Only accepted real fixes may steer the recorder or seed inertial estimates. */
class GpsTrackFilter {
    data class Fix(val pos: LatLon, val timeMs: Long, val speed: Double, val course: Double?, val newLeg: Boolean)
    private var previous: Fix? = null
    private var courseAnchor: LatLon? = null
    private var candidate: Fix? = null

    fun accept(pos: LatLon, timeMs: Long, accuracy: Float?, speed: Double?, bearing: Double?): Fix? {
        if (pos.lat !in -90.0..90.0 || pos.lon !in -180.0..180.0 ||
            accuracy != null && accuracy !in 0f..35f || speed != null && speed !in 0.0..MAX_SPEED) return null
        val last = previous
        val gap = last != null && timeMs - last.timeMs > 30_000L
        if (gap) {
            val other = candidate
            if (other == null || timeMs - other.timeMs !in 1..5_000 ||
                Geo.distanceM(other.pos, pos) > MAX_SPEED * (timeMs - other.timeMs) / 1000) {
                if (other == null || timeMs > other.timeMs) candidate = Fix(pos, timeMs, 0.0, null, true)
                return null
            }
        }
        val baseline = if (gap) candidate else last
        val dt = baseline?.let { (timeMs - it.timeMs) / 1000.0 } ?: 0.0
        val step = baseline?.let { Geo.distanceM(it.pos, pos) } ?: 0.0
        if (baseline != null && (dt <= 0 || step > MAX_SPEED * dt)) return null
        val pace = speed ?: if (dt > 0) step / dt else 0.0
        if (speed != null && baseline != null &&
            step > (maxOf(speed, baseline.speed) + 3) * dt + (accuracy ?: 8f).coerceIn(4f, 12f)) return null
        if (gap || courseAnchor == null) courseAnchor = pos
        val anchor = courseAnchor!!
        val derived = if (Geo.distanceM(anchor, pos) >= maxOf(8.0, accuracy?.toDouble() ?: 0.0)) {
            courseAnchor = pos
            Geo.bearingDeg(anchor, pos)
        } else null
        val held = last?.course?.takeUnless { gap }
        // A sharp turn needs displacement evidence, not a single noisy bearing.
        val receiver = bearing?.takeIf { it in 0.0..360.0 && (held == null || abs((it - held + 540) % 360 - 180) <= 60) }
        val course = if (pace >= 6 / 3.6) derived ?: receiver ?: held else held
        candidate = null
        return Fix(pos, timeMs, pace, course, gap).also { previous = it }
    }

    companion object { const val MAX_SPEED = 30.0 }
}
