package com.tienmai.matmonkey

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.navigation.NavHostController
import com.tienmai.matmonkey.data.PublishJob
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.time.*

@Composable fun ActivityFeedScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, jobs: List<PublishJob>, nav: NavHostController) {
    ContactSuggestionSyncEffect(model, owner)
    val undo by model.undoLog.collectAsStateWithLifecycle()
    val undoTraining by model.undoTraining.collectAsStateWithLifecycle()
    val busy by model.busy.collectAsStateWithLifecycle()
    val techniqueLog by model.techniqueLog.collectAsStateWithLifecycle()
    val now = Instant.now()
    val upcomingPlans = snapshot.upcoming(owner, now)
    val openCrewSessions = snapshot.openCrewSessions(owner, now)
    val activityIsEmpty = snapshot.posts.isEmpty() && upcomingPlans.isEmpty() && openCrewSessions.isEmpty()
    LaunchedEffect(owner, snapshot.person(owner)?.text("gym")) { model.loadOpenMats() }
    LaunchedEffect(owner, snapshot, busy, techniqueLog) { model.checkAnnouncement(snapshot, owner) }
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth().heightIn(min = 64.dp).padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
            MMLogo(Modifier.size(32.dp))
            Text("Activity", Modifier.weight(1f).padding(start = 8.dp), style = MaterialTheme.typography.headlineMedium)
            IconButton(model::refresh) { MMIcon("repeat-2", "Refresh activity") }
            IconButton({ nav.navigate(Notifications) }) { MMIcon("bell", "Notifications") }
        }
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            MonthReviewPeriod.current()?.let { period -> item(key = "month-review:${period.key}") {
                MonthReviewEntryCard(model, snapshot, owner, period) { nav.navigate(MonthReviewStory(period.key)) }
            } }
            if (snapshot.quick_logs != null) item { QuickLogWeek(model, snapshot, owner) }
            if (snapshot.quick_logs == null) snapshot.sessions.filter { session ->
                session.text("status") == "planned" && session.instant("starts_at")?.isAfter(Instant.now()) == false &&
                    snapshot.participants.any { it.text("session_id") == session.id && it.text("user_id") == owner && it.text("rsvp") == "going" && !it.flag("attended") }
            }.maxByOrNull { it.text("starts_at") }?.let { session -> item {
                MMCard(color = MMColor.sun100) {
                    Text(session.text("title"), style = MaterialTheme.typography.titleLarge)
                    TextButton({ nav.navigate(TrainingDetail(session.id)) }) { Text("View training") }
                }
            } }
            items(snapshot.log_matches.orEmpty(), key = { "match:${it.id}" }) { match -> MMCard {
                Text("Your roll found its crew", style = MaterialTheme.typography.titleMedium)
                Text("Your private log was matched to this training.")
                MMButton("Keep the match", { model.run { model.command("acknowledge_log_match", jsonObject("id" to match.id)) } }, primary = false)
                TextButton({ model.run { model.command("restore_matched_log", jsonObject("id" to match.id)) } }) { Text("Keep as a separate log") }
            } }
            items(jobs.filter { it.state != "complete" }, key = { "job:${it.id}" }) { job -> MMCard(color = MMColor.sun100) {
                Text(if (job.state == "failed") "Your memory needs another try" else "Sharing your memory…", style = MaterialTheme.typography.titleMedium)
                job.error?.let { Text(it) }
                if (job.state == "failed") MMButton("Retry upload", { model.retryPublish(job) }, primary = false)
            } }
            items(snapshot.pendingInvitations(owner), key = { "invite:${it.id}" }) { invite -> InvitationCard(model, invite, snapshot.invitationPreview(invite.id)) { nav.navigate(TrainingDetail(invite.id)) } }
            item(key = "follow-suggestions") { FollowSuggestions(model, snapshot, owner) { nav.navigate(FriendDetail(it)) } }
            item(key = "open-mats") { OpenMatsCard(model, owner, nav) }
            if (upcomingPlans.isNotEmpty()) item(key = "upcoming-roll") { UpcomingTickets(upcomingPlans, snapshot) { nav.navigate(TrainingDetail(it)) } }
            if (openCrewSessions.isNotEmpty()) item(key = "crew-plans") {
                UpcomingTickets(openCrewSessions, snapshot, title = "Open from your crew") { nav.navigate(TrainingDetail(it)) }
            }
            if (snapshot.posts.isNotEmpty()) item { SectionHeading("Activity", "house") }
            if (activityIsEmpty) item(key = "activity-memory-empty") {
                ActivityMemoryEmptyState(
                    hasPartners = snapshot.friendIDs(owner).isNotEmpty(),
                    onPlan = { nav.navigate(Create) },
                    onPartners = { nav.navigate(Friends) },
                    onLogPast = { nav.navigate(Create) },
                )
            }
            items(snapshot.posts.sortedByDescending { it.text("published_at") }, key = { "post:${it.id}" }) { post -> PostCard(model, snapshot, owner, post, openPerson = { nav.navigate(FriendDetail(it)) }) { nav.navigate(PostDetail(post.id)) } }
            if (snapshot.posts.size >= 30) item { MMButton("Load more memories", { model.run { model.repository.moreFeed() } }, primary = false) }
        }
    }
}

/** Matches iOS EmptyActivity's first-time state while keeping Android navigation native. */
@Composable
internal fun ActivityMemoryEmptyState(
    hasPartners: Boolean,
    onPlan: () -> Unit,
    onPartners: () -> Unit,
    onLogPast: () -> Unit,
) {
    MMMemoryEmptyState(
        title = "Good memories\nstart on the mat.",
        message = "Plan a training with your people.\nShare the photo after the rolls.",
        actionTitle = "Plan a training session",
        actionIcon = "plus",
        secondaryTitle = if (hasPartners) "Already trained? Log it" else "Add your mat people",
        secondaryIcon = if (hasPartners) "history" else "qr-code",
        onAction = onPlan,
        onSecondaryAction = if (hasPartners) onLogPast else onPartners,
    )
}
