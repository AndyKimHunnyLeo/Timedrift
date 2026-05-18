import SwiftUI

struct UnclassifiedListView: View {
    let apps: [AppUsage]
    let categories: [Category]
    let onPick: (_ bundleId: String, _ categoryId: Int64) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Unclassified (\(apps.count))").font(.headline)
                Spacer()
            }
            if apps.isEmpty {
                Text("Nothing pending — everything is classified.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            } else {
                ForEach(apps) { app in
                    HStack(spacing: 12) {
                        Text(app.appName).frame(width: 200, alignment: .leading)
                        Text(formatDuration(app.seconds))
                            .frame(width: 80, alignment: .leading)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Menu {
                            ForEach(categories) { category in
                                Button(category.displayName) {
                                    if let id = category.id {
                                        onPick(app.bundleId, id)
                                    }
                                }
                            }
                        } label: {
                            Text("Classify")
                        }
                        .frame(width: 120)
                    }
                    .font(.system(size: 12))
                }
            }
        }
    }
}
