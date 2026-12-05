package com.tienmai.matmonkey.model

import org.junit.Assert.*
import org.junit.Test

class PhoneDiscoveryPolicyTests {
    @Test fun regionalNumbersUseIOSDialingRules() {
        assertEquals("+14155552671", PhoneDiscoveryPolicy.e164("(415) 555-2671", "1"))
        assertEquals("+14155552671", PhoneDiscoveryPolicy.e164("1 415 555 2671", "1"))
        assertEquals("+442079460018", PhoneDiscoveryPolicy.e164("020 7946 0018", "44"))
        assertEquals("+390669821234", PhoneDiscoveryPolicy.e164("06 6982 1234", "39"))
        assertEquals("+79161234567", PhoneDiscoveryPolicy.e164("8 916 123 45 67", "7"))
    }

    @Test fun pastedInternationalNumbersDoNotDuplicateTheSelectedCountryCode() {
        listOf("+44 20 7946 0018", "＋44 20 7946 0018", "0044 20 7946 0018", "01144 20 7946 0018").forEach {
            assertEquals("+442079460018", PhoneDiscoveryPolicy.e164(it, "1"))
        }
        assertEquals("+14155552671", PhoneDiscoveryPolicy.e164("+1 (415) 555-2671 ext. 42", "84"))
    }

    @Test fun invalidNumbersCannotRequestSMS() {
        listOf("", "1234567", "415CALLNOW", "+0123456789", "+1234567890123456", "４１５５５５２６７１").forEach {
            assertNull(it, PhoneDiscoveryPolicy.e164(it, "1"))
        }
        assertEquals("123456", PhoneDiscoveryPolicy.digits("123 456"))
    }

    @Test fun destinationsExposeOnlyCountryCodeAndLastFourDigits() {
        assertEquals("+1 ••• ••• 2671", PhoneDiscoveryPolicy.maskedDestination("+14155552671"))
        assertEquals("+353 ••• ••• 4567", PhoneDiscoveryPolicy.maskedDestination("+353871234567"))
        assertEquals("+44 ••• ••• 0018", PhoneDiscoveryPolicy.maskedDestination("+442079460018"))
    }

    @Test fun countryPickerIncludesIOSRegionsOutsideTheOldSetupShortlist() {
        assertEquals("65", PhoneDiscoveryPolicy.callingCodes["SG"])
        assertEquals("91", PhoneDiscoveryPolicy.callingCodes["IN"])
        assertEquals("27", PhoneDiscoveryPolicy.callingCodes["ZA"])
        assertEquals("1", PhoneDiscoveryPolicy.callingCodes["CA"])
        assertEquals("383", PhoneDiscoveryPolicy.callingCodes["XK"])
        assertTrue(PhoneDiscoveryPolicy.callingCodes.size > 200)
    }
}
