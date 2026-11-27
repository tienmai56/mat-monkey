package com.tienmai.matmonkey

import android.content.Context
import android.app.DatePickerDialog
import android.app.TimePickerDialog
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.tienmai.matmonkey.data.PhotoPipeline
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import java.time.*
import java.time.format.DateTimeFormatter
import java.util.UUID

fun displayDate(value: String): String = runCatching { Instant.parse(value).atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("EEE, MMM d · h:mm a")) }.getOrDefault(value)
@Composable fun SessionTicket(session: JsonObject, snapshot: SocialSnapshot, onClick: () -> Unit) {
    val date = session.instant("starts_at")?.atZone(ZoneId.systemDefault())
    MMCard(Modifier.clickable(onClick = onClick)) {
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.background(MMColor.mint100, RoundedCornerShape(10.dp)).padding(12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Text(date?.dayOfWeek?.name?.take(3).orEmpty(), color = MMColor.mint700, style = MaterialTheme.typography.bodySmall)
                Text(date?.dayOfMonth?.toString().orEmpty(), style = MaterialTheme.typography.headlineMedium, color = MMColor.mint700)
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(session.text("title"), style = MaterialTheme.typography.titleMedium)
                Text(session.text("venue"), style = MaterialTheme.typography.bodySmall)
                Text(displayDate(session.text("starts_at")), style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) { MMAvatar(snapshot.name(session.text("organizer")), Modifier.size(28.dp)); Text("With ${snapshot.name(session.text("organizer"))}", style = MaterialTheme.typography.bodySmall) }
            }
            MMIcon("chevron-right", "Open training")
        }
    }
}
@Composable fun TrainingScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, nav: NavHostController) {
    var past by rememberSaveable { mutableStateOf(false) }
    val prepareIDs = snapshot.sessions.filter {
        it.text("organizer") == owner && it.text("status") == "planned" && it.instant("starts_at")?.isAfter(Instant.now()) == true
    }.sortedBy { it.text("starts_at") }.take(4).map { it.id }
    LaunchedEffect(owner, prepareIDs) { prepareIDs.forEach(model::prepareSessionInvitation) }
    ScreenContent(
        title = "Training",
        action = { MainHeaderActions(snapshot, nav) },
        horizontalPadding = 0.dp,
    ) {
        MMTabs(
            labels = listOf("Upcoming", "Past"),
            selectedIndex = if (past) 1 else 0,
            onSelect = { past = it == 1 },
            modifier = Modifier.padding(horizontal = MMSpacing.gutterScreen),
        )
        val mine = snapshot.sessions.filter { session ->
            val participant = snapshot.participants.firstOrNull { it.text("session_id") == session.id && it.text("user_id") == owner }
            session.text("status") != "cancelled" && participant?.text("rsvp") != "declined" && participant?.text("rsvp") != "invited" &&
                if (past) session.text("status") == "completed" || (session.instant("starts_at")?.isBefore(Instant.now()) == true)
                else session.text("status") == "planned" && session.instant("starts_at")?.isBefore(Instant.now()) != true
        }.sortedBy { it.text("starts_at") }.let { if (past) it.reversed() else it }
        if (mine.isEmpty()) {
            if (past) {
                MMIllustratedEmptyState(
                    artwork = MMEmptyArtwork.Plan,
                    title = "Your past training",
                    message = "Sessions show up here once their start time has passed. No photo needed.",
                    actionTitle = "Log a past session",
                    actionIcon = "history",
                    onAction = { nav.navigate(Create(past = true)) },
                )
            } else {
                MMIllustratedEmptyState(
                    artwork = MMEmptyArtwork.Plan,
                    title = "Summon\nyour crew",
                    message = "Pick a day. Bring your people.\nThe rounds will follow.",
                    actionTitle = "Plan a training session",
                    actionIcon = "plus",
                    secondaryTitle = "Already trained? Log it",
                    secondaryIcon = "history",
                    onAction = { nav.navigate(Create()) },
                    onSecondaryAction = { nav.navigate(Create(past = true)) },
                )
            }
        }
        mine.forEach { session ->
            Box(Modifier.padding(horizontal = MMSpacing.gutterScreen)) {
                SessionTicket(session, snapshot) { nav.navigate(TrainingDetail(session.id)) }
            }
        }
    }
}
@Composable fun CreateScreen(
    model: MatMonkeyViewModel,
    snapshot: SocialSnapshot,
    owner: String,
    back: () -> Unit,
    created: (String) -> Unit,
    editing: JsonObject? = null,
    initialPast: Boolean = false,
    goalID: String? = null,
) {
    val initial = remember(editing?.id, initialPast, goalID) {
        if (editing == null) {
            val today = LocalDate.now()
            PlanDraft(
                gym = snapshot.person(owner)?.text("gym").orEmpty(),
                past = initialPast,
                date = (if (initialPast) today.minusDays(1) else today.plusDays(1)).toString(),
                dates = if (initialPast) setOf(today.minusDays(1).toString()) else emptySet(),
                time = if (initialPast) "18:00" else "10:00",
            ).refreshed(today)
        }
        else {
            val start = editing.instant("starts_at")!!.atZone(ZoneId.systemDefault())
            val note = SessionNoteCodec.decode(editing.text("note"))
            PlanDraft(title = editing.text("title"), gym = editing.text("venue"), date = start.toLocalDate().toString(), dates = setOf(start.toLocalDate().toString()), time = start.toLocalTime().withSecond(0).withNano(0).toString(), note = note.note, focus = note.focus, privacy = editing.text("join_mode"), invited = snapshot.participants.filter { it.text("session_id") == editing.id && it.text("user_id") != owner }.map { it.text("user_id") }.toSet())
        }
    }
    val draftKey = editing?.let { "edit:${it.id}" } ?: goalID?.let { "plan-for-goal:$it" } ?: "plan"
    var raw by rememberSaveable { mutableStateOf(wireJson.encodeToString(PlanDraft.serializer(), initial)) }
    var loaded by remember { mutableStateOf(false) }
    val draft = remember(raw) { wireJson.decodeFromString<PlanDraft>(raw) }
    fun update(value: PlanDraft, force: Boolean = false) { if (!draft.locked || force) raw = wireJson.encodeToString(PlanDraft.serializer(), value) }
    val context = LocalContext.current
    val busy by model.busy.collectAsStateWithLifecycle()
    LaunchedEffect(Unit) {
        model.repository.draft(draftKey)?.let { saved ->
            runCatching { wireJson.decodeFromString<PlanDraft>(saved) }.getOrNull()?.let { restored ->
                raw = wireJson.encodeToString(PlanDraft.serializer(), if (editing == null) restored.refreshed() else restored)
            }
        }
        loaded = true
    }
    LaunchedEffect(raw, loaded) { if (loaded) { delay(350); model.repository.saveDraft(draftKey, raw) } }
    if (!loaded) { ScreenContent("Training", back) { Text("Loading your saved plan…") }; return }
    val createTitle = when {
        draft.locked -> "Retry remaining sessions"
        editing != null -> "Save training"
        draft.past -> "Next: add a photo"
        draft.intervalWeeks > 0 -> if (draft.invited.isEmpty()) "Create recurring training" else "Send recurring invites to ${draft.invited.size}"
        draft.dates.size > 1 && draft.invited.isEmpty() -> "Create ${draft.dates.size} sessions"
        draft.invited.isNotEmpty() -> "Send invites to ${draft.invited.size}"
        else -> "Create session"
    }
    val canSubmit = !busy && draft.gym.isNotBlank() && draft.dates.isNotEmpty() && runCatching { draft.schedules(ZoneId.systemDefault()); true }.getOrDefault(false)
    fun submit() = model.run {
        val chosen = draft.dates.sorted()
        require(chosen.isNotEmpty()) { "Choose at least one day." }
        val window = CalendarWindow(LocalDate.now(), draft.past)
        val starts = draft.schedules(ZoneId.systemDefault()).mapValues { Instant.parse(it.value) }
        require(editing != null || draft.locked || chosen.all { window.contains(LocalDate.parse(it)) }) { "The calendar changed. Check your dates and try again." }
        require(editing != null || draft.locked || starts.values.all { if (draft.past) it.isBefore(Instant.now()) else it.isAfter(Instant.now()) }) { "Choose a future time for your plan, or log a past session." }
        val focus = FocusTree.optional(draft.focus)
        require(FocusTree.valid(focus)) { "Give each focus item a title." }
        val note = SessionNoteCodec.encode(draft.note, focus)
        require(note.length <= 4000) { "Shorten your note or focus outline before saving." }
        val fields = jsonObject("title" to draft.submittedTitle, "starts_at" to starts.getValue(chosen.first()).toString(), "timezone" to (draft.frozenZone ?: model.timezone), "venue" to draft.gym.trim(), "note" to note, "invited" to if (draft.past) emptySet<String>() else draft.invited, "join_mode" to draft.privacy)
        if (editing == null) {
            var progress = draft.frozen(ZoneId.systemDefault()).copy(dates = chosen.toSet())
            update(progress, force = true)
            model.repository.saveDraft(draftKey, wireJson.encodeToString(PlanDraft.serializer(), progress))
            for (date in chosen) {
                var id = progress.created[date]
                if (id == null) {
                    val perDay = JsonObject(fields + jsonObject("starts_at" to starts.getValue(date).toString()) +
                        if (draft.intervalWeeks > 0) jsonObject("interval_weeks" to draft.intervalWeeks, "ends_on" to draft.endsOn) else jsonObject())
                    id = model.command(if (draft.intervalWeeks > 0) "create_recurring_session" else "create_session", perDay, "plan:${draft.intent}:$date", refresh = false).text("id")
                    require(id.isNotBlank()) { "The session could not be saved. Try again." }
                    progress = progress.copy(created = progress.created + (date to id))
                    model.repository.saveDraft(draftKey, wireJson.encodeToString(PlanDraft.serializer(), progress)); update(progress, force = true)
                }
                if (draft.past) for (guest in draft.invited) model.command("manage_participant", jsonObject("session_id" to id, "user_id" to guest, "remove" to false), "past:${draft.intent}:$guest:$date", refresh = false)
            }
            model.repository.refresh(); model.repository.clearDraft(draftKey)
            if (!draft.past && goalID != null) model.attachGoalToSessions(goalID, progress.created.values)
            created(progress.created.getValue(chosen.first()))
        } else {
            val guests = snapshot.participants.filter { it.text("session_id") == editing.id && it.text("user_id") != owner }.map { it.text("user_id") }.toSet()
            com.tienmai.matmonkey.data.SessionEditSaver(
                command = { operation, payload, intent -> model.command(operation, payload, intent, refresh = false) },
                persist = { progress -> model.repository.saveDraft(draftKey, wireJson.encodeToString(PlanDraft.serializer(), progress)); update(progress, force = true) },
            ).save(draft, editing, fields, guests, ZoneId.systemDefault())
            model.repository.refresh()
            model.repository.clearDraft(draftKey); created(editing.id)
        }
    }
    ScreenContent(
        if (editing == null) if (draft.past) "Log a past session" else "Plan a training" else "Edit training",
        back,
        footer = {
            Surface(color = MMColor.bgApp) {
                Column(Modifier.fillMaxWidth().padding(horizontal = MMSpacing.gutterScreen, vertical = MMSpacing.space5), verticalArrangement = Arrangement.spacedBy(MMSpacing.space3)) {
                    if (draft.locked) Text(if (draft.originalSaved) "Session updated. Retry to save any remaining additional sessions." else "Your schedule is saved for retry. Completed sessions will not be created again.", style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
                    MMButton(createTitle, ::submit, Modifier.fillMaxWidth(), enabled = canSubmit)
                }
            }
        },
    ) {
        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        if (editing == null && !draft.locked) MMTabs(listOf("Upcoming", "Already happened"), if (draft.past) 1 else 0, { update(draft.switched(it == 1)) })
        SessionTitleField(draft.title, { update(draft.copy(title = it)) })
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text("When", Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
            Text(if (draft.past) draft.dates.firstOrNull()?.let { runCatching { LocalDate.parse(it).format(DateTimeFormatter.ofPattern("EEE, MMM d")) }.getOrNull() }.orEmpty() else "${draft.dates.size} selected", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
        }
        SessionCalendar(draft.dates, draft.past, !draft.locked, editingDate = if (editing != null) initial.date else null, single = draft.intervalWeeks > 0) { selected ->
            update(draft.copy(dates = if (draft.intervalWeeks > 0) setOf((selected - draft.dates).firstOrNull() ?: selected.first()) else selected))
        }
        val latest = if (draft.past && draft.dates.singleOrNull() == LocalDate.now().toString()) LocalTime.now().withSecond(0).withNano(0) else null
        LaunchedEffect(latest) { latest?.let { if (!PlanTime.allowed(draft.time, it)) update(draft.copy(time = PlanTime.fit(draft.time, it))) } }
        SessionTimeChoices(draft.time, !draft.locked, latest) { update(draft.copy(time = it)) }
        if (editing == null && !draft.past) RepeatRow(draft.intervalWeeks, draft.endsOn, draft.dates.firstOrNull() ?: draft.date, draft.time, !draft.locked) { weeks, end ->
            update(draft.repeating(weeks).copy(endsOn = end))
        }
        if (editing != null) {
            draft.additional.forEach { extra -> key(extra.id) {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text("Additional session", Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                    IconButton({ update(draft.copy(additional = draft.additional.filterNot { it.id == extra.id })) }, enabled = !draft.locked) { MMIcon("x", "Remove time") }
                }
                SessionCalendar(setOf(extra.date), false, !draft.locked, editingDate = initial.date) { days ->
                    update(draft.copy(additional = draft.additional.map { if (it.id == extra.id) it.copy(date = days.single()) else it }))
                }
                SessionTimeChoices(extra.time, !draft.locked) { time -> update(draft.copy(additional = draft.additional.map { if (it.id == extra.id) it.copy(time = time) else it })) }
            } }
            MMButton("Add another time", {
                val last = draft.additional.lastOrNull()?.let { LocalDateTime.of(LocalDate.parse(it.date), LocalTime.parse(it.time)) }
                    ?: LocalDateTime.of(LocalDate.parse(draft.dates.firstOrNull() ?: draft.date), LocalTime.parse(draft.time))
                val next = last.plusHours(1)
                update(draft.copy(additional = draft.additional + ExtraSessionTime(date = next.toLocalDate().toString(), time = next.toLocalTime().toString())))
            }, primary = false, enabled = !draft.locked)
            Text("The first time updates this session. Each added time creates a separate session with the same details and guest list.", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
        }
        Text("Location", style = MaterialTheme.typography.titleMedium)
        GymSearchField(draft.gym, { update(draft.copy(gym = it)) }, snapshot.profiles.map { it.text("gym") }.filter(String::isNotBlank).distinct(), "Gym or venue")
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text("Description", Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
            Text("Optional", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
        }
        MMInput(draft.note, { update(draft.copy(note = it)) }, "Gi or no-gi? Bring anything?", singleLine = false)
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text("What are we working on?", Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
            Text(if (FocusTree.optional(draft.focus).isEmpty()) "Optional" else "${FocusTree.optional(draft.focus).count { it.isCompleted }}/${FocusTree.optional(draft.focus).size}", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
        }
        val localGoals by model.goals.collectAsStateWithLifecycle()
        if (localGoals.isNotEmpty()) Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            localGoals.forEach { goal ->
                val picked = draft.focus.any { it.goalID == goal.id }
                MMChoiceChip(picked, {
                    update(draft.copy(focus = if (picked) draft.focus.filterNot { it.goalID == goal.id }
                    else FocusTree.optional(draft.focus) + TrainingFocus(title = goal.title, goalID = goal.id)))
                }, goal.title)
            }
        }
        FocusEditor(draft.focus, allowsCompletion = draft.past, onChange = { update(draft.copy(focus = it)) })
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(if (draft.past) "Who was there" else "Invite friends", Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
            Text("${draft.invited.size} picked", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
        }
        SessionInvitePicker(snapshot, owner, (snapshot.inviteeIDs(owner) + draft.invited).distinct(), draft.invited, !draft.locked) { update(draft.copy(invited = it)) }
        if (editing != null) Text("Guests you keep retain their RSVP.", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
        else {
            Text("Who can join?", style = MaterialTheme.typography.titleMedium)
            MMTabs(listOf("Invited people", "Anyone with link"), if (draft.privacy == "link") 1 else 0, onSelect = {
                update(draft.copy(privacy = if (it == 1) "link" else "friends"))
            })
            if (draft.privacy == "link") Text("Friends can see this upcoming plan in Activity and join. Others can join using your invitation link.", style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
            Text("Create the session, then share its invitation link.", style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
        }
        }
    }
}
@Composable
private fun SessionTitleField(value: String, onValue: (String) -> Unit) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        BasicTextField(
            value = value,
            onValueChange = onValue,
            modifier = Modifier.weight(1f).heightIn(min = 52.dp),
            textStyle = MaterialTheme.typography.headlineLarge.copy(color = MMColor.textPrimary),
            cursorBrush = SolidColor(MMColor.accent),
            decorationBox = { field ->
                Box(contentAlignment = Alignment.CenterStart) {
                    if (value.isBlank()) Text("Session title", style = MaterialTheme.typography.headlineLarge, color = MMColor.textTertiary)
                    field()
                }
            },
        )
        if (value.isNotEmpty()) IconButton({ onValue("") }) { MMIcon("x", "Clear session title", Modifier.size(20.dp), MMColor.textTertiary) }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun FocusEditor(items: List<TrainingFocus>, allowsCompletion: Boolean, onChange: (List<TrainingFocus>) -> Unit) {
    var removeID by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(items.isEmpty()) { if (items.isEmpty()) onChange(listOf(TrainingFocus())) }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        MMCard {
            items.forEach { item -> key(item.id) {
                var menu by remember(item.id) { mutableStateOf(false) }
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Checkbox(
                        checked = item.isCompleted,
                        onCheckedChange = { checked -> onChange(items.map { if (it.id == item.id) it.copy(isCompleted = checked) else it }) },
                        modifier = Modifier.size(24.dp),
                        enabled = allowsCompletion && item.title.isNotBlank(),
                        colors = CheckboxDefaults.colors(checkedColor = MMColor.accent),
                    )
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        CompactFocusField(
                            value = item.title,
                            onValue = { title -> onChange(items.map { if (it.id == item.id) it.copy(title = title) else it }) },
                            placeholder = "Focus title",
                            strong = true,
                        )
                        val description = item.children.firstOrNull()
                        CompactFocusField(
                            value = description?.title.orEmpty(),
                            onValue = { value ->
                                val children = if (description == null) {
                                    if (value.isBlank()) item.children else listOf(TrainingFocus(title = value)) + item.children
                                } else item.children.map { if (it.id == description.id) it.copy(title = value) else it }
                                onChange(items.map { if (it.id == item.id) it.copy(children = children) else it })
                            },
                            placeholder = "Add a description",
                        )
                        item.children.drop(1).forEach { detail -> key(detail.id) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                CompactFocusField(
                                    value = detail.title,
                                    onValue = { value ->
                                        onChange(items.map { root ->
                                            if (root.id == item.id) root.copy(children = root.children.map { if (it.id == detail.id) it.copy(title = value) else it }) else root
                                        })
                                    },
                                    placeholder = "Detail",
                                    modifier = Modifier.weight(1f),
                                )
                                IconButton({
                                    onChange(items.map { if (it.id == item.id) it.copy(children = it.children.filterNot { child -> child.id == detail.id }) else it })
                                }, Modifier.size(MMSpacing.tapTarget)) { MMIcon("x", "Remove detail", Modifier.size(18.dp), MMColor.textTertiary) }
                            }
                        } }
                    }
                    Box {
                        IconButton({ menu = true }, Modifier.size(MMSpacing.tapTarget)) { MMIcon("ellipsis", "Focus options", Modifier.size(18.dp), MMColor.textTertiary) }
                        DropdownMenu(menu, { menu = false }) {
                            DropdownMenuItem({ Text("Add a detail") }, {
                                menu = false
                                onChange(items.map { if (it.id == item.id) it.copy(children = it.children + TrainingFocus()) else it })
                            })
                            DropdownMenuItem({ Text("Remove focus", color = MMColor.danger500) }, {
                                menu = false
                                if (item.children.any { it.title.isNotBlank() || it.children.isNotEmpty() }) removeID = item.id
                                else {
                                    val remaining = items.filterNot { it.id == item.id }
                                    onChange(if (remaining.isEmpty()) listOf(TrainingFocus()) else remaining)
                                }
                            })
                        }
                    }
                }
            } }
        }
        TextButton({
            val blank = items.any { it.title.isBlank() && it.children.all { child -> child.title.isBlank() } }
            if (!blank) onChange(FocusTree.optional(items) + TrainingFocus())
        }, Modifier.heightIn(min = MMSpacing.tapTarget)) {
            MMIcon("plus", null, Modifier.size(14.dp), MMColor.textLink)
            Spacer(Modifier.width(6.dp))
            Text("Add focus", color = MMColor.textLink, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold)
        }
        if (!FocusTree.valid(FocusTree.optional(items))) {
            Text("Name each focus, or remove the blank one.", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
        }
    }
    if (removeID != null) ModalBottomSheet(
        onDismissRequest = { removeID = null },
        containerColor = MMColor.surfaceCard,
        shape = RoundedCornerShape(topStart = MMRadius.radiusXl, topEnd = MMRadius.radiusXl),
    ) {
        Column(Modifier.padding(MMSpacing.space8), verticalArrangement = Arrangement.spacedBy(MMSpacing.space6)) {
            val focus = items.firstOrNull { it.id == removeID }
            Text("Remove ${focus?.title?.ifBlank { "this focus" } ?: "this focus"}?", style = MaterialTheme.typography.headlineMedium)
            Text("Its description and details go with it.", color = MMColor.textSecondary)
            MMButton("Remove focus", {
                val remaining = items.filterNot { it.id == removeID }
                onChange(if (remaining.isEmpty()) listOf(TrainingFocus()) else remaining)
                removeID = null
            }, Modifier.fillMaxWidth())
            MMButton("Keep focus", { removeID = null }, Modifier.fillMaxWidth(), primary = false)
        }
    }
}

@Composable
private fun CompactFocusField(
    value: String,
    onValue: (String) -> Unit,
    placeholder: String,
    modifier: Modifier = Modifier,
    strong: Boolean = false,
) {
    val style = if (strong) MaterialTheme.typography.bodyLarge.copy(fontWeight = FontWeight.SemiBold) else MaterialTheme.typography.bodySmall
    BasicTextField(
        value = value,
        onValueChange = onValue,
        modifier = modifier.fillMaxWidth().heightIn(min = 28.dp),
        textStyle = style.copy(color = MMColor.textPrimary),
        cursorBrush = SolidColor(MMColor.accent),
        decorationBox = { field ->
            Box(contentAlignment = Alignment.CenterStart) {
                if (value.isEmpty()) Text(placeholder, style = style, color = MMColor.textTertiary)
                field()
            }
        },
    )
}
@Composable fun SessionScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, id: String, nav: NavHostController) {
    val session = snapshot.session(id)
    var cancel by remember { mutableStateOf(false) }
    var preparingShare by rememberSaveable(id) { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val busy by model.busy.collectAsStateWithLifecycle()
    ScreenContent("Training", { nav.popBackStack() }) {
        if (snapshot.pendingInvitations(owner).any { it.id == id }) {
            val invite = snapshot.pendingInvitations(owner).first { it.id == id }
            val preview = snapshot.invitationPreview(id)
            Text("${invite.text("organizer_name")} invited you to train", style = MaterialTheme.typography.titleLarge)
            if (preview != null) {
                Text(preview.text("title"), style = MaterialTheme.typography.headlineMedium)
                Text(preview.text("venue")); Text(displayDate(preview.text("starts_at")))
                if (preview.text("series_id").isNotBlank()) Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    MMIcon("repeat-2", null); Text("Recurring training", color = MMColor.textSecondary)
                }
                val note = SessionNoteCodec.decode(preview.text("note"))
                if (note.note.isNotBlank()) Text(note.note)
                FocusTree.rows(note.focus).forEach { (item, depth) -> Text(item.title, Modifier.padding(start = (depth * 16).dp)) }
                Text("The crew", style = MaterialTheme.typography.titleMedium)
                (preview["participants"] as? JsonArray).orEmpty().forEach { p -> Text("${p.jsonObject.text("name")} · ${p.jsonObject.text("rsvp")}") }
            } else Text("The host hasn't shared a preview with this version yet.")
            MMButton("Accept invitation", { model.run { model.command("set_rsvp", jsonObject("session_id" to id, "rsvp" to "going")) } }, enabled = !busy)
            TextButton({ model.run { model.command("set_rsvp", jsonObject("session_id" to id, "rsvp" to "declined")); nav.popBackStack() } }, enabled = !busy) { Text("Decline") }
            return@ScreenContent
        }
        if (session == null) { MMEmpty("Training unavailable", "Refresh your training or ask the host for a new invitation.", action = "Refresh", onAction = model::refresh); return@ScreenContent }
        LaunchedEffect(id, session.text("organizer"), session.text("status")) {
            if (session.text("organizer") == owner && session.text("status") == "planned") model.prepareSessionInvitation(id)
        }
        SessionTicket(session, snapshot) { }
        if (session.text("series_id").isNotBlank()) Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            MMIcon("repeat-2", null); Text("Recurring training", color = MMColor.textSecondary)
        }
        val content = SessionNoteCodec.decode(session.text("note"))
        if (content.note.isNotBlank()) Text(content.note)
        FocusTree.rows(content.focus).forEach { (item, depth) -> Row(Modifier.padding(start = (depth * 16).dp), verticalAlignment = Alignment.CenterVertically) {
            if (session.text("organizer") == owner) Checkbox(item.isCompleted, { checked ->
                model.saveFocus(id, FocusTree.update(content.focus, item.id) { it.copy(isCompleted = checked) })
            })
            Text(item.title, style = (if (depth == 0) MaterialTheme.typography.titleMedium else MaterialTheme.typography.bodyMedium).copy(textDecoration = if (item.isCompleted) TextDecoration.LineThrough else TextDecoration.None))
        } }
        if (session.instant("starts_at")?.isAfter(Instant.now()) == false && session.text("status") != "cancelled") {
            SessionPhotos(model, snapshot, session, owner)
            val myAttendance = snapshot.participants.firstOrNull { it.text("session_id") == id && it.text("user_id") == owner }
            if (myAttendance?.text("rsvp") == "going" && !myAttendance.flag("attended") && session.text("status") == "planned" && snapshot.quick_logs != null)
                MMButton("Log this training", { model.markTrainingDone(id) }, enabled = !busy)
        }
        Text("The crew", style = MaterialTheme.typography.titleMedium)
        val participants = snapshot.participants.filter { it.text("session_id") == id }
        participants.forEach { p -> Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            MMAvatar(snapshot.name(p.text("user_id"))); Text(snapshot.name(p.text("user_id")), Modifier.weight(1f).padding(start = 12.dp)); Text(p.text("rsvp"), style = MaterialTheme.typography.bodySmall)
        } }
        val organizer = session.text("organizer") == owner
        if (session.text("status") == "planned") {
            if (organizer) {
                MMButton("Edit training & guests", { nav.navigate(EditTraining(id)) }, Modifier.fillMaxWidth(), primary = false)
                if (session.instant("starts_at")?.isAfter(Instant.now()) != true) MMButton("Complete & share", { nav.navigate(Complete(id)) }, Modifier.fillMaxWidth())
                MMButton(if (preparingShare) "Preparing share…" else "Share invitation", {
                    if (!preparingShare) {
                        preparingShare = true
                        scope.launch {
                            try { model.sessionInvitationURL(id, allowLegacy = true)?.let { share(context, it) } }
                            catch (error: Exception) { model.error.value = (error as? com.tienmai.matmonkey.network.CloudError)?.message ?: "Couldn't prepare that invitation. Try again." }
                            finally { preparingShare = false }
                        }
                    }
                }, Modifier.fillMaxWidth(), enabled = !preparingShare, primary = false)
                if (session.text("series_id").isNotBlank()) StopRepeatsButton(model, session.text("series_id"))
                TextButton({ cancel = true }) { Text("Cancel training", color = MMColor.danger500) }
            } else {
                val rsvp = participants.firstOrNull { it.text("user_id") == owner }?.text("rsvp")
                MMButton(if (rsvp == "going") "You're going" else "Join training", { model.run { model.command("set_rsvp", jsonObject("session_id" to id, "rsvp" to "going")) } }, Modifier.fillMaxWidth(), enabled = !busy && rsvp != "going")
                TextButton({ model.run { model.command("set_rsvp", jsonObject("session_id" to id, "rsvp" to "declined")); nav.popBackStack() } }, enabled = !busy) { Text("Decline") }
            }
        } else Text(if (session.text("status") == "cancelled") "This training was cancelled." else "Training completed. Good rolls, good company.")
    }
    if (cancel) AlertDialog(onDismissRequest = { cancel = false }, title = { Text("Cancel this training?") }, text = { Text("Your partners will see that this training is cancelled.") }, confirmButton = { TextButton({ cancel = false; model.run { model.command("cancel_session", jsonObject("session_id" to id)); nav.popBackStack() } }) { Text("Cancel training") } }, dismissButton = { TextButton({ cancel = false }) { Text("Keep training") } })
}
@Serializable data class CompletionDraft(val job: String = UUID.randomUUID().toString(), val caption: String = "", val attendees: Set<String> = emptySet(), val photo: String? = null, val media: List<String> = emptyList())
@Composable fun CompleteScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, id: String, nav: NavHostController) {
    val context = LocalContext.current
    var raw by rememberSaveable(id) { mutableStateOf(wireJson.encodeToString(CompletionDraft.serializer(), CompletionDraft(attendees = snapshot.participants.filter { it.text("session_id") == id && it.text("rsvp") == "going" }.map { it.text("user_id") }.toSet() + owner))) }
    val draft = remember(raw) { wireJson.decodeFromString<CompletionDraft>(raw) }
    fun update(value: CompletionDraft) { raw = wireJson.encodeToString(CompletionDraft.serializer(), value) }
    var loaded by remember { mutableStateOf(false) }
    val busy by model.busy.collectAsStateWithLifecycle()
    val terms = remember(owner) { context.getSharedPreferences("terms", Context.MODE_PRIVATE) }
    var accepted by rememberSaveable(owner) { mutableStateOf(terms.getBoolean("$owner:v1", false)) }
    LaunchedEffect(id) { model.repository.draft("complete:$id")?.let { if (runCatching { wireJson.decodeFromString<CompletionDraft>(it) }.isSuccess) raw = it }; loaded = true }
    LaunchedEffect(raw, loaded) { if (loaded) { delay(350); model.repository.saveDraft("complete:$id", raw) } }
    ScreenContent("Complete & share", { nav.popBackStack() }) {
        Text("Who made it to the mat?", style = MaterialTheme.typography.headlineMedium)
        snapshot.participants.filter { it.text("session_id") == id && it.text("rsvp") == "going" }.forEach { p -> val uid = p.text("user_id")
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) { Text(snapshot.name(uid), Modifier.weight(1f)); Checkbox(uid in draft.attendees, { checked -> if (uid != owner) update(draft.copy(attendees = if (checked) draft.attendees+uid else draft.attendees-uid)) }, enabled = uid != owner) }
        }
        snapshot.session(id)?.let { PostAudience(model, snapshot, it, owner) }
        MediaPicker(model, owner, draft.media.ifEmpty { listOfNotNull(draft.photo) }, { update(draft.copy(media = it, photo = null)) })
        MMInput(draft.caption, { update(draft.copy(caption = it)) }, "How were the rolls?", Modifier.heightIn(min = 180.dp), singleLine = false)
        if (!accepted) TermsAcceptance { accepted = true; terms.edit().putBoolean("$owner:v1", true).apply() }
        Text("Your memory is shared with your training circle. Only confirmed attendees count toward friendship streaks.", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
        MMButton("Share with the crew", { model.run { model.enqueuePublish(id, draft.caption, draft.attendees+owner, SessionMedia.store(draft.media.ifEmpty { listOfNotNull(draft.photo) }), draft.job); nav.popBackStack() } }, Modifier.fillMaxWidth(), enabled = !busy && loaded && accepted && (draft.photo != null || draft.media.isNotEmpty() || draft.caption.isNotBlank() || snapshot.session(id)?.let { snapshot.gallery(it).isNotEmpty() } == true))
    }
}
@Composable fun TermsAcceptance(accept: () -> Unit) {
    val context = LocalContext.current
    val configured = BuildConfig.TERMS_URL.startsWith("https://") && BuildConfig.PRIVACY_URL.startsWith("https://")
    MMCard {
        Text("Keep it kind. Keep it on the mat.", style = MaterialTheme.typography.titleMedium)
        Text("Share training you took part in. Ask before sharing photos of others. Harassment, hate, sexual content, and threats have no place here. Report content or block people from their profile.")
        if (configured) {
            TextButton({ openWeb(context, BuildConfig.TERMS_URL) }) { Text("Read terms & community guidelines") }
            TextButton({ openWeb(context, BuildConfig.PRIVACY_URL) }) { Text("Read privacy policy") }
            MMButton("I agree", accept, primary = false)
        } else Text("Posting will be available when the terms and privacy policy are configured for this build.")
    }
}
@Composable fun LocalPhoto(path: String) {
    val bitmap = remember(path) { android.graphics.BitmapFactory.decodeFile(path) }
    bitmap?.let { androidx.compose.foundation.Image(it.asImageBitmap(), "Selected training photo", Modifier.fillMaxWidth().heightIn(max = 280.dp), contentScale = androidx.compose.ui.layout.ContentScale.Crop) }
}

@Composable fun InvitationCard(model: MatMonkeyViewModel, invite: JsonObject, preview: JsonObject? = null, onDetails: () -> Unit = {}) {
    MMCard {
        Text("${invite.text("organizer_name").ifBlank { "A training partner" }} invited you to train", style = MaterialTheme.typography.titleMedium)
        preview?.let { Text(it.text("title"), style = MaterialTheme.typography.titleMedium); Text(it.text("venue"), color = MMColor.textSecondary) }
        MMButton("View details", onDetails, primary = false)
    }
}
