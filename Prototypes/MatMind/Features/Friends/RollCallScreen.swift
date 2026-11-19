import SwiftUI

// MARK: - Contact suggestions privacy

/// Account control for contact-based suggestions. New verified profiles start on;
/// turning it back on after a number change requires another texted code.
struct FindMeByNumberSection: View {
    @Environment(AppModel.self) private var mm
    @State private var confirming = false
    @State private var showingPrivacy = false
    @State private var saving = false

    var body: some View {
        let status = mm.contactDiscovery
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Find me by number")
                    .mmFont(.display, 14, .bold, tracking: 0, lineHeight: 1.2)
                    .foregroundStyle(MMColor.textPrimary)
                Spacer(minLength: 0)
                MMIconButton("info", iconSize: 16, label: "About finding you by number") { showingPrivacy = true }
                MMSwitch(isOn: discoveryBinding)
                    .accessibilityLabel("Find me by number")
                    .accessibilityHint("Lets teammates who have your number see you in their suggestions.")
                    .disabled(saving || status == nil)
            }
            Text("Teammates with your number can see you in suggestions. Your number stays private.")
                .mmFont(.body, 13, lineHeight: 1.4)
                .foregroundStyle(MMColor.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            if let status, status.phoneConfirmed { confirmedNumber(status) }
        }
        .task { if mm.contactDiscovery == nil { await mm.loadContactDiscovery(force: true) } }
        .mmSheet(isPresented: $confirming) {
            PhoneConfirmFlow { confirming = false }
        }
        .mmSheet(isPresented: $showingPrivacy, title: "Find me by number") {
            VStack(alignment: .leading, spacing: 16) {
                Text("Teammates who have your number can see you in their Activity suggestions. They see your name, gym and belt, never your number.")
                Text("Mat Monkey uses a scrambled copy of your confirmed number for matching and never texts your contacts. Turning this off takes you out of matches straight away.")
                MMButton("Done", variant: .secondary, fullWidth: true) { showingPrivacy = false }
            }
            .mmFont(.body, 15, lineHeight: 1.45)
            .foregroundStyle(MMColor.textSecondary)
        }
    }

    private var discoveryBinding: Binding<Bool> {
        Binding(get: { mm.contactDiscovery?.discoverable == true }, set: { toggle($0) })
    }

    private func confirmedNumber(_ status: ContactDiscovery) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                MMIcon("circle-check", size: 14, color: MMColor.mint700)
                Text("Number ending \(status.phoneHint ?? "")")
                    .mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Confirmed number ending \(status.phoneHint ?? "")")
            .frame(maxWidth: .infinity, alignment: .leading)
            MMButton("Change", variant: .secondary, size: .sm) { confirming = true }
                .frame(minHeight: MMLayout.tapTarget)
        }
    }

    private func toggle(_ on: Bool) {
        guard let status = mm.contactDiscovery else { return }
        if on && !status.phoneConfirmed { confirming = true; return }
        saving = true
        Task {
            defer { saving = false }
            if await mm.setContactDiscovery(on) {
                mm.showToast(on ? "Teammates can find you by number" : "You're out of contact suggestions", .success)
            } else {
                mm.showToast("Couldn't save that. Try again.", .danger)
            }
        }
    }
}

// MARK: - What's new: confirm a number

/// One account-scoped invitation for existing members who joined before a confirmed phone
/// was required. It uses the original Find your crew art and the same Auth OTP operations
/// as Account; Account remains the permanent fallback after Maybe later.
struct PhoneDiscoveryPromptSheet: View {
    @Environment(AppModel.self) private var mm
    var onDone: () -> Void
    var onLater: () -> Void

    @State private var phone = ""
    @State private var code = ""
    @State private var sentTo: String?
    @State private var selectedRegion = Locale.current.region?.identifier.uppercased() ?? "US"
    @State private var busy = false
    @State private var problem: String?
    @FocusState private var phoneFocused: Bool

    private struct Region: Identifiable {
        let id: String
        let name: String
        let code: String
    }

    private static let regions: [Region] = PhoneNumbers.callingCodes.map { iso, code in
        Region(id: iso, name: Locale.current.localizedString(forRegionCode: iso) ?? iso, code: code)
    }.sorted {
        let order = $0.name.localizedCaseInsensitiveCompare($1.name)
        return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
    }

    private var callingCode: String { PhoneNumbers.callingCode(region: selectedRegion) ?? "1" }

    var body: some View {
        ScrollView {
            VStack(spacing: MMSpace.s6) {
                FindYourCrewArt()
                    .padding(.top, MMSpace.s5)

                VStack(spacing: MMSpace.s3) {
                    Text("One quick thing")
                        .mmFont(.body, 12, .bold)
                        .foregroundStyle(MMColor.textAccent)
                    Text(sentTo == nil ? "Let your crew find you." : "Check your texts.")
                        .mmFont(.display, 30, tracking: -0.03, lineHeight: 1.05)
                        .foregroundStyle(MMColor.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text(description)
                        .mmFont(.body, 17, lineHeight: 1.45)
                        .foregroundStyle(MMColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.center)

                if sentTo == nil { phoneEntry } else { codeEntry }
            }
            .padding(.horizontal, MMLayout.gutter)
            .padding(.bottom, MMSpace.s6)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) { actions }
        .background(MMColor.bgApp)
        .presentationBackground(MMColor.bgApp)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(MMRadius.xl)
        .interactiveDismissDisabled(busy)
        .accessibilityIdentifier("phone-discovery-introduction")
    }

    private var description: String {
        if sentTo != nil { return "Enter the 6-digit code sent to \(maskedDestination)." }
        return "Add and confirm your number. Training partners who already have it can find you on Mat Monkey."
    }

    private var maskedDestination: String {
        guard let sentTo else { return "your number" }
        let digits = sentTo.filter(\.isNumber)
        let knownCode = Set(PhoneNumbers.callingCodes.values)
            .sorted { $0.count > $1.count }
            .first { digits.hasPrefix($0) } ?? callingCode
        return "+\(knownCode) ••• ••• \(digits.suffix(4))"
    }

    private var phoneEntry: some View {
        VStack(alignment: .leading, spacing: MMSpace.s3) {
            MMFieldLabel("Mobile number", required: true)
            HStack(spacing: 0) {
                Menu {
                    ForEach(Self.regions) { region in
                        Button("\(region.name)  +\(region.code)") { selectedRegion = region.id }
                    }
                } label: {
                    HStack(spacing: MMSpace.s2) {
                        Text("+\(callingCode)")
                            .mmFont(.body, 16, .semibold)
                            .foregroundStyle(MMColor.textPrimary)
                        MMIcon("chevron-down", size: 14, color: MMColor.textTertiary)
                    }
                    .frame(minWidth: 68, minHeight: 50)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Country calling code, plus \(callingCode)")

                Rectangle().fill(MMColor.borderDefault).frame(width: 1, height: 26)

                TextField("(555) 123-4567", text: $phone)
                    .focused($phoneFocused)
                    .keyboardType(.phonePad)
                    .textContentType(.telephoneNumber)
                    .accessibilityLabel("Mobile number")
                    .font(MMFont.body(16))
                    .foregroundStyle(MMColor.textPrimary)
                    .tint(MMColor.accent)
                    .padding(.horizontal, MMSpace.s4)
                    .frame(minHeight: 50)
                    .submitLabel(.continue)
                    .onSubmit(send)
            }
            .background {
                let shape = RoundedRectangle(cornerRadius: MMRadius.md, style: .continuous)
                ZStack {
                    RoundedRectangle(cornerRadius: MMRadius.md + 4, style: .continuous)
                        .fill(MMColor.accentTint)
                        .padding(-4)
                        .opacity(phoneFocused && problem == nil ? 1 : 0)
                    shape.fill(MMColor.surfaceInput)
                    shape.strokeBorder(problem == nil ? (phoneFocused ? MMColor.borderFocus : MMColor.borderDefault) : MMColor.danger500,
                                       lineWidth: 1.5)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { phoneFocused = true }
            .animation(MMMotion.easeOut(MMMotion.fast), value: phoneFocused)

            if let problem {
                Text(problem).mmFont(.body, 13, .medium, lineHeight: 1.3).foregroundStyle(MMColor.danger500)
            } else {
                HStack(alignment: .top, spacing: MMSpace.s2) {
                    MMIcon("lock", size: 14, color: MMColor.textTertiary)
                    Text("Private. Used only to match you with people who already have it.")
                        .mmFont(.body, 13, .medium, lineHeight: 1.3)
                        .foregroundStyle(MMColor.textTertiary)
                }
            }
        }
        .onChange(of: phone) { _, _ in problem = nil }
    }

    private var codeEntry: some View {
        VStack(alignment: .leading, spacing: MMSpace.s3) {
            MMTextField(label: "Verification code", required: true, placeholder: "123456", text: $code,
                        hint: problem == nil ? "You can turn this off anytime in Account." : nil,
                        error: problem, autoFocus: true, onSubmit: confirm)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
            .onChange(of: code) { _, _ in problem = nil }
        }
    }

    private var actions: some View {
        VStack(spacing: MMSpace.s3) {
            if sentTo == nil {
                MMButton(busy ? "Sending…" : "Text me a code", size: .lg, fullWidth: true, action: send)
                    .disabled(busy || phone.filter(\.isNumber).count < 7)
                    .accessibilityIdentifier("phone-discovery-send-code")
                MMButton("Maybe later", variant: .ghost, fullWidth: true, action: onLater)
                    .disabled(busy)
                    .accessibilityIdentifier("phone-discovery-maybe-later")
            } else {
                MMButton(busy ? "Confirming…" : "Confirm my number", size: .lg, fullWidth: true, action: confirm)
                    .disabled(busy || code.filter(\.isNumber).count != 6)
                    .accessibilityIdentifier("phone-discovery-confirm")
                MMButton("Use a different number", variant: .ghost, fullWidth: true) {
                    sentTo = nil
                    code = ""
                    problem = nil
                }
                .disabled(busy)
            }
        }
        .padding(.horizontal, MMLayout.gutter)
        .padding(.vertical, MMSpace.s5)
        .background(MMColor.bgApp)
    }

    private func send() {
        guard !busy else { return }
        guard let number = PhoneNumbers.e164(phone, callingCode: callingCode) else {
            problem = "That doesn't look like a full mobile number."
            return
        }
        phoneFocused = false
        busy = true
        problem = nil
        Task {
            defer { busy = false }
            if let message = await mm.sendPhoneCode(number) { problem = message }
            else { sentTo = number }
        }
    }

    private func confirm() {
        guard !busy, let sentTo else { return }
        let digits = code.filter(\.isNumber)
        guard digits.count == 6 else { problem = "Enter the 6-digit code."; return }
        busy = true
        problem = nil
        Task {
            defer { busy = false }
            if let message = await mm.confirmPhone(sentTo, code: digits) {
                problem = message
            } else {
                mm.showToast("Number confirmed. Teammates can find you", .success)
                onDone()
            }
        }
    }
}

/// The official Silverback mark with the five contact bubbles from the original
/// Roll call screen. Only the bubbles move; Reduce Motion displays the final layout.
private struct FindYourCrewArt: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: MMRadius.xl, style: .continuous).fill(MMColor.paper2)
            Image("SilverbackMark")
                .renderingMode(.original)
                .resizable()
                .scaledToFit()
                .frame(width: 86, height: 86)
            bubble(MMColor.mint100, MMColor.mint700, 58, x: -112, y: -48, delay: 0.04)
            bubble(MMColor.sky100, MMColor.sky700, 50, x: 106, y: -56, delay: 0.10)
            bubble(MMColor.plum100, MMColor.plum700, 46, x: -96, y: 58, delay: 0.16)
            bubble(MMColor.coral100, MMColor.coral700, 62, x: 108, y: 52, delay: 0.22)
            bubble(MMColor.sun100, MMColor.ink700, 36, x: 0, y: -68, delay: 0.28)
        }
        .frame(maxWidth: .infinity, minHeight: 176)
        .clipShape(RoundedRectangle(cornerRadius: MMRadius.xl, style: .continuous))
        .accessibilityHidden(true)
        .onAppear { appeared = true }
    }

    private func bubble(_ fill: Color, _ ink: Color, _ size: CGFloat,
                        x: CGFloat, y: CGFloat, delay: Double) -> some View {
        Circle()
            .fill(fill)
            .overlay(MMIcon("user", size: size * 0.42, color: ink))
            .frame(width: size, height: size)
            .scaleEffect(appeared || reduceMotion ? 1 : 0.35)
            .opacity(appeared || reduceMotion ? 1 : 0)
            .offset(x: appeared || reduceMotion ? x : x * 0.18,
                    y: appeared || reduceMotion ? y : y * 0.18)
            .animation(reduceMotion ? nil : MMMotion.bounce(MMMotion.slow).delay(delay), value: appeared)
    }
}

/// Number, then the texted code. Confirming switches contact-based suggestions on.
private struct PhoneConfirmFlow: View {
    @Environment(AppModel.self) private var mm
    let done: () -> Void
    @State private var phone = ""
    @State private var code = ""
    @State private var sentTo: String?
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let sentTo {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Step 2 of 2").mmFont(.body, 13, .semibold).foregroundStyle(MMColor.textTertiary)
                    Text("Check your texts").mmFont(.display, 28, tracking: -0.03, lineHeight: 1.05).foregroundStyle(MMColor.ink900)
                    Text("Enter the 6-digit code sent to \(sentTo).").mmFont(.body, 15, lineHeight: 1.45).foregroundStyle(MMColor.textSecondary)
                }
                MMTextField(label: "Code", placeholder: "123456", text: $code, error: problem, autoFocus: true)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                MMButton("Confirm my number", size: .lg, fullWidth: true) { confirm(sentTo) }
                    .disabled(busy || code.filter(\.isNumber).count != 6)
                MMButton("Use a different number", variant: .ghost, fullWidth: true) {
                    self.sentTo = nil
                    code = ""
                    problem = nil
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Step 1 of 2").mmFont(.body, 13, .semibold).foregroundStyle(MMColor.textTertiary)
                    Text("Add your number").mmFont(.display, 28, tracking: -0.03, lineHeight: 1.05).foregroundStyle(MMColor.ink900)
                    Text("Confirming proves the number is yours, so no one can pose as you in someone else's contacts.")
                        .mmFont(.body, 15, lineHeight: 1.45).foregroundStyle(MMColor.textSecondary)
                }
                MMTextField(label: "Mobile number", placeholder: "+1 555 123 4567", text: $phone,
                            hint: "Leave off the country code and your region's is used.", error: problem, autoFocus: true)
                    .keyboardType(.phonePad)
                    .textContentType(.telephoneNumber)
                MMButton("Send code", size: .lg, fullWidth: true) { send() }
                    .disabled(busy || phone.filter(\.isNumber).count < 7)
                MMButton("Cancel", variant: .ghost, fullWidth: true, action: done)
            }
        }
    }

    private func send() {
        guard let number = PhoneNumbers.e164(phone, callingCode: PhoneNumbers.callingCode(region: Locale.current.region?.identifier)) else {
            problem = "That doesn't look like a full mobile number."
            return
        }
        busy = true
        problem = nil
        Task {
            defer { busy = false }
            if let message = await mm.sendPhoneCode(number) { problem = message } else { sentTo = number }
        }
    }

    private func confirm(_ number: String) {
        busy = true
        problem = nil
        Task {
            defer { busy = false }
            if let message = await mm.confirmPhone(number, code: code.filter(\.isNumber)) {
                problem = message
            } else {
                mm.showToast("Number confirmed. Teammates can find you", .success)
                done()
            }
        }
    }
}
