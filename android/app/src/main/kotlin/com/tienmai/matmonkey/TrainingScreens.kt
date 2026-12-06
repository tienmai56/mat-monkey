package com.tienmai.matmonkey

import android.content.Context
import android.app.DatePickerDialog
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.border
import androidx.compose.foundation.selection.toggleable
import androidx.compose.ui.semantics.Role
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.Saver
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.constrainWidth
import androidx.compose.ui.unit.constrainHeight
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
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
private data class SessionTicketHue(val tint: Color, val ink: Color)

private fun sessionTicketHue(session: JsonObject, snapshot: SocialSnapshot, owner: String?): SessionTicketHue {
    if (owner != null && session.text("organizer") == owner) return SessionTicketHue(MMColor.coral100, MMColor.coral700)
    val organizer = session.text("organizer")
    val friendship = owner?.let { me ->
        snapshot.friendships.firstOrNull { row ->
            row.flag("active") && setOf(row.text("a"), row.text("b")) == setOf(me, organizer)
        }
    }
    return when (friendship?.text("hue")) {
        "sun" -> SessionTicketHue(MMColor.sun100, MMColor.sun600)
        "sky" -> SessionTicketHue(MMColor.sky100, MMColor.sky700)
        "plum" -> SessionTicketHue(MMColor.plum100, MMColor.plum700)
        "coral" -> SessionTicketHue(MMColor.coral100, MMColor.coral700)
        else -> SessionTicketHue(MMColor.mint100, MMColor.mint700)
    }
}

@Composable private fun SessionCardActions(title: String, share: (() -> Unit)?, checkIn: (() -> Unit)?, enabled: Boolean, memoryShared: Boolean, checkedIn: Boolean) {
    // Measure a full-copy row first; the fallback is another row, never a column.
    // Layout (rather than subcomposition) also supports the ticket's intrinsic height.
    Layout(
        modifier = Modifier.fillMaxWidth(),
        content = {
            SessionCardActionRow(title, share, checkIn, enabled, memoryShared, checkedIn, compact = false)
            SessionCardActionRow(title, share, checkIn, enabled, memoryShared, checkedIn, compact = true)
        },
    ) { rows, constraints ->
        val full = rows[0].measure(constraints.copy(minWidth = 0, maxWidth = Constraints.Infinity))
        val selected = if (full.width <= constraints.maxWidth) full else rows[1].measure(constraints)
        val width = constraints.constrainWidth(selected.width)
        layout(width, constraints.constrainHeight(selected.height)) { selected.placeRelative(width - selected.width, 0) }
    }
}

@Composable private fun SessionCardActionRow(title: String, share: (() -> Unit)?, checkIn: (() -> Unit)?, enabled: Boolean, memoryShared: Boolean, checkedIn: Boolean, compact: Boolean) {
    Row(
        horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.End),
    ) {
        val actionModifier = if (compact) Modifier.weight(1f) else Modifier
        if (share != null) SessionCardAction(
            if (memoryShared) "View memory" else "Post proof",
            if (memoryShared) "View memory from $title" else "Post training proof from $title",
            !memoryShared, enabled, share, modifier = actionModifier,
        )
        if (checkIn != null) SessionCardAction(
            if (checkedIn) "Checked in" else "Check in",
            if (checkedIn) "Checked in for $title. Review or edit check-in" else "Check in on bad habits for $title",
            false, enabled, checkIn, checkedIn, modifier = actionModifier, compact = compact,
        )
    }
}

@Composable private fun SessionCardAction(title: String, label: String, primary: Boolean, enabled: Boolean, action: () -> Unit, checkedIn: Boolean = false, modifier: Modifier = Modifier, compact: Boolean = false) {
    MMButton(
        text = title,
        onClick = action,
        modifier = modifier.semantics { contentDescription = label },
        enabled = enabled,
        primary = primary,
        size = MMButtonSize.Small,
        iconLeft = if (checkedIn && !compact) "check" else null,
        foreground = if (checkedIn) MMColor.mint700 else null,
        container = if (checkedIn) MMColor.mint100 else null,
    )
}

@Composable fun SessionTicket(
    session: JsonObject,
    snapshot: SocialSnapshot,
    owner: String? = null,
    reserveMenuSpace: Boolean = false,
    big: Boolean = false,
    completionStatus: String? = null,
    onComplete: (() -> Unit)? = null,
    onShareMemory: (() -> Unit)? = null,
    onCheckIn: (() -> Unit)? = null,
    memoryShared: Boolean = false,
    checkedIn: Boolean = false,
    actionsEnabled: Boolean = true,
    onClick: (() -> Unit)? = null,
) {
    val date = session.instant("starts_at")?.atZone(ZoneId.systemDefault())
    val organizerID = session.text("organizer")
    val embedded = (session["participants"] as? JsonArray).orEmpty().mapNotNull { it as? JsonObject }
    val organizerName = embedded
        .firstOrNull { it.text("user_id") == organizerID }
        ?.text("name")
        .orEmpty()
        .ifBlank { snapshot.name(organizerID) }
        .ifBlank { session.text("organizer_name") }
    val people = snapshot.participants.filter { it.text("session_id") == session.id }.ifEmpty { embedded }
    val avatarIDs = (listOf(organizerID) + people.filter { it.text("rsvp") == "going" || it.flag("attended") }.map { it.text("user_id") })
        .filter(String::isNotBlank).distinct().take(3)
    val hue = sessionTicketHue(session, snapshot, owner)
    val stubWidth = if (big) 96.dp else 84.dp
    val click = if (onClick == null) Modifier else Modifier.clickable(onClick = onClick)

    Box(Modifier.fillMaxWidth()) {
        Surface(
            modifier = Modifier.fillMaxWidth().then(click),
            shape = RoundedCornerShape(24.dp),
            color = MMColor.surfaceCard,
            shadowElevation = 2.dp,
        ) {
            Row(Modifier.height(IntrinsicSize.Min)) {
                Column(
                    Modifier.width(stubWidth).fillMaxHeight().background(hue.tint).padding(vertical = 16.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.Center,
                ) {
                    Text(
                        date?.dayOfWeek?.name?.take(3).orEmpty(),
                        color = hue.ink,
                        style = MaterialTheme.typography.titleSmall.copy(fontSize = 13.sp, lineHeight = 13.sp, letterSpacing = .52.sp),
                    )
                    Text(
                        date?.dayOfMonth?.toString().orEmpty(),
                        Modifier.padding(top = 4.dp, bottom = 2.dp),
                        style = MaterialTheme.typography.headlineLarge.copy(fontSize = if (big) 48.sp else 40.sp, lineHeight = if (big) 48.sp else 40.sp),
                        color = hue.ink,
                    )
                    Text(
                        date?.format(DateTimeFormatter.ofPattern("MMM"))?.uppercase().orEmpty(),
                        style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.Bold),
                        color = hue.ink,
                    )
                }
                Canvas(Modifier.width(2.dp).fillMaxHeight().padding(vertical = 10.dp)) {
                    drawLine(
                        color = MMColor.ink200,
                        start = androidx.compose.ui.geometry.Offset(size.width / 2f, 0f),
                        end = androidx.compose.ui.geometry.Offset(size.width / 2f, size.height),
                        strokeWidth = 2.dp.toPx(),
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(6.dp.toPx(), 4.dp.toPx())),
                    )
                }
                Column(
                    Modifier.weight(1f).padding(start = 16.dp, end = 14.dp, top = 14.dp, bottom = 14.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Text(
                        session.text("title").ifBlank { "Training" },
                        Modifier.padding(end = if (reserveMenuSpace) 30.dp else 0.dp),
                        style = MaterialTheme.typography.titleMedium,
                        color = MMColor.ink900,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        MMIcon("clock", null, Modifier.size(14.dp), MMColor.textTertiary)
                        Text(date?.format(DateTimeFormatter.ofPattern("h:mm a")).orEmpty(), style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary, maxLines = 1)
                        MMIcon("map-pin", null, Modifier.padding(start = 4.dp).size(14.dp), MMColor.textTertiary)
                        Text(session.text("venue"), Modifier.weight(1f), style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    Row(Modifier.padding(top = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                        SessionTicketAvatars(avatarIDs, snapshot, organizerID, organizerName)
                        Spacer(Modifier.weight(1f))
                        when {
                            completionStatus != null -> Unit
                            onComplete != null -> Button(
                                onClick = onComplete,
                                enabled = actionsEnabled,
                                modifier = Modifier.heightIn(min = 36.dp),
                                shape = CircleShape,
                                colors = ButtonDefaults.buttonColors(containerColor = MMColor.accent, contentColor = MMColor.white),
                                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp),
                            ) { Text("Complete session", style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.Bold), maxLines = 1) }
                            else -> Text(
                                if (owner != null && organizerID == owner) "You host" else "by ${organizerName.substringBefore(' ')}",
                                style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.SemiBold),
                                color = MMColor.textTertiary,
                                maxLines = 1,
                            )
                        }
                    }
                    if (onShareMemory != null || onCheckIn != null) {
                        SessionCardActions(session.text("title"), onShareMemory, onCheckIn, actionsEnabled, memoryShared, checkedIn)
                    }
                }
            }
        }
        Box(
            Modifier.align(Alignment.TopStart).offset(x = stubWidth - 9.dp, y = (-9).dp).size(18.dp).background(MMColor.bgApp, CircleShape),
        )
        Box(
            Modifier.align(Alignment.BottomStart).offset(x = stubWidth - 9.dp, y = 9.dp).size(18.dp).background(MMColor.bgApp, CircleShape),
        )
    }
}

@Composable
private fun SessionTicketAvatars(ids: List<String>, snapshot: SocialSnapshot, organizerID: String, organizerName: String) {
    val shown = ids.ifEmpty { listOf(organizerID) }.take(3)
    Box(Modifier.width((28 + (shown.size - 1).coerceAtLeast(0) * 18).dp).height(28.dp)) {
        shown.forEachIndexed { index, id ->
            val name = if (id == organizerID) organizerName else snapshot.name(id)
            MMAvatar(
                name,
                Modifier.offset(x = (index * 18).dp).size(28.dp).background(MMColor.white, CircleShape),
            )
        }
    }
}
@Composable fun TrainingScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, nav: NavHostController) {
    LaunchedEffect(owner, snapshot.server_time) { model.background { model.repository.loadTrainingHistory() } }
    var past by rememberSaveable { mutableStateOf(false) }
    var deleting by remember { mutableStateOf<JsonObject?>(null) }
    var preparingShareID by remember { mutableStateOf<String?>(null) }
    val busy by model.busy.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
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
        }.filter { !past || !snapshot.isRetiredTrainingCard(it.id) }
            .sortedBy { it.text("starts_at") }.let { if (past) it.reversed() else it }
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
        if (past && mine.isNotEmpty()) {
            Text(
                "Past training",
                Modifier.padding(start = 20.dp, end = 20.dp, top = MMSpacing.space4),
                style = MaterialTheme.typography.titleMedium,
                color = MMColor.textPrimary,
            )
        }
        mine.forEach { session ->
            val showsMenu = session.text("organizer") == owner && session.text("status") != "completed"
            val ownerRow = snapshot.participants.firstOrNull { it.text("session_id") == session.id && it.text("user_id") == owner }
            val completionStatus = if (past && (session.text("status") == "completed" || ownerRow?.flag("attended") == true || session.id in snapshot.shared_session_ids.orEmpty())) "Completed" else null
            val canComplete = past && session.text("organizer") == owner && ownerRow?.text("rsvp") == "going" &&
                ownerRow?.flag("attended") != true && completionStatus == null
            val memoryAction = if (past) snapshot.trainingMemoryAction(session.id, owner) else null
            val canCheckIn = past && snapshot.canCheckInTraining(session.id, owner)
            Box(Modifier.padding(horizontal = MMSpacing.gutterScreen)) {
                SessionTicket(
                    session,
                    snapshot,
                    owner = owner,
                    reserveMenuSpace = showsMenu,
                    completionStatus = completionStatus,
                    actionsEnabled = !busy,
                    onComplete = if (canComplete) ({
                        model.run(onSuccess = {
                            if (model.snapshot.value?.canReflect(owner, session.id) == true) nav.navigate(PrivateReflectionRoute(session.id, true))
                            else nav.navigate(Complete(session.id))
                        }) { check(model.completeTrainingSession(session.id)) { "Couldn’t mark training done. Try again." } }
                    }) else null,
                    onShareMemory = memoryAction?.let { action -> {
                        when (action) {
                            TrainingMemoryAction.Publish -> nav.navigate(Complete(session.id))
                            TrainingMemoryAction.ParticipantPhoto -> nav.navigate(ParticipantMemory(session.id))
                            TrainingMemoryAction.View -> {
                                val cached = snapshot.posts.firstOrNull { it.text("session_id") == session.id }?.id
                                if (cached != null) nav.navigate(PostDetail(cached))
                                else {
                                    val origin = nav.currentBackStackEntry
                                    model.run {
                                        val id = model.trainingMemoryPostID(session.id)
                                        checkNotNull(id) { "Couldn't open the memory. Try again." }
                                        if (nav.currentBackStackEntry === origin) nav.navigate(PostDetail(id))
                                    }
                                }
                            }
                        }
                    } },
                    onCheckIn = if (canCheckIn) ({ nav.navigate(PrivateReflectionRoute(session.id)) }) else null,
                    memoryShared = memoryAction == TrainingMemoryAction.View,
                    checkedIn = snapshot.reflection(session.id)?.checkIns?.isNotEmpty() == true,
                ) { nav.navigate(TrainingDetail(session.id)) }
                if (showsMenu) {
                    var menu by remember(session.id) { mutableStateOf(false) }
                    Box(Modifier.align(Alignment.TopEnd).padding(top = 2.dp, end = 2.dp)) {
                        IconButton({ menu = true }) { MMIcon("ellipsis", "Options for ${session.text("title")}", Modifier.size(20.dp), MMColor.ink700) }
                        MMDropdownMenu(menu, { menu = false }) {
                            if (!past) MMMenuItem("Share session", {
                                menu = false
                                if (preparingShareID == null) {
                                    preparingShareID = session.id
                                    scope.launch {
                                        try { model.sessionInvitationURL(session.id, allowLegacy = true)?.let { share(context, it) } }
                                        catch (error: Exception) { model.error.value = (error as? com.tienmai.matmonkey.network.CloudError)?.message ?: "Couldn't prepare that invitation. Try again." }
                                        finally { preparingShareID = null }
                                    }
                                }
                            }, icon = "share-2", enabled = preparingShareID == null)
                            MMMenuItem("Edit session", { menu = false; nav.navigate(EditTraining(session.id)) }, icon = "pencil")
                            MMMenuItem("Delete session", { menu = false; deleting = session }, icon = "trash-2", destructive = true)
                        }
                    }
                }
            }
            if (preparingShareID == session.id) Row(Modifier.padding(horizontal = MMSpacing.gutterScreen), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                CircularProgressIndicator(Modifier.size(16.dp), strokeWidth = 2.dp); Text("Preparing share…", style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
            }
        }
    }
    deleting?.let { session ->
        val hasOthers = snapshot.participants.any { it.text("session_id") == session.id && it.text("user_id") != owner }
        val series = session.text("series_id").takeIf(String::isNotBlank)
        MMConfirmationSheet(
            title = "Delete ${session.text("title").ifBlank { "this session" }}?",
            message = if (series != null) {
                "Delete just this session, or stop every future training in this repeat schedule. Past training stays saved."
            } else if (hasOthers) "It comes off everyone's schedule." else "It comes off your schedule.",
            confirmTitle = "Delete session",
            dismissTitle = "Keep it",
            onConfirm = {
                model.run(onSuccess = { deleting = null }) {
                    model.command("cancel_session", jsonObject("session_id" to session.id))
                }
            },
            onDismissRequest = { if (!busy) deleting = null },
            confirmEnabled = !busy,
            extraDestructiveTitle = series?.let { "Stop all future repeats" },
            onExtraDestructive = series?.let { seriesID ->
                {
                    model.run(onSuccess = { deleting = null; model.message.value = "Future repeats stopped." }) {
                        model.command("stop_recurring_session", jsonObject("series_id" to seriesID))
                    }
                }
            },
        )
    }
}
@Composable fun CreateScreen(
    model: MatMonkeyViewModel,
    snapshot: SocialSnapshot,
    owner: String,
    back: () -> Unit,
    created: (String, Boolean) -> Unit,
    editing: JsonObject? = null,
    initialPast: Boolean = false,
    goalID: String? = null,
    initialFriendID: String? = null,
) {
    val initial = remember(editing?.id, initialPast, goalID, initialFriendID) {
        if (editing == null) {
            val today = LocalDate.now()
            PlanDraft(
                gym = snapshot.person(owner)?.text("gym").orEmpty(),
                past = initialPast,
                date = (if (initialPast) today.minusDays(1) else today.plusDays(1)).toString(),
                dates = if (initialPast) setOf(today.minusDays(1).toString()) else emptySet(),
                time = if (initialPast) "18:00" else "10:00",
                invited = initialFriendID?.let(::setOf).orEmpty(),
            ).refreshed(today)
        }
        else {
            val start = editing.instant("starts_at")!!.atZone(ZoneId.systemDefault())
            val note = SessionNoteCodec.decode(editing.text("note"))
            PlanDraft(title = editing.text("title"), gym = editing.text("venue"), date = start.toLocalDate().toString(), dates = setOf(start.toLocalDate().toString()), time = start.toLocalTime().withSecond(0).withNano(0).toString(), note = note.note, focus = note.focus, privacy = editing.text("join_mode"), invited = snapshot.participants.filter { it.text("session_id") == editing.id && it.text("user_id") != owner }.map { it.text("user_id") }.toSet())
        }
    }
    val draftKey = editing?.let { "edit:${it.id}" }
        ?: goalID?.let { "plan-for-goal:$it" }
        ?: initialFriendID?.let { "plan-with:$it" }
        ?: "plan"
    var raw by rememberSaveable { mutableStateOf(wireJson.encodeToString(PlanDraft.serializer(), initial)) }
    var loaded by remember { mutableStateOf(false) }
    val draft = remember(raw, editing?.id) { wireJson.decodeFromString<PlanDraft>(raw).let { if (editing != null) it.singleSessionEdit() else it } }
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
    if (!loaded) {
        ScreenContent("Training", back, navigationIcon = "x", navigationLabel = "Close") { Text("Loading your saved plan…") }
        return
    }
    val createTitle = when {
        editing != null -> "Save training"
        draft.locked -> "Retry remaining sessions"
        draft.past -> "Save session"
        draft.intervalWeeks > 0 -> if (draft.invited.isEmpty()) "Create recurring training" else "Send recurring invites to ${draft.invited.size}"
        draft.dates.size > 1 && draft.invited.isEmpty() -> "Create ${draft.dates.size} sessions"
        draft.invited.isNotEmpty() -> "Send invites to ${draft.invited.size}"
        else -> "Create session"
    }
    val canSubmit = !busy && FocusTree.valid(FocusTree.optional(draft.focus)) && draft.gym.isNotBlank() && draft.dates.isNotEmpty() && runCatching { draft.schedules(ZoneId.systemDefault()); true }.getOrDefault(false)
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
            val atomicPast = draft.past && snapshot.mobile_latency_v1 == true && draft.created.isEmpty()
            var progress = draft.frozen(ZoneId.systemDefault()).copy(dates = chosen.toSet())
            update(progress, force = true)
            model.repository.saveDraft(draftKey, wireJson.encodeToString(PlanDraft.serializer(), progress))
            val uncreated = chosen.filterNot(progress.created::containsKey)
            if (snapshot.mobile_latency_v1 == true && uncreated.size > 1 && !draft.past && draft.intervalWeeks == 0) {
                for (dates in uncreated.chunked(16)) {
                    val items = dates.map { date ->
                        val key = java.util.UUID.nameUUIDFromBytes("plan:${draft.intent}:$date".toByteArray()).toString()
                        jsonObject("key" to key, "payload" to JsonObject(fields + jsonObject("starts_at" to starts.getValue(date).toString())))
                    }
                    val result = model.command("create_session_batch", jsonObject("items" to items), "batch:${draft.intent}:${dates.first()}", refresh = false)
                    val ids = result.getValue("items").jsonArray.map { it.jsonObject.text("id") }
                    require(ids.size == dates.size && ids.none(String::isBlank))
                    progress = progress.copy(created = progress.created + dates.zip(ids))
                    model.repository.saveDraft(draftKey, wireJson.encodeToString(PlanDraft.serializer(), progress))
                    update(progress, force = true)
                }
            }
            for (date in chosen) {
                var id = progress.created[date]
                if (id == null) {
                    val perDay = JsonObject(fields + jsonObject("starts_at" to starts.getValue(date).toString()) +
                        if (draft.intervalWeeks > 0) jsonObject("interval_weeks" to draft.intervalWeeks, "ends_on" to draft.endsOn) else jsonObject())
                    id = model.command(if (atomicPast) "create_past_session" else if (draft.intervalWeeks > 0) "create_recurring_session" else "create_session", if (atomicPast) JsonObject(perDay + jsonObject("attendees" to draft.invited)) else perDay, "plan:${draft.intent}:$date", refresh = false).text("id")
                    require(id.isNotBlank()) { "The session could not be saved. Try again." }
                    progress = progress.copy(created = progress.created + (date to id))
                    model.repository.saveDraft(draftKey, wireJson.encodeToString(PlanDraft.serializer(), progress)); update(progress, force = true)
                }
                if (draft.past && !atomicPast) {
                    for (guest in draft.invited) model.command("manage_participant", jsonObject("session_id" to id, "user_id" to guest, "remove" to false), "past:${draft.intent}:$guest:$date", refresh = false)
                    model.command(
                        "mark_training_done",
                        jsonObject("session_id" to id, "action_id" to id, "timezone" to model.timezone),
                        "past-done:${draft.intent}:$date",
                        refresh = false,
                    )
                }
            }
            if (snapshot.mobile_latency_v1 == true && progress.created.values.all { model.snapshot.value?.session(it) != null }) model.background { model.repository.refresh() } else model.repository.refresh()
            model.repository.clearDraft(draftKey)
            if (!draft.past && goalID != null) model.attachGoalToSessions(goalID, progress.created.values)
            created(progress.created.getValue(chosen.first()), draft.past)
        } else {
            val guests = snapshot.participants.filter { it.text("session_id") == editing.id && it.text("user_id") != owner }.map { it.text("user_id") }.toSet()
            com.tienmai.matmonkey.data.SessionEditSaver(
                command = { operation, payload, intent -> model.command(operation, payload, intent, refresh = false) },
                persist = { progress -> model.repository.saveDraft(draftKey, wireJson.encodeToString(PlanDraft.serializer(), progress)); update(progress, force = true) },
            ).save(draft, editing, fields, guests, ZoneId.systemDefault())
            if (snapshot.mobile_latency_v1 == true && !draft.originalSaved) model.background { model.repository.refresh() } else model.repository.refresh()
            model.repository.clearDraft(draftKey); created(editing.id, draft.past)
        }
    }
    ScreenContent(
        if (editing == null) if (draft.past) "Log a past session" else "Plan a training" else "Edit training",
        back,
        footer = {
            Surface(color = MMColor.bgApp) {
                Column(Modifier.fillMaxWidth().padding(start = MMSpacing.gutterScreen, end = MMSpacing.gutterScreen, top = 12.dp, bottom = 8.dp), verticalArrangement = Arrangement.spacedBy(MMSpacing.space3)) {
                    if (draft.locked) Text(if (editing != null) "Your changes are saved for retry. Tap Save training to finish." else "Your schedule is saved for retry. Completed sessions will not be created again.", style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
                    MMButton(createTitle, ::submit, Modifier.fillMaxWidth(), enabled = canSubmit, size = MMButtonSize.Large,
                        iconLeft = if (editing == null && !draft.past) "send" else null)
                }
            }
        },
        centerTitle = true,
        navigationIcon = if (editing == null) "x" else "chevron-left",
        navigationLabel = if (editing == null) "Close" else "Go back",
    ) {
        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(MMSpacing.sectionGap)) {
            if (editing == null && !draft.locked) {
                MMTabs(listOf("Upcoming", "Already happened"), if (draft.past) 1 else 0, { update(draft.switched(it == 1)) })
            }
            SessionTitleField(draft.title) { update(draft.copy(title = it)) }
            val dateHint = if (draft.past) draft.dates.firstOrNull()?.let {
                runCatching { LocalDate.parse(it).format(DateTimeFormatter.ofPattern("EEE, MMM d")) }.getOrNull()
            }.orEmpty() else "${draft.dates.size} selected"
            SessionFormSection("When", dateHint) {
                SessionCalendar(draft.dates, draft.past, !draft.locked, editingDate = if (editing != null) initial.date else null, single = draft.intervalWeeks > 0) { selected ->
                    update(draft.copy(dates = if (draft.intervalWeeks > 0) setOf((selected - draft.dates).firstOrNull() ?: selected.first()) else selected))
                }
                val latest = if (draft.past && draft.dates.singleOrNull() == LocalDate.now().toString()) LocalTime.now().withSecond(0).withNano(0) else null
                LaunchedEffect(latest) { latest?.let { if (!PlanTime.allowed(draft.time, it)) update(draft.copy(time = PlanTime.fit(draft.time, it))) } }
                SessionTimeChoices(draft.time, !draft.locked, latest) { update(draft.copy(time = it)) }
            }
            if (editing == null && !draft.past) RepeatRow(draft.intervalWeeks, draft.endsOn, draft.dates.firstOrNull() ?: draft.date, draft.time, !draft.locked) { weeks, end ->
                update(draft.repeating(weeks).copy(endsOn = end))
            }
            SessionFormSection("Location") {
                GymSearchField(draft.gym, { update(draft.copy(gym = it)) }, snapshot.profiles.map { it.text("gym") }.filter(String::isNotBlank).distinct(),
                    "Search gyms or addresses", formStyle = true, enabled = !draft.locked, iconLeft = "map-pin")
            }
            SessionFormSection("Description", "Optional") {
                MMFormInput(draft.note, { update(draft.copy(note = it)) }, "Gi or no-gi? Bring anything?", singleLine = false,
                    enabled = !draft.locked, accessibilityLabel = "Session description", compact = true)
            }
            val focus = FocusTree.optional(draft.focus)
            SessionFormSection("What are we working on?", if (focus.isEmpty()) "Optional" else "${focus.count { it.isCompleted }}/${focus.size}") {
                val localGoals by model.goals.collectAsStateWithLifecycle()
                FocusEditor(draft.focus, allowsCompletion = draft.past, goals = localGoals, onChange = { update(draft.copy(focus = it)) })
            }
            SessionFormSection(if (draft.past) "Who was there" else "Invite friends", "${draft.invited.size} picked") {
                SessionInvitePicker(snapshot, owner, (snapshot.inviteeIDs(owner) + draft.invited).distinct(), draft.invited, !draft.locked,
                    avatarPhoto = { key -> PrivatePhoto(model, key, "avatars", owner, Modifier.fillMaxSize(), description = null, placeholder = {}) }) { update(draft.copy(invited = it)) }
                if (editing != null) Text("Guests you keep retain their RSVP.", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
            }
            if (editing == null && !draft.past) SessionFormSection("Who can join") {
                MMTabs(listOf("Invited people", "Anyone with link"), if (draft.privacy == "link") 1 else 0, enabled = !draft.locked, onSelect = {
                    update(draft.copy(privacy = if (it == 1) "link" else "friends"))
                })
                val hintStyle = MaterialTheme.typography.bodyMedium.copy(fontSize = 14.sp)
                if (draft.privacy == "link") Text("Friends can see this upcoming plan in Activity and join. Others can join using your invitation link.", style = hintStyle, color = MMColor.textSecondary)
                Text("Create the session, then share its invitation link.", style = hintStyle, color = MMColor.textSecondary)
            }
        }
    }
}

@Composable
private fun SessionFormSection(title: String, hint: String? = null, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(title, Modifier.weight(1f), style = MaterialTheme.typography.titleSmall)
            if (hint != null) Text(hint, style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.SemiBold, color = MMColor.textTertiary)
        }
        content()
    }
}

@Composable
private fun SessionTitleField(value: String, onValue: (String) -> Unit) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        BasicTextField(
            value = value,
            onValueChange = onValue,
            modifier = Modifier.weight(1f).heightIn(min = MMSpacing.tapTarget).semantics { contentDescription = "Session title" },
            singleLine = true,
            textStyle = MaterialTheme.typography.headlineLarge.copy(fontSize = 30.sp, lineHeight = 33.sp, letterSpacing = (-1.05).sp, color = MMColor.textPrimary),
            cursorBrush = SolidColor(MMColor.accent),
            decorationBox = { field ->
                Box(contentAlignment = Alignment.CenterStart) {
                    if (value.isBlank()) Text("Session title", style = MaterialTheme.typography.headlineLarge.copy(fontSize = 30.sp, lineHeight = 33.sp, letterSpacing = (-1.05).sp), color = MMColor.textTertiary)
                    field()
                }
            },
        )
        if (value.isNotEmpty()) IconButton({ onValue("") }) { MMIcon("x", "Clear session title", Modifier.size(16.dp), MMColor.textTertiary) }
    }
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
internal fun FocusEditor(items: List<TrainingFocus>, allowsCompletion: Boolean, goals: List<LocalGoal> = emptyList(), onChange: (List<TrainingFocus>) -> Unit) {
    var removeID by remember { mutableStateOf<String?>(null) }
    var focusTitle by remember { mutableStateOf<String?>(null) }
    fun remove(node: TrainingFocus) {
        if (node.children.isEmpty()) onChange(FocusTree.remove(items, node.id)) else removeID = node.id
    }
    LaunchedEffect(items.isEmpty()) { if (items.isEmpty()) onChange(listOf(TrainingFocus())) }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (goals.any { it.title.isNotBlank() }) FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            goals.filter { it.title.isNotBlank() }.forEach { goal ->
                val uniqueName = goals.count { it.title.trim().equals(goal.title.trim(), true) } == 1
                val picked = items.firstOrNull { it.goalID == goal.id || (it.goalID == null && uniqueName && it.title.trim().equals(goal.title.trim(), true)) }
                MMChoiceChip(picked != null, {
                    if (picked != null) remove(picked)
                    else onChange(FocusTree.optional(items) + TrainingFocus(title = goal.title, goalID = goal.id))
                }, goal.title, compact = true, icon = if (picked == null) "plus" else "check")
            }
        }
        MMCard(contentPadding = PaddingValues(MMSpacing.space5)) {
            items.forEach { item -> key(item.id) {
                var menu by remember(item.id) { mutableStateOf(false) }
                val requester = remember { FocusRequester() }
                LaunchedEffect(focusTitle) {
                    if (focusTitle == item.id) { requester.requestFocus(); focusTitle = null }
                }
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    val canComplete = allowsCompletion && item.title.isNotBlank()
                    val checkShape = RoundedCornerShape(8.dp)
                    Box(
                        Modifier.padding(top = 2.dp).size(24.dp)
                            .background(if (item.isCompleted) MMColor.accent else MMColor.white, checkShape)
                            .then(if (item.isCompleted) Modifier else Modifier.border(2.dp, if (canComplete) MMColor.controlBorder else MMColor.ink200, checkShape))
                            .toggleable(item.isCompleted, enabled = canComplete, role = Role.Checkbox) { checked ->
                                onChange(FocusTree.update(items, item.id) { it.copy(isCompleted = checked) })
                            }.semantics { contentDescription = item.title.ifBlank { "Training focus" } },
                        contentAlignment = Alignment.Center,
                    ) { if (item.isCompleted) MMIcon("check", null, Modifier.size(16.dp), MMColor.white) }
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        CompactFocusField(
                            value = item.title,
                            onValue = { title -> onChange(items.map { if (it.id == item.id) it.copy(title = title) else it }) },
                            placeholder = "Focus title",
                            strong = true,
                            modifier = Modifier.focusRequester(requester),
                            completed = item.isCompleted,
                        )
                        val description = item.children.firstOrNull()
                        CompactFocusField(
                            value = description?.title.orEmpty(),
                            onValue = { value ->
                                val children = if (description == null) {
                                    if (value.isBlank()) item.children else listOf(TrainingFocus(title = value)) + item.children
                                } else if (value.isBlank() && item.children.size == 1 && description.children.isEmpty()) emptyList()
                                else item.children.map { if (it.id == description.id) it.copy(title = value) else it }
                                onChange(items.map { if (it.id == item.id) it.copy(children = children) else it })
                            },
                            placeholder = "Add a description",
                        )
                        if (description != null && (description.children.isNotEmpty() || item.children.size > 1)) {
                            IconButton({ remove(description) }) { MMIcon("x", "Remove description") }
                        }
                        FocusTree.rows(item.children).drop(1).forEach { (detail, depth) -> key(detail.id) {
                            Row(Modifier.padding(start = (12 * minOf(depth, 3)).dp), verticalAlignment = Alignment.CenterVertically) {
                                CompactFocusField(
                                    value = detail.title,
                                    onValue = { value ->
                                        onChange(FocusTree.update(items, detail.id) { it.copy(title = value) })
                                    },
                                    placeholder = "Detail",
                                    modifier = Modifier.weight(1f),
                                )
                                IconButton({ remove(detail) }, Modifier.size(MMSpacing.tapTarget)) { MMIcon("x", "Remove detail", Modifier.size(18.dp), MMColor.textTertiary) }
                            }
                        } }
                    }
                    Box {
                        IconButton({ menu = true }, Modifier.size(MMSpacing.tapTarget)) { MMIcon("ellipsis", "Focus options", Modifier.size(18.dp), MMColor.textTertiary) }
                        MMDropdownMenu(menu, { menu = false }) {
                            MMMenuItem("Add a detail", {
                                menu = false
                                onChange(items.map { if (it.id == item.id) it.copy(children = it.children + TrainingFocus()) else it })
                            }, icon = "plus")
                            MMMenuItem("Remove focus", {
                                menu = false
                                remove(item)
                            }, icon = "trash-2", destructive = true)
                        }
                    }
                }
            } }
        }
        TextButton({
            val blank = items.firstOrNull { it.title.isBlank() && it.children.isEmpty() }
            val row = blank ?: TrainingFocus().also { onChange(items + it) }
            focusTitle = row.id
        }, Modifier.heightIn(min = MMSpacing.tapTarget), contentPadding = PaddingValues(0.dp)) {
            MMIcon("plus", null, Modifier.size(14.dp), MMColor.textLink)
            Spacer(Modifier.width(6.dp))
            Text("Add focus", color = MMColor.textLink, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold)
        }
        if (!FocusTree.valid(FocusTree.optional(items))) {
            Text("Name each focus, or remove the blank one.", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
        }
    }
    removeID?.let { target ->
        val focus = FocusTree.find(items, target)
        MMConfirmationSheet(
            title = "Remove ${focus?.title?.ifBlank { "this focus" } ?: "this focus"}?",
            message = "Its description and details go with it.",
            confirmTitle = "Remove focus",
            dismissTitle = "Keep focus",
            onConfirm = {
                onChange(FocusTree.remove(items, target))
                removeID = null
            },
            onDismissRequest = { removeID = null },
        )
    }
}

@Composable
private fun CompactFocusField(
    value: String,
    onValue: (String) -> Unit,
    placeholder: String,
    modifier: Modifier = Modifier,
    strong: Boolean = false,
    completed: Boolean = false,
) {
    val style = if (strong) MaterialTheme.typography.bodyLarge.copy(fontSize = 16.sp, lineHeight = 20.sp, fontWeight = FontWeight.Bold) else MaterialTheme.typography.bodySmall
    BasicTextField(
        value = value,
        onValueChange = onValue,
        modifier = modifier.fillMaxWidth().heightIn(min = 24.dp).semantics { contentDescription = placeholder },
        maxLines = if (strong) 3 else 4,
        textStyle = style.copy(color = if (strong) MMColor.textPrimary else MMColor.textSecondary, textDecoration = if (completed) TextDecoration.LineThrough else TextDecoration.None),
        cursorBrush = SolidColor(MMColor.accent),
        decorationBox = { field ->
            Box(contentAlignment = Alignment.CenterStart) {
                if (value.isEmpty()) Text(placeholder, style = style, color = MMColor.ink900.copy(alpha = .25f))
                field()
            }
        },
    )
}
@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable fun SessionScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, id: String, nav: NavHostController) {
    val session = snapshot.session(id)
    LaunchedEffect(owner, id) {
        if (snapshot.mobile_latency_v1 == true) model.background { model.repository.hydrateTraining(id) }
    }
    val pending = snapshot.pendingInvitations(owner).firstOrNull { it.id == id }
    val preview = snapshot.invitationPreview(id)
    // pendingInvitations merges the private preview with its organizer metadata.
    // Prefer that merged row so a guest sees the same ticket and actions as iOS.
    val displayed = session ?: pending ?: preview
    var delete by remember { mutableStateOf(false) }
    var addPeople by remember { mutableStateOf(false) }
    var showDecline by remember { mutableStateOf(false) }
    var declineNote by rememberSaveable(id) { mutableStateOf("") }
    var picked by remember { mutableStateOf(emptySet<String>()) }
    var preparingShare by rememberSaveable(id) { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val busy by model.busy.collectAsStateWithLifecycle()
    val organizer = displayed?.text("organizer")?.ifBlank { pending?.text("organizer") }.orEmpty()
    val hostName = snapshot.name(organizer).substringBefore(' ').ifBlank { pending?.text("organizer_name")?.substringBefore(' ').orEmpty().ifBlank { "your host" } }
    val previewParticipants = (displayed?.get("participants") as? JsonArray).orEmpty().mapNotNull { it as? JsonObject }
    val participants = snapshot.participants.filter { it.text("session_id") == id }.ifEmpty { previewParticipants }
    val mine = participants.firstOrNull { it.text("user_id") == owner }
    val isOrganizer = organizer == owner
    val completed = displayed?.text("status") == "completed" || mine?.flag("attended") == true
    val past = displayed?.instant("starts_at")?.isAfter(Instant.now()) != true

    fun shareInvitation() {
        if (preparingShare) return
        preparingShare = true
        scope.launch {
            try { model.sessionInvitationURL(id, allowLegacy = true)?.let { share(context, it) } }
            catch (error: Exception) { model.error.value = (error as? com.tienmai.matmonkey.network.CloudError)?.message ?: "Couldn't prepare that invitation. Try again." }
            finally { preparingShare = false }
        }
    }

    ScreenContent(
        title = if (pending != null && mine?.text("rsvp") != "going") "Training invitation" else "",
        back = { nav.popBackStack() },
        action = if (displayed != null && isOrganizer) ({
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (completed || past) IconButton({ delete = true }, enabled = !busy) {
                    MMIcon("trash-2", if (completed) "Delete completed session" else "Delete planned session", Modifier.size(20.dp))
                }
                if (!completed) TextButton({ nav.navigate(EditTraining(id)) }, enabled = !busy) {
                    MMIcon("pencil", null, Modifier.size(17.dp)); Spacer(Modifier.width(6.dp)); Text("Edit session")
                }
                IconButton(::shareInvitation, enabled = !preparingShare) { MMIcon("share-2", "Share session", Modifier.size(20.dp)) }
            }
        }) else null,
        footer = if (displayed == null) null else ({
            Surface(color = MMColor.bgApp, shadowElevation = 6.dp) {
                SessionDetailActions(
                    session = displayed,
                    snapshot = snapshot,
                    owner = owner,
                    completed = completed,
                    past = past,
                    rsvp = mine?.text("rsvp")?.ifBlank { null } ?: if (pending != null) "invited" else null,
                    preparingShare = preparingShare,
                    busy = busy,
                    onComplete = {
                        if (completed) nav.navigate(Complete(id))
                        else model.run(onSuccess = {
                            if (model.snapshot.value?.canReflect(owner, id) == true) nav.navigate(PrivateReflectionRoute(id, true))
                            else nav.navigate(Complete(id))
                        }) { check(model.completeTrainingSession(id)) { "Couldn’t mark training done. Try again." } }
                    },
                    onAddPeople = { picked = emptySet(); addPeople = true },
                    onCopyLink = { scope.launch { model.sessionInvitationURL(id, allowLegacy = true)?.let { url ->
                        val clipboard = context.getSystemService(android.content.ClipboardManager::class.java)
                        clipboard.setPrimaryClip(android.content.ClipData.newPlainText("Training invitation", url))
                        model.message.value = "Invitation link copied"
                    } } },
                    onAccept = { model.run { model.command("set_rsvp", jsonObject("session_id" to id, "rsvp" to "going")) } },
                    onDecline = { showDecline = true },
                    onCorrectAttendance = { model.run { model.command("correct_attendance", jsonObject("session_id" to id, "user_id" to owner, "attended" to false)); nav.popBackStack() } },
                )
            }
        }),
    ) {
        if (preparingShare) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            CircularProgressIndicator(Modifier.size(16.dp), strokeWidth = 2.dp); Text("Preparing share…", style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
        }
        if (displayed == null) {
            MMEmpty("Training unavailable", "Refresh your training or ask the host for a new invitation.", action = "Refresh", onAction = model::refresh)
            return@ScreenContent
        }
        LaunchedEffect(id, organizer, displayed.text("status")) {
            if (isOrganizer && displayed.text("status") == "planned") model.prepareSessionInvitation(id)
        }
        if (pending != null && session == null) Text("$hostName invited you to train", style = MaterialTheme.typography.titleLarge)
        SessionTicket(displayed, snapshot, owner = owner, big = true)
        SessionMetadataCard(displayed)
        val content = SessionNoteCodec.decode(displayed.text("note"))
        if (content.note.isNotBlank()) Text("“${content.note}”", color = MMColor.ink700, style = MaterialTheme.typography.bodyMedium)
        if (content.focus.isNotEmpty() || (isOrganizer && !completed)) key(owner, id) {
            val goals by model.goals.collectAsStateWithLifecycle()
            SessionDetailFocus(displayed, isOrganizer, completed || past, goals,
                onToggle = { itemID, checked -> model.saveFocus(id, FocusTree.update(content.focus, itemID) { it.copy(isCompleted = checked) }) },
                onSave = { plan -> model.saveDetailFocus(owner, id, plan) })
        }
        if (completed && snapshot.privateReflectionsAvailable && snapshot.canReflect(owner, id)) {
            SessionPrivateReflectionCard(snapshot, id) { nav.navigate(PrivateReflectionRoute(id, false)) }
        }
        val hasSessionMedia = snapshot.gallery(displayed).isNotEmpty() || snapshot.media.any {
            it.text("session_id") == id && it.flag("session_photo") && it.text("state") == "ready"
        }
        if (mine?.text("rsvp") != "invited" && pending == null && (!completed || hasSessionMedia)) SessionPhotos(
            model, snapshot, displayed, owner,
            allowEditing = past && displayed.text("status") != "cancelled",
        )
        Text("Who's coming", style = MaterialTheme.typography.titleMedium)
        MMCard {
            val ordered = participants.sortedBy { if (it.text("user_id") == organizer) 0 else 1 }
            ordered.forEachIndexed { index, person ->
                SessionAttendeeRow(model, snapshot, displayed, person, owner, isOrganizer)
                if (index < ordered.lastIndex) HorizontalDivider(color = MMColor.ink900.copy(alpha = .08f))
            }
            if (ordered.isEmpty()) Text("No one has responded yet.", color = MMColor.textTertiary)
        }
        if (isOrganizer) {
            val notes = participants.filter { person ->
                person.text("rsvp") == "declined" && snapshot.decline_notes.any {
                    it.text("session_id") == id && it.text("user_id") == person.text("user_id") && it.text("note").isNotBlank()
                }
            }
            if (notes.isNotEmpty()) Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                MMIcon("lock", null, Modifier.size(14.dp), MMColor.textTertiary)
                val first = notes.first().let { it.text("name").ifBlank { snapshot.name(it.text("user_id")) } }.substringBefore(' ')
                Text(if (notes.size == 1) "Only you can see $first's note." else "Only you can see these notes.", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
            }
        }
        if (displayed.text("series_id").isNotBlank() && isOrganizer && !completed) StopRepeatsButton(model, displayed.text("series_id"))
        if (displayed.text("status") == "cancelled") Text("This training was cancelled.", color = MMColor.textSecondary)
    }

    if (addPeople && displayed != null) {
        val addable = snapshot.inviteeIDs(owner).filter { id -> participants.none { it.text("user_id") == id } }
        MMSheet(onDismissRequest = { addPeople = false }) {
            Column(Modifier.fillMaxWidth().padding(MMSpacing.space7), verticalArrangement = Arrangement.spacedBy(MMSpacing.space5)) {
                Text("Add people", style = MaterialTheme.typography.headlineMedium)
                Text("They're added straight to the session.", color = MMColor.textSecondary)
                if (addable.isEmpty()) Text("All your friends are already in.", color = MMColor.textTertiary)
                addable.forEach { personID ->
                    Row(Modifier.fillMaxWidth().heightIn(min = 52.dp).clickable { picked = if (personID in picked) picked - personID else picked + personID }, verticalAlignment = Alignment.CenterVertically) {
                        MMAvatar(snapshot.name(personID), Modifier.size(40.dp)); Text(snapshot.name(personID), Modifier.weight(1f).padding(start = 12.dp), style = MaterialTheme.typography.titleSmall)
                        Checkbox(personID in picked, { checked -> picked = if (checked) picked + personID else picked - personID }, colors = CheckboxDefaults.colors(checkedColor = MMColor.accent))
                    }
                }
                MMButton(if (picked.isEmpty()) "Add" else "Add ${picked.size}", {
                    val selection = picked
                    addPeople = false
                    model.run { selection.forEach { personID -> model.command("manage_participant", jsonObject("session_id" to id, "user_id" to personID, "remove" to false), refresh = false) }; model.repository.refresh() }
                }, Modifier.fillMaxWidth(), enabled = picked.isNotEmpty() && !busy)
            }
        }
    }

    if (showDecline) MMSheet(onDismissRequest = { showDecline = false }) {
        Column(Modifier.fillMaxWidth().padding(MMSpacing.space7), verticalArrangement = Arrangement.spacedBy(MMSpacing.space5)) {
            Text("Note for $hostName", style = MaterialTheme.typography.headlineMedium)
            MMInput(declineNote, { declineNote = it.take(200) }, "Anything $hostName should know?", Modifier.heightIn(min = 112.dp), singleLine = false)
            Text("Optional. Only $hostName sees it.", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                listOf("Can't make the time", "Nursing an injury", "Next one for sure").forEach { starter ->
                    MMChoiceChip(declineNote.contains(starter), {
                        if (!declineNote.contains(starter)) declineNote = ((declineNote.trim().takeIf(String::isNotEmpty)?.plus(" ") ?: "") + "$starter. ").take(200)
                    }, starter)
                }
            }
            MMButton(if (declineNote.isBlank()) "Decline" else "Decline & send note", {
                val note = declineNote.trim()
                showDecline = false
                model.run {
                    val payload = if (note.isBlank()) jsonObject("session_id" to id, "rsvp" to "declined")
                    else jsonObject("session_id" to id, "rsvp" to "declined", "note" to note)
                    model.command("set_rsvp", payload)
                    model.message.value = if (note.isBlank()) "Declined. No hard feelings." else "Declined. $hostName got your note."
                    nav.popBackStack()
                }
            }, Modifier.fillMaxWidth(), enabled = !busy)
        }
    }

    if (delete && displayed != null) MMConfirmationSheet(
        title = if (completed) "Delete completed session?" else "Delete planned session?",
        message = if (completed) {
            "This permanently deletes the session and everyone's photos, videos, comments and shared memory. It also removes this session from training history and streaks. This can't be undone."
        } else if (participants.any { it.text("user_id") != owner }) {
            "This planned session comes off everyone's schedule. Other sessions in a repeat schedule stay saved."
        } else {
            "This planned session comes off your schedule. Other sessions in a repeat schedule stay saved."
        },
        confirmTitle = "Delete session",
        dismissTitle = "Keep session",
        onConfirm = {
            model.run(onSuccess = {
                delete = false
                if (completed) model.message.value = "Session deleted"
                nav.popBackStack()
            }) {
                model.command(if (completed) "delete_completed_session" else "cancel_session", jsonObject("session_id" to id))
            }
        },
        onDismissRequest = { if (!busy) delete = false },
        confirmEnabled = !busy,
    )
}

@Composable private fun SessionMetadataCard(session: JsonObject) {
    val rows = buildList {
        add(Triple("map-pin", session.text("venue"), true))
        add(Triple("clock", displayDate(session.text("starts_at")), true))
        if (session.text("series_id").isNotBlank()) add(Triple("repeat-2", "Recurring training", true))
        add(Triple(if (session.text("join_mode") == "link") "globe" else "lock", if (session.text("join_mode") == "link") "Anyone with the link (Mat Monkey account required)" else "Friends only", false))
    }
    Surface(Modifier.fillMaxWidth(), shape = RoundedCornerShape(22.dp), color = MMColor.surfaceCard, shadowElevation = 2.dp) {
        Column(Modifier.padding(horizontal = 16.dp, vertical = 6.dp)) {
            rows.forEach { (icon, text, divider) ->
                Row(Modifier.fillMaxWidth().padding(vertical = 11.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    MMIcon(icon, null, Modifier.size(18.dp), MMColor.textTertiary)
                    Text(text, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, color = MMColor.textPrimary)
                }
                if (divider) HorizontalDivider(color = MMColor.ink900.copy(alpha = .08f))
            }
        }
    }
}

private val focusDraftSaver = Saver<SessionFocusDraft?, String>(
    save = { it?.let { draft -> wireJson.encodeToString(SessionFocusDraft.serializer(), draft) } },
    restore = { wireJson.decodeFromString(SessionFocusDraft.serializer(), it) },
)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun SessionDetailFocus(
    session: JsonObject,
    organizer: Boolean,
    allowsCompletion: Boolean,
    goals: List<LocalGoal>,
    onToggle: (String, Boolean) -> Unit,
    onSave: suspend (SessionFocusDraft) -> Unit,
) {
    val items = remember(session.text("note")) { SessionNoteCodec.decode(session.text("note")).focus }
    if (items.isEmpty() && !organizer) return
    var draft by rememberSaveable(stateSaver = focusDraftSaver) { mutableStateOf(null) }
    var failure by rememberSaveable { mutableStateOf<String?>(null) }
    var saving by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    fun openEditor() {
        draft = SessionFocusDraft.from(session)
        failure = null
    }
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text("What we're working on", Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
        if (organizer) IconButton(::openEditor) { MMIcon("pencil", "Edit session focus", Modifier.size(18.dp), MMColor.textTertiary) }
    }
    if (items.isEmpty()) {
        MMButton("Add a focus", ::openEditor, Modifier.fillMaxWidth(), primary = false, iconLeft = "plus")
    } else {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            if (organizer && allowsCompletion) Text("Mark what you worked on.", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
            Spacer(Modifier.weight(1f))
            val completed = items.count { it.isCompleted }
            Text("$completed/${items.size}", Modifier.semantics { contentDescription = "$completed of ${items.size} focuses completed" },
                style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
        }
        SessionFocusChecklist(items, organizer && allowsCompletion, onToggle)
    }
    val editing = draft ?: return
    if (!organizer) return
    MMSheet(
        onDismissRequest = { draft = null },
        dismissEnabled = !saving,
        skipPartiallyExpanded = true,
        containerColor = MMColor.bgApp,
    ) {
        Column(Modifier.fillMaxWidth().fillMaxHeight(.94f).imePadding()) {
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = MMSpacing.space7),
                verticalArrangement = Arrangement.spacedBy(MMSpacing.space5)) {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text("What are we working on?", Modifier.weight(1f),
                        style = MaterialTheme.typography.headlineMedium.copy(fontSize = 22.sp, lineHeight = 26.sp))
                    IconButton({ draft = null }, enabled = !saving) { MMIcon("x", "Close focus editor") }
                }
                FocusEditor(editing.items, allowsCompletion, goals) { updated ->
                    if (!saving) {
                        draft = editing.copy(items = updated)
                        failure = null
                    }
                }
            }
            Column(Modifier.fillMaxWidth().padding(MMSpacing.space6), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                failure?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MMColor.danger500) }
                MMButton(if (saving) "Saving…" else "Save focus plan", {
                    if (!saving) {
                        saving = true
                        failure = null
                        scope.launch {
                            try {
                                onSave(editing)
                                draft = null
                            } catch (error: kotlinx.coroutines.CancellationException) {
                                throw error
                            } catch (error: Exception) {
                                failure = (error as? com.tienmai.matmonkey.network.CloudError)?.message ?: "Couldn't save the focus plan. Try again."
                            } finally {
                                saving = false
                            }
                        }
                    }
                }, Modifier.fillMaxWidth(), enabled = !saving && FocusTree.valid(FocusTree.optional(editing.items)))
            }
        }
    }
}

@Composable private fun SessionFocusChecklist(items: List<TrainingFocus>, canToggle: Boolean, toggle: (String, Boolean) -> Unit) {
    MMCard {
        items.forEach { root ->
            Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Checkbox(root.isCompleted, { checked -> toggle(root.id, checked) }, enabled = canToggle, modifier = Modifier.size(24.dp), colors = CheckboxDefaults.colors(checkedColor = MMColor.accent))
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(root.title, style = MaterialTheme.typography.titleSmall.copy(textDecoration = if (root.isCompleted) TextDecoration.LineThrough else TextDecoration.None))
                    FocusTree.rows(root.children).forEach { (detail, depth) -> Text(detail.title, Modifier.padding(start = (depth * 12).dp), style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary) }
                }
            }
        }
    }
}

@Composable private fun SessionAttendeeRow(model: MatMonkeyViewModel, snapshot: SocialSnapshot, session: JsonObject, person: JsonObject, owner: String, organizer: Boolean) {
    val personID = person.text("user_id")
    val rsvp = person.text("rsvp")
    val note = snapshot.decline_notes.firstOrNull { it.text("session_id") == session.id && it.text("user_id") == personID }?.text("note")
    val name = person.text("name").ifBlank { snapshot.name(personID) }
    Column(Modifier.fillMaxWidth().padding(vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            MMAvatar(name, Modifier.size(40.dp))
            Column(Modifier.weight(1f)) {
                Text(if (personID == owner) "You" else name, style = MaterialTheme.typography.titleSmall)
                Text(if (personID == session.text("organizer")) "Organizer" else snapshot.person(personID)?.text("gym").orEmpty(), style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
            }
            SessionStatusPill(rsvp)
            if (organizer && personID != owner) IconButton({ model.run { model.command("manage_participant", jsonObject("session_id" to session.id, "user_id" to personID, "remove" to true)) } }, Modifier.size(32.dp)) {
                MMIcon("x", "Remove $name", Modifier.size(16.dp), MMColor.textTertiary)
            }
        }
        if (organizer && rsvp == "declined" && !note.isNullOrBlank()) Row(Modifier.padding(start = 52.dp).background(MMColor.surfaceSunken, RoundedCornerShape(MMRadius.radiusMd)).padding(12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.Top) {
            MMIcon("message-circle", null, Modifier.size(16.dp), MMColor.textTertiary)
            Text("“$note”", Modifier.weight(1f), style = MaterialTheme.typography.bodySmall, color = MMColor.ink700)
        }
    }
}

@Composable private fun SessionStatusPill(status: String) {
    val (label, colors) = when (status) {
        "going" -> "Going" to (MMColor.mint100 to MMColor.mint700)
        "completed" -> "Completed" to (MMColor.mint100 to MMColor.mint700)
        "declined" -> "Declined" to (MMColor.paper2 to MMColor.textSecondary)
        else -> "Invited" to (MMColor.sun100 to MMColor.ink700)
    }
    Surface(shape = RoundedCornerShape(MMRadius.radiusPill), color = colors.first) {
        Text(label, Modifier.padding(horizontal = 10.dp, vertical = 6.dp), style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.SemiBold), color = colors.second)
    }
}

@Composable private fun SessionDetailActions(
    session: JsonObject,
    snapshot: SocialSnapshot,
    owner: String,
    completed: Boolean,
    past: Boolean,
    rsvp: String?,
    preparingShare: Boolean,
    busy: Boolean,
    onComplete: () -> Unit,
    onAddPeople: () -> Unit,
    onCopyLink: () -> Unit,
    onAccept: () -> Unit,
    onDecline: () -> Unit,
    onCorrectAttendance: () -> Unit,
) {
    val organizer = session.text("organizer") == owner
    Column(Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = MMSpacing.gutterScreen, vertical = 12.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        if (completed) {
            SessionStatusPill("completed")
            if (organizer && session.id !in snapshot.shared_session_ids.orEmpty()) MMButton("Share a memory", onComplete, Modifier.fillMaxWidth())
            else if (!organizer) MMButton("I didn't attend", onCorrectAttendance, Modifier.fillMaxWidth(), primary = false)
        } else if (organizer) {
            MMButton(if (past) "Complete session" else "Take a photo", onComplete, Modifier.fillMaxWidth(), enabled = past, primary = false)
            if (!past) Text("Available after your session", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                MMButton("Add people", onAddPeople, Modifier.weight(1f), primary = false)
                MMButton(if (preparingShare) "Preparing…" else "Copy link", onCopyLink, Modifier.weight(1f), enabled = !preparingShare, primary = false)
            }
        } else if (rsvp == "going") {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                SessionStatusPill("going"); TextButton(onDecline, enabled = !busy) { Text("Can't make it") }
            }
        } else if (rsvp == "invited" || rsvp == "declined") {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (rsvp == "invited") MMButton("Decline", onDecline, Modifier.weight(1f), enabled = !busy, primary = false) else Box(Modifier.weight(1f), contentAlignment = Alignment.Center) { SessionStatusPill("declined") }
                MMButton("Accept", onAccept, Modifier.weight(1f), enabled = !busy)
            }
        } else if (session.text("join_mode") == "link" && !past) MMButton("Join session", onAccept, Modifier.fillMaxWidth(), enabled = !busy)
    }
}
@Serializable data class CompletionDraft(val job: String = UUID.randomUUID().toString(), val caption: String = "", val attendees: Set<String> = emptySet(), val photo: String? = null, val media: List<String> = emptyList())
@OptIn(ExperimentalLayoutApi::class)
@Composable fun CompleteScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, id: String, nav: NavHostController) {
    var raw by rememberSaveable(id) { mutableStateOf(wireJson.encodeToString(CompletionDraft.serializer(), CompletionDraft(attendees = snapshot.participants.filter { it.text("session_id") == id && it.text("rsvp") == "going" }.map { it.text("user_id") }.toSet() + owner))) }
    val draft = remember(raw) { wireJson.decodeFromString<CompletionDraft>(raw) }
    fun update(value: CompletionDraft) { raw = wireJson.encodeToString(CompletionDraft.serializer(), value) }
    var loaded by remember { mutableStateOf(false) }
    val busy by model.busy.collectAsStateWithLifecycle()
    LaunchedEffect(id) { model.repository.draft("complete:$id")?.let { if (runCatching { wireJson.decodeFromString<CompletionDraft>(it) }.isSuccess) raw = it }; loaded = true }
    LaunchedEffect(raw, loaded) { if (loaded) { delay(350); model.repository.saveDraft("complete:$id", raw) } }
    val session = snapshot.session(id)
    val completed = session?.text("status") == "completed" || snapshot.participants.any {
        it.text("session_id") == id && it.text("user_id") == owner && it.flag("attended")
    }
    val media = draft.media.ifEmpty { listOfNotNull(draft.photo) }
    val savedMedia = session?.let { snapshot.gallery(it).isNotEmpty() } == true
    val canPublish = ShareRule.canPublish(media.isNotEmpty() || savedMedia, draft.caption)
    val attendees = snapshot.participants.filter { it.text("session_id") == id && it.text("rsvp") == "going" }.map { it.text("user_id") }.distinct().let { if (owner in it) it else listOf(owner) + it }
    val hint = when {
        !canPublish -> Triple("info", "Add a photo, video or a few words to share", MMColor.textSecondary)
        (media.isNotEmpty() || savedMedia) && ShareRule.hasWords(draft.caption) -> Triple("circle-check", "Media and words. Ready to share.", MMColor.mint700)
        media.isNotEmpty() || savedMedia -> Triple("circle-check", "Media is in. Words are a bonus.", MMColor.mint700)
        else -> Triple("circle-check", "Words are in. A photo's a bonus.", MMColor.mint700)
    }
    ScreenContent(
        if (completed) "Share a memory" else "Share the session",
        { nav.popBackStack() },
        footer = {
            Surface(color = MMColor.bgApp) {
                Column(Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = MMSpacing.gutterScreen, vertical = 10.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    if (!canPublish && completed) {
                        SetupButton("Skip sharing", { nav.popBackStack() }, Modifier.fillMaxWidth(), height = 56.dp, enabled = !busy && loaded)
                    } else if (!canPublish && !completed && draft.attendees.containsAll(attendees)) {
                        SetupButton("Save session without sharing", {
                            model.run(onSuccess = { nav.popBackStack() }) {
                                check(model.completeTrainingSession(id)) { "Couldn’t mark training done. Try again." }
                            }
                        }, Modifier.fillMaxWidth(), height = 56.dp, enabled = !busy && loaded)
                    } else {
                        if (!completed) Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                            MMIcon(hint.first, null, Modifier.size(16.dp), hint.third)
                            Text(hint.second, style = MaterialTheme.typography.bodySmall, color = hint.third)
                        }
                        SetupButton(if (completed) "Share a memory" else "Complete & Share", {
                            model.run {
                                model.enqueuePublish(id, draft.caption, draft.attendees + owner, SessionMedia.store(media), draft.job)
                                model.message.value = "Sharing with the crew…"
                                nav.popBackStack()
                            }
                        }, Modifier.fillMaxWidth(), height = 56.dp, enabled = !busy && loaded && canPublish, iconLeft = "share-2")
                    }
                }
            }
        },
        navigationIcon = "x",
        navigationText = if (completed && canPublish) "Skip" else null,
        navigationLabel = if (completed && canPublish) "Skip sharing" else "Close",
        navigationEnabled = !busy,
        centerTitle = true,
    ) {
        if (session == null) {
            MMEmpty("Training unavailable", "Refresh your training and try again.", action = "Refresh", onAction = model::refresh)
            return@ScreenContent
        }
        CompleteSessionSummary(snapshot, owner, session)
        val focus = SessionNoteCodec.decode(session.text("note")).focus
        if (focus.isNotEmpty()) {
            Text("What we worked on", style = MaterialTheme.typography.titleMedium)
            SessionFocusChecklist(focus, true) { itemID, checked ->
                model.saveFocus(id, FocusTree.update(focus, itemID) { it.copy(isCompleted = checked) })
            }
        }
        Column(Modifier.padding(top = 6.dp)) {
            MediaPicker(model, owner, media, { update(draft.copy(media = it, photo = null)) },
                singlePhoto = snapshot.session_media_available != true,
                pickerContent = { takePhoto, upload ->
                    MemoryMediaPanel(model, owner, media, snapshot.gallery(session), if (snapshot.session_media_available == true) SessionMedia.maxItems else 1, !busy && loaded, takePhoto, upload) {
                        update(draft.copy(media = it, photo = null))
                    }
                })
        }
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("Public caption", style = MaterialTheme.typography.titleSmall.copy(fontSize = 14.sp))
            MMFormInput(draft.caption, { update(draft.copy(caption = it.take(4000))) },
                if (media.isEmpty() && !savedMedia) "Share a moment with your crew" else "Add a few public words",
                enabled = !busy && loaded, singleLine = false, rows = 2, accessibilityLabel = "Public caption", compact = true)
        }
        PostAudience(model, snapshot, session, owner)
        MentionSuggestions(draft.caption, snapshot) { username -> update(draft.copy(caption = MentionParser.insert(draft.caption, username))) }
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text("Who trained", Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
            Text("${draft.attendees.size} ${if (draft.attendees.size == 1) "person" else "people"}", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            attendees.forEach { personID ->
                val included = personID in draft.attendees || personID == owner
                Surface(
                    onClick = { if (personID != owner) update(draft.copy(attendees = if (included) draft.attendees - personID else draft.attendees + personID)) },
                    enabled = personID != owner,
                    shape = RoundedCornerShape(MMRadius.radiusPill),
                    color = if (included) MMColor.white else MMColor.bgApp,
                    border = if (included) null else androidx.compose.foundation.BorderStroke(1.5.dp, MMColor.ink200),
                    shadowElevation = if (included) 2.dp else 0.dp,
                ) {
                    Row(Modifier.padding(start = 4.dp, end = 8.dp, top = 4.dp, bottom = 4.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        MMAvatar(snapshot.name(personID), Modifier.size(34.dp))
                        Text(if (personID == owner) "You" else snapshot.name(personID).substringBefore(' '), style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.SemiBold), textDecoration = if (included) TextDecoration.None else TextDecoration.LineThrough)
                        if (personID != owner) MMIcon(if (included) "x" else "plus", if (included) "Remove ${snapshot.name(personID)}" else "Add back ${snapshot.name(personID)}", Modifier.size(14.dp), MMColor.textTertiary)
                    }
                }
            }
        }
        Spacer(Modifier.height(16.dp))
    }
}

@Composable private fun CompleteSessionSummary(snapshot: SocialSnapshot, owner: String, session: JsonObject) {
    val content = SessionNoteCodec.decode(session.text("note"))
    MMCard(Modifier.padding(top = 4.dp)) {
        Text("How was ${session.text("title")}?", style = MaterialTheme.typography.titleLarge)
        CompleteSummaryRow("map-pin", session.text("venue"))
        CompleteSummaryRow("user", if (session.text("organizer") == owner) "Hosted by you" else "Hosted by ${snapshot.name(session.text("organizer"))}")
        CompleteSummaryRow(if (session.text("join_mode") == "link") "globe" else "lock", if (session.text("join_mode") == "link") "Session access: anyone with the link (Mat Monkey account required)" else "Session access: friends only")
        if (content.note.isNotBlank()) Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text("Session note", style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.SemiBold), color = MMColor.textTertiary)
            Text(content.note, style = MaterialTheme.typography.bodyMedium, color = MMColor.textSecondary)
        }
    }
}

@Composable private fun CompleteSummaryRow(icon: String, text: String) {
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.Top) {
        MMIcon(icon, null, Modifier.padding(top = 2.dp).size(16.dp), MMColor.textTertiary)
        Text(text, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, color = MMColor.textSecondary)
    }
}

@Composable private fun MentionSuggestions(caption: String, snapshot: SocialSnapshot, select: (String) -> Unit) {
    val query = MentionParser.query(caption) ?: return
    snapshot.profiles.filter { it.text("username").isNotBlank() && it.text("username").startsWith(query, ignoreCase = true) }.take(5).forEach { person ->
        TextButton({ select(person.text("username")) }) { Text("@${person.text("username")} · ${person.text("name")}") }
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
@Composable fun LocalPhoto(path: String, modifier: Modifier = Modifier) {
    val bitmap by produceState<android.graphics.Bitmap?>(null, path) {
        value = withContext(kotlinx.coroutines.Dispatchers.IO) { android.graphics.BitmapFactory.decodeFile(path) }
    }
    bitmap?.let { androidx.compose.foundation.Image(it.asImageBitmap(), "Selected training photo", modifier.fillMaxWidth().heightIn(max = 280.dp), contentScale = androidx.compose.ui.layout.ContentScale.Crop) }
}

@Composable fun InvitationCard(model: MatMonkeyViewModel, invite: JsonObject, preview: JsonObject? = null, onDetails: () -> Unit = {}) {
    MMCard {
        Text("${invite.text("organizer_name").ifBlank { "A training partner" }} invited you to train", style = MaterialTheme.typography.titleMedium)
        preview?.let { Text(it.text("title"), style = MaterialTheme.typography.titleMedium); Text(it.text("venue"), color = MMColor.textSecondary) }
        MMButton("View details", onDetails, primary = false)
    }
}
