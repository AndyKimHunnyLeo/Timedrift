import SwiftUI

struct WeekSummaryCard: View {
    let totals: CategoryTotals
    let previous: CategoryTotals
    let categoryNames: [String]  // ["Work", "Play", "Neutral"]

    var body: some View {
        CardContainer("Week summary") {
            VStack(alignment: .leading, spacing: 6) {
                row(categoryNames[0], totals.workSeconds, previous.workSeconds)
                row(categoryNames[1], totals.playSeconds, previous.playSeconds)
                row(categoryNames[2], totals.neutralSeconds, previous.neutralSeconds)
            }
        }
    }

    private func row(_ label: String, _ now: Int, _ prev: Int) -> some View {
        let delta = now - prev
        return HStack {
            Text(label).frame(width: 80, alignment: .leading)
            Text(format(now)).monospacedDigit().frame(width: 80, alignment: .leading)
            if delta != 0 {
                Text(deltaText(delta))
                    .font(.caption)
                    .foregroundStyle(delta > 0 ? .green : .secondary)
            }
        }
    }

    private func format(_ s: Int) -> String {
        let h = s / 3600
        let m = (s % 3600) / 60
        return "\(h)h \(String(format: "%02d", m))m"
    }

    private func deltaText(_ d: Int) -> String {
        let sign = d > 0 ? "▲" : "▼"
        return "\(sign) \(format(abs(d))) vs last week"
    }
}
