package com.tienmai.matmonkey.model

import java.time.Instant

data class AccountCalendarEvent(val session: String, val start: Long, val title: String, val venue: String, val notes: String)

fun SocialSnapshot.accountCalendarEvents(owner: String, now: Instant): List<AccountCalendarEvent> =
    upcoming(owner, now).mapNotNull { session ->
        val start = session.instant("starts_at") ?: return@mapNotNull null
        val members = participants.filter { it.text("session_id") == session.id }
        if (start <= now || members.any { it.text("user_id") == owner && it.flag("attended") }) return@mapNotNull null
        val partners = (listOf(session.text("organizer")) + members.filter { it.text("rsvp") == "going" }.map { it.text("user_id") })
            .distinct().filter { it.isNotBlank() && it != owner }.map { name(it).substringBefore(' ') }
        val content = SessionNoteCodec.decode(session.text("note"))
        val notes = listOfNotNull(
            if (partners.isEmpty()) "Solo training" else "Training with ${partners.joinToString(", ")}",
            content.focus.map { it.title }.filter(String::isNotBlank).takeIf { it.isNotEmpty() }?.joinToString(", ", prefix = "Working on: "),
            content.note.trim().ifBlank { null }, "Added by Mat Monkey",
        )
        AccountCalendarEvent(session.id, start.toEpochMilli(), "BJJ · ${session.text("title")}", session.text("venue"), notes.joinToString("\n\n"))
    }
