import SwiftUI

struct HeatmapCard: View {
    let cells: [[HeatmapCell]]
    let weekStart: Date
    let categoryColors: [Int64: Color]

    var body: some View {
        CardContainer("When did you spend your time") {
            HeatmapView(cells: cells,
                        categoryColors: categoryColors,
                        weekStart: weekStart)
        }
    }
}
