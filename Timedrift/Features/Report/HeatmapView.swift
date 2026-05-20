import SwiftUI

struct HeatmapView: View {
    let cells: [[HeatmapCell]]
    let categoryColors: [Int64: Color]
    let weekStart: Date
    var onHover: ((HeatmapCell) -> Void)? = nil

    private let hours = Array(0..<24)

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            hourAxis
            ForEach(0..<7, id: \.self) { day in
                HStack(spacing: 2) {
                    Text(weekdayLabel(day))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(width: 32, alignment: .trailing)
                    ForEach(hours, id: \.self) { hour in
                        let cell = cells[safe: day]?[safe: hour]
                            ?? HeatmapCell(dayIndex: day, hour: hour,
                                           totalSeconds: 0, dominantCategoryId: nil)
                        cellView(cell)
                    }
                }
            }
        }
    }

    private var hourAxis: some View {
        HStack(spacing: 2) {
            Spacer().frame(width: 32)
            ForEach(hours, id: \.self) { hour in
                Group {
                    if hour % 3 == 0 {
                        Text("\(hour)")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("")
                    }
                }
                .frame(width: 14, height: 10)
            }
        }
    }

    private func cellView(_ cell: HeatmapCell) -> some View {
        let base = cell.dominantCategoryId.flatMap { categoryColors[$0] }
            ?? Color.secondary.opacity(0.08)
        let opacity = max(0.10, min(1.0, Double(cell.totalSeconds) / 3600.0))
        return RoundedRectangle(cornerRadius: 2)
            .fill(base.opacity(cell.dominantCategoryId == nil ? 1.0 : opacity))
            .frame(width: 14, height: 14)
            .onHover { hovering in if hovering { onHover?(cell) } }
    }

    private func weekdayLabel(_ dayIndex: Int) -> String {
        let cal = Calendar.current
        let date = cal.date(byAdding: .day, value: dayIndex, to: weekStart) ?? weekStart
        let fmt = DateFormatter()
        fmt.dateFormat = "EE"
        return fmt.string(from: date)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

#Preview {
    let sample: [[HeatmapCell]] = (0..<7).map { d in
        (0..<24).map { h in
            HeatmapCell(dayIndex: d, hour: h,
                        totalSeconds: Int.random(in: 0...3600),
                        dominantCategoryId: 1)
        }
    }
    return HeatmapView(cells: sample,
                       categoryColors: [1: .green],
                       weekStart: Date().weekRange.start)
        .padding(20)
}
