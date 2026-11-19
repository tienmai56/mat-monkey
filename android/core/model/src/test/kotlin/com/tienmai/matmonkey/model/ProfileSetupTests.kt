package com.tienmai.matmonkey.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ProfileSetupTests {
    private fun valid() = ProfileSetupDetails(
        name = " Sam Lee ", gym = " Tidewater BJJ ", countryCode = "+1", phone = "415 555 2671",
        verifiedPhone = "+14155552671", belt = "blue",
    )

    @Test fun detailsAllowPhoneToBeSkippedButVerifyAnyEnteredNumber() {
        assertTrue(valid().canContinue())
        assertTrue(valid().copy(phone = "", verifiedPhone = null).canContinue())
        assertTrue(valid().copy(phone = "   ", verifiedPhone = null).canContinue())
        assertFalse(valid().copy(name = " ").canContinue())
        assertFalse(valid().copy(gym = " ").canContinue())
        assertFalse(valid().copy(belt = null).canContinue())
        assertFalse(valid().copy(belt = "coral").canContinue())
        assertFalse(valid().copy(verifiedPhone = null).canContinue())
        assertFalse(valid().copy(phone = "4155552672").canContinue())
        assertFalse(valid().copy(loadingPhoto = true).canContinue())
        assertFalse(valid().copy(phoneBusy = true).canContinue())
        assertFalse(valid().canContinue(globalBusy = true))
    }

    @Test fun phoneNormalizationMatchesTheVerifiedAuthValue() {
        assertEquals("+840901234567", ProfileSetupPolicy.phoneNumber("+84", "090 123-4567"))
        assertTrue(ProfileSetupPolicy.validPhone("+84", "090 123-4567"))
        assertFalse(ProfileSetupPolicy.validPhone("+1", "555"))
        assertFalse(ProfileSetupPolicy.validPhone("+1", "123456789012345"))
    }

    @Test fun revealUsesAdultBeltAndTrimmedGym() {
        assertEquals("Purple belt · Eastside BJJ", ProfileSetupPolicy.revealDetail("purple", " Eastside BJJ "))
        assertEquals("Eastside BJJ", ProfileSetupPolicy.revealDetail("yellow", "Eastside BJJ"))
    }
}
