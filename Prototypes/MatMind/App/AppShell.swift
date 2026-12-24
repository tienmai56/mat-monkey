import SwiftUI
import os.signpost

struct MMAppShell: View {
    @Environment(AppModel.self) private var mm

    var body: some View {
        @Bindable var mm = mm
        Group {
            if mm.isSignedIn {
                NavigationStack(path: $mm.path) {
                    TabRoot()
                        .id(mm.quickLogAccount)
                        .navigationDestination(for: Route.self) { route in
                            destination(route)
                        }
                }
                .transition(.opacity)
                .modifier(MonkeyPresentation())
            } else {
                WelcomeScreen()
                    .transition(.opacity)
            }
        }
        .modifier(ShellToast())
        .modifier(ProfileOnboardingPresentation())
        .fullScreenCover(item: $mm.monthReviewOpen) { period in
            MonthReviewStory(period: period)
                .environment(mm)
                .environment(\.allowsSamplePhotos, !mm.isLive)
                .modifier(ShellToast())
        }
#if DEBUG || MAT_MIND_PROTOTYPE
        .sheet(isPresented: $mm.showDemoPanel) {
            if !mm.isLive { DemoPanel() }
        }
#endif
        .environment(\.allowsSamplePhotos, !mm.isLive)
    }

    @ViewBuilder
    private func destination(_ route: Route) -> some View {
        switch route {
        case let .post(id, menu, focus): PostDetailScreen(id: id, openMenu: menu, focusComment: focus)
        case let .session(id, focus): SessionDetailScreen(id: id, initialFocus: focus)
        case let .create(past, friend, focus): CreateScreen(startPast: past, friend: friend, initialFocus: focus)
        case let .complete(id): CompleteScreen(id: id)
        case let .reflection(id, afterCompletion): PrivateReflectionScreen(id: id, afterCompletion: afterCompletion)
        // Training partners get the same profile as everyone else, plus your streak and Invite.
        case let .friend(id): PersonProfileScreen(id: id)
        case .friends: FriendsScreen(pushed: true)
        case let .goal(id): GoalDetailScreen(id: id)
        case let .badHabit(id): BadHabitDetailScreen(id: id)
        case let .sharedGoal(id): SharedGoalScreen(id: id)
        case let .qr(scan): QRScreen(startOnScan: scan)
        case .notifications(let invites): NotificationsScreen(startsOnInvites: invites)
        case .people: PeopleSearchScreen()
        case let .person(id): PersonProfileScreen(id: id)
        case let .partners(id): PartnersListScreen(id: id)
        case .openMats: OpenMatsScreen()
        case let .openMat(id): OpenMatFormScreen(id: id)
        case .openMatReview: OpenMatReviewScreen()
        case let .openMatDetail(id): OpenMatDetailScreen(id: id)
        case let .openMatFeedback(id): OpenMatFeedbackScreen(id: id)
        }
    }
}

/// Profile setup flows directly into widgets, bad habits and monkey stamps. Contact matching runs
/// afterward in the background and feeds Activity's existing suggestion card.
private struct ProfileOnboardingPresentation: ViewModifier {
    @Environment(AppModel.self) private var mm
    @State private var showStampsAfterIntroduction = false

    func body(content: Content) -> some View {
        @Bindable var mm = mm
        content
            .sheet(isPresented: $mm.onboardingIntroductionVisible, onDismiss: {
                let showStamps = showStampsAfterIntroduction
                showStampsAfterIntroduction = false
                let account = mm.quickLogAccount
                guard mm.dismissOnboardingIntroduction(showStamps: showStamps) else { return }
                Task { @MainActor in
                    do { try await Task.sleep(for: .seconds(0.35)) } catch { return }
                    mm.resumeOnboardingIntroduction(account: account)
                }
            }) {
                ProfileOnboardingIntroduction(onShowStamps: {
                    showStampsAfterIntroduction = true
                    mm.onboardingIntroductionVisible = false
                }, onLater: { mm.onboardingIntroductionVisible = false })
            }
    }
}

private struct ProfileOnboardingIntroduction: View {
    @Environment(AppModel.self) private var mm
    var onShowStamps: () -> Void
    var onLater: () -> Void

    var body: some View {
        switch mm.onboardingIntroduction {
        case .widgets:
            WidgetPromptSheet(onDone: { mm.continueOnboardingAfterWidgets() })
        case .habits:
            BadHabitIntroductionSheet(monkey: mm.me.monkey, onboarding: true,
                                     onClose: mm.continueOnboardingAfterHabits,
                                     onFinish: mm.continueOnboardingAfterHabits)
        case .stamps:
            CalendarStampPromptSheet(onboarding: true, onShowCalendar: onShowStamps, onLater: onLater)
        }
    }
}

/// Members who joined before monkeys get one invitation on Activity once the feed is up,
/// and members whose monkey predates extras get one new-gear sheet the same way;
/// the builder opens over whatever screen is showing and closes back onto it.
/// Existing members without a confirmed phone come first, then the Stats Activity stamp introduction;
/// older invitations wait for later launches.
/// One of these sheets per launch, so they never stack.
private struct MonkeyPresentation: ViewModifier {
    @Environment(AppModel.self) private var mm
    @Environment(\.scenePhase) private var scenePhase
    @State private var buildAfterPrompt = false
    @State private var tryOnAfterPrompt = false
    @State private var showCalendarAfterPrompt = false
    @State private var phoneDiscoveryAccount: String?
    @State private var calendarStampAccount: String?
    @State private var habitIntroductionAccount: String?
    @State private var showHabitsAfterPrompt = false
    // The installed app uses UIKit's SceneDelegate + UIHostingController. Its SwiftUI
    // scenePhase may remain inactive, so use UIApplication for presentation readiness.
    @State private var applicationActive = false

    func body(content: Content) -> some View {
        @Bindable var mm = mm
        content
            .onAppear { applicationActive = UIApplication.shared.applicationState == .active }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                applicationActive = true
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
                applicationActive = false
            }
            .task(id: mm.shouldAskForPhoneDiscovery && applicationActive) {
                guard mm.shouldAskForPhoneDiscovery, applicationActive else { return }
                do { try await Task.sleep(for: .seconds(1.2)) } catch { return }
                guard mm.shouldAskForPhoneDiscovery, applicationActive else { return }
                phoneDiscoveryAccount = mm.quickLogAccount
                mm.phoneDiscoveryPromptVisible = true
            }
            .sheet(isPresented: $mm.phoneDiscoveryPromptVisible, onDismiss: {
                // Both Maybe later and a swipe retire this invitation. A successful
                // confirmation also comes through here after discovery is switched on.
                guard mm.isSignedIn, mm.quickLogAccount == phoneDiscoveryAccount else { return }
                mm.answerPhoneDiscoveryPrompt()
            }) {
                PhoneDiscoveryPromptSheet(
                    onDone: { mm.phoneDiscoveryPromptVisible = false },
                    onLater: { mm.phoneDiscoveryPromptVisible = false }
                )
                .onAppear { mm.noteAnnouncementShown() }
            }
            .task(id: mm.shouldAnnounceCalendarStamp && applicationActive) {
                guard mm.shouldAnnounceCalendarStamp, applicationActive else { return }
                do { try await Task.sleep(for: .seconds(1.2)) } catch { return }
                guard mm.shouldAnnounceCalendarStamp, applicationActive else { return }
                calendarStampAccount = mm.quickLogAccount
                mm.calendarStampPromptVisible = true
            }
            .sheet(isPresented: $mm.calendarStampPromptVisible, onDismiss: {
                let showCalendar = showCalendarAfterPrompt
                showCalendarAfterPrompt = false
                // A sign-out can dismiss the sheet while a different account loads.
                guard mm.isSignedIn, mm.quickLogAccount == calendarStampAccount else { return }
                // Both buttons and swipe dismissal remember the introduction.
                mm.answerCalendarStampPrompt()
                if showCalendar { mm.showActivityCalendar() }
            }) {
                CalendarStampPromptSheet(
                    onShowCalendar: { showCalendarAfterPrompt = true; mm.calendarStampPromptVisible = false },
                    onLater: { mm.calendarStampPromptVisible = false }
                )
                // Count an announcement only when SwiftUI actually presents its content.
                .onAppear { mm.noteAnnouncementShown() }
            }
            .task(id: mm.shouldIntroduceHabits && applicationActive) {
                guard mm.shouldIntroduceHabits, applicationActive else { return }
                do { try await Task.sleep(for: .seconds(1.2)) } catch { return }
                guard mm.shouldIntroduceHabits, applicationActive else { return }
                habitIntroductionAccount = mm.quickLogAccount
                mm.habitIntroductionVisible = true
            }
            .sheet(isPresented: $mm.habitIntroductionVisible, onDismiss: {
                let showStats = showHabitsAfterPrompt
                showHabitsAfterPrompt = false
                guard mm.isSignedIn, mm.quickLogAccount == habitIntroductionAccount else { return }
                mm.finishHabitIntroduction(showStats: showStats)
            }) {
                BadHabitIntroductionSheet(monkey: mm.me.monkey, onClose: {
                    mm.habitIntroductionVisible = false
                }, onFinish: {
                    showHabitsAfterPrompt = true
                    mm.habitIntroductionVisible = false
                })
                .onAppear { mm.noteAnnouncementShown() }
            }
            .task(id: mm.shouldAskForMonkey) {
                guard mm.shouldAskForMonkey else { return }
                // Let the feed settle before asking.
                try? await Task.sleep(for: .seconds(1.2))
                if mm.shouldAskForMonkey { mm.noteAnnouncementShown(); mm.monkeyPromptVisible = true }
            }
            .sheet(isPresented: $mm.monkeyPromptVisible, onDismiss: {
                // Swiping the sheet away counts as Maybe later.
                mm.answerMonkeyPrompt()
                if buildAfterPrompt { buildAfterPrompt = false; mm.editingMonkey = true }
            }) {
                MonkeyPromptSheet(
                    onBuild: { buildAfterPrompt = true; mm.monkeyPromptVisible = false },
                    onLater: { mm.monkeyPromptVisible = false }
                )
            }
            .task(id: mm.shouldAnnounceExtras) {
                guard mm.shouldAnnounceExtras else { return }
                try? await Task.sleep(for: .seconds(1.2))
                if mm.shouldAnnounceExtras { mm.noteAnnouncementShown(); mm.extrasPromptVisible = true }
            }
            .sheet(isPresented: $mm.extrasPromptVisible, onDismiss: {
                // Swiping the sheet away counts as Maybe later.
                mm.answerExtrasPrompt()
                if tryOnAfterPrompt {
                    tryOnAfterPrompt = false
                    mm.monkeyEditorStartsOnExtras = true
                    mm.editingMonkey = true
                }
            }) {
                MonkeyExtrasSheet(
                    onTryOn: { tryOnAfterPrompt = true; mm.extrasPromptVisible = false },
                    onLater: { mm.extrasPromptVisible = false }
                )
            }
            .task(id: scenePhase) {
                // Someone may have added or removed the widget while the app was away.
                if scenePhase == .active { mm.refreshWidgetPresence() }
                if scenePhase == .background { mm.settleOpenMatsConfirmation() }
            }
            .task(id: mm.shouldAnnounceWidget) {
                guard mm.shouldAnnounceWidget else { return }
                try? await Task.sleep(for: .seconds(1.2))
                if mm.shouldAnnounceWidget { mm.noteAnnouncementShown(); mm.widgetPromptVisible = true }
            }
            .sheet(isPresented: $mm.widgetPromptVisible, onDismiss: {
                // Swiping the sheet away counts as Maybe later.
                mm.answerWidgetPrompt()
            }) {
                WidgetPromptSheet(onDone: { mm.widgetPromptVisible = false })
            }
            .fullScreenCover(isPresented: $mm.editingMonkey, onDismiss: {
                mm.monkeyEditorStartsOnExtras = false
            }) {
                MonkeyEditScreen()
            }
    }
}

/// The four tabs plus the custom tab bar. Pushed screens cover the bar.
struct TabRoot: View {
    @Environment(AppModel.self) private var mm

    private static let latencyLog = OSLog(subsystem: "MatMonkey", category: "Navigation")

    var body: some View {
        @Bindable var mm = mm
        TabView(selection: $mm.tab) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                destination(tab)
                    .toolbar(.hidden, for: .tabBar)
                    .onAppear {
                        os_signpost(.event, log: Self.latencyLog, name: "Tab appeared", "%{public}@", tab.rawValue)
                    }
                    .tabItem { Text(tab.rawValue) }
                    .tag(tab)
            }
        }
        // Activity and Stats share this board. Warm it once across tab changes.
        .task(id: mm.me.gym) { await mm.loadOpenMats() }
        .overlay(alignment: .bottom) {
            MMTabBar(
                items: [
                    MMTabBarItem(id: AppTab.activity.rawValue, label: "Activity", icon: "house"),
                    MMTabBarItem(id: AppTab.training.rawValue, label: "Training", icon: "calendar"),
                    MMTabBarItem(id: AppTab.goals.rawValue, label: "Goals", icon: "notebook-pen"),
                    // Stats still contains your profile and friends.
                    MMTabBarItem(id: AppTab.profile.rawValue, label: "Stats", icon: "user"),
                ],
                selection: Binding(
                    get: { mm.tab.rawValue },
                    set: {
                        let tab = AppTab(rawValue: $0) ?? .activity
                        os_signpost(.event, log: Self.latencyLog, name: "Tab tapped", "%{public}@", tab.rawValue)
                        mm.setTab(tab)
                        mm.runtime?.track("navigation_clicked", screen: tab == .profile ? "stats" : tab.rawValue, properties: ["tab_id": tab == .profile ? "stats" : tab.rawValue])
                    }
                ),
                centerAction: { mm.go(.create()) }
            )
            // 86pt including the home-indicator area, as specced.
            .ignoresSafeArea(edges: .bottom)
        }
        .toolbar(.hidden, for: .navigationBar)
    }
    @ViewBuilder
    private func destination(_ tab: AppTab) -> some View {
        switch tab {
        case .activity: ActivityScreen()
        case .training: TrainingScreen()
        case .goals: GoalsScreen()
        case .profile: ProfileScreen()
        }
    }

}

// Pushed screens hide the system navigation bar (they draw their own headers),
// which would otherwise also disable the edge-swipe back gesture. Keep it on.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}

/// Top toasts on each presentation surface: app, sheets and full-screen covers.
struct ShellToast: ViewModifier {
    @Environment(AppModel.self) private var mm

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let toast = mm.toast, !toast.inline {
                    MMToast(message: toast.message, variant: toast.variant,
                            actionLabel: mm.canUndoTrainingToast(toast.id) ? "Undo" : nil,
                            action: mm.canUndoTrainingToast(toast.id) ? { _ = mm.undoTrainingToastNow(toast.id) } : nil)
                        .padding(.horizontal, 12)
                        .padding(.top, 6)
                        .id(toast.id)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .onTapGesture { mm.toast = nil }
                }
            }
            .animation(MMMotion.bounce(MMMotion.slow), value: mm.toast)
    }
}
