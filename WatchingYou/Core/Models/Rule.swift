import Foundation
import GRDB

enum RuleMatchType: String, Codable {
    case app
    case windowTitle
    case domain
    case combination
}

struct Rule: Codable, Identifiable, Equatable, Hashable {
    var id: Int64?
    var uuid: String
    var priority: Int
    var matchType: RuleMatchType
    var pattern: String
    var categoryId: Int64
    var enabled: Bool
    var isSeeded: Bool
    var createdAt: Date
    var updatedAt: Date
}

extension Rule: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "rules"

    enum Columns {
        static let id = Column(CodingKeys.id)
        static let uuid = Column(CodingKeys.uuid)
        static let priority = Column(CodingKeys.priority)
        static let matchType = Column(CodingKeys.matchType)
        static let pattern = Column(CodingKeys.pattern)
        static let categoryId = Column(CodingKeys.categoryId)
        static let enabled = Column(CodingKeys.enabled)
        static let isSeeded = Column(CodingKeys.isSeeded)
        static let createdAt = Column(CodingKeys.createdAt)
        static let updatedAt = Column(CodingKeys.updatedAt)
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
