import Foundation
import GRDB

struct Activity: Codable, Identifiable, Equatable, Hashable {
    var id: Int64?
    var uuid: String
    var bundleId: String
    var appName: String
    var windowTitle: String?
    var startTime: Date
    var endTime: Date?
    var isIdle: Bool
    var categoryId: Int64?
    var createdAt: Date
}

extension Activity: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "activities"

    enum Columns {
        static let id = Column(CodingKeys.id)
        static let uuid = Column(CodingKeys.uuid)
        static let bundleId = Column(CodingKeys.bundleId)
        static let appName = Column(CodingKeys.appName)
        static let windowTitle = Column(CodingKeys.windowTitle)
        static let startTime = Column(CodingKeys.startTime)
        static let endTime = Column(CodingKeys.endTime)
        static let isIdle = Column(CodingKeys.isIdle)
        static let categoryId = Column(CodingKeys.categoryId)
        static let createdAt = Column(CodingKeys.createdAt)
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
