package com.tienmai.matmonkey

import android.app.Application
import androidx.room.Room
import com.google.android.libraries.places.api.Places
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
        if (BuildConfig.GOOGLE_PLACES_API_KEY.isNotBlank() && !Places.isInitialized()) {
            Places.initializeWithNewPlacesApiEnabled(this, BuildConfig.GOOGLE_PLACES_API_KEY)
        }
        database = Room.databaseBuilder(this, LocalDatabase::class.java, "matmonkey.db").build()
        PushCoordinator.initialize(this)
        val secure = SecureStore(this)
        sessions = SessionRepository(BackendClient(BackendConfiguration(BuildConfig.SUPABASE_URL, BuildConfig.SUPABASE_PUBLISHABLE_KEY), secure), database.dao(), secure)
    }
}
