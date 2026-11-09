package com.tienmai.matmonkey

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.work.*
import com.google.android.gms.tasks.Task
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import com.tienmai.matmonkey.model.jsonObject
import com.tienmai.matmonkey.network.CloudError
import kotlinx.coroutines.suspendCancellableCoroutine
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

object PushCoordinator {
    fun configured(): Boolean = BuildConfig.PUSH_ENABLED && listOf(BuildConfig.FIREBASE_APP_ID, BuildConfig.FIREBASE_API_KEY, BuildConfig.FIREBASE_PROJECT_ID, BuildConfig.FIREBASE_SENDER_ID).all { it.isNotBlank() }
    fun initialize(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannels(listOf(NotificationChannel("social", "Activity & comments", NotificationManager.IMPORTANCE_DEFAULT), NotificationChannel("invites", "Training & partners", NotificationManager.IMPORTANCE_HIGH), NotificationChannel("session_reminders", "Quiet session reminders", NotificationManager.IMPORTANCE_LOW)))
        if (!configured()) return
        if (FirebaseApp.getApps(context).isEmpty()) FirebaseApp.initializeApp(context, FirebaseOptions.Builder().setApplicationId(BuildConfig.FIREBASE_APP_ID).setApiKey(BuildConfig.FIREBASE_API_KEY).setProjectId(BuildConfig.FIREBASE_PROJECT_ID).setGcmSenderId(BuildConfig.FIREBASE_SENDER_ID).build())
    }
    fun allowed(context: Context): Boolean = Build.VERSION.SDK_INT < 33 || ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
    fun register(context: Context) {
        if (!configured() || !allowed(context)) return
        val app = context.applicationContext as MatMonkeyApplication
        val owner = app.sessions.owner.value ?: return
        val request = OneTimeWorkRequestBuilder<RegisterPushWorker>().setInputData(workDataOf("owner" to owner)).setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()).setBackoffCriteria(BackoffPolicy.EXPONENTIAL,30,TimeUnit.SECONDS).addTag("account:$owner").build()
        WorkManager.getInstance(context).enqueueUniqueWork("register-push:$owner", ExistingWorkPolicy.KEEP, request)
    }
    suspend fun unregister(context: Context) {
        if (!configured()) return
        val app = context.applicationContext as MatMonkeyApplication
        val prefs = context.getSharedPreferences("push", Context.MODE_PRIVATE)
        val token = prefs.getString("token", null)
        if (token != null) runCatching { app.sessions.backend.command("unregister_device", jsonObject("token" to token)) }
        // A fresh installation token is required for a later account, even if unregister was offline.
        runCatching { FirebaseMessaging.getInstance().deleteToken().awaitResult() }
        prefs.edit().clear().apply()
    }
}
class RegisterPushWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        if (!PushCoordinator.configured() || !PushCoordinator.allowed(applicationContext)) return Result.success()
        val app = applicationContext as MatMonkeyApplication
        val owner = inputData.getString("owner") ?: return Result.failure()
        if (app.sessions.owner.value != owner || app.sessions.backend.identity != owner) return Result.failure()
        return try {
            val token = FirebaseMessaging.getInstance().token.awaitResult()
            if (app.sessions.owner.value != owner) return Result.failure()
            // Never fall back to register_device: an FCM token must never enter the APNs-only path.
            app.sessions.backend.command("register_push_device", jsonObject("provider" to "fcm", "token" to token, "environment" to "production", "app_version" to BuildConfig.VERSION_NAME), expectedOwner = owner)
            if (app.sessions.owner.value == owner) applicationContext.getSharedPreferences("push", Context.MODE_PRIVATE).edit().putString("token",token).putString("owner",owner).putString("status","registered").apply()
            Result.success()
        } catch (error: Exception) {
            applicationContext.getSharedPreferences("push", Context.MODE_PRIVATE).edit().putString("status", if (error is CloudError && error.message.contains("Unknown command")) "backend migration required" else "registration failed").apply()
            if (runAttemptCount < 9 && (error !is CloudError || error.status == 429 || (error.status ?: 0) >= 500)) Result.retry() else Result.failure()
        }
    }
}
class RefreshNotificationsWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val app = applicationContext as MatMonkeyApplication
        if (app.sessions.owner.value != inputData.getString("owner")) return Result.success()
        return try { app.sessions.refresh(); Result.success() } catch (_: Exception) { if (runAttemptCount < 3) Result.retry() else Result.failure() }
    }
}
class MatMonkeyMessagingService : FirebaseMessagingService() {
    override fun onNewToken(token: String) { PushCoordinator.register(this) }
    override fun onMessageReceived(message: RemoteMessage) {
        val app = application as MatMonkeyApplication
        val recipient = message.data["recipient"] ?: return
        if (app.sessions.owner.value != recipient || app.sessions.backend.identity != recipient) return
        val refresh = OneTimeWorkRequestBuilder<RefreshNotificationsWorker>().setInputData(workDataOf("owner" to recipient)).addTag("account:$recipient").build()
        WorkManager.getInstance(this).enqueueUniqueWork("notification-refresh:$recipient",ExistingWorkPolicy.KEEP,refresh)
        if (!PushCoordinator.allowed(this)) return
        val kind = message.data["kind"].orEmpty()
        val channel = if (kind == "session_today") "session_reminders" else if (kind in setOf("invite","joined","friend","goal_share")) "invites" else "social"
        val intent = Intent(this, MainActivity::class.java).setAction("OPEN_NOTIFICATION").addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        message.data.forEach { (key,value) -> intent.putExtra(key,value) }
        val tag = message.data["notification_id"] ?: message.messageId ?: return
        val pending = PendingIntent.getActivity(this,tag.hashCode(),intent,PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val notification = NotificationCompat.Builder(this,channel).setSmallIcon(com.tienmai.matmonkey.R.drawable.logo_mark).setContentTitle("Mat Monkey").setContentText(message.notification?.body ?: "Your crew has an update.").setContentIntent(pending).setSilent(kind == "session_today").setAutoCancel(true).build()
        getSystemService(NotificationManager::class.java).notify(tag,0,notification)
    }
}
private suspend fun <T> Task<T>.awaitResult(): T = suspendCancellableCoroutine { continuation ->
    addOnSuccessListener { if (continuation.isActive) continuation.resume(it) }
    addOnFailureListener { if (continuation.isActive) continuation.resumeWithException(it) }
    addOnCanceledListener { continuation.cancel() }
}
