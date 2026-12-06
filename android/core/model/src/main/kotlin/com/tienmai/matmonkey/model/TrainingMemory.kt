package com.tienmai.matmonkey.model

import java.time.Instant

enum class TrainingMemoryAction { Publish, ParticipantPhoto, View }

/** Use session and publication records, so feed pagination never restores a sharing CTA. */
fun SocialSnapshot.trainingMemoryAction(sessionID: String, owner: String, now: Instant = Instant.now()): TrainingMemoryAction? {
    val session = session(sessionID) ?: return null
    val mine = participants.firstOrNull { it.text("session_id") == sessionID && it.text("user_id") == owner } ?: return null
    if (session.text("status") !in setOf("planned", "completed") || mine.text("rsvp") != "going") return null
    val published = sessionID in shared_session_ids.orEmpty() || posts.any { it.text("session_id") == sessionID }
    val completed = session.text("status") == "completed" || mine.flag("attended") || published
    val past = session.text("status") == "completed" || session.instant("starts_at")?.isAfter(now) == false
    if (!past || !completed) return null
    if (published) return TrainingMemoryAction.View
    if (session.text("organizer") == owner) return TrainingMemoryAction.Publish
    return if (PhotoDiscussion.canContribute(this, session, owner, now)) TrainingMemoryAction.ParticipantPhoto else null
}

/** Keep the private check-in available for reviewing and editing saved outcomes. */
fun SocialSnapshot.canCheckInTraining(sessionID: String, owner: String, now: Instant = Instant.now()): Boolean {
    val session = session(sessionID) ?: return false
    if (session.text("status") !in setOf("planned", "completed") || session.instant("starts_at")?.isAfter(now) != false) return false
    return canReflect(owner, sessionID)
}

/** Presentation only: keep session/attendance rows available to rhythm, Stats and history. */
fun SocialSnapshot.isRetiredTrainingCard(sessionID: String, now: Instant = Instant.now()): Boolean {
    val session = session(sessionID) ?: return false
    val start = session.instant("starts_at") ?: return false
    if (start.isAfter(now.minusSeconds(3 * 86_400L))) return false
    val published = sessionID in shared_session_ids.orEmpty() || posts.any { it.text("session_id") == sessionID }
    return !published && reflection(sessionID)?.checkIns.isNullOrEmpty()
}
