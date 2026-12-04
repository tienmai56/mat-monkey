package com.tienmai.matmonkey

import android.text.format.DateFormat
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import java.time.LocalDate
import java.time.YearMonth
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle

@Composable
fun ProfileRhythm(snapshot: SocialSnapshot, owner: String, today: LocalDate = LocalDate.now()) {
    val trained = snapshot.trainedDays(owner)
    val firstMonday = CalendarWindow.monday(today).minusWeeks(16)
    val months = remember(firstMonday) {
        (0L..16L).map(firstMonday::plusWeeks).groupBy { YearMonth.from(it) }
    }
    val locale = LocalConfiguration.current.locales[0]
    val dateFormat = remember(locale) {
        DateTimeFormatter.ofPattern(DateFormat.getBestDateTimePattern(locale, "MMMd"), locale)
    }
    val quickLogsAvailable = snapshot.quick_logs != null
    val trainedCount = trained.count { it >= firstMonday.toString() && it <= today.toString() }
    val axisStyle = MaterialTheme.typography.bodySmall.copy(fontSize = 10.sp, lineHeight = 12.sp)
    val captionStyle = MaterialTheme.typography.bodySmall.copy(fontSize = 12.sp)
    val cellSize = with(LocalDensity.current) { maxOf(14.dp, 12.sp.toDp()) }
    val headerHeight = maxOf(16.dp, cellSize)
    val gap = 4.dp
    val shape = RoundedCornerShape(4.dp)
    val axisColor = if (quickLogsAvailable) MMColor.textPrimary else MMColor.textTertiary

    MMCard {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("Your rhythm", Modifier.weight(1f), style = if (quickLogsAvailable) MaterialTheme.typography.titleMedium else MaterialTheme.typography.titleLarge)
            Text("Since ${firstMonday.format(dateFormat)}", style = captionStyle, color = MMColor.textTertiary)
        }
        if (quickLogsAvailable) Text(
            "Quick taps and planned sessions both fill a day. Rest is part of training.",
            style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary,
        )
        Row(horizontalArrangement = Arrangement.spacedBy(if (quickLogsAvailable) gap else 8.dp)) {
            Column(verticalArrangement = Arrangement.spacedBy(gap), horizontalAlignment = Alignment.CenterHorizontally) {
                Spacer(Modifier.height(headerHeight))
                listOf("M", "", "W", "", "F", "", "S").forEach { label ->
                    Box(Modifier.width(if (quickLogsAvailable) 12.dp else 14.dp).height(cellSize), contentAlignment = Alignment.Center) {
                        if (label.isNotEmpty()) Text(label, style = axisStyle, color = axisColor, softWrap = false)
                    }
                }
            }
            Row(
                Modifier.horizontalScroll(rememberScrollState()).semantics {
                    role = Role.Image
                    contentDescription = "Your rhythm, last 17 weeks, $trainedCount trained days. Monday to Sunday, oldest week first. Coral means trained; paper means no entry; outlines are future days."
                },
                horizontalArrangement = Arrangement.spacedBy(gap),
            ) {
                months.forEach { (month, mondays) ->
                    Column(verticalArrangement = Arrangement.spacedBy(gap)) {
                        Box(Modifier.height(headerHeight), contentAlignment = Alignment.CenterStart) {
                            Text(month.month.getDisplayName(TextStyle.SHORT, locale), style = axisStyle, color = axisColor)
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(gap)) {
                            mondays.forEach { monday ->
                                Column(verticalArrangement = Arrangement.spacedBy(gap)) {
                                    for (offset in 0L..6L) {
                                        val day = monday.plusDays(offset)
                                        val fill = when {
                                            day > today -> Modifier.border(1.dp, MMColor.ink900.copy(alpha = .12f), shape)
                                            day.toString() in trained -> Modifier.background(MMColor.accent, shape)
                                            else -> Modifier.background(MMColor.paper3, shape)
                                        }
                                        Spacer(Modifier.size(cellSize).then(fill))
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            val swatchSize = if (quickLogsAvailable) 14.dp else 12.dp
            Spacer(Modifier.size(swatchSize).background(MMColor.accent, shape))
            Text("Trained", style = captionStyle)
            Spacer(Modifier.size(swatchSize).background(MMColor.paper3, shape))
            Text("No entry", style = captionStyle)
        }
    }
}
