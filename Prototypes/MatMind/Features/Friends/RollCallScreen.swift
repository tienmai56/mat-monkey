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
        .task { if mm.contactDiscovery == nil { await mm.loadContactDiscovery() } }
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
