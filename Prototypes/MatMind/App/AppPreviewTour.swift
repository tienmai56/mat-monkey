#if DEBUG || MAT_MIND_PROTOTYPE
import Foundation

/// Sample state for recording the App Store app preview (`--app-preview`).
///
/// The prototype target only. It reuses the regular sample data with dates moved
/// next to today, so upcoming plans read as upcoming and last weekend's open mat
/// waits to be shared. What's-new sheets are answered up front so nothing covers
/// the screens being recorded. Nothing is saved or sent anywhere.
extension AppModel {
    static func appPreviewTour(now: Date = Date()) -> AppModel {
        let model = AppModel(live: false)
        model.loadAppPreviewTour(now: now)
        return model
    }

    func loadAppPreviewTour(now: Date = Date()) {
        guard !isLive, runtime == nil else { return }
        reset()
        let calendar = TrainingCalendar.calendar
        let today = calendar.startOfDay(for: now)

        func moved(_ session: Session, days: Int, hour: Int, minute: Int) -> Session {
            var session = session
            let day = calendar.date(byAdding: .day, value: days, to: today)!
            let start = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
            session.startsAt = start
            session.day = start.formatted(.dateTime.weekday(.abbreviated))
            session.date = calendar.component(.day, from: start)
            session.month = start.formatted(.dateTime.month(.abbreviated))
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.dateFormat = "h:mm a"
            session.time = formatter.string(from: start)
            return session
        }

        let schedule: [String: (days: Int, hour: Int, minute: Int)] = [
            "s2": (2, 19, 30), "s3": (3, 12, 15), "s1": (5, 10, 0),
        ]
        upcoming = SeedData.upcoming.map { (session: Session) -> Session in
            guard let slot = schedule[session.id] else { return session }
            return moved(session, days: slot.days, hour: slot.hour, minute: slot.minute)
        } + SeedData.calendarPlans

        var openMat = SeedData.toComplete
        openMat.title = "No-gi open mat"
        toComplete = moved(openMat, days: -1, hour: 10, minute: 0)

        // Nothing pops up over the recording.
        answerMonkeyPrompt()
        noteAnnouncementShown()
        isSignedIn = true
        setTab(.activity)
    }
}
#endif
