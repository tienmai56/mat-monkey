package com.tienmai.matmonkey

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** iOS Activity's sideways, dismissible "Train with people you know" card. */
@Composable
fun FollowSuggestions(
    model: MatMonkeyViewModel,
    snapshot: SocialSnapshot,
    owner: String,
    open: (String) -> Unit,
    seeAll: () -> Unit,
) {
    val contacts by model.contactSuggestions.collectAsStateWithLifecycle()
    val gymMates by model.gymMates.collectAsStateWithLifecycle()
    val busy by model.busy.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    var keeping by rememberSaveable(owner) { mutableStateOf(emptyList<String>()) }
    var dismissed by remember(owner) { mutableStateOf(model.dismissedSuggestions(owner)) }
    var undo by remember(owner) { mutableStateOf<Set<String>?>(null) }

    LaunchedEffect(owner, snapshot.person(owner)?.text("gym")) { model.loadSuggestions() }
    LaunchedEffect(undo) {
        val current = undo ?: return@LaunchedEffect
        delay(5_000)
        if (undo == current) undo = null
    }

    val people = snapshot.followSuggestions(owner, contacts, gymMates, keeping.toSet())
    val showsCard = people.isNotEmpty() && people.any { it.person.id !in dismissed }

    when {
        undo != null -> SuggestionUndoRow {
            dismissed = undo.orEmpty()
            model.dismissSuggestions(owner, dismissed)
            undo = null
        }
        showsCard -> FollowSuggestionsCard(
            people = people,
            followed = keeping.toSet(),
            busy = busy,
            dismiss = {
                undo = dismissed
                dismissed = dismissed + people.map { it.person.id }
                model.dismissSuggestions(owner, dismissed)
            },
            open = open,
            seeAll = seeAll,
        ) { suggestion ->
            val id = suggestion.person.id
            val following = id in keeping
            model.run {
                model.command(
                    if (following) "set_follow" else "follow_username",
                    if (following) jsonObject("user_id" to id, "follow" to false)
                    else jsonObject("user_id" to id, "username" to suggestion.person.text("username")),
                )
            }
            keeping = if (following) keeping - id else keeping + id
            if (!following) scope.launch {
                delay(1_500)
                keeping = keeping - id
            }
        }
    }
}

/** Production presentation kept independently renderable for visual regression fixtures. */
@Composable
fun FollowSuggestionsCard(
    people: List<FollowSuggestion>,
    followed: Set<String>,
    busy: Boolean,
    dismiss: () -> Unit,
    open: (String) -> Unit,
    seeAll: () -> Unit,
    follow: (FollowSuggestion) -> Unit,
) {
    Surface(
        modifier = Modifier.fillMaxWidth().semantics { contentDescription = "Follow suggestions card" },
        shape = RoundedCornerShape(MMRadius.radiusLg),
        color = MMColor.surfaceCard,
        shadowElevation = 2.dp,
    ) {
        Column(Modifier.padding(vertical = MMSpacing.space6), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Row(
                Modifier.padding(start = MMSpacing.space6, end = MMSpacing.space3),
                verticalAlignment = Alignment.Top,
                horizontalArrangement = Arrangement.spacedBy(MMSpacing.space4),
            ) {
                Column(Modifier.weight(1f).padding(top = MMSpacing.space1), verticalArrangement = Arrangement.spacedBy(MMSpacing.space2)) {
                    Text("Train with people you know", style = MaterialTheme.typography.titleMedium, color = MMColor.textPrimary)
                    Text(suggestionSubtitle(people), style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
                }
                IconButton(dismiss, Modifier.size(MMSpacing.tapTarget)) {
                    MMIcon("x", "Dismiss suggestions", Modifier.size(20.dp), MMColor.ink900)
                }
            }
            SuggestionRows(
                people = people.take(8),
                followed = followed,
                busy = busy,
                compact = true,
                open = open,
                seeAll = seeAll.takeIf { people.size > 8 },
                follow = follow,
            )
        }
    }
}

@Composable
private fun SuggestionUndoRow(undo: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().background(MMColor.surfaceSunken, RoundedCornerShape(MMRadius.radiusMd))
            .padding(start = MMSpacing.space6, end = MMSpacing.space3, top = MMSpacing.space3, bottom = MMSpacing.space3),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Text(
            "Hidden. New faces will bring it back, or find people in Search.",
            Modifier.weight(1f),
            style = MaterialTheme.typography.bodySmall,
            color = MMColor.textSecondary,
        )
        OutlinedButton(
            onClick = undo,
            modifier = Modifier.heightIn(min = 36.dp),
            shape = CircleShape,
            border = BorderStroke(1.5.dp, MMColor.ink900.copy(alpha = .22f)),
            contentPadding = PaddingValues(horizontal = 14.dp, vertical = 6.dp),
        ) { Text("Undo", style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.SemiBold)) }
    }
}

@Composable
fun SuggestionRows(
    people: List<FollowSuggestion>,
    followed: Set<String>,
    busy: Boolean,
    compact: Boolean = false,
    open: ((String) -> Unit)? = null,
    seeAll: (() -> Unit)? = null,
    follow: (FollowSuggestion) -> Unit,
) {
    @Composable fun tile(suggestion: FollowSuggestion) {
        val person = suggestion.person
        val isFollowing = person.id in followed
        Surface(
            modifier = Modifier.width(if (compact) 148.dp else 260.dp).heightIn(min = 232.dp)
                .semantics { contentDescription = "Follow suggestion ${person.text("name")}" },
            shape = RoundedCornerShape(MMRadius.radiusLg),
            color = MMColor.bgApp,
            tonalElevation = 0.dp,
        ) {
            Column(
                Modifier.padding(horizontal = MMSpacing.space5, vertical = MMSpacing.space5),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(MMSpacing.space4),
            ) {
                Column(
                    Modifier.weight(1f).then(if (open == null) Modifier else Modifier.clickable { open(person.id) }),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(MMSpacing.space4),
                ) {
                    val belt = MMBeltColor(person.text("belt")).let { if (it == MMColor.beltWhite) MMColor.ink200 else it }
                    Box(
                        Modifier.size(64.dp).border(2.dp, belt, CircleShape).padding(2.dp).clip(CircleShape),
                        contentAlignment = Alignment.Center,
                    ) { MMAvatar(person.text("name"), Modifier.fillMaxSize()) }
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            person.text("name"),
                            Modifier.weight(1f, fill = false),
                            style = MaterialTheme.typography.titleSmall,
                            color = MMColor.textPrimary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        if (person.text("monkey").isNotBlank()) {
                            Spacer(Modifier.width(MMSpacing.space2))
                            MMMonkey(person.text("monkey"), 16.dp, person.text("monkey_extras"))
                        }
                    }
                    SuggestionReasonChip(suggestion.reason)
                    Text(
                        "${person.text("belt").ifBlank { "White" }.lowercase().replaceFirstChar(Char::uppercase)} belt",
                        style = MaterialTheme.typography.labelMedium,
                        color = MMColor.textTertiary,
                        maxLines = 1,
                    )
                }
                if (isFollowing) {
                    OutlinedButton(
                        onClick = { follow(suggestion) },
                        modifier = Modifier.fillMaxWidth().heightIn(min = 36.dp).semantics { contentDescription = "Following ${person.text("name")}" },
                        enabled = !busy,
                        shape = CircleShape,
                        border = BorderStroke(1.5.dp, MMColor.ink900.copy(alpha = .22f)),
                        contentPadding = PaddingValues(horizontal = 10.dp, vertical = 6.dp),
                    ) {
                        MMIcon("check", null, Modifier.size(15.dp), MMColor.ink900)
                        Spacer(Modifier.width(MMSpacing.space3))
                        Text("Following", style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.SemiBold))
                    }
                } else {
                    Button(
                        onClick = { follow(suggestion) },
                        modifier = Modifier.fillMaxWidth().heightIn(min = 36.dp).semantics { contentDescription = "Follow ${person.text("name")}" },
                        enabled = !busy,
                        shape = CircleShape,
                        colors = ButtonDefaults.buttonColors(containerColor = MMColor.ink900, contentColor = MMColor.paper),
                        contentPadding = PaddingValues(horizontal = 10.dp, vertical = 6.dp),
                    ) {
                        MMIcon("user-plus", null, Modifier.size(15.dp), MMColor.paper)
                        Spacer(Modifier.width(MMSpacing.space3))
                        Text("Follow", style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.SemiBold))
                    }
                }
            }
        }
    }

    Row(
        Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = MMSpacing.space6, vertical = MMSpacing.space1),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        people.forEach { tile(it) }
        if (seeAll != null) Surface(
            onClick = seeAll,
            modifier = Modifier.width(112.dp).heightIn(min = 232.dp),
            shape = RoundedCornerShape(MMRadius.radiusLg),
            color = MMColor.surfaceSunken,
        ) {
            Column(
                Modifier.padding(MMSpacing.space5),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center,
            ) {
                Box(Modifier.size(44.dp).background(MMColor.white, CircleShape), contentAlignment = Alignment.Center) {
                    MMIcon("search", null, Modifier.size(20.dp), MMColor.textPrimary)
                }
                Spacer(Modifier.height(MMSpacing.space4))
                Text("See all", style = MaterialTheme.typography.labelLarge, color = MMColor.textPrimary)
            }
        }
    }
}

@Composable
private fun SuggestionReasonChip(reason: String) {
    val (icon, fill, ink) = when {
        reason == "In your contacts" -> Triple("user-check", MMColor.plum100, MMColor.plum700)
        reason.startsWith("At ") -> Triple("map-pin", MMColor.sky100, MMColor.sky700)
        else -> Triple("users", MMColor.mint100, MMColor.mint700)
    }
    Surface(shape = CircleShape, color = fill, modifier = Modifier.widthIn(max = 132.dp).height(24.dp)) {
        Row(
            Modifier.padding(horizontal = MMSpacing.space4),
            horizontalArrangement = Arrangement.spacedBy(MMSpacing.space2),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            MMIcon(icon, null, Modifier.size(13.dp), ink)
            Text(
                reason,
                style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.SemiBold),
                color = ink,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

private fun suggestionSubtitle(suggestions: List<FollowSuggestion>): String {
    val contacts = suggestions.any { it.reason == "In your contacts" }
    val partners = suggestions.any { it.reason.startsWith("Trains with ") || it.reason.endsWith("shared partners") }
    val gyms = suggestions.mapNotNull { suggestion ->
        suggestion.reason.takeIf { it.startsWith("At ") }?.removePrefix("At ")
    }.distinct()
    return when {
        contacts && !partners && gyms.isEmpty() -> "Teammates from your contacts you don't follow yet."
        !contacts && partners && gyms.isEmpty() -> "People who train with your training partners."
        !contacts && !partners && gyms.size == 1 -> "Teammates at ${gyms.single()} you don't follow yet."
        else -> "From your gym, your contacts and your partners' partners."
    }
}
