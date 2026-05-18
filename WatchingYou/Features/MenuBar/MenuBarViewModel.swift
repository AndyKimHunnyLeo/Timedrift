import Foundation
import Combine
import GRDB

@MainActor
final class MenuBarViewModel: ObservableObject {
    @Published var summary: DaySummary = .empty
    @Published var categories: [Category] = []

    private let dbPool: DatabasePool
    private var observationCancellable: AnyCancellable?
    private var tickerCancellable: AnyCancellable?

    init(dbPool: DatabasePool = DatabaseManager.shared.dbPool) {
        self.dbPool = dbPool

        observationCancellable = ValueObservation
            .tracking { db -> (DaySummary, [Category]) in
                let now = Date()
                let summary = try DashboardQueries.summary(db, day: now, now: now)
                let categories = try Category.order(Category.Columns.sortOrder).fetchAll(db)
                return (summary, categories)
            }
            .publisher(in: dbPool)
            .receive(on: DispatchQueue.main)
            .sink(receiveCompletion: { _ in },
                  receiveValue: { [weak self] summary, categories in
                      self?.summary = summary
                      self?.categories = categories
                  })

        tickerCancellable = Timer.publish(every: 5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                Task { @MainActor in await self?.refreshFromTicker() }
            }
    }

    private func refreshFromTicker() async {
        do {
            let summary = try await dbPool.read { db -> DaySummary in
                let now = Date()
                return try DashboardQueries.summary(db, day: now, now: now)
            }
            self.summary = summary
        } catch {
            print("[MenuBar] ticker refresh failed: \(error)")
        }
    }
}
