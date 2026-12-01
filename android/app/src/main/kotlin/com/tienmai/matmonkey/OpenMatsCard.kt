package com.tienmai.matmonkey

import androidx.compose.foundation.clickable
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.shadow
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import kotlinx.serialization.json.*
import java.time.*

@Composable fun SectionHeading(title: String, icon: String) {
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
        MMIcon(icon, null, Modifier.size(20.dp), tint = MMColor.ink900)
        Text(title, style = MaterialTheme.typography.titleMedium)
    }
}

@Composable fun OpenMatsCard(model: MatMonkeyViewModel, owner: String, nav: NavHostController) {
    val board by model.openMatBoard.collectAsStateWithLifecycle()
    val failure by model.openMatError.collectAsStateWithLifecycle()
    Column(verticalArrangement = Arrangement.spacedBy(0.dp)) {
        SectionHeading("Open mats in town", "map-pin")
        if (board == null) {
            Column(Modifier.padding(horizontal = 16.dp, vertical = 12.dp)) {
                Text(if (failure != null) failure!! else "Loading open mats…", color = MMColor.textSecondary)
                if (failure != null) TextButton({ model.run { model.loadOpenMats() } }) { Text("Try again") }
            }
        } else {
            val nearby = board!!.live.sortedBy(::nextOpenMatDate)
            if (nearby.isEmpty()) OpenMatsEmptyCard { nav.navigate(OpenMatForm()) }
            else {
                OpenMatList(nearby.take(3), owner) { nav.navigate(OpenMatDetail(it)) }
                Row(Modifier.padding(start = 24.dp, top = 0.dp, bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("Your gym runs one?", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
                    TextButton({ nav.navigate(OpenMatForm()) }, Modifier.heightIn(min = MMSpacing.tapTarget)) { Text("Add an open mat") }
                    Spacer(Modifier.weight(1f))
                    if (nearby.size > 3) TextButton({ nav.navigate(OpenMats) }) { Text("See all ${nearby.size}") }
                }
            }
            board!!.mine.firstOrNull { it.text("status") in setOf("in_review", "sent_back") }?.let { mat ->
                TextButton({ nav.navigate(OpenMatDetail(mat.id)) }, Modifier.padding(horizontal = 16.dp)) { Text(if (mat.text("status") == "sent_back") "Your open mat needs a tweak" else "Your open mat is in review") }
            }
        }
    }
}

@Composable
fun OpenMatsBoardScreen(model: MatMonkeyViewModel, owner: String, nav: NavHostController) {
    val board by model.openMatBoard.collectAsStateWithLifecycle()
    LaunchedEffect(owner) { model.loadOpenMats() }
    ScreenContent("Open mats in town", { nav.popBackStack() }) {
        val nearby = board?.live.orEmpty().sortedBy(::nextOpenMatDate)
        if (nearby.isEmpty()) OpenMatsEmptyCard { nav.navigate(OpenMatForm()) }
        else OpenMatList(nearby, owner) { nav.navigate(OpenMatDetail(it)) }
        if (nearby.isNotEmpty()) MMButton("Add an open mat", { nav.navigate(OpenMatForm()) }, Modifier.fillMaxWidth(), primary = false)
    }
}

@Composable fun OpenMatList(mats: List<JsonObject>, owner: String, open: (String) -> Unit) {
    MMCard(Modifier.padding(horizontal = 16.dp)) {
        mats.forEachIndexed { index, mat ->
            if (index > 0) HorizontalDivider(color = MMColor.ink100)
            val next = nextOpenMatDate(mat)
            val mine = mat.text("created_by") == owner
            Row(Modifier.fillMaxWidth().heightIn(min = 76.dp).clickable { open(mat.id) }, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Column(
                    Modifier.size(width = 52.dp, height = 60.dp).background(MMColor.accentTint, RoundedCornerShape(MMRadius.radiusMd)),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.Center,
                ) {
                    Text(next.dayOfWeek.name.take(3), style = MaterialTheme.typography.labelMedium, color = MMColor.coral700)
                    Text(next.dayOfMonth.toString(), style = MaterialTheme.typography.titleLarge, color = MMColor.coral700)
                }
                Column(Modifier.weight(1f)) {
                    Text(mat.text("title").ifBlank { mat.text("venue") }, style = MaterialTheme.typography.titleSmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text("${openMatClock(mat)} · ${openMatStyle(mat)}", color = MMColor.textSecondary, style = MaterialTheme.typography.bodySmall, maxLines = 1)
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        MMIcon(if (mat.text("occurs_on").isBlank()) "repeat-2" else "calendar", null, Modifier.size(12.dp), MMColor.textTertiary)
                        Text(if (mat.text("occurs_on").isBlank()) "Every ${next.dayOfWeek.name.lowercase().replaceFirstChar { it.uppercase() }}${if (mine) " · You host" else ""}" else "One-off${if (mine) " · You host" else ""}", color = MMColor.textTertiary, style = MaterialTheme.typography.bodySmall, maxLines = 1)
                    }
                }
                if (!mine && mat.flag("me_going")) Surface(shape = CircleShape, color = MMColor.mint100) {
                    Text("Going", Modifier.padding(horizontal = 10.dp, vertical = 6.dp), style = MaterialTheme.typography.labelMedium, color = MMColor.mint700)
                }
            }
        }
    }
}

@Composable
internal fun OpenMatsEmptyCard(add: () -> Unit) {
    MMCard(Modifier.padding(horizontal = 16.dp)) {
        OpenMatsMap()
        Row(Modifier.padding(horizontal = 6.dp, vertical = 2.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Column(Modifier.weight(1f)) {
                Text("Your gym runs one?", style = MaterialTheme.typography.titleSmall)
                Text("Add it. We'll check it and put it on the map.", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
            }
            MMButton("Add", add)
        }
    }
}

@Composable
private fun OpenMatsMap() {
    BoxWithConstraints(
        Modifier.fillMaxWidth().height(116.dp).clip(RoundedCornerShape(16.dp)).background(MMColor.surfaceSunken),
    ) {
        Canvas(Modifier.fillMaxSize()) {
            fun road(start: Offset, end: Offset, width: Float) = drawLine(MMColor.white, start, end, width, StrokeCap.Round)
            road(Offset(-20f, size.height * .28f), Offset(size.width + 20f, size.height * .20f), 18f)
            road(Offset(-20f, size.height * .80f), Offset(size.width + 20f, size.height * .72f), 15f)
            road(Offset(size.width * .24f, -20f), Offset(size.width * .30f, size.height + 20f), 15f)
            road(Offset(size.width * .78f, -20f), Offset(size.width * .73f, size.height + 20f), 18f)
        }
        val points = listOf(.13f to .18f, .84f to .16f, .18f to .70f, .86f to .68f)
        points.forEachIndexed { index, point ->
            MMIcon(
                "map-pin", null,
                Modifier.size(22.dp).offset(x = maxWidth * point.first - 11.dp, y = maxHeight * point.second - 11.dp),
                MMColor.ink900,
            )
            if (index == 1 || index == 3) Box(
                Modifier.size(28.dp).offset(x = maxWidth * point.first - 36.dp, y = maxHeight * point.second - 22.dp)
                    .shadow(2.dp, CircleShape).background(MMColor.white, CircleShape),
                contentAlignment = Alignment.Center,
            ) { MMLogo(Modifier.size(20.dp)) }
        }
        Column(Modifier.align(Alignment.Center), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy((-10).dp)) {
            MMLogo(Modifier.size(48.dp).rotate(4f))
            Text(
                "Add the first one near you",
                Modifier.rotate(-2f).shadow(2.dp, RoundedCornerShape(8.dp)).background(MMColor.white, RoundedCornerShape(8.dp)).padding(horizontal = 12.dp, vertical = 8.dp),
                style = MaterialTheme.typography.labelMedium,
                color = MMColor.textSecondary,
                maxLines = 1,
            )
        }
    }
}

private fun nextOpenMatDate(mat: JsonObject, today: LocalDate = LocalDate.now()): LocalDate {
    mat.text("occurs_on").takeIf(String::isNotBlank)?.let { return runCatching { LocalDate.parse(it) }.getOrDefault(today) }
    val weekday = mat.number("weekday").coerceIn(1, 7)
    val offset = (weekday - today.dayOfWeek.value + 7) % 7
    return today.plusDays(offset.toLong())
}

private fun openMatClock(mat: JsonObject): String = runCatching {
    LocalTime.ofSecondOfDay(mat.number("starts_minute").toLong() * 60).format(java.time.format.DateTimeFormatter.ofPattern("h:mm a"))
}.getOrDefault("")

private fun openMatStyle(mat: JsonObject): String = when (mat.text("style")) { "gi" -> "Gi"; "nogi" -> "No-gi"; else -> "Gi and no-gi" }

@Composable fun OpenMatScreen(model: MatMonkeyViewModel, owner: String, id: String, nav: NavHostController) {
    val board by model.openMatBoard.collectAsStateWithLifecycle()
    val failure by model.openMatError.collectAsStateWithLifecycle()
    val busy by model.busy.collectAsStateWithLifecycle()
    val mat = board?.mat(id)
    var unpublish by rememberSaveable(id) { mutableStateOf(false) }
    var confirmed by rememberSaveable(id) { mutableStateOf(false) }
    var attendees by rememberSaveable(id) { mutableStateOf(false) }
    LaunchedEffect(id, owner) { model.loadOpenMats() }
    ScreenContent("Open mat", { nav.popBackStack() }) {
        if (mat == null) {
            Text(failure ?: if (board == null) "Loading open mat…" else "This open mat is unavailable.")
            TextButton({ model.run { model.loadOpenMats() } }) { Text("Refresh") }
            return@ScreenContent
        }
        Text(mat.text("venue"), style = MaterialTheme.typography.headlineMedium)
        Text(mat.text("city")); Text(mat.openMatSchedule())
        Text(when (mat.text("style")) { "gi" -> "Gi"; "nogi" -> "No-gi"; else -> "Gi and no-gi" })
        Text("Added by ${mat.text("creator_name")}", color = MMColor.textSecondary)
        mat.strings("amenities").forEach { key -> openMatAmenities[key]?.let { (label, icon) ->
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) { MMIcon(icon, null); Text(label) }
        } }
        if (mat.text("note").isNotBlank()) Text(mat.text("note"))
        if (mat.text("status") == "live") {
            val people = (mat["going_people"] as? JsonArray).orEmpty().map { it.jsonObject }
            Row(Modifier.fillMaxWidth().clickable { attendees = true }, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                people.take(4).forEach { person -> OpenMatAvatar(model, person, owner) }
                Text("${mat.number("going_count")} going · See all", Modifier.weight(1f))
            }
            MMButton(if (mat.flag("me_going")) "You're going" else "I'm going", { model.run {
                model.command("set_open_mat_attendance", jsonObject("id" to id, "going" to !mat.flag("me_going")), refresh = false)
                model.loadOpenMats(); confirmed = !mat.flag("me_going")
            } }, Modifier.fillMaxWidth(), enabled = !busy, primary = !mat.flag("me_going"))
            if (mat.text("created_by") == owner) TextButton({ unpublish = true }) { Text("Unpublish open mat", color = MMColor.danger500) }
        } else {
            Text(if (mat.text("status") == "sent_back") "Your open mat needs a tweak" else "Your open mat is in review", style = MaterialTheme.typography.titleLarge)
            if (mat.text("review_note").isNotBlank()) MMCard(color = MMColor.sun100) { Text(mat.text("review_note")) }
            if (mat.text("created_by") == owner && mat.text("status") in setOf("sent_back", "in_review"))
                MMButton("Edit and resend", { nav.navigate(OpenMatForm(id)) }, enabled = !busy)
        }
    }
    if (attendees && mat != null) AlertDialog(onDismissRequest = { attendees = false }, title = { Text("Who's going") },
        text = { Column(Modifier.heightIn(max = 400.dp).verticalScroll(androidx.compose.foundation.rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            (mat["going_people"] as? JsonArray).orEmpty().forEach { row -> val person = row.jsonObject
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    OpenMatAvatar(model, person, owner); Text(person.text("name"))
                }
            }
            if (mat.number("going_count") == 0) Text("Be the first to go.")
        } }, confirmButton = { TextButton({ attendees = false }) { Text("Done") } })
    if (confirmed) AlertDialog(onDismissRequest = { confirmed = false }, title = { Text("You're going") }, text = { Text("See you on the mat.") }, confirmButton = { TextButton({ confirmed = false }) { Text("Got it") } })
    if (unpublish) AlertDialog(onDismissRequest = { unpublish = false }, title = { Text("Unpublish this open mat?") }, text = { Text("It leaves the map. Everyone going will be notified.") },
        confirmButton = { TextButton({ model.run { model.command("unpublish_open_mat", jsonObject("id" to id), refresh = false); model.loadOpenMats(); unpublish = false; nav.popBackStack() } }, enabled = !busy) { Text("Unpublish") } },
        dismissButton = { TextButton({ unpublish = false }) { Text("Keep open mat") } })
}


@Composable fun OpenMatAvatar(model: MatMonkeyViewModel, person: JsonObject, owner: String) {
    if (person.text("avatar_key").isNotBlank()) PrivatePhoto(model, person.text("avatar_key"), "avatars", owner, Modifier.size(40.dp).clip(CircleShape))
    else MMAvatar(person.text("name"), Modifier.size(40.dp))
}

@Composable fun OpenMatEditor(model: MatMonkeyViewModel, owner: String, id: String?, nav: NavHostController) {
    val board by model.openMatBoard.collectAsStateWithLifecycle()
    val mat = id?.let { board?.mat(it) }
    val key = "open-mat:${id ?: "new"}"
    var raw by rememberSaveable(owner, key) { mutableStateOf(wireJson.encodeToString(OpenMatDraft.serializer(), mat?.let(OpenMatDraft::from) ?: OpenMatDraft())) }
    var loaded by remember(owner, key) { mutableStateOf(false) }
    val draft = remember(raw) { wireJson.decodeFromString<OpenMatDraft>(raw) }
    val busy by model.busy.collectAsStateWithLifecycle()
    val context = LocalContext.current
    LaunchedEffect(draft.venue) {
        if (draft.venue.trim().length < 2 || draft.city.isNotBlank()) return@LaunchedEffect
        kotlinx.coroutines.delay(500)
        @Suppress("DEPRECATION")
        val city = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { runCatching { android.location.Geocoder(context).getFromLocationName(draft.venue, 3)?.firstOrNull { !it.locality.isNullOrBlank() }?.locality }.getOrNull() }
        if (city != null && model.owner.value == owner) {
            val current = wireJson.decodeFromString<OpenMatDraft>(raw)
            raw = wireJson.encodeToString(OpenMatDraft.serializer(), current.withResolvedCity(draft.venue, city))
        }
    }
    var sent by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(owner, key) {
        if (id != null && mat == null) model.loadOpenMats()
        model.repository.draft(key)?.let { if (runCatching { wireJson.decodeFromString<OpenMatDraft>(it) }.isSuccess) raw = it }
            ?: id?.let { model.openMatBoard.value?.mat(it)?.let { row -> raw = wireJson.encodeToString(OpenMatDraft.serializer(), OpenMatDraft.from(row)) } }
        loaded = true
    }
    LaunchedEffect(raw, loaded) { if (loaded && model.owner.value == owner) model.repository.saveDraft(key, raw) }
    fun change(next: OpenMatDraft) { if (busy) return; raw = wireJson.encodeToString(OpenMatDraft.serializer(), next.copy(intent = java.util.UUID.randomUUID().toString())) }
    ScreenContent(if (id == null) "Add an open mat" else "Edit open mat", { nav.popBackStack() }) {
        if (!loaded) { Text("Loading your draft…"); return@ScreenContent }
        if (id != null && (mat == null || mat.text("created_by") != owner)) { Text("This open mat cannot be edited."); return@ScreenContent }
        Text("Location", style = MaterialTheme.typography.titleLarge)
        GymSearchField(draft.venue, { change(draft.copy(venue = it)) }, emptyList(), label = "Gym or venue")
        MMInput(draft.city, { change(draft.copy(city = it)) }, "City")
        Text("When", style = MaterialTheme.typography.titleLarge)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            MMChoiceChip(draft.repeats, { change(draft.copy(repeats = true)) }, "Every week")
            MMChoiceChip(!draft.repeats, { change(draft.copy(repeats = false)) }, "One-off")
        }
        if (draft.repeats) {
            var days by remember { mutableStateOf(false) }
            Box {
                TextButton({ days = true }) { Text(DayOfWeek.of(draft.weekday).name.lowercase().replaceFirstChar { it.uppercase() }) }
                MMDropdownMenu(days, { days = false }) {
                    (1..7).forEach { value ->
                        MMMenuItem(
                            DayOfWeek.of(value).name.lowercase().replaceFirstChar { it.uppercase() },
                            { days = false; change(draft.copy(weekday = value)) },
                        )
                    }
                }
            }
        } else SessionCalendar(setOf(draft.date), false, single = true) { change(draft.copy(date = it.single())) }
        SessionTimeChoices(draft.time, !busy) { change(draft.copy(time = it)) }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf("gi" to "Gi", "nogi" to "No-gi", "both" to "Both").forEach { (value, title) -> MMChoiceChip(draft.style == value, { change(draft.copy(style = value)) }, title) }
        }
        Text("At the gym", style = MaterialTheme.typography.titleMedium)
        openMatAmenities.forEach { (value, data) ->
            Row(Modifier.fillMaxWidth().clickable { change(draft.copy(amenities = if (value in draft.amenities) draft.amenities - value else draft.amenities + value)) }, verticalAlignment = Alignment.CenterVertically) {
                MMIcon(data.second, null); Text(data.first, Modifier.weight(1f).padding(start = 12.dp))
                Checkbox(value in draft.amenities, null)
            }
        }
        MMInput(draft.note, { change(draft.copy(note = it)) }, "Anything visitors should know?", singleLine = false)
        val problem = draft.problem()
        if (problem != null) Text(problem, style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
        MMButton("Send for review", { model.run {
            require(draft.problem() == null) { draft.problem().orEmpty() }
            model.command("submit_open_mat", draft.payload(), "open-mat:${draft.intent}", refresh = false)
            model.repository.clearDraft(key); model.loadOpenMats(); sent = true
        } }, Modifier.fillMaxWidth(), enabled = loaded && !busy && problem == null)
    }
    if (sent) AlertDialog(onDismissRequest = { sent = false; nav.popBackStack() }, title = { Text("Sent for review") }, text = { Text("The Mat Monkey team will check your open mat. We'll let you know when it's ready.") }, confirmButton = { TextButton({ sent = false; nav.popBackStack() }) { Text("Got it") } })
}

@Composable fun OpenMatReviewScreen(model: MatMonkeyViewModel, nav: NavHostController) {
    val board by model.openMatBoard.collectAsStateWithLifecycle()
    val busy by model.busy.collectAsStateWithLifecycle()
    var selected by rememberSaveable { mutableStateOf<String?>(null) }
    var note by rememberSaveable { mutableStateOf("") }
    LaunchedEffect(Unit) { model.loadOpenMats() }
    ScreenContent("Open mat review", { nav.popBackStack() }) {
        if (board?.admin != true) { Text("Only Mat Monkey admins can review open mats."); return@ScreenContent }
        board!!.review.forEach { mat -> MMCard {
            Text(mat.text("venue"), style = MaterialTheme.typography.titleLarge)
            Text("${mat.text("city")} · ${mat.openMatSchedule()}"); Text(mat.text("status")); Text(mat.text("note"))
            TextButton({ nav.navigate(OpenMatDetail(mat.id)) }) { Text("View details") }
            TextButton({ selected = mat.id; note = "" }) { Text("Review") }
        } }
    }
    selected?.let { id -> AlertDialog(onDismissRequest = { selected = null }, title = { Text("Review open mat") }, text = { MMInput(note, { note = it }, "Feedback (required to send back)", singleLine = false) },
        confirmButton = { TextButton({ model.run { model.command("review_open_mat", jsonObject("id" to id, "decision" to "approve", "note" to note), refresh = false); model.loadOpenMats(); selected = null } }, enabled = !busy && note.length <= 1000) { Text("Approve") } },
        dismissButton = { TextButton({ model.run { model.command("review_open_mat", jsonObject("id" to id, "decision" to "send_back", "note" to note), refresh = false); model.loadOpenMats(); selected = null } }, enabled = !busy && note.isNotBlank() && note.length <= 1000) { Text("Send back") } }) }
}
