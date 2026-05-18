import SwiftUI

struct TopSitesView: View {
    let sites: [DomainUsage]
    let categories: [Category]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Top Sites").font(.headline)
            if sites.isEmpty {
                Text("No browser activity yet.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            } else {
                ForEach(sites) { site in
                    row(for: site)
                }
            }
        }
    }

    private func row(for site: DomainUsage) -> some View {
        let category = categories.first(where: { $0.id == site.categoryId })
        let totalMax = sites.first?.seconds ?? 1
        let fraction = site.seconds / max(totalMax, 1)

        return HStack(spacing: 12) {
            HStack(spacing: 6) {
                Circle()
                    .fill(Color(hex: category?.color ?? "#9E9E9E"))
                    .frame(width: 16, height: 16)
                    .overlay(
                        Text(faviconLetter(for: site.domain))
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                    )
                Text(site.domain)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(width: 200, alignment: .leading)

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

            Text(formatDuration(site.seconds))
                .frame(width: 72, alignment: .trailing)
                .monospacedDigit()

            Text(category?.displayName.lowercased() ?? "—")
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .leading)
        }
        .font(.system(size: 12))
    }

    private func faviconLetter(for domain: String) -> String {
        String(domain.first ?? "?").uppercased()
    }
}
