import SwiftUI

struct TopRankCard: View {
    let title: String
    let items: [RankedItem]

    var body: some View {
        CardContainer(title) {
            if items.isEmpty {
                Text("No data").foregroundStyle(.secondary).font(.callout)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(items.indices, id: \.self) { i in
                        row(i + 1, items[i])
                    }
                }
            }
        }
    }

    private func row(_ rank: Int, _ item: RankedItem) -> some View {
        HStack {
            Text("\(rank).").frame(width: 24, alignment: .trailing)
            Text(item.displayName).lineLimit(1)
            Spacer()
            Text(formatDuration(item.totalSeconds))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            badge(item.rankChange)
        }
    }

    @ViewBuilder
    private func badge(_ change: RankChange) -> some View {
        switch change {
        case .new:
            Text("NEW").font(.caption2).foregroundStyle(.green)
                .frame(width: 32, alignment: .trailing)
        case .up(let n):
            Text("▲\(n)").font(.caption2).foregroundStyle(.green)
                .frame(width: 32, alignment: .trailing)
        case .down(let n):
            Text("▼\(n)").font(.caption2).foregroundStyle(.orange)
                .frame(width: 32, alignment: .trailing)
        case .same:
            Color.clear.frame(width: 32, height: 1)
        case .out:
            Text("OUT").font(.caption2).foregroundStyle(.secondary)
                .frame(width: 32, alignment: .trailing)
        }
    }

    private func formatDuration(_ s: Int) -> String {
        let h = s / 3600
        let m = (s % 3600) / 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }
}
