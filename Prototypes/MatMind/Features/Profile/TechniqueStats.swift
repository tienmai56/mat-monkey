import SwiftUI
import Charts

/// Invites the first technique log, then shows personal hit counts.
/// The same cards work below the interactive and read-only rhythm heatmaps.
struct TechniqueStatsSection: View {
    @Environment(AppModel.self) private var mm
    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date()

    var body: some View {
        let calendar = TrainingCalendar.calendar
        TechniqueHistoryView(logs: mm.quickLogs, hitsByID: mm.quickLogHitsByID,
                             day: calendar.startOfDay(for: now), calendar: calendar)
            .equatable()
            .id(mm.quickLogAccount)
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active { now = Date() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in now = Date() }
            .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in now = Date() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in now = Date() }
    }
}

/// Only changes to the aggregation inputs need to rebuild history.
private struct TechniqueHistoryView: View, Equatable {
    let logs: [QuickLog]
    let hitsByID: [String: [QuickLogHit]]
    let day: Date
    let calendar: Calendar

    var body: some View {
        TechniqueTrendList(history: TechniqueTrendHistory(logs: logs, hitsByID: hitsByID, now: day, calendar: calendar))
    }
}

private struct TechniqueTrendList: View {
    @Environment(AppModel.self) private var mm
    @State private var loggingDate: Date?
    @State private var selectedPeriods: [String: String] = [:]
    let history: TechniqueTrendHistory

    private func selection(for id: String) -> Binding<String> {
        Binding(get: { selectedPeriods[id] ?? "Weekly" }, set: { selectedPeriods[id] = $0 })
    }

    var body: some View {
        Group {
            if !history.trends.isEmpty || mm.quickTrainingLogEnabled {
                LazyVStack(alignment: .leading, spacing: MMSpace.s5) {
                    Text("Techniques").mmFont(.display, 18).foregroundStyle(MMColor.textPrimary)
                    if history.trends.isEmpty {
                        MMEmptyState(artwork: .techniques,
                                     title: "What did you hit?",
                                     message: "Your technique charts start with one log.",
                                     actionTitle: "Log hits", actionIcon: "plus") {
                            loggingDate = Date()
                        }
                        .disabled(mm.busy)
                        .accessibilityIdentifier("technique-empty-state")
                    } else {
                        ForEach(history.trends) { trend in
                            TechniqueTrendCard(trend: trend, currentDayIndex: history.currentDayIndex,
                                               currentMonthDayIndex: history.currentMonthDayIndex,
                                               period: selection(for: trend.id))
                        }
                    }
                }
                .padding(.horizontal, MMSpace.s6)
                .padding(.top, MMSpace.s6)
            }
        }
        .sheet(isPresented: Binding(get: { loggingDate != nil }, set: { if !$0 { loggingDate = nil } })) {
            if let date = loggingDate {
                QuickLogSheet(date: date) { loggingDate = nil }
            }
        }
    }
}

private struct TechniqueTrendCard: View {
    let trend: TechniqueTrend
    let currentDayIndex: Int
    let currentMonthDayIndex: Int
    @Binding var period: String

    private var isMonthly: Bool { period == "Monthly" }
    private var current: [Int] { isMonthly ? trend.thisMonth : trend.thisWeek }
    private var previous: [Int] { isMonthly ? trend.lastMonth : trend.lastWeek }
    private var currentTotal: Int { isMonthly ? trend.thisMonthTotal : trend.thisWeekTotal }
    private var previousTotal: Int { isMonthly ? trend.lastMonthTotal : trend.lastWeekTotal }
    private var todayIndex: Int { isMonthly ? currentMonthDayIndex : currentDayIndex }
    private var periodName: String { isMonthly ? "month" : "week" }
    private var lastDayIndex: Int { max(current.count, previous.count) - 1 }
    private var axisDays: [Int] {
        isMonthly ? [0, 7, 14, 21, lastDayIndex] : Array(0...6)
    }

    private var legend: some View {
        HStack(spacing: MMSpace.s6) {
            HStack(spacing: MMSpace.s3) {
                Capsule().fill(MMColor.accent).frame(width: MMSpace.s6, height: MMSpace.s1)
                Text("This \(periodName)")
            }
            HStack(spacing: MMSpace.s3) {
                HStack(spacing: MMSpace.s1) {
                    ForEach(0..<3) { _ in
                        Capsule().fill(MMColor.ink400).frame(width: MMSpace.s2, height: MMSpace.s1)
                    }
                }
                Text("Last \(periodName)")
            }
        }
        .mmFont(.body, 12)
        .foregroundStyle(MMColor.textSecondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("This \(periodName) is solid coral. Last \(periodName) is dashed.")
    }

    private var yCeiling: Double {
        let peak = max(current.max() ?? 0, previous.max() ?? 0)
        return max(2, ceil(Double(peak) / 2) * 2)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: MMSpace.s6) {
            HStack(alignment: .top, spacing: MMSpace.s5) {
                Text(trend.name)
                    .mmFont(.display, 18)
                    .foregroundStyle(MMColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: MMSpace.s2) {
                    Text("\(currentTotal) \(currentTotal == 1 ? "hit" : "hits") this \(periodName)")
                        .mmFont(.body, 13, .semibold).foregroundStyle(MMColor.textPrimary)
                    Text("\(previousTotal) last \(periodName)")
                        .mmFont(.body, 12).foregroundStyle(MMColor.textTertiary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            MMTabs(["Weekly", "Monthly"], selection: $period)
                .accessibilityLabel("\(trend.name) chart period")
            legend
            chart
                .frame(height: MMLayout.tapTarget * 3)
                .accessibilityLabel("\(trend.name), daily hits, \(isMonthly ? "by day of month" : "Monday to Sunday")")
                .accessibilityValue("\(currentTotal) hits so far this \(periodName); \(previousTotal) last \(periodName). This \(periodName) stops at today.")
        }
        .padding(MMSpace.s6)
        .mmCardSurface()
        .accessibilityElement(children: .contain)
    }

    private var chart: some View {
        Chart {
            ForEach(previous.indices, id: \.self) { day in
                LineMark(x: .value("Day", day), y: .value("Hits", previous[day]), series: .value("Period", "Previous"))
                    .foregroundStyle(MMColor.ink400)
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 4]))
                    .interpolationMethod(.linear)
            }
            ForEach(0...todayIndex, id: \.self) { day in
                LineMark(x: .value("Day", day), y: .value("Hits", current[day]), series: .value("Period", "Current"))
                    .foregroundStyle(MMColor.accent)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
                    .interpolationMethod(.linear)
            }
            PointMark(x: .value("Day", todayIndex), y: .value("Hits", current[todayIndex]))
                .foregroundStyle(MMColor.accent)
                .symbolSize(MMSpace.s8)
        }
        .chartXScale(domain: 0...lastDayIndex)
        .chartYScale(domain: 0...yCeiling)
        .chartLegend(.hidden)
        .chartXAxis {
            AxisMarks(values: axisDays) { value in
                AxisValueLabel {
                    if let day = value.as(Int.self), (0...lastDayIndex).contains(day) {
                        Text(isMonthly ? String(day + 1) : ["M", "T", "W", "T", "F", "S", "S"][day])
                            .font(MMFont.body(11)).foregroundStyle(MMColor.textTertiary)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, yCeiling / 2, yCeiling]) { value in
                AxisGridLine().foregroundStyle(MMColor.borderSubtle)
                AxisValueLabel {
                    if let count = value.as(Double.self) {
                        Text(count.formatted(.number.precision(.fractionLength(0))))
                            .font(MMFont.body(11)).foregroundStyle(MMColor.textTertiary)
                    }
                }
            }
        }
    }
}
