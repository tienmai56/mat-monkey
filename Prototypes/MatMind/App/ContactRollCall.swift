import Contacts
import Foundation

// MARK: - Roll call: find training partners in your phone's contacts

/// "Let people with my number find me", as the server reports it.
struct ContactDiscovery: Decodable, Equatable {
    var phoneConfirmed: Bool
    /// Last four digits of the confirmed number, for "+1 ••• ••• 4567".
    var phoneHint: String?
    var discoverable: Bool

    enum CodingKeys: String, CodingKey {
        case phoneConfirmed = "phone_confirmed", phoneHint = "phone_hint", discoverable
    }

    static let unconfirmed = ContactDiscovery(phoneConfirmed: false, phoneHint: nil, discoverable: false)
}

/// Someone in your contacts who trains on Mat Monkey and lets people with their number find them.
struct RollCallMatch: Identifiable, Hashable {
    var person: Person
    /// The name they're saved under in your phone ("Dani nogi Tues").
    var contactName: String
    var id: String { person.id }
}

/// One number the server matched to a member.
struct ContactPhoneMatch: Hashable {
    var phone: String
    var person: Person
}

/// A contact who isn't on Mat Monkey yet. Kept on this device only.
struct RollCallContact: Identifiable, Hashable {
    let id: String
    var name: String
    /// The number Invite addresses, in E.164.
    var phone: String
}

/// What Roll call found. Matches include existing training partners and exclude you.
struct RollCallResult: Equatable {
    var matches: [RollCallMatch]
    var invites: [RollCallContact]

    func trainingPartners(following: Set<String>) -> [RollCallMatch] {
        matches.filter { following.contains($0.id) }
    }

    func newPartners(following: Set<String>) -> [RollCallMatch] {
        matches.filter { !following.contains($0.id) }
    }

    /// Filters the loaded results locally; searching never sends contacts to the server.
    func searching(for text: String) -> RollCallResult {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return self }
        func contains(_ value: String) -> Bool {
            value.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], locale: .current) != nil
        }
        let phoneCharacters = CharacterSet.decimalDigits.union(CharacterSet(charactersIn: "+ -.()/"))
        let digits = query.unicodeScalars.allSatisfy { phoneCharacters.contains($0) }
            ? query.filter(\.isNumber) : ""
        return RollCallResult(
            matches: matches.filter {
                contains($0.contactName) || contains($0.person.name) || contains($0.person.username)
                    || contains("@" + $0.person.username)
            },
            invites: invites.filter {
                contains($0.name) || (!digits.isEmpty && $0.phone.filter(\.isNumber).contains(digits))
            }
        )
    }
}

enum RollCallError: LocalizedError, Equatable {
    case accessDenied
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .accessDenied: "Contacts are off for Mat Monkey."
        case .failed(let message): message
        }
    }
}

/// Server-side matching works on exact E.164 numbers ("+15551234567"), so every number in
/// the address book is normalized the same way the member's confirmed number is stored.
enum PhoneNumbers {
    /// Country calling codes by ISO region, for numbers saved without one.
    static let callingCodes: [String: String] = {
        let table = """
        AD376 AE971 AF93 AG1 AI1 AL355 AM374 AO244 AR54 AS1 AT43 AU61 AW297 AX358 AZ994 BA387 BB1 BD880 BE32 \
        BF226 BG359 BH973 BI257 BJ229 BL590 BM1 BN673 BO591 BQ599 BR55 BS1 BT975 BW267 BY375 BZ501 CA1 CD243 \
        CF236 CG242 CH41 CI225 CK682 CL56 CM237 CN86 CO57 CR506 CU53 CV238 CW599 CY357 CZ420 DE49 DJ253 DK45 \
        DM1 DO1 DZ213 EC593 EE372 EG20 ER291 ES34 ET251 FI358 FJ679 FK500 FM691 FO298 FR33 GA241 GB44 GD1 GE995 \
        GF594 GG44 GH233 GI350 GL299 GM220 GN224 GP590 GQ240 GR30 GT502 GU1 GW245 GY592 HK852 HN504 HR385 HT509 \
        HU36 ID62 IE353 IL972 IM44 IN91 IQ964 IR98 IS354 IT39 JE44 JM1 JO962 JP81 KE254 KG996 KH855 KI686 KM269 \
        KN1 KP850 KR82 KW965 KY1 KZ7 LA856 LB961 LC1 LI423 LK94 LR231 LS266 LT370 LU352 LV371 LY218 MA212 MC377 \
        MD373 ME382 MF590 MG261 MH692 MK389 ML223 MM95 MN976 MO853 MP1 MQ596 MR222 MS1 MT356 MU230 MV960 MW265 \
        MX52 MY60 MZ258 NA264 NC687 NE227 NG234 NI505 NL31 NO47 NP977 NR674 NU683 NZ64 OM968 PA507 PE51 PF689 \
        PG675 PH63 PK92 PL48 PM508 PR1 PS970 PT351 PW680 PY595 QA974 RE262 RO40 RS381 RU7 RW250 SA966 SB677 \
        SC248 SD249 SE46 SG65 SI386 SK421 SL232 SM378 SN221 SO252 SR597 SS211 ST239 SV503 SX1 SY963 SZ268 TC1 \
        TD235 TG228 TH66 TJ992 TL670 TM993 TN216 TO676 TR90 TT1 TV688 TW886 TZ255 UA380 UG256 US1 UY598 UZ998 \
        VA39 VC1 VE58 VG1 VI1 VN84 VU678 WF681 WS685 XK383 YE967 YT262 ZA27 ZM260 ZW263
        """
        var codes: [String: String] = [:]
        for entry in table.split(separator: " ") where entry.count > 2 {
            codes[String(entry.prefix(2))] = String(entry.dropFirst(2))
        }
        return codes
    }()

    /// Digits plus the separators people type into phone numbers.
    private static let allowed = CharacterSet(charactersIn: "+\u{FF0B}0123456789 -.()/\u{00A0}")

    /// Regions whose national numbers keep their leading 0 after the country code.
    private static let keepsLeadingZero: Set<String> = ["39"]

    static func callingCode(region: String?) -> String? {
        region.flatMap { callingCodes[$0.uppercased()] }
    }

    /// E.164 for one saved number, or nil when it can't be read as a full phone number.
    /// `callingCode` is the device region's code ("1", "44") for numbers saved without one.
    static func e164(_ raw: String, callingCode: String?) -> String? {
        // Drop extensions ("x12", "ext. 12", ";12", ",12").
        var text = raw.lowercased()
        for marker in ["ext", "x", ";", ",", "#"] {
            if let range = text.range(of: marker) { text = String(text[..<range.lowerBound]) }
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let plus = trimmed.hasPrefix("+") || trimmed.hasPrefix("\u{FF0B}")
        // ASCII digits only; letters (vanity numbers) make the number unreadable.
        guard trimmed.unicodeScalars.allSatisfy({ Self.allowed.contains($0) }) else { return nil }
        var digits = String(String.UnicodeScalarView(trimmed.unicodeScalars.filter { (48...57).contains($0.value) }))
        guard !digits.isEmpty else { return nil }

        let international: String
        if plus {
            international = digits
        } else if digits.hasPrefix("00") {
            international = String(digits.dropFirst(2))
        } else if callingCode == "1", digits.hasPrefix("011") {
            international = String(digits.dropFirst(3))
        } else {
            guard let code = callingCode else { return nil }
            if code == "1" {
                // North American numbers are 10 digits; a leading 1 is the trunk prefix.
                if digits.count == 11, digits.hasPrefix("1") { digits.removeFirst() }
                guard digits.count == 10 else { return nil }
            } else if code == "7", digits.count == 11, digits.hasPrefix("8") {
                digits.removeFirst()
            } else if digits.hasPrefix("0"), !keepsLeadingZero.contains(code) {
                digits.removeFirst()
            }
            international = code + digits
        }
        guard (8...15).contains(international.count), let first = international.first, first != "0" else { return nil }
        return "+" + international
    }
}

/// Reads names and numbers from the address book. Nothing is copied off the device except
/// the numbers sent once for matching.
enum ContactBook {
    struct Entry: Hashable {
        let id: String
        let name: String
        let phones: [String]
    }

    static var isAuthorized: Bool {
        let status = CNContactStore.authorizationStatus(for: .contacts)
        if status == .authorized { return true }
        if #available(iOS 18.0, *), status == .limited { return true }
        return false
    }

    static var isDenied: Bool {
        let status = CNContactStore.authorizationStatus(for: .contacts)
        return status == .denied || status == .restricted
    }

    static func requestAccess() async -> Bool {
        if isAuthorized { return true }
        guard !isDenied else { return false }
        return (try? await CNContactStore().requestAccess(for: .contacts)) ?? false
    }

    /// Every contact with at least one readable number, A–Z.
    static func entries(callingCode: String?) async throws -> [Entry] {
        try await Task.detached(priority: .userInitiated) {
            let keys: [CNKeyDescriptor] = [
                CNContactFormatter.descriptorForRequiredKeys(for: .fullName),
                CNContactNicknameKey as CNKeyDescriptor,
                CNContactOrganizationNameKey as CNKeyDescriptor,
                CNContactPhoneNumbersKey as CNKeyDescriptor
            ]
            var found: [Entry] = []
            try CNContactStore().enumerateContacts(with: CNContactFetchRequest(keysToFetch: keys)) { contact, _ in
                var phones: [String] = []
                for labeled in contact.phoneNumbers {
                    if let phone = PhoneNumbers.e164(labeled.value.stringValue, callingCode: callingCode), !phones.contains(phone) {
                        phones.append(phone)
                    }
                }
                guard !phones.isEmpty else { return }
                let full = CNContactFormatter.string(from: contact, style: .fullName) ?? ""
                let name = [full, contact.nickname, contact.organizationName]
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .first { !$0.isEmpty } ?? phones[0]
                found.append(Entry(id: contact.identifier, name: name, phones: phones))
            }
            return found.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }.value
    }
}

/// Who you've invited from Roll call, so the list shows "Invited 3 days ago". Device only.
struct RollCallInvites {
    private static let key = "rollCall.invited"

    static func load(_ defaults: UserDefaults = .standard) -> [String: Date] {
        (defaults.dictionary(forKey: key) as? [String: Double] ?? [:]).mapValues(Date.init(timeIntervalSince1970:))
    }

    static func save(_ invited: [String: Date], _ defaults: UserDefaults = .standard) {
        defaults.set(invited.mapValues(\.timeIntervalSince1970), forKey: key)
    }
}

extension AppModel {
    /// Server matching takes up to 1000 numbers per check.
    static let rollCallBatch = 1000

    /// Asks for contacts (live), checks them against Mat Monkey, and keeps the matches so
    /// Follow works for them like an explicit username lookup.
    func runRollCall() async throws -> RollCallResult {
        let result: RollCallResult
        if let runtime {
            guard await ContactBook.requestAccess() else { throw RollCallError.accessDenied }
            let code = PhoneNumbers.callingCode(region: Locale.current.region?.identifier)
            let entries = try await ContactBook.entries(callingCode: code)
            let phones = Array(Set(entries.flatMap(\.phones))).sorted()
            var byPhone: [String: Person] = [:]
            var start = 0
            while start < phones.count {
                let batch = Array(phones[start..<min(start + Self.rollCallBatch, phones.count)])
                for found in try await runtime.matchContacts(batch) { byPhone[found.phone] = found.person }
                start += Self.rollCallBatch
            }
            result = Self.rollCallResult(entries: entries, matched: byPhone)
        } else {
            guard !isLive else { throw RollCallError.failed("Sign in to check your contacts.") }
#if DEBUG || MAT_MIND_PROTOTYPE
            try await Task.sleep(for: .milliseconds(700))
            result = SeedData.rollCall(people: people)
#else
            result = RollCallResult(matches: [], invites: [])
#endif
        }
        rememberContactMatches(result.matches.map(\.person))
        return result
    }

    /// One match per member (the first contact that has their number), then everyone left over
    /// who isn't on Mat Monkey, A–Z.
    static func rollCallResult(entries: [ContactBook.Entry], matched: [String: Person]) -> RollCallResult {
        var matches: [RollCallMatch] = []
        var seen = Set<String>()
        var invites: [RollCallContact] = []
        for entry in entries {
            if let person = entry.phones.lazy.compactMap({ matched[$0] }).first {
                guard person.id != "me", seen.insert(person.id).inserted else { continue }
                matches.append(RollCallMatch(person: person, contactName: entry.name))
            } else {
                invites.append(RollCallContact(id: entry.id, name: entry.name, phone: entry.phones[0]))
            }
        }
        matches.sort { $0.person.name.localizedCaseInsensitiveCompare($1.person.name) == .orderedAscending }
        return RollCallResult(matches: matches, invites: invites)
    }

    /// Follows every pick. Each follow flips right away and restores itself if saving fails.
    func followFromRollCall(_ ids: [String]) {
        for id in ids where !isFollowing(id) { setFollowing(id, true) }
    }

    func loadContactDiscovery() async {
        if let runtime {
            if let status = await runtime.contactDiscovery() { contactDiscovery = status }
        } else if !isLive, contactDiscovery == nil {
            contactDiscovery = .unconfirmed
        }
    }

    /// Turns "Let people with my number find me" on or off. Needs a confirmed number to turn on.
    @discardableResult
    func setContactDiscovery(_ enabled: Bool) async -> Bool {
        if let runtime {
            guard let status = await runtime.setContactDiscovery(enabled) else { return false }
            contactDiscovery = status
            return status.discoverable == enabled
        }
        guard !isLive else { return false }
        var status = contactDiscovery ?? .unconfirmed
        guard !enabled || status.phoneConfirmed else { return false }
        status.discoverable = enabled
        contactDiscovery = status
        return true
    }

    /// Texts a confirmation code. Returns nil when sent, or the message to show.
    func sendPhoneCode(_ phone: String) async -> String? {
        if let runtime { return await runtime.sendPhoneCode(phone) }
        return isLive ? "Sign in to add your number." : nil
    }

    /// Confirms the number with its code and switches discovery on. Returns nil on success.
    func confirmPhone(_ phone: String, code: String) async -> String? {
        if let runtime {
            if let problem = await runtime.confirmPhoneCode(phone, code: code) { return problem }
            await loadContactDiscovery()
            return await setContactDiscovery(true) ? nil : "Your number is confirmed, but finding you by it didn't switch on. Try again."
        }
        guard !isLive else { return "Sign in to add your number." }
        guard code.count == 6, code.allSatisfy(\.isNumber) else { return "Enter the 6-digit code." }
        contactDiscovery = ContactDiscovery(phoneConfirmed: true, phoneHint: String(phone.suffix(4)), discoverable: true)
        return nil
    }

    /// The link Invite sends: the same reusable link as your QR code.
    func friendInviteURL() async -> URL? {
        if let runtime { return await runtime.friendInviteURL() }
        return isLive ? nil : URL(string: "https://mymatmonkey.com/friend/" + String(repeating: "0", count: 64))
    }
}

#if DEBUG || MAT_MIND_PROTOTYPE
extension SeedData {
    /// Sample contacts: existing partners and new teammates show up as matches, saved under a
    /// phone-book style name, plus a few friends who aren't on Mat Monkey.
    static func rollCall(people: [String: Person]) -> RollCallResult {
        let saved = ["sarah": "Sarah BJJ", "kenji": "Kenji open mat",
                     "tom": "Tom landlord", "maya": "Maya (open mat)", "dev": "Dev no-gi", "hana": "Hana T", "owen": "Coach Owen",
                     "lucas": "Lucas F", "chris": "Chris Duarte", "mariana": "Mariana"]
        let matches = people.values
            .filter { $0.id != "me" && saved[$0.id] != nil }
            .sorted { $0.name < $1.name }
            .map { RollCallMatch(person: $0, contactName: saved[$0.id] ?? $0.name) }
        let invites = [
            RollCallContact(id: "contact-nina-l", name: "Nina Larsen", phone: "+15550100101"),
            RollCallContact(id: "contact-hugo", name: "Coach Hugo", phone: "+15550100102"),
            RollCallContact(id: "contact-sven", name: "Sven Gym", phone: "+15550100103"),
            RollCallContact(id: "contact-yara", name: "Yara Pinto", phone: "+15550100104")
        ]
        return RollCallResult(matches: Array(matches), invites: invites)
    }
}
#endif
