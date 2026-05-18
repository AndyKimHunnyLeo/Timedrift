import Foundation
import Combine
import GRDB

@MainActor
final class SettingsViewModel: ObservableObject {
    @Published var categories: [Category] = []
    @Published var excluded: [ExcludedApp] = []

    private let dbPool: DatabasePool
    private var cancellable: AnyCancellable?

    init(dbPool: DatabasePool = DatabaseManager.shared.dbPool) {
        self.dbPool = dbPool
        cancellable = ValueObservation
            .tracking { db -> ([Category], [ExcludedApp]) in
                let cats = try Category.order(Category.Columns.sortOrder).fetchAll(db)
                let excluded = try ExcludedApp.order(ExcludedApp.Columns.bundleId).fetchAll(db)
                return (cats, excluded)
            }
            .publisher(in: dbPool)
            .receive(on: DispatchQueue.main)
            .sink(receiveCompletion: { _ in },
                  receiveValue: { [weak self] cats, excluded in
                      self?.categories = cats
                      self?.excluded = excluded
                  })
    }

    func updateCategory(_ category: Category) {
        do {
            try dbPool.write { db in
                var copy = category
                try copy.update(db)
            }
        } catch {
            print("updateCategory error: \(error)")
        }
    }

    func removeExcluded(_ app: ExcludedApp) {
        guard app.reason == .user else { return }
        do {
            try dbPool.write { db in
                _ = try app.delete(db)
            }
        } catch {
            print("removeExcluded error: \(error)")
        }
    }

    func addExcluded(bundleId: String) {
        let trimmed = bundleId.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        do {
            try dbPool.write { db in
                let exists = try ExcludedApp
                    .filter(ExcludedApp.Columns.bundleId == trimmed)
                    .fetchCount(db) > 0
                if exists { return }
                var row = ExcludedApp(id: nil,
                                      bundleId: trimmed,
                                      reason: .user,
                                      createdAt: Date())
                try row.insert(db)
            }
        } catch {
            print("addExcluded error: \(error)")
        }
    }
}
