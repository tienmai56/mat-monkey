package com.tienmai.matmonkey

import androidx.activity.compose.BackHandler
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.Alignment
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.tienmai.matmonkey.data.SessionRepository
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.*
import java.io.File

@OptIn(ExperimentalMaterial3Api::class)
@Composable fun GoalsScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, nav: NavHostController) {
    val goals by model.goals.collectAsStateWithLifecycle()
    val sessionGoals by model.sessionGoals.collectAsStateWithLifecycle()
    var shared by rememberSaveable { mutableStateOf(false) }
    var adding by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(owner) { model.loadGoals() }
    ScreenContent(
        title = "Goals",
        action = { MainHeaderActions(snapshot, nav) },
        horizontalPadding = 0.dp,
    ) {
        val sharedCount = snapshot.goal_shares.orEmpty().count { it.text("recipient") == owner && it.text("status") == "pending" }
        MMTabs(
            labels = listOf("Mine", "Shared"),
            selectedIndex = if (shared) 1 else 0,
            onSelect = { shared = it == 1 },
            modifier = Modifier.padding(horizontal = MMSpacing.gutterScreen),
            counts = listOf(null, sharedCount),
        )
        if (!shared) {
            if (goals.isEmpty()) {
                MMIllustratedEmptyState(
                    artwork = MMEmptyArtwork.Goals,
                    title = "What are you\nchasing?",
                    message = "Name it. Bring it to the mat.",
                    actionTitle = "Add a goal",
                    actionIcon = "plus",
                    onAction = { adding = true },
                )
            } else Column(
                Modifier.padding(horizontal = MMSpacing.gutterScreen),
                verticalArrangement = Arrangement.spacedBy(MMSpacing.space5),
            ) {
                Row(Modifier.fillMaxWidth(), verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
                    Text("Working on", Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                    TextButton({ adding = true }) {
                        MMIcon("plus", null, Modifier.size(18.dp), tint = MMColor.accent)
                        Spacer(Modifier.width(MMSpacing.space3))
                        Text("Add a goal", color = MMColor.textAccent)
                    }
                }
                goals.forEach { goal ->
                    val next = snapshot.nextSessionForGoal(owner, goal.id, sessionGoals)
                    MMCard(Modifier.clickable { nav.navigate(GoalDetail(goal.id)) }) {
                        Text(goal.title, style = MaterialTheme.typography.titleLarge)
                        goal.parts.flatMap { it.noteItems }.firstOrNull { it.text.isNotBlank() }?.let {
                            Text(it.text, maxLines = 2, color = MMColor.textSecondary, style = MaterialTheme.typography.bodyMedium)
                        }
                        val links = goal.parts.sumOf { part -> part.noteItems.sumOf { it.links.size } }
                        val photos = goal.parts.sumOf { part -> part.noteItems.sumOf { it.photos.size + it.videos.size } }
                        Text(listOfNotNull(
                            "${goal.parts.size} ${if (goal.parts.size == 1) "part" else "parts"}",
                            links.takeIf { it > 0 }?.let { "$it ${if (it == 1) "link" else "links"}" },
                            photos.takeIf { it > 0 }?.let { "$it ${if (it == 1) "photo/video" else "photos/videos"}" },
                        ).joinToString(" · "), color = MMColor.textTertiary, style = MaterialTheme.typography.bodySmall)
                        next?.let { session ->
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(MMSpacing.space3)) {
                                MMIcon("calendar", null, Modifier.size(16.dp), MMColor.textTertiary)
                                Text("On ${displayDate(session.text("starts_at"))}", style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
                                val people = snapshot.participants.filter { it.text("session_id") == session.id && it.text("rsvp") == "going" }.map { it.text("user_id") }.filter { it != owner }
                                people.take(3).forEach { MMAvatar(snapshot.name(it), Modifier.size(24.dp)) }
                            }
                        }
                    }
                }
                Text("Your own notes are saved on this device. Only goals you choose to share leave it.", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
            }
        } else {
            val available = snapshot.shared_goals.orEmpty().filter { goal -> goal.text("owner") != owner && snapshot.goal_shares.orEmpty().any { it.text("goal_id") == goal.id && it.text("recipient") == owner && it.text("status") in setOf("pending", "accepted") } }
            if (available.isEmpty()) MMEmpty("Nothing shared yet", "Goals your training partners share with you land here.", "notebook-pen")
            else Column(Modifier.padding(horizontal = MMSpacing.gutterScreen), verticalArrangement = Arrangement.spacedBy(MMSpacing.space5)) {
                available.forEach { goal -> MMCard {
                    Text(goal.text("title"), style = MaterialTheme.typography.titleLarge)
                    Text("Shared by ${snapshot.name(goal.text("owner"))}")
                    MMButton("Open shared goal", { nav.navigate(SharedGoal(goal.id)) }, primary = false)
                } }
            }
        }
    }
    if (adding) ModalBottomSheet(
        onDismissRequest = { adding = false },
        containerColor = MMColor.surfaceCard,
        shape = RoundedCornerShape(topStart = MMRadius.radiusXl, topEnd = MMRadius.radiusXl),
    ) {
        Box(Modifier.fillMaxWidth().fillMaxHeight(0.92f)) {
            GoalEditorRouteScreen(model, snapshot, owner, null, back = { adding = false })
        }
    }
}

@Composable
fun GoalEditorRouteScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, id: String?, onPlan: (() -> Unit)? = null, back: () -> Unit) {
    val goals by model.goals.collectAsStateWithLifecycle()
    val original = id?.let { goalID -> goals.firstOrNull { it.id == goalID } }
    if (id != null && original == null) {
        ScreenContent("Edit goal", back) { Text("This goal is unavailable. Go back and try again.") }
        return
    }
    var raw by rememberSaveable(id) {
        mutableStateOf(wireJson.encodeToString(LocalGoal.serializer(), original ?: LocalGoal()))
    }
    val goal = remember(raw) { wireJson.decodeFromString<LocalGoal>(raw) }
    GoalEditor(
        model = model,
        owner = owner,
        snapshot = snapshot,
        goal = goal,
        originalGoal = original,
        isNew = id == null,
        update = { raw = wireJson.encodeToString(LocalGoal.serializer(), it) },
        save = { saved, imported ->
            model.saveGoals(upsertGoal(model.goals.value, saved))
            if (saved.sharedID != null) model.publishGoal(saved)
            model.discardGoalDraftMedia(owner, imported)
        },
        onPlan = onPlan,
        back = back,
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable private fun GoalEditor(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, goal: LocalGoal, originalGoal: LocalGoal?, isNew: Boolean, update: (LocalGoal) -> Unit, save: suspend (LocalGoal, Set<String>) -> Unit, onPlan: (() -> Unit)?, back: () -> Unit) {
    val uriHandler = LocalUriHandler.current
    var removePart by remember { mutableStateOf<String?>(null) }
    var removeNote by remember { mutableStateOf<Pair<String, String>?>(null) }
    var focusNote by remember { mutableStateOf<String?>(null) }
    var delete by remember { mutableStateOf(false) }
    var options by remember { mutableStateOf(false) }
    var sharing by remember { mutableStateOf(false) }
    var discard by remember { mutableStateOf(false) }
    var committed by remember { mutableStateOf(false) }
    var importedMedia by remember(goal.id) { mutableStateOf(emptySet<String>()) }
    var editingParts by remember(goal.id) { mutableStateOf(goal.parts.filter { it.title.isBlank() }.mapTo(mutableSetOf()) { it.id }.toSet()) }
    var collapsedParts by remember(goal.id) { mutableStateOf(emptySet<String>()) }
    fun changePart(part: GoalPart) = update(goal.copy(parts = goal.parts.map { if (it.id == part.id) part else it }))
    val dirty = originalGoal != null && goal != originalGoal
    val canSave = (isNew || dirty) && goal.title.isNotBlank() && goal.title.length <= 160 && goal.parts.all {
        it.title.length <= 160 && it.noteItems.all { note -> note.text.length <= 4000 && note.links.all { link -> normalizeGoalLink(link) != null } }
    }
    val latestImported by rememberUpdatedState(importedMedia)
    val latestCommitted by rememberUpdatedState(committed)
    DisposableEffect(owner, goal.id) {
        onDispose { if (!latestCommitted) model.discardGoalDraftMedia(owner, latestImported) }
    }
    val sessionGoals by model.sessionGoals.collectAsStateWithLifecycle()
    val nextSession = if (isNew) null else snapshot.nextSessionForGoal(owner, goal.id, sessionGoals)
    val close = { if (!isNew && dirty) discard = true else back() }
    BackHandler(enabled = !isNew && dirty) { discard = true }
    ScreenContent(
        title = if (isNew) "Add a goal" else "Goal",
        back = close,
        action = if (isNew) null else ({
            Box {
                IconButton({ options = true }) { MMIcon("ellipsis", "Goal options") }
                DropdownMenu(options, { options = false }) {
                    if (onPlan != null) DropdownMenuItem({ Text("Plan a training for this") }, { options = false; onPlan() }, leadingIcon = { MMIcon("calendar-plus", null) })
                    DropdownMenuItem({ Text("Share goal") }, {
                        options = false
                        if (dirty) model.message.value = "Save your changes first, then share" else sharing = true
                    }, leadingIcon = { MMIcon("share-2", null) })
                    DropdownMenuItem({ Text("Delete goal", color = MMColor.danger500) }, { options = false; delete = true }, leadingIcon = { MMIcon("trash-2", null, tint = MMColor.danger500) })
                }
            }
        }),
        footer = {
            Surface(color = MMColor.bgApp) {
                Box(Modifier.fillMaxWidth().padding(MMSpacing.space6)) {
                    MMButton(if (isNew) "Add goal" else "Save goal", {
                        val normalized = goal.normalizedForSave()
                        if (normalized == null) model.error.value = "Name this goal before saving it."
                        else model.run {
                            save(normalized, importedMedia)
                            committed = true
                            model.message.value = if (isNew) "Goal added." else "Goal updated."
                            back()
                        }
                    }, Modifier.fillMaxWidth(), enabled = canSave)
                }
            }
        },
        horizontalPadding = MMSpacing.space7,
    ) {
        if (isNew) {
            Text("Goal", style = MaterialTheme.typography.titleMedium)
            OutlinedTextField(
                value = goal.title,
                onValueChange = { update(goal.copy(title = it.take(160))) },
                modifier = Modifier.fillMaxWidth(),
                placeholder = { Text("Single leg from standing", color = MMColor.textTertiary) },
                singleLine = true,
                shape = RoundedCornerShape(MMRadius.radiusMd),
                colors = OutlinedTextFieldDefaults.colors(
                    focusedBorderColor = MMColor.borderFocus,
                    unfocusedBorderColor = MMColor.controlBorder,
                    cursorColor = MMColor.accent,
                    focusedContainerColor = MMColor.surfaceInput,
                    unfocusedContainerColor = MMColor.surfaceInput,
                ),
            )
        } else GoalInlineField(
            value = goal.title,
            onValueChange = { update(goal.copy(title = it.take(160))) },
            placeholder = "Name your goal",
            modifier = Modifier.fillMaxWidth(),
            large = true,
        )
        nextSession?.let { session ->
            Text("Next: ${displayDate(session.text("starts_at"))}", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
        }
        if (goal.parts.isEmpty()) Text("Break it down", style = MaterialTheme.typography.titleMedium)
        Column(Modifier.animateContentSize(), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            goal.parts.forEach { part -> key(part.id) {
                val editing = part.id in editingParts
                val collapsed = part.id in collapsedParts
                var menu by remember(part.id) { mutableStateOf(false) }
                MMCard(modifier = Modifier.animateContentSize()) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        if (editing && !collapsed) GoalInlineField(part.title, { changePart(part.copy(title = it.take(160))) }, "Objective", Modifier.weight(1f), strong = true)
                        else Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(MMSpacing.space2)) {
                            Text(part.title.ifBlank { "Unnamed part" }, style = MaterialTheme.typography.titleSmall, color = MMColor.textPrimary)
                            if (collapsed) Text(
                                "${part.noteItems.count { it.text.isNotBlank() || it.links.isNotEmpty() || it.photos.isNotEmpty() || it.videos.isNotEmpty() }} notes · ${part.noteItems.sumOf { it.links.size }} links · ${part.noteItems.sumOf { it.photos.size }} photos",
                                style = MaterialTheme.typography.bodySmall,
                                color = MMColor.textTertiary,
                            )
                        }
                        IconButton({ collapsedParts = if (collapsed) collapsedParts - part.id else collapsedParts + part.id }) {
                            MMIcon("chevron-down", if (collapsed) "Open ${part.title.ifBlank { "part" }}" else "Close ${part.title.ifBlank { "part" }}", Modifier.size(20.dp), MMColor.textTertiary)
                        }
                        Box {
                            IconButton({ menu = true }) { MMIcon("ellipsis", "Options for ${part.title.ifBlank { "part" }}", Modifier.size(18.dp), MMColor.textTertiary) }
                            DropdownMenu(menu, { menu = false }) {
                                DropdownMenuItem({ Text("Edit note") }, {
                                    menu = false
                                    editingParts = editingParts + part.id
                                    collapsedParts = collapsedParts - part.id
                                })
                                DropdownMenuItem({ Text("Delete note", color = MMColor.danger500) }, {
                                    menu = false
                                    removePart = part.id
                                })
                            }
                        }
                    }
                    if (!collapsed) Column(Modifier.animateContentSize(), verticalArrangement = Arrangement.spacedBy(MMSpacing.space4)) {
                        part.noteItems.forEachIndexed { index, note -> key(note.id) {
                            val requester = remember { FocusRequester() }
                            var mediaError by remember(note.id) { mutableStateOf<String?>(null) }
                            var addingLink by remember(note.id) { mutableStateOf(false) }
                            var linkDraft by remember(note.id) { mutableStateOf("") }
                            var linkError by remember(note.id) { mutableStateOf<String?>(null) }
                            LaunchedEffect(focusNote == note.id) { if (focusNote == note.id) { delay(220); requester.requestFocus(); focusNote = null } }
                            fun change(value: GoalNote) = changePart(part.copy(noteItems = part.noteItems.map { if (it.id == value.id) value else it }))
                            val hasSavedContent = note.text.isNotBlank() || note.links.any(String::isNotBlank) || note.photos.isNotEmpty() || note.videos.isNotEmpty()
                            if (editing || hasSavedContent) {
                                Row(horizontalArrangement = Arrangement.spacedBy(MMSpacing.space4), verticalAlignment = Alignment.Top) {
                                    Box(Modifier.padding(top = 12.dp).size(20.dp).background(MMColor.ink900, CircleShape), contentAlignment = Alignment.Center) {
                                        Text("${index + 1}", style = MaterialTheme.typography.labelMedium, color = MMColor.white)
                                    }
                                    if (editing) GoalInlineField(note.text, { change(note.copy(text = it.take(4000))) }, "What detail do you want to remember?", Modifier.weight(1f).focusRequester(requester))
                                    else Text(note.text, Modifier.weight(1f).padding(top = 10.dp), style = MaterialTheme.typography.bodyMedium)
                                    if (editing) IconButton(
                                        {
                                            if (hasSavedContent) removeNote = part.id to note.id
                                            else changePart(part.copy(noteItems = part.noteItems.filterNot { it.id == note.id }))
                                        },
                                        modifier = Modifier.size(MMSpacing.tapTarget),
                                    ) { MMIcon("trash-2", "Delete entry ${index + 1}", Modifier.size(18.dp), MMColor.textTertiary) }
                                }
                                if (editing) {
                                    note.links.forEachIndexed { linkIndex, link ->
                                        Row(Modifier.padding(start = 28.dp), verticalAlignment = Alignment.CenterVertically) {
                                            MMIcon("link", null, Modifier.size(14.dp), MMColor.textTertiary)
                                            Spacer(Modifier.width(MMSpacing.space3))
                                            Text(link, Modifier.weight(1f), style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary, maxLines = 1)
                                            IconButton({ change(note.copy(links = note.links.filterIndexed { i, _ -> i != linkIndex })) }) { MMIcon("x", "Remove reference link") }
                                        }
                                    }
                                    Row(Modifier.padding(start = 28.dp), verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(MMSpacing.space6)) {
                                        TextButton(
                                            { addingLink = !addingLink; linkDraft = ""; linkError = null },
                                            modifier = Modifier.heightIn(min = MMSpacing.tapTarget),
                                            colors = ButtonDefaults.textButtonColors(contentColor = MMColor.textTertiary),
                                        ) {
                                            MMIcon("link", null, Modifier.size(16.dp), MMColor.textTertiary)
                                            Spacer(Modifier.width(MMSpacing.space3))
                                            Text("Link", style = MaterialTheme.typography.bodySmall)
                                        }
                                        Box(Modifier.weight(1f)) {
                                            MediaPicker(
                                                model,
                                                owner,
                                                note.photos + note.videos,
                                                { paths -> change(note.copy(photos = paths.filterNot(SessionMedia::isVideo), videos = paths.filter(SessionMedia::isVideo))) },
                                                maxItems = 20,
                                                prepareGoalVideo = true,
                                                onMediaError = { mediaError = it },
                                                compactAction = true,
                                                onImported = { importedMedia = importedMedia + it },
                                            )
                                        }
                                    }
                                    if (addingLink) Column(Modifier.padding(start = 28.dp), verticalArrangement = Arrangement.spacedBy(MMSpacing.space2)) {
                                        Row(verticalAlignment = Alignment.CenterVertically) {
                                            GoalInlineField(linkDraft, { linkDraft = it; linkError = null }, "Paste a link", Modifier.weight(1f))
                                            TextButton({
                                                val normalized = normalizeGoalLink(linkDraft)
                                                if (normalized == null) linkError = "That doesn't look like a link"
                                                else {
                                                    if (normalized !in note.links) change(note.copy(links = note.links + normalized))
                                                    addingLink = false; linkDraft = ""; linkError = null
                                                }
                                            }) { Text("Add", style = MaterialTheme.typography.labelLarge, color = MMColor.textAccent) }
                                            IconButton({ addingLink = false; linkDraft = ""; linkError = null }) { MMIcon("x", "Cancel adding link") }
                                        }
                                        HorizontalDivider(color = if (linkError == null) MMColor.controlBorder else MMColor.danger500)
                                        linkError?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MMColor.danger500) }
                                    }
                                    mediaError?.let { Text(it, color = MMColor.danger500, style = MaterialTheme.typography.bodySmall) }
                                } else {
                                    note.links.filter(String::isNotBlank).forEach { link -> TextButton({ runCatching { uriHandler.openUri(link) } }) { Text(link) } }
                                    note.photos.forEach { LocalPhoto(it) }
                                    note.videos.forEach { LocalVideoAttachment(it) }
                                }
                            }
                        } }
                    }
                    if (editing && !collapsed) {
                        Row(Modifier.padding(start = 28.dp), horizontalArrangement = Arrangement.spacedBy(MMSpacing.space5)) {
                            TextButton({ val note = GoalNote(); changePart(part.copy(noteItems = part.noteItems + note)); focusNote = note.id }) {
                                MMIcon("plus", null, Modifier.size(16.dp), MMColor.accent)
                                Spacer(Modifier.width(MMSpacing.space2))
                                Text("Add a note", style = MaterialTheme.typography.labelLarge, color = MMColor.textAccent)
                            }
                            TextButton({ editingParts = editingParts - part.id }) {
                                MMIcon("check", null, Modifier.size(16.dp), MMColor.accent)
                                Spacer(Modifier.width(MMSpacing.space2))
                                Text("Done", style = MaterialTheme.typography.labelLarge, color = MMColor.textAccent)
                            }
                        }
                    }
                }
            } }
        }
        Surface(
            onClick = {
                val part = GoalPart(noteItems = listOf(GoalNote()))
                update(goal.copy(parts = goal.parts + part))
                editingParts = editingParts + part.id
            },
            modifier = Modifier.fillMaxWidth().height(48.dp),
            shape = CircleShape,
            color = MMColor.paper2,
        ) {
            Row(Modifier.fillMaxSize(), horizontalArrangement = Arrangement.Center, verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
                MMIcon("plus", null, Modifier.size(18.dp))
                Spacer(Modifier.width(8.dp))
                Text(if (goal.parts.isEmpty()) "Add a part" else "Add another part", style = MaterialTheme.typography.titleSmall)
            }
        }
    }
    if (removePart != null) ModalBottomSheet(onDismissRequest = { removePart = null }, containerColor = MMColor.bgApp) {
        Column(Modifier.padding(24.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            val partName = goal.parts.firstOrNull { it.id == removePart }?.title?.ifBlank { "Unnamed part" } ?: "part"
            Text("Delete $partName?", style = MaterialTheme.typography.headlineMedium)
            Text("Its numbered entries and references go with it.")
            MMButton("Delete part", { update(goal.copy(parts = goal.parts.filterNot { it.id == removePart })); removePart = null }, Modifier.fillMaxWidth())
            MMButton("Keep it", { removePart = null }, Modifier.fillMaxWidth(), primary = false)
        }
    }
    if (removeNote != null) ModalBottomSheet(onDismissRequest = { removeNote = null }, containerColor = MMColor.surfaceCard, shape = RoundedCornerShape(topStart = MMRadius.radiusXl, topEnd = MMRadius.radiusXl)) {
        val target = removeNote
        val part = goal.parts.firstOrNull { it.id == target?.first }
        val number = part?.noteItems?.indexOfFirst { it.id == target?.second }?.plus(1)?.coerceAtLeast(1) ?: 1
        Column(Modifier.padding(MMSpacing.space8), verticalArrangement = Arrangement.spacedBy(MMSpacing.space6)) {
            Text("Delete entry $number?", style = MaterialTheme.typography.headlineMedium)
            Text("Its note and references go with it.", color = MMColor.textSecondary)
            MMButton("Delete entry", {
                if (target != null && part != null) changePart(part.copy(noteItems = part.noteItems.filterNot { it.id == target.second }))
                removeNote = null
            }, Modifier.fillMaxWidth())
            MMButton("Keep entry", { removeNote = null }, Modifier.fillMaxWidth(), primary = false)
        }
    }
    if (delete) ModalBottomSheet(onDismissRequest = { delete = false }, containerColor = MMColor.bgApp) {
        Column(Modifier.padding(24.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Text("Delete this goal?", style = MaterialTheme.typography.headlineMedium)
            Text("Your notes and references will be removed. Any shared copy will stop being available to partners.")
            MMButton("Delete goal", { model.run {
                goal.sharedID?.let { model.command("unshare_goal", jsonObject("goal_id" to it)) }
                model.saveGoals(model.goals.value.filterNot { it.id == goal.id }); delete = false; back()
            } }, Modifier.fillMaxWidth())
            MMButton("Keep goal", { delete = false }, Modifier.fillMaxWidth(), primary = false)
        }
    }
    if (discard) ModalBottomSheet(onDismissRequest = { discard = false }, containerColor = MMColor.surfaceCard, shape = RoundedCornerShape(topStart = MMRadius.radiusXl, topEnd = MMRadius.radiusXl)) {
        Column(Modifier.padding(MMSpacing.space8), verticalArrangement = Arrangement.spacedBy(MMSpacing.space6)) {
            Text("Discard your changes?", style = MaterialTheme.typography.headlineMedium)
            Text("Your saved goal will stay as it was.", color = MMColor.textSecondary)
            MMButton("Discard changes", back, Modifier.fillMaxWidth())
            MMButton("Keep editing", { discard = false }, Modifier.fillMaxWidth(), primary = false)
        }
    }
    if (sharing) GoalSharingSheet(model, snapshot, owner, goal) { sharing = false }
}

@Composable
private fun GoalInlineField(
    value: String,
    onValueChange: (String) -> Unit,
    placeholder: String,
    modifier: Modifier = Modifier,
    strong: Boolean = false,
    large: Boolean = false,
) {
    BasicTextField(
        value = value,
        onValueChange = onValueChange,
        modifier = modifier.heightIn(min = 44.dp),
        textStyle = when {
            large -> MaterialTheme.typography.headlineLarge.copy(color = MMColor.ink900)
            strong -> MaterialTheme.typography.titleSmall.copy(color = MMColor.ink900)
            else -> MaterialTheme.typography.bodyLarge.copy(color = MMColor.ink900)
        },
        cursorBrush = SolidColor(MMColor.accent),
        decorationBox = { field ->
            Box(Modifier.fillMaxWidth(), contentAlignment = androidx.compose.ui.Alignment.CenterStart) {
                if (value.isBlank()) Text(
                    placeholder,
                    style = when {
                        large -> MaterialTheme.typography.headlineLarge
                        strong -> MaterialTheme.typography.titleSmall
                        else -> MaterialTheme.typography.bodyLarge
                    },
                    color = MMColor.textTertiary,
                )
                field()
            }
        },
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable private fun GoalSharingSheet(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, goal: LocalGoal, dismiss: () -> Unit) {
    val context = LocalContext.current
    var guests by remember { mutableStateOf(emptySet<String>()) }
    ModalBottomSheet(onDismissRequest = dismiss, containerColor = MMColor.surfaceCard, shape = RoundedCornerShape(topStart = MMRadius.radiusXl, topEnd = MMRadius.radiusXl)) {
        Column(Modifier.fillMaxWidth().padding(MMSpacing.space8), verticalArrangement = Arrangement.spacedBy(MMSpacing.space5)) {
            Text("Share ${goal.title}", style = MaterialTheme.typography.headlineMedium)
            snapshot.connectionIDs(owner).forEach { id -> Row(Modifier.fillMaxWidth().heightIn(min = MMSpacing.tapTarget), verticalAlignment = Alignment.CenterVertically) {
                MMAvatar(snapshot.name(id), Modifier.size(40.dp)); Spacer(Modifier.width(MMSpacing.space4))
                Text(snapshot.name(id), Modifier.weight(1f)); Checkbox(id in guests, { selected -> guests = if (selected) guests + id else guests - id }, colors = CheckboxDefaults.colors(checkedColor = MMColor.accent))
            } }
            MMButton("Share goal", { model.run {
                val id = model.publishGoal(goal)
                model.command("share_goal", jsonObject("goal_id" to id, "recipients" to guests)); dismiss()
            } }, Modifier.fillMaxWidth(), enabled = guests.isNotEmpty())
            MMButton("Share goal link", { model.run {
                val id = model.publishGoal(goal)
                val token = model.command("goal_token", jsonObject("goal_id" to id), refresh = false).text("token")
                share(context, InvitationLinks.make(Invitation("goal", token), BuildConfig.APP_LINK_HOST, BuildConfig.APP_LINKS_ENABLED))
            } }, Modifier.fillMaxWidth(), primary = false)
        }
    }
}

suspend fun MatMonkeyViewModel.publishGoal(goal: LocalGoal): String {
    val model = this
    val owner = model.owner.value ?: error("Sign in to share this goal.")
        val keys = mutableMapOf<String, String>()
        for (path in goal.parts.flatMap { it.noteItems }.flatMap { it.photos + it.videos }.distinct()) {
            val bytes = withContext(Dispatchers.IO) { File(path).readBytes() }
            val key = "$owner/${SessionRepository.sha256(bytes)}.${if (SessionMedia.isVideo(path)) "mp4" else "jpg"}"
            try { model.repository.backend.upload(bytes, key, "goal-media", SessionMedia.contentType(path)) }
            catch (e: Exception) { if (!model.repository.backend.image(key, "goal-media").contentEquals(bytes)) throw e }
            keys[path] = key
        }
        val parts = goal.parts.map { part -> jsonObject("id" to part.id, "title" to part.title, "notes" to part.noteItems.joinToString("\n") { it.text }.take(4000), "link" to part.noteItems.flatMap { it.links }.firstOrNull().orEmpty(), "photos" to part.noteItems.flatMap { it.photos }.mapNotNull(keys::get),
            "noteItems" to JsonArray(part.noteItems.map { n -> jsonObject("id" to n.id, "text" to n.text, "links" to n.links, "photos" to n.photos.mapNotNull(keys::get), "videos" to n.videos.mapNotNull(keys::get)) })) }
        val id = model.command("publish_goal", jsonObject("client_id" to goal.id, "title" to goal.title, "notes" to "", "links" to emptyList<String>(), "photos" to emptyList<String>(), "parts" to JsonArray(parts))).text("id")
        model.saveGoals(model.goals.value.map { if (it.id == goal.id) it.copy(sharedID = id) else it })
        return id
    }
