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
    val undo by model.undoLog.collectAsStateWithLifecycle()
    val undoTraining by model.undoTraining.collectAsStateWithLifecycle()
    val busy by model.busy.collectAsStateWithLifecycle()
    val techniqueLog by model.techniqueLog.collectAsStateWithLifecycle()
    LaunchedEffect(owner, snapshot, busy, techniqueLog) { model.checkAnnouncement(snapshot, owner) }
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth().heightIn(min = 64.dp).padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
            MMLogo(Modifier.size(32.dp))
            Text("Activity", Modifier.weight(1f).padding(start = 8.dp), style = MaterialTheme.typography.headlineMedium)
            IconButton(model::refresh) { MMIcon("repeat-2", "Refresh activity") }
            IconButton({ nav.navigate(Notifications) }) { MMIcon("bell", "Notifications") }
        }
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            if (snapshot.quick_logs != null) item {
                val monday = CalendarWindow.monday(LocalDate.now())
                val days = snapshot.trainedDays(owner)
                MMCard {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text("This week", Modifier.weight(1f), style = MaterialTheme.typography.titleLarge)
                        if (undo != null) TextButton({ model.undoQuickLog(undo!!) }) { Text("Undo") }
                        else if (undoTraining != null) TextButton(model::undoTrainingDone) { Text("Undo") }
                    }
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        (0L..6L).forEach { index ->
                            val day = monday.plusDays(index)
                            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                                Text(day.dayOfWeek.name.take(1), style = MaterialTheme.typography.bodySmall)
                                Text(if (day.toString() in days) "●" else "○", color = if (day.toString() in days) MMColor.accent else MMColor.textDisabled)
                            }
                        }
                    }
                    Text("${days.count { runCatching { LocalDate.parse(it) in monday..LocalDate.now() }.getOrDefault(false) }} days on the mat", style = MaterialTheme.typography.bodySmall)
                    MMButton("Log training", { model.quickLog() }, Modifier.fillMaxWidth())
                    if (undo != null) TextButton({ model.techniqueLog.value = undo }) { Text("Log techniques") }
                }
            }
            snapshot.sessions.filter { s -> s.text("status") == "planned" && s.instant("starts_at")?.isAfter(Instant.now()) == false &&
                snapshot.participants.any { it.text("session_id") == s.id && it.text("user_id") == owner && it.text("rsvp") == "going" && !it.flag("attended") }
            }.maxByOrNull { it.text("starts_at") }?.let { session -> item {
                MMCard(color = MMColor.sun100) {
                    Text(session.text("title"), style = MaterialTheme.typography.titleLarge)
                    Text("Did you make it to ${session.text("venue")}?", color = MMColor.textSecondary)
                    MMButton("Log this training", { model.markTrainingDone(session.id) })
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
            item(key = "open-mats") { OpenMatsCard(model, owner) }
            if (snapshot.upcoming(owner, Instant.now()).isNotEmpty()) item(key = "upcoming-roll") { UpcomingTickets(snapshot.upcoming(owner, Instant.now()), snapshot) { nav.navigate(TrainingDetail(it)) } }
            if (snapshot.posts.isEmpty()) item { MMEmpty("Your crew's story starts here", "Train together, then share a memory. Your partners' rolls will show up here.", action = "Find your partners", onAction = { nav.navigate(Friends) }) }
            items(snapshot.posts.sortedByDescending { it.text("published_at") }, key = { "post:${it.id}" }) { post -> PostCard(model, snapshot, owner, post) { nav.navigate(PostDetail(post.id)) } }
            if (snapshot.posts.size >= 30) item { MMButton("Load more memories", { model.run { model.repository.moreFeed() } }, primary = false) }
        }
    }
}
