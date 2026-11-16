package com.tienmai.matmonkey

import android.app.Application
import androidx.room.Room
import com.tienmai.matmonkey.data.*
import com.tienmai.matmonkey.network.*

/** Explicit graph keeps account lifetime and WorkManager dependencies in one place. */
class MatMonkeyApplication : Application(), DataOwner {
    override lateinit var database: LocalDatabase
        private set
    override lateinit var sessions: SessionRepository
        private set
    override fun onCreate() {
        super.onCreate()
        database = Room.databaseBuilder(this, LocalDatabase::class.java, "matmonkey.db").build()
        PushCoordinator.initialize(this)
        val secure = SecureStore(this)
        sessions = SessionRepository(BackendClient(BackendConfiguration(BuildConfig.SUPABASE_URL, BuildConfig.SUPABASE_PUBLISHABLE_KEY), secure), database.dao(), secure)
    }
}
