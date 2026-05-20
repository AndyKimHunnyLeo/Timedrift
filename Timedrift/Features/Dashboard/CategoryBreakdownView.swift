import SwiftUI

struct CategoryBreakdownView: View {
    let category: Category
    let apps: [AppUsage]
    let domains: [DomainUsage]
    let totalSeconds: TimeInterval

    private var color: Color { Color(hex: category.color) }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.lg) {
            header
            if apps.isEmpty && domains.isEmpty {
                Text("No detail available for this category yet.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            } else {
                if !apps.isEmpty {
                    section(title: "Apps", rows: apps.map { ($0.appName, $0.seconds) })
                }
                if !domains.isEmpty {
                    section(title: "Websites", rows: domains.map { ($0.domain, $0.seconds) })
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.lg)
                .fill(color.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.lg)
                .strokeBorder(color.opacity(0.15), lineWidth: 1)
        )
    }

    private var header: some View {
        HStack(spacing: DS.Spacing.sm) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text("WHY \(category.displayName.uppercased()) = \(formatDuration(totalSeconds))")
                .font(.cardLabel)
                .tracking(0.8)
                .foregroundStyle(color)
            Spacer()
        }
    }

    private func section(title: String, rows: [(String, TimeInterval)]) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            Text(title.uppercased())
                .font(.caption2.weight(.semibold))
                .tracking(0.8)
                .foregroundStyle(.secondary)
            VStack(spacing: 4) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack {
                        Text(row.0).lineLimit(1)
                        Spacer()
                        Text(formatDuration(row.1))
                            .font(.body.monospacedDigit())
                            .foregroundStyle(.primary)
                        Text(pctText(row.1))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 56, alignment: .trailing)
                    }
                }
            }
        }
    }

    private func pctText(_ seconds: TimeInterval) -> String {
        guard totalSeconds > 0 else { return "—" }
        let pct = (seconds / totalSeconds) * 100
        if pct < 1 && seconds > 0 { return "<1%" }
        return String(format: "%.0f%%", pct)
    }
}
