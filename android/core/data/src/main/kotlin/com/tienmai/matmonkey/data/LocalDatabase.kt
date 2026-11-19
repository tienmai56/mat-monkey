package com.tienmai.matmonkey.data

import androidx.room.*
import kotlinx.coroutines.flow.Flow

@Entity(tableName = "snapshot_cache") data class SnapshotCache(@PrimaryKey val owner: String, val json: String, val savedAt: Long)
@Entity(tableName = "drafts", primaryKeys = ["owner", "key"]) data class Draft(val owner: String, val key: String, val json: String, val updatedAt: Long)
@Entity(tableName = "command_intents", primaryKeys = ["owner", "intent"]) data class CommandIntent(val owner: String, val intent: String, val key: String, val requestHash: String)
@Entity(tableName = "publish_jobs") data class PublishJob(@PrimaryKey val id: String, val owner: String, val session: String, val caption: String, val attendees: String, val photo: String?, val state: String = "pending", val error: String? = null)
@Dao interface LocalDao {
    @Query("SELECT * FROM snapshot_cache WHERE owner=:owner") suspend fun snapshot(owner: String): SnapshotCache?
    @Insert(onConflict = OnConflictStrategy.REPLACE) suspend fun cache(value: SnapshotCache)
    @Query("SELECT * FROM drafts WHERE owner=:owner AND `key`=:key") suspend fun draft(owner: String, key: String): Draft?
    @Insert(onConflict = OnConflictStrategy.REPLACE) suspend fun saveDraft(value: Draft)
    @Query("DELETE FROM drafts WHERE owner=:owner AND `key`=:key") suspend fun deleteDraft(owner: String, key: String)
    @Query("SELECT * FROM command_intents WHERE owner=:owner AND intent=:intent") suspend fun intent(owner: String, intent: String): CommandIntent?
    @Insert(onConflict = OnConflictStrategy.REPLACE) suspend fun saveIntent(value: CommandIntent)
    @Insert(onConflict = OnConflictStrategy.REPLACE) suspend fun saveJob(value: PublishJob)
    @Query("SELECT * FROM publish_jobs WHERE id=:id") suspend fun job(id: String): PublishJob?
    @Query("SELECT * FROM publish_jobs WHERE owner=:owner ORDER BY rowid DESC") fun jobs(owner: String): Flow<List<PublishJob>>
    @Query("DELETE FROM snapshot_cache WHERE owner=:owner") suspend fun clearCache(owner: String)
    @Query("DELETE FROM drafts WHERE owner=:owner AND `key` NOT IN ('local-goals','private-techniques','contact-suggestions','quick-log-recovery-v1') AND `key` NOT LIKE 'month-review-topic:%'") suspend fun clearDrafts(owner: String)
    @Query("DELETE FROM drafts WHERE owner=:owner") suspend fun clearPrivateData(owner: String)
    @Query("DELETE FROM command_intents WHERE owner=:owner") suspend fun clearIntents(owner: String)
    @Query("DELETE FROM publish_jobs WHERE owner=:owner") suspend fun clearJobs(owner: String)
    @Transaction suspend fun clearAccount(owner: String) { clearCache(owner); clearDrafts(owner); clearIntents(owner); clearJobs(owner) }
}
@Database(entities = [SnapshotCache::class, Draft::class, CommandIntent::class, PublishJob::class], version = 1, exportSchema = true)
abstract class LocalDatabase : RoomDatabase() { abstract fun dao(): LocalDao }
