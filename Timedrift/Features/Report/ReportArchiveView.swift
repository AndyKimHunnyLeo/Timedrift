import SwiftUI
import Combine

@MainActor
final class ReportArchiveViewModel: ObservableObject {
    @Published private(set) var reports: [WeeklyReport] = []
    private var cancellable: AnyCancellable?
    let store: ReportStore

    init(store: ReportStore) {
        self.store = store
        cancellable = store.observeRecent(limit: 52)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.reports = $0 }
    }
}

struct ReportArchiveView: View {
    @StateObject var vm: ReportArchiveViewModel

    var body: some View {
        NavigationStack {
            if vm.reports.isEmpty {
                emptyPlaceholder
            } else {
                List(vm.reports, id: \.weekStart) { r in
                    NavigationLink(value: r.weekStart) {
                        row(r)
                    }
                }
                .navigationDestination(for: Date.self) { week in
                    WeeklyReportView(vm: WeeklyReportViewModel(store: vm.store,
                                                               weekStart: week))
                }
            }
        }
    }

    @ViewBuilder
    private var emptyPlaceholder: some View {
        if #available(macOS 14.0, *) {
            ContentUnavailableView("No reports yet",
                                   systemImage: "calendar",
                                   description: Text("Your first report will appear after your first full week of tracking."))
        } else {
            VStack(spacing: 12) {
                Image(systemName: "calendar")
                    .font(.system(size: 48))
                    .foregroundStyle(.secondary)
                Text("No reports yet")
                    .font(.title3.bold())
                Text("Your first report will appear after your first full week of tracking.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func row(_ r: WeeklyReport) -> some View {
        HStack {
            if r.isUnread {
                Circle().fill(Color.accentColor).frame(width: 6, height: 6)
            } else {
                Spacer().frame(width: 6, height: 6)
            }
            Text(weekRangeText(r.weekStart))
            Spacer()
            if r.isUnread {
                Text("unread").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func weekRangeText(_ start: Date) -> String {
        let cal = Calendar.current
        let end = cal.date(byAdding: .day, value: 6, to: start)!
        let fmt = DateFormatter(); fmt.dateFormat = "MMM d"
        let endFmt = DateFormatter(); endFmt.dateFormat = "MMM d, yyyy"
        return "\(fmt.string(from: start)) – \(endFmt.string(from: end))"
    }
}
