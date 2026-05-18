import Foundation
import Combine
import GRDB

@MainActor
final class DashboardViewModel: ObservableObject {
    @Published var date: Date = Date()
    @Published var summary: DaySummary = .empty
    @Published var topApps: [AppUsage] = []
    @Published var unclassified: [AppUsage] = []
    @Published var categories: [Category] = []

    private let dbPool: DatabasePool
    private var cancellable: AnyCancellable?

    init(dbPool: DatabasePool = DatabaseManager.shared.dbPool) {
        self.dbPool = dbPool
        subscribe()
    }

    func setDate(_ newDate: Date) {
        date = newDate
        subscribe()
    }

    func goToPreviousDay() {
        setDate(Calendar.current.date(byAdding: .day, value: -1, to: date)!)
    }

    func goToNextDay() {
        setDate(Calendar.current.date(byAdding: .day, value: 1, to: date)!)
    }

    func goToToday() { setDate(Date()) }

    func category(for id: Int64?) -> Category? {
        guard let id else { return nil }
        return categories.first(where: { $0.id == id })
    }

    func quickClassify(bundleId: String, to categoryId: Int64) {
        do {
            try QuickClassify.assign(bundleId: bundleId, to: categoryId, in: dbPool)
        } catch {
            print("QuickClassify failed: \(error)")
        }
    }

    private func subscribe() {
        let day = date
        let observation = ValueObservation.tracking { db -> (DaySummary, [AppUsage], [AppUsage], [Category]) in
            let now = Date()
            let summary = try DashboardQueries.summary(db, day: day, now: now)
            let top = try DashboardQueries.topApps(db, day: day, limit: 10, now: now)
            let unclassified = try DashboardQueries.unclassifiedApps(db, day: day, now: now)
            let categories = try Category.order(Category.Columns.sortOrder).fetchAll(db)
            return (summary, top, unclassified, categories)
        }

        cancellable = observation
            .publisher(in: dbPool)
            .receive(on: DispatchQueue.main)
            .sink(receiveCompletion: { _ in },
                  receiveValue: { [weak self] summary, top, unclassified, categories in
                      self?.summary = summary
                      self?.topApps = top
                      self?.unclassified = unclassified
                      self?.categories = categories
                  })
    }
}
