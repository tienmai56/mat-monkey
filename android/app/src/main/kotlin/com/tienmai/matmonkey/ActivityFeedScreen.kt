package com.tienmai.matmonkey

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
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
    val moreFeed by model.repository.moreFeedAvailable.collectAsStateWithLifecycle()
    val busy by model.busy.collectAsStateWithLifecycle()
    val techniqueLog by model.techniqueLog.collectAsStateWithLifecycle()
    val accountCreatedAt by model.accountCreatedAt.collectAsStateWithLifecycle()
    val interactions = remember(snapshot.likes, snapshot.comments, snapshot.tags) { FeedInteractions(snapshot) }
    val orderedPosts = remember(snapshot.posts) { snapshot.posts.sortedByDescending { it.text("published_at") } }
    val now = Instant.now()
    val upcomingPlans = snapshot.upcoming(owner, now)
    val openCrewSessions = snapshot.openCrewSessions(owner, now)
    val activityIsEmpty = snapshot.posts.isEmpty() && upcomingPlans.isEmpty() && openCrewSessions.isEmpty()
    LaunchedEffect(owner, snapshot.person(owner)?.text("gym")) { model.loadOpenMats() }
    LaunchedEffect(owner, snapshot, busy, techniqueLog) { model.checkAnnouncement(snapshot, owner) }
    Column(Modifier.fillMaxSize()) {
        TopLevelHeader("Activity") { MainHeaderActions(snapshot, nav) }
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            MonthReviewPeriod.current()?.takeIf { period -> accountCreatedAt?.let { period.isAvailableTo(it) } == true }?.let { period -> item(key = "month-review:${period.key}") {
                MonthReviewEntryCard(model, snapshot, owner, period) { nav.navigate(MonthReviewStory(period.key)) }
            } }
            if (snapshot.quick_logs != null) item { QuickLogWeek(model, snapshot, owner) }
            if (snapshot.quick_logs == null) snapshot.sessions.filter { session ->
                session.text("organizer") == owner && session.text("status") == "planned" && session.instant("starts_at")?.isAfter(Instant.now()) == false &&
                    snapshot.participants.any { it.text("session_id") == session.id && it.text("user_id") == owner && it.text("rsvp") == "going" && !it.flag("attended") }
            }.maxByOrNull { it.text("starts_at") }?.let { session -> item {
                ReadyToShareCard(session, snapshot) { nav.navigate(Complete(session.id)) }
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
            item(key = "follow-suggestions") {
                FollowSuggestions(
                    model,
                    snapshot,
                    owner,
                    open = { nav.navigate(FriendDetail(it)) },
                    seeAll = { nav.navigate(PeopleSearch) },
                )
            }
            item(key = "open-mats") { OpenMatsCard(model, owner, nav) }
            if (upcomingPlans.isNotEmpty()) item(key = "upcoming-roll") { UpcomingTickets(upcomingPlans, snapshot, owner = owner) { nav.navigate(TrainingDetail(it)) } }
            if (openCrewSessions.isNotEmpty()) item(key = "crew-plans") {
                UpcomingTickets(openCrewSessions, snapshot, owner = owner, title = "Open from your crew") { nav.navigate(TrainingDetail(it)) }
            }
            if (snapshot.posts.isNotEmpty()) item { SectionHeading("Activity", "house") }
            if (activityIsEmpty) item(key = "activity-memory-empty") {
                ActivityMemoryEmptyState(
                    hasPartners = snapshot.friendIDs(owner).isNotEmpty(),
                    onPlan = { nav.navigate(Create()) },
                    onPartners = { nav.navigate(Friends) },
                    onLogPast = { nav.navigate(Create(past = true)) },
                )
            }
            items(orderedPosts, key = { "post:${it.id}" }) { post -> PostCard(model, snapshot, owner, post, interactions = interactions, openPerson = { nav.navigate(FriendDetail(it)) }) { nav.navigate(PostDetail(post.id)) } }
            if (moreFeed && snapshot.posts.size >= 30) item { MMButton("Load more memories", { model.background { model.repository.moreFeed() } }, primary = false) }
        }
    }
}

/** iOS ReadyToShare: ink card, tilted paper camera tile, and compact coral action. */
@Composable
private fun ReadyToShareCard(session: kotlinx.serialization.json.JsonObject, snapshot: SocialSnapshot, complete: () -> Unit) {
    val people = snapshot.participants.count { it.text("session_id") == session.id && it.text("rsvp") == "going" }
    val shareLine = when (people) {
        0, 1 -> "Add a photo and share it with your crew."
        2 -> "Add a photo and share it with the two of you."
        else -> "Add a photo and share it with the $people of you."
    }
    Row(
        Modifier.fillMaxWidth().background(MMColor.ink900, androidx.compose.foundation.shape.RoundedCornerShape(24.dp)).padding(16.dp),
        horizontalArrangement = Arrangement.spacedBy(14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            Modifier.size(64.dp).background(MMColor.paper2, androidx.compose.foundation.shape.RoundedCornerShape(18.dp))
                .graphicsLayer { rotationZ = -4f },
            contentAlignment = Alignment.Center,
        ) { MMIcon("camera", null, Modifier.size(28.dp), tint = MMColor.ink500) }
        Column(Modifier.weight(1f)) {
            Text("How was ${session.text("title")}?", style = MaterialTheme.typography.titleMedium, color = MMColor.paper)
            Text(shareLine, Modifier.padding(top = 4.dp), style = MaterialTheme.typography.bodySmall, color = MMColor.ink200)
            androidx.compose.material3.Button(
                complete,
                Modifier.padding(top = 10.dp).heightIn(min = 36.dp),
                shape = androidx.compose.foundation.shape.CircleShape,
                contentPadding = PaddingValues(horizontal = 14.dp, vertical = 6.dp),
                colors = ButtonDefaults.buttonColors(containerColor = MMColor.accent),
            ) {
                MMIcon("camera", null, Modifier.size(16.dp), tint = MMColor.white)
                Spacer(Modifier.width(6.dp))
                Text("Complete & share", style = MaterialTheme.typography.labelMedium, color = MMColor.white)
            }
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
