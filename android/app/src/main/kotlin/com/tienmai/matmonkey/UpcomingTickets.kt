package com.tienmai.matmonkey

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.dp
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject

/** Native pager keeps stable session IDs and yields vertical drags to the feed. */
@Composable fun UpcomingTickets(plans: List<JsonObject>, snapshot: SocialSnapshot, open: (String) -> Unit) {
    if (plans.isEmpty()) return
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text("Coming up", style = MaterialTheme.typography.titleMedium)
        if (plans.size == 1) { SessionTicket(plans.single(), snapshot) { open(plans.single().id) }; return@Column }
        val pager = rememberPagerState(pageCount = { plans.size })
        val scope = rememberCoroutineScope()
        fun move(delta: Int) { scope.launch {
            val next = (pager.currentPage + delta + plans.size) % plans.size
            if (kotlin.math.abs(next - pager.currentPage) > 1) pager.scrollToPage(next) else pager.animateScrollToPage(next)
        } }
        val peeks = minOf(2, plans.size - 1)
        Box(Modifier.padding(bottom = (peeks * 10).dp).semantics {
            contentDescription = "Coming up, session ${pager.currentPage + 1} of ${plans.size}"
            customActions = listOf(CustomAccessibilityAction("Next session") { move(1); true }, CustomAccessibilityAction("Previous session") { move(-1); true })
        }) {
            (peeks downTo 1).forEach { depth ->
                val shape = RoundedCornerShape(24.dp)
                Row(Modifier.matchParentSize().offset(y = (depth * 10).dp).graphicsLayer { scaleX = 1f - 0.05f * depth; scaleY = 1f - 0.05f * depth }
                    .shadow(2.dp, shape).clip(shape).background(MMColor.white).clearAndSetSemantics {}) {
                    Box(Modifier.width(84.dp).fillMaxHeight().background(MMColor.mint100))
                }
            }
            HorizontalPager(state = pager, key = { plans[it].id }, pageSpacing = 16.dp) { index ->
                SessionTicket(plans[index], snapshot) { open(plans[index].id) }
            }
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text("${pager.currentPage + 1} of ${plans.size}", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
            TextButton({ move(1) }) { Text("Next session"); MMIcon("chevron-right", null) }
        }
    }
}
