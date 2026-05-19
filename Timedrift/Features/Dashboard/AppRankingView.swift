import SwiftUI

struct AppRankingView: View {
    let apps: [AppUsage]
    let categories: [Category]

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            SectionHeader("Top Apps") {
                if !apps.isEmpty { CountPill(value: apps.count) }
            }

            if apps.isEmpty {
                emptyState
            } else {
                VStack(spacing: 2) {
                    ForEach(apps) { app in
                        row(for: app)
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        HStack(spacing: DS.Spacing.sm) {
            Image(systemName: "app.dashed")
                .foregroundStyle(.secondary)
            Text("No activity recorded yet today.")
                .foregroundStyle(.secondary)
                .font(.callout)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, DS.Spacing.md)
    }

    private func row(for app: AppUsage) -> some View {
        let category = categories.first(where: { $0.id == app.categoryId })
        let totalMax = apps.first?.seconds ?? 1
        let fraction = app.seconds / max(totalMax, 1)
        let color = Color(hex: category?.color ?? "#9E9E9E")
        let label = category?.displayName ?? "—"

        return RankingRow(
            name: app.appName,
            categoryColor: color,
            categoryLabel: label,
            seconds: app.seconds,
            fraction: fraction
        ) {
            AppIconBadge(name: app.appName, color: color)
        }
    }
}

private struct AppIconBadge: View {
    let name: String
    let color: Color

    private var initial: String {
        String(name.first ?? "?").uppercased()
    }

    var body: some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(color.opacity(0.18))
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(color.opacity(0.4), lineWidth: 0.5)
            )
            .overlay(
                Text(initial)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(color)
            )
            .frame(width: 20, height: 20)
    }
}
