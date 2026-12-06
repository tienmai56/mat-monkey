package com.tienmai.matmonkey

import android.view.LayoutInflater
import android.widget.TimePicker
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.clickable
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.compose.ui.Modifier
import androidx.compose.ui.Alignment
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import androidx.compose.ui.unit.dp
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import java.time.LocalTime
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

@OptIn(ExperimentalLayoutApi::class)
@Composable fun SessionTimeChoices(
    time: String,
    enabled: Boolean,
    latest: LocalTime? = null,
    presets: List<String> = listOf("06:30", "12:15", "18:00", "19:30"),
    select: (String) -> Unit,
) {
    var choosing by rememberSaveable { mutableStateOf(false) }
    var chosen by rememberSaveable { mutableStateOf(time) }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        (presets + time).distinct().forEach { value ->
            MMChoiceChip(time == value, { select(value) }, LocalTime.parse(value).format(DateTimeFormatter.ofPattern("h:mm a")), enabled = enabled && PlanTime.allowed(value, latest), compact = true)
        }
        MMChoiceChip(false, {
            chosen = latest?.let { minOf(LocalTime.parse(time), it).toString() } ?: time
            choosing = true
        }, "Other", enabled = enabled, compact = true, icon = "clock")
    }
    if (choosing) MMSheet(onDismissRequest = { choosing = false }, skipPartiallyExpanded = true) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp).padding(bottom = 34.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            MMDialogHeader("Choose a time", onClose = { choosing = false })
            AndroidView(
                modifier = Modifier.fillMaxWidth(),
                factory = { context ->
                    (LayoutInflater.from(context).inflate(R.layout.session_time_wheel, null) as TimePicker).apply {
                        setIs24HourView(false)
                        hour = LocalTime.parse(chosen).hour
                        minute = LocalTime.parse(chosen).minute
                        setOnTimeChangedListener { _, h, m -> chosen = LocalTime.of(h, m).toString() }
                    }
                },
            )
            MMDialogAction("Use this time", {
                select(latest?.let { minOf(LocalTime.parse(chosen), it).toString() } ?: chosen)
                choosing = false
            }, Modifier.fillMaxWidth(), MMDialogActionStyle.Primary, enabled)
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable fun SessionInvitePicker(snapshot: SocialSnapshot, owner: String, people: List<String>, invited: Set<String>, enabled: Boolean, avatarPhoto: @Composable (String) -> Unit, select: (Set<String>) -> Unit) {
    var expanded by remember { mutableStateOf(false) }
    var focusSearch by remember { mutableStateOf(false) }
    var query by remember { mutableStateOf("") }
    if (people.isEmpty()) {
        Text("Follow friends to invite them here.", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
        return
    }
    val streaks = remember(snapshot.friendships, snapshot.credits, people, owner) { people.associateWith { inviteStreak(snapshot, owner, it) } }
    val ranked = remember(people, streaks, snapshot.sessions, snapshot.participants) {
        people.distinct().sortedWith(
            compareByDescending<String> { streaks[it] ?: 0 }
                .thenByDescending { lastTrainingWith(snapshot, owner, it) }
                .thenBy { snapshot.name(it).lowercase() },
        )
    }
    val first = ranked.take(8)
    val shown = invited.filter { it !in first } + first
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(top = 8.dp, bottom = 4.dp),
        horizontalArrangement = Arrangement.spacedBy(MMSpacing.space4)) {
        if (people.size > 8) InviteUtilityTile("search", "Search", enabled) { focusSearch = true; expanded = true }
        shown.forEach { id ->
            val picked = id in invited
            Column(
                Modifier.width(64.dp).clip(RoundedCornerShape(MMRadius.radiusMd)).clickable(enabled = enabled) { select(if (picked) invited - id else invited + id) },
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(MMSpacing.space3),
            ) {
                Box {
                    Box(Modifier.size(52.dp).clip(CircleShape)) {
                        MMAvatar(snapshot.name(id), Modifier.fillMaxSize())
                        snapshot.person(id)?.text("avatar_key")?.takeIf(String::isNotBlank)?.let { avatarPhoto(it) }
                        if (picked) Box(Modifier.matchParentSize().border(2.dp, MMColor.accent, CircleShape))
                    }
                    if (picked) Box(Modifier.align(Alignment.BottomEnd).size(24.dp).background(MMColor.accent, CircleShape), contentAlignment = Alignment.Center) {
                        MMIcon("check", "${snapshot.name(id)} selected", Modifier.size(13.dp), MMColor.white)
                    } else if ((streaks[id] ?: 0) > 0) Row(
                        Modifier.align(Alignment.TopEnd).offset(x = 4.dp, y = (-4).dp).height(22.dp).background(MMColor.flame100, CircleShape).padding(horizontal = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        MMIcon("flame", null, Modifier.size(11.dp), MMColor.flame500)
                        Text(streaks.getValue(id).toString(), style = MaterialTheme.typography.bodySmall.copy(fontSize = 11.sp), fontWeight = FontWeight.Bold, color = MMColor.coral700)
                    }
                }
                Text(snapshot.name(id).substringBefore(' '), maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall)
            }
        }
        if (people.size > 8) InviteUtilityTile("users", "See all", enabled, count = ranked.size - shown.size) { focusSearch = false; expanded = true }
    }
    if (expanded) MMSheet(onDismissRequest = { expanded = false; query = "" }) {
        val requester = remember { FocusRequester() }
        LaunchedEffect(Unit) { if (focusSearch) requester.requestFocus() }
        val matches = ranked.filter { id ->
            val needle = query.trim().removePrefix("@").lowercase()
            needle.isEmpty() || snapshot.name(id).lowercase().split(Regex("\\s+")).any { it.startsWith(needle) } ||
                snapshot.person(id)?.text("username")?.lowercase()?.removePrefix("@")?.startsWith(needle) == true
        }
        Column(Modifier.fillMaxWidth().padding(horizontal = MMSpacing.space7).padding(bottom = MMSpacing.space7), verticalArrangement = Arrangement.spacedBy(MMSpacing.space5)) {
            Text("Invite friends", style = MaterialTheme.typography.headlineMedium)
            MMInput(query, { query = it }, "Search training partners", Modifier.focusRequester(requester))
            if (invited.isNotEmpty()) Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(MMSpacing.space3)) {
                invited.sortedBy(snapshot::name).forEach { id ->
                    Surface(onClick = { select(invited - id) }, shape = CircleShape, color = MMColor.ink900) {
                        Row(Modifier.padding(horizontal = MMSpacing.space5, vertical = MMSpacing.space4), verticalAlignment = Alignment.CenterVertically) {
                            Text(snapshot.name(id).substringBefore(' '), color = MMColor.white, style = MaterialTheme.typography.bodySmall)
                            Spacer(Modifier.width(MMSpacing.space2)); MMIcon("x", "Remove ${snapshot.name(id)}", Modifier.size(13.dp), MMColor.white)
                        }
                    }
                }
            }
            Text(if (query.isBlank()) "${people.size} friends" else "${matches.size} matches", style = MaterialTheme.typography.titleSmall)
            if (matches.isEmpty()) Column(Modifier.fillMaxWidth().padding(vertical = MMSpacing.space8), horizontalAlignment = Alignment.CenterHorizontally) {
                Text("No friends by that name", style = MaterialTheme.typography.titleMedium)
                Text("Only people who follow you show up here. Have them scan your code first.", color = MMColor.textSecondary, style = MaterialTheme.typography.bodySmall)
            } else LazyColumn(Modifier.heightIn(max = 380.dp)) {
                items(matches, key = { it }) { id ->
                    val picked = id in invited
                    Row(
                        Modifier.fillMaxWidth().heightIn(min = 60.dp).clickable(enabled = enabled) { select(if (picked) invited - id else invited + id) },
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(MMSpacing.space5),
                    ) {
                        MMAvatar(snapshot.name(id), Modifier.size(MMSpacing.tapTarget))
                        Column(Modifier.weight(1f)) {
                            Text(snapshot.name(id), style = MaterialTheme.typography.titleSmall)
                            Text(if ((streaks[id] ?: 0) > 0) "${streaks[id]}-week streak" else snapshot.person(id)?.text("username")?.takeIf(String::isNotBlank)?.let { "@$it" } ?: "Training partner", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
                        }
                        Checkbox(picked, { checked -> select(if (checked) invited + id else invited - id) }, colors = CheckboxDefaults.colors(checkedColor = MMColor.accent))
                    }
                }
            }
            val title = when (invited.size) { 0 -> "Done"; 1 -> "Add ${snapshot.name(invited.first()).substringBefore(' ')}"; else -> "Add ${invited.size} friends" }
            MMButton(title, { expanded = false; query = "" }, Modifier.fillMaxWidth())
        }
    }
}

@Composable private fun InviteUtilityTile(icon: String, label: String, enabled: Boolean, count: Int = 0, action: () -> Unit) {
    Column(Modifier.width(64.dp).clickable(enabled = enabled, onClick = action), horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Box(Modifier.size(52.dp).background(MMColor.surfaceSunken, CircleShape), contentAlignment = Alignment.Center) {
            if (count > 0) Text("+$count", style = MaterialTheme.typography.titleSmall, color = MMColor.textSecondary)
            else MMIcon(icon, null, Modifier.size(20.dp), MMColor.textSecondary)
        }
        Text(label, style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
    }
}

private fun inviteStreak(snapshot: SocialSnapshot, owner: String, id: String): Int {
    val friendship = snapshot.friendships.firstOrNull { setOf(it.text("a"), it.text("b")) == setOf(owner, id) } ?: return 0
    val weeks = snapshot.credits.filter { it.text("friendship_id") == friendship.id }.map { it.text("week_start") }
    val zone = runCatching { ZoneId.of(friendship.text("timezone")) }.getOrDefault(ZoneId.systemDefault())
    val now = snapshot.server_time?.let { runCatching { Instant.parse(it) }.getOrNull() } ?: Instant.now()
    return StreakCalculator.calculate(weeks, zone.id, now).current
}

private fun lastTrainingWith(snapshot: SocialSnapshot, owner: String, id: String): Instant? {
    val sessions = snapshot.sessions.associateBy { it.id }
    val shared = snapshot.participants.groupBy { it.text("session_id") }.filterValues { rows ->
        rows.any { it.text("user_id") == owner && it.text("rsvp") == "going" } && rows.any { it.text("user_id") == id && it.text("rsvp") == "going" }
    }.keys
    return shared.mapNotNull { sessions[it]?.instant("starts_at") }.filter { it <= Instant.now() }.maxOrNull()
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable fun RepeatRow(weeks: Int, endsOn: String?, first: String, time: String, enabled: Boolean, apply: (Int, String?) -> Unit) {
    var sheet by remember { mutableStateOf(false) }
    var pendingWeeks by remember { mutableIntStateOf(weeks) }
    var pendingEnd by remember { mutableStateOf(endsOn) }
    val context = androidx.compose.ui.platform.LocalContext.current
    Column {
        Row(
            Modifier.fillMaxWidth().heightIn(min = MMSpacing.tapTarget).clickable(enabled = enabled) {
                pendingWeeks = weeks
                pendingEnd = endsOn
                sheet = true
            },
            verticalAlignment = androidx.compose.ui.Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(MMSpacing.space5),
        ) {
            MMIcon("repeat-2", null, Modifier.size(22.dp))
            Text("Repeat", style = MaterialTheme.typography.titleSmall.copy(fontSize = 17.sp))
            Spacer(Modifier.weight(1f))
            Text(when (weeks) { 1 -> "Every week"; 2 -> "Every 2 weeks"; else -> "Doesn't repeat" }, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold)
            MMIcon("chevron-right", null, Modifier.size(18.dp), MMColor.textSecondary)
        }
        if (weeks > 0) {
            val start = runCatching { java.time.LocalDate.parse(first) }.getOrNull()
            val weekday = start?.format(DateTimeFormatter.ofPattern("EEEE")) ?: "Selected day"
            val clock = runCatching { LocalTime.parse(time).format(DateTimeFormatter.ofPattern("h:mm a")) }.getOrDefault(time)
            Text("${weekday}s at $clock · ${endsOn?.let { "Until $it" } ?: "No end date"}", Modifier.padding(start = 34.dp), style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
        }
    }
    if (sheet) MMSheet(onDismissRequest = { sheet = false }) {
        Column(Modifier.fillMaxWidth().padding(horizontal = MMSpacing.space7, vertical = MMSpacing.space6), verticalArrangement = Arrangement.spacedBy(MMSpacing.space5)) {
            Text("Repeat training", style = MaterialTheme.typography.headlineMedium)
            listOf(0 to "Doesn't repeat", 1 to "Every week", 2 to "Every 2 weeks").forEach { (value, label) ->
                Row(
                    Modifier.fillMaxWidth().heightIn(min = MMSpacing.tapTarget).clickable { pendingWeeks = value },
                    verticalAlignment = androidx.compose.ui.Alignment.CenterVertically,
                ) {
                    RadioButton(pendingWeeks == value, { pendingWeeks = value }, colors = RadioButtonDefaults.colors(selectedColor = MMColor.accent))
                    Text(label, style = MaterialTheme.typography.bodyLarge)
                }
            }
            if (pendingWeeks > 0) {
                HorizontalDivider(color = MMColor.controlBorder)
                Row(Modifier.fillMaxWidth().heightIn(min = MMSpacing.tapTarget), verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
                    Text("End on a date", Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge)
                    Switch(
                        checked = pendingEnd != null,
                        onCheckedChange = { checked -> pendingEnd = if (checked) java.time.LocalDate.parse(first).plusMonths(3).toString() else null },
                        colors = SwitchDefaults.colors(checkedThumbColor = MMColor.white, checkedTrackColor = MMColor.accent),
                    )
                }
                if (pendingEnd != null) Row(verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
                    TextButton({
                        val initial = java.time.LocalDate.parse(pendingEnd ?: first)
                        android.app.DatePickerDialog(context, { _, y, m, d -> pendingEnd = java.time.LocalDate.of(y, m + 1, d).toString() }, initial.year, initial.monthValue - 1, initial.dayOfMonth).apply {
                            datePicker.minDate = java.time.LocalDate.parse(first).atStartOfDay(java.time.ZoneId.systemDefault()).toInstant().toEpochMilli()
                        }.show()
                    }) { Text("Last training: $pendingEnd") }
                }
                Text(
                    "One invitation covers the series. Accepting joins every future training. You can decline or delete one date, or stop all future repeats from Training.",
                    style = MaterialTheme.typography.bodySmall,
                    color = MMColor.textSecondary,
                )
            }
            MMButton("Done", {
                apply(pendingWeeks, pendingEnd.takeIf { pendingWeeks > 0 })
                sheet = false
            }, Modifier.fillMaxWidth())
        }
    }
}

@Composable fun StopRepeatsButton(model: MatMonkeyViewModel, series: String) {
    var confirm by remember { mutableStateOf(false) }
    val busy by model.busy.collectAsStateWithLifecycle()
    TextButton({ confirm = true }, enabled = !busy) { Text("Stop all future repeats") }
    if (confirm) MMConfirmationSheet(
        title = "Stop all future repeats?",
        message = "Future planned sessions in this series will be cancelled. Past sessions and completed memories stay.",
        confirmTitle = "Stop repeats",
        dismissTitle = "Keep repeating",
        onConfirm = {
            model.run(onSuccess = { confirm = false; model.message.value = "Future repeats stopped." }) {
                model.command("stop_recurring_session", jsonObject("series_id" to series))
            }
        },
        onDismissRequest = { if (!busy) confirm = false },
        confirmEnabled = !busy,
    )
}
