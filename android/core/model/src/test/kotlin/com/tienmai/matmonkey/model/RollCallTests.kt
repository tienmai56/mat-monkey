package com.tienmai.matmonkey.model

import org.junit.Assert.*
import org.junit.Test

class RollCallTests {
    private val contacts = listOf(RollCallContact("saved-jose", "José BJJ", "+14155550001"), RollCallContact("saved-lee", "Lee open mat", "+14155550002"), RollCallContact("invite", "Zoë training", "+442079460123"))
    private val found = listOf(jsonObject("id" to "jose", "name" to "José Silva", "username" to "jose_rolls", "phone" to "+14155550001"), jsonObject("id" to "lee", "name" to "Lee Tran", "username" to "leetrains", "phone" to "+14155550002"))
    private fun result() = RollCallResult.build(contacts, found, "me")

    @Test fun existingPartnersRemainInTheLoadedResultAndNeverBecomeNewPicks() {
        val result = result()
        assertEquals(listOf("jose"), result.trainingPartners(setOf("jose")).map { it.id })
        assertEquals(listOf("lee"), result.newPartners(setOf("jose")).map { it.id })
        assertEquals(2, result.trainingPartners(setOf("jose", "lee")).size)
        assertTrue(result.newPartners(setOf("jose", "lee")).isEmpty())
        assertEquals(2, result.matches.size)
    }
    @Test fun searchMatchesContactProfileAndUsernameIgnoringCaseAndAccents() {
        val result = result()
        assertEquals(listOf("jose"), result.searching("  JOSE  ").matches.map { it.id })
        assertEquals(listOf("jose"), result.searching("silva").matches.map { it.id })
        assertEquals(listOf("lee"), result.searching("OPEN MAT").matches.map { it.id })
        assertEquals(listOf("lee"), result.searching("@LEETRAINS").matches.map { it.id })
        assertEquals(listOf("invite"), result.searching("zoe").invites.map { it.id })
    }
    @Test fun inviteSearchAcceptsFormattedPhoneFragmentsButNotDigitsInsideNames() {
        val result = result()
        assertEquals(1, result.searching("+44 (20) 7946").invites.size)
        assertEquals(1, result.searching("946-0123").invites.size)
        assertTrue(result.searching("someone123").invites.isEmpty())
        assertTrue(result.searching("no match").matches.isEmpty())
    }
    @Test fun clearingSearchRestoresTheSameUnmodifiedLoadedResult() {
        val result = result()
        result.searching("jose")
        assertEquals(2, result.matches.size)
        assertSame(result, result.searching(" \n "))
        assertEquals(1, result.invites.size)
    }
    @Test fun selectingSearchResultsPreservesHiddenSelections() {
        val result = result()
        val visible = result.searching("jose").newPartners(emptySet())
        val cleared = RollCallResult.toggleVisible(setOf("lee"), visible)
        assertEquals(setOf("lee", "jose"), cleared)
        val selected = RollCallResult.toggleVisible(cleared, visible)
        assertEquals(setOf("lee"), selected)
        assertEquals(setOf("lee"), RollCallResult.toggleVisible(setOf("lee"), emptyList()))
    }
    @Test fun deduplicationExcludesSelfAndDoesNotInviteAMatchedContactsOtherNumber() {
        val book = contacts + RollCallContact("saved-jose", "José BJJ", "+14155550099") + RollCallContact("duplicate-jose", "Coach", "+14155550003") + RollCallContact("self", "Me", "+14155550004")
        val server = found + jsonObject("id" to "jose", "phone" to "+14155550003") + jsonObject("id" to "me", "phone" to "+14155550004")
        val result = RollCallResult.build(book, server, "me")
        assertEquals(2, result.matches.size)
        assertEquals("José BJJ", result.matches.first().contactName)
        assertEquals(listOf("invite"), result.invites.map { it.id })
    }
}
