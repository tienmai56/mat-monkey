package com.tienmai.matmonkey.model

import org.junit.Assert.*
import org.junit.Test

class ProfileSetupPolicyTests {
    @Test fun phoneRulesMatchIOS() {
        assertEquals("+14155552671", ProfileSetupPolicy.phoneNumber("+1", "(415) 555-2671"))
        assertTrue(ProfileSetupPolicy.phoneValid("+1", "415 555 2671"))
        assertTrue(ProfileSetupPolicy.phoneValid("+353", "123456"))
        assertFalse(ProfileSetupPolicy.phoneValid("+1", "12345"))
        assertFalse(ProfileSetupPolicy.phoneValid("+84", "12345678901234"))
    }

    @Test fun confirmedPhoneUsesTheLongestKnownCountryPrefix() {
        assertEquals("+353" to "871234567", ProfileSetupPolicy.splitConfirmedPhone("+353871234567"))
        assertEquals("+1" to "4155552671", ProfileSetupPolicy.splitConfirmedPhone("+14155552671"))
        assertNull(ProfileSetupPolicy.splitConfirmedPhone("4155552671"))
    }

    @Test fun detailsAllowBlankPhoneButVerifyAnyEnteredNumber() {
        fun valid(belt: String? = "blue", verified: String? = "+14155552671", busy: Boolean = false) =
            ProfileSetupPolicy.canAdvance("Sam", "Mat Academy", belt, "+1", "4155552671", verified, appBusy = busy)

        assertTrue(valid())
        assertTrue(ProfileSetupPolicy.canAdvance("Sam", "Mat Academy", "blue", "+1", "", null))
        assertTrue(ProfileSetupPolicy.canAdvance("Sam", "Mat Academy", "blue", "+1", "   ", null))
        assertFalse(valid(belt = null))
        assertFalse(valid(belt = "yellow"))
        assertFalse(ProfileSetupPolicy.canAdvance("Sam", "Mat Academy", "blue", "+1", "12345", null))
        assertFalse(valid(verified = "+14155550000"))
        assertFalse(valid(busy = true))
        assertFalse(ProfileSetupPolicy.canAdvance("", "Mat Academy", "blue", "+1", "4155552671", "+14155552671"))
        assertFalse(ProfileSetupPolicy.canAdvance("Sam", "", "blue", "+1", "4155552671", "+14155552671"))
    }
}
