import MessageUI
import SwiftUI
import UIKit

/// Roll call: who in your contacts already trains on Mat Monkey. New partners start picked;
/// tap to leave someone out, follow the rest in one go, then invite the contacts who aren't here yet.
///
/// In onboarding (right after Complete my profile) it runs intro → picks → "Let teammates find
/// you", then widgets and monkey stamps. Every step is skippable. Invites wait for Friends.
struct RollCallScreen: View {
    @Environment(AppModel.self) private var mm
    @Environment(\.openURL) private var openURL
    let onboarding: Bool

    init(onboarding: Bool = false) { self.onboarding = onboarding }

    private enum Stage: Equatable { case intro, checking, picks, invite, findMe, denied, failed(String) }

    @State private var stage: Stage = .intro
    @State private var result = RollCallResult(matches: [], invites: [])
    /// New partners start picked; existing training partners never enter the bulk-follow picks.
    @State private var leftOut: Set<String> = []
    @State private var followed: [Person] = []
    @State private var invited: [String: Date] = RollCallInvites.load()
    @State private var inviteURL: URL?
    @State private var composing: RollCallInviteDraft?
    @State private var sharing: RollCallInviteDraft?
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
            case .invite: inviteList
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
        .sheet(item: $composing) { draft in
            RollCallMessageComposer(draft: draft) { sent in finishInvite(draft, sent: sent) }
                .ignoresSafeArea()
        }
        .sheet(item: $sharing) { draft in
            RollCallShareSheet(text: draft.body) { shared in finishInvite(draft, sent: shared) }
                .presentationDetents([.medium, .large])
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
            RollCallPrivacyNote(text: "Numbers are checked once and never stored. Nobody's told you looked, and nothing happens until you tap Follow.")
                .padding(.top, 20)
            if onboarding { pasteInvite.padding(.top, 16) }
        }
        .padding(.horizontal, MMLayout.gutter)
    }

    /// Someone texted you their link before you had the app: paste it here instead of going
    /// back to the message. Friend links connect you straight away, like scanning a code.
    private var pasteInvite: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Got an invite link?").mmFont(.display, 16, tracking: -0.015, lineHeight: 1.2).foregroundStyle(MMColor.ink900)
                Text("Copy it from the message, then paste it here.").mmFont(.body, 13).foregroundStyle(MMColor.textTertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            PasteButton(payloadType: String.self) { texts in
                Task { @MainActor in await redeemPasted(texts.first) }
            }
            .buttonBorderShape(.capsule)
            .labelStyle(.titleAndIcon)
            .tint(MMColor.ink900)
        }
        .padding(14)
        .mmCardSurface()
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
        Text("Invite contacts who aren't here yet anytime from Friends › Find your crew in your contacts.")
            .mmFont(.body, 13, lineHeight: 1.4).foregroundStyle(MMColor.textTertiary)
            .padding(.horizontal, MMLayout.gutter)
            .padding(.top, 16)
            .padding(.bottom, 12)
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
    private var inviteList: some View {
        let contacts = searchResult.invites
        VStack(alignment: .leading, spacing: 12) {
            if followed.isEmpty {
                Text(result.matches.isEmpty ? "No teammates here yet" : "Bring the rest of your crew")
                    .mmFont(.display, 28, tracking: -0.03, lineHeight: 1.05).foregroundStyle(MMColor.ink900)
            } else {
                MMAvatarStack(people: followed.map(\.avatar), size: 44, max: 5, ring: MMColor.bgApp)
                Text("You're on the mat with \(Self.names(followed.map(\.firstName)))")
                    .mmFont(.display, 28, tracking: -0.03, lineHeight: 1.05).foregroundStyle(MMColor.ink900)
            }
            Text("When they join with your link, you're training partners straight away.")
                .mmFont(.body, 15, lineHeight: 1.45).foregroundStyle(MMColor.textSecondary)
        }
        .padding(.horizontal, MMLayout.gutter)
        .padding(.top, 8)

        inviteLinkCard
            .padding(.horizontal, MMLayout.gutter)
            .padding(.top, MMLayout.sectionGap)

        if !result.matches.isEmpty || !result.invites.isEmpty {
            contactSearch(placeholder: "Search name, username or phone")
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
        if isSearching && searchResult.matches.isEmpty && contacts.isEmpty { noSearchResults }

        if result.invites.isEmpty && !isSearching {
            Text("Everyone in your contacts with a number is already here.")
                .mmFont(.body, 15, lineHeight: 1.45).foregroundStyle(MMColor.textSecondary)
                .padding(.horizontal, MMLayout.gutter)
                .padding(.top, MMLayout.sectionGap)
        } else if !result.invites.isEmpty {
            MMEyebrow(title: "Not on Mat Monkey yet") {
                MMMeta(isSearching ? "\(contacts.count) of \(result.invites.count)" : "\(result.invites.count)")
            }
            LazyVStack(spacing: 0) {
                ForEach(contacts) { contact in
                    RollCallInviteRow(contact: contact, invitedAt: invited[contact.id]) { invite(contact) }
                }
            }
        }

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

    private var inviteLinkCard: some View {
        HStack(spacing: 12) {
            MMIcon("link", size: 18, color: MMColor.ink900)
                .frame(width: 40, height: 40)
                .background(Circle().fill(MMColor.paper2))
            VStack(alignment: .leading, spacing: 2) {
                Text("Your invite link").mmFont(.display, 16, tracking: -0.015, lineHeight: 1.2).foregroundStyle(MMColor.ink900)
                Text(inviteURL.map(Self.displayLink) ?? "Getting your link…")
                    .mmFont(.mono, 13, .medium).foregroundStyle(MMColor.textAccent)
                    .lineLimit(1).truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            MMButton("Copy", variant: .secondary, size: .sm, iconLeft: "copy") {
                guard let inviteURL else { return }
                UIPasteboard.general.url = inviteURL
                mm.showToast("Link copied", .success)
            }
            .disabled(inviteURL == nil)
        }
        .padding(14)
        .mmCardSurface()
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
        case .invite:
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
                if onboarding { afterPicks() } else { stage = .invite; await prepareInvites() }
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
        stage = .invite
        Task { await prepareInvites() }
    }

    /// Onboarding: ask for the number unless they're already findable, then introduce widgets.
    private func afterPicks() {
        if mm.contactDiscovery?.discoverable == true { continueToWidget() } else { stage = .findMe }
    }

    private func continueToWidget() {
        mm.beginOnboardingIntroductions()
    }

    private func redeemPasted(_ text: String?) async {
        guard let text, let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme != nil else {
            mm.showToast("That isn't an invite link. Copy the whole link from the message.", .danger)
            return
        }
        guard let runtime = mm.runtime else {
            mm.showToast("Invite links connect in the live app.", .neutral)
            return
        }
        guard let friendID = await runtime.connect(url.absoluteString) else { return }
        let person = mm.person(friendID)
        if !followed.contains(where: { $0.id == friendID }) { followed.append(person) }
        mm.showToast("You & \(person.firstName) are training partners", .friend)
    }

    private func prepareInvites() async {
        await mm.loadContactDiscovery()
        if inviteURL == nil { inviteURL = await mm.friendInviteURL() }
    }

    private func invite(_ contact: RollCallContact) {
        guard let inviteURL else {
            mm.showToast("Your link isn't ready yet. Try again in a moment.", .danger)
            Task { self.inviteURL = await mm.friendInviteURL() }
            return
        }
        let draft = RollCallInviteDraft(contact: contact,
            body: "Come roll with me on Mat Monkey. Tap this and we're training partners: \(inviteURL.absoluteString)")
        if !mm.isLive {
            // The demo never opens Messages.
            finishInvite(draft, sent: true)
        } else if MFMessageComposeViewController.canSendText() {
            composing = draft
        } else {
            sharing = draft
        }
    }

    private func finishInvite(_ draft: RollCallInviteDraft, sent: Bool) {
        composing = nil
        sharing = nil
        guard sent else { return }
        invited[draft.contact.id] = Date()
        RollCallInvites.save(invited)
        mm.showToast("Invite sent to \(draft.contact.name.split(separator: " ").first.map(String.init) ?? draft.contact.name)", .success)
    }

    static func names(_ firstNames: [String]) -> String {
        switch firstNames.count {
        case 0: ""
        case 1: firstNames[0]
        case 2...3: firstNames.dropLast().joined(separator: ", ") + " & " + firstNames.last!
        default: firstNames.prefix(2).joined(separator: ", ") + " & \(firstNames.count - 2) more"
        }
    }

    static func displayLink(_ url: URL) -> String {
        let text = (url.host ?? "") + url.path
        return text.count > 28 ? String(text.prefix(26)) + "…" : text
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

struct RollCallPrivacyNote: View {
    var icon = "lock"
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            MMIcon(icon, size: 20, color: MMColor.ink900)
            Text(text).mmFont(.body, 13, lineHeight: 1.4).foregroundStyle(MMColor.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: MMRadius.lg, style: .continuous).fill(MMColor.paper2))
        .accessibilityElement(children: .combine)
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

private struct RollCallInviteRow: View {
    let contact: RollCallContact
    let invitedAt: Date?
    let invite: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(initials)
                .mmFont(.display, 15, lineHeight: 1).foregroundStyle(MMColor.ink700)
                .frame(width: 44, height: 44)
                .background(Circle().fill(MMColor.paper3))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(contact.name).mmFont(.display, 16, tracking: -0.015, lineHeight: 1.2).foregroundStyle(MMColor.ink900).lineLimit(1)
                if let invitedAt {
                    HStack(spacing: 4) {
                        MMIcon("check", size: 13, weight: .bold, color: recent(invitedAt) ? MMColor.mint700 : MMColor.textTertiary)
                        Text(Self.invitedLabel(invitedAt))
                    }
                    .mmFont(.body, 12, recent(invitedAt) ? .semibold : nil)
                    .foregroundStyle(recent(invitedAt) ? MMColor.mint700 : MMColor.textTertiary)
                } else {
                    Text("From your contacts").mmFont(.body, 12).foregroundStyle(MMColor.textTertiary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if invitedAt == nil {
                MMButton("Invite", variant: .secondary, size: .sm, iconLeft: "send", action: invite)
                    .accessibilityLabel("Invite \(contact.name)")
            } else {
                Button("Invite again", action: invite)
                    .buttonStyle(.plain)
                    .mmFont(.display, 14, tracking: -0.02)
                    .foregroundStyle(MMColor.textSecondary)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(Capsule().fill(MMColor.paper2))
                    .frame(minHeight: MMLayout.tapTarget)
                    .accessibilityLabel("Invite \(contact.name) again")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(MMColor.borderSubtle).frame(height: 1) }
    }

    private var initials: String {
        contact.name.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
    }

    private func recent(_ date: Date) -> Bool { Date().timeIntervalSince(date) < 60 * 60 }

    static func invitedLabel(_ date: Date, now: Date = Date()) -> String {
        if now.timeIntervalSince(date) < 60 { return "Invited just now" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return "Invited " + formatter.localizedString(for: date, relativeTo: now)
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

// MARK: - Sending invites

struct RollCallInviteDraft: Identifiable {
    let contact: RollCallContact
    let body: String
    var id: String { contact.id }
}

/// Messages, addressed to the contact, with the invite prefilled. Mat Monkey never sends it.
private struct RollCallMessageComposer: UIViewControllerRepresentable {
    let draft: RollCallInviteDraft
    let finished: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finished: finished) }

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let controller = MFMessageComposeViewController()
        controller.recipients = [draft.contact.phone]
        controller.body = draft.body
        controller.messageComposeDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: MFMessageComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let finished: (Bool) -> Void
        init(finished: @escaping (Bool) -> Void) { self.finished = finished }

        func messageComposeViewController(_ controller: MFMessageComposeViewController, didFinishWith result: MessageComposeResult) {
            finished(result == .sent)
        }
    }
}

/// Devices that can't text (iPad, simulator) share the same message instead.
private struct RollCallShareSheet: UIViewControllerRepresentable {
    let text: String
    let finished: (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, _ in finished(completed) }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
