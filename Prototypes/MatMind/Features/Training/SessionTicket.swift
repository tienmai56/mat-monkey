import SwiftUI

private struct DashedLine: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        return p
    }
}

/// Signature motif: a session card with a tinted date stub, a dashed tear
/// line and punched notches. The stub uses the organizer's friend hue.
struct SessionTicket: View {
    @Environment(AppModel.self) private var mm
    let session: Session
    var big = false
    /// Background behind the card, for the punched notches.
    var notchColor: Color = MMColor.bgApp
    /// Leaves room at the top right for an overlaid options ("…") button.
    var reservesMenuSpace = false
    /// Keeps completed cards in the action layout without a redundant status tag.
    var completionStatus: TrainingCompletionStatus? = nil
    /// Training can replace the host label with a session-specific completion action.
    var onComplete: (() -> Void)? = nil
    /// Memory and private check-in actions remain available after they are completed.
    var onShareMemory: (() -> Void)? = nil
    var onCheckIn: (() -> Void)? = nil
    var memoryShared = false
    var checkedIn = false
    /// Crew tickets use only the host name, matching the minimal Activity layout.
    var showsHostNameOnly = false
    var onTap: (() -> Void)?

    var body: some View {
        if let onTap {
            ticket
                .contentShape(Rectangle())
                .onTapGesture(perform: onTap)
                .accessibilityAction(named: Text("Open session"), onTap)
        } else {
            ticket
        }
    }

    private var ticket: some View {
        let organizer = mm.person(session.organizer)
        let hue: FriendHue = session.organizer == "me" ? .coral : organizer.hue
        // Discovery snapshots can omit participant rows. The known host still
        // belongs in the avatar stack without inventing an RSVP in the model.
        let avatarIDs = [session.organizer] + session.going.filter { $0 != session.organizer }
        let going = avatarIDs.map { mm.person($0).avatar }
        let stubWidth: CGFloat = big ? 96 : 84
        return HStack(spacing: 0) {
            VStack(spacing: 0) {
                Text(session.day.uppercased()).mmFont(.display, 13, tracking: 0.04, lineHeight: 1)
                Text("\(session.date)").mmFont(.display, big ? 48 : 40, tracking: -0.04, lineHeight: 1)
                    .padding(.top, 4)
                    .padding(.bottom, 2)
                Text(session.month).mmFont(.body, 12, .bold, lineHeight: 1)
            }
            .foregroundStyle(hue.ink)
            .padding(.vertical, 16)
            .frame(width: stubWidth)
            .frame(maxHeight: .infinity)
            .background(hue.tint)

            DashedLine()
                .stroke(MMColor.ink200, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                .frame(width: 2)
                .padding(.vertical, 10)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 6) {
                    Text(session.title).mmFont(.display, 18, lineHeight: 1.15).foregroundStyle(MMColor.ink900)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if session.status(of: "me") == .invited {
                        MMBadge("Invite", variant: .warning, dot: true)
                    }
                }
                .padding(.trailing, reservesMenuSpace ? 30 : 0)
                HStack(spacing: 6) {
                    MMIcon("clock", size: 14, color: MMColor.textTertiary)
                    Text(session.time).mmFont(.body, 13, .medium, lineHeight: 1).foregroundStyle(MMColor.textSecondary)
                        .fixedSize()
                    MMIcon("map-pin", size: 14, color: MMColor.textTertiary).padding(.leading, 4)
                    Text(session.gym).mmFont(.body, 13, .medium, lineHeight: 1).foregroundStyle(MMColor.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Group {
                    if onComplete != nil || onShareMemory != nil || onCheckIn != nil || completionStatus != nil {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: MMSpace.s4) {
                                MMAvatarStack(people: going, size: 28, ring: .white)
                                    .fixedSize()
                                Spacer(minLength: MMSpace.s2)
                                completionAccessory
                            }
                            VStack(alignment: .trailing, spacing: MMSpace.s4) {
                                MMAvatarStack(people: going, size: 28, ring: .white)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                completionAccessory
                            }
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    } else {
                        HStack {
                            MMAvatarStack(people: going, size: 28, ring: .white)
                            Spacer(minLength: 4)
                            PersonProfileButton(person: organizer) {
                                Text(session.organizer == "me" ? "You host" : (showsHostNameOnly ? organizer.firstName : "by \(organizer.firstName)"))
                                    .mmFont(.body, 12, .semibold, lineHeight: 1).foregroundStyle(MMColor.textTertiary)
                            }
                        }
                    }
                }
                .padding(.top, 4)
            }
            .padding(.vertical, 14)
            .padding(.leading, 16)
            .padding(.trailing, 14)
        }
        .fixedSize(horizontal: false, vertical: true)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .mmCardSurface(radius: 24)
        .overlay(alignment: .topLeading) {
            Circle().fill(notchColor).frame(width: 18, height: 18).offset(x: stubWidth - 8, y: -9)
        }
        .overlay(alignment: .bottomLeading) {
            Circle().fill(notchColor).frame(width: 18, height: 18).offset(x: stubWidth - 8, y: 9)
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var completionAccessory: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: MMSpace.s3) { cardActions }
            VStack(alignment: .trailing, spacing: 0) { cardActions }
        }
    }

    @ViewBuilder
    private var cardActions: some View {
        if completionStatus != nil {
            if let onShareMemory {
                cardAction(memoryShared ? "View memory" : "Share a memory",
                           label: memoryShared ? "View memory from \(session.title)" : "Share a memory from \(session.title)",
                           variant: memoryShared ? .secondary : .primary, action: onShareMemory)
            }
            if let onCheckIn {
                cardAction(checkedIn ? "Checked in" : "Check in",
                           label: checkedIn ? "Checked in for \(session.title). Review or edit check-in" : "Check in on bad habits for \(session.title)",
                           variant: checkedIn ? .success : .secondary, icon: checkedIn ? "check" : nil, action: onCheckIn)
            }
        } else if let onComplete {
            cardAction("Complete & Share", label: "Complete and share \(session.title)", variant: .primary, action: onComplete)
        }
    }

    private func cardAction(_ title: String, label: String, variant: MMButtonVariant, icon: String? = nil, action: @escaping () -> Void) -> some View {
        MMButton(title, variant: variant, size: .sm, iconLeft: icon, action: action)
        .frame(minHeight: MMLayout.tapTarget)
        .contentShape(Rectangle())
        .fixedSize(horizontal: true, vertical: false)
        .disabled(mm.busy)
        .accessibilityLabel(label)
    }
}
