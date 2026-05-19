import SwiftUI

/// Generic row used by both AppRankingView and TopSitesView. Renders a
/// leading element (favicon / app dot), a name, a horizontal progress bar
/// shaded with the category color, a monospaced duration and the category
/// label at the trailing edge.
struct RankingRow<Leading: View>: View {
    let name: String
    let categoryColor: Color
    let categoryLabel: String
    let seconds: TimeInterval
    let fraction: Double
    @ViewBuilder var leading: () -> Leading

    @State private var isHovering: Bool = false

    init(name: String,
         categoryColor: Color,
         categoryLabel: String,
         seconds: TimeInterval,
         fraction: Double,
         @ViewBuilder leading: @escaping () -> Leading = { EmptyView() }) {
        self.name = name
        self.categoryColor = categoryColor
        self.categoryLabel = categoryLabel
        self.seconds = seconds
        self.fraction = fraction
        self.leading = leading
    }

    var body: some View {
        HStack(spacing: DS.Spacing.md) {
            HStack(spacing: DS.Spacing.sm) {
                leading()
                Text(name)
                    .font(.rowPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(width: 220, alignment: .leading)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.secondary.opacity(0.08))
                    RoundedRectangle(cornerRadius: 6)
                        .fill(
                            LinearGradient(
                                colors: [
                                    categoryColor.opacity(0.85),
                                    categoryColor
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(4, geo.size.width * CGFloat(min(max(fraction, 0), 1))))
                }
            }
            .frame(height: 14)

            Text(formatDuration(seconds))
                .font(.monoDigits)
                .frame(width: 80, alignment: .trailing)

            HStack(spacing: 6) {
                Circle()
                    .fill(categoryColor)
                    .frame(width: 6, height: 6)
                Text(categoryLabel)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 110, alignment: .leading)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isHovering ? DS.Surface.rowHover : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.12)) {
                isHovering = hovering
            }
        }
    }
}
