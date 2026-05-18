import Foundation
import GRDB

final class DatabaseManager {
    static let shared = try! DatabaseManager()

    let dbPool: DatabasePool

    init(location: Location = .onDisk,
         selfBundleId: String = Bundle.main.bundleIdentifier ?? "ai.supahuman.WatchingYou") throws {
        switch location {
        case .inMemory, .temporaryOnDisk:
            let url = Self.temporaryDatabaseFileURL()
            dbPool = try DatabasePool(path: url.path)
        case .onDisk:
            let url = try Self.databaseFileURL()
            dbPool = try DatabasePool(path: url.path)
        }

        var migrator = DatabaseMigrator()
        Migrations.registerAll(in: &migrator)
        try migrator.migrate(dbPool)

        if location.runsSeedsAutomatically {
            try Seeds.run(in: dbPool, selfBundleId: selfBundleId)
        }
    }

    enum Location {
        case inMemory
        case onDisk
        case temporaryOnDisk

        fileprivate var runsSeedsAutomatically: Bool {
            switch self {
            case .inMemory:
                return false
            case .onDisk, .temporaryOnDisk:
                return true
            }
        }
    }

    static func databaseFileURL() throws -> URL {
        let fileManager = FileManager.default
        let support = try fileManager.url(for: .applicationSupportDirectory,
                                          in: .userDomainMask,
                                          appropriateFor: nil,
                                          create: true)
        let directory = support.appendingPathComponent("WatchingYou", isDirectory: true)
        if !fileManager.fileExists(atPath: directory.path) {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        return directory.appendingPathComponent("watching-you.sqlite")
    }

    private static func temporaryDatabaseFileURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("watching-you-\(UUID().uuidString).sqlite")
    }
}
