package com.tienmai.matmonkey.model

/** Pure profile-setup rules shared by UI and tests. */
object ProfileSetupPolicy {
    data class CountryCode(val code: String, val name: String)

    val countryCodes = listOf(
        CountryCode("+1", "United States / Canada"),
        CountryCode("+44", "United Kingdom"),
        CountryCode("+61", "Australia"),
        CountryCode("+64", "New Zealand"),
        CountryCode("+353", "Ireland"),
        CountryCode("+55", "Brazil"),
        CountryCode("+49", "Germany"),
        CountryCode("+33", "France"),
        CountryCode("+81", "Japan"),
        CountryCode("+84", "Vietnam"),
    )

    val adultBelts = listOf("white", "blue", "purple", "brown", "black")

    fun localDigits(value: String): String = value.filter(Char::isDigit)

    fun phoneNumber(countryCode: String, localNumber: String): String =
        countryCode + localDigits(localNumber)

    /** E.164 validation for an entered number: 7–15 total digits and 6+ local digits. */
    fun phoneValid(countryCode: String, localNumber: String): Boolean {
        val local = localDigits(localNumber)
        val total = countryCode.count(Char::isDigit) + local.length
        return local.length >= 6 && total in 7..15
    }

    fun splitConfirmedPhone(confirmed: String): Pair<String, String>? = countryCodes
        .sortedByDescending { it.code.length }
        .firstOrNull { confirmed.startsWith(it.code) }
        ?.let { it.code to confirmed.drop(it.code.length) }

    fun canAdvance(
        name: String,
        gym: String,
        belt: String?,
        countryCode: String,
        localNumber: String,
        verifiedPhone: String?,
        phoneBusy: Boolean = false,
        photoBusy: Boolean = false,
        saving: Boolean = false,
        appBusy: Boolean = false,
    ): Boolean {
        val number = phoneNumber(countryCode, localNumber)
        val phoneReady = localNumber.isBlank() ||
            (phoneValid(countryCode, localNumber) && verifiedPhone == number)
        return name.isNotBlank() && gym.isNotBlank() && belt in adultBelts &&
            phoneReady &&
            !phoneBusy && !photoBusy && !saving && !appBusy
    }
}
