package com.tienmai.matmonkey.design

import androidx.compose.animation.animateColorAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** iOS MMTabs: a paper-2 capsule track with a white selected thumb. */
@Composable
fun MMTabs(
    labels: List<String>,
    selectedIndex: Int,
    onSelect: (Int) -> Unit,
    modifier: Modifier = Modifier,
    counts: List<Int?> = List(labels.size) { null },
    enabled: Boolean = true,
) {
    Row(
        modifier.fillMaxWidth().background(MMColor.paper2, RoundedCornerShape(MMRadius.radiusPill)).padding(4.dp),
        horizontalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        labels.forEachIndexed { index, label ->
            val selected = index == selectedIndex
            val textColor by animateColorAsState(
                if (selected) MMColor.textPrimary else MMColor.textTertiary,
                label = "tab-text",
            )
            Row(
                Modifier
                    .weight(1f)
                    .height(38.dp)
                    .then(
                        if (selected) Modifier.shadow(1.5.dp, CircleShape).background(MMColor.white, CircleShape)
                        else Modifier,
                    )
                    .clickable(enabled = enabled, role = Role.Tab) { onSelect(index) }
                    .semantics { this.selected = selected }
                    .padding(horizontal = 14.dp),
                horizontalArrangement = Arrangement.Center,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    label,
                    style = MaterialTheme.typography.bodyMedium.copy(
                        fontFamily = DisplayFont,
                        fontWeight = if (selected) FontWeight.ExtraBold else FontWeight.SemiBold,
                        fontSize = 15.sp,
                        lineHeight = 15.sp,
                        letterSpacing = (-0.15).sp,
                    ),
                    color = textColor,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                counts.getOrNull(index)?.takeIf { it > 0 }?.let { count ->
                    Spacer(Modifier.width(6.dp))
                    Box(
                        Modifier.heightIn(min = 20.dp).background(MMColor.accent, CircleShape).padding(horizontal = 6.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            count.toString(),
                            style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.Bold, fontSize = 11.sp),
                            color = MMColor.white,
                        )
                    }
                }
            }
        }
    }
}

data class MMSectionTab(val label: String, val icon: String)

/** iOS ProfileSectionTabs: icon + label, full width, coral underline only. */
@Composable
fun MMSectionTabs(
    items: List<MMSectionTab>,
    selectedIndex: Int,
    onSelect: (Int) -> Unit,
    modifier: Modifier = Modifier,
) {
    Row(
        modifier.fillMaxWidth().border(width = 0.dp, color = Color.Transparent),
        horizontalArrangement = Arrangement.spacedBy(0.dp),
    ) {
        items.forEachIndexed { index, item ->
            val selected = index == selectedIndex
            Column(
                Modifier
                    .weight(1f)
                    .height(64.dp)
                    .clickable(role = Role.Tab) { onSelect(index) }
                    .semantics { this.selected = selected }
                    .padding(top = 10.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                MMIcon(
                    item.icon,
                    null,
                    Modifier.size(24.dp),
                    tint = if (selected) MMColor.textPrimary else MMColor.textTertiary,
                )
                Spacer(Modifier.height(4.dp))
                Text(
                    item.label,
                    style = MaterialTheme.typography.bodySmall.copy(
                        fontFamily = DisplayFont,
                        fontWeight = if (selected) FontWeight.ExtraBold else FontWeight.Bold,
                        fontSize = 13.sp,
                        lineHeight = 13.sp,
                    ),
                    color = if (selected) MMColor.textPrimary else MMColor.textTertiary,
                )
                Spacer(Modifier.weight(1f))
                Box(
                    Modifier.fillMaxWidth(0.6f).height(3.dp).background(
                        if (selected) MMColor.accent else Color.Transparent,
                        CircleShape,
                    ),
                )
            }
        }
    }
    Box(Modifier.fillMaxWidth().height(1.dp).background(MMColor.ink900.copy(alpha = 0.12f)))
}

data class MMTabBarItem(val label: String, val icon: String)

/** iOS MMTabBar: four ink tabs around a raised coral plan action. */
@Composable
fun MMTabBar(
    items: List<MMTabBarItem>,
    selectedIndex: Int,
    onSelect: (Int) -> Unit,
    onPlan: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Surface(
        modifier.fillMaxWidth().height(MMSpacing.tabBarHeight),
        color = MMColor.white.copy(alpha = 0.96f),
        shadowElevation = 8.dp,
    ) {
        Row(
            Modifier.fillMaxSize().padding(horizontal = 6.dp),
            verticalAlignment = Alignment.Top,
        ) {
            items.take(2).forEachIndexed { index, item ->
                MMTabBarButton(item, selectedIndex == index) { onSelect(index) }
            }
            Box(Modifier.weight(1f).padding(top = 8.dp), contentAlignment = Alignment.TopCenter) {
                Box(
                    Modifier
                        .size(width = 56.dp, height = 49.dp)
                        .semantics { contentDescription = "Plan a training" }
                        .clickable(role = Role.Button, onClick = onPlan),
                    contentAlignment = Alignment.TopCenter,
                ) {
                    Box(
                        Modifier.padding(top = 3.dp).size(width = 56.dp, height = 46.dp)
                            .background(MMColor.accentShade, CircleShape),
                    )
                    Box(
                        Modifier.size(width = 56.dp, height = 46.dp).background(MMColor.accent, CircleShape),
                        contentAlignment = Alignment.Center,
                    ) { MMIcon("plus", null, Modifier.size(26.dp), tint = MMColor.white) }
                }
            }
            items.drop(2).forEachIndexed { offset, item ->
                val index = offset + 2
                MMTabBarButton(item, selectedIndex == index) { onSelect(index) }
            }
        }
    }
}

@Composable
private fun RowScope.MMTabBarButton(item: MMTabBarItem, selected: Boolean, onClick: () -> Unit) {
    Column(
        Modifier
            .weight(1f)
            .height(MMSpacing.tabBarHeight)
            .clickable(role = Role.Tab, onClick = onClick)
            .semantics { this.selected = selected }
            .padding(top = 10.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        MMIcon(item.icon, null, Modifier.size(24.dp), tint = if (selected) MMColor.textPrimary else MMColor.ink400)
        Text(
            item.label,
            style = MaterialTheme.typography.bodySmall.copy(
                fontFamily = DisplayFont,
                fontWeight = if (selected) FontWeight.ExtraBold else FontWeight.SemiBold,
                fontSize = 11.sp,
                lineHeight = 11.sp,
            ),
            color = if (selected) MMColor.textPrimary else MMColor.ink400,
        )
    }
}
