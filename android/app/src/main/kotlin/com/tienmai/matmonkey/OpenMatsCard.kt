package com.tienmai.matmonkey

import androidx.compose.foundation.clickable
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.BorderStroke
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
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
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
                model.loadOpenMats()
            } }, Modifier.fillMaxWidth(), enabled = !busy, primary = !mat.flag("me_going"))
            if (mat.text("created_by") == owner) TextButton({ unpublish = true }) { Text("Unpublish open mat", color = MMColor.danger500) }
        } else {
            Text(if (mat.text("status") == "sent_back") "Your open mat needs a tweak" else "Your open mat is in review", style = MaterialTheme.typography.titleLarge)
            if (mat.text("review_note").isNotBlank()) MMCard(color = MMColor.sun100) { Text(mat.text("review_note")) }
            if (mat.text("created_by") == owner && mat.text("status") in setOf("sent_back", "in_review"))
                MMButton("Edit and resend", { nav.navigate(OpenMatForm(id)) }, enabled = !busy)
        }
    }
    if (attendees && mat != null) MMSheet(onDismissRequest = { attendees = false }) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp).padding(bottom = 34.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            MMDialogHeader("Who's coming", "${mat.number("going_count")} ${if (mat.number("going_count") == 1) "person" else "people"} going", { attendees = false })
            Column(Modifier.heightIn(max = 400.dp).verticalScroll(androidx.compose.foundation.rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            (mat["going_people"] as? JsonArray).orEmpty().forEach { row -> val person = row.jsonObject
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    OpenMatAvatar(model, person, owner); Text(person.text("name"))
                }
            }
                if (mat.number("going_count") == 0) Text("Be the first to join.", color = MMColor.textSecondary)
            }
        }
    }
    if (unpublish && mat != null) {
        val others = mat.number("going_count") - if (mat.flag("me_going")) 1 else 0
        MMConfirmationSheet(
            title = "Unpublish ${mat.text("title").ifBlank { "this open mat" }}?",
            message = when {
                others < 1 -> "It comes off the map for everyone."
                others == 1 -> "It comes off the map, and the 1 person going gets a notification."
                else -> "It comes off the map, and the $others people going get a notification."
            },
            confirmTitle = "Unpublish",
            dismissTitle = "Keep it",
            onConfirm = {
                model.run(onSuccess = {
                    unpublish = false
                    model.message.value = "Unpublished. It's off the map."
                    nav.popBackStack()
                }) {
                    model.command("unpublish_open_mat", jsonObject("id" to id), refresh = false)
                    model.loadOpenMats()
                }
            },
            onDismissRequest = { if (!busy) unpublish = false },
            confirmEnabled = !busy,
        )
    }
}


@Composable fun OpenMatAvatar(model: MatMonkeyViewModel, person: JsonObject, owner: String) {
    if (person.text("avatar_key").isNotBlank()) PrivatePhoto(model, person.text("avatar_key"), "avatars", owner, Modifier.size(40.dp).clip(CircleShape))
    else MMAvatar(person.text("name"), Modifier.size(40.dp))
}

@Composable fun OpenMatEditor(model: MatMonkeyViewModel, owner: String, id: String?, nav: NavHostController) {
    val board by model.openMatBoard.collectAsStateWithLifecycle()
    val snapshot by model.snapshot.collectAsStateWithLifecycle()
    val mat = id?.let { board?.mat(it) }
    val key = "open-mat:${id ?: "new"}"
    var raw by rememberSaveable(owner, key) { mutableStateOf(wireJson.encodeToString(OpenMatDraft.serializer(), OpenMatDraft())) }
    var loaded by remember(owner, key) { mutableStateOf(false) }
    var cityVenue by rememberSaveable(owner, key) { mutableStateOf<String?>(null) }
    var pickedPlaceTitle by rememberSaveable(owner, key) { mutableStateOf<String?>(null) }
    var pickedPlaceQuery by rememberSaveable(owner, key) { mutableStateOf<String?>(null) }
    var findingCity by rememberSaveable(owner, key) { mutableStateOf(false) }
    val draft = remember(raw) { wireJson.decodeFromString<OpenMatDraft>(raw) }
    val busy by model.busy.collectAsStateWithLifecycle()
    val context = LocalContext.current
    var sent by rememberSaveable { mutableStateOf(false) }
    var showingFeedback by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(owner, key) {
        if (model.openMatBoard.value == null || (id != null && model.openMatBoard.value?.mat(id) == null)) model.loadOpenMats()
        val saved = model.repository.draft(key)?.let { runCatching { wireJson.decodeFromString<OpenMatDraft>(it) }.getOrNull() }
        val initial = saved ?: id?.let { value -> model.openMatBoard.value?.mat(value)?.let(OpenMatDraft::from) } ?: run {
            val gym = model.snapshot.value?.person(owner)?.text("gym").orEmpty()
            OpenMatDraft(venue = gym, city = model.openMatBoard.value?.home_city.orEmpty())
        }
        raw = wireJson.encodeToString(OpenMatDraft.serializer(), initial)
        cityVenue = initial.venue.takeIf { initial.city.isNotBlank() }
        loaded = true
    }
    LaunchedEffect(raw, loaded) { if (loaded && model.owner.value == owner) model.repository.saveDraft(key, raw) }
    fun change(next: OpenMatDraft) { if (busy) return; raw = wireJson.encodeToString(OpenMatDraft.serializer(), next.copy(intent = java.util.UUID.randomUUID().toString())) }
    val locked = mat?.text("status")?.let { it in setOf("live", "archived") } == true
    LaunchedEffect(draft.venue, loaded, locked, pickedPlaceQuery) {
        val venue = draft.venue.trim()
        if (!loaded || locked || venue == cityVenue?.trim()) { findingCity = false; return@LaunchedEffect }
        if (venue.length < 2) { findingCity = false; return@LaunchedEffect }
        findingCity = true
        try {
            kotlinx.coroutines.delay(500)
            val query = pickedPlaceQuery?.takeIf { pickedPlaceTitle == venue && it.isNotBlank() } ?: venue
            @Suppress("DEPRECATION")
            val city = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
                runCatching { android.location.Geocoder(context).getFromLocationName(query, 3)?.firstOrNull { !it.locality.isNullOrBlank() }?.locality }.getOrNull()
            }
            if (model.owner.value == owner) {
                val current = wireJson.decodeFromString<OpenMatDraft>(raw)
                if (current.venue.trim() == venue) {
                    raw = wireJson.encodeToString(OpenMatDraft.serializer(), current.copy(city = city.orEmpty(), intent = java.util.UUID.randomUUID().toString()))
                    cityVenue = venue
                }
            }
        } finally {
            findingCity = false
        }
    }
    val editable = loaded && !busy && !locked && !sent
    val cityLine = when {
        draft.venue.isBlank() -> null
        findingCity -> "Finding the gym on the map…"
        draft.city.isBlank() -> "We couldn't place this gym. Pick it from the suggestions."
        else -> "In ${draft.city}. Once it's live, members whose home gym is in ${draft.city} can see it and join."
    }
    val problem = draft.problem()
    val canShowForm = id == null || (mat != null && mat.text("created_by") == owner)
    ScreenContent(
        if (id == null) "Add an open mat" else "Fix your open mat",
        { nav.popBackStack() },
        footer = {
            if (loaded && canShowForm) OpenMatFormFooter(
                problem = problem,
                editing = id != null,
                sentBack = mat?.text("status") == "sent_back",
                busy = busy,
                locked = locked,
                findingCity = findingCity,
                sent = sent,
                viewFeedback = { showingFeedback = true },
                submit = { model.run {
                    require(draft.problem() == null) { draft.problem().orEmpty() }
                    model.command("submit_open_mat", draft.payload(), "open-mat:${draft.intent}", refresh = false)
                    model.repository.clearDraft(key)
                    model.loadOpenMats()
                    sent = true
                } },
            )
        },
        horizontalPadding = 0.dp,
        navigationIcon = "x",
        navigationLabel = "Close",
        navigationEnabled = !busy,
        centerTitle = true,
    ) {
        if (!loaded) { Text("Loading your draft…"); return@ScreenContent }
        if (!canShowForm) { Text("This open mat cannot be edited.", Modifier.padding(MMSpacing.gutterScreen)); return@ScreenContent }
        OpenMatFormContent(
            draft = draft,
            enabled = editable,
            cityLine = cityLine,
            knownGyms = snapshot?.profiles.orEmpty().map { it.text("gym") }.filter(String::isNotBlank).distinct(),
            change = ::change,
            changeVenue = { value ->
                if (value != draft.venue) {
                    if (value != pickedPlaceTitle) { pickedPlaceTitle = null; pickedPlaceQuery = null }
                    findingCity = value.trim().length >= 2
                    change(draft.copy(venue = value, city = ""))
                }
            },
            pickedVenue = { place ->
                pickedPlaceTitle = place.title
                pickedPlaceQuery = listOf(place.title, place.subtitle).filter(String::isNotBlank).joinToString(", ")
            },
        )
    }
    fun finishConfirmation() { sent = false; nav.popBackStack() }
    if (sent) MMModalDialog(
        title = if (id == null) "Sent for review" else "Sent again for review",
        description = "It usually takes less than 2 hours to approve. You'll get a notification once it's published.",
        onDismissRequest = ::finishConfirmation,
    ) {
        MMDialogAction("Done", ::finishConfirmation, Modifier.weight(1f), MMDialogActionStyle.Primary)
    }
    if (showingFeedback && mat != null) OpenMatFeedbackSheet(mat.text("review_note")) { showingFeedback = false }
}

private val openMatStartTimes = listOf("10:00", "11:00", "14:00", "17:00")

@Composable
internal fun OpenMatFormContent(
    draft: OpenMatDraft,
    enabled: Boolean,
    cityLine: String?,
    knownGyms: List<String>,
    change: (OpenMatDraft) -> Unit,
    changeVenue: (String) -> Unit,
    pickedVenue: (GymSuggestion) -> Unit,
) {
    Column(Modifier.fillMaxWidth()) {
        OpenMatFormSection("Location") {
            GymSearchField(
                draft.venue,
                changeVenue,
                knownGyms,
                label = "Gym or venue",
                formStyle = true,
                enabled = enabled,
                onPick = pickedVenue,
            )
            if (cityLine != null) Row(
                Modifier.padding(top = 8.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalAlignment = Alignment.Top,
            ) {
                MMIcon("globe", null, Modifier.size(14.dp).padding(top = 1.dp), MMColor.textTertiary)
                Text(cityLine, Modifier.weight(1f), style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
            }
        }
        OpenMatFormSection("When") {
            MMTabs(listOf("Weekly", "One-off"), if (draft.repeats) 0 else 1, {
                change(draft.copy(repeats = it == 0))
            }, enabled = enabled)
            Spacer(Modifier.height(14.dp))
            if (draft.repeats) OpenMatWeekdays(draft.weekday, enabled) { change(draft.copy(weekday = it)) }
            else SessionCalendar(setOf(draft.date), false, enabled = enabled, single = true) { selected ->
                selected.singleOrNull()?.let { change(draft.copy(date = it)) }
            }
            Spacer(Modifier.height(12.dp))
            SessionTimeChoices(draft.time, enabled, presets = openMatStartTimes) { change(draft.copy(time = it)) }
        }
        OpenMatFormSection("Style") {
            val styles = listOf("gi", "nogi", "both")
            MMTabs(listOf("Gi", "No-gi", "Both"), styles.indexOf(draft.style).coerceAtLeast(0), {
                change(draft.copy(style = styles[it]))
            }, enabled = enabled)
        }
        OpenMatFormSection("What's available", if (draft.amenities.isEmpty()) "Optional" else "${draft.amenities.size} picked") {
            OpenMatAmenityGrid(draft.amenities, enabled) { value ->
                change(draft.copy(amenities = if (value in draft.amenities) draft.amenities - value else draft.amenities + value))
            }
        }
        OpenMatFormSection("Description", "Optional") {
            MMFormInput(
                draft.note,
                { change(draft.copy(note = it)) },
                "Mat fee, where to park, where to sign in",
                enabled = enabled,
                singleLine = false,
                rows = 3,
                accessibilityLabel = "Open mat description",
            )
        }
        Spacer(Modifier.height(MMSpacing.space8))
    }
}

@Composable
private fun OpenMatFormSection(label: String, hint: String? = null, content: @Composable ColumnScope.() -> Unit) {
    Column(
        Modifier.fillMaxWidth().padding(horizontal = MMSpacing.gutterScreen).padding(top = 22.dp),
    ) {
        Row(Modifier.fillMaxWidth().padding(bottom = 10.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(label, Modifier.weight(1f), style = MaterialTheme.typography.titleSmall, color = MMColor.ink900)
            if (hint != null) Text(
                hint,
                style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.SemiBold),
                color = MMColor.textTertiary,
            )
        }
        content()
    }
}

@Composable
private fun OpenMatWeekdays(weekday: Int, enabled: Boolean, select: (Int) -> Unit) {
    val letters = listOf("M", "T", "W", "T", "F", "S", "S")
    Row(Modifier.fillMaxWidth()) {
        letters.forEachIndexed { index, letter ->
            val day = index + 1
            val on = weekday == day
            Box(Modifier.weight(1f).heightIn(min = MMSpacing.tapTarget), contentAlignment = Alignment.Center) {
                Surface(
                    onClick = { select(day) },
                    modifier = Modifier.size(40.dp).semantics {
                        selected = on
                        contentDescription = "Every ${DayOfWeek.of(day).name.lowercase().replaceFirstChar(Char::uppercase)}"
                    },
                    enabled = enabled,
                    shape = CircleShape,
                    color = if (on) MMColor.ink900 else MMColor.bgApp,
                    border = if (on) null else BorderStroke(1.5.dp, MMColor.ink900.copy(alpha = .12f)),
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        Text(
                            letter,
                            style = MaterialTheme.typography.bodyMedium.copy(fontWeight = if (on) FontWeight.SemiBold else FontWeight.Normal),
                            color = if (on) MMColor.paper else if (enabled) MMColor.textPrimary else MMColor.textDisabled,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun OpenMatAmenityGrid(picked: Set<String>, enabled: Boolean, toggle: (String) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(MMSpacing.space4)) {
        openMatAmenities.entries.chunked(4).forEach { row ->
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(MMSpacing.space4)) {
                row.forEach { (value, data) ->
                    OpenMatAmenityTile(value, data.first, data.second, value in picked, enabled, toggle, Modifier.weight(1f))
                }
                repeat(4 - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

@Composable
private fun OpenMatAmenityTile(
    value: String,
    label: String,
    icon: String,
    picked: Boolean,
    enabled: Boolean,
    toggle: (String) -> Unit,
    modifier: Modifier = Modifier,
) {
    Surface(
        onClick = { toggle(value) },
        modifier = modifier.heightIn(min = 84.dp).semantics {
            selected = picked
            contentDescription = label
        },
        enabled = enabled,
        shape = RoundedCornerShape(MMRadius.radiusMd),
        color = if (picked) MMColor.ink900 else MMColor.white,
        border = if (picked) null else BorderStroke(1.5.dp, MMColor.ink900.copy(alpha = .12f)),
    ) {
        Column(
            Modifier.padding(horizontal = 4.dp, vertical = 10.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center,
        ) {
            MMIcon(icon, null, Modifier.size(24.dp), if (picked) MMColor.paper else MMColor.ink900)
            Spacer(Modifier.height(8.dp))
            Text(
                label,
                style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.SemiBold),
                color = if (picked) MMColor.paper else if (enabled) MMColor.textPrimary else MMColor.textDisabled,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
internal fun OpenMatFormFooter(
    problem: String?,
    editing: Boolean,
    sentBack: Boolean,
    busy: Boolean,
    locked: Boolean,
    findingCity: Boolean,
    sent: Boolean,
    viewFeedback: () -> Unit,
    submit: () -> Unit,
) {
    val note = when {
        locked -> "This open mat is already on the map."
        findingCity -> "Finding the gym on the map…"
        problem != null -> problem
        else -> "We check every open mat before it goes on the map."
    }
    Surface(color = MMColor.bgApp) {
        Column(
            Modifier.fillMaxWidth().padding(horizontal = MMSpacing.gutterScreen, vertical = 10.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            if (sentBack) TextButton(
                onClick = viewFeedback,
                modifier = Modifier.align(Alignment.Start).heightIn(min = MMSpacing.tapTarget),
                enabled = !busy && !sent,
                contentPadding = PaddingValues(horizontal = 4.dp),
            ) { Text("View feedback") }
            Text(note, Modifier.fillMaxWidth(), style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
            MMButton(
                if (busy) "Sending…" else if (editing) "Resend for review" else "Send for review",
                submit,
                Modifier.fillMaxWidth().heightIn(min = 56.dp),
                enabled = problem == null && !busy && !locked && !findingCity && !sent,
                iconLeft = "send",
            )
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun OpenMatFeedbackSheet(note: String, dismiss: () -> Unit) {
    MMSheet(onDismissRequest = dismiss) {
        Column(Modifier.fillMaxWidth().padding(bottom = MMSpacing.space8)) {
            Row(
                Modifier.fillMaxWidth().heightIn(min = MMSpacing.headerHeight).padding(horizontal = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                IconButton(dismiss) { MMIcon("x", "Close") }
                Text("Review feedback", Modifier.weight(1f), style = MaterialTheme.typography.titleMedium, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
                Spacer(Modifier.size(MMSpacing.tapTarget))
            }
            MMCard(Modifier.padding(MMSpacing.space6)) {
                Row(horizontalArrangement = Arrangement.spacedBy(MMSpacing.space5), verticalAlignment = Alignment.Top) {
                    MMLogo(Modifier.size(MMSpacing.tapTarget))
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text("Mat Monkey team · Reviewer", style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.Bold), color = MMColor.textSecondary)
                        Text(
                            note.ifBlank { "Please check your open mat details before sending it back for review." },
                            style = MaterialTheme.typography.bodyMedium,
                            color = MMColor.textPrimary,
                        )
                    }
                }
            }
        }
    }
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
    selected?.let { id ->
        MMSheet(onDismissRequest = { if (!busy) selected = null }) {
            Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp).padding(bottom = 34.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                MMDialogHeader("Review open mat", onClose = { if (!busy) selected = null })
                MMInput(note, { note = it }, "Feedback (required to send back)", singleLine = false)
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    MMDialogAction("Send back", {
                        model.run(onSuccess = { selected = null }) {
                            model.command("review_open_mat", jsonObject("id" to id, "decision" to "send_back", "note" to note), refresh = false)
                            model.loadOpenMats()
                        }
                    }, Modifier.weight(1f), enabled = !busy && note.isNotBlank() && note.length <= 1000)
                    MMDialogAction("Approve", {
                        model.run(onSuccess = { selected = null }) {
                            model.command("review_open_mat", jsonObject("id" to id, "decision" to "approve", "note" to note), refresh = false)
                            model.loadOpenMats()
                        }
                    }, Modifier.weight(1f), MMDialogActionStyle.Primary, !busy && note.length <= 1000)
                }
            }
        }
    }
}
