import Foundation
import PhotosUI
import SwiftUI

/// Everything the first-time profile flow needs to persist after its reviewable UI
/// has collected and validated the member's details.
struct ProfileSetupSubmission {
    var name: String
    var gym: String
    var belt: BeltRank
    var phone: String
    var photo: Data?
    var photoKey: UUID
    var monkey: MMMonkeyLook
}

/// The profile/SMS/monkey flow shared by the installed app and the isolated
/// first-time-user prototype. Live and prototype behavior differ only at these
/// injected side-effect boundaries; every visible screen is the production UI.
struct FirstTimeProfileSetup: View {
    private struct CountryCode: Hashable { let code: String; let name: String }
    private static let countryCodes = [
        CountryCode(code: "+1", name: "United States / Canada"), CountryCode(code: "+44", name: "United Kingdom"),
        CountryCode(code: "+61", name: "Australia"), CountryCode(code: "+64", name: "New Zealand"),
        CountryCode(code: "+353", name: "Ireland"), CountryCode(code: "+55", name: "Brazil"),
        CountryCode(code: "+49", name: "Germany"), CountryCode(code: "+33", name: "France"),
        CountryCode(code: "+81", name: "Japan"), CountryCode(code: "+84", name: "Vietnam")
    ]

    var externalBusy = false
    var signOut: () async -> Void
    var confirmedPhone: () async -> String?
    var requestPhoneCode: (String) async throws -> Void
    var verifyPhoneCode: (String, String) async throws -> Void
    var phoneProblem: (Error) -> String
    var saveProfile: (ProfileSetupSubmission) async -> Bool
    var reportError: (String) -> Void
    var onSaved: (ProfileSetupSubmission) -> Void

    @State private var name = ""
    @State private var countryCode = "+1"
    @State private var phone = ""
    @State private var verificationCode = ""
    @State private var verificationSentTo: String?
    @State private var verifiedPhone: String?
    @State private var phoneError: String?
    @State private var phoneBusy = false
    @State private var gym = ""
    @State private var belt: BeltRank?
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var photo: Data?
    @State private var photoKey = UUID()
    @State private var photoRequest = UUID()
    @State private var loadingPhoto = false
    @State private var saving = false
    @State private var step: Step = .details
    /// A random monkey is waiting before they build one, so skipping still leaves them with one.
    @State private var monkey = MMMonkeyLook.random()

    private enum Step { case details, meet, build, reveal }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedGym: String { gym.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var phoneDigits: String { phone.filter(\.isNumber) }
    private var phoneNumber: String { countryCode + phoneDigits }
    private var phoneValid: Bool { Self.isValidPhone(countryCode: countryCode, number: phone) }
    private var canSave: Bool {
        !trimmedName.isEmpty && !trimmedGym.isEmpty && belt != nil && phoneValid
            && verifiedPhone == phoneNumber && !phoneBusy && !loadingPhoto && !saving && !externalBusy
    }

    /// Required E.164: country code + number, 7–15 digits in total (the server checks the same).
    static func isValidPhone(countryCode: String, number: String) -> Bool {
        let localDigits = number.filter(\.isNumber)
        guard !localDigits.isEmpty else { return false }
        let totalDigits = countryCode.filter(\.isNumber).count + localDigits.count
        return localDigits.count >= 6 && (7...15).contains(totalDigits)
    }

    var body: some View {
        Group {
            switch step {
            case .details:
                details
            case .meet:
                MonkeyMeetView(look: $monkey, onBack: { go(.details) }, onBuild: { go(.build) }, onKeep: { go(.reveal) })
            case .build:
                MonkeyBuilderView(look: $monkey, name: trimmedName, mode: .setup,
                                  onBack: { go(.meet) }, onSkip: { go(.reveal) }, onDone: { go(.reveal) })
            case .reveal:
                MonkeyRevealView(look: monkey, name: trimmedName,
                                 detail: [belt.map { "\($0.title) belt" }, trimmedGym].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "),
                                 busy: saving || externalBusy,
                                 onBack: { go(.build) },
                                 onComplete: { Task { await save() } })
            }
        }
        .transition(.move(edge: .trailing).combined(with: .opacity))
    }

    private func go(_ next: Step) {
        withAnimation(MMMotion.easeOut()) { step = next }
    }

    private var details: some View {
        MMScreen {
            HStack {
                MMWordmark(size: 24)
                Spacer()
                MMButton("Sign out", variant: .ghost) { Task { await signOut() } }
                    .disabled(phoneBusy || saving || externalBusy)
                    .accessibilityIdentifier("profile-setup-sign-out")
            }
            .padding(.horizontal, MMLayout.gutter)
            .frame(height: MMLayout.headerHeight)
        } content: {
            VStack(alignment: .leading, spacing: 20) {
                MonkeyStepDots(step: 1)
                Text("First, who's rolling?").mmFont(.display, 30).foregroundStyle(MMColor.textPrimary)
                photoRow
                MMTextField(label: "Name", required: true, placeholder: "What your partners call you", text: $name)
                    .textContentType(.name)
                phoneField
                gymField
                beltPicker
            }
            .padding(.horizontal, MMLayout.gutter)
            .padding(.top, 8)
            .padding(.bottom, 24)
        } footer: {
            MMButton("Next", size: .lg, fullWidth: true) { go(.meet) }
                .disabled(!canSave)
        }
        .onChange(of: pickedPhoto) { _, item in
            let request = UUID()
            photoRequest = request
            loadingPhoto = item != nil
            Task { await loadPhoto(item, request: request) }
        }
        .task { await restoreConfirmedPhone() }
    }

    private var gymField: some View {
        MMPlaceSearchField(label: "Home gym", required: true, placeholder: "Search for your academy", text: $gym)
    }

    private func fieldLabel(_ text: String, required: Bool = false) -> some View {
        MMFieldLabel(text, required: required)
    }

    private var photoRow: some View {
        HStack(spacing: 16) {
            PhotosPicker(selection: $pickedPhoto, matching: .images, photoLibrary: .shared()) {
                ZStack {
                    if let photo, let image = UIImage(data: photo) {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        Circle().fill(MMColor.paper2)
                        Circle().strokeBorder(MMColor.ink300, style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                        MMIcon("camera", size: 28, color: MMColor.textSecondary)
                    }
                }
                .frame(width: 96, height: 96)
                .clipShape(Circle())
            }
            .accessibilityLabel(photo == nil ? "Add a profile photo" : "Change profile photo")
            VStack(alignment: .leading, spacing: 4) {
                Text(photo == nil ? "Add a photo" : "Looking sharp")
                    .mmFont(.display, 17).foregroundStyle(MMColor.textPrimary)
                Text("Optional. Helps your partners spot you on the mat.")
                    .mmFont(.body, 14).foregroundStyle(MMColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if photo != nil {
                    Button("Remove photo") { photo = nil; pickedPhoto = nil }
                        .mmFont(.body, 14, .semibold)
                        .foregroundStyle(MMColor.textLink)
                        .frame(minHeight: MMLayout.tapTarget)
                }
            }
        }
    }

    private var phoneField: some View {
        VStack(alignment: .leading, spacing: 8) {
            fieldLabel("Phone number", required: true)
            HStack(spacing: 8) {
                Menu {
                    ForEach(Self.countryCodes, id: \.self) { country in
                        Button("\(country.name) \(country.code)") { countryCode = country.code }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(countryCode).font(MMFont.body(16))
                        MMIcon("chevron-down", size: 16, color: MMColor.textTertiary)
                    }
                    .foregroundStyle(MMColor.textPrimary)
                    .padding(.horizontal, 12)
                    .frame(height: 50)
                    .background(MMColor.surfaceInput, in: RoundedRectangle(cornerRadius: MMRadius.md, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: MMRadius.md, style: .continuous).strokeBorder(MMColor.borderDefault, lineWidth: 1.5))
                }
                .accessibilityLabel("Country code \(countryCode)")
                MMTextField(placeholder: "(555) 000-0000", text: $phone)
                    .keyboardType(.phonePad)
                    .textContentType(.telephoneNumber)
                    .accessibilityLabel("Phone number")
            }
            Text("Required and private. We'll text a code to confirm it's yours before setup finishes.")
                .mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
            if verifiedPhone == phoneNumber, phoneValid {
                HStack(spacing: 6) {
                    MMIcon("circle-check", size: 16, weight: .bold, color: MMColor.mint700)
                    Text("Number confirmed").mmFont(.body, 13, .semibold).foregroundStyle(MMColor.mint700)
                }
            } else if verificationSentTo == phoneNumber {
                MMTextField(label: "Verification code", placeholder: "123456", text: $verificationCode,
                            error: phoneError)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                MMButton(phoneBusy ? "Confirming…" : "Confirm number", variant: .secondary, fullWidth: true) {
                    confirmPhone()
                }
                .disabled(phoneBusy || verificationCode.filter(\.isNumber).count != 6)
            } else {
                MMButton(phoneBusy ? "Sending…" : "Text me a code", variant: .secondary, fullWidth: true) {
                    sendPhoneCode()
                }
                .disabled(phoneBusy || !phoneValid)
                if let phoneError {
                    Text(phoneError).mmFont(.body, 13).foregroundStyle(MMColor.danger500)
                }
            }
        }
        .onChange(of: phoneNumber) { _, number in
            guard number != verifiedPhone else { return }
            verificationSentTo = nil
            verificationCode = ""
            phoneError = nil
        }
    }

    private var beltPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            fieldLabel("Belt", required: true)
            HStack(spacing: 6) {
                ForEach(BeltRank.adultRanks, id: \.self) { rank in
                    let selected = belt == rank
                    Button { belt = rank } label: {
                        VStack(spacing: 7) {
                            HStack(spacing: 0) {
                                Spacer(minLength: 0)
                                Rectangle().fill(rank.barColor).frame(width: 10)
                            }
                            .frame(width: 40, height: 10)
                            .background(rank.color)
                            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(MMColor.ink900.opacity(0.16), lineWidth: 1))
                            Text(rank.title).mmFont(.body, 12, .bold).foregroundStyle(MMColor.textPrimary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .background(selected ? MMColor.paper2 : MMColor.surfaceCard, in: RoundedRectangle(cornerRadius: MMRadius.md, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: MMRadius.md, style: .continuous)
                            .strokeBorder(selected ? MMColor.ink900 : MMColor.borderDefault, lineWidth: selected ? 2 : 1.5))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(rank.title) belt")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    private func loadPhoto(_ item: PhotosPickerItem?, request: UUID) async {
        guard let item else { return }
        defer { if photoRequest == request { loadingPhoto = false } }
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data),
              let jpeg = AppModel.avatarJPEG(image) else {
            if photoRequest == request { reportError("Couldn't read that photo. Try another one.") }
            return
        }
        guard photoRequest == request else { return }
        photo = jpeg
        photoKey = UUID()
    }

    private func sendPhoneCode() {
        guard phoneValid else { return }
        let number = phoneNumber
        phoneBusy = true
        phoneError = nil
        Task {
            defer { phoneBusy = false }
            do {
                try await requestPhoneCode(number)
                verificationSentTo = number
            } catch {
                phoneError = phoneProblem(error)
            }
        }
    }

    private func confirmPhone() {
        guard verificationSentTo == phoneNumber else { return }
        let number = phoneNumber
        phoneBusy = true
        phoneError = nil
        Task {
            defer { phoneBusy = false }
            do {
                try await verifyPhoneCode(number, verificationCode.filter(\.isNumber))
                verifiedPhone = number
                verificationCode = ""
            } catch {
                phoneError = phoneProblem(error)
            }
        }
    }

    private func restoreConfirmedPhone() async {
        guard phone.isEmpty, let confirmed = await confirmedPhone() else { return }
        guard phone.isEmpty,
              let country = Self.countryCodes.sorted(by: { $0.code.count > $1.code.count })
                .first(where: { confirmed.hasPrefix($0.code) }) else { return }
        countryCode = country.code
        phone = String(confirmed.dropFirst(country.code.count))
        verifiedPhone = confirmed
    }

    private func save() async {
        guard canSave, let belt else { return }
        let submission = ProfileSetupSubmission(name: trimmedName, gym: trimmedGym, belt: belt,
                                                phone: phoneNumber, photo: photo, photoKey: photoKey, monkey: monkey)
        saving = true
        let saved = await saveProfile(submission)
        saving = false
        if saved { onSaved(submission) }
    }
}
