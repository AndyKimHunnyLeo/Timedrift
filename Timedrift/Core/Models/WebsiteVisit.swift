import Foundation
import GRDB

struct WebsiteVisit: Codable, Identifiable, Equatable, Hashable {
    var id: Int64?
    var uuid: String
    var activityId: Int64
    var url: String
    var domain: String
    var title: String?
    var startTime: Date
    var endTime: Date?
}

extension WebsiteVisit: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "website_visits"

    enum Columns {
        static let id = Column(CodingKeys.id)
        static let uuid = Column(CodingKeys.uuid)
        static let activityId = Column(CodingKeys.activityId)
        static let url = Column(CodingKeys.url)
        static let domain = Column(CodingKeys.domain)
        static let title = Column(CodingKeys.title)
        static let startTime = Column(CodingKeys.startTime)
        static let endTime = Column(CodingKeys.endTime)
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
