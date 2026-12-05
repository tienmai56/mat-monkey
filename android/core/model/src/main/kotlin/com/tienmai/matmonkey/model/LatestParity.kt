package com.tienmai.matmonkey.model

import kotlinx.serialization.json.*
import java.time.Instant

data class FollowSuggestion(val person: JsonObject, val reason: String)

/** Inputs are already permission-filtered by match_contacts, snapshot.circle and gym_mates. */
fun SocialSnapshot.followSuggestions(owner: String, contacts: List<JsonObject>, gymMates: List<JsonObject>, keeping: Set<String> = emptySet()): List<FollowSuggestion> {
    val closed = (connectionIDs(owner) + follows.orEmpty().filter { it.text("follower") == owner }.map { it.text("followee") }).toSet() - keeping
    val seen = mutableSetOf(owner)
    val result = mutableListOf<FollowSuggestion>()
    fun add(person: JsonObject, reason: String) {
        if (person.id !in closed && person.text("username").isNotBlank() && seen.add(person.id)) result += FollowSuggestion(person, reason)
    }
    contacts.sortedBy { it.text("name").lowercase() }.forEach { add(it, "In your contacts") }
    circle.orEmpty().filter { it.strings("mutual").isNotEmpty() }
        .sortedWith(compareByDescending<JsonObject> { it.strings("mutual").size }.thenBy { name(it.id) })
        .forEach { row ->
            val mutual = row.strings("mutual")
            val reason = if (mutual.size == 1) "Trains with ${name(mutual.single()).substringBefore(' ')}"
            else "${mutual.size} shared partners"
            person(row.id)?.let { add(it, reason) }
        }
    val gym = person(owner)?.text("gym").orEmpty().trim()
    if (gym.isNotEmpty()) gymMates.forEach { add(it, "At $gym") }
    return result
}

object PhotoDiscussion {
    const val maxCodePoints = 2000
    fun valid(body: String, optional: Boolean = false): Boolean = (optional || body.isNotBlank()) && body.codePointCount(0, body.length) <= maxCodePoints
    fun canContribute(snapshot: SocialSnapshot, session: JsonObject, owner: String, now: Instant = Instant.now()): Boolean =
        snapshot.participant_photos_available == true && session.text("organizer") != owner &&
            session.text("status") in setOf("planned", "completed") && session.instant("starts_at")?.isAfter(now) == false &&
            snapshot.participants.any { it.text("session_id") == session.id && it.text("user_id") == owner && it.text("rsvp") == "going" && it.flag("attended") }
    fun canDelete(comment: JsonObject, host: String, owner: String) = comment.text("author") == owner || host == owner
}
