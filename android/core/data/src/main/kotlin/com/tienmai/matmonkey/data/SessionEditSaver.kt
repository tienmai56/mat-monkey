package com.tienmai.matmonkey.data

import com.tienmai.matmonkey.model.*
import kotlinx.serialization.json.JsonObject
import java.time.ZoneId

/** Durable progress makes retries safe even when an edit response is lost. */
class SessionEditSaver(
    private val command: suspend (String, JsonObject, String) -> JsonObject,
    private val persist: suspend (PlanDraft) -> Unit,
) {
    suspend fun save(draft: PlanDraft, session: JsonObject, fields: JsonObject, previousGuests: Set<String>, zone: ZoneId): PlanDraft {
        var progress = draft.frozen(zone)
        if (!progress.originalSaved) {
            val payload = progress.editPayload ?: JsonObject(fields + jsonObject("session_id" to session.id, "version" to session.number("version"),
                "added_guests" to (draft.invited - previousGuests), "removed_guests" to (previousGuests - draft.invited)))
            progress = progress.copy(editPayload = payload); persist(progress)
            command("edit_session_details", payload, "edit:${session.id}:${draft.intent}")
            progress = progress.copy(originalSaved = true); persist(progress)
        }
        for (extra in progress.additional) {
            if (extra.id in progress.created) continue
            val payload = JsonObject(fields + jsonObject("starts_at" to progress.frozenStarts.getValue(extra.id), "invited" to progress.invited))
            val result = command("create_session", payload, "edit-extra:${draft.intent}:${extra.id}")
            require(result.text("id").isNotBlank()) { "The session couldn't be saved. Try again." }
            progress = progress.copy(created = progress.created + (extra.id to result.text("id"))); persist(progress)
        }
        return progress
    }
}
