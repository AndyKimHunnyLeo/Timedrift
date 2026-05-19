import SwiftUI

struct TodaySummaryView: View {
    let summary: DaySummary
    let categories: [Category]

    private var totalSeconds: TimeInterval {
        categories.reduce(0) { acc, cat in
            acc + (summary.byCategory[cat.id ?? -1] ?? 0)
        }
    }

    var body: some View {
        if totalSeconds <= 0 {
            HStack {
                Image(systemName: "moon.zzz")
                    .foregroundStyle(.secondary)
                Text("No activity yet today.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
                Spacer()
            }
            .padding(DS.Spacing.lg)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.md)
                    .fill(DS.Surface.muted)
            )
        } else {
            HStack(spacing: DS.Spacing.lg) {
                ForEach(categories) { category in
                    summaryCard(
                        category: category,
                        seconds: summary.byCategory[category.id ?? -1] ?? 0
                    )
                }
            }
        }
    }

    private func summaryCard(category: Category, seconds: TimeInterval) -> some View {
        SummaryCard(
            category: category,
            seconds: seconds,
            total: totalSeconds
        )
    }
}

private struct SummaryCard: View {
    let category: Category
    let seconds: TimeInterval
    let total: TimeInterval

    @State private var isHovering: Bool = false

    private var color: Color { Color(hex: category.color) }

    private var percentText: String {
        guard total > 0 else { return "—" }
        let pct = (seconds / total) * 100
        if pct < 1 && seconds > 0 { return "<1% of today" }
        return String(format: "%.0f%% of today", pct)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            HStack(spacing: DS.Spacing.sm) {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
                Text(category.displayName.uppercased())
                    .font(.cardLabel)
                    .tracking(0.8)
                    .foregroundStyle(color)
            }

            Text(formatDuration(seconds))
                .font(.cardValue)
                .foregroundStyle(.primary)

            Text(percentText)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.lg)
                .fill(
                    LinearGradient(
                        colors: [
                            color.opacity(0.12),
                            color.opacity(0.04)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.lg)
                .strokeBorder(color.opacity(0.25), lineWidth: 1)
        )
        .scaleEffect(isHovering ? 1.01 : 1.0)
        .shadow(color: color.opacity(isHovering ? 0.18 : 0.0),
                radius: isHovering ? 10 : 0,
                x: 0, y: 4)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovering = hovering
            }
        }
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
