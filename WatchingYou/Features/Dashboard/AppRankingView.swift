import SwiftUI

struct AppRankingView: View {
    let apps: [AppUsage]
    let categories: [Category]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Top Apps").font(.headline)
            if apps.isEmpty {
                Text("No activity recorded yet today.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            } else {
                ForEach(apps) { app in
                    row(for: app)
                }
            }
        }
    }

    private func row(for app: AppUsage) -> some View {
        let category = categories.first(where: { $0.id == app.categoryId })
        let totalMax = apps.first?.seconds ?? 1
        let fraction = app.seconds / max(totalMax, 1)

        return HStack(spacing: 12) {
            Text(app.appName).frame(width: 140, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.secondary.opacity(0.15))
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color(hex: category?.color ?? "#9E9E9E"))
                        .frame(width: max(2, geo.size.width * fraction))
                }
            }
            .frame(height: 10)
            Text(formatDuration(app.seconds))
                .frame(width: 72, alignment: .trailing)
                .monospacedDigit()
            Text(category?.displayName.lowercased() ?? "—")
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .leading)
        }
        .font(.system(size: 12))
    }
}
