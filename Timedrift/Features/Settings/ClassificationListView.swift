import SwiftUI

struct ClassificationRow: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String?
    let seconds: TimeInterval
    let categoryId: Int64?
}

struct ClassificationListView: View {
    let rows: [ClassificationRow]
    let categories: [Category]
    let onPick: (_ id: String, _ categoryId: Int64) -> Void

    var body: some View {
        if rows.isEmpty {
            VStack(spacing: DS.Spacing.sm) {
                Image(systemName: "tray")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Text("Nothing tracked yet.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.top, DS.Spacing.xxl)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                columnHeader
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            ClassificationRowView(
                                row: row,
                                categories: categories,
                                zebra: index.isMultiple(of: 2),
                                onPick: onPick
                            )
                        }
                    }
                }
            }
        }
    }

    private var columnHeader: some View {
        HStack(spacing: DS.Spacing.sm) {
            Text("Name")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Time")
                .frame(width: 70, alignment: .trailing)
            Text("Category")
                .frame(width: 130, alignment: .leading)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, DS.Spacing.sm)
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DS.Surface.divider).frame(height: 1)
        }
        .padding(.leading, 22)
    }
}

private struct ClassificationRowView: View {
    let row: ClassificationRow
    let categories: [Category]
    let zebra: Bool
    let onPick: (_ id: String, _ categoryId: Int64) -> Void

    @State private var isHovering: Bool = false

    var body: some View {
        let category = categories.first(where: { $0.id == row.categoryId })
        let color = Color(hex: category?.color ?? "#9E9E9E")

        return HStack(spacing: DS.Spacing.sm) {
            Circle()
                .fill(color)
                .frame(width: 10, height: 10)

            VStack(alignment: .leading, spacing: 1) {
                Text(row.title)
                    .font(.rowPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let subtitle = row.subtitle, subtitle != row.title {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(formatDuration(row.seconds))
                .font(.system(.callout, design: .rounded).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 70, alignment: .trailing)

            Menu {
                ForEach(categories) { c in
                    Button(c.displayName) {
                        if let cid = c.id {
                            onPick(row.id, cid)
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(category?.displayName ?? "—")
                        .font(.caption.weight(.medium))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.sm)
                        .fill(color.opacity(0.12))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: DS.Radius.sm)
                        .strokeBorder(color.opacity(0.25), lineWidth: 0.5)
                )
                .foregroundStyle(.primary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(width: 130, alignment: .leading)
        }
        .padding(.vertical, 5)
        .padding(.horizontal, DS.Spacing.sm)
        .background(rowBackground)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.1)) {
                isHovering = hovering
            }
        }
    }

    private var rowBackground: some View {
        ZStack {
            if zebra {
                Color.secondary.opacity(0.03)
            }
            if isHovering {
                Color.secondary.opacity(0.06)
            }
        }
    }
}
