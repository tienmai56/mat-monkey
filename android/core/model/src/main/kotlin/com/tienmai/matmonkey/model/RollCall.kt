package com.tienmai.matmonkey.model

import kotlinx.serialization.json.JsonObject
import java.text.Normalizer
import java.util.Locale

data class RollCallContact(val id: String, val name: String, val phone: String)
data class RollCallMatch(val person: JsonObject, val contactName: String) { val id get() = person.id }
data class RollCallResult(val matches: List<RollCallMatch> = emptyList(), val invites: List<RollCallContact> = emptyList()) {
    fun trainingPartners(following: Set<String>) = matches.filter { it.id in following }
    fun newPartners(following: Set<String>) = matches.filterNot { it.id in following }

    /** Search only the already-loaded result; it never performs contact matching requests. */
    fun searching(text: String): RollCallResult {
        val query = text.trim()
        if (query.isEmpty()) return this
        fun folded(value: String) = Normalizer.normalize(value, Normalizer.Form.NFD).replace(Regex("\\p{M}+"), "").lowercase(Locale.ROOT)
        val needle = folded(query)
        fun contains(value: String) = folded(value).contains(needle)
        val digits = if (query.all { it.isDigit() || it in "+ -.()/" }) query.filter(Char::isDigit) else ""
        return copy(
            matches = matches.filter { contains(it.contactName) || contains(it.person.text("name")) || contains(it.person.text("username")) || contains("@" + it.person.text("username")) },
            invites = invites.filter { contains(it.name) || (digits.isNotEmpty() && it.phone.filter(Char::isDigit).contains(digits)) },
        )
    }

    companion object {
        fun build(contacts: List<RollCallContact>, found: List<JsonObject>, owner: String): RollCallResult {
            val byPhone = found.associateBy { it.text("phone") }
            val seen = mutableSetOf<String>()
            val matches = mutableListOf<RollCallMatch>()
            val invites = mutableListOf<RollCallContact>()
            for (entry in contacts.groupBy { it.id }.values) {
                val person = entry.firstNotNullOfOrNull { byPhone[it.phone] }
                if (person == null) invites += entry.first()
                else if (person.id != owner && seen.add(person.id)) matches += RollCallMatch(person, entry.first().name)
            }
            return RollCallResult(matches, invites)
        }

        /** Selection changes apply only to visible new matches; hidden picks stay intact. */
        fun toggleVisible(leftOut: Set<String>, visible: List<RollCallMatch>): Set<String> {
            val ids = visible.map { it.id }.toSet()
            return if (ids.none { it in leftOut }) leftOut + ids else leftOut - ids
        }
    }
}
