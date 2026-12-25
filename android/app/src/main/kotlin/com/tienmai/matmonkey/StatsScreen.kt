package com.tienmai.matmonkey

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import androidx.compose.foundation.clickable
import androidx.compose.foundation.border
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.tienmai.matmonkey.design.MMAvatar
import com.tienmai.matmonkey.design.MMBelt
import com.tienmai.matmonkey.design.MMBeltColor
import com.tienmai.matmonkey.design.MMColor
import com.tienmai.matmonkey.design.MMIcon
import com.tienmai.matmonkey.design.MMSectionTab
import com.tienmai.matmonkey.design.MMSectionTabs
import com.tienmai.matmonkey.design.MMSpacing
import com.tienmai.matmonkey.design.MonoFont
import com.tienmai.matmonkey.model.CalendarWindow
import com.tienmai.matmonkey.model.SocialSnapshot
import com.tienmai.matmonkey.model.gallery
import com.tienmai.matmonkey.model.id
import com.tienmai.matmonkey.model.number
import com.tienmai.matmonkey.model.periodTrends
import com.tienmai.matmonkey.model.profileHistory
import com.tienmai.matmonkey.model.text
import com.tienmai.matmonkey.model.trainedDays
import java.time.LocalDate
import java.time.YearMonth
import java.time.format.DateTimeFormatter

@Composable
fun StatsScreen(
    model: MatMonkeyViewModel,
    snapshot: SocialSnapshot,
    owner: String,
    nav: NavHostController,
    section: Int,
    onSection: (Int) -> Unit,
) {
    val today = rememberStatsDay()
    var monthly by rememberSaveable(owner, section) { mutableStateOf(false) }
    val trends = if (section == 0) {
        val stored by model.techniques.collectAsStateWithLifecycle()
        val logs = snapshot.quick_logs.orEmpty()
        remember(owner, stored.hitsByID, logs, today, monthly) { stored.periodTrends(logs, today, monthly) }
    } else emptyList()

    Column(Modifier.fillMaxSize()) {
        TopLevelHeader("Stats", showMark = false) {
            HeaderIconButton("settings", "Settings", filled = true) { nav.navigate(Settings) }
        }
        LazyColumn(
            modifier = Modifier.fillMaxSize().imePadding(),
            contentPadding = PaddingValues(bottom = MMSpacing.space8),
            verticalArrangement = Arrangement.spacedBy(MMSpacing.space6),
        ) {
            item(key = "profile") {
                StatsProfileHeader(
                    snapshot = snapshot,
                    owner = owner,
                    onEditMonkey = { nav.navigate(EditMonkey) },
                    onFriends = { nav.navigate(Friends) },
                )
            }
            item(key = "sections") {
                MMSectionTabs(
                    items = listOf(
                        MMSectionTab("Progress", "chart-column"),
                        MMSectionTab("Activity", "activity"),
                        MMSectionTab("Gallery", "images"),
                    ),
                    selectedIndex = section,
                    onSelect = onSection,
                )
            }
            when (section) {
                1 -> item(key = "activity") {
                    Column(Modifier.padding(horizontal = MMSpacing.gutterScreen)) {
                        ProfileActivityCalendar(snapshot, owner) { nav.navigate(PostDetail(it)) }
                    }
                }
                2 -> item(key = "gallery") {
                    StatsGallery(model, snapshot, owner) { nav.navigate(PostDetail(it)) }
                }
                else -> {
                    item(key = "rhythm") {
                        Column(Modifier.padding(horizontal = MMSpacing.gutterScreen)) {
                            ProfileRhythm(snapshot, owner)
                        }
                    }
                    techniqueStats(trends, today, monthly, snapshot.quick_logs != null,
                        onPeriodChange = { monthly = it },
                        onLogHits = { model.techniqueLog.value = NEW_TECHNIQUE_LOG })
                }
            }
        }
    }
}

@Composable
private fun rememberStatsDay(): LocalDate {
    val context = LocalContext.current
    var day by remember { mutableStateOf(LocalDate.now()) }
    DisposableEffect(context) {
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) { day = LocalDate.now() }
        }
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_DATE_CHANGED)
            addAction(Intent.ACTION_TIME_CHANGED)
            addAction(Intent.ACTION_TIMEZONE_CHANGED)
        }
        ContextCompat.registerReceiver(context, receiver, filter, ContextCompat.RECEIVER_NOT_EXPORTED)
        day = LocalDate.now()
        onDispose { context.unregisterReceiver(receiver) }
    }
    return day
}

@Composable
internal fun StatsProfileHeader(
    snapshot: SocialSnapshot,
    owner: String,
    onEditMonkey: () -> Unit,
    onFriends: () -> Unit,
) {
    val me = snapshot.person(owner) ?: return
    val trained = snapshot.trainedDays(owner).mapNotNull { runCatching { LocalDate.parse(it) }.getOrNull() }.toSet()
    val monday = CalendarWindow.monday(LocalDate.now())
    var streak = if ((0L..6L).any { monday.plusDays(it) in trained }) 1 else 0
    var cursor = monday.minusWeeks(1)
    while ((0L..6L).any { cursor.plusDays(it) in trained }) {
        streak++
        cursor = cursor.minusWeeks(1)
    }
    val sessions = snapshot.profileHistory(owner).size + snapshot.quick_logs.orEmpty().size
    val partners = snapshot.connectionIDs(owner)

    Column(
        Modifier.fillMaxWidth().padding(horizontal = MMSpacing.gutterScreen, vertical = 4.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(MMSpacing.space6), verticalAlignment = Alignment.CenterVertically) {
            Box(
                Modifier.size(80.dp).border(3.dp, MMBeltColor(me.text("belt")), CircleShape).padding(3.dp),
                contentAlignment = Alignment.Center,
            ) { MMAvatar(me.text("name"), Modifier.fillMaxSize()) }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                MemberName(me, large = true, editMonkey = onEditMonkey)
                if (me.text("username").isNotBlank()) {
                    Text("@${me.text("username")}", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary, fontFamily = MonoFont)
                }
                if (me.text("gym").isNotBlank()) {
                    Text(me.text("gym"), style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
                }
                MMBelt(me.text("belt"), me.number("stripes"))
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(MMSpacing.space4), verticalAlignment = Alignment.CenterVertically) {
            MMIcon("flame", null, Modifier.size(20.dp), tint = if (streak > 0) MMColor.flame500 else MMColor.ink300)
            Text(
                if (streak > 0) "$streak-week streak" else "No streak yet",
                style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.Bold),
            )
            Text("·", color = MMColor.textTertiary)
            Text("$sessions ${if (sessions == 1) "session" else "sessions"}", color = MMColor.textSecondary)
        }
        Row(
            Modifier.fillMaxWidth().clickable(onClick = onFriends),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (partners.isEmpty()) {
                Box(
                    Modifier.size(34.dp).background(MMColor.paper2, CircleShape),
                    contentAlignment = Alignment.Center,
                ) { MMIcon("user-plus", null, Modifier.size(20.dp), tint = MMColor.ink700) }
                Text("Add your first training partner", style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold))
            } else {
                Row(horizontalArrangement = Arrangement.spacedBy((-8).dp)) {
                    partners.take(3).forEach { MMAvatar(snapshot.name(it), Modifier.size(30.dp)) }
                }
                Text(
                    if (partners.size == 1) "1 training partner" else "${partners.size} training partners",
                    style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold),
                )
            }
            Spacer(Modifier.weight(1f))
            MMIcon("chevron-right", "Open training partners", Modifier.size(18.dp), tint = MMColor.ink500)
        }
    }
}

@Composable
private fun StatsGallery(
    model: MatMonkeyViewModel,
    snapshot: SocialSnapshot,
    owner: String,
    open: (String) -> Unit,
) {
    val formatter = DateTimeFormatter.ofPattern("MMMM yyyy")
    val photos = snapshot.profileHistory(owner).mapNotNull { session ->
        snapshot.gallery(session.post, post = true).firstOrNull()?.let { Triple(session.day, session.post.id, it) }
    }
    Column(Modifier.fillMaxWidth()) {
        if (photos.isEmpty()) {
            Text(
                "Photos from your sessions collect here. Add one when you finish a session.",
                Modifier.fillMaxWidth().padding(horizontal = 32.dp, vertical = 40.dp),
                style = MaterialTheme.typography.bodyMedium,
                color = MMColor.textSecondary,
                textAlign = androidx.compose.ui.text.style.TextAlign.Center,
            )
        }
        photos.groupBy { YearMonth.from(it.first) }.toSortedMap(compareByDescending { it }).forEach { (month, group) ->
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(month.format(formatter), Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                Text("${group.size} ${if (group.size == 1) "photo" else "photos"}", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
            }
            group.chunked(3).forEach { row ->
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                    row.forEach { (_, postID, media) ->
                        Box(
                            Modifier.weight(1f).aspectRatio(1f).clip(RoundedCornerShape(2.dp)).clickable { open(postID) },
                        ) { PrivatePhoto(model, media.text("object_key"), owner = owner, modifier = Modifier.fillMaxSize()) }
                    }
                    repeat(3 - row.size) { Spacer(Modifier.weight(1f).aspectRatio(1f)) }
                }
            }
        }
    }
}
