import SwiftUI

struct HistoryView: View {
    @StateObject private var viewModel = HistoryViewModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.xxl) {
                pageHeader
                rangePicker
                if isCustom { customRangeEditor }
                rangeBanner
                summaryCards
                perCategoryBreakdown
            }
            .padding(DS.Spacing.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 900, minHeight: 600)
    }

    // MARK: Header

    private var pageHeader: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text("History")
                .font(.system(.largeTitle, design: .default).weight(.bold))
            Text("How you spent your time across a range of days.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Range picker

    private var rangePicker: some View {
        HStack(spacing: DS.Spacing.sm) {
            rangeChip(title: "Last 7 days",  isOn: matches(.last7Days))  { viewModel.range = .last7Days }
            rangeChip(title: "Last 30 days", isOn: matches(.last30Days)) { viewModel.range = .last30Days }
            rangeChip(title: "Last 90 days", isOn: matches(.last90Days)) { viewModel.range = .last90Days }
            rangeChip(title: "Custom",       isOn: isCustom)             { viewModel.applyCustomRange() }
            Spacer()
        }
    }

    private func rangeChip(title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.callout.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(isOn ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.10))
                )
                .overlay(
                    Capsule().strokeBorder(
                        isOn ? Color.accentColor.opacity(0.45) : Color.clear,
                        lineWidth: 1
                    )
                )
                .foregroundStyle(isOn ? Color.accentColor : Color.primary)
        }
        .buttonStyle(.plain)
    }

    private var customRangeEditor: some View {
        HStack(spacing: DS.Spacing.md) {
            DatePicker("From",
                       selection: $viewModel.customStart,
                       in: ...Date(),
                       displayedComponents: .date)
            DatePicker("To",
                       selection: $viewModel.customEnd,
                       in: viewModel.customStart...Date(),
                       displayedComponents: .date)
            Button("Apply") { viewModel.applyCustomRange() }
                .buttonStyle(.bordered)
            Spacer()
        }
        .padding(DS.Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.md)
                .fill(DS.Surface.muted)
        )
    }

    private var rangeBanner: some View {
        let interval = viewModel.resolvedInterval
        let days = max(1, Calendar.current.dateComponents([.day], from: interval.start, to: interval.end).day ?? 1)
        let total = viewModel.summary.totalSeconds
        return HStack(spacing: DS.Spacing.lg) {
            VStack(alignment: .leading, spacing: 2) {
                Text(rangeText(interval))
                    .font(.callout.weight(.semibold))
                Text("\(days) day\(days == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(formatDuration(total))
                    .font(.title3.weight(.semibold).monospacedDigit())
                Text("total tracked")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(DS.Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.md)
                .fill(DS.Surface.muted)
        )
    }

    // MARK: Summary

    private var summaryCards: some View {
        let total = viewModel.summary.totalSeconds
        return Group {
            if total <= 0 {
                emptyState
            } else {
                HStack(spacing: DS.Spacing.lg) {
                    ForEach(viewModel.categories) { category in
                        HistorySummaryCard(
                            category: category,
                            seconds: viewModel.summary.byCategory[category.id ?? -1] ?? 0,
                            total: total
                        )
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        HStack(spacing: DS.Spacing.sm) {
            Image(systemName: "moon.zzz")
                .foregroundStyle(.secondary)
            Text("No activity recorded in this range.")
                .foregroundStyle(.secondary)
                .font(.callout)
            Spacer()
        }
        .padding(DS.Spacing.lg)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.md)
                .fill(DS.Surface.muted)
        )
    }

    // MARK: Per-category breakdown

    private var perCategoryBreakdown: some View {
        let sortedCategories = viewModel.categories
            .filter { ((viewModel.summary.byCategory[$0.id ?? -1] ?? 0) > 0) }
            .sorted { lhs, rhs in
                (viewModel.summary.byCategory[lhs.id ?? -1] ?? 0)
                    > (viewModel.summary.byCategory[rhs.id ?? -1] ?? 0)
            }

        return VStack(alignment: .leading, spacing: DS.Spacing.xl) {
            ForEach(sortedCategories) { category in
                let id = category.id ?? -1
                let apps = viewModel.topAppsByCategory[id] ?? []
                if !apps.isEmpty {
                    CategoryAppsSection(category: category, apps: apps)
                }
            }
        }
    }

    // MARK: Helpers

    private var isCustom: Bool {
        if case .custom = viewModel.range { return true }
        return false
    }

    private func matches(_ other: HistoryRange) -> Bool {
        switch (viewModel.range, other) {
        case (.last7Days, .last7Days),
             (.last30Days, .last30Days),
             (.last90Days, .last90Days):
            return true
        default:
            return false
        }
    }

    private func rangeText(_ interval: DateInterval) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d, yyyy"
        // end is exclusive — show the last *included* day to the user
        let inclusiveEnd = Calendar.current.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end
        let s = formatter.string(from: interval.start)
        let e = formatter.string(from: inclusiveEnd)
        return s == e ? s : "\(s) – \(e)"
    }
}

// MARK: - Summary card

private struct HistorySummaryCard: View {
    let category: Category
    let seconds: TimeInterval
    let total: TimeInterval

    private var color: Color { Color(hex: category.color) }

    private var percentText: String {
        guard total > 0 else { return "—" }
        let pct = (seconds / total) * 100
        if pct < 1 && seconds > 0 { return "<1% of total" }
        return String(format: "%.0f%% of total", pct)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            HStack(spacing: DS.Spacing.sm) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(category.displayName.uppercased())
                    .font(.cardLabel)
                    .tracking(0.8)
                    .foregroundStyle(color)
            }
            Text(formatDuration(seconds))
                .font(.cardValue)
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
                        colors: [color.opacity(0.12), color.opacity(0.04)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.lg)
                .strokeBorder(color.opacity(0.25), lineWidth: 1)
        )
    }
}

// MARK: - Per-category section

private struct CategoryAppsSection: View {
    let category: Category
    let apps: [AppUsage]

    private var color: Color { Color(hex: category.color) }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            SectionHeader("Top \(category.displayName) apps") {
                CountPill(value: apps.count)
            }
            VStack(spacing: 2) {
                let max = apps.first?.seconds ?? 1
                ForEach(apps) { app in
                    RankingRow(
                        name: app.appName,
                        categoryColor: color,
                        categoryLabel: category.displayName,
                        seconds: app.seconds,
                        fraction: app.seconds / Swift.max(max, 1)
                    ) {
                        CategoryDot(color: color)
                    }
                }
            }
        }
    }
}

private struct CategoryDot: View {
    let color: Color
    var body: some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(color.opacity(0.18))
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(color.opacity(0.4), lineWidth: 0.5)
            )
            .frame(width: 20, height: 20)
    }
}
