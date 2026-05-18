import SwiftUI

struct DashboardView: View {
    @StateObject private var viewModel = DashboardViewModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                dateNav
                TodaySummaryView(summary: viewModel.summary,
                                 categories: viewModel.categories)
                Divider()
                AppRankingView(apps: viewModel.topApps,
                               categories: viewModel.categories)
                if !viewModel.topSites.isEmpty {
                    Divider()
                    TopSitesView(sites: viewModel.topSites,
                                 categories: viewModel.categories)
                }
                Divider()
                UnclassifiedListView(
                    apps: viewModel.unclassified,
                    categories: viewModel.categories,
                    onPick: { bundleId, categoryId in
                        viewModel.quickClassify(bundleId: bundleId, to: categoryId)
                    }
                )
            }
            .padding(24)
        }
        .frame(minWidth: 900, minHeight: 600)
    }

    private var dateNav: some View {
        HStack {
            Button(action: viewModel.goToPreviousDay) {
                Image(systemName: "chevron.left")
            }
            Text(dateLabel).font(.title3).frame(minWidth: 220)
            Button(action: viewModel.goToNextDay) {
                Image(systemName: "chevron.right")
            }
            .disabled(Calendar.current.isDateInToday(viewModel.date))
            Spacer()
            Button("Today", action: viewModel.goToToday)
                .disabled(Calendar.current.isDateInToday(viewModel.date))
        }
    }

    private var dateLabel: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .long
        let suffix = Calendar.current.isDateInToday(viewModel.date) ? " (Today)" : ""
        return formatter.string(from: viewModel.date) + suffix
    }
}
