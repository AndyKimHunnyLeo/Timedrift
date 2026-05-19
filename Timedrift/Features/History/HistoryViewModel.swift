import Foundation
import Combine
import GRDB

@MainActor
final class HistoryViewModel: ObservableObject {
    @Published var range: HistoryRange = .last7Days {
        didSet { subscribe() }
    }
    @Published var customStart: Date = Calendar.current.date(byAdding: .day, value: -6, to: Date()) ?? Date()
    @Published var customEnd: Date = Date()

    @Published private(set) var summary: RangeSummary = .empty
    @Published private(set) var topAppsByCategory: [Int64: [AppUsage]] = [:]
    @Published private(set) var categories: [Category] = []
    @Published private(set) var resolvedInterval: DateInterval = DateInterval(start: Date(), duration: 0)

    private let dbPool: DatabasePool
    private var observation: AnyCancellable?

    init(dbPool: DatabasePool = DatabaseManager.shared.dbPool) {
        self.dbPool = dbPool
        subscribe()
    }

    func applyCustomRange() {
        range = .custom(start: customStart, end: customEnd)
    }

    func category(for id: Int64?) -> Category? {
        guard let id else { return nil }
        return categories.first(where: { $0.id == id })
    }

    private func subscribe() {
        let resolved = range.resolve()
        resolvedInterval = resolved

        let observation = ValueObservation.tracking { db -> (RangeSummary, [Int64: [AppUsage]], [Category]) in
            let now = Date()
            let summary = try HistoryQueries.rangeSummary(db, range: resolved, now: now)
            let topApps = try HistoryQueries.rangeTopAppsPerCategory(db, range: resolved, limit: 5, now: now)
            let categories = try Category.order(Category.Columns.sortOrder).fetchAll(db)
            return (summary, topApps, categories)
        }

        self.observation = observation
            .publisher(in: dbPool)
            .receive(on: DispatchQueue.main)
            .sink(receiveCompletion: { _ in },
                  receiveValue: { [weak self] summary, topApps, categories in
                      self?.summary = summary
                      self?.topAppsByCategory = topApps
                      self?.categories = categories
                  })
    }
}
