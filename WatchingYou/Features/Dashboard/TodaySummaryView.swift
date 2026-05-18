import SwiftUI

struct TodaySummaryView: View {
    let summary: DaySummary
    let categories: [Category]

    var body: some View {
        HStack(spacing: 16) {
            ForEach(categories) { category in
                summaryCard(category: category,
                            seconds: summary.byCategory[category.id ?? -1] ?? 0)
            }
        }
    }

    private func summaryCard(category: Category, seconds: TimeInterval) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(category.displayName.uppercased())
                .font(.caption)
                .fontWeight(.bold)
                .foregroundStyle(Color(hex: category.color))
            Text(formatDuration(seconds))
                .font(.title)
                .fontWeight(.semibold)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(hex: category.color).opacity(0.1))
        .cornerRadius(10)
    }
}

func formatDuration(_ seconds: TimeInterval) -> String {
    let hours = Int(seconds) / 3600
    let minutes = (Int(seconds) % 3600) / 60
    return String(format: "%dh %02dm", hours, minutes)
}

extension Color {
    init(hex: String) {
        var trimmed = hex.uppercased()
        if trimmed.hasPrefix("#") { trimmed.removeFirst() }
        var rgb: UInt64 = 0
        Scanner(string: trimmed).scanHexInt64(&rgb)
        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >>  8) & 0xFF) / 255.0
        let b = Double( rgb        & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
