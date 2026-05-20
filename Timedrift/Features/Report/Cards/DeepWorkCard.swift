import SwiftUI

struct DeepWorkCard: View {
    let sessions: [DeepWorkSession]

    var body: some View {
        CardContainer("Deep-work moments (≥ 30 min)") {
            if sessions.isEmpty {
                Text("No uninterrupted work sessions this week.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(sessions) { s in row(s) }
                }
            }
        }
    }

    private func row(_ s: DeepWorkSession) -> some View {
        let fmt = DateFormatter(); fmt.dateFormat = "EEE, MMM d · HH:mm"
        let endFmt = DateFormatter(); endFmt.dateFormat = "HH:mm"
        return HStack {
            Text(fmt.string(from: s.startTime))
            Text("→")
            Text(endFmt.string(from: s.endTime))
            Text("(\(durationText(s.durationSeconds)))").foregroundStyle(.secondary)
            Spacer()
            Text(s.appName).font(.callout)
        }
    }

    private func durationText(_ s: Int) -> String {
        let h = s / 3600
        let m = (s % 3600) / 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }
}
