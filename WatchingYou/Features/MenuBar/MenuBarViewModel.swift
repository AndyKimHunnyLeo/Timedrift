import Foundation
import Combine
import GRDB

@MainActor
final class MenuBarViewModel: ObservableObject {
    @Published var summary: DaySummary = .empty
    @Published var categories: [Category] = []

    private let dbPool: DatabasePool
    private var cancellable: AnyCancellable?

    init(dbPool: DatabasePool = DatabaseManager.shared.dbPool) {
        self.dbPool = dbPool
        cancellable = ValueObservation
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
    }
}
