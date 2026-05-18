import Foundation
import GRDB

enum ExclusionReason: String, Codable {
    case system
    case sensitive
    case `self`
    case user
}

struct ExcludedApp: Codable, Identifiable, Equatable, Hashable {
    var id: Int64?
    var bundleId: String
    var reason: ExclusionReason
    var createdAt: Date
}

extension ExcludedApp: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "excluded_apps"

    enum Columns {
        static let id = Column(CodingKeys.id)
        static let bundleId = Column(CodingKeys.bundleId)
        static let reason = Column(CodingKeys.reason)
        static let createdAt = Column(CodingKeys.createdAt)
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
