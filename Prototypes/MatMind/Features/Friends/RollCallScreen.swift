import SwiftUI
import UIKit

/// Roll call: who in your contacts already trains on Mat Monkey. New partners start picked;
/// tap to leave someone out and follow the rest in one go.
///
/// In onboarding (right after Complete my profile) it runs intro → picks → "Let teammates find
/// you", then widgets and monkey stamps. Every step is skippable.
struct RollCallScreen: View {
    @Environment(AppModel.self) private var mm
    @Environment(\.openURL) private var openURL
    let onboarding: Bool

    init(onboarding: Bool = false) { self.onboarding = onboarding }

    private enum Stage: Equatable { case intro, checking, picks, results, findMe, denied, failed(String) }

    @State private var stage: Stage = .intro
    @State private var result = RollCallResult(matches: [])
    /// New partners start picked; existing training partners never enter the bulk-follow picks.
    @State private var leftOut: Set<String> = []
    @State private var followed: [Person] = []
    @State private var query = ""
    @State private var showStampsAfterIntroduction = false

    private var newPartners: [RollCallMatch] { result.newPartners(following: mm.following) }
    private var picks: [RollCallMatch] { newPartners.filter { !leftOut.contains($0.id) } }
    private var searchResult: RollCallResult { result.searching(for: query) }
    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        @Bindable var mm = mm
        MMScreen {
            if onboarding {
                HStack {
                    Spacer()
                    MMButton("Skip", variant: .ghost) { continueToWidget() }
                        .accessibilityHint("Skips Roll call and continues to widget setup. Roll call stays in Friends.")
                }
                .padding(.horizontal, 6)
                .frame(height: MMLayout.headerHeight)
            } else {
                MMHeader(title: stage == .intro || stage == .checking ? "" : "Roll call", leading: {
                    MMIconButton("chevron-left", label: "Back") { mm.back() }
                })
            }
        } content: {
            switch stage {
            case .intro: intro
            case .checking: checking
            case .picks: pickGrid
            case .results: matchResults
            case .findMe: findMe
            case .denied: denied
            case .failed(let message): failed(message)
            }
        } footer: {
            footer
        }
        .task {
            // Already allowed: skip the explainer and check straight away. Onboarding always
            // shows the intro first, so a new member knows what's being checked.
            if !onboarding, mm.isLive, ContactBook.isAuthorized, stage == .intro { await check() }
            if onboarding { await mm.loadContactDiscovery() }
        }
        .sheet(isPresented: $mm.onboardingIntroductionVisible, onDismiss: {
            let showStamps = showStampsAfterIntroduction
            showStampsAfterIntroduction = false
            let account = mm.quickLogAccount
            guard mm.dismissOnboardingIntroduction(showStamps: showStamps) else { return }
            Task { @MainActor in
                // A swipe finishes the widget sheet before opening the stamp step.
                do { try await Task.sleep(for: .seconds(0.35)) } catch { return }
                mm.resumeOnboardingIntroduction(account: account)
            }
        }) {
            OnboardingTrainingIntroduction(onShowStamps: {
                showStampsAfterIntroduction = true
                mm.onboardingIntroductionVisible = false
            }, onLater: { mm.onboardingIntroductionVisible = false })
        }
        .animation(MMMotion.easeOut(), value: stage)
        .onChange(of: stage) { _, _ in query = "" }
    }

    // MARK: Stages

    private var intro: some View {
        VStack(alignment: .leading, spacing: 0) {
            if onboarding {
                HStack(spacing: 6) {
                    MMIcon("circle-check", size: 16, weight: .bold, color: MMColor.mint700)
                    Text("Your profile's set").mmFont(.body, 13, .semibold).foregroundStyle(MMColor.mint700)
                }
                .padding(.bottom, 12)
            }
            RollCallArt()
                .padding(.top, 4)
            VStack(alignment: .leading, spacing: 10) {
                Text("Who do you already roll with?")
                    .mmFont(.display, 36, tracking: -0.03, lineHeight: 1).foregroundStyle(MMColor.ink900)
                Text("Your teammates might already be on the mat. Check your contacts and follow your crew in one go.")
                    .mmFont(.body, 17, lineHeight: 1.45).foregroundStyle(MMColor.textSecondary)
            }
            .padding(.top, 28)
        }
        .padding(.horizontal, MMLayout.gutter)
    }

    /// Confirm the number from setup so teammates can find you, then introduce widgets.
    @ViewBuilder
    private var findMe: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(followed.isEmpty ? "Let teammates find you" : "Let the rest find you too")
                .mmFont(.display, 28, tracking: -0.03, lineHeight: 1.05).foregroundStyle(MMColor.ink900)
            Text("Confirm your number and teammates who have it will see you in Roll call. They see your name, gym and belt, never your number.")
                .mmFont(.body, 15, lineHeight: 1.45).foregroundStyle(MMColor.textSecondary)
        }
        .padding(.horizontal, MMLayout.gutter)
        .padding(.top, 8)
        PhoneConfirmFlow(initialPhone: mm.onboardingPhone, showsIntro: false, cancelTitle: "Skip for now") { continueToWidget() }
            .padding(.horizontal, MMLayout.gutter)
            .padding(.top, MMLayout.sectionGap)
    }

    private var checking: some View {
        VStack(spacing: 14) {
            ProgressView()
            Text("Checking your contacts…").mmFont(.body, 15).foregroundStyle(MMColor.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 160)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var pickGrid: some View {
        let count = newPartners.count
        let visible = searchResult.newPartners(following: mm.following)
        let allVisiblePicked = visible.allSatisfy { !leftOut.contains($0.id) }
        VStack(alignment: .leading, spacing: 6) {
            Text(count == 0 ? "Your crew's already here" : count == 1 ? "\(newPartners[0].person.firstName)'s already on the mat"
                 : "\(count) people in your phone are already on the mat")
                .mmFont(.display, 28, tracking: -0.03, lineHeight: 1.05).foregroundStyle(MMColor.ink900)
            if count > 0 {
                HStack {
                    Text("Tap anyone to leave them out.").mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
                    Spacer(minLength: 8)
                    Button(isSearching ? (allVisiblePicked ? "Clear results" : "Select results")
                           : (leftOut.isEmpty ? "Clear all" : "Select all")) {
                        withAnimation(MMMotion.bounce(MMMotion.base)) {
                            if isSearching {
                                if allVisiblePicked { leftOut.formUnion(visible.map(\.id)) }
                                else { leftOut.subtract(visible.map(\.id)) }
                            } else {
                                leftOut = leftOut.isEmpty ? Set(newPartners.map(\.id)) : []
                            }
                        }
                    }
                    .disabled(visible.isEmpty)
                    .buttonStyle(.plain)
                    .mmFont(.display, 14, tracking: -0.02)
                    .foregroundStyle(MMColor.textAccent)
                    .frame(minHeight: MMLayout.tapTarget)
                }
            }
        }
        .padding(.horizontal, MMLayout.gutter)
        .padding(.top, 8)

        contactSearch(placeholder: "Search name or username")
            .padding(.bottom, 12)
        trainingPartnersSection
        if isSearching && searchResult.matches.isEmpty { noSearchResults }
        if count > 0 {
            MMEyebrow(title: "New training partners") { MMMeta("\(visible.count)") }
        }

        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            ForEach(visible) { match in
                RollCallPickCard(match: match, picked: !leftOut.contains(match.id)) {
                    withAnimation(MMMotion.bounce(MMMotion.base)) {
                        if leftOut.contains(match.id) { leftOut.remove(match.id) } else { leftOut.insert(match.id) }
                    }
                }
            }
        }
        .padding(.horizontal, MMLayout.gutter)
        .padding(.top, 4)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private var matchResults: some View {
        VStack(alignment: .leading, spacing: 12) {
            if followed.isEmpty {
                Text(result.matches.isEmpty ? "No matches in your contacts" : "Your crew is on the mat")
                    .mmFont(.display, 28, tracking: -0.03, lineHeight: 1.05).foregroundStyle(MMColor.ink900)
            } else {
                MMAvatarStack(people: followed.map(\.avatar), size: 44, max: 5, ring: MMColor.bgApp)
                Text("You're on the mat with \(Self.names(followed.map(\.firstName)))")
                    .mmFont(.display, 28, tracking: -0.03, lineHeight: 1.05).foregroundStyle(MMColor.ink900)
            }
        }
        .padding(.horizontal, MMLayout.gutter)
        .padding(.top, 8)

        if !result.matches.isEmpty {
            contactSearch(placeholder: "Search name or username")
                .padding(.top, MMLayout.sectionGap)
        }
        trainingPartnersSection
        let others = searchResult.newPartners(following: mm.following)
        if !others.isEmpty {
            MMEyebrow(title: "On Mat Monkey") { MMMeta("\(others.count)") }
            LazyVStack(spacing: 0) {
                ForEach(others) { match in PersonSearchRow(person: mm.person(match.id), query: query) }
            }
        }
        if isSearching && searchResult.matches.isEmpty { noSearchResults }

        if mm.contactDiscovery?.discoverable != true {
            FindMeByNumberSection(compact: true)
                .padding(.horizontal, MMLayout.gutter)
                .padding(.top, MMLayout.sectionGap)
                .padding(.bottom, 12)
        }
    }

    @ViewBuilder
    private var trainingPartnersSection: some View {
        let partners = searchResult.trainingPartners(following: mm.following)
        if !partners.isEmpty {
            MMEyebrow(title: "Your training partners") { MMMeta("\(partners.count)") }
            LazyVStack(spacing: 0) {
                ForEach(partners) { match in PersonSearchRow(person: mm.person(match.id), query: query) }
            }
        }
    }

    private func contactSearch(placeholder: String) -> some View {
        MMTextField(placeholder: placeholder, text: $query, iconLeft: "search", showsClearButton: true)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .accessibilityLabel(placeholder)
            .padding(.horizontal, MMLayout.gutter)
    }

    private var noSearchResults: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("No contacts found").mmFont(.display, 18, tracking: -0.015)
                .foregroundStyle(MMColor.textPrimary)
            Text("Try another name or clear your search.")
                .mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
        }
        .padding(.horizontal, MMLayout.gutter)
        .padding(.vertical, MMLayout.sectionGap)
    }

    private var denied: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Contacts are off for Mat Monkey")
                .mmFont(.display, 28, tracking: -0.03, lineHeight: 1.05).foregroundStyle(MMColor.ink900)
            Text("Turn on Contacts for Mat Monkey in Settings to see who's already here. Or swap codes on the mat: it's just as quick.")
                .mmFont(.body, 15, lineHeight: 1.45).foregroundStyle(MMColor.textSecondary)
        }
        .padding(.horizontal, MMLayout.gutter)
        .padding(.top, 24)
    }

    private func failed(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Couldn't check your contacts")
                .mmFont(.display, 28, tracking: -0.03, lineHeight: 1.05).foregroundStyle(MMColor.ink900)
            Text(message).mmFont(.body, 15, lineHeight: 1.45).foregroundStyle(MMColor.textSecondary)
        }
        .padding(.horizontal, MMLayout.gutter)
        .padding(.top, 24)
    }

    // MARK: Footer

    @ViewBuilder
    private var footer: some View {
        switch stage {
        case .intro:
            VStack(spacing: 6) {
                MMButton("Find my training partners", size: .lg, fullWidth: true) { Task { await check() } }
                if onboarding {
                    MMButton("Not now", variant: .ghost, fullWidth: true) { afterPicks() }
                } else {
                    MMButton("Add by code instead", variant: .ghost, fullWidth: true) { mm.replace(.qr(scan: true)) }
                }
            }
        case .checking, .findMe:
            EmptyView()
        case .picks:
            MMButton(newPartners.isEmpty ? "Continue" : followLabel, size: .lg, fullWidth: true) { followPicks() }
                .disabled(!newPartners.isEmpty && picks.isEmpty)
        case .results:
            MMButton("Done", size: .lg, fullWidth: true) { mm.back() }
        case .denied:
            VStack(spacing: 6) {
                MMButton("Open Settings", size: .lg, fullWidth: true) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                fallback
            }
        case .failed:
            VStack(spacing: 6) {
                MMButton("Try again", size: .lg, fullWidth: true) { Task { await check() } }
                fallback
            }
        }
    }

    /// Onboarding moves on to the number step; elsewhere, scanning a code is the fallback.
    @ViewBuilder
    private var fallback: some View {
        if onboarding {
            MMButton("Not now", variant: .ghost, fullWidth: true) { afterPicks() }
        } else {
            MMButton("Add by code instead", variant: .ghost, fullWidth: true) { mm.replace(.qr(scan: true)) }
        }
    }

    private var followLabel: String {
        switch picks.count {
        case 0: "Pick someone to follow"
        case 1: "Follow \(picks[0].person.firstName)"
        default: "Follow \(picks.count) partners"
        }
    }

    // MARK: Actions

    private func check() async {
        stage = .checking
        do {
            result = try await mm.runRollCall()
            leftOut = []
            if result.matches.isEmpty {
                if onboarding {
                    afterPicks()
                } else {
                    stage = .results
                    await mm.loadContactDiscovery()
                }
            } else {
                stage = .picks
            }
        } catch RollCallError.accessDenied {
            stage = .denied
        } catch {
            stage = .failed((error as? LocalizedError)?.errorDescription ?? "Check your connection and try again.")
        }
    }

    private func followPicks() {
        let chosen = picks.map(\.person)
        mm.followFromRollCall(chosen.map(\.id))
        followed = chosen
        if !chosen.isEmpty {
            mm.showToast(chosen.count == 1 ? "Following \(chosen[0].firstName)" : "Following \(chosen.count) new partners", .friend)
        }
        if onboarding { afterPicks(); return }
        stage = .results
        Task { await mm.loadContactDiscovery() }
    }

    /// Onboarding: ask for the number unless they're already findable, then introduce widgets.
    private func afterPicks() {
        if mm.contactDiscovery?.discoverable == true { continueToWidget() } else { stage = .findMe }
    }

    private func continueToWidget() {
        mm.beginOnboardingIntroductions()
    }

    static func names(_ firstNames: [String]) -> String {
        switch firstNames.count {
        case 0: ""
        case 1: firstNames[0]
        case 2...3: firstNames.dropLast().joined(separator: ", ") + " & " + firstNames.last!
        default: firstNames.prefix(2).joined(separator: ", ") + " & \(firstNames.count - 2) more"
        }
    }
}

// MARK: - Pieces

private struct OnboardingTrainingIntroduction: View {
    @Environment(AppModel.self) private var mm
    var onShowStamps: () -> Void
    var onLater: () -> Void

    var body: some View {
        switch mm.onboardingIntroduction {
        case .widgets:
            WidgetPromptSheet(onDone: { mm.continueOnboardingAfterWidgets() })
        case .stamps:
            CalendarStampPromptSheet(onboarding: true, onShowCalendar: onShowStamps, onLater: onLater)
        }
    }
}

private struct RollCallArt: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: MMRadius.xl, style: .continuous).fill(MMColor.paper2)
            Image("SilverbackMark")
                .resizable().scaledToFit()
                .frame(width: 92, height: 92)
            bubble(MMColor.mint100, MMColor.mint700, 60).offset(x: -112, y: -66)
            bubble(MMColor.sky100, MMColor.sky700, 52).offset(x: 104, y: -76)
            bubble(MMColor.plum100, MMColor.plum700, 48).offset(x: -96, y: 74)
            bubble(MMColor.coral100, MMColor.coral700, 64).offset(x: 110, y: 62)
            bubble(MMColor.sun100, MMColor.ink700, 36).offset(x: 2, y: -98)
        }
        .frame(height: 264)
        .clipShape(RoundedRectangle(cornerRadius: MMRadius.xl, style: .continuous))
        .accessibilityHidden(true)
    }

    private func bubble(_ fill: Color, _ ink: Color, _ size: CGFloat) -> some View {
        MMIcon("user", size: size * 0.44, color: ink)
            .frame(width: size, height: size)
            .background(Circle().fill(fill))
            .background(Circle().fill(MMColor.paper2).padding(-4))
    }
}

private struct RollCallPickCard: View {
    let match: RollCallMatch
    let picked: Bool
    let toggle: () -> Void

    var body: some View {
        let p = match.person
        Button(action: toggle) {
            VStack(spacing: 4) {
                MMAvatar(name: p.name, photo: p.photo, size: 60, belt: p.belt, ring: MMColor.surfaceCard)
                    .padding(.bottom, 8)
                Text(p.name).mmFont(.display, 16, tracking: -0.015, lineHeight: 1.2).foregroundStyle(MMColor.ink900)
                    .lineLimit(1)
                    .mmMonkey(p.monkey, size: 16)
                if !p.gym.isEmpty {
                    Text(p.gym).mmFont(.body, 12).foregroundStyle(MMColor.textTertiary).lineLimit(1)
                }
                Text("“\(match.contactName)”").mmFont(.body, 12).foregroundStyle(MMColor.textSecondary).lineLimit(1)
                    .padding(.top, 2)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 12)
            .padding(.top, 18)
            .padding(.bottom, 14)
            .mmCardSurface(radius: MMRadius.lg)
            .overlay {
                RoundedRectangle(cornerRadius: MMRadius.lg, style: .continuous)
                    .strokeBorder(MMColor.accent, lineWidth: picked ? 2 : 0)
            }
            .overlay(alignment: .topTrailing) {
                ZStack {
                    Circle().fill(picked ? MMColor.accent : Color.clear)
                    Circle().strokeBorder(picked ? MMColor.accent : MMColor.controlBorder, lineWidth: 1.5)
                    if picked { MMIcon("check", size: 14, weight: .bold, color: MMColor.white) }
                }
                .frame(width: 24, height: 24)
                .scaleEffect(picked ? 1.08 : 1)
                .padding(10)
            }
        }
        .buttonStyle(MMPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(p.name), \(p.gym). In your phone as \(match.contactName)")
        .accessibilityValue(picked ? "Will follow" : "Left out")
        .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Find me by number

/// "Let people with my number find me": in Account, and as a nudge at the end of Roll call.
/// Turning it on needs a number confirmed with a texted code.
struct FindMeByNumberSection: View {
    @Environment(AppModel.self) private var mm
    var compact = false
    @State private var confirming = false
    @State private var showingPrivacy = false
    @State private var saving = false

    init(compact: Bool = false) { self.compact = compact }

    var body: some View {
        let status = mm.contactDiscovery
        VStack(alignment: .leading, spacing: compact ? 14 : 8) {
            if compact {
                VStack(alignment: .leading, spacing: 14) {
                    MMSwitch(isOn: discoveryBinding,
                             label: "Let teammates find you too",
                             description: "Teammates who have your number see you in Roll call. They see your name, gym and belt, never your number.")
                        .disabled(saving || status == nil)
                    if let status, status.phoneConfirmed {
                        Rectangle().fill(MMColor.borderDefault).frame(height: 1)
                        confirmedNumber(status)
                    }
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: MMRadius.lg, style: .continuous).fill(MMColor.paper2))
            } else {
                HStack(spacing: 8) {
                    Text("Find me by number")
                        .mmFont(.display, 14, .bold, tracking: 0, lineHeight: 1.2)
                        .foregroundStyle(MMColor.textPrimary)
                    Spacer(minLength: 0)
                    MMIconButton("info", iconSize: 16, label: "About finding you by number") { showingPrivacy = true }
                    MMSwitch(isOn: discoveryBinding)
                        .accessibilityLabel("Find me by number")
                        .accessibilityHint("Lets teammates who have your number find you in Roll call.")
                        .disabled(saving || status == nil)
                }
                Text("Teammates with your number can find you in Roll call. Your number stays private.")
                    .mmFont(.body, 13, lineHeight: 1.4)
                    .foregroundStyle(MMColor.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                if let status, status.phoneConfirmed { confirmedNumber(status) }
            }
        }
        .task { if mm.contactDiscovery == nil { await mm.loadContactDiscovery() } }
        .mmSheet(isPresented: $confirming) {
            PhoneConfirmFlow { confirming = false }
        }
        .mmSheet(isPresented: $showingPrivacy, title: "Find me by number") {
            VStack(alignment: .leading, spacing: 16) {
                Text("Teammates who have your number see you in Roll call. They see your name, gym and belt, never your number.")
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
                mm.showToast(on ? "Teammates can find you by number" : "You're out of number matches", .success)
            } else {
                mm.showToast("Couldn't save that. Try again.", .danger)
            }
        }
    }
}

/// Number, then the texted code. Confirming switches "Let people with my number find me" on.
private struct PhoneConfirmFlow: View {
    @Environment(AppModel.self) private var mm
    var showsIntro = true
    var cancelTitle = "Cancel"
    let done: () -> Void
    @State private var phone = ""
    @State private var code = ""
    @State private var sentTo: String?
    @State private var busy = false
    @State private var problem: String?

    init(initialPhone: String? = nil, showsIntro: Bool = true, cancelTitle: String = "Cancel", done: @escaping () -> Void) {
        self._phone = State(initialValue: initialPhone ?? "")
        self.showsIntro = showsIntro
        self.cancelTitle = cancelTitle
        self.done = done
    }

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
                MMButton("Use a different number", variant: .ghost, fullWidth: true) { self.sentTo = nil; code = ""; problem = nil }
            } else {
                if showsIntro {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Step 1 of 2").mmFont(.body, 13, .semibold).foregroundStyle(MMColor.textTertiary)
                        Text("Add your number").mmFont(.display, 28, tracking: -0.03, lineHeight: 1.05).foregroundStyle(MMColor.ink900)
                        Text("Confirming proves the number is yours, so no one can pose as you in someone else's contacts.")
                            .mmFont(.body, 15, lineHeight: 1.45).foregroundStyle(MMColor.textSecondary)
                    }
                }
                MMTextField(label: "Mobile number", placeholder: "+1 555 123 4567", text: $phone,
                            hint: "Leave off the country code and your region's is used.", error: problem, autoFocus: true)
                    .keyboardType(.phonePad)
                    .textContentType(.telephoneNumber)
                MMButton("Send code", size: .lg, fullWidth: true) { send() }
                    .disabled(busy || phone.filter(\.isNumber).count < 7)
                MMButton(cancelTitle, variant: .ghost, fullWidth: true, action: done)
            }
        }
    }

    private func send() {
        guard let number = PhoneNumbers.e164(phone, callingCode: PhoneNumbers.callingCode(region: Locale.current.region?.identifier)) else {
            problem = "That doesn't look like a full mobile number."
            return
        }
        busy = true; problem = nil
        Task {
            defer { busy = false }
            if let message = await mm.sendPhoneCode(number) { problem = message } else { sentTo = number }
        }
    }

    private func confirm(_ number: String) {
        busy = true; problem = nil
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
