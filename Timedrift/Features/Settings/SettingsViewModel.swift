import Foundation
import Combine
import GRDB

@MainActor
final class SettingsViewModel: ObservableObject {
    @Published var categories: [Category] = []
    @Published var excluded: [ExcludedApp] = []
    @Published var allApps: [AppUsage] = []
    @Published var allDomains: [DomainUsage] = []

    private let dbPool: DatabasePool
    private var cancellable: AnyCancellable?

    init(dbPool: DatabasePool = DatabaseManager.shared.dbPool) {
        self.dbPool = dbPool
        cancellable = ValueObservation
            .tracking { db -> ([Category], [ExcludedApp], [AppUsage], [DomainUsage]) in
                let cats = try Category.order(Category.Columns.sortOrder).fetchAll(db)
                let excluded = try ExcludedApp.order(ExcludedApp.Columns.bundleId).fetchAll(db)
                let apps = try DashboardQueries.allApps(db)
                let domains = try DashboardQueries.allDomains(db)
                return (cats, excluded, apps, domains)
            }
            .publisher(in: dbPool)
            .receive(on: DispatchQueue.main)
            .sink(receiveCompletion: { _ in },
                  receiveValue: { [weak self] cats, excluded, apps, domains in
                      self?.categories = cats
                      self?.excluded = excluded
                      self?.allApps = apps
                      self?.allDomains = domains
                  })
    }

    func assignApp(bundleId: String, to categoryId: Int64) {
        do {
            try QuickClassify.assign(bundleId: bundleId, to: categoryId, in: dbPool)
        } catch {
            print("assignApp error: \(error)")
        }
    }

    func assignDomain(domain: String, to categoryId: Int64) {
        do {
            try QuickClassify.assignDomain(domain: domain, to: categoryId, in: dbPool)
        } catch {
            print("assignDomain error: \(error)")
        }
    }

    func category(for id: Int64?) -> Category? {
        guard let id else { return nil }
        return categories.first(where: { $0.id == id })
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
