import SwiftUI

struct FragmentationCard: View {
    let ratio: Double  // 0–1

    var body: some View {
        CardContainer("Fragmented time") {
            Text("\(Int(ratio * 100))% of activity was in sessions under 5 minutes")
                .foregroundStyle(ratio > 0.3 ? .orange : .primary)
        }
    }
}
