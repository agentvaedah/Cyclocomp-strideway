package id.web.agentvaedah.strideway

import android.content.Context
import androidx.room.Room
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import id.web.agentvaedah.strideway.core.model.Athlete
import id.web.agentvaedah.strideway.core.model.Sport
import id.web.agentvaedah.strideway.core.telemetry.RideCheckpoint
import id.web.agentvaedah.strideway.data.db.*
import id.web.agentvaedah.strideway.data.repo.ActivityRepository
import id.web.agentvaedah.strideway.data.repo.MediaStore
import id.web.agentvaedah.strideway.data.repo.RouteRepository
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.util.UUID

@RunWith(AndroidJUnit4::class)
class RecordingPersistenceTest {
    private inline fun <T> StridewayDatabase.withDb(block: (StridewayDatabase) -> T): T =
        try { block(this) } finally { close() }

    @Test fun migrateCheckpointReopenResumeAndFinishSameActivity() = runBlocking {
        val instrument = InstrumentationRegistry.getInstrumentation()
        val context = instrument.targetContext
        val name = "recording-test-${UUID.randomUUID()}"
        val schema = instrument.context.assets.open("${StridewayDatabase::class.java.name}/5.json")
            .bufferedReader().use { JSONObject(it.readText()).getJSONObject("database") }
        val open = { Room.databaseBuilder(context, StridewayDatabase::class.java, name).addMigrations(*Migrations.ALL).build() }
        fun repo(db: StridewayDatabase) = ActivityRepository(db, db.activityDao(), db.trackPointDao(), db.bestEffortDao(),
            RouteRepository(db.routeDao()), MediaStore(context, db.mediaDao()))
        try {
            context.openOrCreateDatabase(name, Context.MODE_PRIVATE, null).use { v5 ->
                val entities = schema.getJSONArray("entities")
                for (i in 0 until entities.length()) {
                    val entity = entities.getJSONObject(i)
                    fun sql(s: String) = v5.execSQL(s.replace("\${TABLE_NAME}", entity.getString("tableName")))
                    sql(entity.getString("createSql"))
                    val indices = entity.getJSONArray("indices")
                    for (j in 0 until indices.length()) sql(indices.getJSONObject(j).getString("createSql"))
                }
                v5.version = 5
            }
            val saved = RideCheckpoint(5_000, distanceM = 10.0, movingMs = 3_000)
            val id = open().withDb { db ->
                val repo = repo(db)
                val id = repo.createLive(Sport.RIDE, 1_000)
                val p = TrackPointEntity(id = 1, activityId = id, timeMs = 5000, lat = 0.0, lon = 0.0)
                repo.checkpoint(id, saved, listOf(p))
                // Duplicate point fails after the snapshot UPDATE: neither change may commit.
                assertTrue(runCatching { repo.checkpoint(id, saved.copy(distanceM = 500.0), listOf(p)) }.isFailure)
                id
            }
            open().withDb { db ->
                val repo = repo(db)
                val row = repo.interruptedSession()!!
                assertEquals(id, row.id)
                val points = repo.points(id)
                assertEquals(1, points.size)
                val read = repo.restoreCheckpoint(row, Athlete(), points)
                assertEquals(saved, read)
                val resumed = read.resume(Athlete(), row.sport, row.startMs, 100_000)
                repo.checkpoint(id, resumed.checkpoint(101_000), emptyList())
            }
            open().withDb { db ->
                val repo = repo(db)
                val row = repo.interruptedSession()!!
                assertEquals(id, row.id)
                val savedAgain = repo.restoreCheckpoint(row, Athlete())
                val sql = db.openHelper.writableDatabase
                sql.execSQL("CREATE TRIGGER reject_efforts BEFORE UPDATE OF effortsVersion ON activities WHEN NEW.effortsVersion > 0 BEGIN SELECT RAISE(ABORT, 'test rollback'); END")
                assertTrue(runCatching { repo.finish(id, savedAgain.finish(Athlete(), row.sport, row.startMs), Athlete()) }.isFailure)
                assertEquals(id, repo.interruptedSession()?.id)
                sql.execSQL("DROP TRIGGER reject_efforts")
                repo.finish(id, savedAgain.finish(Athlete(), row.sport, row.startMs), Athlete())
                assertNull(repo.interruptedSession())
                val complete = repo.get(id)!!
                assertNull(complete.recordingCheckpoint)
                assertEquals(10.0, complete.distanceM, .001)
                assertEquals(4_000L, complete.movingMs)
                assertEquals(100_000L, complete.elapsedMs)
            }
        } finally { context.deleteDatabase(name) }
        Unit
    }
}
