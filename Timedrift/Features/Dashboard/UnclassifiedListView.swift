import SwiftUI

struct UnclassifiedListView: View {
    let apps: [AppUsage]
    let categories: [Category]
    let onPick: (_ bundleId: String, _ categoryId: Int64) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            SectionHeader("Unclassified") {
                if !apps.isEmpty { CountPill(value: apps.count) }
            }

            if apps.isEmpty {
                emptyState
            } else {
                VStack(spacing: 2) {
                    ForEach(apps) { app in
                        UnclassifiedRow(
                            app: app,
                            categories: categories,
                            onPick: onPick
                        )
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        HStack(spacing: DS.Spacing.sm) {
            Image(systemName: "checkmark.seal.fill")
                .foregroundStyle(.green)
            Text("Nothing pending — everything is classified.")
                .foregroundStyle(.secondary)
                .font(.callout)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, DS.Spacing.md)
    }
}

private struct UnclassifiedRow: View {
    let app: AppUsage
    let categories: [Category]
    let onPick: (_ bundleId: String, _ categoryId: Int64) -> Void

    @State private var isHovering: Bool = false

    private var initial: String {
        String(app.appName.first ?? "?").uppercased()
    }

    var body: some View {
        HStack(spacing: DS.Spacing.md) {
            ZStack {
                Circle()
                    .fill(Color.secondary.opacity(0.15))
                Text(initial)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text(app.appName)
                    .font(.rowPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(app.bundleId)
                    .font(.rowSecondary)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(formatDuration(app.seconds))
                .font(.monoDigits)
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .trailing)

            Menu {
                ForEach(categories) { category in
                    Button(category.displayName) {
                        if let id = category.id {
                            onPick(app.bundleId, id)
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text("Classify")
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.sm)
                    .fill(Color.accentColor.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.sm)
                    .strokeBorder(Color.accentColor.opacity(0.25), lineWidth: 0.5)
            )
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.sm)
                .fill(isHovering ? DS.Surface.rowHover : Color.clear)
        )
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.12)) {
                isHovering = hovering
            }
        }
    }
}
