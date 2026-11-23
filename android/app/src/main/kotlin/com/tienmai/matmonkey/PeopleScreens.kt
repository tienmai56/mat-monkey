package com.tienmai.matmonkey

import android.graphics.Bitmap
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.google.zxing.BarcodeFormat
import com.google.zxing.qrcode.QRCodeWriter
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import kotlinx.coroutines.delay
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.TemporalAdjusters

private data class PartnerStreak(
    val id: String,
    val current: Int,
    val best: Int,
    val trainedThisWeek: Boolean,
    val weeks: Set<String>,
)

/** iOS FriendsScreen parity: streaks live here; QR and username search have dedicated routes. */
@Composable
fun FriendsScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, nav: NavHostController) {
    val serverTime = runCatching { Instant.parse(snapshot.server_time) }.getOrDefault(Instant.now())
    val streaks = snapshot.friendIDs(owner).distinct().map { id ->
        val friendship = snapshot.friendships.firstOrNull { setOf(it.text("a"), it.text("b")) == setOf(owner, id) }
        val weeks = friendship?.let { row -> snapshot.credits.filter { it.text("friendship_id") == row.id }.map { it.text("week_start") }.toSet() }.orEmpty()
        val zone = runCatching { ZoneId.of(friendship?.text("timezone").orEmpty()) }.getOrDefault(ZoneId.systemDefault())
        val currentWeek = serverTime.atZone(zone).toLocalDate().with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY)).toString()
        val result = StreakCalculator.calculate(weeks.toList(), zone.id, serverTime)
        PartnerStreak(id, result.current, result.best, currentWeek in weeks, weeks)
    }
    val groups = listOf(
        "New friends" to streaks.filter { it.current == 0 && it.best == 0 },
        "Keep it going" to streaks.filter { it.current > 0 && !it.trainedThisWeek },
        "Trained together this week" to streaks.filter { it.trainedThisWeek },
        "Pick it back up" to streaks.filter { it.current == 0 && it.best > 0 },
    )

    ScreenContent("Friends", { nav.popBackStack() }, action = { MainHeaderActions(snapshot, nav) }, horizontalPadding = 0.dp) {
        Surface(
            onClick = { nav.navigate(AddFriends(scan = true)) },
            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp),
            shape = RoundedCornerShape(24.dp),
            color = MMColor.sun100,
        ) {
            Row(Modifier.padding(start = 18.dp, end = 16.dp, top = 16.dp, bottom = 16.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                Column(Modifier.weight(1f)) {
                    Text("At the gym with someone new?", style = MaterialTheme.typography.titleMedium)
                    Text("Scan their code to follow their activity.", style = MaterialTheme.typography.bodySmall, color = MMColor.ink700)
                }
                Box(Modifier.size(52.dp).rotate(6f).background(MMColor.ink900, RoundedCornerShape(16.dp)), contentAlignment = Alignment.Center) {
                    MMIcon("scan-line", null, Modifier.size(26.dp), MMColor.sun400)
                }
            }
        }
        if (streaks.isEmpty()) {
            Column(Modifier.fillMaxWidth().padding(horizontal = 32.dp, vertical = 42.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Text("Your crew starts here", style = MaterialTheme.typography.titleLarge)
                Text("Scan a training partner's code or search their @username.", Modifier.padding(top = 6.dp), textAlign = TextAlign.Center, color = MMColor.textSecondary)
                Row(Modifier.padding(top = 18.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    MMButton("Search", { nav.navigate(PeopleSearch) }, primary = false)
                    MMButton("Add friends", { nav.navigate(AddFriends()) })
                }
            }
        }
        groups.forEach { (title, people) ->
            if (people.isNotEmpty()) {
                Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 20.dp, top = 22.dp, bottom = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(title, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                    if (title == "Keep it going") Text("Weeks run Mon–Sun", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
                }
                people.forEach { streak -> PartnerStreakCard(snapshot, owner, streak, nav) }
            }
        }
        if (streaks.isNotEmpty()) Text(
            "A streak grows each week you and a friend finish at least one session together.",
            Modifier.fillMaxWidth().padding(horizontal = 40.dp, vertical = 24.dp),
            textAlign = TextAlign.Center,
            style = MaterialTheme.typography.bodySmall,
            color = MMColor.textTertiary,
        )
    }
}

@Composable
private fun PartnerStreakCard(snapshot: SocialSnapshot, owner: String, streak: PartnerStreak, nav: NavHostController) {
    val person = snapshot.person(streak.id)
    val first = person?.text("name").orEmpty().substringBefore(' ').ifBlank { "your partner" }
    val copy = when {
        streak.current == 0 && streak.best == 0 -> "New friend. Train together to start a streak"
        streak.current == 0 -> "Streak ended · best ${streak.best} weeks"
        streak.trainedThisWeek -> if (streak.current == 1) "New streak with $first. Same time next week?" else "This week's locked in. Longest: ${maxOf(streak.best, streak.current)} weeks"
        else -> "Roll together by Sunday to make it ${streak.current + 1}"
    }
    MMCard(Modifier.padding(horizontal = 16.dp, vertical = 6.dp).clickable { nav.navigate(FriendDetail(streak.id)) }) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Row {
                MMAvatar(snapshot.name(owner), Modifier.size(40.dp))
                MMAvatar(snapshot.name(streak.id), Modifier.size(40.dp).offset(x = (-8).dp))
            }
            Column(Modifier.weight(1f)) {
                Text("You + $first", style = MaterialTheme.typography.titleSmall)
                Text(copy, style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
            }
            if (streak.current > 0) Column(horizontalAlignment = Alignment.End) {
                Text(streak.current.toString(), style = MaterialTheme.typography.headlineMedium, color = MMColor.coral700)
                Text(if (streak.current == 1) "WEEK" else "WEEKS", style = MaterialTheme.typography.labelMedium, color = MMColor.textTertiary)
            } else MMButton(if (streak.best > 0) "Start again" else "Invite", { nav.navigate(Create()) }, primary = false)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(5.dp)) {
            repeat(8) { index ->
                val active = index < streak.current.coerceAtMost(8)
                Box(Modifier.size(10.dp).background(if (active) MMColor.coral500 else MMColor.paper3, CircleShape))
            }
        }
        if (streak.current > 0 && !streak.trainedThisWeek) Row(Modifier.fillMaxWidth().background(MMColor.accentTint, RoundedCornerShape(16.dp)).padding(10.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("Make a plan with $first this week", Modifier.weight(1f), style = MaterialTheme.typography.bodySmall, color = MMColor.coral700)
            MMButton("Invite", { nav.navigate(Create()) })
        }
    }
}

/** iOS PeopleSearchScreen parity: local name search plus explicit remote @username lookup. */
@Composable
fun PeopleSearchScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, nav: NavHostController) {
    var query by rememberSaveable { mutableStateOf("") }
    var remote by remember { mutableStateOf(emptyList<JsonObject>()) }
    var searching by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    val busy by model.busy.collectAsStateWithLifecycle()
    val normalized = query.trim().removePrefix("@").lowercase()
    val circleIDs = snapshot.circle.orEmpty().filter { it.strings("mutual").isNotEmpty() }.map { it.id }.toSet()
    val searchableIDs = (snapshot.connectionIDs(owner) + circleIDs).toSet()
    val local = remember(query, snapshot.profiles, searchableIDs) {
        val value = query.trim().removePrefix("@").lowercase()
        if (value.isBlank()) emptyList() else snapshot.profiles.filter { person ->
            person.id in searchableIDs && (
                person.text("name").lowercase().split(Regex("\\s+")).any { it.startsWith(value) } ||
                    person.text("username").lowercase().startsWith(value)
                )
        }.sortedWith(compareByDescending<JsonObject> { it.id in snapshot.connectionIDs(owner) }
            .thenByDescending { person -> snapshot.circle.orEmpty().firstOrNull { it.id == person.id }?.strings("mutual")?.size ?: 0 }
            .thenBy { it.text("name").lowercase() })
    }
    val found = (remote + local).distinctBy { it.id }
    val suggestions = snapshot.circle.orEmpty()
        .filter { it.strings("mutual").isNotEmpty() && it.id !in snapshot.connectionIDs(owner) }
        .sortedWith(compareByDescending<JsonObject> { it.strings("mutual").size }.thenBy { snapshot.name(it.id).lowercase() })
        .mapNotNull { snapshot.person(it.id) }

    LaunchedEffect(normalized, owner) {
        remote = emptyList()
        failed = false
        if (normalized.length < 3 || !normalized.matches(Regex("[a-z0-9_]{3,40}"))) {
            searching = false
            return@LaunchedEffect
        }
        searching = true
        delay(300)
        try {
            remote = model.repository.backend.rpc("search_usernames", jsonObject("query" to normalized)).jsonArray.map { it.jsonObject }
        } catch (cancelled: kotlinx.coroutines.CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            failed = true
        } finally {
            searching = false
        }
    }

    Column(Modifier.fillMaxSize().background(MMColor.bgApp)) {
        Row(
            Modifier.fillMaxWidth().padding(start = 6.dp, end = 16.dp, top = 4.dp, bottom = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            IconButton({ nav.popBackStack() }, Modifier.size(MMSpacing.tapTarget)) {
                MMIcon("chevron-left", "Back")
            }
            OutlinedTextField(
                value = query,
                onValueChange = { query = it },
                modifier = Modifier.weight(1f),
                placeholder = { Text("Search name or @username") },
                leadingIcon = { MMIcon("search", null, Modifier.size(20.dp), MMColor.textTertiary) },
                singleLine = true,
                shape = RoundedCornerShape(MMRadius.radiusMd),
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.None, autoCorrectEnabled = false),
            )
        }
        LazyColumn(Modifier.fillMaxSize()) {
            if (query.isBlank()) {
                item {
                    Column(Modifier.padding(horizontal = 20.dp, vertical = 18.dp)) {
                        Text("Suggested for you", style = MaterialTheme.typography.titleMedium)
                        Text("People who train with your training partners", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
                    }
                }
                if (suggestions.isEmpty()) item {
                    Column(
                        Modifier.fillMaxWidth().padding(horizontal = 32.dp, vertical = 32.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(14.dp),
                    ) {
                        Text(
                            "Suggestions show up once your training partners have rolled with people you haven't met yet.",
                            textAlign = TextAlign.Center,
                            color = MMColor.textSecondary,
                        )
                        MMButton("Share my code", { nav.navigate(AddFriends()) })
                    }
                } else items(suggestions, key = { it.id }) { person ->
                    PersonSearchRow(model, snapshot, owner, person, busy, nav, showsBelt = false)
                }
            } else {
                if (searching) item {
                    Row(Modifier.fillMaxWidth().padding(18.dp), horizontalArrangement = Arrangement.Center) {
                        CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
                        Spacer(Modifier.width(10.dp))
                        Text("Searching usernames…", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
                    }
                }
                if (failed) item {
                    Text("Couldn't search usernames. Try again.", Modifier.fillMaxWidth().padding(24.dp), textAlign = TextAlign.Center, color = MMColor.textSecondary)
                }
                if (!searching && !failed && found.isEmpty()) item {
                    Column(Modifier.fillMaxWidth().padding(horizontal = 32.dp, vertical = 48.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                        Text("No people found", style = MaterialTheme.typography.titleMedium)
                        Text(
                            if (normalized.length >= 3) "Check their @username, or scan their code to follow them."
                            else "Search a name in your circle, or enter at least 3 letters, numbers or underscores from their username.",
                            Modifier.padding(top = 6.dp), textAlign = TextAlign.Center, color = MMColor.textSecondary,
                        )
                    }
                }
                if (found.isNotEmpty()) {
                    item { Text(if (found.size == 1) "1 PERSON" else "${found.size} PEOPLE", Modifier.padding(horizontal = 20.dp, vertical = 14.dp), style = MaterialTheme.typography.labelMedium, color = MMColor.textTertiary) }
                    items(found, key = { it.id }) { person -> PersonSearchRow(model, snapshot, owner, person, busy, nav) }
                }
            }
        }
    }
}

@Composable
private fun PersonSearchRow(
    model: MatMonkeyViewModel,
    snapshot: SocialSnapshot,
    owner: String,
    person: JsonObject,
    busy: Boolean,
    nav: NavHostController,
    showsBelt: Boolean = true,
) {
    val following = person.id in snapshot.connectionIDs(owner)
    val mutual = snapshot.circle.orEmpty().firstOrNull { it.id == person.id }?.strings("mutual").orEmpty()
    Row(
        Modifier.fillMaxWidth().clickable { nav.navigate(FriendDetail(person.id)) }.padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        MMAvatar(person.text("name"), Modifier.size(48.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(person.text("name"), style = MaterialTheme.typography.titleSmall)
                MMMonkey(person.text("monkey"), 18.dp, person.text("monkey_extras"))
            }
            if (person.text("username").isNotBlank()) Text("@${person.text("username")}", style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
            if (showsBelt) Text(
                listOf(person.text("belt").takeIf(String::isNotBlank)?.replaceFirstChar { it.uppercase() }?.plus(" belt"), person.text("gym").takeIf(String::isNotBlank)).filterNotNull().joinToString(" · "),
                style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary, maxLines = 1,
            ) else if (person.text("gym").isNotBlank()) Text(person.text("gym"), style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary, maxLines = 1)
            when {
                following -> Text("Your training partner", style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
                mutual.isNotEmpty() -> Text(
                    if (mutual.size == 1) "1 mutual partner · ${snapshot.name(mutual.first()).substringBefore(' ')}" else "${mutual.size} mutual partners",
                    style = MaterialTheme.typography.bodySmall,
                    color = MMColor.textSecondary,
                )
            }
        }
        MMButton(if (following) "Following" else "Follow", {
            model.run {
                if (following) model.command("set_follow", jsonObject("user_id" to person.id, "follow" to false))
                else model.command("follow_username", jsonObject("username" to person.text("username"), "user_id" to person.id))
            }
        }, enabled = !busy, primary = !following)
    }
    HorizontalDivider(color = MMColor.ink100)
}

/** iOS QRScreen parity: a dedicated My code / Scan flow rather than a mixed partners page. */
@Composable
fun AddFriendsScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, nav: NavHostController, startOnScan: Boolean) {
    val context = androidx.compose.ui.platform.LocalContext.current
    val me = snapshot.person(owner)
    var scan by rememberSaveable { mutableStateOf(startOnScan) }
    var code by rememberSaveable { mutableStateOf("") }
    var invitation by rememberSaveable { mutableStateOf("") }
    val busy by model.busy.collectAsStateWithLifecycle()

    LaunchedEffect(scan, owner) {
        if (!scan && code.isBlank()) {
            runCatching {
                val token = model.command("friend_token", jsonObject(), refresh = false).text("token")
                code = InvitationLinks.make(Invitation("friend", token), BuildConfig.APP_LINK_HOST, BuildConfig.APP_LINKS_ENABLED)
            }
        }
    }

    Column(Modifier.fillMaxSize().background(if (scan) MMColor.ink900 else MMColor.bgApp)) {
        Row(Modifier.fillMaxWidth().heightIn(min = MMSpacing.headerHeight).padding(horizontal = 10.dp), verticalAlignment = Alignment.CenterVertically) {
            IconButton({ nav.popBackStack() }) { MMIcon("x", "Close", tint = if (scan) MMColor.white else MMColor.ink900) }
            Text("Add friends", Modifier.weight(1f), style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center, color = if (scan) MMColor.white else MMColor.ink900)
            Spacer(Modifier.size(MMSpacing.tapTarget))
        }
        MMTabs(listOf("My code", "Scan"), if (scan) 1 else 0, { scan = it == 1 }, Modifier.padding(horizontal = 16.dp))
        if (!scan) {
            val qr = remember(code) { code.takeIf(String::isNotBlank)?.let(::qrBitmap) }
            Column(
                Modifier.fillMaxSize().padding(horizontal = 24.dp, vertical = 28.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Box(Modifier.padding(top = 40.dp)) {
                    Column(
                        Modifier.fillMaxWidth().background(MMColor.coral500, RoundedCornerShape(32.dp)).padding(top = 54.dp, bottom = 26.dp, start = 24.dp, end = 24.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        Text(me?.text("name").orEmpty(), style = MaterialTheme.typography.titleLarge, color = MMColor.white)
                        Text(me?.text("belt").orEmpty().replaceFirstChar { it.uppercase() } + " belt", Modifier.padding(top = 6.dp, bottom = 18.dp), style = MaterialTheme.typography.bodySmall, color = MMColor.white)
                        Box(
                            Modifier.rotate(-2f).background(MMColor.white, RoundedCornerShape(24.dp)).padding(18.dp).size(196.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            if (qr == null) CircularProgressIndicator() else Image(qr.asImageBitmap(), "Your Mat Monkey code", Modifier.fillMaxSize())
                        }
                    }
                    Box(Modifier.align(Alignment.TopCenter).offset(y = (-40).dp).size(80.dp).background(MMColor.bgApp, CircleShape).padding(5.dp), contentAlignment = Alignment.Center) {
                        MMAvatar(me?.text("name").orEmpty(), Modifier.fillMaxSize())
                    }
                }
                Text("Hold this up after class", Modifier.padding(top = 26.dp), style = MaterialTheme.typography.titleLarge)
                Text("When a training partner scans it, you're friends. No requests, no waiting.", Modifier.padding(top = 6.dp), textAlign = TextAlign.Center, color = MMColor.textSecondary)
                MMButton("Scan someone instead", { scan = true }, Modifier.padding(top = 18.dp), primary = false)
                if (code.isNotBlank()) TextButton({ share(context, code) }) { Text("Share my code") }
            }
        } else {
            Column(
                Modifier.fillMaxSize().padding(16.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                Box(
                    Modifier.fillMaxWidth().weight(1f).background(MMColor.ink800, RoundedCornerShape(32.dp)),
                    contentAlignment = Alignment.Center,
                ) {
                    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(18.dp)) {
                        Box(Modifier.size(220.dp), contentAlignment = Alignment.Center) {
                            MMIcon("scan-line", null, Modifier.size(86.dp), MMColor.sun400)
                        }
                        Text("Point at a friend's Mat Monkey code", color = MMColor.white, fontWeight = FontWeight.Bold)
                        MMButton("Open scanner", {
                            val options = com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions.Builder()
                                .setBarcodeFormats(com.google.mlkit.vision.barcode.common.Barcode.FORMAT_QR_CODE).build()
                            com.google.mlkit.vision.codescanner.GmsBarcodeScanning.getClient(context, options).startScan()
                                .addOnSuccessListener { barcode ->
                                    barcode.rawValue?.takeIf { InvitationLinks.parse(it, BuildConfig.APP_LINK_HOST) != null }?.let {
                                        model.receiveLink(it); model.redeemPending(); nav.popBackStack()
                                    } ?: run { model.error.value = "That isn't a Mat Monkey invitation." }
                                }
                                .addOnFailureListener { model.error.value = "The scanner couldn't open. Try again or paste an invitation link." }
                        })
                    }
                }
                MMInput(invitation, { invitation = it }, "Or paste a friend's invitation link")
                MMButton("Open invitation", {
                    model.run {
                        require(InvitationLinks.parse(invitation.trim(), BuildConfig.APP_LINK_HOST) != null) { "Paste a valid Mat Monkey invitation." }
                        model.repository.receiveLink(invitation.trim(), BuildConfig.APP_LINK_HOST)
                        model.repository.redeemPending(BuildConfig.APP_LINK_HOST)
                        nav.popBackStack()
                    }
                }, Modifier.fillMaxWidth(), enabled = invitation.isNotBlank() && !busy, primary = false)
            }
        }
    }
}

private fun qrBitmap(value: String): Bitmap {
    val matrix = QRCodeWriter().encode(value, BarcodeFormat.QR_CODE, 600, 600)
    return Bitmap.createBitmap(600, 600, Bitmap.Config.ARGB_8888).apply {
        val pixels = IntArray(600 * 600) { index ->
            if (matrix[index % 600, index / 600]) android.graphics.Color.rgb(29, 27, 24) else android.graphics.Color.WHITE
        }
        setPixels(pixels, 0, 600, 0, 0, 600, 600)
    }
}
