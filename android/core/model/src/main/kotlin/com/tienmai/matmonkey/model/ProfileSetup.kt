package com.tienmai.matmonkey.model

/** Shared, UI-independent rules for the four-step first-run profile flow. */
enum class ProfileSetupStep { Details, Meet, Build, Reveal }

data class ProfileSetupDetails(
    val name: String,
    val gym: String,
    val countryCode: String,
    val phone: String,
    val verifiedPhone: String?,
    val belt: String?,
    val loadingPhoto: Boolean = false,
    val phoneBusy: Boolean = false,
    val saving: Boolean = false,
) {
    val trimmedName get() = name.trim()
    val trimmedGym get() = gym.trim()
    val phoneNumber get() = ProfileSetupPolicy.phoneNumber(countryCode, phone)
    val phoneIsReady get() = phone.isBlank() ||
        (ProfileSetupPolicy.validPhone(countryCode, phone) && verifiedPhone == phoneNumber)

    fun canContinue(globalBusy: Boolean = false): Boolean =
        trimmedName.isNotEmpty() && trimmedName.length <= ProfileSetupPolicy.maxNameLength &&
            trimmedGym.isNotEmpty() && belt in ProfileSetupPolicy.adultBelts &&
            phoneIsReady &&
            !loadingPhoto && !phoneBusy && !saving && !globalBusy
}

object ProfileSetupPolicy {
    const val maxNameLength = 120
    val adultBelts = listOf("white", "blue", "purple", "brown", "black")

    fun phoneNumber(countryCode: String, phone: String): String =
        "+${countryCode.filter(Char::isDigit)}${phone.filter(Char::isDigit)}"

    /** E.164-compatible length plus the iOS flow's six-digit local-number floor. */
    fun validPhone(countryCode: String, phone: String): Boolean {
        val localDigits = phone.filter(Char::isDigit)
        val totalDigits = countryCode.filter(Char::isDigit).length + localDigits.length
        return localDigits.length >= 6 && totalDigits in 7..15
    }

    fun revealDetail(belt: String?, gym: String): String =
        listOfNotNull(belt?.takeIf { it in adultBelts }?.replaceFirstChar(Char::uppercase)?.plus(" belt"), gym.trim().takeIf(String::isNotEmpty))
            .joinToString(" · ")
}
