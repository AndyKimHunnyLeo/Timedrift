import Foundation
import Combine
import GRDB

@MainActor
final class DashboardViewModel: ObservableObject {
    @Published var date: Date = Date()
    @Published var summary: DaySummary = .empty
    @Published var topApps: [AppUsage] = []
    @Published var topSites: [DomainUsage] = []
    @Published var unclassified: [AppUsage] = []
    @Published var unclassifiedSites: [DomainUsage] = []
    @Published var categories: [Category] = []
    @Published var selectedCategoryId: Int64?
    @Published var breakdownApps: [AppUsage] = []
    @Published var breakdownDomains: [DomainUsage] = []

    private let dbPool: DatabasePool
    private var observationCancellable: AnyCancellable?
    private var tickerCancellable: AnyCancellable?

    init(dbPool: DatabasePool = DatabaseManager.shared.dbPool) {
        self.dbPool = dbPool
        subscribe()
    }

    func setDate(_ newDate: Date) {
        selectedCategoryId = nil
        breakdownApps = []
        breakdownDomains = []
        date = newDate
        subscribe()
    }

    func toggleCategorySelection(_ categoryId: Int64) {
        if selectedCategoryId == categoryId {
            selectedCategoryId = nil
            breakdownApps = []
            breakdownDomains = []
        } else {
            selectedCategoryId = categoryId
            loadBreakdown(categoryId: categoryId)
        }
    }

    private func loadBreakdown(categoryId: Int64) {
        let day = date
        Task { @MainActor in
            let now = Date()
            let result = try? await dbPool.read { db -> ([AppUsage], [DomainUsage]) in
                let apps = try DashboardQueries.appsForCategory(db, day: day, categoryId: categoryId, now: now)
                let domains = try DashboardQueries.domainsForCategory(db, day: day, categoryId: categoryId, now: now)
                return (apps, domains)
            }
            if let result {
                self.breakdownApps = result.0
                self.breakdownDomains = result.1
            }
        }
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

    func quickClassifyDomain(_ domain: String, to categoryId: Int64) {
        do {
            try QuickClassify.assignDomain(domain: domain, to: categoryId, in: dbPool)
        } catch {
            print("QuickClassify domain failed: \(error)")
        }
    }

    private func subscribe() {
        let day = date
        let observation = ValueObservation.tracking { db -> (DaySummary, [AppUsage], [DomainUsage], [AppUsage], [DomainUsage], [Category]) in
            let now = Date()
            let summary = try DashboardQueries.summary(db, day: day, now: now)
            let top = try DashboardQueries.topApps(db, day: day, limit: 10, now: now)
            let sites = try DashboardQueries.topDomains(db, day: day, limit: 10, now: now)
            let unclassified = try DashboardQueries.unclassifiedApps(db, day: day, now: now)
            let unclassifiedSites = try DashboardQueries.unclassifiedDomains(db, day: day, now: now)
            let categories = try Category.order(Category.Columns.sortOrder).fetchAll(db)
            return (summary, top, sites, unclassified, unclassifiedSites, categories)
        }

        observationCancellable = observation
            .publisher(in: dbPool)
            .receive(on: DispatchQueue.main)
            .sink(receiveCompletion: { _ in },
                  receiveValue: { [weak self] summary, top, sites, unclassified, unclassifiedSites, categories in
                      self?.summary = summary
                      self?.topApps = top
                      self?.topSites = sites
                      self?.unclassified = unclassified
                      self?.unclassifiedSites = unclassifiedSites
                      self?.categories = categories
                      if let cid = self?.selectedCategoryId {
                          self?.loadBreakdown(categoryId: cid)
                      }
                  })

        startTickerIfToday()
    }

    /// Re-runs the queries every 5s so an open session (no DB write) still
    /// shows growing time on the dashboard. Only active when viewing today.
    private func startTickerIfToday() {
        tickerCancellable?.cancel()
        tickerCancellable = nil
        guard Calendar.current.isDateInToday(date) else { return }
        tickerCancellable = Timer.publish(every: 5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                Task { @MainActor in await self?.refreshFromTicker() }
            }
    }

    private func refreshFromTicker() async {
        let day = date
        do {
            let result = try await dbPool.read { db -> (DaySummary, [AppUsage], [DomainUsage], [AppUsage], [DomainUsage]) in
                let now = Date()
                let summary = try DashboardQueries.summary(db, day: day, now: now)
                let top = try DashboardQueries.topApps(db, day: day, limit: 10, now: now)
                let sites = try DashboardQueries.topDomains(db, day: day, limit: 10, now: now)
                let unclassified = try DashboardQueries.unclassifiedApps(db, day: day, now: now)
                let unclassifiedSites = try DashboardQueries.unclassifiedDomains(db, day: day, now: now)
                return (summary, top, sites, unclassified, unclassifiedSites)
            }
            self.summary = result.0
            self.topApps = result.1
            self.topSites = result.2
            self.unclassified = result.3
            self.unclassifiedSites = result.4
            if let cid = selectedCategoryId {
                loadBreakdown(categoryId: cid)
            }
        } catch {
            print("[Dashboard] ticker refresh failed: \(error)")
        }
    }
}
