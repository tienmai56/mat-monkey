package com.tienmai.matmonkey.model

import java.time.Instant

enum class TrainingMemoryAction { Publish, ParticipantPhoto }

/** Use session and publication records, so feed pagination never restores a sharing CTA. */
fun SocialSnapshot.trainingMemoryAction(sessionID: String, owner: String, now: Instant = Instant.now()): TrainingMemoryAction? {
    val session = session(sessionID) ?: return null
    val mine = participants.firstOrNull { it.text("session_id") == sessionID && it.text("user_id") == owner } ?: return null
    if (session.text("status") !in setOf("planned", "completed") || mine.text("rsvp") != "going") return null
    val published = sessionID in shared_session_ids.orEmpty() || posts.any { it.text("session_id") == sessionID }
    val completed = session.text("status") == "completed" || mine.flag("attended") || published
    val past = session.text("status") == "completed" || session.instant("starts_at")?.isAfter(now) == false
    if (!past || !completed) return null
    if (session.text("organizer") == owner) return if (!published) TrainingMemoryAction.Publish else null
    val contributed = media.any {
        it.text("session_id") == sessionID && it.text("owner") == owner && it.flag("session_photo") && it.text("state") == "ready"
    }
    return if (PhotoDiscussion.canContribute(this, session, owner, now) && !contributed) TrainingMemoryAction.ParticipantPhoto else null
}
