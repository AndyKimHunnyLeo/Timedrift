import SwiftUI

struct DashboardView: View {
    @StateObject private var viewModel = DashboardViewModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.xxl) {
                pageHeader
                dateNav
                TodaySummaryView(summary: viewModel.summary,
                                 categories: viewModel.categories,
                                 selectedCategoryId: viewModel.selectedCategoryId,
                                 onSelect: { viewModel.toggleCategorySelection($0) })

                if let selectedId = viewModel.selectedCategoryId,
                   let selectedCategory = viewModel.category(for: selectedId) {
                    CategoryBreakdownView(
                        category: selectedCategory,
                        apps: viewModel.breakdownApps,
                        domains: viewModel.breakdownDomains,
                        totalSeconds: viewModel.summary.byCategory[selectedId] ?? 0
                    )
                }
                AppRankingView(apps: viewModel.topApps,
                               categories: viewModel.categories)
                if !viewModel.topSites.isEmpty {
                    TopSitesView(sites: viewModel.topSites,
                                 categories: viewModel.categories)
                }
                if !viewModel.unclassifiedSites.isEmpty {
                    UnclassifiedSitesListView(
                        sites: viewModel.unclassifiedSites,
                        categories: viewModel.categories,
                        onPick: { domain, categoryId in
                            viewModel.quickClassifyDomain(domain, to: categoryId)
                        }
                    )
                }
                UnclassifiedListView(
                    apps: viewModel.unclassified,
                    categories: viewModel.categories,
                    onPick: { bundleId, categoryId in
                        viewModel.quickClassify(bundleId: bundleId, to: categoryId)
                    }
                )
            }
            .padding(DS.Spacing.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 900, minHeight: 600)
    }

    // MARK: Header

    private var pageHeader: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text("Dashboard")
                .font(.system(.largeTitle, design: .default).weight(.bold))
            Text("Your activity across apps and websites")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var dateNav: some View {
        HStack(spacing: DS.Spacing.md) {
            Button(action: viewModel.goToPreviousDay) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.borderless)
            .help("Previous day")

            HStack(spacing: DS.Spacing.sm) {
                if isToday {
                    Circle()
                        .fill(.green)
                        .frame(width: 6, height: 6)
                }
                Text(dateLabel)
                    .font(.title2.weight(.semibold))
            }
            .frame(minWidth: 240, alignment: .center)

            Button(action: viewModel.goToNextDay) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.borderless)
            .disabled(isToday)
            .help("Next day")

            Spacer()

            Button("Today", action: viewModel.goToToday)
                .buttonStyle(.bordered)
                .disabled(isToday)
        }
    }

    private var isToday: Bool {
        Calendar.current.isDateInToday(viewModel.date)
    }

    private var dateLabel: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .long
        return formatter.string(from: viewModel.date)
    }
}
