package com.tienmai.matmonkey

import android.app.PendingIntent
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
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) { TrainingWidgets.update(context); TrainingWidgets.refresh(context) }
}
class NextSessionWidget : AppWidgetProvider() {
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
        val today = LocalDate.now()
        val week = CalendarWindow.monday(today)
        val days = snapshot?.trainedDays(owner).orEmpty()
        val count = days.count { runCatching { LocalDate.parse(it) in week..today }.getOrDefault(false) }
        rhythm.setTextViewText(R.id.widget_detail, if (owner == null) "Sign in to see your training" else "$count training days this week")
        rhythm.setTextViewText(R.id.widget_action, "Log training")
        rhythm.setOnClickPendingIntent(R.id.widget_action, intent("com.tienmai.matmonkey.WIDGET_LOG"))
        rhythm.setOnClickPendingIntent(R.id.widget_root, intent("com.tienmai.matmonkey.WIDGET_OPEN"))
        manager.updateAppWidget(ComponentName(context, RhythmWidget::class.java), rhythm)
        val next = RemoteViews(context.packageName, R.layout.widget_training)
        val session = owner?.let { snapshot?.upcoming(it, Instant.now())?.firstOrNull() }
        next.setTextViewText(R.id.widget_title, "Next session")
        next.setTextViewText(R.id.widget_detail, session?.let { "${it.text("title")}\n${displayDate(it.text("starts_at"))}\n${it.text("venue")}" } ?: if (owner == null) "Sign in to see your training" else "Make room for a roll")
        next.setTextViewText(R.id.widget_action, if (session == null) "Open Mat Monkey" else "View training")
        next.setOnClickPendingIntent(R.id.widget_root, intent("com.tienmai.matmonkey.WIDGET_OPEN", session?.id))
        next.setOnClickPendingIntent(R.id.widget_action, intent("com.tienmai.matmonkey.WIDGET_OPEN", session?.id))
        manager.updateAppWidget(ComponentName(context, NextSessionWidget::class.java), next)
    }
}
