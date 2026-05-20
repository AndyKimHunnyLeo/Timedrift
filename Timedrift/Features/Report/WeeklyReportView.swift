import SwiftUI
import GRDB

struct WeeklyReportView: View {
    @StateObject var vm: WeeklyReportViewModel
    @State private var categoryColors: [Int64: Color] = [:]
    @State private var categoryNames: [String] = ["Work", "Play", "Neutral"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if let report = vm.report {
                    contentCards(for: report)
                } else if let reason = vm.emptyReason {
                    emptyState(for: reason)
                }
            }
            .padding(20)
        }
        .onAppear {
            vm.onAppear()
            loadCategoryColors()
        }
    }

    private var header: some View {
        HStack {
            Button { vm.goPrevious() } label: { Image(systemName: "chevron.left") }
            Text(weekTitle).font(.title3).bold()
            Button { vm.goNext() } label: { Image(systemName: "chevron.right") }
            Spacer()
            Button("This Week") { vm.goCurrent() }
        }
    }

    private var weekTitle: String {
        let cal = Calendar.current
        let end = cal.date(byAdding: .day, value: 6, to: vm.weekStart)!
        let fmt = DateFormatter(); fmt.dateFormat = "MMM d"
        let endFmt = DateFormatter(); endFmt.dateFormat = "MMM d, yyyy"
        return "\(fmt.string(from: vm.weekStart)) – \(endFmt.string(from: end))"
    }

    @ViewBuilder
    private func contentCards(for r: WeeklyReport) -> some View {
        WeekSummaryCard(totals: r.payload.totals,
                        previous: r.payload.previousTotals,
                        categoryNames: categoryNames)
        HeatmapCard(cells: r.payload.heatmap,
                    weekStart: r.weekStart,
                    categoryColors: categoryColors)
        HStack(alignment: .top, spacing: 16) {
            TopRankCard(title: "Top apps", items: r.payload.topApps)
            TopRankCard(title: "Top sites", items: r.payload.topSites)
        }
        DeepWorkCard(sessions: r.payload.deepWorkSessions)
        FragmentationCard(ratio: r.payload.fragmentationRatio)
        ChangesCard(newcomers: r.payload.newcomers, departed: r.payload.departed)
    }

    private func emptyState(for reason: ReportEmptyReason) -> some View {
        CardContainer("Not available yet") {
            emptyStateBody(for: reason)
        }
    }

    @ViewBuilder
    private func emptyStateBody(for reason: ReportEmptyReason) -> some View {
        switch reason {
        case .currentWeekNotReady(let readyAt):
            Text("This week's report will be ready at \(readyAtFormatted(readyAt)).")
        case .insufficientData:
            Text("Not enough tracking data for this week (need at least 3 days).")
        }
    }

    private func readyAtFormatted(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateStyle = .full
        fmt.timeStyle = .short
        return fmt.string(from: date)
    }

    private func loadCategoryColors() {
        let dbPool = DatabaseManager.shared.dbPool
        try? dbPool.read { db in
            let cats = try Category.fetchAll(db)
            var dict: [Int64: Color] = [:]
            var names = ["Work", "Play", "Neutral"]
            for c in cats {
                if let id = c.id { dict[id] = Color(hex: c.color) }
                if c.key == "work", names.indices.contains(0) { names[0] = c.displayName }
                if c.key == "play", names.indices.contains(1) { names[1] = c.displayName }
                if c.key == "neutral", names.indices.contains(2) { names[2] = c.displayName }
            }
            DispatchQueue.main.async {
                self.categoryColors = dict
                self.categoryNames = names
            }
        }
    }
}
