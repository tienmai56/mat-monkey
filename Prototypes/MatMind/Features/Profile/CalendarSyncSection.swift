import AuthenticationServices
import SwiftUI
import UIKit

/// Account sheet: Add to my calendar. A switch in the Find me by number style; when on,
/// a paper-2 card picks Apple or Google Calendar and says what's on the calendar now.
struct CalendarSyncSection: View {
    @Environment(AppModel.self) private var mm
    @Environment(\.openURL) private var openURL
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let sync = mm.calendarSync
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Add to my calendar")
                    .mmFont(.display, 14, .bold, tracking: 0, lineHeight: 1.2)
                    .foregroundStyle(MMColor.textPrimary)
                Spacer(minLength: 0)
                MMSwitch(isOn: Binding(get: { sync.isOn }, set: { on in
                    sync.setOn(on)
                    if on { mm.syncCalendar() }
                }))
                .accessibilityLabel("Add to my calendar")
                .accessibilityHint("Puts sessions you plan or join on your calendar.")
            }
            Text("Sessions you plan or join go on your calendar, and move when plans change.")
                .mmFont(.body, 13, lineHeight: 1.4)
                .foregroundStyle(MMColor.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            if sync.isOn {
                choices(sync)
                    .padding(.top, 4)
                    .transition(.opacity)
            } else if sync.cleanupPending {
                Text("Some sessions still need to be removed from your calendar. Open Mat Monkey while online to retry.")
                    .mmFont(.body, 13, lineHeight: 1.4)
                    .foregroundStyle(MMColor.textSecondary)
                if sync.googleCleanupNeedsConnection {
                    MMButton("Reconnect Google Calendar", variant: .secondary) {
                        sync.connectGoogle { url, scheme in
                            try await webAuthenticationSession.authenticate(
                                using: url, callbackURLScheme: scheme, preferredBrowserSession: .ephemeral)
                        }
                    }
                    .disabled(sync.connectingGoogle)
                }
            }
        }
        .animation(MMMotion.easeOut(), value: sync.isOn)
        .onChange(of: phase) { _, phase in
            // Back from iOS Settings: calendar access may have just been turned on.
            if phase == .active { sync.refreshAccess() }
        }
    }

    private func choices(_ sync: CalendarSync) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(CalendarProvider.allCases, id: \.self) { provider in
                MMRadio(isSelected: sync.provider == provider, label: provider.name, description: provider.detail) {
                    sync.choose(provider)
                    mm.syncCalendar()
                }
            }
            Rectangle().fill(MMColor.borderDefault).frame(height: 1)
            status(sync)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: MMRadius.lg, style: .continuous).fill(MMColor.paper2))
    }

    @ViewBuilder
    private func status(_ sync: CalendarSync) -> some View {
        switch sync.status {
        case .synced(let count):
            note("circle-check", color: MMColor.mint700, text: count == 0
                 ? "All set. New plans will show up on \(sync.provider.name)."
                 : "\(count) upcoming \(count == 1 ? "session" : "sessions") on \(sync.provider.name)")
        case .idle:
            note("calendar", color: MMColor.textTertiary, text: "Adding your sessions to \(sync.provider.name)…")
        case .appleAccessOff:
            VStack(alignment: .leading, spacing: 6) {
                note("circle-alert", color: MMColor.coral700,
                     text: "Calendar access is off for Mat Monkey, so your sessions can't be added.")
                MMButton("Turn on in Settings", variant: .ghost, iconLeft: "calendar") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .padding(.leading, -10)
            }
        case .googleNotConnected:
            VStack(alignment: .leading, spacing: 14) {
                Text("Connect your Google account once. We only add and update Mat Monkey sessions, nothing else on your calendar.")
                    .mmFont(.body, 13, lineHeight: 1.4)
                    .foregroundStyle(MMColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                MMButton(sync.connectingGoogle ? "Connecting…" : "Connect Google Calendar", variant: .secondary, fullWidth: true) {
                    sync.connectGoogle { url, scheme in
                        try await webAuthenticationSession.authenticate(
                            using: url, callbackURLScheme: scheme, preferredBrowserSession: .ephemeral)
                    }
                }
                .disabled(sync.connectingGoogle)
            }
        case .googleUnavailable:
            note("circle-alert", color: MMColor.textTertiary, text: "Google Calendar isn't available in this version yet.")
        case .failed(let message):
            VStack(alignment: .leading, spacing: 14) {
                note("circle-alert", color: MMColor.coral700, text: message)
                MMButton("Try again", variant: .secondary) {
                    if sync.provider == .google, !sync.googleConnected {
                        sync.connectGoogle { url, scheme in
                            try await webAuthenticationSession.authenticate(
                                using: url, callbackURLScheme: scheme, preferredBrowserSession: .ephemeral)
                        }
                    } else {
                        sync.refreshAccess()
                    }
                }
                .disabled(sync.connectingGoogle)
            }
        }
    }

    private func note(_ icon: String, color: Color, text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            MMIcon(icon, size: 14, color: color).padding(.top, 2)
            Text(text)
                .mmFont(.body, 13, lineHeight: 1.4)
                .foregroundStyle(color)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
