package com.tienmai.matmonkey

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import java.util.UUID

private fun BadHabitOutcome.markColor(): Color = when (this) {
    BadHabitOutcome.Repeated -> MMColor.danger500
    BadHabitOutcome.Corrected -> MMColor.mint500
    BadHabitOutcome.Untracked -> MMColor.white
}

private fun BadHabitOutcome.chipColor(): Color = when (this) {
    BadHabitOutcome.Repeated -> MMColor.dangerTint
    BadHabitOutcome.Corrected -> MMColor.successTint
    BadHabitOutcome.Untracked -> MMColor.white
}

@Composable
internal fun HabitOutcomeChoices(
    selection: BadHabitOutcome?,
    enabled: Boolean = true,
    onSelect: (BadHabitOutcome?) -> Unit,
) {
    FlowRow(
        horizontalArrangement = Arrangement.spacedBy(MMSpacing.space4),
        verticalArrangement = Arrangement.spacedBy(MMSpacing.space4),
    ) {
        BadHabitOutcome.checkInChoices.forEach { outcome ->
            val selected = selection == outcome
            Surface(
                selected = selected,
                onClick = { onSelect(if (selected) null else outcome) },
                enabled = enabled,
                shape = CircleShape,
                color = outcome.chipColor(),
                border = BorderStroke(if (selected) 2.5.dp else 1.dp, if (selected) MMColor.ink900 else MMColor.controlBorder),
                modifier = Modifier.height(40.dp),
            ) {
                Row(
                    Modifier.padding(horizontal = MMSpacing.space6),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(outcome.title, style = MaterialTheme.typography.labelLarge, color = MMColor.textPrimary)
                }
            }
        }
    }
}

@Composable
private fun HabitAddField(
    value: String,
    error: String?,
    enabled: Boolean,
    onChange: (String) -> Unit,
    onCancel: (() -> Unit)? = null,
    contextualAction: Boolean = false,
    actionEnabled: Boolean = enabled,
    actionTitle: String = "Add",
    onAdd: () -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(MMSpacing.space3)) {
        Row(
            verticalAlignment = if (contextualAction) Alignment.Top else Alignment.Bottom,
            horizontalArrangement = Arrangement.spacedBy(if (contextualAction) MMSpacing.space3 else MMSpacing.space4),
        ) {
            MMFormInput(value, onChange, "Habit you want to fix", Modifier.weight(1f), enabled = enabled)
            if (contextualAction && value.trim().isEmpty()) {
                TextButton({ onCancel?.invoke() }, enabled = enabled, modifier = Modifier.heightIn(min = 50.dp)) {
                    Text("Cancel", color = MMColor.textPrimary, fontWeight = FontWeight.Bold)
                }
            } else if (contextualAction) {
                MMButton(actionTitle, onAdd, enabled = actionEnabled)
            } else {
                TextButton(onAdd, enabled = actionEnabled && value.trim().isNotEmpty(), modifier = Modifier.heightIn(min = 50.dp)) {
                    Text(actionTitle, color = MMColor.coral700, fontWeight = FontWeight.Bold)
                }
            }
        }
        error?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MMColor.danger500) }
    }
}

@Composable
private fun ReflectionTextAction(title: String, enabled: Boolean = true, modifier: Modifier = Modifier, onClick: () -> Unit) {
    TextButton(onClick, enabled = enabled, modifier = modifier.heightIn(min = MMSpacing.tapTarget)) {
        MMIcon("plus", null, Modifier.size(16.dp), MMColor.coral700)
        Spacer(Modifier.width(MMSpacing.space3))
        Text(title, color = MMColor.coral700, fontWeight = FontWeight.Bold)
    }
}

@Composable
fun PrivateReflectionScreen(
    model: MatMonkeyViewModel,
    snapshot: SocialSnapshot,
    owner: String,
    id: String,
    afterCompletion: Boolean,
    nav: NavHostController,
) {
    val session = snapshot.session(id) ?: return
    val busy by model.busy.collectAsStateWithLifecycle()
    val existing = snapshot.reflection(id)
    val initial = remember(id, existing?.updatedAt) { existing?.checkIns.orEmpty().associate { it.habitID to it.outcome } }
    var outcomes by remember(id, existing?.updatedAt) { mutableStateOf(initial) }
    var newHabits by remember(id) { mutableStateOf(emptyList<BadHabit>()) }
    var adding by rememberSaveable(id) { mutableStateOf(false) }
    var title by rememberSaveable(id) { mutableStateOf("") }
    var titleError by rememberSaveable(id) { mutableStateOf<String?>(null) }
    val habits = snapshot.badHabits() + newHabits
    val pending = title.trim()
    val hasChanges = outcomes != initial || newHabits.isNotEmpty() || pending.isNotEmpty()
    val start = session.instant("starts_at")?.atZone(ZoneId.systemDefault())
    val date = start?.format(DateTimeFormatter.ofPattern("EEE, MMM d", Locale.getDefault())).orEmpty()

    fun close() {
        if (afterCompletion) nav.navigate(Complete(id)) { popUpTo<PrivateReflectionRoute> { inclusive = true } }
        else nav.popBackStack()
    }
    fun addPending(): Boolean {
        val clean = title.trim()
        titleError = when {
            clean.isEmpty() -> null
            clean.codePointCount(0, clean.length) > 80 -> "Use 80 characters or fewer."
            habits.any { it.title.equals(clean, ignoreCase = true) } -> "You’re already tracking this habit."
            else -> null
        }
        if (clean.isEmpty() || titleError != null) return false
        newHabits = newHabits + BadHabit(UUID.randomUUID().toString().lowercase(), clean, Instant.now())
        title = ""
        adding = false
        return true
    }
    fun save() {
        if (busy) return
        if (!hasChanges) return close()
        if (pending.isNotEmpty() && !addPending()) return
        model.run(onSuccess = ::close) {
            check(model.savePrivateReflection(id, existing?.note.orEmpty(), outcomes, newHabits)) {
                "Couldn’t save reflection. Try again."
            }
        }
    }

    ScreenContent(
        title = "Bad habits",
        back = { if (!busy) nav.popBackStack() },
        navigationIcon = "x",
        navigationLabel = "Close",
        navigationEnabled = !busy,
        footer = {
            Surface(color = MMColor.bgApp) {
                MMButton(
                    if (!afterCompletion) "Save check-in" else if (hasChanges) "Save & continue" else "Skip habit tracking",
                    ::save,
                    Modifier.fillMaxWidth().padding(horizontal = MMSpacing.gutterScreen, vertical = MMSpacing.space5),
                    enabled = !busy,
                )
            }
        },
    ) {
        Column(Modifier.padding(top = MMSpacing.space4), verticalArrangement = Arrangement.spacedBy(MMSpacing.space4)) {
            Row(horizontalArrangement = Arrangement.spacedBy(MMSpacing.space4), verticalAlignment = Alignment.CenterVertically) {
                Surface(shape = CircleShape, color = MMColor.successTint) {
                    Row(Modifier.padding(horizontal = MMSpacing.space4, vertical = MMSpacing.space3), verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.size(6.dp).background(MMColor.success500, CircleShape))
                        Spacer(Modifier.width(MMSpacing.space3))
                        Text("Session complete", style = MaterialTheme.typography.labelMedium, color = MMColor.mint700)
                    }
                }
                if (date.isNotBlank()) Text(date, style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
            }
            Text(session.text("title"), style = MaterialTheme.typography.headlineSmall, color = MMColor.textPrimary)
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(MMSpacing.space3)) {
                MMIcon("lock", null, Modifier.size(14.dp), MMColor.textTertiary)
                Text(if (afterCompletion) "Only you · Optional" else "Only you", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
            }
        }

        Column(Modifier.padding(top = MMSpacing.sectionGap), verticalArrangement = Arrangement.spacedBy(MMSpacing.space7)) {
            if (habits.isEmpty()) {
                Column(
                    Modifier.fillMaxWidth(),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(MMSpacing.space5),
                ) {
                    Box(Modifier.fillMaxWidth().height(128.dp), contentAlignment = Alignment.Center) {
                        MMTechniqueCardArtwork(Modifier.graphicsLayer { scaleX = .82f; scaleY = .82f })
                    }
                    Text("Track a bad habit you want to fix", style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center)
                    Text(
                        "Check it after training. Track your progress in Stats.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MMColor.textSecondary,
                        textAlign = TextAlign.Center,
                    )
                    FlowRow(
                        Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(MMSpacing.space3, Alignment.CenterHorizontally),
                        verticalArrangement = Arrangement.spacedBy(MMSpacing.space3),
                    ) {
                        BadHabitOutcome.checkInChoices.forEach { outcome ->
                            Surface(shape = CircleShape, color = outcome.chipColor(), border = BorderStroke(1.dp, MMColor.controlBorder)) {
                                Text(
                                    outcome.title,
                                    Modifier.padding(horizontal = MMSpacing.space4).height(32.dp).wrapContentHeight(),
                                    style = MaterialTheme.typography.labelMedium,
                                    color = MMColor.textPrimary,
                                )
                            }
                        }
                    }
                }
            } else habits.forEach { habit ->
                Column(verticalArrangement = Arrangement.spacedBy(MMSpacing.space5)) {
                    Text(habit.title, style = MaterialTheme.typography.titleMedium, color = MMColor.textPrimary)
                    HabitOutcomeChoices(outcomes[habit.id], enabled = !busy) { selected ->
                        outcomes = if (selected == null) outcomes - habit.id else outcomes + (habit.id to selected)
                    }
                }
            }
            if (adding) HabitAddField(
                value = title,
                error = titleError,
                enabled = !busy,
                onChange = { title = it; titleError = null },
                onAdd = { addPending() },
            ) else ReflectionTextAction(
                "Add a bad habit",
                !busy,
                if (habits.isEmpty()) Modifier.align(Alignment.CenterHorizontally) else Modifier,
            ) { adding = true }
        }
    }
}

internal fun LazyListScope.badHabitStatsSection(
    model: MatMonkeyViewModel,
    snapshot: SocialSnapshot,
    owner: String,
    onOpenHabit: (String) -> Unit,
) {
    if (!snapshot.privateReflectionsAvailable) return
    val habits = snapshot.badHabits()
    val inset = Modifier.padding(horizontal = MMSpacing.gutterScreen)
    item(key = "habits-heading") {
        Text("Bad habits", inset.padding(top = MMSpacing.space8), style = MaterialTheme.typography.titleMedium, color = MMColor.textPrimary)
    }
    if (habits.isNotEmpty()) {
        item(key = "habits-legend") {
            Box(inset.padding(top = MMSpacing.space5)) { HabitLegend() }
        }
        itemsIndexed(habits, key = { _, habit -> "habit-${habit.id}" }, contentType = { _, _ -> "habit" }) { index, habit ->
            Box(inset.padding(top = if (index == 0) MMSpacing.space5 else 10.dp)) {
                PatternProgressCard(snapshot, owner, habit) { onOpenHabit(habit.id) }
            }
        }
    }
    item(key = "habits-editor") {
        Box(inset.padding(top = MMSpacing.space5)) {
            BadHabitStatsEditor(model, owner, empty = habits.isEmpty())
        }
    }
}

@Composable
private fun BadHabitStatsEditor(model: MatMonkeyViewModel, owner: String, empty: Boolean) {
    val busy by model.busy.collectAsStateWithLifecycle()
    var adding by rememberSaveable(owner) { mutableStateOf(false) }
    var title by rememberSaveable(owner) { mutableStateOf("") }
    var error by rememberSaveable(owner) { mutableStateOf<String?>(null) }

    Column(verticalArrangement = Arrangement.spacedBy(MMSpacing.space5)) {
        if (empty && !adding) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(MMSpacing.space5)) {
                Box(Modifier.size(width = 112.dp, height = 66.dp), contentAlignment = Alignment.Center) {
                    MMTechniqueCardArtwork(Modifier.graphicsLayer { scaleX = .4f; scaleY = .4f })
                }
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(MMSpacing.space2)) {
                    Text("Track bad habits and observe your progress over time", style = MaterialTheme.typography.bodyMedium, color = MMColor.textSecondary)
                    ReflectionTextAction("Add a bad habit", !busy) { adding = true }
                }
            }
        }
        if (adding) {
            val clean = title.trim()
            val tooLong = clean.codePointCount(0, clean.length) > 80
            HabitAddField(
                value = title,
                error = if (tooLong) "Use 80 characters or fewer." else error,
                enabled = !busy,
                onChange = { title = it; error = null },
                onCancel = { adding = false; title = ""; error = null },
                contextualAction = true,
                actionEnabled = !busy && !tooLong,
                actionTitle = if (busy) "Adding…" else "Add",
                onAdd = {
                    if (!tooLong && clean.isNotEmpty()) {
                        error = null
                        model.run(onSuccess = {
                            if (error == null) { adding = false; title = "" }
                        }) {
                            try {
                                if (!model.addBadHabit(clean)) error = "Couldn’t add this habit. Try again."
                            } catch (failure: kotlinx.coroutines.CancellationException) {
                                throw failure
                            } catch (failure: com.tienmai.matmonkey.network.CloudError) {
                                if (failure.sessionExpired) throw failure
                                error = "Couldn’t add this habit. Try again."
                            } catch (_: Exception) {
                                error = "Couldn’t add this habit. Try again."
                            }
                        }
                    }
                },
            )
        } else if (!empty) ReflectionTextAction("Add a bad habit", !busy) { adding = true }
    }
}

@Composable
internal fun HabitLegend() {
    FlowRow(horizontalArrangement = Arrangement.spacedBy(MMSpacing.space6), verticalArrangement = Arrangement.spacedBy(MMSpacing.space3)) {
        BadHabitOutcome.checkInChoices.forEach { outcome ->
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(MMSpacing.space3)) {
                HabitMark(outcome, Modifier.size(7.dp), circle = true)
                Text(outcome.title, style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
            }
        }
    }
}

@Composable
internal fun HabitMark(outcome: BadHabitOutcome, modifier: Modifier, circle: Boolean = false) {
    val shape = if (circle) CircleShape else RoundedCornerShape(MMRadius.radiusXs)
    Box(
        modifier.background(outcome.markColor(), shape).then(
            if (outcome == BadHabitOutcome.Untracked) Modifier.border(1.dp, MMColor.controlBorder, shape) else Modifier
        ),
    )
}

@Composable
private fun PatternProgressCard(snapshot: SocialSnapshot, owner: String, habit: BadHabit, open: () -> Unit) {
    val entries = snapshot.habitHistory(owner, habit)
    val tracked = entries.filter { it.outcome != BadHabitOutcome.Untracked }
    val label = "${tracked.size} of ${entries.size} ${if (entries.size == 1) "session" else "sessions"} tracked"
    MMCard(Modifier.clickable(onClick = open).semantics { contentDescription = "${habit.title}, ${if (entries.isEmpty()) "No check-ins yet" else label}" }) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(habit.title, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium, color = MMColor.textPrimary)
            MMIcon("chevron-right", null, Modifier.size(18.dp), MMColor.textTertiary)
        }
        if (entries.isEmpty()) Text("No check-ins yet", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
        else {
            if (tracked.isNotEmpty()) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(MMSpacing.space3), verticalArrangement = Arrangement.spacedBy(MMSpacing.space3)) {
                    tracked.take(18).reversed().forEach { HabitMark(it.outcome, Modifier.size(width = 24.dp, height = 30.dp)) }
                }
            }
            Text(label, style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
        }
    }
}

@Composable
fun BadHabitDetailScreen(
    model: MatMonkeyViewModel,
    snapshot: SocialSnapshot,
    owner: String,
    id: String,
    nav: NavHostController,
) {
    val habit = snapshot.badHabits().firstOrNull { it.id == id } ?: return
    val entries = snapshot.habitHistory(owner, habit)
    val busy by model.busy.collectAsStateWithLifecycle()
    var confirming by rememberSaveable(id) { mutableStateOf(false) }
    if (confirming) MMConfirmationSheet(
        title = "Delete “${habit.title}”?",
        message = "This permanently deletes the habit and all its check-ins.",
        confirmTitle = "Delete bad habit",
        dismissTitle = "Cancel",
        onConfirm = {
            model.run(onSuccess = { confirming = false; nav.popBackStack(); model.message.value = "Bad habit deleted" }) {
                check(model.deleteBadHabit(id)) { "Couldn’t delete the habit. Try again." }
            }
        },
        onDismissRequest = { if (!busy) confirming = false },
        confirmEnabled = !busy,
    )
    ScreenContent(
        title = "Bad habit",
        back = { nav.popBackStack() },
        action = if (snapshot.bad_habit_removal_available == true) ({
            HeaderIconButton("trash-2", "Delete bad habit", filled = true) { confirming = true }
        }) else null,
    ) {
        Text(habit.title, Modifier.padding(top = MMSpacing.space4), style = MaterialTheme.typography.headlineMedium, color = MMColor.textPrimary)
        if (entries.isEmpty()) Text("No check-ins yet", Modifier.padding(top = MMSpacing.sectionGap), color = MMColor.textSecondary)
        else {
            val tracked = entries.filter { it.outcome != BadHabitOutcome.Untracked }
            if (tracked.isNotEmpty()) {
                FlowRow(
                    Modifier.padding(top = MMSpacing.space7),
                    horizontalArrangement = Arrangement.spacedBy(MMSpacing.space3),
                    verticalArrangement = Arrangement.spacedBy(MMSpacing.space3),
                ) { tracked.take(24).reversed().forEach { HabitMark(it.outcome, Modifier.size(width = 26.dp, height = 34.dp)) } }
                HabitLegend()
            }
            Text("SESSION HISTORY", Modifier.padding(top = MMSpacing.sectionGap), style = MaterialTheme.typography.labelMedium, color = MMColor.textTertiary)
            entries.forEach { entry ->
                Row(Modifier.fillMaxWidth().padding(vertical = MMSpacing.space4), verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(MMSpacing.space2)) {
                        Text(entry.title, style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.Medium), color = MMColor.textPrimary)
                        Text(
                            entry.date.atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("EEE, MMM d", Locale.getDefault())),
                            style = MaterialTheme.typography.bodySmall,
                            color = MMColor.textTertiary,
                        )
                    }
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(MMSpacing.space3)) {
                        HabitMark(entry.outcome, Modifier.size(7.dp), circle = true)
                        Text(entry.outcome.title, style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold), color = MMColor.textSecondary)
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun QuickLogHabitSheet(model: MatMonkeyViewModel) {
    val id by model.habitLog.collectAsStateWithLifecycle()
    val selected = id ?: return
    val snapshot by model.snapshot.collectAsStateWithLifecycle()
    val busy by model.busy.collectAsStateWithLifecycle()
    val log = snapshot?.quick_logs.orEmpty().firstOrNull { it.id == selected }
    LaunchedEffect(selected, log?.id) { if (log == null) model.habitLog.compareAndSet(selected, null) }
    if (log == null || snapshot?.quickLogHabitsAvailable != true) return
    val habits = snapshot!!.badHabits()
    val stored = snapshot!!.quickLogHabitOutcomes(selected)
    var choices by remember(selected, stored) { mutableStateOf(stored) }
    var adding by rememberSaveable(selected) { mutableStateOf(false) }
    var name by rememberSaveable(selected) { mutableStateOf("") }
    var newID by rememberSaveable(selected) { mutableStateOf(UUID.randomUUID().toString().lowercase()) }
    var failed by rememberSaveable(selected) { mutableStateOf(false) }
    val title = name.trim()
    val nameError = when {
        title.codePointCount(0, title.length) > 80 -> "Use 80 characters or fewer."
        habits.any { it.title.equals(title, ignoreCase = true) } -> "You’re already tracking this habit."
        else -> null
    }
    val canSave = !busy && if (adding) title.isNotEmpty() && nameError == null else choices != stored
    val day = runCatching { LocalDate.parse(log.text("logged_on")) }.getOrNull()
    val date = day?.format(DateTimeFormatter.ofPattern("MMM d", Locale.getDefault())).orEmpty()
    fun close() { if (!busy) model.habitLog.compareAndSet(selected, null) }
    fun save() {
        if (!canSave) return
        failed = false
        val newHabit = if (adding) BadHabit(newID, title, Instant.now()) else null
        model.run {
            try {
                if (model.saveQuickLogHabits(selected, stored, choices, newHabit)) {
                    model.habitLog.compareAndSet(selected, null)
                } else {
                    failed = true
                }
            } catch (error: kotlinx.coroutines.CancellationException) {
                throw error
            } catch (error: com.tienmai.matmonkey.network.CloudError) {
                if (error.sessionExpired) throw error
                failed = true
            } catch (_: Exception) {
                failed = true
            }
        }
    }
    MMSheet(onDismissRequest = ::close, dismissEnabled = !busy, skipPartiallyExpanded = true, containerColor = MMColor.surfaceCard) {
        Column(
            Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = MMSpacing.gutterScreen).padding(bottom = MMSpacing.space6),
            verticalArrangement = Arrangement.spacedBy(MMSpacing.space7),
        ) {
            MMDialogHeader("Bad habits", "Only you${if (date.isBlank()) "" else " · $date"}", ::close)
            if (habits.isEmpty() && !adding) Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(MMSpacing.space5),
            ) {
                Box(Modifier.size(width = 110.dp, height = 70.dp), contentAlignment = Alignment.Center) {
                    MMTechniqueCardArtwork(Modifier.graphicsLayer { scaleX = .45f; scaleY = .45f })
                }
                Text(
                    "Track bad habits and observe your progress over time",
                    Modifier.weight(1f),
                    style = MaterialTheme.typography.bodyMedium,
                    color = MMColor.textSecondary,
                )
            }
            habits.forEach { habit ->
                Column(verticalArrangement = Arrangement.spacedBy(MMSpacing.space4)) {
                    Text(habit.title, style = MaterialTheme.typography.titleMedium)
                    HabitOutcomeChoices(choices[habit.id], enabled = !busy) { value ->
                        choices = if (value == null) choices - habit.id else choices + (habit.id to value)
                    }
                }
            }
            if (adding) {
                MMFormInput(name, { name = it; failed = false }, "Habit you want to fix", enabled = !busy)
                nameError?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MMColor.danger500) }
                if (title.isNotEmpty()) HabitOutcomeChoices(choices[newID], enabled = !busy) { value ->
                    choices = if (value == null) choices - newID else choices + (newID to value)
                }
            } else ReflectionTextAction("Add a bad habit", !busy) { adding = true }
            if (failed) Text("Couldn’t save. Try again.", style = MaterialTheme.typography.bodySmall, color = MMColor.danger500)
            if (adding || habits.isNotEmpty()) MMButton(
                if (busy) "Saving…" else if (adding) "Save habit" else "Save check-in",
                ::save,
                Modifier.fillMaxWidth(),
                enabled = canSave,
            )
        }
    }
}

@Composable
fun SessionPrivateReflectionCard(snapshot: SocialSnapshot, sessionID: String, open: () -> Unit) {
    val reflection = snapshot.reflection(sessionID)
    Column(
        Modifier.fillMaxWidth().clickable(onClick = open).semantics { contentDescription = "Bad habits. Only you can see this reflection" }
            .padding(vertical = MMSpacing.space4),
        verticalArrangement = Arrangement.spacedBy(MMSpacing.space5),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Bad habits", Modifier.weight(1f), style = MaterialTheme.typography.titleLarge, color = MMColor.textPrimary)
            if (reflection == null) Text("Check in", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
            Spacer(Modifier.width(MMSpacing.space3))
            MMIcon("chevron-right", null, Modifier.size(17.dp), MMColor.textTertiary)
        }
        reflection?.checkIns?.forEach { check ->
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(MMSpacing.space5)) {
                Text(
                    snapshot.badHabits().firstOrNull { it.id == check.habitID }?.title ?: "Bad habit",
                    Modifier.weight(1f),
                    style = MaterialTheme.typography.bodyMedium,
                    color = MMColor.textPrimary,
                )
                Surface(shape = CircleShape, color = check.outcome.chipColor()) {
                    Text(check.outcome.title, Modifier.padding(horizontal = MMSpacing.space4, vertical = MMSpacing.space3), style = MaterialTheme.typography.labelMedium)
                }
            }
        }
        reflection?.note?.takeIf(String::isNotBlank)?.let {
            Text(it, style = MaterialTheme.typography.bodyMedium, color = MMColor.textSecondary)
        }
    }
}
