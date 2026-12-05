package com.tienmai.matmonkey

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import java.time.*
import java.time.format.DateTimeFormatter

@Composable fun ProfileActivityCalendar(
    snapshot: SocialSnapshot,
    owner: String,
    own: Boolean = true,
    showTitle: Boolean = true,
    emptyText: String = "Your stamps will appear here as you finish sessions.",
    openQuickLog: (String) -> Unit = {},
    openSession: (String) -> Unit = {},
    open: (String) -> Unit,
) {
    val history = remember(snapshot, owner, own) { if (own) snapshot.trainingStampHistory(owner) else snapshot.trainingStampHistory(owner, includeQuickLogs = false) }
    if (showTitle) Text("Activity", style = MaterialTheme.typography.titleLarge)

    var month by rememberSaveable(owner) { mutableStateOf(YearMonth.now().toString()) }
    var picked by rememberSaveable(owner) { mutableStateOf<String?>(null) }
    val calendar = ProfileCalendar(LocalDate.now(), history, YearMonth.parse(month), picked?.let(LocalDate::parse))
    val person = snapshot.person(owner)
    Surface(
        Modifier.fillMaxWidth().semantics { contentDescription = "Training activity calendar" },
        shape = RoundedCornerShape(MMRadius.radiusLg),
        color = MMColor.surfaceCard,
        shadowElevation = 2.dp,
    ) {
        Column(
            Modifier.padding(horizontal = 12.dp).padding(top = 10.dp, bottom = 12.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            IconButton({ month = calendar.page(-1).month.toString(); picked = null }, enabled = calendar.month > calendar.firstMonth) { MMIcon("chevron-left", "Previous month") }
            Text(
                calendar.month.format(DateTimeFormatter.ofPattern(if (calendar.month.year == LocalDate.now().year) "MMMM" else "MMMM yyyy")),
                Modifier.weight(1f),
                style = MaterialTheme.typography.titleLarge,
                textAlign = TextAlign.Center,
            )
            IconButton({ month = calendar.page(1).month.toString(); picked = null }, enabled = calendar.month < YearMonth.now()) { MMIcon("chevron-right", "Next month") }
        }
        Row(Modifier.fillMaxWidth().clearAndSetSemantics {}) {
            listOf("M", "T", "W", "T", "F", "S", "S").forEach { Text(it, Modifier.weight(1f), style = MaterialTheme.typography.bodySmall, textAlign = androidx.compose.ui.text.style.TextAlign.Center) }
        }
        val start = calendar.month.atDay(1)
        val lead = start.dayOfWeek.value - 1
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            (0 until (lead + calendar.month.lengthOfMonth() + 6) / 7).forEach { week ->
                Row(Modifier.fillMaxWidth()) {
                    (0..6).forEach { index ->
                        val number = week * 7 + index - lead + 1
                        val day = if (number in 1..calendar.month.lengthOfMonth()) calendar.month.atDay(number) else null
                        val sessions = calendar.byDay[day].orEmpty()
                        val selected = day == calendar.selected
                        Box(Modifier.weight(1f).heightIn(min = 46.dp), contentAlignment = Alignment.Center) {
                            if (day != null && sessions.isNotEmpty()) {
                                Column(
                                    Modifier.fillMaxWidth()
                                        .clickable { picked = day.toString() }
                                        .clearAndSetSemantics {
                                            contentDescription = "Trained ${day.format(DateTimeFormatter.ofPattern("EEEE, MMMM d"))}, ${sessions.size} ${if (sessions.size == 1) "session" else "sessions"}"
                                            this.selected = selected
                                        },
                                    horizontalAlignment = Alignment.CenterHorizontally,
                                ) {
                                    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                                        Box(
                                            Modifier.size(32.dp)
                                                .background(if (selected) MMColor.sun400 else MMColor.sun100, CircleShape)
                                                .then(if (selected) Modifier.border(2.dp, MMColor.ink900, CircleShape) else Modifier),
                                            contentAlignment = Alignment.Center,
                                        ) {
                                            if (person?.text("monkey").isNullOrBlank()) MMLogo(Modifier.size(24.dp))
                                            else MMMonkey(person!!.text("monkey"), 26.dp, person.text("monkey_extras"))
                                        }
                                        if (sessions.size > 1) Text(
                                            "x${sessions.size}",
                                            Modifier.align(Alignment.TopEnd).background(MMColor.ink900, CircleShape).padding(horizontal = 3.dp),
                                            color = MMColor.surfaceCard,
                                            style = MaterialTheme.typography.labelSmall,
                                        )
                                    }
                                    Text(number.toString(), style = MaterialTheme.typography.bodySmall, color = MMColor.textPrimary)
                                }
                            } else if (day != null) Text(number.toString(), color = if (day > LocalDate.now()) MMColor.textDisabled else MMColor.textTertiary, style = MaterialTheme.typography.bodySmall)
                        }
                    }
                }
            }
        }
        }
    }
    if (own) Row(
        Modifier
            .fillMaxWidth()
            .padding(top = 14.dp)
            .semantics { contentDescription = "Training calendar commentary" },
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.Top,
    ) {
        MMLogo(Modifier.width(36.dp).height(40.dp))
        Surface(
            Modifier.weight(1f),
            shape = RoundedCornerShape(topStart = 4.dp, topEnd = 18.dp, bottomEnd = 18.dp, bottomStart = 18.dp),
            color = MMColor.surfaceCard,
            shadowElevation = 2.dp,
        ) {
            Text(calendar.quip(snapshot::name), Modifier.padding(horizontal = 12.dp, vertical = 10.dp), style = MaterialTheme.typography.bodySmall)
        }
    }
    val selected = calendar.selected
    if (selected != null) {
        Text(
            selected.format(DateTimeFormatter.ofPattern(if (selected.year == LocalDate.now().year) "EEE, MMM d" else "EEE, MMM d, yyyy")),
            Modifier.fillMaxWidth().padding(start = 4.dp, end = 4.dp, top = 18.dp, bottom = 10.dp)
                .semantics { contentDescription = "Selected training day heading" },
            style = MaterialTheme.typography.titleMedium,
        )
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            calendar.byDay[selected].orEmpty().forEach { item ->
                val quickLogID = item.quickLogID
                val sessionID = item.unsharedSessionID
                ProfilePastSessionTicket(snapshot, owner, item) {
                    when {
                        quickLogID != null -> openQuickLog(quickLogID)
                        sessionID != null -> openSession(sessionID)
                        else -> open(item.post.id)
                    }
                }
            }
        }
    } else if (!own) Text(
        if (history.isEmpty()) emptyText else "Nothing logged in ${calendar.month.format(DateTimeFormatter.ofPattern("MMMM"))}.",
        Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 22.dp),
        color = MMColor.textSecondary,
        style = MaterialTheme.typography.bodyMedium,
        textAlign = androidx.compose.ui.text.style.TextAlign.Center,
    )
}

@Composable
private fun ProfilePastSessionTicket(snapshot: SocialSnapshot, owner: String, item: ProfileSession, open: () -> Unit) {
    val post = item.post
    val venue = post.text("venue").ifBlank { post.text("gym") }
    val caption = post.text("caption")
    val ownOrganizer = post.text("author").let { it.isBlank() || it == owner }
    val tint = if (ownOrganizer) MMColor.coral100 else MMColor.mint100
    val ink = if (ownOrganizer) MMColor.coral700 else MMColor.mint700
    Box(Modifier.fillMaxWidth()) {
        Surface(
            Modifier.fillMaxWidth().semantics { contentDescription = "Training history ticket: ${post.text("title")}" }.clickable(onClick = open),
            shape = RoundedCornerShape(MMRadius.radiusLg),
            color = MMColor.surfaceCard,
            shadowElevation = 2.dp,
        ) {
            Row(Modifier.height(IntrinsicSize.Min)) {
                Column(
                    Modifier.width(76.dp).fillMaxHeight().background(tint).padding(vertical = 14.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(2.dp, Alignment.CenterVertically),
                ) {
                    Text(item.day.format(DateTimeFormatter.ofPattern("EEE")).uppercase(), style = MaterialTheme.typography.labelMedium, color = ink)
                    Text(item.day.dayOfMonth.toString(), style = MaterialTheme.typography.headlineMedium, color = ink)
                    Text(item.day.format(DateTimeFormatter.ofPattern("MMM")), style = MaterialTheme.typography.labelMedium, color = ink)
                }
                Canvas(Modifier.width(2.dp).fillMaxHeight().padding(vertical = 10.dp)) {
                    drawLine(
                        color = MMColor.ink200,
                        start = Offset(size.width / 2, 0f),
                        end = Offset(size.width / 2, size.height),
                        strokeWidth = 2.dp.toPx(),
                        pathEffect = PathEffect.dashPathEffect(floatArrayOf(6.dp.toPx(), 4.dp.toPx())),
                    )
                }
                Column(
                    Modifier.weight(1f).padding(start = 16.dp, end = 16.dp, top = 14.dp, bottom = 14.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Text(post.text("title"), style = MaterialTheme.typography.titleSmall)
                    if (venue.isNotBlank()) Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                        MMIcon("map-pin", null, Modifier.size(14.dp), tint = MMColor.textTertiary)
                        Text(venue, style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary, maxLines = 1)
                    }
                    if (caption.isNotBlank()) Text(caption, style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary, maxLines = 2)
                    Row(Modifier.padding(top = 2.dp), verticalAlignment = Alignment.CenterVertically) {
                        if (item.partners.isNotEmpty()) Row(horizontalArrangement = Arrangement.spacedBy((-6).dp)) {
                            item.partners.take(3).forEach { partner -> MMAvatar(snapshot.name(partner), Modifier.size(24.dp).border(2.dp, MMColor.white, CircleShape)) }
                        }
                        Spacer(Modifier.weight(1f))
                        if (snapshot.gallery(post, post = true).isNotEmpty()) MMIcon("image", "Has training photo", Modifier.size(14.dp), tint = MMColor.textTertiary)
                    }
                }
            }
        }
        Box(Modifier.align(Alignment.TopStart).offset(x = 69.dp, y = (-8).dp).size(16.dp).background(MMColor.bgApp, CircleShape))
        Box(Modifier.align(Alignment.BottomStart).offset(x = 69.dp, y = 8.dp).size(16.dp).background(MMColor.bgApp, CircleShape))
    }
}
