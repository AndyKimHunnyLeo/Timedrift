import SwiftUI
import GRDB

struct HeatmapCard: View {
    let cells: [[HeatmapCell]]
    let weekStart: Date
    let categoryColors: [Int64: Color]

    @State private var hoverText: String?

    var body: some View {
        CardContainer("When did you spend your time") {
            VStack(alignment: .leading, spacing: 8) {
                HeatmapView(cells: cells,
                            categoryColors: categoryColors,
                            weekStart: weekStart,
                            onHover: { cell in
                                Task { await loadBreakdown(for: cell) }
                            })
                if let text = hoverText {
                    Text(text)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text(" ").font(.caption)  // reserve space
                }
            }
        }
    }

    @MainActor
    private func loadBreakdown(for cell: HeatmapCell) async {
        let dbPool = DatabaseManager.shared.dbPool
        let items = (try? await dbPool.read { db in
            try ReportQueries.hourBreakdown(db,
                                            weekStart: weekStart,
                                            dayIndex: cell.dayIndex,
                                            hour: cell.hour,
                                            limit: 2)
        }) ?? []

        let cal = Calendar.current
        let dayLabel: String
        if let d = cal.date(byAdding: .day, value: cell.dayIndex, to: weekStart) {
            let fmt = DateFormatter(); fmt.dateFormat = "EEE"
            dayLabel = fmt.string(from: d)
        } else {
            dayLabel = ""
        }
        let hourLabel = String(format: "%02d:00", cell.hour)
        let durStr = formatDuration(cell.totalSeconds)
        let breakdown = items.isEmpty
            ? ""
            : " (" + items.map { "\($0.displayName) \(formatDuration($0.totalSeconds))" }.joined(separator: ", ") + ")"

        hoverText = "\(dayLabel) \(hourLabel) · \(durStr)\(breakdown)"
    }

    private func formatDuration(_ s: Int) -> String {
        let m = s / 60
        return "\(m)m"
    }
}
