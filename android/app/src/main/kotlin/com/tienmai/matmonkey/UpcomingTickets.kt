package com.tienmai.matmonkey

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.PageSize
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject

/** Snapping tickets leave the next plan visible, with stable IDs through refreshes. */
@Composable fun UpcomingTickets(plans: List<JsonObject>, snapshot: SocialSnapshot, owner: String? = null, title: String = "Coming up", open: (String) -> Unit) {
    if (plans.isEmpty()) return
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        SectionHeading(title, "calendar")
        if (plans.size == 1) { SessionTicket(plans.single(), snapshot, owner = owner) { open(plans.single().id) }; return@Column }
        val pager = rememberPagerState(pageCount = { plans.size })
        val scope = rememberCoroutineScope()
        fun move(delta: Int): Boolean {
            val next = pager.currentPage + delta
            if (next !in plans.indices) return false
            scope.launch { pager.animateScrollToPage(next) }
            return true
        }
        HorizontalPager(state = pager, key = { plans[it].id }, pageSpacing = 12.dp,
            pageSize = object : PageSize {
                override fun Density.calculateMainAxisPageSize(availableSpace: Int, pageSpacing: Int) = (availableSpace * 0.9f).toInt()
            }, modifier = Modifier.semantics {
                customActions = listOf(CustomAccessibilityAction("Next session") { move(1) }, CustomAccessibilityAction("Previous session") { move(-1) })
            }) { index -> SessionTicket(plans[index], snapshot, owner = owner) { open(plans[index].id) } }
        Row(Modifier.fillMaxWidth().semantics { contentDescription = "Session ${pager.currentPage + 1} of ${plans.size}" },
            horizontalArrangement = Arrangement.spacedBy(6.dp, androidx.compose.ui.Alignment.CenterHorizontally)) {
            plans.indices.forEach { index ->
                Box(Modifier.width(if (index == pager.currentPage) 18.dp else 6.dp).height(6.dp)
                    .clip(RoundedCornerShape(50)).background(if (index == pager.currentPage) MMColor.ink900 else MMColor.ink200))
            }
        }
    }
}
