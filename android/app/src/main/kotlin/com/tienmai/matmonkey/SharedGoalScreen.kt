package com.tienmai.matmonkey

import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalContext
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import kotlinx.serialization.json.*

@Composable fun SharedGoalScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, id: String, back: () -> Unit) {
    val goal = snapshot.shared_goals.orEmpty().firstOrNull { it.id == id }
    val share = snapshot.goal_shares.orEmpty().firstOrNull { it.text("goal_id") == id && it.text("recipient") == owner }
    ScreenContent("Shared goal", back) {
        if (goal == null || share == null) { MMEmpty("Goal unavailable", "It may no longer be shared with you.", action = "Refresh", onAction = model::refresh); return@ScreenContent }
        Text(goal.text("title"), style = MaterialTheme.typography.headlineMedium)
        Text("Shared by ${snapshot.name(goal.text("owner"))}")
        if (share.text("status") == "pending") {
            Text("Accept to keep this goal in your shared goals.")
            MMButton("Accept goal", { model.run { model.command("respond_goal_share", jsonObject("goal_id" to id, "accept" to true)) } })
            MMButton("Decline", { model.run { model.command("respond_goal_share", jsonObject("goal_id" to id, "accept" to false)); back() } }, primary = false)
        } else if (share.text("status") == "accepted") {
            GoalSection(model, goal, owner)
            MMButton("Stop viewing this goal", { model.run { model.command("respond_goal_share", jsonObject("goal_id" to id, "accept" to false)); back() } }, primary = false)
        }
    }
}
@Composable private fun GoalSection(model: MatMonkeyViewModel, goal: JsonObject, owner: String, depth: Int = 0) {
    val context = LocalContext.current
    val noteItems = (goal["noteItems"] as? JsonArray).orEmpty()
    noteItems.forEach { item -> MMCard {
        val note = item.jsonObject
        if (note.text("text").isNotBlank()) Text(note.text("text"))
        note.strings("links").filter { it.startsWith("https://") }.forEach { url -> TextButton({ openWeb(context, url) }) { Text(url, fontFamily = MonoFont) } }
        (note.strings("photos") + note.strings("videos")).forEach { key -> PrivateMedia(model, jsonObject("object_key" to key), owner, "goal-media") }
    } }
    if (noteItems.isEmpty() && goal.text("notes").isNotBlank()) Text(goal.text("notes"))
    if (noteItems.isEmpty()) (goal["links"] as? JsonArray).orEmpty().forEach { link -> val url = link.jsonPrimitive.content
        if (url.startsWith("https://")) TextButton({ openWeb(context, url) }) { Text(url, fontFamily = MonoFont) }
    }
    if (noteItems.isEmpty()) (goal["photos"] as? JsonArray).orEmpty().forEach { photo -> PrivatePhoto(model, photo.jsonPrimitive.content, "goal-media", owner) }
    if (depth < 4) (goal["parts"] as? JsonArray).orEmpty().forEach { part -> MMCard {
        val row = part.jsonObject
        Text(row.text("title"), style = MaterialTheme.typography.titleMedium)
        GoalSection(model, row, owner, depth+1)
    } }
}
