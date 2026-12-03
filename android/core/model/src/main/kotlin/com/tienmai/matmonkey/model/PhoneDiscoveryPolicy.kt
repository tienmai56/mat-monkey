package com.tienmai.matmonkey.model

/** Matches production iOS PhoneNumbers: regional dialing rules and private SMS destinations. */
object PhoneDiscoveryPolicy {
    val callingCodes: Map<String, String> = """
        AD376 AE971 AF93 AG1 AI1 AL355 AM374 AO244 AR54 AS1 AT43 AU61 AW297 AX358 AZ994 BA387 BB1 BD880 BE32
        BF226 BG359 BH973 BI257 BJ229 BL590 BM1 BN673 BO591 BQ599 BR55 BS1 BT975 BW267 BY375 BZ501 CA1 CD243
        CF236 CG242 CH41 CI225 CK682 CL56 CM237 CN86 CO57 CR506 CU53 CV238 CW599 CY357 CZ420 DE49 DJ253 DK45
        DM1 DO1 DZ213 EC593 EE372 EG20 ER291 ES34 ET251 FI358 FJ679 FK500 FM691 FO298 FR33 GA241 GB44 GD1 GE995
        GF594 GG44 GH233 GI350 GL299 GM220 GN224 GP590 GQ240 GR30 GT502 GU1 GW245 GY592 HK852 HN504 HR385 HT509
        HU36 ID62 IE353 IL972 IM44 IN91 IQ964 IR98 IS354 IT39 JE44 JM1 JO962 JP81 KE254 KG996 KH855 KI686 KM269
        KN1 KP850 KR82 KW965 KY1 KZ7 LA856 LB961 LC1 LI423 LK94 LR231 LS266 LT370 LU352 LV371 LY218 MA212 MC377
        MD373 ME382 MF590 MG261 MH692 MK389 ML223 MM95 MN976 MO853 MP1 MQ596 MR222 MS1 MT356 MU230 MV960 MW265
        MX52 MY60 MZ258 NA264 NC687 NE227 NG234 NI505 NL31 NO47 NP977 NR674 NU683 NZ64 OM968 PA507 PE51 PF689
        PG675 PH63 PK92 PL48 PM508 PR1 PS970 PT351 PW680 PY595 QA974 RE262 RO40 RS381 RU7 RW250 SA966 SB677
        SC248 SD249 SE46 SG65 SI386 SK421 SL232 SM378 SN221 SO252 SR597 SS211 ST239 SV503 SX1 SY963 SZ268 TC1
        TD235 TG228 TH66 TJ992 TL670 TM993 TN216 TO676 TR90 TT1 TV688 TW886 TZ255 UA380 UG256 US1 UY598 UZ998
        VA39 VC1 VE58 VG1 VI1 VN84 VU678 WF681 WS685 XK383 YE967 YT262 ZA27 ZM260 ZW263
    """.trimIndent().split(Regex("\\s+")).associate { it.take(2) to it.drop(2) }

    fun digits(raw: String): String = raw.filter { it in '0'..'9' }

    fun e164(raw: String, callingCode: String): String? {
        var text = raw.lowercase()
        for (marker in listOf("ext", "x", ";", ",", "#")) text = text.substringBefore(marker)
        text = text.trim()
        if (text.any { it !in "+＋0123456789 -.()/\u00a0" }) return null
        var digits = digits(text)
        if (digits.isEmpty()) return null
        val international = when {
            text.startsWith("+") || text.startsWith("＋") -> digits
            digits.startsWith("00") -> digits.drop(2)
            callingCode == "1" && digits.startsWith("011") -> digits.drop(3)
            else -> {
                when {
                    callingCode == "1" -> {
                        if (digits.length == 11 && digits.startsWith("1")) digits = digits.drop(1)
                        if (digits.length != 10) return null
                    }
                    callingCode == "7" && digits.length == 11 && digits.startsWith("8") -> digits = digits.drop(1)
                    callingCode != "39" && digits.startsWith("0") -> digits = digits.drop(1)
                }
                callingCode + digits
            }
        }
        return international.takeIf { it.length in 8..15 && !it.startsWith("0") }?.let { "+$it" }
    }

    fun maskedDestination(number: String): String {
        val digits = digits(number)
        val prefix = callingCodes.values.filter { digits.startsWith(it) }.maxByOrNull { it.length }.orEmpty()
        return "+$prefix ••• ••• ${digits.takeLast(4)}"
    }
}
