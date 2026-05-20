import Foundation
import GRDB

struct ReportRecord: Codable, Identifiable, Equatable {
    var id: Int64?
    var uuid: String
    var weekStart: Date
    var generatedAt: Date
    var readAt: Date?
    var payload: String
    var createdAt: Date
}

extension ReportRecord: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "reports"

    enum Columns {
        static let id = Column(CodingKeys.id)
        static let uuid = Column(CodingKeys.uuid)
        static let weekStart = Column(CodingKeys.weekStart)
        static let generatedAt = Column(CodingKeys.generatedAt)
        static let readAt = Column(CodingKeys.readAt)
        static let payload = Column(CodingKeys.payload)
        static let createdAt = Column(CodingKeys.createdAt)
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
