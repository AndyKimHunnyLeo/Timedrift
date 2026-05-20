import SwiftUI

struct ChangesCard: View {
    let newcomers: [ReportEntity]
    let departed: [ReportEntity]

    var body: some View {
        CardContainer("What changed") {
            VStack(alignment: .leading, spacing: 8) {
                line("New this week:", newcomers)
                line("Not seen:", departed)
            }
        }
    }

    private func line(_ label: String, _ items: [ReportEntity]) -> some View {
        HStack(alignment: .top) {
            Text(label).frame(width: 110, alignment: .leading).foregroundStyle(.secondary)
            Text(items.isEmpty ? "—" : items.map(name).joined(separator: ", "))
        }
    }

    private func name(_ e: ReportEntity) -> String {
        switch e {
        case .app(_, let name): return name
        case .site(let domain): return domain
        }
    }
}
