package com.tienmai.matmonkey

import android.app.PendingIntent
import android.os.Bundle
import android.view.View
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import androidx.work.*
import com.tienmai.matmonkey.model.*
import java.time.*

class RhythmWidget : AppWidgetProvider() {
    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) { TrainingWidgets.update(context) }
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) { TrainingWidgets.update(context); TrainingWidgets.refresh(context) }
}
class NextSessionWidget : AppWidgetProvider() {
    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) { TrainingWidgets.update(context) }
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) { TrainingWidgets.update(context); TrainingWidgets.refresh(context) }
}
class WidgetRefreshWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val app = applicationContext as MatMonkeyApplication
        return try { if (app.sessions.snapshot.value == null) app.sessions.restore() else app.sessions.refresh(); TrainingWidgets.update(app); Result.success() }
        catch (_: Exception) { TrainingWidgets.update(app); Result.retry() }
    }
}
object TrainingWidgets {
    fun hasRhythm(context: Context) = AppWidgetManager.getInstance(context).getAppWidgetIds(ComponentName(context, RhythmWidget::class.java)).isNotEmpty()
    fun refresh(context: Context) {
        WorkManager.getInstance(context).enqueueUniqueWork("widget-refresh", ExistingWorkPolicy.KEEP,
            OneTimeWorkRequestBuilder<WidgetRefreshWorker>().setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()).build())
    }
    fun update(context: Context) {
        val app = context.applicationContext as MatMonkeyApplication
        val owner = app.sessions.owner.value
        val snapshot = app.sessions.snapshot.value
        val manager = AppWidgetManager.getInstance(context)
        fun intent(action: String, id: String? = null) = PendingIntent.getActivity(context, (action + id + owner).hashCode(),
            Intent(context, MainActivity::class.java).setAction(action).putExtra("widget_owner", owner).putExtra("widget_session", id), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val rhythm = RemoteViews(context.packageName, R.layout.widget_training)
        rhythm.setTextViewText(R.id.widget_title, "Your rhythm")
        val stale = snapshot?.server_time?.let { runCatching { Instant.parse(it).isBefore(Instant.now().minusSeconds(21600)) }.getOrDefault(false) } == true
        val asOf = if (stale) " · As of ${displayDate(snapshot?.server_time.orEmpty())}" else ""
        val count = if (snapshot != null && owner != null) WidgetPolicy.monthlyTrainingDays(snapshot, Instant.now(), ZoneId.systemDefault()) else 0
        val days = if (count == 1) "day" else "days"
        rhythm.setTextViewText(R.id.widget_detail, if (owner == null) "Sign in to see your training" else "$count $days trained this month$asOf")
        rhythm.setTextViewText(R.id.widget_action, "Log training")
        rhythm.setOnClickPendingIntent(R.id.widget_action, intent("com.tienmai.matmonkey.WIDGET_LOG"))
        rhythm.setOnClickPendingIntent(R.id.widget_root, intent("com.tienmai.matmonkey.WIDGET_STATS"))
        fun render(component: Class<*>, views: RemoteViews, title: String, destination: PendingIntent) {
            manager.getAppWidgetIds(ComponentName(context, component)).forEach { id ->
                val keyguard = manager.getAppWidgetOptions(id).getInt(AppWidgetManager.OPTION_APPWIDGET_HOST_CATEGORY) != android.appwidget.AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN
                if (keyguard) {
                    // Android hosts have no common WidgetKit privacy-sensitive API. Never cache
                    // account content on a keyguard host: its tap opens the app behind system unlock.
                    val locked = RemoteViews(context.packageName, R.layout.widget_training)
                    locked.setTextViewText(R.id.widget_title, title)
                    locked.setTextViewText(R.id.widget_detail, "Unlock to see your private training")
                    locked.setTextViewText(R.id.widget_action, "Open Mat Monkey")
                    locked.setOnClickPendingIntent(R.id.widget_root, destination)
                    locked.setOnClickPendingIntent(R.id.widget_action, destination)
                    manager.updateAppWidget(id, locked)
                } else manager.updateAppWidget(id, views)
            }
        }
        render(RhythmWidget::class.java, rhythm, "Your rhythm", intent("com.tienmai.matmonkey.WIDGET_STATS"))
        val next = RemoteViews(context.packageName, R.layout.widget_training)
        val session = owner?.let { snapshot?.let { data -> WidgetPolicy.next(data, it, Instant.now()) } }
        next.setTextViewText(R.id.widget_title, "Next session")
        next.setTextViewText(R.id.widget_detail, session?.let { "${it.text("title")}\n${if (it.instant("starts_at")?.isAfter(Instant.now()) == false) "Now · until ${displayDate(it.instant("starts_at")!!.plusSeconds(7200).toString())}" else displayDate(it.text("starts_at"))}\n${it.text("venue")}$asOf" } ?: if (owner == null) "Sign in to see your training" else "Nothing planned yet. Rolls are better with friends.")
        next.setTextViewText(R.id.widget_action, if (session == null && owner != null) "Plan a training" else if (session == null) "Open Mat Monkey" else "View training")
        next.setOnClickPendingIntent(R.id.widget_root, intent(if (session == null && owner != null) "com.tienmai.matmonkey.WIDGET_PLAN" else "com.tienmai.matmonkey.WIDGET_OPEN", session?.id))
        next.setOnClickPendingIntent(R.id.widget_action, intent(if (session == null && owner != null) "com.tienmai.matmonkey.WIDGET_PLAN" else "com.tienmai.matmonkey.WIDGET_OPEN", session?.id))
        render(NextSessionWidget::class.java, next, "Next session", intent(if (session == null && owner != null) "com.tienmai.matmonkey.WIDGET_PLAN" else "com.tienmai.matmonkey.WIDGET_OPEN", session?.id))
    }
}
