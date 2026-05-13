import Foundation
import GRDB

struct Category: Codable, Identifiable, Equatable, Hashable {
    var id: Int64?
    var uuid: String
    var key: String                 // 'work' | 'play' | 'neutral'
    var displayName: String
    var color: String               // hex like '#4CAF50'
    var sortOrder: Int
    var isSystem: Bool
    var createdAt: Date
}

extension Category: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "categories"

    enum Columns {
        static let id = Column(CodingKeys.id)
        static let uuid = Column(CodingKeys.uuid)
        static let key = Column(CodingKeys.key)
        static let displayName = Column(CodingKeys.displayName)
        static let color = Column(CodingKeys.color)
        static let sortOrder = Column(CodingKeys.sortOrder)
        static let isSystem = Column(CodingKeys.isSystem)
        static let createdAt = Column(CodingKeys.createdAt)
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

extension Category {
    enum SystemKey {
        static let work = "work"
        static let play = "play"
        static let neutral = "neutral"
    }
}
