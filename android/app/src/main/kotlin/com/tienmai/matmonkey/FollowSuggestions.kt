package com.tienmai.matmonkey

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.clickable
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*

@OptIn(ExperimentalMaterial3Api::class)
@Composable fun FollowSuggestions(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, open: (String) -> Unit) {
    val contacts by model.contactSuggestions.collectAsStateWithLifecycle()
    val gymMates by model.gymMates.collectAsStateWithLifecycle()
    val busy by model.busy.collectAsStateWithLifecycle()
    var keeping by rememberSaveable(owner) { mutableStateOf(emptyList<String>()) }
    var dismissed by remember(owner) { mutableStateOf(model.dismissedSuggestions(owner)) }
    var undo by remember(owner) { mutableStateOf<Set<String>?>(null) }
    var all by rememberSaveable(owner) { mutableStateOf(false) }
    LaunchedEffect(owner, snapshot.person(owner)?.text("gym")) { model.loadSuggestions() }
    val people = snapshot.followSuggestions(owner, contacts, gymMates, keeping.toSet())
    if (people.isNotEmpty() && people.any { it.person.id !in dismissed }) {
        MMCard {
            Row {
                Text("Train with people you know", Modifier.weight(1f), style = MaterialTheme.typography.titleLarge)
                IconButton({ undo = dismissed; dismissed = dismissed + people.map { it.person.id }; model.dismissSuggestions(owner, dismissed) }) { MMIcon("x", "Dismiss suggestions") }
            }
            Text("A familiar face makes a good training partner.", color = MMColor.textSecondary)
            SuggestionRows(people.take(8), keeping.toSet(), busy, compact = true, open = open) { suggestion -> model.run {
                val following = suggestion.person.id in keeping
                model.command(if (following) "set_follow" else "follow_username", if (following) jsonObject("user_id" to suggestion.person.id, "follow" to false) else jsonObject("user_id" to suggestion.person.id, "username" to suggestion.person.text("username")))
                keeping = if (following) keeping - suggestion.person.id else keeping + suggestion.person.id
            } }
            if (people.size > 8) TextButton({ all = true }) { Text("See all suggestions") }
        }
    } else if (undo != null) TextButton({ dismissed = undo!!; model.dismissSuggestions(owner, dismissed); undo = null }) { Text("Undo dismiss suggestions") }
    if (all) ModalBottomSheet(onDismissRequest = { all = false }, containerColor = MMColor.bgApp) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Text("Train with people you know", style = MaterialTheme.typography.headlineMedium)
            SuggestionRows(people, keeping.toSet(), busy, open = { all = false; open(it) }) { suggestion -> model.run {
                val following = suggestion.person.id in keeping
                model.command(if (following) "set_follow" else "follow_username", if (following) jsonObject("user_id" to suggestion.person.id, "follow" to false) else jsonObject("user_id" to suggestion.person.id, "username" to suggestion.person.text("username")))
                keeping = if (following) keeping - suggestion.person.id else keeping + suggestion.person.id
            } }
        }
    }
}

@Composable fun SuggestionRows(people: List<FollowSuggestion>, followed: Set<String>, busy: Boolean, compact: Boolean = false, open: ((String) -> Unit)? = null, follow: (FollowSuggestion) -> Unit) {
    @Composable fun tile(suggestion: FollowSuggestion) {
        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Column(if (open == null) Modifier else Modifier.clickable { open(suggestion.person.id) }, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                MMAvatar(suggestion.person.text("name"), Modifier.size(60.dp))
                Row {
                    Text(suggestion.person.text("name"), Modifier.weight(1f), style = MaterialTheme.typography.titleMedium, maxLines = 2, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
                    MMMonkey(suggestion.person.text("monkey"), 20.dp, suggestion.person.text("monkey_extras"))
                }
                Text(suggestion.reason, style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
            }
            MMButton(if (suggestion.person.id in followed) "Following" else "Follow ${suggestion.person.text("name").substringBefore(' ')}", { follow(suggestion) }, primary = false, enabled = !busy)
        }
    }
    if (compact) Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        people.forEach { suggestion -> Box(Modifier.width(160.dp)) { tile(suggestion) } }
    } else people.forEach { tile(it) }
}
